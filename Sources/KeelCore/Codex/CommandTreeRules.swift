// CommandTreeRules.swift
// Layer: KeelCore / Codex / rules (pure: values in, values out; no clock, no IO).
// The rules about the command trees inside the Codex background service group (see CommandTree):
//   - idle: a tree is idle when no process in it used CPU for the user's idle threshold;
//   - stuck: a package install that did nothing for over 30 minutes and opened or closed no connection;
//   - the bulk stop: which trees "Stop 3 idle dev servers" may include (only idle dev servers and stuck
//     installs that a Codex tool call started, with nothing protected inside; never the service, an MCP
//     server or other service-owned helper, or a tree that a running Codex call is waiting for);
//   - the words: the header breakdown, "Started by Codex in dunder · Fix login", "~/folder".
// Nothing here stops anything. The stop goes through the usual confirm card and StopPlan.
import Foundation

/// What Keel can say about the session behind a Codex conversation (display values only).
public struct CodexSessionLabel: Equatable {
    /// The session's folder name ("dunder").
    public var folder: String
    /// The session's terminal tab title, when it has one.
    public var title: String?
    public var branch: String?

    public init(folder: String, title: String? = nil, branch: String? = nil) {
        self.folder = folder
        self.title = title
        self.branch = branch
    }
}

public enum CodexStartedBy {
    /// "Started by Codex in dunder · Fix login", or "Started by Codex · thread 019a…" when the
    /// conversation belongs to no session Keel knows, or "Started by Codex" with no thread id at all.
    /// - sessions: label of the session behind each conversation, keyed by the LOWERCASED thread id.
    public static func text(threadId: String?, sessions: [String: CodexSessionLabel]) -> String {
        guard let raw = threadId, !raw.isEmpty else { return "Started by Codex" }
        let id = raw.lowercased()
        if let label = sessions[id] { return "Started by Codex in " + name(label) }
        return "Started by Codex \u{00B7} conversation " + shortId(id)
    }

