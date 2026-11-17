// FreezeRules.swift
// Layer: KeelCore / Memory / rules (pure: no clock, no files, no processes).
// "Also freeze running commands" (under Pause agents when memory is tight): which processes may be frozen
// with SIGSTOP and when. Two pure pieces:
//   - `FreezeRules`: from a process snapshot and the working sessions, the identities (pid + start time) of
//     the commands those agents started. Descendants only; never the agent itself, MCP servers, Keel's own
//     scripts, other users' processes, apps, system programs or anything whose start time is unknown.
//   - `FreezeSchedule`: the timing. Only while a memory hold is active AND the polled pressure is Critical;
//     at most 90 s in a row, then at least 30 s of rest; continue 10 s after the pressure left Critical.
// The side effects (signals, the crash-safety file, the watchdog) are `ProcessFreezer`; reading the process
// table is `FreezeSnapshotReader`.
import Foundation

/// One process as the freeze selection sees it. The reader fills `kind` and `isKeelScript` for the
/// descendants of a session only (reading arguments costs a system call per process).
public struct FreezeProc: Equatable {
    public var pid: Int32
    public var ppid: Int32
    /// nil when the start time could not be read: such a process is never frozen (it has no identity).
    public var startSec: UInt64?
    public var uid: UInt32
    public var name: String
    public var path: String
    public var kind: ProcKind
    /// Runs one of Keel's own scripts (keel-guard.sh, keel-hook.sh, keel-statusline.sh).
    public var isKeelScript: Bool
    public var isZombie: Bool
    /// Already stopped by someone else (Ctrl-Z, another tool): Keel leaves it alone, so it never continues it.
    public var isStopped: Bool

    public init(pid: Int32, ppid: Int32, startSec: UInt64?, uid: UInt32, name: String, path: String = "",
                kind: ProcKind = .other, isKeelScript: Bool = false, isZombie: Bool = false,
                isStopped: Bool = false) {
        self.pid = pid
        self.ppid = ppid
        self.startSec = startSec
        self.uid = uid
        self.name = name
        self.path = path
        self.kind = kind
        self.isKeelScript = isKeelScript
        self.isZombie = isZombie
        self.isStopped = isStopped
    }
}

/// Why a process is not frozen.
public enum FreezeExclusion: Equatable {
    /// Keel itself (its own pid).
    case keel
    /// Owned by another user (root, a service): not ours to signal.
    case notMine
    case zombie
    /// An agent process (Claude Code, Codex ...): freezing a foreground terminal process triggers shell job
    /// control and breaks the session. Its children are still looked at (an npm-installed Codex is a node
    /// wrapper around the native program that starts the commands).
    case agent
    /// An MCP server (and everything below it): an in-flight MCP call would hang.
    case mcp
    /// The Codex background service (and everything below it): it serves every session.
    case codexService
    /// One of Keel's own scripts (and what they started, such as the guard's `sleep`).
    case keelScript
    /// Inside an app bundle (Terminal, iTerm2, editors, browsers): freezing a window freezes its whole app.
    case appBundle
    /// A system program (macOS's own folders).
    case systemPath
    /// Already stopped by someone else.
    case alreadyStopped

    /// True when the processes below this one are left alone too.
    public var skipsSubtree: Bool {
        switch self {
        case .keel, .notMine, .mcp, .codexService, .keelScript, .appBundle: return true
        case .zombie, .agent, .systemPath, .alreadyStopped: return false
        }
    }
}

public enum FreezeRules {
    /// Folders of macOS's own programs. `/bin` and `/usr/bin` are not listed: `sh`, `make`, `sleep` and
    /// `git` live there and are exactly the commands that get frozen.
    static let systemPathPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/", "/usr/lib/"]

    /// Shells and the like: their arguments are read (once) to tell Keel's own scripts from other commands.
    static let shellNames: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish", "csh", "tcsh"]

