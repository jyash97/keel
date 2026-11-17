// SessionModels.swift
// Layer: KeelCore / Sessions / models.
// Claude Code related values: hook events, resolved session status, status line snapshots,
// rate limit windows, and Claude config-dir profiles.
import Foundation

/// What a session is doing right now, derived from hook events and CPU.
public enum SessionStatus: Equatable {
    case working
    case idle
    /// The agent is waiting for the user. The text says what it asked.
    case needsYou(String)

    public var isNeedsYou: Bool {
        if case .needsYou = self { return true }
        return false
    }
}

/// One hook event written by `keel-hook.sh` (the latest per session).
public struct SessionEvent: Equatable {
    public var name: String
    public var sessionId: String
    public var cwd: String?
    public var message: String?
    /// For Notification events: Claude Code's short kind, such as "permission_prompt",
    /// "idle_prompt", "elicitation_dialog" or "auth_success". nil for other events and for
    /// events written by older versions of the hook script. Never user text.
    public var notificationType: String?
    public var time: Date
    public var configDir: String?
    /// The hook script's parent and grandparent pids. One of them is the Claude Code process
    /// that ran the hook, which is how an event is tied to exactly one session even when two
    /// sessions share a folder. Empty for events written by older versions of the script.
    public var pids: [Int32]
    /// For PreToolUse / PostToolUse: the tool's name ("AskUserQuestion"). nil otherwise, and for
    /// files written by older versions of the script. A name, never the tool's input.
    public var toolName: String?
    /// For a Notification that arrived while Claude's question (AskUserQuestion) was open: when that
    /// question appeared. nil when no question was open (the script writes "q":0).
    public var questionSince: Date?

    public init(name: String, sessionId: String, cwd: String?, message: String?,
                time: Date, configDir: String? = nil, pids: [Int32] = [],
                notificationType: String? = nil, toolName: String? = nil, questionSince: Date? = nil) {
        self.toolName = toolName
        self.questionSince = questionSince
        self.notificationType = notificationType
        self.pids = pids
        self.name = name
        self.sessionId = sessionId
        self.cwd = cwd
        self.message = message
        self.time = time
        self.configDir = configDir
    }
}

/// One usage window (5 hours or a week).
public struct LimitWindow: Equatable {
    public var usedPercent: Double
    public var resetsAt: Date?

    public init(usedPercent: Double, resetsAt: Date?) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    /// True when the reset moment is in the past, so the stored percentage is stale.
    public func hasReset(now: Date) -> Bool {
        guard let r = resetsAt else { return false }
        return r <= now
    }

    /// Percentage to display: 0 once the window has reset.
    public func effectivePercent(now: Date) -> Double {
        hasReset(now: now) ? 0 : min(max(usedPercent, 0), 100)
    }
}

/// The latest known limits for one Claude profile (or for Codex).
public struct ProfileLimits: Equatable {
    /// Config dir path for Claude; the Codex home path for Codex.
    public var profileDir: String
    public var fiveHour: LimitWindow?
    public var weekly: LimitWindow?
    /// When the data was captured.
    public var asOf: Date

    public init(profileDir: String, fiveHour: LimitWindow?, weekly: LimitWindow?, asOf: Date) {
        self.profileDir = profileDir
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.asOf = asOf
    }
}

/// What Claude Code's status line JSON told us (saved by `keel-statusline.sh`).
public struct StatusSnapshot: Equatable {
    public var sessionId: String
    public var cwd: String?
    public var model: String?
    public var contextPercent: Double?
    public var fiveHour: LimitWindow?
    public var weekly: LimitWindow?
    public var capturedAt: Date
    public var configDir: String
    /// Parent and grandparent pids of the status line script (see `SessionEvent.pids`).
    public var pids: [Int32]
    /// `cost.total_cost_usd`: what Claude Code estimates this conversation has cost so far, at list
    /// price (cumulative; /clear starts a new session id and so a new total). nil when the status line
    /// did not send it. Session limits uses it for the per-conversation budget.
    public var costUSD: Double?

    public init(sessionId: String, cwd: String?, model: String?, contextPercent: Double?,
                fiveHour: LimitWindow?, weekly: LimitWindow?, capturedAt: Date, configDir: String,
                pids: [Int32] = [], costUSD: Double? = nil) {
        self.costUSD = costUSD
        self.pids = pids
        self.sessionId = sessionId
        self.cwd = cwd
        self.model = model
        self.contextPercent = contextPercent
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.capturedAt = capturedAt
        self.configDir = configDir
    }
}

/// A Claude Code config directory (~/.claude or ~/.claude-work ...).
public struct ClaudeProfile: Equatable, Identifiable {
    public var id: String { dir }
    public var dir: String
    public var label: String
    /// 0 = Office blue, 1 = Personal purple, 2 = Client pink.
    public var colorIndex: Int
    public var isConnected: Bool
    public var isDefault: Bool

    public init(dir: String, label: String, colorIndex: Int, isConnected: Bool, isDefault: Bool) {
        self.dir = dir
        self.label = label
        self.colorIndex = colorIndex
        self.isConnected = isConnected
        self.isDefault = isDefault
    }
}