    /// The folder, then the tab title; without a title, the branch. Folder alone when there is neither.
    static func name(_ label: CodexSessionLabel) -> String {
        var parts: [String] = [label.folder]
        if let title = label.title, !title.isEmpty {
            parts.append(title)
        } else if let branch = label.branch, !branch.isEmpty {
            parts.append(branch)
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The first eight characters and an ellipsis ("019abcde…"). UUIDv7 ids share their first four characters
    /// for weeks; eight differ about every minute.
    static func shortId(_ id: String) -> String {
        id.count <= 8 ? id : String(id.prefix(8)) + "\u{2026}"
    }
}

public enum CommandTreeRules {
    /// A package install counts as possibly stuck after this many seconds without CPU or connection changes.
    public static let stuckAfterSeconds = 30 * 60

    /// The kind word of a command tree that the Codex service started itself (not for a task) and that is
    /// not an MCP server: for example the code-mode host.
    public static let serviceHelperWord = "Codex helper"

    // MARK: - Idle and stuck

    /// True when no process of the tree used CPU for the threshold.
    public static func isIdle(_ tree: CommandTree, thresholdSeconds: TimeInterval) -> Bool {
        guard let idle = tree.idleSeconds else { return false }
        return TimeInterval(idle) >= thresholdSeconds
    }

    /// "quiet 3 h" for a quiet tree, nil otherwise.
    public static func idleText(_ tree: CommandTree, thresholdSeconds: TimeInterval) -> String? {
        guard !tree.isServiceOwned, isIdle(tree, thresholdSeconds: thresholdSeconds), let idle = tree.idleSeconds else {
            return nil
        }
        return IdleReportRules.idleText(idle)
    }

    /// "Possibly stuck: no CPU or network for 4 h" for a package install that has done nothing for more
    /// than 30 minutes and whose connections did not change for as long. nil for everything else.
    public static func stuckText(_ tree: CommandTree) -> String? {
        guard tree.kindLabel == LeftoverClassifier.packageInstall,
              let idle = tree.idleSeconds, let quiet = tree.networkQuietSeconds,
              idle > stuckAfterSeconds, quiet > stuckAfterSeconds else { return nil }
        return "Possibly stuck: no CPU or network for " + shortDuration(min(idle, quiet))
    }

    /// "45 min", "4 h", "2 d".
    public static func shortDuration(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 3_600 { return "\(max(total / 60, 1)) min" }
        if total < 86_400 { return "\(total / 3_600) h" }
        return "\(total / 86_400) d"
    }

    // MARK: - Which trees a bulk stop may include

    /// The idle trees: the source of "Idle for a while". Idle for the threshold, not service-owned (an MCP
    /// server or other helper the service started itself), not waited for by a running Codex call, and with
    /// something Keel may stop in it. The Codex service itself and its updater are never in a tree.
    /// Oldest first. The bulk button uses the stricter `bulkTrees`.
    public static func idleTrees(_ trees: [CommandTree], thresholdSeconds: TimeInterval) -> [CommandTree] {
        var out: [CommandTree] = []
        for tree in trees {
            if tree.isServiceOwned || tree.runsCall { continue }
            if !isIdle(tree, thresholdSeconds: thresholdSeconds) { continue }
            if tree.stopTargets.isEmpty { continue }
            out.append(tree)
        }
        return out.sorted { ($0.rootStartSec, $0.rootPid) < ($1.rootStartSec, $1.rootPid) }
    }

    /// True when Keel may stop every process of the tree: no protected process would be left behind.
    public static func isFullyStoppable(_ tree: CommandTree) -> Bool {
        let targets = Set(tree.stopTargets.map { $0.pid })
        return !targets.isEmpty && targets == Set(tree.processPids)
    }

    /// The trees "Stop 3 idle dev servers" offers. Stricter than `idleTrees`: started by a Codex tool call
    /// (CODEX_TOOL_CALL_ID read from the root), nothing protected inside, and only idle dev servers and
    /// installs that look stuck. Oldest first.
    public static func bulkTrees(_ trees: [CommandTree], thresholdSeconds: TimeInterval) -> [CommandTree] {
        idleTrees(trees, thresholdSeconds: thresholdSeconds).filter { tree in
            guard tree.isToolCommand, isFullyStoppable(tree) else { return false }
            if tree.kindLabel == LeftoverClassifier.devServer { return true }
            if tree.kindLabel == LeftoverClassifier.packageInstall { return stuckText(tree) != nil }
            return false
        }
    }

    /// "Stop 3 idle dev servers · 9.6 GB", "Stop 1 stuck install · 96 MB", or mixed:
    /// "Stop 3 idle dev servers and 1 stuck install · 9.7 GB". nil when there is no tree. The size is
    /// the memory of the listed trees. Any other kind (not reachable through `bulkTrees`) reads
    /// "N quiet commands".
    public static func bulkLabel(for trees: [CommandTree]) -> String? {
        guard !trees.isEmpty else { return nil }
        let bytes = trees.reduce(UInt64(0)) { $0 + $1.bytes }
        var dev = 0
        var installs = 0
        var other = 0
        for tree in trees {
            if tree.kindLabel == LeftoverClassifier.devServer {
                dev += 1
            } else if tree.kindLabel == LeftoverClassifier.packageInstall {
                installs += 1
            } else {
                other += 1
            }
        }
        var parts: [String] = []
        if dev > 0 { parts.append("\(dev) quiet " + (dev == 1 ? "dev server" : "dev servers")) }
        if installs > 0 { parts.append("\(installs) stuck " + (installs == 1 ? "install" : "installs")) }
        if other > 0 { parts.append("\(other) quiet " + (other == 1 ? "command" : "commands")) }
        return "Stop " + parts.joined(separator: " and ") + " \u{00B7} " + Fmt.bytes(bytes)
    }

    /// "dev servers" when all are dev servers, else "commands" ("dev server" / "command" for one).
    public static func noun(for trees: [CommandTree]) -> String {
        var words = Set<String>()
        for tree in trees { words.insert(tree.kindWord) }
        if words.count == 1, let word = words.first { return Fmt.plural(word, count: trees.count) }
        return trees.count == 1 ? "command" : "commands"
    }

    /// "a" or "an" for a kind word ("an MCP server", "a dev server").
    public static func article(for word: String) -> String {
        if word.hasPrefix("MCP") { return "an" }
        let first = word.first.map { String($0).lowercased() } ?? ""
        return ["a", "e", "i", "o", "u"].contains(first) ? "an" : "a"
    }

    /// The idle trees as "Idle for a while" candidates (the Memory tab list, the Now tab summary and the
    /// idle notification count them). The memory floor and the threshold are checked again by
    /// `IdleReportRules.items`.
    public static func quietProcesses(_ trees: [CommandTree], thresholdSeconds: TimeInterval) -> [QuietProcess] {
        var out: [QuietProcess] = []
        for tree in idleTrees(trees, thresholdSeconds: thresholdSeconds) {
            let kind = IdleKind.from(leftoverKind: tree.kindLabel) ?? IdleKind.script
            out.append(QuietProcess(
                pid: tree.rootPid, startSec: tree.rootStartSec, name: tree.rootName,
                displayName: displayName(of: tree), kind: kind, origin: OriginResolver.codexService,
                idleSeconds: tree.idleSeconds ?? 0, treeBytes: tree.bytes, targets: tree.stopTargets,
                port: tree.port))
        }
        return out
    }

    /// The folder's name when it is known ("dunder"), else the root process's name ("node").
    static func displayName(of tree: CommandTree) -> String {
        if let folder = tree.folder, let last = folder.split(separator: "/").last, !last.isEmpty {
            return String(last)
        }
        return tree.rootName
    }

    // MARK: - Facts read from the root command

    /// Fills in what the probe read from each tree root's environment, and whether a running Codex call
    /// waits for the tree. A root whose environment could not be read keeps what it had.
    /// - pendingCallIds: ids of the Codex tool calls that have no output yet (`CodexTurnRules.pendingCallIds`).
    /// - busyThreads: LOWERCASED ids of the conversations that have a call with no output yet. A command
    ///   such as `npm run dev` is polled by later `write_stdin` calls with other ids, so its own call id is
    ///   no longer pending while its conversation still uses it.
    public static func applyFacts(to trees: [CommandTree], probes: [ProcKey: CodexProbedProc],
                                  pendingCallIds: Set<String>, busyThreads: Set<String> = []) -> [CommandTree] {
        var out: [CommandTree] = []
        for tree in trees {
            var next = tree
            if let probe = probes[tree.key], probe.readOK {
                next.threadId = probe.threadId?.lowercased()
                next.toolCallId = probe.toolCallId
                next.folder = probe.cwd
                next.factsRead = true
            }
            if next.isServiceOwned && !next.isMcp { next.kindWord = serviceHelperWord }
            var runs = false
            if let call = next.toolCallId, pendingCallIds.contains(call) { runs = true }
            if let thread = next.threadId, busyThreads.contains(thread) { runs = true }
            next.runsCall = runs
            out.append(next)
        }
        return out
    }

    // MARK: - Words

    /// "~/code/dunder" for a path below the home folder; other paths are returned as they are.
    public static func tildePath(_ path: String, home: String) -> String {
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    /// "Dev server · :3241" (kind and port), "Package install" without a port.
    public static func title(of tree: CommandTree) -> String {
        guard let port = tree.port else { return tree.kindWord }
        return tree.kindWord + " \u{00B7} :\(port)"
    }

    /// The line for a tree on the confirm card: kind and port, folder, size, idle time, started by.
    /// "Dev server · :3241 · ~/Desktop/dunder · 3.3 GB · idle 3 h · Started by Codex in dunder".
    public static func confirmLine(for tree: CommandTree, folder: String?, startedBy: String,
                                   thresholdSeconds: TimeInterval) -> String {
        var parts: [String] = [title(of: tree)]
        if let folder = folder, !folder.isEmpty { parts.append(folder) }
        parts.append(Fmt.bytes(tree.bytes))
        if let idle = idleText(tree, thresholdSeconds: thresholdSeconds) { parts.append(idle) }
        parts.append(startedBy)
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "3.3 GB · 3 processes".
    public static func totalText(of tree: CommandTree) -> String {
        let count = tree.processCount == 1 ? "1 process" : "\(tree.processCount) processes"
        return Fmt.bytes(tree.bytes) + " \u{00B7} " + count
    }
}

/// The words in the header of the Codex background service group.
public enum CodexServiceBreakdown {
    /// The service's own memory: what the group holds minus the memory of the trees.
    public static func serviceBytes(total: UInt64, trees: [CommandTree]) -> UInt64 {
        let inTrees = trees.reduce(UInt64(0)) { $0 + $1.bytes }
        return total > inTrees ? total - inTrees : 0
    }

    /// "Service 321 MB · 3 dev servers 9.6 GB (quiet 3 h) · 2 MCP servers 70 MB".
    /// A kind whose trees are all idle gets "(quiet 3 h)", the shortest quiet time of them; a kind with
    /// some quiet trees gets "(2 quiet)".
    public static func line(serviceBytes: UInt64, trees: [CommandTree], thresholdSeconds: TimeInterval) -> String {
        var parts: [String] = ["Service " + Fmt.bytes(serviceBytes)]
        var byWord: [String: [CommandTree]] = [:]
        for tree in trees { byWord[tree.kindWord, default: []].append(tree) }
        let words = byWord.keys.sorted { a, b in
            let ra = rank(a)
            let rb = rank(b)
            return ra != rb ? ra < rb : a < b
        }
        for word in words {
            let list = byWord[word] ?? []
            let bytes = list.reduce(UInt64(0)) { $0 + $1.bytes }
            var text = "\(list.count) \(Fmt.plural(word, count: list.count)) \(Fmt.bytes(bytes))"
            var idleCount = 0
            var shortest: Int?
            for tree in list where !tree.isServiceOwned && CommandTreeRules.isIdle(tree, thresholdSeconds: thresholdSeconds) {
                idleCount += 1
                let seconds = tree.idleSeconds ?? 0
                shortest = min(shortest ?? seconds, seconds)
            }
            if idleCount > 0, let seconds = shortest {
                if idleCount == list.count {
                    text += " (quiet \(CommandTreeRules.shortDuration(seconds)))"
                } else {
                    text += " (\(idleCount) quiet)"
                }
            }
            parts.append(text)
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "mostly dev servers" when the commands the service started (not its MCP servers) hold most of the
    /// memory of the group and at least 1 GB; nil otherwise. The word is the kind with the most memory.
    public static func mostlyWord(total: UInt64, trees: [CommandTree]) -> String? {
        guard total > 0 else { return nil }
        var byWord: [String: UInt64] = [:]
        var commandBytes: UInt64 = 0
        for tree in trees where !tree.isServiceOwned {
            byWord[tree.kindWord, default: 0] += tree.bytes
            commandBytes += tree.bytes
        }
        guard commandBytes >= 1_073_741_824, commandBytes * 10 > total * 6 else { return nil }
        var best: (word: String, bytes: UInt64)?
        for (word, bytes) in byWord {
            if let current = best {
                if bytes > current.bytes || (bytes == current.bytes && word < current.word) { best = (word, bytes) }
            } else {
                best = (word, bytes)
            }
        }
        guard let top = best else { return nil }
        return "mostly " + Fmt.plural(top.word, count: 2)
    }

    /// The order of the kinds in the line: commands first, MCP servers last.
    private static func rank(_ word: String) -> Int {
        switch word {
        case "Dev server": return 0
        case "Package install": return 1
        case "Test runner": return 2
        case "Build daemon": return 3
        case "Language server": return 4
        case "Script": return 5
        case "Command": return 6
        case "Codex helper": return 98
        case "MCP server": return 99
        default: return 50
        }
    }
}