    /// The script names that are Keel's own (the old Tend names too). The ask script waits for an answer from Keel:
    /// freezing it would hold that answer back until the thaw.
    static let keelScriptNames: [String] = [
        KeelScripts.statusLineName, KeelScripts.hookName, KeelScripts.guardName, KeelScripts.askName,
        KeelScripts.subagentName,
        KeelScripts.legacyStatusLineName, KeelScripts.legacyHookName, KeelScripts.legacyGuardName
    ]

    /// True when the program is a shell (its arguments name the script it runs).
    public static func isShell(name: String) -> Bool {
        shellNames.contains(name.lowercased())
    }

    /// True when the process name or one of its arguments names one of Keel's scripts.
    public static func isKeelScript(name: String, args: [String]) -> Bool {
        for script in keelScriptNames {
            if name == script { return true }
            if args.contains(where: { $0.contains(script) }) { return true }
        }
        return false
    }

    /// Why `proc` must not be frozen, or nil when it may be.
    public static func exclusion(of proc: FreezeProc, myUid: UInt32, ownPid: Int32) -> FreezeExclusion? {
        if proc.pid <= 1 || proc.pid == ownPid { return .keel }
        if proc.uid != myUid { return .notMine }
        if proc.isZombie { return .zombie }
        if proc.isKeelScript { return .keelScript }
        if proc.kind == .mcp { return .mcp }
        if proc.kind == .codexAppServer { return .codexService }
        if proc.kind.isAgent { return .agent }
        if proc.path.contains(".app/") { return .appBundle }
        if systemPathPrefixes.contains(where: { proc.path.hasPrefix($0) }) { return .systemPath }
        if proc.isStopped { return .alreadyStopped }
        return nil
    }

    /// Every process below `roots` (children, grandchildren ...), from a map of pid to parent pid. The roots
    /// themselves are in the result only when one root sits inside another's tree. The reader uses it to read
    /// paths and arguments for these processes only.
    public static func descendantPids(of roots: [Int32], parentOf: [Int32: Int32]) -> Set<Int32> {
        var children: [Int32: [Int32]] = [:]
        for (pid, ppid) in parentOf { children[ppid, default: []].append(pid) }
        var seen = Set<Int32>()
        var stack = roots
        while let next = stack.popLast() {
            for child in children[next] ?? [] where seen.insert(child).inserted {
                stack.append(child)
            }
        }
        return seen
    }

    /// The commands to freeze: every non-excluded process below the working sessions, by identity.
    /// - sessions: the working Claude Code and Codex session processes (pid + start time). A session whose
    ///   pid now has another start time is skipped (the pid was reused).
    /// - alreadyFrozen: identities Keel froze earlier in this stretch (they are not frozen twice).
    /// An excluded MCP server, Keel script, app, other user's or Keel's own process takes everything below it
    /// out too; an agent, a zombie, a system program or a stopped process is skipped on its own and its
    /// children are still looked at. Oldest first.
    public static func select(procs: [FreezeProc], sessions: [ProcKey], myUid: UInt32, ownPid: Int32,
                              alreadyFrozen: Set<ProcKey> = []) -> [ProcKey] {
        var byPid: [Int32: FreezeProc] = [:]
        var children: [Int32: [Int32]] = [:]
        for proc in procs {
            byPid[proc.pid] = proc
            children[proc.ppid, default: []].append(proc.pid)
        }
        var result: [ProcKey] = []
        var visited = Set<Int32>()
        for session in sessions {
            guard let root = byPid[session.pid], root.startSec == session.startSec else { continue }
            var stack = children[root.pid] ?? []
            while let pid = stack.popLast() {
                guard visited.insert(pid).inserted, let proc = byPid[pid] else { continue }
                let reason = exclusion(of: proc, myUid: myUid, ownPid: ownPid)
                if let reason = reason, reason.skipsSubtree { continue }
                if reason == nil, let start = proc.startSec {
                    let key = ProcKey(pid: proc.pid, startSec: start)
                    if !alreadyFrozen.contains(key) { result.append(key) }
                }
                stack.append(contentsOf: children[pid] ?? [])
            }
        }
        return result.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
    }
}
