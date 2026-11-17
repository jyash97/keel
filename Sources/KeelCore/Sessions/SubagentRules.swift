// SubagentRules.swift
// Layer: KeelCore / Sessions / rules (pure: values in, values out; no files, no clock, no processes).
// "Tell me when a subagent may be stuck". A subagent is a helper agent that a Claude Code or Codex session starts
// (Claude's Task tool, Codex's workers). When it hangs, the parent waits for it for ever and nothing says so.
// `keel-subagent.sh` keeps one small state file per running subagent (SubagentModels.swift); these rules decide
// from those files whether one MAY be stuck. They are heuristics: the word on screen is "may be stuck".
//
//   last progress = the latest of: the subagent's last hook event, its own log file's last change, and the last
//                   time the Mac woke from sleep. Time asleep never counts.
//   may be stuck  (a) no tool is running and there was no progress for longer than the threshold
//                     (Settings: 5, 10, 20 or 30 minutes, 10 by default); or
//                 (b) a Bash tool has been running for more than 12 minutes (Claude's own limit for a command is
//                     10 minutes at most); or
//                 (c) any other tool has been running for more than 35 minutes (an MCP tool may take 30).
//   never stuck   while the parent session waits for the person (a permission or a question: the subagent's own
//                 tool may be what is asked about), while Keel holds agents (memory pause, frozen commands, a
//                 limit pause; the time held counts like time asleep), and, for rule (a) only, while the parent
//                 session's turn has ended (a Stop or idle hook event, a Codex task_complete: silence then proves
//                 nothing). An Idle that only comes from a quiet CPU does not count: a parent waiting for a hung
//                 subagent looks exactly like that.
//   one notice per episode: an episode is announced once. It can be announced again only after progress resumed
//                 and the subagent then stalled again (`SubagentEpisodes`).
//   clean-up      a state file whose parent process is gone, or whose last event is older than 24 hours, is removed.
import Foundation

/// What the parent session is doing, as far as the subagent rules care.
public enum SubagentParent: Equatable {
    case working
    /// The parent's turn is over (it shows Idle).
    case idle
    /// A permission prompt or a question: the person has to answer.
    case waitingForPerson

    /// - turnEnded: the Idle came from the agent itself (a Stop, SessionEnd or idle-prompt hook event, or a Codex turn
    ///   that completed). An Idle that only comes from a quiet CPU is not a finished turn: a parent that waits for a
    ///   hung subagent goes quiet in exactly that way (no hook event, no CPU for 5 minutes), so for these rules it
    ///   still counts as working. Without this, rule (a) could never fire for the case it exists for.
    public init(_ status: SessionStatus, turnEnded: Bool = true) {
        switch status {
        case .working: self = .working
        case .idle: self = turnEnded ? .idle : .working
        case .needsYou: self = .waitingForPerson
        }
    }

    /// The parent as a session says: its status, and whether an Idle is a turn that really ended (`statusSince` is
    /// set only when the status came from a hook event; `finishedToken` marks a Claude Stop or a Codex task_complete).
    public init(session: AgentSession) {
        self.init(session.status, turnEnded: session.statusSince != nil || session.finishedToken != nil)
    }
}

/// Which of the three rules fired.
public enum SubagentStuckKind: Equatable {
    /// (a) no tool running, no progress for longer than the threshold.
    case noProgress
    /// (b) a Bash command running for longer than 12 minutes.
    case longCommand
    /// (c) another tool running for longer than 35 minutes.
    case longTool
}

public enum SubagentStatus: Equatable {
    case working
    /// Not judged: the parent waits for the person, Keel holds agents, or (rule a) the parent is idle. Treated as
    /// working on screen; an announced episode stays announced through it.
    case held
    case maybeStuck(SubagentStuckKind)

    public var isStuck: Bool {
        if case .maybeStuck = self { return true }
        return false
    }
}

/// What the rules need besides the subagent itself.
public struct SubagentContext: Equatable {
    public var thresholdSeconds: TimeInterval
    /// The last time the Mac woke from sleep (the time asleep never counts as no progress). nil: not since launch.
    public var lastWake: Date?
    public var parent: SubagentParent
    /// Keel itself holds agents: the memory pause, frozen commands or a limit pause.
    public var holdActive: Bool

    public init(thresholdSeconds: TimeInterval, lastWake: Date? = nil, parent: SubagentParent = .working,
                holdActive: Bool = false) {
        self.thresholdSeconds = thresholdSeconds
        self.lastWake = lastWake
        self.parent = parent
        self.holdActive = holdActive
    }
}

