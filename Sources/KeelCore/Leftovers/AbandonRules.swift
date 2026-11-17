// AbandonRules.swift
// Layer: KeelCore / Leftovers / rules (pure).
// "Abandoned" means nobody is using the process any more. Any ONE of the reasons below is enough.
// A leftover is only STALE when it is abandoned AND idle (the idle part is in IdleTracker).
import Foundation

public enum AbandonReason: Equatable {
    case agentExited(label: String)
    case terminalClosed
    case parentExited
    case unusedServer(port: UInt16)
    /// The Codex background service only: no Codex session, app or editor uses it, it holds no open
    /// conversation, and it is not reachable from other devices. Codex starts it again when needed.
    case codexServiceUnused

    /// Short plain words for the reason line ("Its agent has closed"; "Claude Code has closed" for a
    /// named agent).
    public var text: String {
        switch self {
        case .agentExited(let label): return label.isEmpty ? "Its agent has closed" : "\(label) has closed"
        case .terminalClosed: return "Its terminal has closed"
        case .parentExited: return "What started it has closed"
        case .unusedServer: return "Nothing has used it for a while"
        case .codexServiceUnused: return "No Codex session, app or editor is using it"
        }
    }
}

public struct AbandonInput: Equatable {
    public var ppid: Int32
    /// The process had a controlling terminal.
    public var hadTTY: Bool
    /// Set when we saw this process under an agent that no longer exists (e.g. "Claude Code").
    public var exitedAgentLabel: String?
    /// Set when it listens but has had no client for the idle threshold.
    public var unusedServerPort: UInt16?
    /// The parent is alive and used more than 1% CPU in the last 2 minutes.
    public var parentBusy: Bool

    public init(ppid: Int32, hadTTY: Bool, exitedAgentLabel: String? = nil,
                unusedServerPort: UInt16? = nil, parentBusy: Bool = false) {
        self.ppid = ppid
        self.hadTTY = hadTTY
        self.exitedAgentLabel = exitedAgentLabel
        self.unusedServerPort = unusedServerPort
        self.parentBusy = parentBusy
    }
}

public enum AbandonRules {
    /// Precedence when several apply: agent exited, terminal closed, parent exited, unused server.
    /// (Terminal closed is preferred over Parent exited; Agent exited names the real cause.)
    public static func decide(_ input: AbandonInput) -> AbandonReason? {
        let orphaned = input.ppid == 1
        // A live parent that is still busy means someone is working with this process.
        if !orphaned && input.parentBusy { return nil }

        if let label = input.exitedAgentLabel { return .agentExited(label: label) }
        if orphaned && input.hadTTY { return .terminalClosed }
        if orphaned { return .parentExited }
        if let port = input.unusedServerPort { return .unusedServer(port: port) }
        return nil
    }
}

public enum LeftoverReason {
    /// "Its agent has closed · quiet for 1h 36m", "Nothing has used it for 3h 8m".
    public static func text(abandon: AbandonReason, idleSeconds: TimeInterval) -> String {
        if case .unusedServer = abandon { return "Nothing has used it for \(duration(idleSeconds))" }
        return "\(abandon.text) \u{00B7} quiet for \(duration(idleSeconds))"
    }

    /// "42m" under an hour, "1h 36m" under a day, "1d" / "2d" after that.
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        if days >= 1 { return "\(days)d" }
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        if hours >= 1 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// "Already finished · waiting for zsh to clear it" (a zombie: it exited, its parent has not noticed yet).
    public static func zombieText(parentName: String) -> String {
        "Already finished \u{00B7} waiting for \(parentName) to clear it"
    }
}
