// NowViewModel.swift
// Layer: Features (view model for the "Now" tab).
// Turns raw state from AppModel into display-ready values: one card per account (meters, limit controls, daily
// usage, its sessions), other sessions, and the "Worth a look" lines.
// All text formatting happens here so the SwiftUI views stay dumb.
import Foundation
import Combine
import KeelCore

enum SessionDot {
    case needsYou
    case working
    case idle
}

struct SessionRowModel: Identifiable {
    var id: Int32
    var pid: Int32
    var name: String
    /// "feat/login \u{00B7} 2 h 5 m" (branch and age). The host app is in `help`, not here.
    var subtitle: String
    /// The tooltip of the row's jump button: "Running in iTerm2. Bring its terminal to the front".
    var help: String
    var dot: SessionDot
    /// "Needs you" / "Asking you a question" / "Working" / "Idle for 12 min": the word that goes with the dot, so
    /// colour never stands alone.
    var statusWord: String
    var contextText: String?
    var contextFraction: Double?
    var contextTone: Tone
    /// What this conversation has used: "$3.10 of $5" with a bar when a budget is set, else "$3.10" / "1.2M tokens".
    var amountText: String?
    var amountFraction: Double?
    var amountTone: Tone = .neutral
    /// The id of the pause that holds THIS conversation because it reached its budget (Resume lifts it); nil otherwise.
    var budgetPauseId: String?
    /// "2 subagents working" or "1 subagent may be stuck \u{00B7} 14 min"; nil when the session has no subagent.
    var subagentLine: String? = nil
    /// True when one of them may be stuck: the line is drawn in the warning tone (and says so in words).
    var subagentStuck = false
    /// One line per subagent (type, running for, last step, current tool): the row's tooltip and VoiceOver text.
    var subagentDetails: [String] = []
    /// False when this session's question is already in the "Waiting for you" block (Allow is the primary action
    /// there): its Jump button is then drawn as a secondary one, so the screen has one clear primary action.
    var jumpIsPrimary = true
    /// "Using your 5-hour limit fast · 18% in 15 min" (amber) or "At this pace the 5-hour limit runs out around 3:40 pm"
    /// (red) while this session uses tokens fast (Usage/AppModel+Spend.swift); nil otherwise. A stuck subagent's line
    /// wins the slot: the row shows at most one of the two.
    var burnLine: String? = nil
    /// `.warn` or `.crit` with a burn line, nil without one (the row crossfades when it changes).
    var burnTone: Tone? = nil

    /// The one extra line under the subtitle: a stuck subagent first, then the burn line, then "2 subagents working".
    var extraLine: (text: String, tone: Tone)? {
        if subagentStuck, let line = subagentLine { return (text: line, tone: Tone.warn) }
        if let line = burnLine { return (text: line, tone: burnTone ?? Tone.warn) }
        if let line = subagentLine { return (text: line, tone: Tone.neutral) }
        return nil
    }
}

/// The line under an account's meters when it is not simply on its plan: near a limit (amber), carrying on with usage
/// credits (amber, with a small credit symbol), or stopped (red). The words always carry the meaning.
struct PlanLineModel: Equatable {
    var text: String
    var tone: Tone
    var showsCreditsSymbol: Bool
}

/// One of the two meter lines of an account card: "41%" "5-hour" [bar with a tick] "resets 2:00 pm".
struct AccountMeterModel: Identifiable {
    var id: String
    /// "5-hour" or "week".
    var window: String
    /// "41%": the number leads.
    var percentText: String
    var fraction: Double
    /// Neutral until 70 %, amber, red from 90 %.
    var tone: Tone
    /// The level Keel pauses at (0 ... 1), nil when pausing is off for this window.
    var pauseAt: Double?
    /// "resets 2:00 pm", "back at 2:00 pm" (this window holds a pause), "reset since 2:00 pm", or "".
    var resetText: String
    /// What VoiceOver reads for the whole line.
    var spoken: String
}