/// One subagent with the verdict about it, ready to show.
public struct SubagentReport: Equatable, Identifiable {
    public var activity: SubagentActivity
    public var status: SubagentStatus
    /// The parent session's `SessionActivity.key` ("pid:startSec"), pid and start time.
    public var sessionKey: String
    public var sessionPid: Int32
    public var sessionStartSec: UInt64
    /// The latest of the last hook event, the log's last change and the last wake (never in the future).
    public var lastProgress: Date
    /// Seconds since `lastProgress`.
    public var noProgressSeconds: Int
    /// Seconds the subagent has been running (since it started).
    public var runningSeconds: Int
    /// Seconds the current tool has been running (time asleep left out); nil when none is.
    public var toolSeconds: Int?

    public var id: String { activity.id }

    public init(activity: SubagentActivity, status: SubagentStatus, sessionKey: String, sessionPid: Int32,
                sessionStartSec: UInt64, lastProgress: Date, noProgressSeconds: Int, runningSeconds: Int,
                toolSeconds: Int?) {
        self.activity = activity
        self.status = status
        self.sessionKey = sessionKey
        self.sessionPid = sessionPid
        self.sessionStartSec = sessionStartSec
        self.lastProgress = lastProgress
        self.noProgressSeconds = noProgressSeconds
        self.runningSeconds = runningSeconds
        self.toolSeconds = toolSeconds
    }
}

public enum SubagentRules {
    /// "Counts as stuck after": 5, 10, 20 or 30 minutes.
    public static let thresholdChoices = [5, 10, 20, 30]
    public static let defaultThresholdMinutes = 10
    /// A Bash command longer than this is past Claude's own limit (10 minutes at most): rule (b).
    public static let commandLimit: TimeInterval = 12 * 60
    /// Any other tool longer than this is rule (c). An MCP tool may legitimately run for up to about 30 minutes.
    public static let toolLimit: TimeInterval = 35 * 60
    /// A state file whose last event is older than this is deleted.
    public static let maxAge: TimeInterval = 24 * 3600
    /// The tool name rule (b) looks for.
    public static let commandTool = "Bash"

    /// Snaps any number to the closest allowed threshold (a hand-edited config file cannot break the rules).
    public static func nearestThreshold(_ minutes: Int) -> Int {
        thresholdChoices.min(by: { abs($0 - minutes) < abs($1 - minutes) }) ?? defaultThresholdMinutes
    }

    // MARK: - Progress and the three rules

    /// The latest sign of life. Each source is held back to `now`, so a clock that jumped cannot make the
    /// subagent look fresh for ever.
    public static func lastProgress(_ activity: SubagentActivity, lastWake: Date?, now: Date) -> Date {
        var latest = min(activity.lastEventAt, now)
        if let modified = activity.transcriptModifiedAt { latest = max(latest, min(modified, now)) }
        if let wake = lastWake { latest = max(latest, min(wake, now)) }
        return latest
    }

    /// How long the current tool has been running, with the time since the last wake left out. nil when no tool is.
    public static func toolSeconds(_ activity: SubagentActivity, lastWake: Date?, now: Date) -> TimeInterval? {
        guard activity.toolName != nil, let since = activity.toolStartedAt else { return nil }
        let start = min(max(since, lastWake ?? since), now)
        return max(0, now.timeIntervalSince(start))
    }

    public static func status(of activity: SubagentActivity, context: SubagentContext, now: Date) -> SubagentStatus {
        if context.holdActive || context.parent == .waitingForPerson { return .held }
        if let toolAge = toolSeconds(activity, lastWake: context.lastWake, now: now) {
            if activity.toolName == commandTool {
                return toolAge > commandLimit ? .maybeStuck(.longCommand) : .working
            }
            return toolAge > toolLimit ? .maybeStuck(.longTool) : .working
        }
        // Rule (a). A finished parent turn says nothing about a subagent that was interrupted.
        if context.parent == .idle { return .held }
        let quiet = now.timeIntervalSince(lastProgress(activity, lastWake: context.lastWake, now: now))
        return quiet > context.thresholdSeconds ? .maybeStuck(.noProgress) : .working
    }

    // MARK: - Which session a subagent belongs to

    /// The parent session of a subagent: the session whose process tree holds one of the pids the hook script
    /// saw (the same rule that ties a hook event or a permission request to one session, so two sessions in one
    /// folder stay apart; the tree includes `agentPids`, the native `codex` below an npm wrapper, like
    /// `AskRules.match`), else the session whose conversation id is the subagent's session id. The agent kind has
    /// to fit (a Claude subagent never belongs to a Codex session).
    public static func owner(of activity: SubagentActivity, in sessions: [AgentSession]) -> AgentSession? {
        let kind: ProcKind = activity.source == "codex" ? .codex : .claudeCode
        let candidates = sessions.filter { $0.kind == kind }
        if !activity.pids.isEmpty {
            for session in candidates {
                var tree = Set(session.members.map { $0.pid } + session.agentPids)
                tree.insert(session.pid)
                if activity.pids.contains(where: { tree.contains($0) }) { return session }
            }
        }
        // By conversation id only for a session process that was already running when the subagent started: a
        // conversation resumed in a new process (`claude --resume` after the old one was quit mid-subagent) has the
        // same id, and must not inherit the old process's left-over subagent.
        let wanted = activity.sessionId.lowercased()
        return candidates.first {
            ($0.conversationId ?? "").lowercased() == wanted
                && TimeInterval($0.startSec) <= activity.startedAt.timeIntervalSince1970 + 1
        }
    }

