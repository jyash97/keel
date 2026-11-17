// LeftoverEngine.swift
// Layer: KeelCore / Leftovers / rules (pure; a value type that remembers a little between scans).
// Combines everything: for each candidate process it updates idle tracking, remembers its origin
// and agent parent, applies the guards, decides "abandoned", and returns the leftovers.
//   Stale = Idle AND Abandoned (never just one of them).
// No IO and no clock: the scanner passes in the processes, socket snapshots and `now`.
import Foundation

public enum ProcessChain {
    /// Parents of `proc`, nearest first, as far as the scan can see (max 32 hops, loop safe).
    public static func ancestors(of proc: ProcInfo, byPid: [Int32: ProcInfo]) -> [ProcInfo] {
        var result: [ProcInfo] = []
        var seen: Set<Int32> = [proc.pid]
        var current = proc.ppid
        while current > 1, result.count < 32, !seen.contains(current), let parent = byPid[current] {
            result.append(parent)
            seen.insert(current)
            current = parent.ppid
        }
        return result
    }
}

public struct LeftoverEngine {
    private struct AgentLink: Equatable {
        var root: ProcKey
        var label: String
    }

    private var idle: [ProcKey: IdleState] = [:]
    private var servers: [ProcKey: ServerState] = [:]
    private var agentLinks: [ProcKey: AgentLink] = [:]
    private var origins: [ProcKey: String] = [:]
    /// When each zombie was first seen. A zombie is listed only after `zombieMinSeconds`, because
    /// short-lived processes pass through the zombie state for an instant before their parent
    /// collects them, and listing those made the Leftovers section flicker.
    private var zombieSeen: [ProcKey: Date] = [:]
    public static let zombieMinSeconds: TimeInterval = 5
    /// Since when each Codex background service has been used by nothing at all (see `update`).
    private var serviceUnusedSince: [ProcKey: Date] = [:]

    /// Processes that are NOT leftovers (their parent is alive) but have been quiet for the whole
    /// idle threshold: no CPU time change and, for a server, no client. Replaced on every `update`.
    /// `IdleReportRules` turns these (and the idle agent sessions) into the "Idle for a while" list.
    public private(set) var quiet: [QuietProcess] = []

    /// Apps that can start the Codex background service: the Codex and ChatGPT desktop apps and the
    /// editors that host the Codex extension. While one of them runs, the service counts as in use.
    static let codexHostApps: Set<String> = ["Codex", "ChatGPT", "Cursor", "Visual Studio Code", "Code",
                                             "Code - Insiders", "Visual Studio Code - Insiders",
                                             "VSCodium", "Windsurf"]

    /// The Codex servers (and their updaters) that are in use as of the latest `update`, by pid. They
    /// are guarded (see `LeftoverGuards`), so no list offers them for stopping.
    public private(set) var inUseCodexService: Set<Int32> = []

    /// What the engine knows about each process below a Codex background service (not the service itself):
    /// how long it has used no CPU, and how long its connections have not changed. Replaced on every
    /// `update`. `ReportBuilder` turns these into the idle time of the service's command trees.
    public private(set) var serviceActivity: [ProcKey: ProcessActivity] = [:]
    /// The TCP port each process below a Codex background service listens on (remembered between the
    /// scans that look at sockets).
    public private(set) var listenPorts: [ProcKey: UInt16] = [:]

    /// The clocks behind `serviceActivity`.
    private struct ActivityClock: Equatable {
        /// The last time the process used CPU (or the first time it was seen).
        var lastActive: Date
        /// Established TCP connections at the last socket check, nil before the first one.
        var established: Int?
        /// The last time that number changed (or the first time it was read).
        var lastConnChange: Date
        /// The process's total CPU time at the last scan, saved with the clock (see `activityRecords`).
        var cpuNanos: UInt64
    }
    private var activityClocks: [ProcKey: ActivityClock] = [:]

