// SessionLimitModels.swift
// Layer: KeelCore / SessionLimits / models (plain values, no logic beyond small helpers).
// The values the decision engine (SessionLimitRules) reads and returns:
//   AccountLimitInput / ConversationInput   what Keel knows right now (the engine's inputs)
//   PauseTarget                             WHAT is paused: a Claude profile, a Codex folder, one conversation
//   LimitPause                              one active pause, with the words for it
//   ResumeState                             what the user has resumed (persisted by SessionLimitStore)
//
// For a React/TypeScript reader: these are the props and the state of a pure reducer. Nothing here
// touches a file, the clock or the UI; the clock (`now`) is always passed in.
import Foundation

// MARK: - Inputs

/// The usage windows of one account's folder: a Claude profile (from the status line) or the Codex
/// folder Keel reads the limits of.
public struct AccountLimitInput: Equatable {
    public var provider: LimitProvider
    /// The folder the numbers came from, cleaned (no trailing slash). It is also the folder the guard
    /// script computes its file name from (CLAUDE_CONFIG_DIR / CODEX_HOME).
    public var folder: String
    /// "Work", or "" when there is only one account (the words then leave it out).
    public var label: String
    public var fiveHour: LimitWindow?
    public var weekly: LimitWindow?
    /// When these numbers were true (the status line's or the log line's time). nil when unknown. A window
    /// with no reset time and numbers older than its own length must have reset by now, so it is ignored;
    /// and the card says "as of ..." when they are more than an hour old.
    public var asOf: Date?
    /// Whether work could go on past the limit on credits. Codex says so (`credits.has_credits || unlimited`); nil
    /// when unknown (always for Claude Code, which never says). Known false: pause before credits has nothing to
    /// prevent (Codex stops at the limit by itself), so the account is not paused at 100% for it.
    public var canContinueOnCredits: Bool?

    public init(provider: LimitProvider, folder: String, label: String = "",
                fiveHour: LimitWindow?, weekly: LimitWindow?, asOf: Date? = nil, canContinueOnCredits: Bool? = nil) {
        self.provider = provider
        self.folder = folder
        self.label = label
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.asOf = asOf
        self.canContinueOnCredits = canContinueOnCredits
    }
}

/// One conversation and what it has used so far.
public struct ConversationInput: Equatable {
    public var provider: LimitProvider
    /// Claude Code's session id, or the Codex thread id. Becomes the `session-<id>` guard file.
    public var sessionId: String
    /// What the row calls it ("dunder": the session's folder name). Only for display.
    public var label: String
    /// US dollars (Claude Code) or blended tokens (Codex).
    public var amount: Double

    public init(provider: LimitProvider, sessionId: String, label: String = "", amount: Double) {
        self.provider = provider
        self.sessionId = sessionId
        self.label = label
        self.amount = amount
    }
}

// MARK: - Targets and pauses

/// What a pause applies to. The guard script finds its file by the same names (see GuardFileRules).
public enum PauseTarget: Hashable {
    /// Every Claude Code session of one profile folder.
    case claudeProfile(String)
    /// Every Codex session of one CODEX_HOME.
    case codexHome(String)
    /// One conversation.
    case conversation(LimitProvider, String)

    /// A stable text key ("claude:/Users/me/.claude", "session:codex:0199-...").
    public var id: String {
        switch self {
        case .claudeProfile(let dir): return "claude:" + dir
        case .codexHome(let dir): return "codex:" + dir
        case .conversation(let provider, let id): return "session:" + provider.rawValue + ":" + id
        }
    }

    public var provider: LimitProvider {
        switch self {
        case .claudeProfile: return .claude
        case .codexHome: return .codex
        case .conversation(let provider, _): return provider
        }
    }
}

/// Why a pause exists.
public enum LimitPauseKind: String, Equatable {
    case fiveHour
    case weekly
    case budget
}

/// One usage window that is over its threshold and has not been resumed.
public struct TrippedWindow: Equatable {
    public var kind: LimitWindowKind
    public var usedPercent: Double
    public var threshold: Int
    public var resetsAt: Date?

    public init(kind: LimitWindowKind, usedPercent: Double, threshold: Int, resetsAt: Date?) {
        self.kind = kind
        self.usedPercent = usedPercent
        self.threshold = threshold
        self.resetsAt = resetsAt
    }
}

