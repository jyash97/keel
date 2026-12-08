// NowModels.swift
// Layer: Features (the display values of the "Now" tab).
// The plain structs NowViewModel builds and NowView draws: a line about what keeps Keel from telling the person, a
// session row, an account card with its meters and plan line, a "Worth a look" line, the memory pause row, a
// permission request and the one-time notice cards. Every
// string in them is final text; the view only lays it out. No logic here beyond `SessionRowModel.extraLine`.
import Foundation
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
    /// The tooltip of the row: "Running in iTerm2. Bring its tab to the front", or why there is nothing to jump to.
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
    /// What Jump does for this session (KeelCore `JumpTargetRules`). With `.none` the row is not a button.
    var jumpTarget: JumpTarget = .none(reason: .unknown)
    /// The button of a needs-you row: "Jump" (an exact tab), "Open Cursor" (an editor window), "Switch to Warp" (an
    /// app). nil when there is nothing to jump to: no button then.
    var jumpLabel: String? = nil
    /// VoiceOver's label for that button ("Jump to api in iTerm2"); nil without a button.
    var jumpSpoken: String? = nil
    /// VoiceOver's hint for the row ("Brings its tab to the front"); "" when the row is not a button.
    var jumpHint: String = ""
    /// "Detached from Cursor · nothing to jump to" / "Not attached to any app": a line of its own when there is
    /// nothing to jump to (the tooltip says why); nil otherwise.
    var noTargetLine: String? = nil

    /// False when there is nothing to jump to: the row is drawn as plain content, not a button.
    var canJump: Bool { jumpTarget.hasTarget }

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
    /// The usage history's key for this account (`UsageHistoryRules.accountKey`: a folder counted as part of the
    /// account has the account's key; no two accounts ever share one), which is the id of its `UsageChartModel`.
    var usageKey: String
    var badge: AgentBadge
    var colorIndex: Int?
    var meters: [AccountMeterModel]
    /// "As of 12 min ago" when the numbers are older than 10 minutes.
    var staleNote: String?
    /// "Reset early \u{00B7} today 16:40" for 24 hours after an early reset; else nil.
    var resetNote: String?
    /// "Keel can't see Personal's usage yet. Turn on to show its limits." (`StatusLineText.usageOff`) / "Limits appear
    /// after Claude's next reply."; nil when there are meters. When
    /// Keel's status line does not reach Keel (`StatusLineText.hint`): why, also under numbers older than 10 minutes.
    var hint: String?
    /// True while Show limits and status is off for the card's folder: the card then shows no controls and no usage.
    var offersTurnOn: Bool
    /// The card's Claude folder, which the hint's button acts on; nil for Codex.
    var claudeDir: String? = nil
    /// The hint's button: "Turn on" (Show limits and status is off) or "Turn on again" (Keel can put its status line
    /// back itself); nil without a button.
    var turnOnTitle: String? = nil
    /// True when the hint says Keel's status line is not running: drawn with a warning symbol and amber words.
    var hintIsWarning = false
    /// One sentence on what to do about it (`StatusLineText.fix`), folded under "How to fix"; nil otherwise.
    var hintDetail: String? = nil
    var hintDetailOpen = false
    /// "Personal isn't signed in to Claude yet." with a Sign in button, at the top of the card, when Keel knows the
    /// card's account has no login (SignInText). It replaces the hint: no usage can arrive before a sign-in.
    var signIn: CardSignInModel? = nil
    /// "Your sessions are running in Work. Switch to Work to see them here.": on the first card of the account in use
    /// when it has no session and another account's sessions are folded under "Other accounts"; nil otherwise.
    var sessionsElsewhere: String? = nil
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
    /// How many of this account's sessions are in "Waiting for you" at the top (they are not listed here again).
    var waitingCount: Int = 0

    /// "1 needs you, above"; nil when none of its sessions waits.
    var waitingNote: String? { NowViewModel.waitingNote(waitingCount) }

    /// Not signed in and no numbers: the card shows its sign-in line only, no controls and no chart.
    var waitsForSignIn: Bool { signIn != nil && meters.isEmpty }
}

/// The sign-in line of an account card: what it says and whose sign-in its button starts.
struct CardSignInModel: Equatable {
    /// "Personal isn't signed in to Claude yet." / "Codex isn't signed in for Personal yet."
    var text: String
    var accountId: String
    /// The Codex sign-in (`codex login`), else Claude's.
    var codex: Bool
    /// "Sign in to Claude as Personal", for VoiceOver and the tooltip.
    var help: String
}

/// Everything under "Waiting for you" (its session rows), "Your accounts" and "Other sessions".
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
    /// With two or more accounts the tab shows the account in use only; every other card is one line here
    /// ("Claude · Work · 1 needs you · 2 working · 5-hour 45%"), so nothing that needs you is out of sight.
    var otherAccounts: [String] = []
    /// "Waiting for you": every session that needs the person, from every account (decision 4). The permission
    /// requests of the block are `NowViewModel.askRows`.
    var waiting: [SessionRowModel] = []
    /// "Your accounts" with two or more accounts, "Limits and sessions" with one (decision 2).
    var heading: String = "Your accounts"
    /// One folded line per editor that left chats behind (KeelCore LeftBehindRules). Those chats are not session rows.
    var leftBehind: [NowLeftBehindLineModel] = []
}

/// "49 chats left behind by Cursor · 9.8 GB" with Review (the Memory tab at "Left running by agents").
struct NowLeftBehindLineModel: Identifiable {
    /// "editor:<host>"
    var id: String
    var text: String
    /// Tooltip: "49 Claude Code chats · quiet 12 h".
    var help: String
    /// "Review"
    var button: String
}

/// One line at the very top of the Now tab about something that keeps Keel from telling the person an agent needs
/// them: notifications that cannot reach them (`AppModel.noticeProblem`), a folder where Keel can't see "needs you"
/// (`needsYouBlindSpots`), or a folder whose question entry is missing (`questionHookProblems`).
struct NowNoticeLineModel: Identifiable {
    enum Action: Equatable {
        /// System Settings > Notifications, or the macOS question (`AppModel.fixNoticeProblem`).
        case fixNotifications
        /// Show limits and status for this Claude folder (the card's Turn on).
        case turnOn(claudeDir: String)
        /// Two accounts on one Claude login: sign this one in again (a confirm card first).
        case signInAgain(accountId: String)
    }
    var id: String
    var title: String
    var message: String
    var buttonTitle: String?
    var action: Action?
    /// The notifications line can be closed ("said once"), and a same-login line ("Keep both": the accounts share one
    /// login on purpose). The others go when their cause goes.
    var canDismiss: Bool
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
    /// The button that leaves the answer to the agent's own place and jumps there: "Answer in Cursor", "Answer in
    /// iTerm2", "Answer in terminal" (no session matched, or inside tmux), "Answer elsewhere" (nothing holds it).
    var answerLabel: String = AskText.answerInTerminal
    /// What Keel shows of the request (`AskRules.visibility(of:)`): Allow only for `.whole` (decision 10).
    var visibility: AskVisibility = .whole
    /// Why there is no Allow (`AskRules.caption(for:)`); nil when Allow is offered.
    var caption: String? = nil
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
