// CommandTreeBuilder.swift
// Layer: KeelCore / Codex / rules (pure).
// Groups what the Codex background service started into trees: one per direct child of the service.
//   service (codex app-server)
//     |- npm run dev --webpack -p 3241      <- root of tree 1
//     |    `- node ... next dev
//     |         `- next-server (v16.3.8)    <- listens on :3241
//     |- npm install                        <- root of tree 2
//     `- codex-code-mcp                     <- root of tree 3 (an MCP server)
// The service itself and its updater are not in a tree (they stay rows of their own).
// Order: trees are sorted by the start time of their root, then its pid, so rows never swap places.
import Foundation

extension ReportBuilder {

    /// - group: the processes of the "Codex background service" group (the service, its updater, and
    ///   what they started, without leftovers and zombies).
    /// - activity / ports: see `ReportBuilder.build`.
    static func commandTrees(group list: [ProcInfo], byPid: [Int32: ProcInfo], now: Date, ownPid: Int32,
                             inUse: Set<Int32>, activity: [ProcKey: ProcessActivity],
                             ports: [ProcKey: UInt16]) -> [CommandTree] {
        var byRoot: [Int32: [ProcInfo]] = [:]
        var serviceOfRoot: [Int32: Int32] = [:]
        for p in list where p.codexRole == nil {
            guard let found = rootAndService(of: p, byPid: byPid) else { continue }
            byRoot[found.root, default: []].append(p)
            serviceOfRoot[found.root] = found.service
        }

        var trees: [CommandTree] = []
        for (rootPid, members) in byRoot {
            guard let root = byPid[rootPid] else { continue }
            let procs = members.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }

            let label = treeKindLabel(root: root, procs: procs)
            let word = label.isEmpty ? "Command" : LeftoverClassifier.memberWord(forKind: label)

            // Idle: every process must have been quiet. If one has no clock, the tree's idle time is unknown.
            var idle: Int?
            var network: Int?
            var unknown = false
            for p in procs {
                guard let seen = activity[p.key] else { unknown = true; continue }
                idle = min(idle ?? seen.idleSeconds, seen.idleSeconds)
                if let quiet = seen.networkQuietSeconds { network = min(network ?? quiet, quiet) }
            }
            if unknown { idle = nil }

            var port: UInt16?
            for p in procs {
                if let found = ports[p.key] { port = found; break }
            }

            let listing = makeMembers(procs, byPid: byPid, now: now, ownPid: ownPid, inUse: inUse) { p in
                p.kind == .mcp ? MemberTag.mcp : MemberTag.process
            }
            var bytes: UInt64 = 0
            var cpu = 0.0
            for p in procs {
                bytes += p.footprint
                cpu += p.cpuPercent
            }
            trees.append(CommandTree(
                rootPid: root.pid, rootStartSec: root.startSec, rootName: root.displayName,
                servicePid: serviceOfRoot[rootPid] ?? 0, kindLabel: label, kindWord: word,
                isMcp: label == LeftoverClassifier.mcpServer, port: port, bytes: bytes, processCount: procs.count,
                cpuPercent: cpu, idleSeconds: idle, networkQuietSeconds: network,
                members: listing.members, hiddenCount: listing.hidden, hiddenTargets: listing.hiddenTargets,
                processPids: procs.map { $0.pid }))
        }
        trees.sort { ($0.rootStartSec, $0.rootPid) < ($1.rootStartSec, $1.rootPid) }
        return trees
    }

    /// The direct child of a Codex server that `proc` sits under, and that server. nil when the chain
    /// does not reach a server (an updater's child, or a parent the scan cannot see).
    static func rootAndService(of proc: ProcInfo, byPid: [Int32: ProcInfo]) -> (root: Int32, service: Int32)? {
        var current = proc
        var steps = 0
        while steps < 40 {
            guard let parent = byPid[current.ppid] else { return nil }
            if parent.codexRole == .server { return (current.pid, parent.pid) }
            current = parent
            steps += 1
        }
        return nil
    }

    /// The kind that names a whole tree. An MCP server is an MCP server. The root's own kind wins when it is
    /// specific (a dev server, an install, a test runner ...): `npm run dev` is a dev server and `npm install`
    /// an install, whatever helpers run below them. Otherwise the strongest kind among the processes wins (a
    /// dev server beats the `npm` that started it, which alone would only be a script). esbuild's
    /// `--service` helper says nothing about the command and is skipped. "" when nothing was classified.
    static func treeKindLabel(root: ProcInfo, procs: [ProcInfo]) -> String {
        if root.kind == .mcp { return LeftoverClassifier.mcpServer }
        // The root's own kind wins when it is specific: `npm run dev` is a dev server, `npm install` an install,
        // `vitest` a test runner, whatever helpers run below it.
        let specific: [String] = [LeftoverClassifier.devServer, LeftoverClassifier.packageInstall,
                                  LeftoverClassifier.jestWorker, LeftoverClassifier.typeChecker,
                                  LeftoverClassifier.buildDaemon, LeftoverClassifier.languageServer,
                                  LeftoverClassifier.debugger, LeftoverClassifier.headlessChrome]
        if let own = root.leftoverKind, specific.contains(own) { return own }
        let order: [String] = [LeftoverClassifier.devServer, LeftoverClassifier.packageInstall,
                               LeftoverClassifier.jestWorker, LeftoverClassifier.mcpServer,
                               LeftoverClassifier.buildDaemon, LeftoverClassifier.languageServer,
                               LeftoverClassifier.typeChecker, LeftoverClassifier.debugger,
                               LeftoverClassifier.headlessChrome, LeftoverClassifier.nodeScript,
                               LeftoverClassifier.pythonScript, LeftoverClassifier.agentCLI]
        var labels = Set<String>()
        if let own = root.leftoverKind { labels.insert(own) }
        for p in procs where p.pid != root.pid {
            // esbuild's long-lived `--service` helper runs under vite, vitest, tsx and most build tools; it says
            // nothing about what the command is.
            if p.name.lowercased() == "esbuild" { continue }
            if let kind = p.leftoverKind { labels.insert(kind) }
        }
        for label in order where labels.contains(label) { return label }
        return ""
    }
}