    /// A clock saved by an earlier run of Keel (see `restoreActivity`).
    private struct SavedClock: Equatable {
        var lastActive: Date
        var cpuNanos: UInt64
    }
    /// Clocks restored at launch; each is used once, at the first scan that sees its process, then dropped.
    private var savedClocks: [ProcKey: SavedClock] = [:]
    /// A process using at least this much CPU counts as busy. A little CPU time that trickles in (a file
    /// watcher, a timer) is below it, so it does not keep a dev server awake for ever.
    static let activeCpuPercent = 1.0

    public init() {}

    /// Number of entries remembered (tests use it to check that dead pids are pruned).
    public var trackedCount: Int {
        idle.count + servers.count + agentLinks.count + origins.count + zombieSeen.count + serviceUnusedSince.count
            + activityClocks.count + listenPorts.count + savedClocks.count
    }

    /// - codexServiceThreads: open conversations (rollout files) per Codex server pid, from the
    ///   previous look at the service. A server that holds one is in use for as long as it does (Codex
    ///   keeps a conversation loaded for up to 30 minutes after its terminal left).
    public mutating func update(procs: [ProcInfo], sockets: [Int32: SocketSnapshot],
                                idleThreshold: TimeInterval, ownPid: Int32, now: Date,
                                codexServiceThreads: [Int32: Int] = [:]) -> [Leftover] {
        var byPid: [Int32: ProcInfo] = [:]
        for p in procs { byPid[p.pid] = p }
        let aliveKeys = Set(procs.map { $0.key })

        var leftovers: [Leftover] = []
        var keepIdle = Set<ProcKey>()
        // Is the Codex app, or an editor that hosts the Codex extension, running?
        let codexHostRunning = procs.contains { !$0.isZombie && Self.codexHostApps.contains($0.bundleName ?? "") }

        // The Codex background service. A plain terminal `codex` starts it and every later terminal
        // session shares it, so "its parent is launchd" says nothing. A server is IN USE when any of these
        // holds: it takes remote clients (`--remote-control`); a Codex session runs; a host app runs;
        // its parent is a live process (not launchd); or it holds an open conversation. An in-use
        // server and its updater are guarded: never a leftover, never offered for stopping. A server
        // that nothing uses becomes a leftover only after it has been unused for the idle threshold.
        let liveCodexSession = procs.contains { !$0.isZombie && $0.kind == .codex }
        let codexServers = procs.filter { $0.codexRole == .server && !$0.isZombie }
        var inUse = Set<Int32>()
        for server in codexServers {
            let parentAlive = server.ppid > 1 && (byPid[server.ppid].map { !$0.isZombie } ?? false)
            let used = server.codexRemoteControl || liveCodexSession || codexHostRunning || parentAlive
                || (codexServiceThreads[server.pid] ?? 0) > 0
            if used {
                inUse.insert(server.pid)
                serviceUnusedSince[server.key] = nil
            } else if serviceUnusedSince[server.key] == nil {
                serviceUnusedSince[server.key] = now
            }
        }
        for updater in procs where updater.codexRole == .updater && !updater.isZombie {
            if codexServers.contains(where: { $0.codexHome == updater.codexHome && inUse.contains($0.pid) }) {
                inUse.insert(updater.pid)
            }
        }
        inUseCodexService = inUse

        for p in procs {
            let key = p.key

            // Zombies: listed once they have been around for a few seconds, never stoppable, no idle logic.
            if p.isZombie {
                let firstSeen = zombieSeen[key] ?? now
                zombieSeen[key] = firstSeen
                if now.timeIntervalSince(firstSeen) < Self.zombieMinSeconds { continue }
                let parentName = byPid[p.ppid]?.name ?? "its parent"
                let chain = ProcessChain.ancestors(of: p, byPid: byPid)
                leftovers.append(Leftover(
                    pid: p.pid, ppid: p.ppid, parentName: parentName, startSec: p.startSec, name: p.name,
                    kindLabel: "Zombie", origin: OriginResolver.fromChain(chain) ?? OriginResolver.unknown,
                    reasonText: LeftoverReason.zombieText(parentName: parentName), idleSeconds: 0,
                    footprint: 0, cpuPercent: 0, uptimeSeconds: Self.uptime(p, now: now),
                    isZombie: true, isIdle: true, port: nil, shortCommand: "", displayName: p.displayName))
                continue
            }
            guard let kind = p.leftoverKind else { continue }

            let chain = ProcessChain.ancestors(of: p, byPid: byPid)

            // 1. Remember the origin and the agent while the parents are alive. The Codex background
            //    service is its own origin, and a process below it is the service's, not a session's
            //    (OriginResolver treats the service as a boundary), so neither gets an agent link.
            if kind == LeftoverClassifier.codexAppServer {
                origins[key] = OriginResolver.codexService
            } else if let origin = OriginResolver.fromChain(chain) {
                origins[key] = origin
            }
            if kind != LeftoverClassifier.codexAppServer, let root = OriginResolver.agentRoot(in: chain) {
                agentLinks[key] = AgentLink(root: root.key, label: root.kind.label)
            }

            // 2. Idle tracking (also for the parent, so "busy parent" can be answered).
            keepIdle.insert(key)
            idle[key] = IdleTracker.update(previous: idle[key], cpuNanos: p.cpuNanos, cpuPercent: p.cpuPercent,
                                           startDate: Date(timeIntervalSince1970: TimeInterval(p.startSec)),
                                           threshold: idleThreshold, now: now)
            if p.ppid > 1, let parent = byPid[p.ppid] {
                keepIdle.insert(parent.key)
                idle[parent.key] = IdleTracker.update(previous: idle[parent.key], cpuNanos: parent.cpuNanos,
                                                      cpuPercent: parent.cpuPercent,
                                                      startDate: Date(timeIntervalSince1970: TimeInterval(parent.startSec)),
                                                      threshold: idleThreshold, now: now)
            }

            // 3. Server activity (only when a socket check ran, or we already track it).
            if LeftoverClassifier.canBeServer(kindLabel: kind), sockets[p.pid] != nil || servers[key] != nil {
                servers[key] = ServerActivity.update(previous: servers[key], snapshot: sockets[p.pid], now: now)
            }

            // 4. Guards: protected processes are never leftovers. A Codex service in use is one.
            if LeftoverGuards.reason(for: p, ancestors: chain, ownPid: ownPid, inUseCodexService: inUse) != nil {
                continue
            }

            // 5. Abandoned?
            var decided: AbandonReason?
            if kind == LeftoverClassifier.codexAppServer {
                // The Codex background service: its parent is launchd by design (or the first terminal
                // session that started it), so the usual rules do not apply. Only a server that nothing
                // has used for the whole idle threshold is abandoned; its updater and the short
                // `daemon start|stop` commands never are (the updater goes with its server).
                if p.codexRole == .server, let since = serviceUnusedSince[key],
                   now.timeIntervalSince(since) >= idleThreshold {
                    decided = AbandonReason.codexServiceUnused
                } else {
                    decided = nil
                }
            } else {
                var exitedLabel: String?
                // Something the Codex service started is the service's: it has no session to exit.
                let underCodexService = chain.contains { $0.kind == .codexAppServer }
                // The service's command trees own idle reporting for what it started (CommandTreeRules). Only the
                // Codex app's own service (grouped with the app, no trees) keeps the leftover rules.
                if underCodexService && !chain.contains(where: { $0.bundleName == "Codex" }) { continue }
                if !underCodexService, let link = agentLinks[key], !aliveKeys.contains(link.root) {
                    exitedLabel = link.label
                }
                var parentBusy = false
                if p.ppid > 1, let parent = byPid[p.ppid] {
                    parentBusy = IdleTracker.wasBusyRecently(idle[parent.key], now: now)
                }
                let input = AbandonInput(ppid: p.ppid, hadTTY: p.hasTTY, exitedAgentLabel: exitedLabel,
                                         unusedServerPort: ServerActivity.unusedPort(servers[key], threshold: idleThreshold, now: now),
                                         parentBusy: parentBusy)
                decided = AbandonRules.decide(input)
            }
            guard let reason = decided else { continue }
            // An unused server whose parent is a live process on a terminal is most likely a dev
            // server the user left running in an open tab on purpose. It is not a leftover: "Idle for
            // a while" (findQuiet below) lists it once it has been quiet for the idle threshold, with
            // the memory floor, its own stop icon and the notification. Its idle clock and server
            // state were updated above, so findQuiet can judge it.
            if case .unusedServer = reason, p.hasTTY, p.ppid > 1 { continue }

            // 6. Idle? An unused server counts as idle through its own (connection) clock.
            guard let state = idle[key] else { continue }   // always set in step 2; never crash on it
            let idleSecs = IdleTracker.idleSeconds(state, now: now)
            let isIdle = IdleTracker.isIdle(state, threshold: idleThreshold, now: now)
            // "Recently orphaned" only makes sense for exited parents; a busy server is just a server.
            // A Codex service that is still busy (it may be finishing a turn) is not a leftover yet.
            if !isIdle {
                if case .unusedServer = reason { continue }
                if reason == AbandonReason.codexServiceUnused { continue }
            }

            leftovers.append(Leftover(
                pid: p.pid, ppid: p.ppid, parentName: byPid[p.ppid]?.name ?? (p.ppid == 1 ? "launchd" : "unknown"),
                startSec: p.startSec, name: p.name, kindLabel: kind,
                origin: origins[key] ?? p.envOrigin ?? OriginResolver.unknown,
                reasonText: LeftoverReason.text(abandon: reason, idleSeconds: idleSecs)
                    + (LeftoverClassifier.reasonNote(kindLabel: kind).map { " · " + $0 } ?? ""),
                idleSeconds: Int(idleSecs), footprint: p.footprint, cpuPercent: p.cpuPercent,
                uptimeSeconds: Self.uptime(p, now: now), isZombie: false, isIdle: isIdle,
                port: servers[key]?.port, shortCommand: p.commandLine,
                displayName: p.displayName))
        }

        // Forget processes that are gone (and parents nobody tracks any more).
        idle = idle.filter { keepIdle.contains($0.key) }
        servers = servers.filter { aliveKeys.contains($0.key) }
        agentLinks = agentLinks.filter { aliveKeys.contains($0.key) }
        origins = origins.filter { aliveKeys.contains($0.key) }
        zombieSeen = zombieSeen.filter { aliveKeys.contains($0.key) }
        serviceUnusedSince = serviceUnusedSince.filter { aliveKeys.contains($0.key) }

        quiet = findQuiet(procs: procs, byPid: byPid, leftoverPids: Set(leftovers.map { $0.pid }),
                          idleThreshold: idleThreshold, ownPid: ownPid, now: now)
        updateServiceActivity(procs: procs, byPid: byPid, sockets: sockets, idleThreshold: idleThreshold, now: now)

        // Oldest first, never by size: a size order made rows swap places every refresh.
        return leftovers.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
    }