    /// Every subagent with its verdict, grouped by its parent session's key (`SessionActivity.key`). A subagent
    /// with no live parent session is left out. Inside a session: oldest first, then by agent id, so rows never
    /// trade places.
    /// - holdActive: Keel holds agents (memory pause, frozen commands, a limit pause).
    public static func reports(activities: [SubagentActivity], sessions: [AgentSession], thresholdMinutes: Int,
                               lastWake: Date?, holdActive: Bool, now: Date) -> [String: [SubagentReport]] {
        let threshold = TimeInterval(nearestThreshold(thresholdMinutes) * 60)
        var grouped: [String: [SubagentReport]] = [:]
        for activity in activities {
            guard let session = owner(of: activity, in: sessions) else { continue }
            let context = SubagentContext(thresholdSeconds: threshold, lastWake: lastWake,
                                          parent: SubagentParent(session: session), holdActive: holdActive)
            let progress = lastProgress(activity, lastWake: lastWake, now: now)
            let key = SessionActivity.key(pid: session.pid, startSec: session.startSec)
            let report = SubagentReport(
                activity: activity,
                status: status(of: activity, context: context, now: now),
                sessionKey: key, sessionPid: session.pid, sessionStartSec: session.startSec,
                lastProgress: progress,
                noProgressSeconds: max(0, Int(now.timeIntervalSince(progress))),
                runningSeconds: max(0, Int(now.timeIntervalSince(min(activity.startedAt, now)))),
                toolSeconds: toolSeconds(activity, lastWake: lastWake, now: now).map { Int($0) })
            grouped[key, default: []].append(report)
        }
        for key in grouped.keys {
            grouped[key]?.sort { a, b in
                if a.activity.startedAt != b.activity.startedAt { return a.activity.startedAt < b.activity.startedAt }
                return a.activity.agentId < b.activity.agentId
            }
        }
        return grouped
    }

    /// True when any subagent of any session may be stuck (the menu bar goes to its warning colour).
    public static func anyStuck(_ reports: [String: [SubagentReport]]) -> Bool {
        reports.values.contains { list in list.contains { $0.status.isStuck } }
    }

    // MARK: - Clean-up

    /// True when the state file should be deleted: its last event is older than 24 hours, or the parent session's
    /// process is gone (neither the pid nor the grandparent pid the script saw is alive). A file that saved no
    /// pid is judged by its age only.
    public static func shouldRemove(_ activity: SubagentActivity, now: Date, isAlive: (Int32) -> Bool) -> Bool {
        if now.timeIntervalSince(activity.lastEventAt) > maxAge { return true }
        guard !activity.pids.isEmpty else { return false }
        return !activity.pids.contains(where: isAlive)
    }
}

/// Which episodes were announced. An episode is announced once: while a subagent stays stuck for the same reason
/// (the same silence, or the same tool call) nothing more is sent. It is announced again only after progress resumed
/// (a tick that finds the subagent working clears it) and it then stalled again, or when the reason is a different
/// one (a new silence, a new tool call).
public struct SubagentEpisodes: Equatable {
    /// Subagent id -> the episode that was announced.
    public private(set) var announced: [String: String] = [:]

    public init() {}

    /// The name of the episode a stuck report is in.
    static func episode(of report: SubagentReport) -> String {
        switch report.status {
        case .maybeStuck(.noProgress):
            return "quiet:\(Int(report.lastProgress.timeIntervalSince1970))"
        case .maybeStuck:
            return "tool:\(report.activity.toolUseId ?? ""):\(Int((report.activity.toolStartedAt ?? .distantPast).timeIntervalSince1970))"
        default:
            return ""
        }
    }

    /// Looks at one tick. Returns the reports to announce now (the ones that entered a new episode).
    /// - announce: false while the switch is off. Nothing is recorded then, so turning it on announces what is
    ///   stuck at that moment.
    public mutating func step(_ reports: [SubagentReport], announce: Bool) -> [SubagentReport] {
        var fresh: [SubagentReport] = []
        var live = Set<String>()
        for report in reports {
            live.insert(report.id)
            switch report.status {
            case .working:
                announced[report.id] = nil          // progress resumed: the next stall is a new episode
            case .held:
                break                               // not judged now: whatever was announced stays announced
            case .maybeStuck:
                let name = Self.episode(of: report)
                if announced[report.id] == name { continue }
                if announce {
                    announced[report.id] = name
                    fresh.append(report)
                }
            }
        }
        announced = announced.filter { live.contains($0.key) }
        return fresh
    }
}
