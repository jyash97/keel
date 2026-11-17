// NowViewModel.swift
// Layer: Features (view model for the "Now" tab).
// Turns raw state from AppModel into display-ready values: usage-limit rows, session rows, cleanup rows.
// All text formatting happens here so the SwiftUI views stay dumb.
import Foundation
import Combine
import KeelCore

struct LimitRowModel: Identifiable {
    var id: String
    var title: String
    /// The same monogram the menu bar shows next to this account's number.
    var badge: AgentBadge
    /// Profile colour index, nil for Codex.
    var colorIndex: Int?
    /// "resets 2:00 pm", "as of 12 min ago" (when the numbers are old) or "5-hour reset since 2:00 pm".
    var subtitle: String
    var weekFraction: Double
    var fiveFraction: Double
    /// "41% of 5-hour \u{00B7} 58% of week": the number leads, the word says which window it is. A window
    /// Keel has no number for is left out. Empty when neither is known.
    var usageLine: String
    /// The tighter of the two windows decides the colour of the line (neutral until 70%, amber, red at 90%).
    var usageTone: Tone
    var weekTone: Tone
    var fiveTone: Tone
    /// "Reset early · today 16:40" for 24 hours after Keel noticed an early reset of this account; else nil.
    var resetNote: String?
}

enum SessionDot {
    case needsYou
    case working
    case idle
}

struct SessionRowModel: Identifiable {
    var id: Int32
    var pid: Int32
    var name: String
    var subtitle: String
    var dot: SessionDot
    /// "Needs you" / "Working" / "Idle for 12 min": the word that goes with the dot, so colour never stands alone.
    var statusWord: String
    var contextText: String?
    var contextFraction: Double?
    var contextTone: Tone
    /// Colour index of the account this session runs under (shown as a small dot before the second
    /// line). nil with a single account, or when the session belongs to none of them.
    var accountColorIndex: Int?
}

struct CleanupRowModel {
    /// SF Symbol name for the icon tile.
    var icon: String
    var title: String
    var subtitle: String
    var buttonLabel: String
}

/// One line of the "Memory" block on the Now tab: an issue, with the Memory tab section it opens.
struct MemoryNoteRowModel: Identifiable {
    var id: String
    /// SF Symbol name for the icon tile.
    var icon: String
    var title: String
    var subtitle: String
    /// The Memory tab section to scroll to ("idle", "leftovers" or "overview").
    var target: String
}

/// One line of the "Paused near a limit" block: who is paused and why, with a Resume button.
struct LimitPauseRowModel: Identifiable {
    var id: String
    /// "Claude · Work", "Codex", "Claude · dunder".
    var title: String
    /// "5-hour at 91%, back at 2:00 pm", "$5.20 of $5 budget".
    var detail: String
    /// The button: "Resume" for a limit pause, "Resume now" for a memory pause.
    var action: String = "Resume"
}

/// One permission request in the "Waiting for you" block: who asks, what, and what the buttons do.
struct AskRowModel: Identifiable {
    var id: String
    /// "Claude Code \u{00B7} api".
    var who: String
    /// "wants to run", "wants to edit src/main.swift".
    var action: String
    /// The command or the target, in full (a few lines); empty when there is nothing more to say.
    var detail: String
    /// True for a command: drawn in a monospaced font.
    var monospaced: Bool
    /// False when no running session could be matched: there is no terminal to jump to.
    var hasTerminal: Bool
}

/// The one-time card at the top of the Now tab after the Mac slept while an agent was working.
struct SleepNoticeCardModel {
    var title: String
    var body: String
    /// The text button that opens Settings > Mac (lid-closed mode); nil on a Mac without a battery (no lid) or
    /// when lid-closed mode is already on.
    var lidButton: String? = AwakeRules.lidButton
}

/// The one-time "Lid check" card at the top of the Now tab after the lid was closed during something worth
/// checking (see AppModel+LidCheck.swift).
struct LidCheckCardModel {
    var verdict: LidCheckVerdict
    var title: String
    /// "Passed", "Didn't hold", "Couldn't tell": always next to the dot.
    var word: String
    /// "Lid closed 1 h 12 min. Your Mac stayed awake and Claude Code in orbit kept working."
    var summary: String
    /// The reason and fix after a failure; nil otherwise.
    var detail: String?
    /// The text button that opens Settings > Mac, only when the fix is there.
    var settingsButton: String?
}