    // MARK: - Below the Codex background service

    /// The pids of the processes that sit below a Codex server (children, grandchildren ...). The server
    /// itself and its updater are not in the set.
    static func serviceDescendantPids(procs: [ProcInfo], byPid: [Int32: ProcInfo]) -> Set<Int32> {
        guard procs.contains(where: { $0.codexRole == .server && !$0.isZombie }) else { return [] }
        var out = Set<Int32>()
        for p in procs where p.codexRole == nil && !p.isZombie {
            var current = p
            var steps = 0
            while steps < 40, let parent = byPid[current.ppid] {
                if parent.codexRole == .server {
                    out.insert(p.pid)
                    break
                }
                current = parent
                steps += 1
            }
        }
        return out
    }

    /// Keeps the activity clocks of what runs below a Codex server: one for CPU, one for connections.
    private mutating func updateServiceActivity(procs: [ProcInfo], byPid: [Int32: ProcInfo],
                                                sockets: [Int32: SocketSnapshot],
                                                idleThreshold: TimeInterval, now: Date) {
        let below = Self.serviceDescendantPids(procs: procs, byPid: byPid)
        var clocks: [ProcKey: ActivityClock] = [:]
        var result: [ProcKey: ProcessActivity] = [:]
        var ports = listenPorts
        for p in procs where below.contains(p.pid) {
            let key = p.key
            var clock: ActivityClock
            if let before = activityClocks[key] {
                clock = before
                if p.cpuPercent >= Self.activeCpuPercent { clock.lastActive = now }
                clock.cpuNanos = p.cpuNanos
            } else if let saved = savedClocks[key], p.cpuNanos >= saved.cpuNanos,
                      p.cpuNanos - saved.cpuNanos < IdleTracker.negligibleCpuNanos,
                      p.cpuPercent < Self.activeCpuPercent {
                // Keel was relaunched: the process did (almost) nothing since the clock was saved, so the
                // saved time still holds. Any real CPU use since then starts the clock now, below.
                clock = ActivityClock(lastActive: saved.lastActive, established: nil, lastConnChange: now,
                                      cpuNanos: p.cpuNanos)
            } else {
                // First sight: how long it was quiet before is unknown, so the clock starts now, unless
                // the process is older than the threshold and has hardly used any CPU at all.
                let start = Date(timeIntervalSince1970: TimeInterval(p.startSec))
                let oldAndQuiet = now.timeIntervalSince(start) > idleThreshold
                    && p.cpuNanos < IdleTracker.negligibleCpuNanos && p.cpuPercent < Self.activeCpuPercent
                clock = ActivityClock(lastActive: oldAndQuiet ? start : now, established: nil, lastConnChange: now,
                                      cpuNanos: p.cpuNanos)
            }
            if let snap = sockets[p.pid] {
                if let port = snap.listenPort { ports[key] = port }
                // A client (a browser tab) connected to the port it serves counts as use.
                if snap.inbound > 0 { clock.lastActive = now }
                if let was = clock.established, was != snap.established { clock.lastConnChange = now }
                clock.established = snap.established
            }
            clocks[key] = clock
            let idleSecs = Int(max(0, now.timeIntervalSince(clock.lastActive)))
            var quietSecs: Int?
            if clock.established != nil { quietSecs = Int(max(0, now.timeIntervalSince(clock.lastConnChange))) }
            result[key] = ProcessActivity(idleSeconds: idleSecs, networkQuietSeconds: quietSecs)
        }
        activityClocks = clocks
        serviceActivity = result
        listenPorts = ports.filter { clocks[$0.key] != nil }
        // Saved clocks are used at the first scan only.
        savedClocks = [:]
    }