/// One account on the Now tab: its meters, the two limit controls, its daily usage and its sessions.
struct AccountCardModel: Identifiable {
    /// The pause target id ("claude:/Users/me/.claude", "codex:/Users/me/.codex").
    var id: String
    var isCodex: Bool
    /// "Claude \u{00B7} Work", "Codex".
    var name: String
    /// The usage history's key for this account (`UsageHistoryRules.accountKey`: folders that share one login share
    /// the key), which is the id of its `UsageChartModel`.
    var usageKey: String
    var badge: AgentBadge
    var colorIndex: Int?
    var meters: [AccountMeterModel]
    /// "As of 12 min ago" when the numbers are older than 10 minutes.
    var staleNote: String?
    /// "Reset early \u{00B7} today 16:40" for 24 hours after an early reset; else nil.
    var resetNote: String?
    /// "Claude limits are not shown yet." / "Limits appear after Claude's next reply."; nil when there are meters.
    var hint: String?
    /// True with the first hint: the card then shows a "Turn on" button and no controls.
    var offersTurnOn: Bool
    /// The pause that holds the whole account (Resume lifts it); nil when it is not paused.
    var pauseId: String?
    /// While paused: why and until when, also for a session started after the account went over the line
    /// ("Paused at 91% of the 5-hour limit, back at 4:10 pm. New sessions wait too; after Resume, send the agent
    /// a message to continue.").
    var pauseNote: String?
    /// The pause level and budget line. The settings are shared by every account, so the line is drawn once per
    /// tool: on the first Claude card and the first Codex card that can show it, not repeated on every card.
    var showsControls: Bool
    var pauseLabel: String
    var pauseEntries: [InlineMenuEntry]
    var budgetLabel: String
    var budgetEntries: [InlineMenuEntry]
    /// "On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm", "Stopped at the weekly limit · resets Sat",
    /// "Near the 5-hour limit · 92% used"; nil on the plan, and while Keel itself paused the account (the pause note
    /// says it then).
    var plan: PlanLineModel? = nil
    /// The daily-usage chart of this account (Usage/UsageChartModel.swift), nil when none matches.
    var usage: UsageChartModel?
    var showsUsage: Bool
    var usageExpanded: Bool
    /// Needs-you and working sessions of this account, then its idle ones (folded under "N idle").
    var activeRows: [SessionRowModel]
    var idleRows: [SessionRowModel]
    var idleOpen: Bool
    var idleTitle: String
}

/// Everything under "Your accounts" and "Other sessions".
struct NowAccountsModel {
    var cards: [AccountCardModel]
    /// Sessions with no known account (Gemini, opencode, a folder with no card).
    var otherActive: [SessionRowModel]
    var otherIdle: [SessionRowModel]
    var otherIdleOpen: Bool
    var otherIdleTitle: String
    /// "1 needs you \u{00B7} 2 working \u{00B7} 3 idle" over every session.
    var summary: String
    var hasSessions: Bool
}

/// One line of "Worth a look": the amount first, one line of why, and where it leads.
struct WorthLookRowModel: Identifiable {
    enum Action: Equatable {
        /// Open the Memory tab at this section ("idle", "leftovers", "docker" or "overview").
        case memory(String)
        /// Open the Cleanup tab (and scan when it never ran).
        case cleanup
    }
    var id: String
    /// SF Symbol name for the icon tile.
    var icon: String
    var title: String
    var subtitle: String
    /// "Review", "Check now", or "Fix" (a folder Keel cannot read).
    var button: String
    var action: Action
}

/// One line of the "Paused for memory" block: who is paused and why, with a Resume button.
struct LimitPauseRowModel: Identifiable {
    var id: String
    /// "Agents paused".
    var title: String
    /// "Memory is very tight. They carry on by themselves when memory frees up."
    var detail: String
    /// The button: "Resume now" for a memory pause.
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

    // MARK: - Accounts (limits, controls, daily usage and sessions of each account)

    /// One account card before its rows are built.
    private struct CardShell {
        var id: String
        var isCodex: Bool
        var name: String
        var label: String
        var badge: AgentBadge
        var colorIndex: Int?
        var limits: ProfileLimits?
        var provider: UsageProvider?
        /// A Claude folder whose "Show limits and status" is off: no numbers can come until it is turned on.
        var needsConnect: Bool
    }

