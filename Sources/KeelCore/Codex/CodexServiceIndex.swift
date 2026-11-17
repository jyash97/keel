// CodexServiceIndex.swift
// Layer: KeelCore / Codex / services (reads open files through libproc; work queue only).
// Which conversations does a Codex background service hold open?
//
// A terminal `codex` session connects to the shared background service (`codex app-server --listen
// unix://`), which runs the conversation and holds its rollout file open (checked against the Codex
// source, `rollout/src/recorder.rs`: the process that runs the thread manager keeps the writer; with
// the service that is the service). So the service's open files are the list of live conversations.
// CodexThreadMatcher decides which belongs to which session.
//
// Cost: one PROC_PIDLISTFDS per service every 30 seconds (and at once when a session appears that
// has no conversation yet, or a service starts), one 256 KB-at-most head read per NEW rollout path
// (cached by path, dropped when the file is no longer open). Nothing but the facts CodexRolloutMeta
// names is kept; no event, no prompt.
//
// The count of open conversations is also what keeps the service from being offered as a leftover:
// Codex keeps a conversation loaded for up to 30 minutes after its terminal left (and a running turn
// goes on), so a service that holds one is in use.
import Foundation

public final class CodexServiceIndex {
    /// How often the open files are looked at when nothing asks for it sooner.
    public static let refreshSeconds: TimeInterval = 30
    /// The most open rollout paths looked at per service.
    static let maxPaths = 256
    /// The most first lines read in one refresh.
    static let maxNewMetaReads = 64

    private let openFiles: (Int32) -> [String]
    private var metaByPath: [String: CodexRolloutMeta] = [:]
    private var modifiedByPath: [String: Date] = [:]
    private var openPaths: [Int32: [String]] = [:]
    private var lastServers = Set<ProcKey>()
    private var lastRefresh = Date.distantPast
    private let fm = FileManager.default

    /// Looks at the real open files of a process.
    public convenience init() {
        self.init(openFiles: { pid in
            Libproc.openFilePaths(pid) { path -> Bool in
                path.hasSuffix(".jsonl") && path.contains("/sessions/")
            }
        })
    }

    /// Tests pass the open files in.
    init(openFiles: @escaping (Int32) -> [String]) {
        self.openFiles = openFiles
    }

    /// Looks at the services' open files, unless the last look is recent and the services are the same.
    /// - servers: the identities of the Codex servers that run now.
    /// - force: look now (a session without a conversation just appeared).
    public func refresh(servers: [ProcKey], now: Date, force: Bool = false) {
        let current = Set(servers)
        if !force && current == lastServers && now.timeIntervalSince(lastRefresh) < Self.refreshSeconds { return }
        lastServers = current
        lastRefresh = now

        var next: [Int32: [String]] = [:]
        var seen = Set<String>()
        var reads = 0
        for server in servers.sorted(by: { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }) {
            let paths = Array(openFiles(server.pid).prefix(Self.maxPaths))
            next[server.pid] = paths
            for path in paths {
                seen.insert(path)
                if metaByPath[path] == nil, reads < Self.maxNewMetaReads {
                    reads += 1
                    if let found = CodexRolloutMetaReader.read(path: path) { metaByPath[path] = found }
                }
                let attributes = try? fm.attributesOfItem(atPath: path)
                if let modified = attributes?[.modificationDate] as? Date { modifiedByPath[path] = modified }
            }
        }
        openPaths = next
        metaByPath = metaByPath.filter { seen.contains($0.key) }
        modifiedByPath = modifiedByPath.filter { seen.contains($0.key) }
    }

    /// The conversations a service holds open, oldest first. A sub-agent's is listed too, flagged
    /// `isSubAgent` (the matcher never offers it).
    public func threads(forServer pid: Int32) -> [CodexThreadFile] {
        var out: [CodexThreadFile] = []
        for path in openPaths[pid] ?? [] {
            guard let meta = metaByPath[path], let id = meta.threadId else { continue }
            let modified = modifiedByPath[path] ?? Date(timeIntervalSince1970: 0)
            out.append(CodexThreadFile(path: path, threadId: id, cwd: meta.cwd,
                                       startedAt: meta.startedAt ?? modified, modified: modified,
                                       isSubAgent: meta.isSubAgent, forkedFrom: meta.forkedFrom))
        }
        return out.sorted { ($0.startedAt, $0.path) < ($1.startedAt, $1.path) }
    }

    /// How many conversations each service holds open, by server pid. A file whose first line cannot
    /// be read counts (the service has it open, so it is in use); a sub-agent's does not.
    public var openThreadCounts: [Int32: Int] {
        var counts: [Int32: Int] = [:]
        for (pid, paths) in openPaths {
            counts[pid] = paths.filter { path in
                if let meta = metaByPath[path] { return !meta.isSubAgent }
                return true
            }.count
        }
        return counts
    }
}