    /// The CPU clocks of what runs below a Codex server, for saving: "pid:start" -> [lastActive, cpuNanos].
    /// Only pids, start times and two numbers: nothing about what the process does.
    public func activityRecords() -> [String: [Double]] {
        var out: [String: [Double]] = [:]
        for (key, clock) in activityClocks {
            out["\(key.pid):\(key.startSec)"] = [clock.lastActive.timeIntervalSince1970, Double(clock.cpuNanos)]
        }
        return out
    }

    /// Clocks saved by an earlier run of Keel. Used once, at the first scan.
    public mutating func restoreActivity(_ records: [String: [Double]]) {
        var saved: [ProcKey: SavedClock] = [:]
        for (text, values) in records {
            let parts = text.split(separator: ":")
            guard parts.count == 2, values.count == 2, let pid = Int32(parts[0]), let start = UInt64(parts[1]),
                  values[0].isFinite, values[1].isFinite, values[1] >= 0, values[1] < 1.0e18 else { continue }
            saved[ProcKey(pid: pid, startSec: start)] = SavedClock(
                lastActive: Date(timeIntervalSince1970: values[0]), cpuNanos: UInt64(values[1]))
        }
        savedClocks = saved
    }

    // MARK: - Quiet candidates ("Idle for a while")

    /// How many descendants of one process are looked at (memory sum and stop list).
    private static let maxTreeWalk = 400
    /// How many stop targets one quiet process carries.
    private static let maxTargets = 50

