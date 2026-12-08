// ProcessScanner.swift
// Layer: KeelCore / Memory / services.
// Lists the current user's processes through libproc (see Libproc.swift), measures memory and CPU,
// classifies agents / MCP servers, looks at the sockets of possible servers, and hands the flat list
// to LeftoverEngine (leftovers, quiet processes) and ReportBuilder (the report).
//
// Memory/CPU notes:
//  - Arguments and environment are read ONCE per process lifetime and only for "candidate"
//    processes (node, python, claude ...). The result is cached by (pid, start time).
//  - Caches are pruned for dead pids on every scan.
//  - Only the current report is kept; nothing accumulates.
// This class is not thread safe: call it from one serial queue only (AppModel does).
import Darwin
import Foundation

public protocol ProcessScanning {
    /// - idleThreshold: how long a process must be idle (and abandoned) to count as a leftover.
    func scan(idleThreshold: TimeInterval) -> ProcessReport
    /// The same, told how many conversations (open rollout files) each Codex background service holds
    /// open, by the server's pid. A service with an open conversation is in use, so it is never
    /// offered as a leftover.
    func scan(idleThreshold: TimeInterval, codexServiceThreads: [Int32: Int]) -> ProcessReport
    /// The idle clocks of what runs below a Codex service, to save: "pid:start" -> [lastActive, cpuNanos].
    func activityRecords() -> [String: [Double]]
    /// Gives back clocks saved by an earlier run (used once, at the first scan).
    func restoreActivity(_ records: [String: [Double]])
}

extension ProcessScanning {
    /// For scanners that do not know about Codex services (tests): the thread counts are ignored.
    public func scan(idleThreshold: TimeInterval, codexServiceThreads: [Int32: Int]) -> ProcessReport {
        scan(idleThreshold: idleThreshold)
    }

    /// For scanners that keep no clocks (tests): nothing to save.
    public func activityRecords() -> [String: [Double]] { [:] }

    /// For scanners that keep no clocks (tests): nothing to restore.
    public func restoreActivity(_ records: [String: [Double]]) {}
}

public final class ProcessScanner: ProcessScanning {

    /// Facts that never change during a process's life, so they are computed once.
    private struct StaticInfo {
        var startSec: UInt64
        var name: String
        var path: String
        /// Name for the screen ("claude" for a native Claude Code install; see ProcessClassifier).
        var displayName: String
        var kind: ProcKind
        var command: String
        var configDir: String?
        var codexHome: String?
        /// Arguments joined with secrets and prompts masked, at most 160 characters ("" when never read).
        var commandLine: String
        var envOrigin: String?
        var leftoverKind: String?
        /// Codex background service facts (nil / false / nil for every other process).
        var codexServiceRole: CodexServiceRole?
        var codexRemoteControl: Bool
        var codexResumeId: String?
        /// An agent driven through Claude Code's SDK (see `ProcInfo.sdkDriven`), from the full arguments.
        var sdkDriven: Bool
        /// `__CFBundleIdentifier` and `TERM_PROGRAM` from the environment (see `HostRules`). Names of apps, never secrets.
        var envBundleId: String?
        var envTermProgram: String?
        /// A Codex server that listens on a Unix socket: the terminal sessions' daemon (see `ProcInfo.codexListensUnix`).
        var codexListensUnix: Bool
        /// For Claude Code: the conversation it continues and the spare-worker signature (see `EditorChatArgs`), from
        /// the full arguments.
        var claudeSessionId: String?
        var spareWorker: Bool
    }

    private var staticCache: [pid_t: StaticInfo] = [:]
    /// Previous CPU reading per pid, used to turn cumulative CPU time into a percentage.
    /// `percent` is the value computed at that reading, reused when the next scan comes too soon.
    /// `startSec` tells a reused pid apart: a new process never inherits the old one's baseline.
    private var previousCPU: [pid_t: CPUReading] = [:]
    private typealias CPUReading = (startSec: UInt64, cpuNanos: UInt64, wallNanos: UInt64, percent: Double)
    /// A CPU percentage needs at least this much wall time between two readings. Extra scans
    /// (after a stop, when the panel opens) can land a few milliseconds after a scheduled one;
    /// a tiny burst over that span would read as 25% or more.
    private static let minCpuWindowNanos: UInt64 = 1_000_000_000