    /// Everything under "Your accounts" and "Other sessions": one card per Claude account and per Codex home
    /// (limits, the two controls, daily usage, the account's own sessions) and the sessions that belong to no
    /// account. Cards come from `usageProviders` (same order as the menu bar), then Claude folders that have an
    /// account or a running session but no numbers yet, then Codex homes that have a running session.
    var accounts: NowAccountsModel {
        let now = Date()
        let settings = app.config.sessionLimits
        let sessions = orderedSessions
        let shells = cardShells(sessions: sessions)
        let grouped = NowGrouping.group(sessions: sessions, cardIds: Set(shells.map { $0.id }),
                                        defaultClaudeDir: app.paths.defaultClaudeDir,
                                        defaultCodexHome: app.paths.defaultCodexDir)
        let byPid = Dictionary(sessions.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        func rows(_ pids: [Int32], showTool: Bool) -> [SessionRowModel] {
            pids.compactMap { byPid[$0] }.map { row(for: $0, showTool: showTool, now: now, settings: settings) }
        }
        func split(_ all: [SessionRowModel]) -> (active: [SessionRowModel], idle: [SessionRowModel]) {
            (all.filter { $0.dot == .needsYou } + all.filter { $0.dot == .working }, all.filter { $0.dot == .idle })
        }

        let charts = shells.isEmpty ? [] : app.usageChartModels
        // Claude folders signed in to one login are one account in the usage history (the same map AppModel's chart
        // models use, so a card always finds its chart by key).
        let sharedFolders = app.usageSharedFolders()
        let pauses = app.limitPauses

        var cards: [AccountCardModel] = []
        // The tools (false = Claude, true = Codex) whose card already carries the shared limit controls.
        var controlsShown = Set<Bool>()
        for shell in shells {
            let parts = split(rows(grouped.byCard[shell.id] ?? [], showTool: false))
            let pause = pauses.first { $0.target.id == shell.id }
            let meters = shell.limits.map { Self.meters(limits: $0, pause: pause, settings: settings, now: now) } ?? []
            var hint: String? = nil
            var offersTurnOn = false
            if !shell.isCodex && meters.isEmpty {
                if shell.needsConnect {
                    hint = "Claude limits are not shown yet."
                    offersTurnOn = true
                } else {
                    hint = "Limits appear after Claude's next reply."
                }
            }
            let showsControls = !offersTurnOn && controlsShown.insert(shell.isCodex).inserted
            var staleNote: String? = nil
            if let limits = shell.limits, now.timeIntervalSince(limits.asOf) > 600 {
                staleNote = "As of \(Fmt.relative(from: limits.asOf, now: now))"
            }
            let usageKey = NowGrouping.usageKey(cardId: shell.id, shared: sharedFolders)
            cards.append(AccountCardModel(
                id: shell.id, isCodex: shell.isCodex, name: shell.name,
                usageKey: usageKey,
                badge: shell.badge, colorIndex: shell.colorIndex,
                meters: meters, staleNote: staleNote,
                resetNote: shell.provider.flatMap { app.limitResetNote(for: $0, now: now) },
                hint: hint, offersTurnOn: offersTurnOn,
                pauseId: pause?.id,
                pauseNote: pause.map { Self.pauseNote($0, now: now) },
                showsControls: showsControls,
                pauseLabel: NowGrouping.pauseLabel(settings),
                pauseEntries: NowGrouping.pauseEntries(settings),
                budgetLabel: NowGrouping.budgetLabel(settings, codex: shell.isCodex),
                budgetEntries: NowGrouping.budgetEntries(settings, codex: shell.isCodex),
                // Keel's own pause wins: its note under the header already says why the account is stopped.
                plan: pause == nil ? Self.planLine(app.planStates[usageKey], now: now, calendar: .current) : nil,
                usage: Self.chart(key: usageKey, name: shell.name, in: charts),
                showsUsage: !offersTurnOn,
                usageExpanded: app.panelUI.nowOpen.contains("usage:" + shell.id),
                activeRows: parts.active, idleRows: parts.idle,
                idleOpen: app.panelUI.nowOpen.contains("idle:" + shell.id),
                idleTitle: "\(parts.idle.count) idle"))
        }

        let other = split(rows(grouped.other, showTool: true))
        return NowAccountsModel(cards: cards, otherActive: other.active, otherIdle: other.idle,
                                otherIdleOpen: app.panelUI.nowOpen.contains("idle:other"),
                                otherIdleTitle: "\(other.idle.count) idle",
                                summary: sessionSummary, hasSessions: !sessions.isEmpty)
    }

    private func cardShells(sessions: [AgentSession]) -> [CardShell] {
        var shells: [CardShell] = []
        var seen = Set<String>()
        func add(_ shell: CardShell) {
            if seen.insert(shell.id).inserted { shells.append(shell) }
        }
        let accounts = app.config.accounts
        let defaultClaude = app.paths.defaultClaudeDir
        let defaultCodex = app.paths.defaultCodexDir
        func profile(forDir dir: String) -> ClaudeProfile? {
            let wanted = ProfileDiscovery.normalize(dir)
            return app.profiles.first { ProfileDiscovery.normalize($0.dir) == wanted }
        }
        func owner(ofClaudeDir dir: String) -> Account? {
            AccountRules.account(forClaudeDir: dir, accounts: accounts, defaultClaudeDir: defaultClaude)
        }
        func label(ofClaudeDir dir: String) -> String {
            owner(ofClaudeDir: dir)?.label ?? profile(forDir: dir)?.label
                ?? ProfileDiscovery.defaultLabel(forDir: dir, home: app.paths.home)
        }
        func initial(_ label: String) -> String {
            let letter = label.first.map { String($0).uppercased() } ?? "C"
            return letter == "X" ? "C" : letter
        }
        func claudeShell(dir: String, provider: UsageProvider?) -> CardShell {
            let name = label(ofClaudeDir: dir)
            return CardShell(
                id: NowGrouping.claudeCardId(dir: dir), isCodex: false,
                name: provider?.name ?? "Claude \u{00B7} \(name)", label: name,
                badge: provider?.badge ?? AgentBadge(letter: initial(name), style: .filled),
                colorIndex: provider?.colorIndex ?? owner(ofClaudeDir: dir)?.colorIndex ?? profile(forDir: dir)?.colorIndex,
                limits: provider?.limits, provider: provider,
                needsConnect: profile(forDir: dir).map { !$0.isConnected } ?? false)
        }

        let providers = app.usageProviders
        for provider in providers where provider.badge.style == .filled {
            add(claudeShell(dir: provider.limits.profileDir, provider: provider))
        }
        let sessionCards = Set(sessions.compactMap {
            NowGrouping.cardId(for: $0, defaultClaudeDir: defaultClaude, defaultCodexHome: defaultCodex)
        })
        for found in app.profiles {
            let hasSession = sessionCards.contains(NowGrouping.claudeCardId(dir: found.dir))
            if hasSession || owner(ofClaudeDir: found.dir) != nil { add(claudeShell(dir: found.dir, provider: nil)) }
        }
        // Claude is on this Mac but nothing above matched: one card, so "Turn on" is still offered.
        if !shells.contains(where: { !$0.isCodex }), !app.profiles.isEmpty {
            let wanted = app.config.activeAccount?.claudeDir
            let first = wanted.flatMap { profile(forDir: $0) } ?? app.profiles[0]
            add(claudeShell(dir: first.dir, provider: nil))
        }
        for provider in providers where provider.badge.style == .outlined {
            add(CardShell(id: NowGrouping.codexCardId(home: provider.limits.profileDir), isCodex: true,
                          name: provider.name, label: provider.name, badge: provider.badge, colorIndex: nil,
                          limits: provider.limits, provider: provider, needsConnect: false))
        }
        for session in sessions where session.kind == .codex {
            guard let id = NowGrouping.cardId(for: session, defaultClaudeDir: defaultClaude, defaultCodexHome: defaultCodex),
                  !seen.contains(id) else { continue }
            let name = accounts.count > 1 ? app.account(for: session).map { "Codex \u{00B7} \($0.label)" } ?? "Codex" : "Codex"
            add(CardShell(id: id, isCodex: true, name: name, label: name,
                          badge: AgentBadge(letter: "X", style: .outlined), colorIndex: nil,
                          limits: nil, provider: nil, needsConnect: false))
        }
        return shells
    }

    /// The two meter lines of a card: only the windows Keel has a number for. A window that holds a pause says
    /// when it is back ("back at 2:00 pm"), otherwise when it resets. `pauseAt` is where the tick sits.
    static func meters(limits: ProfileLimits, pause: LimitPause?, settings: SessionLimitSettings,
                       now: Date) -> [AccountMeterModel] {
        var result: [AccountMeterModel] = []
        func add(id: String, window: String, kind: LimitWindowKind, value: LimitWindow?, level: Int, weekly: Bool) {
            guard let value = value else { return }
            let percent = value.effectivePercent(now: now)
            let pauseAt: Double? = settings.enabled && level > 0 ? Double(level) / 100 : nil
            var reset = ""
            if let held = pause?.tripped.first(where: { $0.kind == kind }) {
                reset = held.resetsAt.map { SessionLimitText.back($0, now: now) } ?? "paused"
            } else if let at = value.resetsAt {
                let when = weekly ? Fmt.weekday(at) : Fmt.clock(at)
                reset = value.hasReset(now: now) ? "reset since \(when)" : "resets \(when)"
            }
            let percentText = "\(Int(percent.rounded()))%"
            var spoken = "\(window): \(percentText) used"
            if !reset.isEmpty { spoken += ", \(reset)" }
            if pauseAt != nil { spoken += ", agents pause at \(level)%" }
            result.append(AccountMeterModel(id: id, window: window, percentText: percentText, fraction: percent / 100,
                                            tone: Tone.forPercent(percent), pauseAt: pauseAt, resetText: reset,
                                            spoken: spoken))
        }
        add(id: "five", window: "5-hour", kind: .fiveHour, value: limits.fiveHour, level: settings.fiveHourPercent, weekly: false)
        add(id: "week", window: "week", kind: .weekly, value: limits.weekly, level: settings.weeklyPercent, weekly: true)
        return result
    }

    /// The line under a paused account's header: which window holds it, its number, when it lifts by itself, and that
    /// it holds new sessions too (a session started while the account is over the line is stopped at its first prompt).
    /// "Paused at 91% of the 5-hour limit, back at 4:10 pm. New sessions wait too; after Resume, send the agent a
    /// message to continue." The window the pause itself names speaks (its `kind` and `value`, as in the agent's
    /// sentence and the notification): the weekly one when both are over their line, the used-up one when a window is
    /// at its limit (pause before credits): "Paused: the 5-hour limit is used up, back at 4:10 pm. New sessions wait
    /// too; after Resume, agents go on with credits once you send them a message."
    static func pauseNote(_ pause: LimitPause, now: Date, timeZone: TimeZone = .current) -> String {
        let after = "after Resume, send the agent a message to continue."
        let kind: LimitWindowKind
        switch pause.kind {
        case .fiveHour: kind = .fiveHour
        case .weekly: kind = .weekly
        case .budget: return "Paused. New sessions wait too; " + after
        }
        let window = kind.label.lowercased()
        let usedUp = pause.threshold >= Double(SessionLimitRules.creditsThreshold)
        var text = usedUp ? "Paused: the \(window) limit is used up"
            : "Paused at \(SessionLimitText.percent(pause.value)) of the \(window) limit"
        if let lifts = pause.resetsAt { text += ", " + SessionLimitText.back(lifts, now: now, timeZone: timeZone) }
        if usedUp { return text + ". New sessions wait too; after Resume, agents go on with credits once you send them a message." }
        return text + ". New sessions wait too; " + after
    }

    /// The plan line of a card (SpendText.cardLine), with its tone: amber near a limit and on credits (with the credit
    /// symbol), red when work stopped. nil on the plan.
    static func planLine(_ state: PlanState?, now: Date, calendar: Calendar) -> PlanLineModel? {
        guard let state = state, let text = SpendText.cardLine(state, now: now, calendar: calendar) else { return nil }
        switch state {
        case .plan: return nil
        case .nearLimit: return PlanLineModel(text: text, tone: .warn, showsCreditsSymbol: false)
        case .onCredits: return PlanLineModel(text: text, tone: .warn, showsCreditsSymbol: true)
        case .blocked: return PlanLineModel(text: text, tone: .crit, showsCreditsSymbol: false)
        }
    }

    /// The usage chart that belongs to a card: the model whose id is the card's usage key; failing that (a chart
    /// built for an account the card names differently) the one with the same name.
    static func chart(key: String, name: String, in models: [UsageChartModel]) -> UsageChartModel? {
        models.first(where: { $0.id == key }) ?? models.first(where: { $0.accountName == name })
    }

    // MARK: - Sessions

    /// The Keel limit provider a process kind belongs to (its conversation can be budget-paused); nil otherwise.
    private static func limitProvider(for kind: ProcKind) -> LimitProvider? {
        switch kind {
        case .claudeCode: return .claude
        case .codex: return .codex
        default: return nil
        }
    }

    private func row(for session: AgentSession, showTool: Bool, now: Date, settings: SessionLimitSettings) -> SessionRowModel {
        // "feat/login · 2 h 5 m": the branch and the running time tell apart two sessions in the same folder (the
        // account and the host app are not repeated here: the card names the account, the tooltip the host). When
        // the first line shows the session's name instead of the folder, the folder leads this line so it is not
        // lost. Sessions under "Other sessions" have no card, so their tool leads.
        let details = app.sessionDetails[SessionActivity.key(pid: session.pid, startSec: session.startSec)]
        let started = Date(timeIntervalSince1970: TimeInterval(session.startSec))
        let lead: String? = details?.title == nil ? nil : session.folderName
        let tool: String? = showTool ? session.kind.label : nil
        var subtitle = SessionLabelRules.subtitle([lead, tool, details?.branch, Fmt.duration(now.timeIntervalSince(started))])
        var dot = SessionDot.idle
        var word = "Idle"
        switch session.status {
        case .needsYou(let text):
            dot = .needsYou
            word = session.asksQuestion ? "Asking you a question" : "Needs you"
            // The message replaces the usual line, but the folder stays in front when the first line shows the
            // session's name instead of it (so two sessions in different folders can be told apart).
            let lines = SessionLabelRules.subtitle([lead, tool])
            let front = lines.isEmpty ? "" : lines + " \u{00B7} "
            subtitle = front + Self.shortenAtWord(text, limit: max(40, 160 - front.count))
        case .working:
            dot = .working
            word = "Working"
            // A Codex command that is running says so ("Running a command").
            if let note = session.statusNote { subtitle = note + " \u{00B7} " + subtitle }
        case .idle:
            dot = .idle
            word = Self.idleWord(seconds: idleSeconds(for: session, now: now))
            // A Codex turn that ended says so ("Finished · your turn").
            if let note = session.statusNote { subtitle = note + " \u{00B7} " + subtitle }
        }
        // A permission request of this session is in the "Waiting for you" block: the row says so instead of the generic line,
        // and its Jump steps back to a secondary button (Allow above is the action).
        // Not for a question the agent asks: that is answered in the terminal, so the row keeps saying so.
        var jumpIsPrimary = true
        if case .needsYou = session.status, !session.asksQuestion, app.askPending(forSessionPid: session.pid) != nil {
            subtitle = AskText.rowPointer
            jumpIsPrimary = false
        }
        let amount = NowGrouping.amountText(kind: session.kind, amount: session.conversationAmount, settings: settings)
        var budgetPause: String? = nil
        if let provider = Self.limitProvider(for: session.kind), let conversation = session.conversationId, !conversation.isEmpty {
            budgetPause = app.limitPauses.first { $0.target == .conversation(provider, conversation) }?.id
        }
        var help = session.host.map { "Running in \($0). Bring its terminal to the front" } ?? "Bring its terminal to the front"
        // Subagents of this session (see Sessions/AppModel+Subagents.swift): one line on the row, one per subagent in the tooltip.
        let reports = app.subagentReports(forSessionKey: SessionActivity.key(pid: session.pid, startSec: session.startSec))
        let subagentDetails = SubagentText.detailLines(reports, now: now)
        if !subagentDetails.isEmpty { help += "\n" + subagentDetails.joined(separator: "\n") }
        // Using tokens fast (Usage/AppModel+Spend.swift): the flag is keyed by the conversation.
        var burnLine: String? = nil
        var burnTone: Tone? = nil
        if let conversation = session.conversationId, !conversation.isEmpty, let flag = app.burnFlags[conversation] {
            burnLine = BurnText.rowLine(flag, now: now, calendar: .current)
            burnTone = SpendWords.burnTone(flag.level)
        }
        return SessionRowModel(
            id: session.pid, pid: session.pid,
            name: Self.shortName(SessionLabelRules.titleLine(name: details?.title, folder: session.folderName)),
            subtitle: subtitle, help: help, dot: dot,
            statusWord: word,
            contextText: session.contextPercent.map { "\(Int($0.rounded()))% context" },
            contextFraction: session.contextPercent.map { min(max($0 / 100, 0), 1) },
            contextTone: Tone.forPercent(session.contextPercent ?? 0),
            amountText: amount?.text, amountFraction: amount?.fraction, amountTone: amount?.tone ?? .neutral,
            budgetPauseId: budgetPause,
            subagentLine: SubagentText.rowLine(reports),
            subagentStuck: reports.contains { $0.status.isStuck },
            subagentDetails: subagentDetails,
            jumpIsPrimary: jumpIsPrimary,
            burnLine: burnLine, burnTone: burnTone)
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

    /// "1 needs you \u{00B7} 2 working \u{00B7} 3 idle" over every session (zero counts are left out).
    var sessionSummary: String {
        let all = app.sessions
        return Self.summary(needsYou: all.filter { $0.status.isNeedsYou }.count,
                            working: all.filter { $0.status == .working }.count,
                            idle: all.filter { $0.status == .idle }.count)
    }

    static func summary(needsYou: Int, working: Int, idle: Int) -> String {
        var parts: [String] = []
        if needsYou > 0 { parts.append("\(needsYou) \(needsYou == 1 ? "needs" : "need") you") }
        if working > 0 { parts.append("\(working) working") }
        if idle > 0 { parts.append("\(idle) idle") }
        return parts.joined(separator: " \u{00B7} ")
    }

    // MARK: - Worth a look (memory and cleanup nudges, at most two lines)

    private static let worktreeIcon = "arrow.triangle.branch"

    /// At most two lines, amount first: the one memory issue worth a look (processes left running by agents, else
    /// fast growth, else things quiet for a while; the Memory tab lists the rest) and the one cleanup suggestion.
    /// Nothing here stops anything; each line only opens the tab that explains it. Empty when there is nothing to say.
    var worthALookRows: [WorthLookRowModel] {
        Self.worthALook(memory: memoryRows, cleanup: worktreeRow)
    }

    /// The memory line that wins (left running, then growth, then quiet) followed by the cleanup line.
    static func worthALook(memory: [WorthLookRowModel], cleanup: WorthLookRowModel?) -> [WorthLookRowModel] {
        func rank(_ row: WorthLookRowModel) -> Int {
            if row.id == "leftovers" { return 0 }
            if row.id.hasPrefix("leak:") { return 1 }
            return 2
        }
        var rows: [WorthLookRowModel] = []
        if let best = memory.enumerated().min(by: { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }) {
            rows.append(best.element)
        }
        if let cleanup = cleanup { rows.append(cleanup) }
        return rows
    }

    /// Every memory issue, only when present: things quiet for a while, processes left running by agents,
    /// fast-growing sessions. The amount leads each title. Each opens the Memory tab at the right place.
    private var memoryRows: [WorthLookRowModel] {
        var rows: [WorthLookRowModel] = []
        let now = Date()

        let summary = IdleReportRules.summary(items: app.idleItems, docker: app.docker, now: now)
        if let line = IdleReportRules.summaryLine(summary, thresholdSeconds: app.config.idleThresholdSeconds) {
            // When only containers are quiet, the "quiet" section is empty: open the Docker section instead.
            let onlyContainers = summary.count == summary.containerCount
            rows.append(WorthLookRowModel(
                id: "idle", icon: "moon.zzz", title: line,
                subtitle: onlyContainers ? "Containers, doing nothing" : "Still open, but doing nothing",
                button: "Review", action: .memory(onlyContainers ? "docker" : "idle")))
        }
        let stale = app.report.staleLeftovers
        if !stale.isEmpty {
            rows.append(WorthLookRowModel(
                id: "leftovers", icon: "cpu",
                title: "\(Fmt.bytes(app.report.staleLeftoverBytes)) \u{00B7} \(stale.count) left running by agents",
                subtitle: "Idle and no longer needed", button: "Review", action: .memory("leftovers")))
        }
        for alert in app.leakAlerts {
            rows.append(WorthLookRowModel(
                id: "leak:\(alert.pid)", icon: "chart.line.uptrend.xyaxis",
                title: "\(Fmt.bytes(alert.growthBytes)) \u{00B7} \(alert.kind.label) in \(alert.name) grew in 10 min",
                subtitle: "Now using \(Fmt.bytes(alert.currentBytes))", button: "Review", action: .memory("overview")))
        }
        return rows
    }

    /// The one cleanup suggestion, as one sentence with the amount first ("1.4 GB \u{00B7} 3 old worktrees"). nil once
    /// a scan found nothing old: the line is then left out instead of saying "none". Before the first scan it is a
    /// line with "Check now", so the tab can be found and started from here. When nothing is old but macOS kept Keel
    /// out of a scan folder, a quiet "Keel can't read Desktop" line with "Fix" opens the Cleanup tab's card.
    private var worktreeRow: WorthLookRowModel? {
        guard app.hasScannedWorktrees else {
            return WorthLookRowModel(id: "worktrees", icon: Self.worktreeIcon, title: "Old copies of your projects",
                                     subtitle: "Not checked yet", button: "Check now", action: .cleanup)
        }
        let stale = app.worktrees.stale
        if stale.isEmpty {
            let blocked = app.blockedScanFolders
            guard !blocked.isEmpty else { return nil }
            var names: [String] = []
            for folder in blocked {
                let name = WorkspaceText.blockedName(folder, home: app.paths.home)
                if !names.contains(name) { names.append(name) }
            }
            return WorthLookRowModel(id: "worktrees", icon: "folder.badge.questionmark",
                                     title: WorkspaceText.blockedShortLine(names: names),
                                     subtitle: "Old copies there are missing from Cleanup", button: "Fix",
                                     action: .cleanup)
        }
        let bytes = stale.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        let sentence = "\(stale.count) old \(stale.count == 1 ? "worktree" : "worktrees")"
        let title = app.isSizingWorktrees && bytes == 0 ? sentence : "\(Fmt.bytes(bytes)) \u{00B7} \(sentence)"
        return WorthLookRowModel(id: "worktrees", icon: Self.worktreeIcon, title: title,
                                 subtitle: "Merged, or untouched for a while", button: "Review", action: .cleanup)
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

    /// One row while Keel holds the working agents: "Agents paused" over "Memory is very tight. They carry on by
    /// themselves when memory frees up.", with a Resume now button. nil when nothing is held.
    var memoryPauseRow: LimitPauseRowModel? {
        guard let status = app.memoryPause else { return nil }
        return LimitPauseRowModel(id: "memory", title: MemoryPauseText.title, detail: MemoryPauseText.detail(status),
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

    /// The "Name this account" card is no longer drawn on the Now tab (Settings > Accounts renames an account).
    /// The intent stays: the next account whose name Keel chose and the user has not decided; nil when there is
    /// none (or each was set aside with "Later" until the next launch).
    var nameCard: NameSetupCardModel? { naming.nowCard() }

    // MARK: - Intents

    func dismissSleepNotice() {
        app.dismissSleepNotice()
    }

    /// Folds: "idle:<card id>" (an account's idle sessions, "idle:other" for Other sessions) and "usage:<card id>"
    /// (14 days instead of the compact chart). Kept in `PanelUIState` so they survive the panel closing.
    func toggleOpen(_ key: String) {
        objectWillChange.send()
        if app.panelUI.nowOpen.contains(key) {
            app.panelUI.nowOpen.remove(key)
        } else {
            app.panelUI.nowOpen.insert(key)
        }
    }

    /// Resume: lifts a pause (an account's near-a-limit pause or one conversation's budget pause), so the agent's
    /// next prompt or tool call is allowed again. The agent already ended its turn: the user sends it a message.
    func resumePause(id: String) { app.resumeLimitPause(id: id) }

    /// True while a change to the limits is being written into the agents' files (the menus wait).
    var limitControlsBusy: Bool { app.guardBusy }

    /// "Pause at ...": a level for both windows, "Don't pause", or "Different for 5-hour and week..." which opens
    /// Settings at the limits. The settings are global: every account follows them.
    func choosePauseAt(_ id: String) {
        if id == NowGrouping.customPauseId {
            app.openSettings(section: .limits)
            return
        }
        guard let value = NowGrouping.value(ofMenuId: id) else { return }
        app.setPauseAt(value == 0 ? nil : value)
    }

    /// "Budget ... a chat": Off or one of the offered amounts (dollars on a Claude card, tokens on Codex's).
    func chooseBudget(_ id: String, codex: Bool) {
        guard let value = NowGrouping.value(ofMenuId: id) else { return }
        app.setChatBudget(codex ? .codex : .claude, value == 0 ? nil : value)
    }

    func jump(pid: Int32) {
        app.jumpToSession(pid: pid)
    }

    /// A "Worth a look" line: the Memory tab at its section, or the Cleanup tab (scanning if it never ran).
    func open(_ row: WorthLookRowModel) {
        switch row.action {
        case .memory(let target):
            app.showMemorySection(target)
        case .cleanup:
            app.selectedTab = .workspace
            if !app.hasScannedWorktrees && !app.isScanningWorktrees { app.scanWorkspace() }
        }
    }

    /// "Turn on" on an account whose Claude limits are not connected: the confirm card of Show limits and status.
    func turnOnLimits() { app.requestTurnOnLimitsAndStatus() }

    /// The button's label (the same word as the account row's switch in Settings).
    var turnOnLabel: String { AccountText.turnOn }
}