final class NowViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    /// Whether the "N idle sessions" group is open. Stored in `PanelUIState` so it survives the
    /// panel closing; changing it tells SwiftUI to re-render this screen.
    var idleExpanded: Bool {
        get { app.panelUI.idleExpanded }
        set {
            objectWillChange.send()
            app.panelUI.idleExpanded = newValue
        }
    }

    /// The wording and taps of the "Name this account" card (shared with Settings > Accounts).
    private let naming: SetupNaming

    /// The one-time "Help improve Keel?" card (opt-in usage stats). NowView draws it from this.
    let analytics: AnalyticsViewModel

    init(app: AppModel) {
        self.app = app
        self.naming = SetupNaming(app: app)
        self.analytics = AnalyticsViewModel(app: app)
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Subtitle

    /// The one plain line under the top of the tab.
    var subtitle: String { PanelTab.now.subtitle ?? "" }

    // MARK: - Limits

    var limitRows: [LimitRowModel] {
        let now = Date()
        // Same order, names and badges as the menu bar (see UsageProviders).
        return app.usageProviders.map {
            makeRow(title: $0.name, badge: $0.badge, colorIndex: $0.colorIndex, limits: $0.limits, now: now,
                    resetNote: app.limitResetNote(for: $0, now: now))
        }
    }

    private func makeRow(title: String, badge: AgentBadge, colorIndex: Int?, limits: ProfileLimits,
                         now: Date, resetNote: String?) -> LimitRowModel {
        let week = limits.weekly
        let five = limits.fiveHour
        let weekPercent = week?.effectivePercent(now: now) ?? 0
        let fivePercent = five?.effectivePercent(now: now) ?? 0

        var subtitle: String
        if now.timeIntervalSince(limits.asOf) > 600 {
            subtitle = "as of \(Fmt.relative(from: limits.asOf, now: now))"
        } else if let five = five {
            if five.hasReset(now: now), let at = five.resetsAt {
                subtitle = "5-hour reset since \(Fmt.clock(at))"
            } else if let at = five.resetsAt {
                subtitle = "5-hour resets \(Fmt.clock(at))"
            } else {
                subtitle = "5-hour window"
            }
            // The weekly reset matters as much: "5-hour resets 2:00 pm · week resets Thu".
            if let week = week, let at = week.resetsAt, !week.hasReset(now: now) {
                subtitle += " \u{00B7} week resets \(Fmt.weekday(at))"
            }
        } else if let week = week, let at = week.resetsAt {
            subtitle = week.hasReset(now: now) ? "week reset since \(Fmt.weekday(at))" : "resets \(Fmt.weekday(at))"
        } else {
            subtitle = ""
        }

        var parts: [String] = []
        if five != nil { parts.append("\(Int(fivePercent.rounded()))% of 5-hour") }
        if week != nil { parts.append("\(Int(weekPercent.rounded()))% of week") }
        let weekTone = Tone.forPercent(weekPercent)
        let fiveTone = Tone.forPercent(fivePercent)

        return LimitRowModel(
            id: limits.profileDir, title: title, badge: badge, colorIndex: colorIndex, subtitle: subtitle,
            weekFraction: weekPercent / 100, fiveFraction: fivePercent / 100,
            usageLine: parts.joined(separator: " \u{00B7} "),
            usageTone: Self.tighter(fiveTone, weekTone),
            weekTone: weekTone, fiveTone: fiveTone,
            resetNote: resetNote)
    }

    /// Red beats amber beats neutral (the order of the thresholds, so the line is never calmer than its worst number).
    private static func tighter(_ a: Tone, _ b: Tone) -> Tone {
        func rank(_ t: Tone) -> Int { t == .crit ? 2 : (t == .warn ? 1 : 0) }
        return rank(a) >= rank(b) ? a : b
    }

    /// True while Claude Code is on this Mac (a Claude folder exists) and none of its folders has Show limits and
    /// status on: the hint then comes with a "Turn on" button. A Codex-only Mac has no Claude folder: no button.
    var limitsHintNeedsTurnOn: Bool {
        !app.profiles.isEmpty && !app.profiles.contains(where: { $0.isConnected })
    }
    /// The label of that button.
    var limitsHintButton: String { AccountText.turnOn }
    /// "Turn on": the same confirm card as the account row's switch (what it adds is on that card).
    func turnOnLimits() { app.requestTurnOnLimitsAndStatus() }

    /// One calm sentence under the limits group, or nil.
    var limitsHint: String? {
        let now = Date()
        // No Claude folder on this Mac (Codex only): there are no Claude limits to wait for.
        if app.profiles.isEmpty { return nil }
        if limitsHintNeedsTurnOn {
            // Also true for a Codex-only user, who already has a row: Claude's limits are what is missing.
            return "Claude limits are not shown yet."
        }
        if app.claudeLimits.isEmpty {
            return "Limits appear after Claude's next reply."
        }
        // The tightest Claude account decides (filled badge = Claude Code), so the hint does not
        // flip whenever another profile happens to update.
        let claudeProviders = app.usageProviders.filter { $0.badge.style == .filled }
        var tightest: (provider: UsageProvider, resets: Date, percent: Double)?
        for provider in claudeProviders {
            guard let five = provider.limits.fiveHour, !five.hasReset(now: now), let resets = five.resetsAt else { continue }
            let percent = five.effectivePercent(now: now)
            if percent >= 90, tightest == nil || percent > tightest!.percent {
                tightest = (provider: provider, resets: resets, percent: percent)
            }
        }
        if let tight = tightest {
            let left = Fmt.duration(tight.resets.timeIntervalSince(now))
            if claudeProviders.count > 1 {
                return "\(tight.provider.name): 5-hour limit nearly used; it resets in \(left)."
            }
            return "Claude's 5-hour limit is nearly used; it resets in \(left)."
        }
        return nil
    }

    // MARK: - Sessions

    /// The name of the profile a Claude Code session runs in. The account that owns the folder comes
    /// first (its name is the one the user edits in Settings > Accounts), then the profile's own label.
    private func profileLabel(for session: AgentSession) -> String? {
        guard session.kind == .claudeCode else { return nil }
        let dir = session.configDir ?? app.paths.defaultClaudeDir
        if let account = app.account(for: session) { return account.label }
        return app.profiles.first { $0.dir == dir }?.label
            ?? ProfileDiscovery.defaultLabel(forDir: dir, home: app.paths.home)
    }

    private func row(for session: AgentSession) -> SessionRowModel {
        var tool = session.kind.label
        if let profile = profileLabel(for: session) { tool += " · \(profile)" }
        // With several accounts, the account decides the dot (and names a Codex session, which has no
        // profile label of its own).
        var accountColorIndex: Int? = nil
        var accountName: String? = nil
        if app.accounts.count > 1, let account = app.account(for: session) {
            accountColorIndex = account.colorIndex
            accountName = account.label
            if session.kind == .codex { tool += " · \(account.label)" }
        }

        // "Claude Code · Default · iTerm2 · feat/login · 2 h 5 m": the host app, branch and running time
        // tell apart two sessions in the same folder. When the first line shows the session's name
        // instead of the folder, the folder leads this line so it is not lost.
        let details = app.sessionDetails[SessionActivity.key(pid: session.pid, startSec: session.startSec)]
        let started = Date(timeIntervalSince1970: TimeInterval(session.startSec))
        let lead: String? = details?.title == nil ? nil : session.folderName
        var subtitle = SessionLabelRules.subtitle([lead, tool, session.host, details?.branch,
                                                   Fmt.duration(Date().timeIntervalSince(started))])
        var dot = SessionDot.idle
        var word = "Idle"
        switch session.status {
        case .needsYou(let text):
            dot = .needsYou
            word = "Needs you"
            // The message replaces the usual line, but the folder stays in front when the first line
            // shows the session's name instead of it (so two sessions in different folders can be told apart).
            // The account dot is drawn before this line, so the account's name goes in the text too
            // (the dot is never the only signal).
            var front = lead.map { $0 + " \u{00B7} " } ?? ""
            if let name = accountName { front += name + " \u{00B7} " }
            subtitle = front + Self.shortenAtWord(text, limit: max(40, 160 - front.count))
        case .working:
            dot = .working
            word = "Working"
            // A Codex command that is running says so ("Running a command").
            if let note = session.statusNote { subtitle = note + " · " + subtitle }
        case .idle:
            dot = .idle
            word = Self.idleWord(seconds: idleSeconds(for: session, now: Date()))
            // A Codex turn that ended says so ("Finished · your turn").
            if let note = session.statusNote { subtitle = note + " · " + subtitle }
        }
        // Session limits: a session that Keel has paused says so first (words, no new colour).
        if app.limitPause(for: session) != nil { subtitle = "Paused near a limit \u{00B7} " + subtitle }
        // A permission request of this session is in the "Waiting for you" block: the row says so instead of the generic line.
        // Not for a question the agent asks: that is answered in the terminal, so the row keeps saying so.
        if case .needsYou = session.status, !session.asksQuestion, app.askPending(forSessionPid: session.pid) != nil {
            subtitle = AskText.rowPointer
        }
        return SessionRowModel(
            id: session.pid, pid: session.pid,
            name: Self.shortName(SessionLabelRules.titleLine(name: details?.title, folder: session.folderName)),
            subtitle: subtitle, dot: dot,
            statusWord: word,
            contextText: session.contextPercent.map { "\(Int($0.rounded()))% context" },
            contextFraction: session.contextPercent.map { min(max($0 / 100, 0), 1) },
            contextTone: Tone.forPercent(session.contextPercent ?? 0),
            accountColorIndex: accountColorIndex)
    }

    /// How long a session has been idle: the time of the hook event that said so, else the quiet clock the
    /// idle list uses (only sessions idle for the whole threshold are in it). nil when neither is known.
    private func idleSeconds(for session: AgentSession, now: Date) -> Int? {
        if let since = session.statusSince { return max(0, Int(now.timeIntervalSince(since))) }
        return app.idleItems.first { $0.pid == session.pid && $0.startSec == session.startSec }?.idleSeconds
    }

    /// "Idle", "Idle for 12 min", "Idle for 2 h 5 min", "Idle for 3 days". Under a minute (or unknown) it is just "Idle".
    static func idleWord(seconds: Int?) -> String {
        guard let total = seconds, total >= 60 else { return "Idle" }
        let minutes = total / 60
        if minutes < 60 { return "Idle for \(minutes) min" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "Idle for \(hours) h" : "Idle for \(hours) h \(rest) min"
        }
        let days = hours / 24
        return "Idle for \(days) \(days == 1 ? "day" : "days")"
    }

    /// A session name for the Now tab's headline, cut to 32 characters so the state word after it ("Needs
    /// you") is never the part that gets cut.
    static func shortName(_ text: String) -> String {
        let limit = 32
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "\u{2026}"
    }

    /// Cuts `text` to at most `limit` characters on a word boundary and adds "…" when it was cut.
    /// Claude's message can be 300 characters; the row wraps to 3 lines, so a long one is
    /// shortened here instead of being clipped mid-word by the view.
    static func shortenAtWord(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = String(text.prefix(limit))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            return String(cut[cut.startIndex..<space]) + "…"
        }
        return cut + "…"
    }

    /// Oldest session first. A fixed order keeps rows from swapping places on every refresh
    /// (sorting by memory made two similar sessions trade places every couple of seconds).
    private var orderedSessions: [AgentSession] {
        app.sessions.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
    }

    var needsYouRows: [SessionRowModel] {
        orderedSessions.filter { $0.status.isNeedsYou }.map { row(for: $0) }
    }

    var workingRows: [SessionRowModel] {
        orderedSessions.filter { $0.status == .working }.map { row(for: $0) }
    }

    var idleRows: [SessionRowModel] {
        orderedSessions.filter { $0.status == .idle }.map { row(for: $0) }
    }

    var hasSessions: Bool { !app.sessions.isEmpty }

    /// "1 needs you · 2 working · 3 idle" (zero counts are left out).
    var sessionSummary: String {
        var parts: [String] = []
        if !needsYouRows.isEmpty { parts.append("\(needsYouRows.count) \(needsYouRows.count == 1 ? "needs" : "need") you") }
        if !workingRows.isEmpty { parts.append("\(workingRows.count) working") }
        if !idleRows.isEmpty { parts.append("\(idleRows.count) idle") }
        return parts.joined(separator: " · ")
    }

    var idleDisclosureTitle: String {
        let n = idleRows.count
        return "\(n) idle \(n == 1 ? "session" : "sessions")"
    }

    // MARK: - Memory (what needs a look on the Memory tab)

    /// One line per issue, only when present: things quiet for a while, processes left running by agents,
    /// fast-growing sessions. The amount leads each title. Each opens the Memory tab at the right place.
    /// Nothing here stops anything, and nothing is listed when there is nothing to say.
    var memoryRows: [MemoryNoteRowModel] {
        var rows: [MemoryNoteRowModel] = []
        let now = Date()

        let summary = IdleReportRules.summary(items: app.idleItems, docker: app.docker, now: now)
        if let line = IdleReportRules.summaryLine(summary, thresholdSeconds: app.config.idleThresholdSeconds) {
            // When only containers are quiet, the "quiet" section is empty: open the Docker section instead.
            let onlyContainers = summary.count == summary.containerCount
            rows.append(MemoryNoteRowModel(
                id: "idle", icon: "moon.zzz", title: line,
                subtitle: onlyContainers ? "Containers, doing nothing" : "Still open, but doing nothing",
                target: onlyContainers ? "docker" : "idle"))
        }
        let stale = app.report.staleLeftovers
        if !stale.isEmpty {
            rows.append(MemoryNoteRowModel(
                id: "leftovers", icon: "cpu",
                title: "\(Fmt.bytes(app.report.staleLeftoverBytes)) \u{00B7} \(stale.count) \(stale.count == 1 ? "process" : "processes") left running by agents",
                subtitle: "Idle and no longer needed", target: "leftovers"))
        }
        for alert in app.leakAlerts {
            rows.append(MemoryNoteRowModel(
                id: "leak:\(alert.pid)", icon: "chart.line.uptrend.xyaxis",
                title: "\(Fmt.bytes(alert.growthBytes)) \u{00B7} \(alert.kind.label) in \(alert.name) grew in 10 min",
                subtitle: "Now using \(Fmt.bytes(alert.currentBytes))", target: "overview"))
        }
        return rows
    }

    // MARK: - Cleanup

    private static let worktreeIcon = "arrow.triangle.branch"

    /// The one cleanup suggestion, as one sentence with the amount first ("1.4 GB · 3 old worktrees you can
    /// remove"). nil once a scan found nothing old: the block is then left out instead of saying "none".
    /// Before the first scan it is a row with a button, so the tab can be found and started from here.
    var worktreeRow: CleanupRowModel? {
        guard app.hasScannedWorktrees else {
            return CleanupRowModel(icon: Self.worktreeIcon, title: "Old copies of your projects",
                                   subtitle: "Not checked yet", buttonLabel: "Check now")
        }
        let stale = app.worktrees.stale
        if stale.isEmpty { return nil }
        let bytes = stale.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        let noun = stale.count == 1 ? "old worktree" : "old worktrees"
        let sentence = "\(stale.count) \(noun) you can remove"
        let title: String
        if app.isSizingWorktrees && bytes == 0 {
            title = sentence
        } else {
            title = "\(Fmt.bytes(bytes)) \u{00B7} \(sentence)"
        }
        return CleanupRowModel(icon: Self.worktreeIcon, title: title,
                               subtitle: "Merged, or untouched for a while", buttonLabel: "Review")
    }

    // MARK: - Slept while working

    /// The card's "Lid-closed mode…" button: Settings, scrolled to the Mac section.
    func openLidSettings() { app.openSettings(section: .mac) }

    /// The card shown after the Mac slept while Agent Awake was on and a session was working; nil
    /// when there is nothing to show (or it was dismissed).
    var sleepNotice: SleepNoticeCardModel? {
        guard let notice = app.sleepNotice else { return nil }
        let offerLid = app.lastPower.batteryPercent != nil && !app.config.lidModeEnabled
        return SleepNoticeCardModel(title: notice.title, body: notice.body,
                                    lidButton: offerLid ? AwakeRules.lidButton : nil)
    }

    // MARK: - Lid check

    /// The card shown after a lid-closed period was checked; nil when there is nothing to show (or it was dismissed).
    var lidCheckCard: LidCheckCardModel? {
        guard let result = app.lidCheckNotice else { return nil }
        return LidCheckCardModel(verdict: result.verdict, title: LidCheckText.cardTitle,
                                 word: LidCheckText.word(result.verdict),
                                 summary: LidCheckText.summary(result),
                                 detail: LidCheckText.detail(result),
                                 settingsButton: LidCheckText.offersSettings(result) ? LidCheckText.settingsButton : nil)
    }

    func dismissLidCheck() { app.dismissLidCheckNotice() }

    // MARK: - Paused near a limit (Session limits)

    var limitPauseRows: [LimitPauseRowModel] {
        app.limitPauses.map { LimitPauseRowModel(id: $0.id, title: $0.title, detail: $0.detail) }
    }

    /// The heading of the block.
    var limitPauseTitle: String { "Paused near a limit" }

    /// The one line under the block: the agent already ended its turn, so Resume alone does not restart it.
    var limitPauseHint: String { "After Resume, send the agent a message to continue." }

    /// Resume: removes the pause, so the agent's next prompt or tool call is allowed again.
    func resumePause(id: String) { app.resumeLimitPause(id: id) }

    // MARK: - Waiting for you (permission requests, "Answer permission prompts in Keel")

    var askHeading: String { AskText.blockTitle }
    var askHint: String { AskText.blockHint }

    var askRows: [AskRowModel] {
        app.askRequests.map { item in
            let summary = item.request.summary
            return AskRowModel(id: item.id, who: "\(item.agentLabel) \u{00B7} \(item.folder)", action: summary.action,
                               detail: summary.detail, monospaced: summary.monospaced,
                               hasTerminal: item.sessionPid != nil)
        }
    }

    func allowAsk(id: String) { app.answerAsk(id: id, answer: .allow, place: .panel) }
    func denyAsk(id: String) { app.answerAsk(id: id, answer: .deny, place: .panel) }
    func answerAskInTerminal(id: String) { app.answerAskInTerminal(id: id) }

    // MARK: - Agents paused for memory ("Pause agents when memory is tight")

    /// The heading of the block.
    var memoryPauseHeading: String { "Paused for memory" }

    /// One row while Keel holds the working agents: "Agents paused · memory is very tight" over "They carry on
    /// by themselves when memory frees up.", with a Resume now button. nil when nothing is held.
    var memoryPauseRow: LimitPauseRowModel? {
        guard let status = app.memoryPause else { return nil }
        return LimitPauseRowModel(id: "memory", title: MemoryPauseText.title(status), detail: MemoryPauseText.detail,
                                  action: "Resume now")
    }

    /// The line under the block: how many working sessions are on hold (when known), and what a hold cannot do.
    var memoryPauseHint: String {
        var parts: [String] = []
        if let held = MemoryPauseText.held(count: app.heldSessionCount) { parts.append(held) }
        if let frozen = MemoryPauseText.frozen(count: app.frozenCommandCount) { parts.append(frozen) }
        parts.append(MemoryPauseText.limitNote)
        return parts.joined(separator: " ")
    }

    /// Resume now: the agents go on at once; Keel will not hold them again until memory was fine for 30 seconds.
    func resumeMemoryPause() { app.resumeMemoryPause() }

    // MARK: - Name your current setup

    /// The card at the top of the Now tab: the next account whose name Keel chose and the user has not
    /// decided; nil when there is none (or each was set aside with "Later" until the next launch).
    var nameCard: NameSetupCardModel? { naming.nowCard() }

    func saveSetupName(_ id: String, name: String) { naming.save(accountId: id, name: name) }
    func postponeSetupName(_ id: String) { naming.later(accountId: id) }

    // MARK: - Intents

    func dismissSleepNotice() {
        app.dismissSleepNotice()
    }

    func toggleIdleExpanded() {
        idleExpanded.toggle()
    }

    func jump(pid: Int32) {
        app.jumpToSession(pid: pid)
    }

    /// A Memory line: open the Memory tab at its section.
    func openMemory(target: String) {
        app.showMemorySection(target)
    }

    /// "Review" / "Check now": switch to the Cleanup tab (the `workspace` case) and scan if it never ran.
    func openWorkspace() {
        app.selectedTab = .workspace
        if !app.hasScannedWorktrees && !app.isScanningWorktrees { app.scanWorkspace() }
    }
}