    /// Candidate kinds that are quiet for the whole threshold, whose parent is alive, that are not
    /// leftovers, not guarded and not inside an agent's tree (a session counts its own tree).
    private func findQuiet(procs: [ProcInfo], byPid: [Int32: ProcInfo], leftoverPids: Set<Int32>,
                           idleThreshold: TimeInterval, ownPid: Int32, now: Date) -> [QuietProcess] {
        var children: [Int32: [Int32]] = [:]
        for p in procs { children[p.ppid, default: []].append(p.pid) }

        var found: [QuietProcess] = []
        var foundPids = Set<Int32>()
        for p in procs {
            guard !p.isZombie, p.ppid > 1, byPid[p.ppid] != nil, !leftoverPids.contains(p.pid),
                  let label = p.leftoverKind, let kind = IdleKind.from(leftoverKind: label),
                  let state = idle[p.key], IdleTracker.isIdle(state, threshold: idleThreshold, now: now)
            else { continue }
            let chain = ProcessChain.ancestors(of: p, byPid: byPid)
            if OriginResolver.agentRoot(in: chain) != nil { continue }
            // What the Codex background service started is counted in the service's own row.
            if chain.contains(where: { $0.kind == .codexAppServer }) { continue }
            if LeftoverGuards.reason(for: p, ancestors: chain, ownPid: ownPid) != nil { continue }

            // A server that still has (or recently had) a client is in use.
            var idleSecs = IdleTracker.idleSeconds(state, now: now)
            var port: UInt16?
            if let server = servers[p.key], let listening = server.port {
                guard ServerActivity.unusedPort(server, threshold: idleThreshold, now: now) != nil else { continue }
                port = listening
                idleSecs = min(idleSecs, max(0, now.timeIntervalSince(server.lastEstablished)))
            }

            // Everything it started must be quiet too.
            let below = ReportBuilder.descendants(of: p.pid, children: children, byPid: byPid)
                .prefix(Self.maxTreeWalk)
            var busyBelow = false
            for d in below {
                if d.cpuPercent > 1 { busyBelow = true; break }
                if let st = idle[d.key], !IdleTracker.isIdle(st, threshold: idleThreshold, now: now) {
                    busyBelow = true
                    break
                }
            }
            if busyBelow { continue }

            // A leftover below this process (and whatever it started) is listed under Leftovers, so it
            // is neither counted in this row's memory nor offered as one of its stop targets. Each
            // process appears in one section only. (`below` still decides whether the tree is quiet.)
            var excluded = Set<Int32>()
            for d in below where leftoverPids.contains(d.pid) {
                excluded.insert(d.pid)
                for inner in ReportBuilder.descendants(of: d.pid, children: children, byPid: byPid)
                    .prefix(Self.maxTreeWalk) {
                    excluded.insert(inner.pid)
                }
            }
            let own = below.filter { !excluded.contains($0.pid) }

            let treeBytes = own.reduce(p.footprint) { $0 + $1.footprint }
            let detail = "Quiet for " + LeftoverReason.duration(idleSecs)
            var targets = [StopTarget(pid: p.pid, startSec: p.startSec, name: p.name, footprint: p.footprint,
                                      detail: detail, displayName: p.displayName)]
            for d in own.sorted(by: { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }).prefix(Self.maxTargets - 1) {
                let guardReason = LeftoverGuards.reason(for: d, ancestors: ProcessChain.ancestors(of: d, byPid: byPid),
                                                        ownPid: ownPid)
                targets.append(StopTarget(pid: d.pid, startSec: d.startSec, name: d.name, footprint: d.footprint,
                                          detail: "Started by \(p.displayName)", isZombie: d.isZombie,
                                          protectedReason: guardReason, displayName: d.displayName))
            }
            found.append(QuietProcess(
                pid: p.pid, startSec: p.startSec, name: p.name, displayName: p.displayName, kind: kind,
                origin: origins[p.key] ?? OriginResolver.fromChain(chain) ?? p.envOrigin ?? OriginResolver.unknown,
                idleSeconds: Int(idleSecs), treeBytes: treeBytes, targets: targets, port: port))
            foundPids.insert(p.pid)
        }

        // A candidate inside another candidate's tree is part of that row, not a second one.
        return found.filter { item in
            guard let proc = byPid[item.pid] else { return true }
            let chain = ProcessChain.ancestors(of: proc, byPid: byPid)
            return !chain.contains(where: { foundPids.contains($0.pid) })
        }
    }

    private static func uptime(_ p: ProcInfo, now: Date) -> Int {
        max(0, Int(now.timeIntervalSince1970) - Int(p.startSec))
    }
}
