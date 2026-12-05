// AbandonRules.swift
// Layer: KeelCore / Leftovers / rules (pure).
// "Abandoned" means nobody is using the process any more. Any ONE of the reasons below is enough.
// A leftover is only STALE when it is abandoned AND idle (the idle part is in IdleTracker).
//
// What macOS tells about an orphan (ppid 1), and what Keel concludes from it:
//  - When a terminal tab closes, its login shell (the session leader) exits and the kernel takes the
//    terminal away from every process of that session (xnu kern_exit.c, session_clear_tty_locked; the
//    process info then reads e_tdev = NODEV). So an orphan from a closed tab has NO terminal.
//  - An orphan that still HAS a terminal was started with `(cmd &)` or `nohup cmd &` in a tab whose shell
//    is still there: the tab is open, so it is somebody's running work, not a leftover (`terminalsInUse`).
//  - An orphan without a terminal that leads its own session was started by launchd (a LaunchAgent, a
//    `brew services` service): launchd starts every job that way. Its parent is launchd by design.
import Foundation

public enum AbandonReason: Equatable {
    case agentExited(label: String)
    /// Its parent exited and nothing else of the user's runs in its terminal any more. Keel cannot tell
    /// whether the tab itself is still open, so the words do not say it closed.
    case terminalUnused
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
        case .terminalUnused: return "Nothing else runs in its terminal"
        case .parentExited: return "What started it has closed"
        case .unusedServer: return "Nothing has used it for a while"
        case .codexServiceUnused: return "No Codex session, app or editor is using it"
        }
    }
}

public struct AbandonInput: Equatable {
    public var ppid: Int32
    /// The process has a controlling terminal (read on every scan).
    public var hadTTY: Bool
    /// Set when we saw this process under an agent that no longer exists (e.g. "Claude Code").
    public var exitedAgentLabel: String?
    /// Set when it listens but has had no client for the idle threshold.
    public var unusedServerPort: UInt16?
    /// The parent is alive and used more than 1% CPU in the last 2 minutes.
    public var parentBusy: Bool
    /// Its terminal is one a tab still uses: a live process that is not an orphan sits on it (the tab's
    /// shell). See `terminalsInUse`.
    public var terminalInUse: Bool
    /// The process leads its own session (its session id is its pid).
    public var sessionLeader: Bool

    public init(ppid: Int32, hadTTY: Bool, exitedAgentLabel: String? = nil,
                unusedServerPort: UInt16? = nil, parentBusy: Bool = false,
                terminalInUse: Bool = false, sessionLeader: Bool = false) {
        self.ppid = ppid
        self.hadTTY = hadTTY
        self.exitedAgentLabel = exitedAgentLabel
        self.unusedServerPort = unusedServerPort
        self.parentBusy = parentBusy
        self.terminalInUse = terminalInUse
        self.sessionLeader = sessionLeader
    }
}

public enum AbandonRules {
    /// Precedence when several apply: agent exited, terminal unused, parent exited, unused server.
    /// (Agent exited names the real cause, so it is checked before anything about the terminal.)
    /// Never abandoned, unless its agent exited: an orphan in a tab that is still open, and an orphan
    /// that launchd started (no terminal, leads its own session).
    public static func decide(_ input: AbandonInput) -> AbandonReason? {
        let orphaned = input.ppid == 1
        // A live parent that is still busy means someone is working with this process.
        if !orphaned && input.parentBusy { return nil }

        if let label = input.exitedAgentLabel { return .agentExited(label: label) }
        if orphaned {
            // `(cmd &)` or `nohup cmd &` in a tab that is still open: the user's running work.
            if input.hadTTY && input.terminalInUse { return nil }
            // Managed by launchd: a LaunchAgent or a `brew services` service, launchd is its parent by design.
            if !input.hadTTY && input.sessionLeader { return nil }
            return input.hadTTY ? .terminalUnused : .parentExited
        }
        if let port = input.unusedServerPort { return .unusedServer(port: port) }
        return nil
    }

    /// The terminals (tty device numbers) that a tab still uses: a live process sits on it that is not an
    /// orphan and does not descend from an orphan on the same terminal. In practice that is the tab's shell
    /// (its parent, `login`, belongs to root, so the scan does not list it). An orphan's own children do not
    /// count: they would keep its terminal "in use" by themselves.
    public static func terminalsInUse(procs: [ProcInfo], byPid: [Int32: ProcInfo]) -> Set<UInt32> {
        var inUse = Set<UInt32>()
        for p in procs where !p.isZombie && p.ppid > 1 {
            guard let tty = p.ttyDev, !inUse.contains(tty) else { continue }
            let chain = ProcessChain.ancestors(of: p, byPid: byPid)
            if chain.contains(where: { $0.ppid == 1 && $0.ttyDev == tty }) { continue }
            inUse.insert(tty)
        }
        return inUse
    }
}

public enum LeftoverReason {
    /// "Its agent has closed · quiet for 1h 36m", "Nothing has used it for 3h 8m". Under a minute the
    /// time is left out ("What started it has closed"): it is not quiet yet, and "quiet for 0m" says nothing.
    public static func text(abandon: AbandonReason, idleSeconds: TimeInterval) -> String {
        guard idleSeconds >= 60 else { return abandon.text }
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
