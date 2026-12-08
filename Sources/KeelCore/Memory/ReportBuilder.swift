// ReportBuilder.swift
// Layer: KeelCore / Memory / rules (pure).
// Turns a flat list of processes into the ProcessReport the UI shows: agent sessions (root +
// descendants, `session`), the Codex background services (`codexServices`), orphaned MCP servers,
// per-app memory totals (with the Codex service's command trees, CommandTreeBuilder.swift) and the
// Docker VM's memory.
//
// Order rule: nothing here is ordered by memory size. A size order made rows and groups swap places
// on every refresh (two similar sessions trading places every couple of seconds). Sessions and
// processes are ordered by start time, then pid, which never changes while a process lives. The
// Memory view model decides which apps are the biggest once, when the panel opens.
import Foundation

public enum ReportBuilder {
    /// The group for the Codex background service (the server, its updater and everything the server
    /// started) when no Codex desktop app owns it: terminal sessions, editors and the CLI start it.
    /// The words say what it is and that nobody types into it. It is always carried and shown under
    /// "AI apps", and it is never part of a session.
    public static let codexServiceGroup = "Codex helper"

    /// Desktop apps that count as "AI apps".
    public static let aiAppNames: Set<String> = ["Claude", "ChatGPT", "Cursor", "Codex", "Windsurf",
                                                 "Codex helper"]

    /// Most processes listed per expanded group (the rest is summarised as "and N more").
    public static let memberCap = 50

    /// How many "other" apps the report carries. The view model shows the 5 biggest of them (chosen
    /// once per panel open), so a few extras let the choice survive an app shrinking a little.
    public static let otherAppCandidates = 8

    /// Helpers older than this (30 minutes) no longer count towards a session's "work" CPU.
    static let workCpuMaxAgeSeconds = 30 * 60

    /// How many live processes below a Codex server are remembered by identity.
    static let serviceCommandKeyCap = 256

