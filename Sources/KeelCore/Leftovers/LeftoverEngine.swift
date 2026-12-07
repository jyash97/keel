// LeftoverEngine.swift
// Layer: KeelCore / Leftovers / rules (pure; a value type that remembers a little between scans).
// Combines everything: for each candidate process it updates idle tracking, remembers its origin
// and agent parent, applies the guards, decides "abandoned", and returns the leftovers.
//   Stale = Idle AND Abandoned (never just one of them).
// Idle means all of: its CPU time did not change for the threshold; a listening server had no
// connection for the threshold; and nothing it started was busy (stopping a wrapper such as
// `npm run dev` also stops the server below it). The quiet time shown is the shortest of those.
// Abandoned is decided by AbandonRules; an orphan in a terminal tab that is still open is not.
// The clocks of what runs below a Codex background service live in LeftoverEngine+ServiceActivity.swift.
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
    /// Since when each Codex background service has been used by nothing at all (see `codexServicesInUse`).
    private var serviceUnusedSince: [ProcKey: Date] = [:]

    /// Processes that are NOT leftovers (their parent is alive) but have been quiet for the whole
    /// idle threshold: no CPU time change and, for a server, no client. Replaced on every `update`.
    /// `IdleReportRules` turns these (and the idle agent sessions) into the "Quiet for a while" list.
    public private(set) var quiet: [QuietProcess] = []

    /// Apps that can start the Codex background service: the Codex and ChatGPT desktop apps and the
    /// editors that host the Codex extension. While one of them runs, the service counts as in use.
    static let codexHostApps: Set<String> = ["Codex", "ChatGPT", "Cursor", "Visual Studio Code", "Code",
                                             "Code - Insiders", "Visual Studio Code - Insiders",
                                             "VSCodium", "Windsurf"]

    /// The Codex servers (and their updaters) that are in use as of the latest `update`, by pid. They
    /// are guarded (see `LeftoverGuards`), so no list offers them for stopping.
    public private(set) var inUseCodexService: Set<Int32> = []

    // What runs below a Codex background service. Kept here because an extension cannot add stored
    // properties; the logic is in LeftoverEngine+ServiceActivity.swift.

    /// What the engine knows about each process below a Codex background service (not the service itself):
    /// how long it has used no CPU, and how long its connections have not changed. Replaced on every
    /// `update`. `ReportBuilder` turns these into the idle time of the service's command trees.
    public internal(set) var serviceActivity: [ProcKey: ProcessActivity] = [:]
    /// The TCP port each process below a Codex background service listens on (remembered between the
    /// scans that look at sockets).
    public internal(set) var listenPorts: [ProcKey: UInt16] = [:]
    /// The clocks behind `serviceActivity`.
    var activityClocks: [ProcKey: ActivityClock] = [:]
    /// Clocks restored at launch; each is used once, at the first scan that sees its process, then dropped.
    var savedClocks: [ProcKey: SavedClock] = [:]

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
        var children: [Int32: [Int32]] = [:]
        for p in procs {
            byPid[p.pid] = p
            children[p.ppid, default: []].append(p.pid)
        }
        let aliveKeys = Set(procs.map { $0.key })

        let inUse = codexServicesInUse(procs: procs, byPid: byPid, codexServiceThreads: codexServiceThreads, now: now)
        inUseCodexService = inUse
        // The terminals a tab still uses, so an orphan in an open tab is not read as abandoned.
        let openTerminals = AbandonRules.terminalsInUse(procs: procs, byPid: byPid)

        // The clocks first, for every candidate (and its parent, so "busy parent" can be answered), so
        // the rules below, and the look at what a candidate started, all see this scan's readings.
        var keepIdle = Set<ProcKey>()
        for p in procs where !p.isZombie {
            guard let kind = p.leftoverKind else { continue }
            // Idle tracking: has the CPU time changed?
            keepIdle.insert(p.key)
            idle[p.key] = Self.nextIdleState(idle[p.key], of: p, threshold: idleThreshold, now: now)
            if p.ppid > 1, let parent = byPid[p.ppid] {
                keepIdle.insert(parent.key)
                idle[parent.key] = Self.nextIdleState(idle[parent.key], of: parent, threshold: idleThreshold, now: now)
            }
            // Server activity: only when a socket check ran, or we already track it.
            if LeftoverClassifier.canBeServer(kindLabel: kind), sockets[p.pid] != nil || servers[p.key] != nil {
                servers[p.key] = ServerActivity.update(previous: servers[p.key], snapshot: sockets[p.pid], now: now)
            }
        }

        var leftovers: [Leftover] = []
        for p in procs {
            let key = p.key

            // Zombies: listed once they have been around for a few seconds, never stoppable, no idle logic.
            if p.isZombie {
                if let zombie = zombieLeftover(p, byPid: byPid, now: now) { leftovers.append(zombie) }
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

            // 2. Guards: protected processes are never leftovers. A Codex service in use is one.
            if LeftoverGuards.reason(for: p, ancestors: chain, ownPid: ownPid, inUseCodexService: inUse) != nil {
                continue
            }

            // 3. Abandoned?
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
                // What a launchd job started (a LaunchAgent's `zsh -lc "npm run dev"`) is that job's, like the
                // job itself (AbandonRules): never a leftover, unless Keel saw it under an agent that closed.
                if exitedLabel == nil, Self.belowLaunchdJob(chain) { continue }
                var parentBusy = false
                if p.ppid > 1, let parent = byPid[p.ppid] {
                    parentBusy = IdleTracker.wasBusyRecently(idle[parent.key], now: now)
                }
                let input = AbandonInput(ppid: p.ppid, hadTTY: p.hasTTY, exitedAgentLabel: exitedLabel,
                                         unusedServerPort: ServerActivity.unusedPort(servers[key], threshold: idleThreshold, now: now),
                                         parentBusy: parentBusy,
                                         terminalInUse: Self.inOpenTerminal(p, openTerminals),
                                         sessionLeader: p.isSessionLeader)
                decided = AbandonRules.decide(input)
            }
            guard let reason = decided else { continue }
            // An unused server whose parent is a live process on a terminal is most likely a dev
            // server the user left running in an open tab on purpose. It is not a leftover: "Quiet for
            // a while" (findQuiet below) lists it once it has been quiet for the idle threshold, with
            // the memory floor, its own stop icon and the notification. Its idle clock and server
            // state were updated above, so findQuiet can judge it.
            if case .unusedServer = reason, p.hasTTY, p.ppid > 1 { continue }

            // 4. Idle? CPU time unchanged for the threshold, no client lately, nothing below it busy. The
            //    quiet time is the shortest of the three, so a row never says "quiet for 2h" while
            //    something in its tree was busy a minute ago.
            guard let state = idle[key] else { continue }   // always set above; never crash on it
            var idleSecs = IdleTracker.idleSeconds(state, now: now)
            // A server with a client lately (a browser tab on its port) is in use, whatever happened to
            // the agent or terminal that started it. (An unused server had none, by definition.)
            if let connected = recentConnection(key, threshold: idleThreshold, now: now) {
                idleSecs = min(idleSecs, max(0, now.timeIntervalSince(connected)))
            }
            // What it started must be quiet too: stopping a wrapper such as `npm run dev` also stops the
            // dev server below it, which may be the one in use.
            let below = ReportBuilder.descendants(of: p.pid, children: children, byPid: byPid)
                .prefix(Self.maxTreeWalk)
            if let belowQuiet = quietSeconds(below, threshold: idleThreshold, now: now) {
                idleSecs = min(idleSecs, belowQuiet)
            }
            let isIdle = idleSecs >= idleThreshold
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

        quiet = findQuiet(procs: procs, byPid: byPid, children: children, leftoverPids: Set(leftovers.map { $0.pid }),
                          openTerminals: openTerminals, idleThreshold: idleThreshold, ownPid: ownPid, now: now)
        updateServiceActivity(procs: procs, byPid: byPid, sockets: sockets, idleThreshold: idleThreshold, now: now)

        // Oldest first, never by size: a size order made rows swap places every refresh.
        return leftovers.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
    }

    // MARK: - The Codex background service

    /// The Codex servers (and their updaters) that are in use, by pid; also starts or clears each server's
    /// "unused since" clock. A plain terminal `codex` starts the service and every later terminal session
    /// shares it, so "its parent is launchd" says nothing. A server is IN USE when any of these holds: it
    /// takes remote clients (`--remote-control`); a Codex session runs; a host app runs; its parent is a
    /// live process (not launchd); or it holds an open conversation. An in-use server and its updater are
    /// guarded: never a leftover, never offered for stopping. A server that nothing uses becomes a leftover
    /// only after it has been unused for the idle threshold.
    private mutating func codexServicesInUse(procs: [ProcInfo], byPid: [Int32: ProcInfo],
                                             codexServiceThreads: [Int32: Int], now: Date) -> Set<Int32> {
        // Is the Codex app, or an editor that hosts the Codex extension, running?
        let codexHostRunning = procs.contains { !$0.isZombie && Self.codexHostApps.contains($0.bundleName ?? "") }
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
        return inUse
    }

    // MARK: - Clocks and activity

    private static func nextIdleState(_ previous: IdleState?, of p: ProcInfo, threshold: TimeInterval,
                                      now: Date) -> IdleState {
        IdleTracker.update(previous: previous, cpuNanos: p.cpuNanos, cpuPercent: p.cpuPercent,
                           startDate: Date(timeIntervalSince1970: TimeInterval(p.startSec)),
                           threshold: threshold, now: now)
    }

    /// When a listening server last had a connection, if that was within the threshold (a browser tab on
    /// its port, say): such a server is in use. nil for everything else, including servers whose sockets
    /// were never looked at.
    private func recentConnection(_ key: ProcKey, threshold: TimeInterval, now: Date) -> Date? {
        guard let server = servers[key], server.port != nil,
              ServerActivity.unusedPort(server, threshold: threshold, now: now) == nil else { return nil }
        return server.lastEstablished
    }

    /// How long all of `procs` have been quiet, as far as Keel can tell: 0 when one uses more than 1 % CPU
    /// now, else the shortest time since one's CPU time changed (for the processes with an idle clock) or
    /// since a client last connected to one's listening port (within the threshold). nil when none of
    /// them has a clock or a recent client: nothing below did anything Keel saw.
    private func quietSeconds(_ procs: ArraySlice<ProcInfo>, threshold: TimeInterval, now: Date) -> TimeInterval? {
        var shortest: TimeInterval?
        for d in procs {
            if d.cpuPercent > 1 { return 0 }
            var seconds: TimeInterval?
            if let state = idle[d.key] { seconds = IdleTracker.idleSeconds(state, now: now) }
            if let connected = recentConnection(d.key, threshold: threshold, now: now) {
                seconds = min(seconds ?? .infinity, max(0, now.timeIntervalSince(connected)))
            }
            if let s = seconds { shortest = min(shortest ?? s, s) }
        }
        return shortest
    }

    /// True when none of `procs` did anything within the threshold (see `quietSeconds`).
    private func isQuiet(_ procs: ArraySlice<ProcInfo>, threshold: TimeInterval, now: Date) -> Bool {
        (quietSeconds(procs, threshold: threshold, now: now) ?? .infinity) >= threshold
    }

    /// True when the farthest parent Keel can see is a launchd job: parent launchd, no terminal, leads its own
    /// session (how launchd starts a LaunchAgent or a `brew services` service), and not an app (Dock and
    /// Finder start apps the same way; what an app or a terminal tab started is judged as usual).
    static func belowLaunchdJob(_ chain: [ProcInfo]) -> Bool {
        guard let top = chain.last else { return false }
        return top.ppid == 1 && !top.hasTTY && top.isSessionLeader && top.bundleName == nil && !top.kind.isAgent
    }

    /// An orphan (ppid 1) whose terminal a tab still uses (see `AbandonRules.terminalsInUse`).
    private static func inOpenTerminal(_ p: ProcInfo, _ openTerminals: Set<UInt32>) -> Bool {
        p.ppid == 1 && (p.ttyDev.map { openTerminals.contains($0) } ?? false)
    }

    // MARK: - Zombies

    /// The row for a zombie once it has been around for `zombieMinSeconds`, else nil (and its first
    /// sighting is remembered).
    private mutating func zombieLeftover(_ p: ProcInfo, byPid: [Int32: ProcInfo], now: Date) -> Leftover? {
        let firstSeen = zombieSeen[p.key] ?? now
        zombieSeen[p.key] = firstSeen
        if now.timeIntervalSince(firstSeen) < Self.zombieMinSeconds { return nil }
        let parentName = byPid[p.ppid]?.name ?? "its parent"
        let chain = ProcessChain.ancestors(of: p, byPid: byPid)
        return Leftover(
            pid: p.pid, ppid: p.ppid, parentName: parentName, startSec: p.startSec, name: p.name,
            kindLabel: "Zombie", origin: OriginResolver.fromChain(chain) ?? OriginResolver.unknown,
            reasonText: LeftoverReason.zombieText(parentName: parentName), idleSeconds: 0,
            footprint: 0, cpuPercent: 0, uptimeSeconds: Self.uptime(p, now: now),
            isZombie: true, isIdle: true, port: nil, shortCommand: "", displayName: p.displayName)
    }

    // MARK: - Quiet candidates ("Quiet for a while")

    /// How many descendants of one process are looked at (quiet check, memory sum and stop list).
    private static let maxTreeWalk = 400
    /// How many stop targets one quiet process carries.
    private static let maxTargets = 50

    /// Candidate kinds that are quiet for the whole threshold, whose parent is alive (or that sit in a
    /// terminal tab that is still open, `openTerminals`), that are not leftovers, not guarded and not
    /// inside an agent's tree (a session counts its own tree).
    private func findQuiet(procs: [ProcInfo], byPid: [Int32: ProcInfo], children: [Int32: [Int32]],
                           leftoverPids: Set<Int32>, openTerminals: Set<UInt32>, idleThreshold: TimeInterval,
                           ownPid: Int32, now: Date) -> [QuietProcess] {
        var found: [QuietProcess] = []
        var foundPids = Set<Int32>()
        for p in procs {
            let parentAlive = p.ppid > 1 && byPid[p.ppid] != nil
            guard !p.isZombie, parentAlive || Self.inOpenTerminal(p, openTerminals), !leftoverPids.contains(p.pid),
                  let label = p.leftoverKind, let kind = IdleKind.from(leftoverKind: label),
                  let state = idle[p.key], IdleTracker.isIdle(state, threshold: idleThreshold, now: now)
            else { continue }
            let chain = ProcessChain.ancestors(of: p, byPid: byPid)
            if OriginResolver.agentRoot(in: chain) != nil { continue }
            // A LaunchAgent's own work is the user's on purpose (see `belowLaunchdJob`).
            if Self.belowLaunchdJob(chain) { continue }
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
            if !isQuiet(below, threshold: idleThreshold, now: now) { continue }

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