    /// Leftover bookkeeping (idle clocks, origins, agent links), pruned on every scan.
    private var engine = LeftoverEngine()
    /// Counts scans so sockets are inspected only on every 4th one.
    private var scanCounter = 0
    private static let socketEvery = 4
    /// The most processes below a Codex service whose sockets are looked at in one scan.
    private static let maxServiceSocketChecks = 80

    public init() {}

    public func scan(idleThreshold: TimeInterval) -> ProcessReport {
        scan(idleThreshold: idleThreshold, codexServiceThreads: [:])
    }

    public func scan(idleThreshold: TimeInterval, codexServiceThreads: [Int32: Int]) -> ProcessReport {
        scanCounter += 1
        let inspectSockets = scanCounter % ProcessScanner.socketEvery == 1
        let now = Date()
        let wallNow = DispatchTime.now().uptimeNanoseconds
        let myUid = getuid()
        let myPid = getpid()

        var procs: [ProcInfo] = []
        var alive = Set<pid_t>()
        var newCPU: [pid_t: CPUReading] = [:]

        for pid in Libproc.listPids() {
            if pid == myPid { continue }
            // Only our own processes: other users' processes are not ours to show or stop.
            guard let bsd = Libproc.bsdInfo(pid), bsd.uid == myUid else { continue }

            // A zombie has already exited; only its parent can clear it. No memory to measure.
            if bsd.isZombie {
                alive.insert(pid)
                procs.append(ProcInfo(pid: pid, ppid: bsd.ppid, startSec: bsd.startSec, name: bsd.name, path: "",
                                      footprint: 0, cpuPercent: 0, kind: .other, command: bsd.name,
                                      isZombie: true, hasTTY: bsd.hasTTY, ttyDev: bsd.tty,
                                      isSessionLeader: bsd.isSessionLeader))
                continue
            }
            guard let usage = Libproc.usage(pid) else { continue }
            alive.insert(pid)

            let info = staticInfo(pid: pid, bsd: bsd)

            // CPU percent = CPU time used since the last scan / wall time since the last scan.
            let cpuNanos = Libproc.ticksToNanoseconds(usage.cpuTicks)
            // Less than 1 s since the last reading is too short to measure: reuse the earlier value
            // and keep the earlier baseline, so the next full interval is measured correctly.
            var cpuPercent = 0.0
            if let before = previousCPU[pid], before.startSec == bsd.startSec, wallNow > before.wallNanos,
               cpuNanos >= before.cpuNanos {
                if wallNow - before.wallNanos < ProcessScanner.minCpuWindowNanos {
                    cpuPercent = before.percent
                    newCPU[pid] = before
                } else {
                    cpuPercent = Double(cpuNanos - before.cpuNanos) / Double(wallNow - before.wallNanos) * 100
                    newCPU[pid] = (bsd.startSec, cpuNanos, wallNow, cpuPercent)
                }
            } else {
                newCPU[pid] = (bsd.startSec, cpuNanos, wallNow, 0)
            }

            // The working directory is only needed for agents (it names the session).
            let cwd: String? = info.kind.isAgent ? Libproc.cwd(pid) : nil

            procs.append(ProcInfo(pid: pid, ppid: bsd.ppid, startSec: bsd.startSec, name: info.name,
                                  path: info.path, footprint: usage.footprint, cpuPercent: cpuPercent,
                                  kind: info.kind, command: info.command, configDir: info.configDir,
                                  codexHome: info.codexHome, cwd: cwd, commandLine: info.commandLine,
                                  envOrigin: info.envOrigin, leftoverKind: info.leftoverKind,
                                  hasTTY: bsd.hasTTY, cpuNanos: cpuNanos, displayName: info.displayName,
                                  codexServiceRole: info.codexServiceRole,
                                  codexRemoteControl: info.codexRemoteControl,
                                  codexResumeId: info.codexResumeId,
                                  ttyDev: bsd.tty, isSessionLeader: bsd.isSessionLeader,
                                  sdkDriven: info.sdkDriven, envBundleId: info.envBundleId,
                                  envTermProgram: info.envTermProgram,
                                  codexListensUnix: info.codexListensUnix,
                                  claudeSessionId: info.claudeSessionId, spareWorker: info.spareWorker))
        }

        // Forget processes that are gone. Only the dead entries are removed: on most scans none died, and
        // rebuilding the whole cache (hundreds of entries, ~10 strings each) on every tick was pure churn.
        for pid in staticCache.keys.filter({ !alive.contains($0) }) { staticCache[pid] = nil }
        previousCPU = newCPU

        // Sockets: only candidate servers, and only on every 4th scan. Results from other scans
        // are not passed on, so "last seen a connection" is never refreshed by stale data.
        var fresh: [pid_t: SocketSnapshot] = [:]
        if inspectSockets {
            // What a Codex background service started is looked at too (its port, and whether an install
            // still talks to the network), at most 80 processes per look.
            var byPid: [Int32: ProcInfo] = [:]
            for p in procs { byPid[p.pid] = p }
            let belowService = LeftoverEngine.serviceDescendantPids(procs: procs, byPid: byPid)
            var belowChecked = 0
            for p in procs where !p.isZombie {
                var wanted = false
                if let kind = p.leftoverKind, LeftoverClassifier.needsSocketCheck(kindLabel: kind) { wanted = true }
                if !wanted, belowService.contains(p.pid), belowChecked < ProcessScanner.maxServiceSocketChecks {
                    wanted = true
                    belowChecked += 1
                }
                guard wanted else { continue }
                if let snap = SocketInspector.inspect(pid: p.pid) { fresh[p.pid] = snap }
            }
        }

        let leftovers = engine.update(procs: procs, sockets: fresh, idleThreshold: idleThreshold,
                                      ownPid: myPid, now: now, codexServiceThreads: codexServiceThreads)
        var report = ReportBuilder.build(procs: procs, now: now, leftovers: leftovers, ownPid: myPid,
                                         inUseCodexService: engine.inUseCodexService,
                                         codexServiceThreads: codexServiceThreads,
                                         activity: engine.serviceActivity, ports: engine.listenPorts)
        report.quiet = engine.quiet
        return report
    }