    /// - leftovers: from `LeftoverEngine`. Their processes are removed from the app groups.
    /// - ownPid: Keel's own pid, which is always protected.
    /// - inUseCodexService: pids of the Codex servers (and their updaters) the leftover rules found in
    ///   use (`LeftoverEngine.inUseCodexService`). They are listed, but protected and never stoppable.
    /// - codexServiceThreads: open conversations per Codex server pid, from the last look at the service.
    /// - activity: what each process below a Codex server did lately (`LeftoverEngine.serviceActivity`);
    ///   it gives the command trees their idle time. Missing entries mean "not known".
    /// - ports: the TCP port each process listens on (`LeftoverEngine.listenPorts`); a tree takes the
    ///   first one of its processes.
    public static func build(procs: [ProcInfo], now: Date, leftovers: [Leftover] = [],
                             ownPid: Int32 = -1, inUseCodexService: Set<Int32> = [],
                             codexServiceThreads: [Int32: Int] = [:],
                             activity: [ProcKey: ProcessActivity] = [:],
                             ports: [ProcKey: UInt16] = [:]) -> ProcessReport {
        var byPid: [Int32: ProcInfo] = [:]
        var children: [Int32: [Int32]] = [:]
        for p in procs {
            byPid[p.pid] = p
            children[p.ppid, default: []].append(p.pid)
        }

        // 1. Agent roots: agent processes whose parent is not itself an agent.
        let agentPids = Set(procs.filter { $0.kind.isAgent }.map { $0.pid })
        let roots = procs.filter { $0.kind.isAgent && !agentPids.contains($0.ppid) }

        // 2. Descendants of each root. The Codex background service is never part of a session: the first
        //    terminal `codex` starts the shared daemon, so it is that session's child, but it serves every
        //    session. The walk stops at it, and so it leaves out the service's own children too (the MCP
        //    servers and commands of ALL sessions). Stopping or measuring a session never reaches them.
        var trees: [(root: ProcInfo, descendants: [ProcInfo])] = []
        for root in roots {
            trees.append((root, descendants(of: root.pid, children: children, byPid: byPid,
                                            stopAt: { $0.kind == .codexAppServer })))
        }

        // A root that sits inside another root's tree (claude -> shell -> claude) is not a
        // separate session; it is already counted by the outer one.
        var insideAnother = Set<Int32>()
        for tree in trees {
            for d in tree.descendants where d.kind.isAgent { insideAnother.insert(d.pid) }
        }
        trees = trees.filter { !insideAnother.contains($0.root.pid) }

        let leftoverPids = Set(leftovers.map { $0.pid })
        var claimed = Set<Int32>()
        var sessions: [AgentSession] = []
        for tree in trees {
            claimed.insert(tree.root.pid)
            for d in tree.descendants { claimed.insert(d.pid) }
            sessions.append(session(root: tree.root, descendants: tree.descendants, byPid: byPid, now: now,
                                    ownPid: ownPid, inUse: inUseCodexService, leftoverPids: leftoverPids))
        }
        sessions.sort { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }

        // 2b. The Codex background services (minus what a session already claimed).
        let services = codexServices(procs: procs, children: children, byPid: byPid, claimed: claimed,
                                     inUse: inUseCodexService, threads: codexServiceThreads)

        // 3. Orphans: MCP servers re-parented to launchd (pid 1) that no agent owns,
        //    together with anything they started.
        var orphanSet: [ProcInfo] = []
        var orphanPids = Set<Int32>()
        for p in procs where p.kind == .mcp && p.ppid == 1 && !claimed.contains(p.pid) {
            if orphanPids.insert(p.pid).inserted { orphanSet.append(p) }
            for d in descendants(of: p.pid, children: children, byPid: byPid) where !claimed.contains(d.pid) {
                if orphanPids.insert(d.pid).inserted { orphanSet.append(d) }
            }
        }
        orphanSet.sort { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }

        // 4. Everything else grouped by app bundle name (or process name). Leftovers are shown in
        //    their own section, so they are left out here. Orphans that are NOT leftovers (a guarded
        //    Docker MCP server, a launchd-managed one, a child that is no candidate) stay in the
        //    groups under their own name; leaving them out hid their memory from the tab completely.
        //    A short `codex app-server daemon start|stop` command is no row at all.
        var groups: [String: [ProcInfo]] = [:]
        for p in procs where !claimed.contains(p.pid) && !leftoverPids.contains(p.pid) && p.footprint > 0
            && p.codexRole != .lifecycle {
            groups[groupName(for: p, byPid: byPid), default: []].append(p)
        }
        func usage(_ name: String, _ list: [ProcInfo]) -> AppUsage {
            // The bundle of the oldest main-app process names the bundle, else the first process that sits
            // inside any bundle (a Codex app server that was started by the Codex app is listed with the
            // app but is not inside it). The Codex background service has no bundle: a program it started
            // that lives in some .app must not turn the service into an app that "Quit" could be offered for.
            let bundle: String? = name == codexServiceGroup ? nil : preferredBundle(list)
            let listing = makeMembers(list, byPid: byPid, now: now, ownPid: ownPid,
                                      inUse: inUseCodexService) { p in
                guard let bundle = bundle else { return .process }
                return isMainAppPath(p.path, bundle: bundle) ? .mainApp : .helper
            }
            // The main app process: what Quit asks, and what Force quit may end later.
            var mainPid: Int32?
            var mainApps: [StopTarget] = []
            if let bundle = bundle {
                let mains = list.filter { !$0.isZombie && isMainAppPath($0.path, bundle: bundle) }
                    .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
                // The executable is normally named like the bundle (1Password.app/Contents/MacOS/1Password). A daemon
                // or CLI that also lives in Contents/MacOS (Docker's com.docker.backend) is not the app.
                let appName = QuitRules.appName(ofPath: bundle)
                let named = mains.filter { URL(fileURLWithPath: $0.path).lastPathComponent == appName }
                mainPid = (named.first ?? mains.first)?.pid
                mainApps = mains.map { StopTarget(pid: $0.pid, startSec: $0.startSec, name: $0.name, footprint: $0.footprint,
                                                  detail: "Main app", displayName: $0.displayName) }
            }
            // The Codex background service: one tree per command it started.
            var trees: [CommandTree] = []
            if name == codexServiceGroup {
                trees = commandTrees(group: list, byPid: byPid, now: now, ownPid: ownPid,
                                     inUse: inUseCodexService, activity: activity, ports: ports)
            }
            return AppUsage(name: name, bytes: list.reduce(UInt64(0)) { $0 + $1.footprint },
                            processCount: list.count, bundlePath: bundle, members: listing.members,
                            hiddenCount: listing.hidden, hiddenTargets: listing.hiddenTargets,
                            mainAppPid: mainPid, trees: trees, mainApps: mainApps)
        }
        var ranked: [(name: String, list: [ProcInfo], bytes: UInt64)] = []
        for (name, list) in groups {
            ranked.append((name, list, list.reduce(UInt64(0)) { $0 + $1.footprint }))
        }
        // Ranked by size only to choose WHICH apps are carried (the biggest candidates); the
        // groups themselves are then put in name order, so the report is stable between scans.
        let sorted = ranked.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }
        let ai = sorted.filter { aiAppNames.contains($0.name) }.sorted { $0.name < $1.name }
            .map { usage($0.name, $0.list) }
        let others = sorted.filter { !aiAppNames.contains($0.name) }.prefix(otherAppCandidates)
            .sorted { $0.name < $1.name }.map { usage($0.name, $0.list) }

