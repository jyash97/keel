// AppModel+MenuBar.swift
// Layer: Features. What the menu bar item shows (`updateMenuBar`: the mode, the usage badges (in their account colours
// with two or more Claude accounts, `setColorAccountBadges`), the tooltip (with a line per account on usage credits)
// and the attention colour) and the memory pressure notification. The notification is decided from
// the polled level the screen shows (`checkPressureAlert`, once per tick, by KeelCore's PressureAlertRules);
// the kernel's pressure event only asks for an extra tick. `pressureSource` and `pressureAlert` are declared
// in AppModel.swift (an extension cannot add stored properties).
import Foundation
import KeelCore

extension AppModel {

    func updateMenuBar(now: Date) {
        var state = MenuBarState()
        state.mode = config.menuBarMode
        state.pressure = memory.pressure
        state.memoryFraction = memory.total > 0 ? min(1, Double(memory.used) / Double(memory.total)) : 0
        // Every tool / account with known limits, each with its own badge (see UsageProviders).
        let providers = usageProviders
        // At most two in the menu bar (a wide item can be hidden by the notch); "+N" says there are
        // more, and the tooltip and the Now tab list all of them.
        let shown = providers.prefix(2)
        // With two Claude badges side by side, each is filled with its account's colour (when the Settings switch is on).
        let claudeBadgesShown = shown.filter { $0.badge.style == .filled }.count
        state.usages = shown.map { p in
            let percent = p.headlinePercent(now: now)
            let color = MenuBarUsage.badgeColorIndex(style: p.badge.style, colorIndex: p.colorIndex,
                                                     claudeBadgesShown: claudeBadgesShown,
                                                     enabled: config.colorAccountBadges)
            return MenuBarUsage(badge: p.badge, percent: percent, tone: Tone.forPercent(Double(percent)),
                                colorIndex: color)
        }
        state.moreCount = providers.count - shown.count
        // A usage row that was reset early in the last 24 hours says so, in words, after its numbers.
        var lines = providers.map { provider -> String in
            let summary = provider.summary(now: now)
            guard let note = limitResetNote(for: provider, now: now) else { return summary }
            return summary + " · " + note
        }
        // An account carrying on past a limit with usage credits says so, in words ("Claude · Work: on usage credits
        // (≈ $4.20)"), because the icon only changes colour (Usage/AppModel+Spend.swift).
        lines += creditsTooltipLines(providers)
        if providers.isEmpty && state.mode == .limits { lines = ["Keel: no AI limits yet"] }
        // With several accounts the tooltip also names the active one (colour is not needed for it).
        if config.accounts.count > 1, let active = config.activeAccount {
            lines.insert("Account: \(active.label)", at: 0)
        }
        // Pressure is also written as a word, because the icon alone only changes colour. The same words as the panel
        // header ("Memory is fine", not "normal").
        if memory.total > 0 && (memory.pressure != .normal || state.mode == .memory) {
            lines.insert("\(headerStatusText) · \(headerDetailText)", at: 0)
        }
        if SubagentRules.anyStuck(subagents) {
            let count = subagents.values.reduce(0) { $0 + $1.filter { $0.status.isStuck }.count }
            lines.insert(count == 1 ? "1 subagent may be stuck" : "\(count) subagents may be stuck", at: 0)
        }
        state.tooltip = lines.joined(separator: "\n")
        if memory.pressure == .critical || !leakAlerts.isEmpty {
            state.attention = .critical
        } else if memory.pressure == .warning || sessions.contains(where: { $0.status.isNeedsYou })
                    || SubagentRules.anyStuck(subagents) || anyAccountOnCredits {
            // A subagent that may be stuck is a warning too (the Now tab names it; the switch for the notification
            // does not hide it). So is an account on usage credits: work is being paid for past the plan.
            state.attention = .warning
        }
        if menuBar != state { menuBar = state }
    }

    /// Settings > Appearance > "Colour account badges in the menu bar". Redraws the menu bar item at once.
    /// (Here rather than in Settings/AppModel+Settings.swift because it only changes what this file draws.)
    func setColorAccountBadges(_ on: Bool) {
        updateConfig { $0.colorAccountBadges = on }
        updateMenuBar(now: Date())
    }

    // MARK: - Memory pressure events

    /// The kernel tells us when pressure changes, so the screen and the alerts catch up without waiting for
    /// the next tick. It never sends a notification itself: the event is not reliable (it does not arrive for a
    /// level that was already there at launch, and may not be delivered at all), and a second source of alerts
    /// would double them. The alert comes from the polled level, see `checkPressureAlert`.
    func installMemoryPressureSource() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            // Memory got tighter: hand Keel's own free malloc pages back to macOS (cheap; off the main thread).
            if let event = self.pressureSource?.data, !event.isDisjoint(with: [.warning, .critical]) {
                DispatchQueue.global(qos: .utility).async { _ = malloc_zone_pressure_relief(nil, 0) }
            }
            // One extra tick (coalesced in refreshSoon: a burst of events queues one tick, not one each).
            self.refreshSoon()
        }
        pressureSource = source
        source.resume()
    }

    /// Called from `apply` on every tick with the polled level (the one the screen shows). PressureAlertRules
    /// decides whether it is a new rise worth an alert ("Warn me at" included). The alert is always sent, so a
    /// short spike is never missed. When a memory hold begins about 10 seconds later, its "Agents paused"
    /// notification reuses the same id and replaces this one (see `notifyMemoryPause`), so the person ends
    /// up with one notification, not two.
    /// - pauseJustStarted: a memory hold began in this same tick; its notification already says it.
    func checkPressureAlert(level: Pressure, now: Date, pauseJustStarted: Bool = false) {
        let result = PressureAlertRules.step(state: pressureAlert, level: level, warnAt: config.warnAt, now: now)
        pressureAlert = result.state
        guard let alert = result.alert, !pauseJustStarted else { return }
        notifyPressure(alert)
    }

    /// Memory pressure notification. When leftovers exist the body says how much they could free and a
    /// "Review leftovers" action opens the panel; nothing is ever stopped from the notification itself.
    /// The ids are per level ("pressure-warning", "pressure-critical") so a getting-tight banner never
    /// replaces or hides a very-tight one. The rule has already applied the cooldown, so the Notifier gets 0.
    private func notifyPressure(_ alert: PressureAlert) {
        let critical = alert == .veryTight
        let id = AppModel.pressureNotificationId(critical: critical)
        let title = critical ? "Memory is very tight" : "Memory is getting tight"
        let freeable = report.staleLeftoverBytes
        if freeable > 0 {
            platform.notifyLeftovers(id: id, title: title,
                                     body: "Agents left things running that use \(Fmt.bytes(freeable)). Review them in Keel.", cooldown: 0)
        } else {
            let body = critical
                ? "Your Mac is short on memory. Open Keel to see what is using it."
                : "Open Keel to see which agents and apps use the most."
            platform.notify(id: id, title: title, body: body, cooldown: 0)
        }
    }

    /// The notification id for a memory level. The memory hold's notification uses it too, so it replaces the
    /// alert for the same level instead of adding a second banner.
    static func pressureNotificationId(critical: Bool) -> String {
        critical ? "pressure-critical" : "pressure-warning"
    }
}