    /// The idle clocks of what runs below a Codex service (see `LeftoverEngine.activityRecords`).
    public func activityRecords() -> [String: [Double]] {
        engine.activityRecords()
    }

    public func restoreActivity(_ records: [String: [Double]]) {
        engine.restoreActivity(records)
    }

    /// Current working directories of all of the user's processes. Used once per workspace scan to
    /// find worktrees that are "in use" (a shell or editor sits inside them).
    public static func userCwds() -> [String] {
        Array(Set(userCwdOwners().map { $0.path }))
    }

    /// Like `userCwds`, but with the name of the process, so the UI can say "In use by node".
    public static func userCwdOwners() -> [(path: String, name: String)] {
        let myUid = getuid()
        var result: [(path: String, name: String)] = []
        for pid in Libproc.listPids() {
            guard let bsd = Libproc.bsdInfo(pid), bsd.uid == myUid, let dir = Libproc.cwd(pid) else { continue }
            result.append((dir, bsd.name))
        }
        return result
    }

    // MARK: - Static info (cached)

    private func staticInfo(pid: pid_t, bsd: Libproc.BSDInfo) -> StaticInfo {
        // The same pid with a different start time is a different process (pid reuse); a different
        // name with the same start time means the process exec'd into another program.
        if let cached = staticCache[pid], cached.startSec == bsd.startSec, cached.name == bsd.name { return cached }

        let path = Libproc.path(pid)
        var args: [String] = []
        var configDir: String?
        var codexHome: String?
        var envOrigin: String?
        var envBundleId: String?
        var envTermProgram: String?

        // Arguments (and a few environment keys) are read once per process, only for names that
        // could be an agent, an MCP server or a dev tool.
        if ProcessClassifier.isArgsCandidate(name: bsd.name, path: path)
            || LeftoverClassifier.needsArgs(name: bsd.name, path: path),
           let bytes = Libproc.rawArgs(pid),
           let parsed = ProcArgsParser.parse(bytes: bytes) {
            args = parsed.args
            configDir = parsed.env["CLAUDE_CONFIG_DIR"]
            codexHome = parsed.env["CODEX_HOME"]
            envOrigin = OriginResolver.fromEnv(parsed.env)
            envBundleId = parsed.env["__CFBundleIdentifier"].flatMap { $0.isEmpty ? nil : $0 }
            envTermProgram = parsed.env["TERM_PROGRAM"].flatMap { $0.isEmpty ? nil : $0 }
        }

        let kind = ProcessClassifier.classify(name: bsd.name, path: path, args: args)
        let command = ProcessClassifier.shortCommand(name: bsd.name, args: args)
        // Classify on the raw text (a flag may sit after a long path). `joined` is a local that is
        // dropped when this function returns; what is KEPT is the redacted version, because a
        // command line can hold secrets (--token abc) or an agent's prompt (claude -p "...").
        let joined = ProcessClassifier.classificationText(name: bsd.name, args: args)
        let leftoverKind = LeftoverClassifier.kind(name: bsd.name, path: path, commandLine: joined, kind: kind)
        let commandLine = String(ProcessClassifier.redactedCommandLine(args: args, isAgent: kind.isAgent).prefix(160))
        // Whether an app drives the agent (an editor's chat panel, an agent app): from ALL the arguments, before they
        // are dropped, because the flag can sit beyond the 160 characters kept above.
        let sdkDriven = kind.isAgent && ProcessClassifier.isStreamJsonDriven(args: args)
        // Codex facts come from the arguments (dropped right here): the part of the service this is,
        // whether it takes remote clients, whether it is the terminal sessions' daemon (`--listen unix://`) or a
        // server an editor extension or app started over stdio, and the thread id of `codex resume <id>`.
        var codexRole: CodexServiceRole?
        var remoteControl = false
        var listensUnix = false
        var resumeId: String?
        if kind == .codexAppServer {
            codexRole = ProcessClassifier.codexServiceRole(args: args)
            remoteControl = ProcessClassifier.codexRemoteControl(args: args)
            listensUnix = ProcessClassifier.codexListensUnix(args: args)
        } else if kind == .codex {
            resumeId = ProcessClassifier.codexResumeId(args: args)
        }
        // Claude Code: which conversation it continues (`--resume <id>`; the id is checked before it is kept) and the
        // signature of an editor extension's spare worker. Also from the full arguments, for the same reason.
        var claudeSessionId: String?
        var spareWorker = false
        if kind == .claudeCode {
            claudeSessionId = EditorChatArgs.sessionId(args: args)
            spareWorker = EditorChatArgs.isSpareWorker(args: args)
        }
        let info = StaticInfo(startSec: bsd.startSec, name: bsd.name, path: path,
                              displayName: ProcessClassifier.displayName(name: bsd.name, path: path), kind: kind,
                              command: command, configDir: configDir, codexHome: codexHome,
                              commandLine: commandLine, envOrigin: envOrigin, leftoverKind: leftoverKind,
                              codexServiceRole: codexRole, codexRemoteControl: remoteControl,
                              codexResumeId: resumeId, sdkDriven: sdkDriven, envBundleId: envBundleId,
                              envTermProgram: envTermProgram, codexListensUnix: listensUnix,
                              claudeSessionId: claudeSessionId, spareWorker: spareWorker)
        staticCache[pid] = info
        return info
    }
}
