// AppModel+MenuBar.swift
// Layer: Features. What the menu bar item shows (`updateMenuBar`: the mode, the badges of the account in use only (its
// Claude and its Codex, owner's decision 3; in its account colour with two or more accounts, `setColorAccountBadges`),
// the tooltip (what waits for the person first, from any account, then why Keel may not be able to tell them, then the
// numbers, a line per account on usage credits or paused by Keel) and the attention mark (amber while anything waits
// for the person, from any account)) and the memory pressure notification. The notification is decided from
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
        let providers = usageProviders
        // Only the account in use (owner's decision 3): its Claude badge and its Codex badge, never "+N". Another
        // account shows up only when it needs the person (the mark and the first tooltip line, below).
        let shown = menuBarProviders(providers)
        state.usages = shown.map { p in
            let percent = p.headlinePercent(now: now)
            // An account colour tells accounts apart, so it is used only with two or more accounts (the rule's "two
            // Claude badges side by side" became "two accounts" when the menu bar started showing one account).
            let color = MenuBarUsage.badgeColorIndex(style: p.badge.style, colorIndex: p.colorIndex,
                                                     accountsToTellApart: config.accounts.count,
                                                     enabled: config.colorAccountBadges)
            return MenuBarUsage(badge: p.badge, percent: percent, tone: Tone.forPercent(Double(percent)),
                                colorIndex: color)
        }
        state.moreCount = 0
        // A usage row that was reset early in the last 24 hours says so, in words, after its numbers.
        var lines = shown.map { provider -> String in
            let summary = provider.summary(now: now)
            guard let note = limitResetNote(for: provider, now: now) else { return summary }
            return summary + " · " + note
        }
        // An account carrying on past a limit with usage credits says so, in words ("Claude · Work: on usage credits
        // (≈ $4.20)"), because the icon only changes colour (Usage/AppModel+Spend.swift). Any account: the colour does.
        lines += creditsTooltipLines(providers)
        // The account in use has no Claude login (Keel knows, never guesses): that is why no limits come, so it is said
        // instead of "No limits yet", in any mode (Accounts/AppModel+SignInState.swift).
        if let signIn = signInTooltipLine {
            lines.insert(signIn, at: 0)
        } else if shown.isEmpty && state.mode == .limits {
            lines.insert(noLimitsTooltipLine, at: 0)
        }
        // With several accounts the tooltip also names the active one (colour is not needed for it).
        if showsAccountUI, let active = config.activeAccount {
            lines.insert("Account: \(AccountText.displayName(active))", at: 0)
        }
        // Agents Keel paused near a limit, by account: the badges alone look normal while they wait.
        let accountPauses = limitPauses.filter { $0.sharedFrom == nil && !$0.target.id.hasPrefix("session:") }
        lines += accountPauses.map { limitPauseTitle($0) }
        // Pressure is also written as a word, because the icon alone only changes colour. The same words as the panel
        // header ("Memory is fine", not "normal").
        if memory.total > 0 && (memory.pressure != .normal || state.mode == .memory) {
            lines.insert("\(headerStatusText) · \(headerDetailText)", at: 0)
        }
        if SubagentRules.anyStuck(subagents) {
            let count = subagents.values.reduce(0) { $0 + $1.filter { $0.status.isStuck }.count }
            lines.insert(count == 1 ? "1 subagent may be stuck" : "\(count) subagents may be stuck", at: 0)
        }
        // What needs the person leads, from ANY account, named (decision 3: the mark is how another account shows).
        let gaps = noticeGapLines
        lines.insert(contentsOf: gaps, at: 0)
        let waiting = waitingSessions
        // The line counts the sessions that need an answer; a stuck subagent has its own line above.
        if let line = waitingTooltipLine(waiting.filter { $0.status.isNeedsYou }) { lines.insert(line, at: 0) }
        state.tooltip = lines.joined(separator: "\n")
        if memory.pressure == .critical || !leakAlerts.isEmpty {
            state.attention = .critical
        } else if memory.pressure == .warning || !waiting.isEmpty || !askRequests.isEmpty
                    || SubagentRules.anyStuck(subagents) || anyAccountOnCredits || !accountPauses.isEmpty
                    || noticeProblem != nil {
            // Something waits for the person (a session from any account, a permission request), a subagent may be
            // stuck, an account is on usage credits or held by a limit pause, or Keel could not notify the person.
            state.attention = .warning
        }
        if menuBar != state { menuBar = state }
    }

    /// The badges of the account in use (decision 3): its Claude reading (its own folder or a folder that is part of
    /// it) and the reading of the Codex folder it uses. Before any account exists, the first of each.
    func menuBarProviders(_ providers: [UsageProvider]) -> [UsageProvider] {
        let claude = providers.filter { $0.badge.style == .filled }
        let codex = providers.filter { $0.badge.style == .outlined }
        guard let active = config.activeAccount else { return Array(claude.prefix(1)) + Array(codex.prefix(1)) }
        let activeCodex = AccountRules.codexMatchKey(AccountRules.codexFolder(of: active, defaultCodexHome: paths.defaultCodexDir))
        let mine = claude.first { owningAccount(ofClaudeFolder: $0.limits.profileDir)?.id == active.id }
        // With one account every Codex reading is that account's Codex in use (a CODEX_HOME set in the shell included).
        let myCodex = codex.first { AccountRules.codexMatchKey($0.limits.profileDir) == activeCodex }
            ?? (showsAccountUI ? nil : codex.first)
        return [mine, myCodex].compactMap { $0 }
    }

    /// No numbers for the account in use yet, said as what to expect: the numbers come with Claude's next reply, or never while
    /// Show limits and status is off for that account (its own folders; another account's numbers never stand in).
    private var noLimitsTooltipLine: String {
        let off: Bool
        if let active = config.activeAccount {
            off = !profiles.isEmpty && !limitsOn(for: active)
        } else {
            off = !profiles.isEmpty && !profiles.contains(where: { $0.isConnected })
        }
        return off ? "No limits yet: Show limits and status is off"
            : "No limits yet: they appear after Claude's next reply"
    }

    // MARK: - What waits for the person (the Now tab's "Waiting for you" block and the menu bar)

    /// Every session that needs the person, from every account: a question, a permission prompt or another dialog,
    /// and a session whose subagent may be stuck. Oldest first, like the Now tab.
    var waitingSessions: [AgentSession] {
        let stuckKeys = Set(subagents.filter { $0.value.contains { $0.status.isStuck } }.keys)
        return sessions.filter { $0.status.isNeedsYou || stuckKeys.contains($0.sessionKey) }
            .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
    }

    /// The tooltip's first line: "Claude Code in api needs you (Work)" for one, "3 need you" for more. A permission
    /// request in Keel whose session is not in the list counts too.
    private func waitingTooltipLine(_ waiting: [AgentSession]) -> String? {
        let pids = Set(waiting.map { $0.pid })
        let extra = askRequests.filter { ask in ask.sessionPid.map { !pids.contains($0) } ?? true }.count
        let count = waiting.count + extra
        let single = count == 1 ? waiting.first : nil
        return NoticeGaps.waitingLine(count: count,
                                      single: single.map { NoticeNames.session($0, title: sessionDetails[$0.sessionKey]?.title) },
                                      accountName: single.flatMap { accountName(of: $0) })
    }

    /// The menu bar's words for what keeps Keel from telling the person (the Now tab draws the same three as lines at
    /// its top): notifications that cannot reach them, folders where Keel can't see "needs you", and folders whose
    /// question entry is missing.
    var noticeGapLines: [String] {
        var lines: [String] = []
        if let problem = noticeProblem { lines.append(problem.title + ": " + problem.message) }
        for profile in needsYouBlindSpots {
            lines.append(NoticeGaps.blindSpotTitle(name: claudeAccountName(forFolder: profile.dir)))
        }
        for dir in questionHookProblems.keys.sorted() {
            lines.append(NoticeGaps.questionHookTitle(name: claudeAccountName(forFolder: dir)))
        }
        for group in sameLoginWarnings.groups {
            lines.append(SameLoginRules.tooltipLine(labels: group.map { AccountText.displayName($0) }))
        }
        return lines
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
        // Through `notice(...)` (decision 5): very tight is Right away, getting tight is Later (silent, summed up, held
        // at night), and either is taken back once memory is fine again.
        if freeable > 0 {
            notice(id: id, title: title,
                   body: "Agents left things running that use \(Fmt.bytes(freeable)). Review them in Keel.",
                   category: .leftovers)
        } else {
            let body = critical
                ? "Your Mac is short on memory. Open Keel to see what is using it."
                : "Open Keel to see which agents and apps use the most."
            notice(id: id, title: title, body: body)
        }
    }

    /// The notification id for a memory level. The memory hold's notification uses it too, so it replaces the
    /// alert for the same level instead of adding a second banner.
    static func pressureNotificationId(critical: Bool) -> String {
        critical ? "pressure-critical" : "pressure-warning"
    }
}