        // The Docker virtual machine, wherever its processes ended up (their footprints are also
        // inside the app groups above; this is only the number for the Docker section).
        // With Apple's Virtualization framework the guest's memory sits in a separate XPC service,
        // which is counted only while a program that runs such a VM (Docker Desktop, Colima,
        // OrbStack) is running, so an unrelated VM app is not added by itself.
        let vzOwner = procs.contains { !$0.isZombie && DockerParser.isVZController(name: $0.name) }
        let vmBytes = procs.filter { p in
            !p.isZombie && (DockerParser.isVMProcess(name: p.name)
                            || (vzOwner && DockerParser.isAppleVirtualMachine(name: p.name, path: p.path)))
        }.reduce(UInt64(0)) { $0 + $1.footprint }

        return ProcessReport(agents: sessions, orphans: orphanSet, aiApps: ai, otherApps: Array(others),
                             scannedAt: now, leftovers: leftovers, dockerVmBytes: vmBytes,
                             codexServices: services)
    }

    /// One agent session: its root, everything below it, and the numbers the tabs show.
    /// - leftoverPids: the leftovers; their memory inside the tree is remembered (`leftoverBytes`).
    private static func session(root: ProcInfo, descendants: [ProcInfo], byPid: [Int32: ProcInfo], now: Date,
                                ownPid: Int32, inUse: Set<Int32>, leftoverPids: Set<Int32>) -> AgentSession {
        let mcp = descendants.filter { $0.kind == .mcp }.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        let helpers = descendants.filter { $0.kind != .mcp }
        let helperBytes = helpers.reduce(UInt64(0)) { $0 + $1.footprint }
        let mcpBytes = mcp.reduce(UInt64(0)) { $0 + $1.footprint }
        let cpu = root.cpuPercent + descendants.reduce(0.0) { $0 + $1.cpuPercent }
        // "Work" CPU for session status: the root plus young helpers that are not MCP servers.
        // A polling MCP server or an old dev server in the tree must not keep a session Working.
        let nowSec = Int(now.timeIntervalSince1970)
        let workCpu = root.cpuPercent + descendants.reduce(0.0) { sum, d in
            let age = nowSec - Int(d.startSec)
            return (d.kind != .mcp && age < workCpuMaxAgeSeconds) ? sum + d.cpuPercent : sum
        }
        // "Turn" CPU: the same without the age limit. SessionAssembler uses it only while a hook
        // event says a turn is running, so one long tool process still counts as working.
        let turnCpu = root.cpuPercent + descendants.reduce(0.0) { sum, d in
            d.kind != .mcp ? sum + d.cpuPercent : sum
        }

        // Leftovers inside this tree are counted in totalBytes; remember how much, so the overview
        // can show them once (as Leftovers) and not twice.
        var leftoverInside = descendants.reduce(UInt64(0)) { sum, d in
            leftoverPids.contains(d.pid) ? sum + d.footprint : sum
        }
        // The root itself can be a leftover (a headless `claude -p` whose starter closed): it is counted as a
        // leftover too, so it is taken out of the session's share like any leftover below it.
        if leftoverPids.contains(root.pid) { leftoverInside += root.footprint }

        // Commands the agent started and that are alive: neither MCP servers, nor other agent
        // processes (a wrapper script and the program it starts are one agent), nor zombies.
        let commandKids = descendants.filter { $0.kind == .other && !$0.isZombie }
        let agentKids = descendants.filter { $0.kind.isAgent && !$0.isZombie }
            .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        // The fallback start time looks at every live process below the root that is not an agent
        // (a test runner in a folder with "mcp" in its name is classified as an MCP server, and
        // would be missed by `commandKids`). Anything older than the call is still ruled out by
        // the start-time comparison in CodexTurnRules.
        let liveNonAgents = descendants.filter { !$0.isZombie && !$0.kind.isAgent }
        let probeKeys = liveNonAgents.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
            .suffix(serviceCommandKeyCap).map { $0.key }

        let listing = makeMembers([root] + descendants, byPid: byPid, now: now, ownPid: ownPid,
                                  inUse: inUse) { p in
            if p.pid == root.pid { return .agent }
            return p.kind == .mcp ? .mcp : .helper
        }
        let found = hostInfo(of: root, byPid: byPid)
        var session = AgentSession(
            pid: root.pid, startSec: root.startSec, kind: root.kind,
            cwd: root.cwd, configDir: root.configDir,
            rootBytes: root.footprint,
            totalBytes: root.footprint + mcpBytes + helperBytes,
            cpuPercent: cpu, mcpChildren: mcp,
            helperCount: helpers.count, helperBytes: helperBytes,
            members: listing.members, hiddenCount: listing.hidden,
            host: found?.name,
            workCpuPercent: workCpu, leftoverBytes: leftoverInside,
            codexHome: root.codexHome, hiddenTargets: listing.hiddenTargets,
            turnCpuPercent: turnCpu,
            commandChildren: commandKids.count,
            agentPids: agentKids.map { $0.pid },
            newestCommandChildStart: liveNonAgents.map { $0.startSec }.max(),
            codexResumeId: root.codexResumeId, commandKeys: probeKeys)
        // Where the session runs and whether its owner still holds it (Jump, and the rules for sessions left behind).
        session.hostInfo = found
        session.rootPpid = root.ppid
        session.rootHasTTY = root.hasTTY
        session.sdkDriven = root.sdkDriven
        // Which conversation an editor's chat continues, and the spare-worker signature (editor chats left behind).
        session.claudeSessionId = root.claudeSessionId
        session.spareWorker = root.spareWorker
        return session
    }

    /// The Codex background services, oldest first: each server with its updater and everything it
    /// started, minus what a session already `claimed` (such as a nested agent).
    /// - inUse: `LeftoverEngine.inUseCodexService`. threads: open conversations per server pid.
    private static func codexServices(procs: [ProcInfo], children: [Int32: [Int32]], byPid: [Int32: ProcInfo],
                                      claimed: Set<Int32>, inUse: Set<Int32>,
                                      threads: [Int32: Int]) -> [CodexServiceUsage] {
        let servers = procs.filter { $0.codexRole == .server && !$0.isZombie }
            .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        var takenUpdaters = Set<Int32>()
        var services: [CodexServiceUsage] = []
        for server in servers {
            let below = descendants(of: server.pid, children: children, byPid: byPid)
                .filter { !claimed.contains($0.pid) }
            let updaters = procs.filter { u in
                u.codexRole == .updater && !u.isZombie && u.codexHome == server.codexHome
                    && !takenUpdaters.contains(u.pid)
            }
            for u in updaters { takenUpdaters.insert(u.pid) }
            let alive = below.filter { !$0.isZombie }
            // Split into separate lines: one long sum with two closures is slow for the type checker.
            let updaterBytes: UInt64 = updaters.reduce(UInt64(0)) { $0 + $1.footprint }
            let belowBytes: UInt64 = below.reduce(UInt64(0)) { $0 + $1.footprint }
            let bytes: UInt64 = server.footprint + updaterBytes + belowBytes
            let keys = alive.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
                .suffix(serviceCommandKeyCap).map { $0.key }
            services.append(CodexServiceUsage(
                pid: server.pid, startSec: server.startSec, bytes: bytes, childCount: alive.count,
                mcpCount: alive.filter { $0.kind == .mcp }.count, remoteControl: server.codexRemoteControl,
                codexHome: server.codexHome, inUse: inUse.contains(server.pid),
                openThreads: threads[server.pid] ?? 0, commandKeys: keys, isDaemon: server.codexListensUnix))
        }
        return services
    }

    /// The group a process is listed in: its app bundle, else its own name. The Codex background
    /// service is the one exception, and so is everything below it: with the Codex desktop app above
    /// it in the parent chain it joins the "Codex" app group; otherwise it forms one row of its own
    /// ("Codex helper") that says what it is. The MCP servers and commands it started
    /// belong to the service, not to the first terminal session that happened to start it.
    static func groupName(for p: ProcInfo, byPid: [Int32: ProcInfo]) -> String {
        if let bundle = p.bundleName { return bundle }
        let chain = ProcessChain.ancestors(of: p, byPid: byPid)
        if p.kind == .codexAppServer || chain.contains(where: { $0.kind == .codexAppServer }) {
            if chain.contains(where: { $0.bundleName == "Codex" }) { return "Codex" }
            return codexServiceGroup
        }
        return p.name
    }

    /// The .app of the group: the bundle of its oldest main-app process, else the first bundle path seen.
    static func preferredBundle(_ list: [ProcInfo]) -> String? {
        let mains = list.filter { p in
            guard !p.isZombie, let b = bundlePath(of: p.path) else { return false }
            return isMainAppPath(p.path, bundle: b)
        }.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        if let first = mains.first, let b = bundlePath(of: first.path) { return b }
        return list.lazy.compactMap { bundlePath(of: $0.path) }.first
    }

    /// "/Applications/Cursor.app" for a path inside that bundle, nil otherwise.
    static func bundlePath(of path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[path.startIndex..<range.lowerBound]) + ".app"
    }

    /// True for the program of the app itself: `<bundle>/Contents/MacOS/<name>`, with no other app
    /// bundle in between (a helper app inside the bundle is not the main app).
    static func isMainAppPath(_ path: String, bundle: String) -> Bool {
        path.hasPrefix(bundle + "/Contents/MacOS/") && path.components(separatedBy: ".app/").count == 2
    }

    /// Small display structs for a group.
    /// - members: the `memberCap` biggest processes, listed root / main app first and then oldest
    ///   first (by start time, then pid), so rows keep their place while the panel is open.
    /// - hidden: how many smaller processes are not listed.
    /// - hiddenTargets: stop targets (identity only) for the unlisted processes that may be
    ///   stopped, so "Stop this session" reaches every process of the tree, not only the ones shown.
    static func makeMembers(_ list: [ProcInfo], byPid: [Int32: ProcInfo], now: Date, ownPid: Int32,
                            inUse: Set<Int32> = [], tag: (ProcInfo) -> MemberTag)
        -> (members: [ProcMember], hidden: Int, hiddenTargets: [StopTarget]) {
        // The biggest decide who is listed; the list itself is then put in a steady order.
        let bySize = list.sorted { ($0.footprint, $1.pid) > ($1.footprint, $0.pid) }
        let shown = bySize.prefix(memberCap)

        func member(_ p: ProcInfo) -> ProcMember {
            let ancestors = ProcessChain.ancestors(of: p, byPid: byPid)
            var protection = LeftoverGuards.reason(for: p, ancestors: ancestors, ownPid: ownPid,
                                                   inUseCodexService: inUse)
            var memberTag = tag(p)
            if p.isZombie { memberTag = .zombie } else if protection != nil { memberTag = .protected }
            if p.isZombie { protection = nil }
            return ProcMember(pid: p.pid, ppid: p.ppid, parentName: byPid[p.ppid]?.name ?? "launchd",
                              startSec: p.startSec, name: p.name, shortCommand: p.commandLine,
                              footprint: p.footprint, cpuPercent: p.cpuPercent,
                              uptimeSeconds: max(0, Int(now.timeIntervalSince1970) - Int(p.startSec)),
                              tag: memberTag, protectedReason: protection, isZombie: p.isZombie,
                              isSessionRoot: memberTag == .agent, displayName: p.displayName,
                              kindWord: p.leftoverKind.map { LeftoverClassifier.memberWord(forKind: $0) })
        }

        func rank(_ m: ProcMember) -> Int { (m.tag == .agent || m.tag == .mainApp) ? 0 : 1 }
        let members = shown.map { member($0) }.sorted { a, b in
            (rank(a), a.startSec, a.pid) < (rank(b), b.startSec, b.pid)
        }

        var hiddenTargets: [StopTarget] = []
        for p in bySize.dropFirst(memberCap) {
            let m = member(p)
            if m.isSelectable { hiddenTargets.append(StopTarget(m, detail: m.tag.label)) }
        }
        return (members, max(0, bySize.count - members.count), hiddenTargets)
    }

    /// The app hosting a session: its root's parent chain and environment, read by `HostRules.resolve` (one table for
    /// every screen). tmux / screen / zellij win over the terminal because the session lives inside them. Terminal and
    /// iTerm2 start shells through /usr/bin/login, which runs as root and is not in our process list, so the walk
    /// stops there; the environment (`__CFBundleIdentifier`, TERM_PROGRAM, read once) names the terminal instead.
    static func hostInfo(of root: ProcInfo, byPid: [Int32: ProcInfo]) -> SessionHost? {
        HostRules.resolve(root: root, chain: ProcessChain.ancestors(of: root, byPid: byPid))
    }

    /// The name of the app hosting a session ("iTerm2", "Cursor", "tmux"), nil when no clue names one.
    static func host(of root: ProcInfo, byPid: [Int32: ProcInfo]) -> String? {
        hostInfo(of: root, byPid: byPid)?.name
    }

    /// All descendants of `pid` (not including `pid`), found with an iterative depth-first walk.
    /// A visited set protects against loops. When `stopAt` says yes for a process, that process and
    /// everything below it are left out.
    static func descendants(of pid: Int32, children: [Int32: [Int32]], byPid: [Int32: ProcInfo],
                            stopAt: ((ProcInfo) -> Bool)? = nil) -> [ProcInfo] {
        var result: [ProcInfo] = []
        var visited: Set<Int32> = [pid]
        var stack: [Int32] = children[pid] ?? []
        while let next = stack.popLast() {
            if !visited.insert(next).inserted { continue }
            if let proc = byPid[next] {
                if let stop = stopAt, stop(proc) { continue }
                result.append(proc)
            }
            stack.append(contentsOf: children[next] ?? [])
        }
        return result
    }
}