/// One active pause.
public struct LimitPause: Equatable, Identifiable {
    public var id: String { target.id }
    public var target: PauseTarget
    public var provider: LimitProvider
    /// The reason shown first: weekly when both windows are over, else the one that is.
    public var kind: LimitPauseKind
    /// The headline number: percent used (limits), dollars (Claude budget) or tokens (Codex budget).
    public var value: Double
    /// The threshold it crossed, in the same unit as `value`.
    public var threshold: Double
    /// When the pause lifts by itself: the latest reset time of the windows that hold it. nil for a
    /// budget, and when a window did not report a reset time.
    public var resetsAt: Date?
    /// Every window that holds this pause (limits only). Resume covers all of them.
    public var tripped: [TrippedWindow]
    /// "Claude Code · Work", "Codex", "Claude Code · dunder": the first part of the row.
    public var title: String
    /// "5-hour limit 91% · lifts 14:00", "$5.20 of $5 budget": the second part of the row.
    public var detail: String
    /// The sentence written to the guard file, which the agent prints. Plain ASCII-safe text, no quotes.
    public var reason: String
    /// Names this pause for notifications: a new window (another reset time) or conversation is a new
    /// key, so it notifies once and not again on every tick.
    public var notifyKey: String
    /// Set on a copy made for another Claude folder of the same account (its own folder and the folders counted as part
    /// of it share one limit; see `SessionLimitRules.expandingAccountFolders`): the target of the pause it was copied
    /// from. Resume on the copy resumes that one. nil for every pause the engine decided itself.
    public var sharedFrom: PauseTarget? = nil

    public init(target: PauseTarget, provider: LimitProvider, kind: LimitPauseKind, value: Double,
                threshold: Double, resetsAt: Date?, tripped: [TrippedWindow], title: String,
                detail: String, reason: String, notifyKey: String) {
        self.target = target
        self.provider = provider
        self.kind = kind
        self.value = value
        self.threshold = threshold
        self.resetsAt = resetsAt
        self.tripped = tripped
        self.title = title
        self.detail = detail
        self.reason = reason
        self.notifyKey = notifyKey
    }
}

// MARK: - Resume state

/// A window the user resumed.
public struct WindowResume: Equatable, Codable {
    /// The window's reset time when the user pressed Resume. The resume holds until then. nil: Keel did
    /// not know the reset time, so the resume holds until usage falls clearly below the threshold.
    public var until: Date?
    /// When the user pressed Resume (for pruning).
    public var at: Date
    /// The pause line (percent) the window was over when the user pressed Resume. A HIGHER line chosen later
    /// is a new line: the resume does not cover it, so the window pauses again when it reaches that one. nil
    /// (a resume saved by an older Keel): it covers any line, as before.
    public var threshold: Int?

    public init(until: Date?, at: Date, threshold: Int? = nil) {
        self.until = until
        self.at = at
        self.threshold = threshold
    }
}

/// What the user has resumed. Small, plain values; saved by SessionLimitStore.
public struct ResumeState: Equatable, Codable {
    /// "<target id>|<window>" -> the resume of that window.
    public var windows: [String: WindowResume]
    /// Budget resumes: target id -> the last time that conversation was seen running. A resumed
    /// conversation is never budget-paused again, for as long as it exists.
    public var sessions: [String: Date]

    public init(windows: [String: WindowResume] = [:], sessions: [String: Date] = [:]) {
        self.windows = windows
        self.sessions = sessions
    }

    public static let empty = ResumeState()

    public static func windowKey(_ target: PauseTarget, _ kind: LimitWindowKind) -> String {
        target.id + "|" + kind.rawValue
    }

    /// The state after the user pressed Resume on `pause`: every window that held it is resumed until its
    /// reset time (at its line, see `WindowResume.threshold`); a budget pause is resumed for good.
    public func resuming(_ pause: LimitPause, now: Date) -> ResumeState {
        var next = self
        for window in pause.tripped {
            next.windows[ResumeState.windowKey(pause.target, window.kind)] =
                WindowResume(until: window.resetsAt, at: now, threshold: window.threshold)
        }
        if pause.kind == .budget { next.sessions[pause.target.id] = now }
        return next
    }

    private enum CodingKeys: String, CodingKey { case windows, sessions }

    /// Tolerant: unreadable parts become empty, a single bad record is dropped. Losing a resume only
    /// means the pause comes back (and can be resumed again), never anything worse.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawWindows = (try? c.decodeIfPresent([String: LossyResumeValue<WindowResume>].self, forKey: .windows)) ?? [:]
        let rawSessions = (try? c.decodeIfPresent([String: LossyResumeValue<Date>].self, forKey: .sessions)) ?? [:]
        var windows: [String: WindowResume] = [:]
        for (key, record) in rawWindows { if let value = record.value { windows[key] = value } }
        var sessions: [String: Date] = [:]
        for (key, record) in rawSessions { if let value = record.value { sessions[key] = value } }
        self.init(windows: windows, sessions: sessions)
    }
}

/// Decodes one value, or nil when that value cannot be read, so one bad record does not cost the others.
private struct LossyResumeValue<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}
