// CodexRolloutReader.swift
// Layer: KeelCore / Codex / services (reads files; the rules that interpret them are in CodexTurnRules).
// Finds the "rollout" log a running Codex session writes and returns the types of its newest events.
//
// For a React developer: think of it as tailing a log file, but keeping only five short strings per
// line (see CodexEvent) and throwing the rest away at once. Prompts, command arguments and outputs
// are in those lines; they are parsed in memory and never stored, logged or written anywhere.
//
// Finding the file for one Codex process:
//   0. A session served by the Codex background service holds no file itself: the service does. The
//      caller finds the file through CodexServiceIndex + CodexThreadMatcher and passes it in
//      (`pathHint`); this reader then only reads it.
//   1. Failing that, the files the session has open (libproc, PROC_PIDLISTFDS + PROC_PIDFDVNODEPATHINFO):
//      a path under a `sessions` folder that ends in `.jsonl`. The root process is asked first, then the
//      other agent processes of its tree (at most 8 in all): an npm install of Codex is a node
//      wrapper, and the native `codex` it starts is the one that holds the file open. A process can
//      hold several rollouts (after `/new` the old conversation stays loaded for up to 30 minutes,
//      and a sub-agent's conversation is open too): sub-agent files are skipped and the most
//      recently written of the rest wins. Looked up when the file is not known yet, and then again at
//      most every 30 seconds (also when a file is known: after `/new` the same process opens a new
//      file, and a file found by the fallback below is replaced as soon as the real open file shows).
//      Never on every tick.
//   2. Failing that, and only when the caller finds no Codex service to ask, the rollout files of the
//      last 3 day folders under <CODEX_HOME>/sessions/YYYY/MM/DD whose first line (`session_meta`, at
//      most 256 KB read) names the process's working directory, and which were written at or after
//      the process started. Of those, the file CREATED closest to the process start wins (failing
//      that, the one written last). A file that another session already uses is not offered twice.
//      This guess is made once, not repeated on a timer: with two sessions in one folder an old idle
//      session would otherwise pick up the younger one's newer file. The result says it is a guess
//      (`CodexRolloutSource.folderGuess`), and the rules then never turn a pending call into Needs you.
//
// Reading: only the last 64 KB, and only when the file's size or date changed since the last time
// (the parsed events are kept per session; entries of sessions that ended are dropped).
//
// The turn start can fall out of that window (one large command output is up to 64 KB), and then the
// window alone cannot say a turn is open. So the reader also keeps ONE short string per session: the
// type of the newest turn boundary it has seen ("task_started" ...). It is carried over from read to
// read while the file only grows. When the first window has no boundary, earlier 64 KB chunks (1 MB at
// most, once per file) are searched for the boundary names as plain text, with no JSON parsing; only
// the name is kept (`CodexRolloutRead.carriedBoundary`).
//
// The same pass also picks up the conversation's token total from the newest `token_count` line (four
// numbers, see CodexTokenUsage), for Session limits' per-conversation budget. No extra file read: it
// rides on the parse that already happens. Like the boundary it is carried over while the file grows.
// Every token_count line is fed to a `CodexTokenAccumulator` exactly once, in file order (lines are told
// apart by where they end in the file, which only grows), so a total that Codex resets after a context-window
// overflow never makes the conversation's amount go backwards.
import Darwin
import Foundation

/// What to find a rollout for.
public struct CodexRolloutRequest: Equatable {
    public var pid: Int32
    public var startSec: UInt64
    public var cwd: String?
    public var codexHome: String?
    /// The other agent processes of the session's tree (see `AgentSession.agentPids`), asked for an
    /// open rollout file after `pid` itself.
    public var filePids: [Int32]

    public init(pid: Int32, startSec: UInt64, cwd: String?, codexHome: String?, filePids: [Int32] = []) {
        self.pid = pid
        self.startSec = startSec
        self.cwd = cwd
        self.codexHome = codexHome
        self.filePids = filePids
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }
}

/// How sure it is that a rollout belongs to the session it was read for.
public enum CodexRolloutSource: Equatable {
    /// The session's own process holds the file open (Codex without the background service).
    case ownFile
    /// The Codex background service holds it, and the matcher paired it with the session.
    case service(CodexMatchConfidence)
    /// Found by looking at recent files in the session's folder: a guess.
    case folderGuess
}

/// The newest events of a rollout and when the file last changed.
public struct CodexRolloutRead: Equatable {
    public var events: [CodexEvent]
    public var modified: Date
    public var source: CodexRolloutSource
    /// The thread id from the file's first line, when it could be read.
    public var threadId: String?
    /// The type of the newest turn boundary the reader knows of ("task_started", "task_complete" ...),
    /// found in `events` or, when the window has none, carried over or searched for before it. A
    /// boundary inside `events` overrides it in `CodexTurnRules.evaluate`. nil: none seen.
    public var carriedBoundary: String?
    /// The conversation's blended token total from the newest `token_count` line (see CodexTokenUsage),
    /// found in the window or carried over from the last read while the same file only grew. nil: none
    /// seen (a relaunch with no token_count in the last 64 KB, or a log that has none yet).
    public var conversationTokens: Int?
    /// The cumulative usage behind `conversationTokens` (reset-safe, see `CodexTokenAccumulator`), for the
    /// token-burn weight. nil when `conversationTokens` is nil.
    public var conversationUsage: CodexTokenUsage?

    public init(events: [CodexEvent], modified: Date, source: CodexRolloutSource = .ownFile,
                threadId: String? = nil, carriedBoundary: String? = nil, conversationTokens: Int? = nil,
                conversationUsage: CodexTokenUsage? = nil) {
        self.conversationUsage = conversationUsage
        self.conversationTokens = conversationTokens
        self.events = events
        self.modified = modified
        self.source = source
        self.threadId = threadId
        self.carriedBoundary = carriedBoundary
    }
}

public final class CodexRolloutReader {
    private struct Cached {
        var path: String
        var size: UInt64
        var modified: Date
        var events: [CodexEvent]
        /// The type of the newest turn boundary seen so far (in the window, carried or searched for).
        var lastBoundary: String?
        /// True once the part of the file before the window was searched for a boundary.
        var searchedBefore: Bool
        /// Every token_count usage fed so far, in file order (carried like `lastBoundary`).
        var tokens: CodexTokenAccumulator
        /// Where the last fed token_count line ends in the file: lines ending at or before it were counted.
        var tokensFedTo: UInt64
    }

    private let paths: Paths
    private let fm = FileManager.default
    private var known: [ProcKey: String] = [:]
    /// Sessions whose `known` file came from the folder search (a guess), not from an open file.
    private var guessed = Set<ProcKey>()
    private var lastLookup: [ProcKey: Date] = [:]
    private var cache: [ProcKey: Cached] = [:]
    /// The last look at the files a session's own processes hold open (see `ownOpenFile`).
    private var ownLookup: [ProcKey: (at: Date, path: String?)] = [:]
    /// First-line facts per file path (bounded; see `meta(forPath:)`).
    private var metaCache: [String: CodexRolloutMeta] = [:]
    private static let maxMetaEntries = 512

    private let tailBytes = 64 * 1024
    /// How far back from the window the search for a turn boundary goes, in all.
    private let boundarySearchBytes: UInt64 = 1024 * 1024
    private let lookupEvery: TimeInterval = 30
    /// The most processes asked for an open file in one lookup (the root and its agent children).
    private let maxFilePids = 8
    private let dayFoldersToSearch = 3
    private let filesPerFolder = 40

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// Number of sessions with remembered state (for tests: pruning keeps this small).
    public var trackedCount: Int {
        Set(known.keys).union(cache.keys).union(lastLookup.keys).union(ownLookup.keys).count
    }

    /// Forgets sessions that are not running any more.
    public func prune(alive: Set<ProcKey>) {
        known = known.filter { alive.contains($0.key) }
        guessed = guessed.filter { alive.contains($0) }
        lastLookup = lastLookup.filter { alive.contains($0.key) }
        cache = cache.filter { alive.contains($0.key) }
        ownLookup = ownLookup.filter { alive.contains($0.key) }
    }

    /// The rollout file one of the session's OWN processes holds open (the root, then the other agent
    /// processes of its tree), or nil. Looked at most every 30 seconds per session; in between the
    /// last answer is returned. A session served by the Codex background service has none.
    /// Call from one queue only.
    public func ownOpenFile(_ request: CodexRolloutRequest, now: Date) -> String? {
        let key = request.key
        if let last = ownLookup[key], now.timeIntervalSince(last.at) < lookupEvery { return last.path }
        let path = openRollout(request)
        ownLookup[key] = (at: now, path: path)
        return path
    }

    /// The newest events of this session's rollout, or nil when no file could be found or read.
    /// - pathHint: the file, when the caller already knows it (from `ownOpenFile`, or from the Codex
    ///   service index). The search is skipped then.
    /// - hintConfidence: set when the hint comes from the service index: the result then says
    ///   `.service(confidence)`. nil with a hint means the session holds the file itself.
    /// - excluding: files the folder guess must never pick (conversations an editor extension's or an app's Codex
    ///   server holds: `CodexRouting.heldOutsideDaemons`). An earlier guess that is one of them is dropped.
    /// Call from one queue only.
    public func read(_ request: CodexRolloutRequest, now: Date, pathHint: String? = nil,
                     hintConfidence: CodexMatchConfidence? = nil, excluding: Set<String> = []) -> CodexRolloutRead? {
        let key = request.key
        var source = CodexRolloutSource.ownFile
        let located: String?
        if let hint = pathHint {
            located = hint
            if let confidence = hintConfidence { source = .service(confidence) }
        } else {
            located = locate(request, now: now, excluding: excluding)
            if guessed.contains(key) { source = .folderGuess }
        }
        guard let path = located else { return nil }
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              (attrs[.type] as? FileAttributeType) == FileAttributeType.typeRegular else {
            known[key] = nil   // the file is gone: look again next time
            guessed.remove(key)
            cache[key] = nil
            return nil
        }
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let modified = (attrs[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
        let threadId = meta(forPath: path)?.threadId

        if let hit = cache[key], hit.path == path, hit.size == size, hit.modified == modified {
            let usage = hit.tokens.current
            return CodexRolloutRead(events: hit.events, modified: modified, source: source, threadId: threadId,
                                    carriedBoundary: hit.lastBoundary, conversationTokens: usage?.blended,
                                    conversationUsage: usage)
        }
        let tail = readTail(path: path, size: size)
        let events = tail.events
        // The last read of this session, when it was the same file and the file only grew since: what it found
        // (token totals, the turn boundary) carries over. Another file, or a file that shrank, starts again.
        let grown = cache[key].flatMap { hit -> Cached? in hit.path == path && size >= hit.size ? hit : nil }
        // Token totals: carried over, and each token_count line of the window that was not counted yet is added in
        // file order. A total that fell is a reset (CodexTokenAccumulator), never less use.
        var accumulator = grown?.tokens ?? CodexTokenAccumulator()
        var fedTo: UInt64 = grown?.tokensFedTo ?? 0
        for item in tail.usages where item.end > fedTo {
            accumulator.add(item.usage)
            fedTo = item.end
        }
        let usage = accumulator.current
        // The newest turn boundary: in this window, else the one carried from the last read (`grown`), else
        // searched for once in the part before the window.
        var boundary = Self.lastBoundary(in: events)
        var searched = false
        if boundary == nil {
            if let hit = grown {
                boundary = hit.lastBoundary
                searched = hit.searchedBefore
            }
            if boundary == nil && !searched {
                let windowStart = size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0
                boundary = searchBackForBoundary(path: path, windowStart: windowStart)
                searched = true
            }
        }
        cache[key] = Cached(path: path, size: size, modified: modified, events: events,
                            lastBoundary: boundary, searchedBefore: searched, tokens: accumulator, tokensFedTo: fedTo)
        return CodexRolloutRead(events: events, modified: modified, source: source, threadId: threadId,
                                carriedBoundary: boundary, conversationTokens: usage?.blended,
                                conversationUsage: usage)
    }

    // MARK: - Finding the file

    private func locate(_ request: CodexRolloutRequest, now: Date, excluding: Set<String>) -> String? {
        let key = request.key
        // A guess that turned out to be a conversation another Codex server holds (an editor's or an app's chat) is
        // not this session's: forget it, and look again at the next lookup.
        if let current = known[key], guessed.contains(key), excluding.contains(current) {
            known[key] = nil
            guessed.remove(key)
            cache[key] = nil
        }
        // Do not look on every tick: a session without a log would cost a lookup each time.
        if let last = lastLookup[key], now.timeIntervalSince(last) < lookupEvery { return known[key] }
        lastLookup[key] = now

        if let current = known[key] {
            // Already known: ask the open files again. A different file means the session moved on
            // (`/new`) or the earlier choice was a guess; no answer keeps the known file (Codex can be
            // between two files, and a guessed file has no open descriptor to compare with).
            let opened = openRollout(request)
            if let other = opened, other != current {
                known[key] = other
                guessed.remove(key)
                return other
            }
            if opened == current { guessed.remove(key) }   // the open file confirms what was a guess
            return current
        }
        if let opened = openRollout(request) {
            known[key] = opened
            guessed.remove(key)
            return opened
        }
        if let path = searchRecentFiles(request, excluding: excluding) {
            known[key] = path
            guessed.insert(key)
            return path
        }
        return nil
    }

    /// The rollout file one of the session's agent processes has open, or nil. Asks the root first,
    /// then the other agent processes, at most `maxFilePids` in all. When a process holds several
    /// rollouts, the ones of sub-agents are left out and the most recently written of the rest wins:
    /// the lowest descriptor is the OLDEST conversation (after `/new` it stays open for up to 30 minutes).
    private func openRollout(_ request: CodexRolloutRequest) -> String? {
        var pids: [Int32] = [request.pid]
        for pid in request.filePids where !pids.contains(pid) && pids.count < maxFilePids {
            pids.append(pid)
        }
        for pid in pids {
            let opened = Libproc.openFilePaths(pid) { path -> Bool in
                path.hasSuffix(".jsonl") && path.contains("/sessions/")
            }
            var best: (path: String, modified: Date)?
            for path in opened {
                if let facts = meta(forPath: path), facts.isSubAgent { continue }
                let attributes = try? fm.attributesOfItem(atPath: path)
                let modified = (attributes?[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
                if let current = best {
                    if modified > current.modified || (modified == current.modified && path > current.path) {
                        best = (path: path, modified: modified)
                    }
                } else {
                    best = (path: path, modified: modified)
                }
            }
            if let found = best { return found.path }
        }
        return nil
    }

    /// The fallback: a recent rollout whose `session_meta` cwd is this process's cwd.
    private func searchRecentFiles(_ request: CodexRolloutRequest, excluding: Set<String>) -> String? {
        guard let cwd = request.cwd, !cwd.isEmpty else { return nil }
        // A session started without CODEX_HOME uses ~/.codex (Keel's own environment says nothing about it).
        let home = request.codexHome ?? paths.defaultCodexDir
        let root = home + "/sessions"
        let started = Date(timeIntervalSince1970: TimeInterval(request.startSec))
        // Files other sessions already use are not offered again.
        let taken = Set(known.filter { $0.key != request.key }.map { $0.value })

        var candidates: [(path: String, born: Date, modified: Date)] = []
        for folder in recentDayFolders(root: root) {
            let names = ((try? fm.contentsOfDirectory(atPath: folder)) ?? [])
                .filter { $0.hasPrefix("rollout-") && $0.hasSuffix(".jsonl") }
                .sorted(by: >)
                .prefix(filesPerFolder)
            for name in names {
                let path = folder + "/" + name
                if taken.contains(path) || excluding.contains(path) { continue }
                guard let attrs = try? fm.attributesOfItem(atPath: path),
                      let modified = attrs[.modificationDate] as? Date else { continue }
                let born = (attrs[.creationDate] as? Date) ?? modified
                // Written at or after the process started (a file from an earlier session is not ours).
                if max(born, modified) < started { continue }
                guard meta(forPath: path)?.cwd == cwd else { continue }
                candidates.append((path, born, modified))
            }
        }
        // The file created closest to the process start is the one it made; failing that, the newest.
        let best = candidates.min { a, b in
            let da = abs(a.born.timeIntervalSince(started))
            let db = abs(b.born.timeIntervalSince(started))
            if da != db { return da < db }
            return a.modified > b.modified
        }
        return best?.path
    }

    /// The newest `dayFoldersToSearch` day folders (year / month / day), newest first.
    private func recentDayFolders(root: String) -> [String] {
        var out: [String] = []
        for year in numberedSubfolders(root) {
            for month in numberedSubfolders(root + "/" + year) {
                for day in numberedSubfolders(root + "/" + year + "/" + month) {
                    out.append(root + "/" + year + "/" + month + "/" + day)
                    if out.count == dayFoldersToSearch { return out }
                }
            }
        }
        return out
    }

    /// Sub-folder names that are numbers ("2026", "05", "17"), biggest first.
    private func numberedSubfolders(_ path: String) -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: path)) ?? []
        return names.filter { !$0.isEmpty && $0.allSatisfy { $0.isNumber } }.sorted(by: >)
    }

    /// The facts of a file's first line (see CodexRolloutMeta), read once per path and kept, or nil when
    /// the line cannot be read yet (a failure is not kept, so the next look tries again).
    private func meta(forPath path: String) -> CodexRolloutMeta? {
        if let hit = metaCache[path] { return hit }
        guard let found = CodexRolloutMetaReader.read(path: path) else { return nil }
        if metaCache.count >= Self.maxMetaEntries { metaCache.removeAll() }
        metaCache[path] = found
        return found
    }

    // MARK: - Turn boundaries

    /// The turn boundary names that are searched for before the window (no "user_message": it is not
    /// written to every rollout, and a turn always starts with task_started too).
    static let boundaryNames = ["task_started", "turn_started", "task_complete", "turn_complete",
                                "turn_aborted", "shutdown_complete"]

    /// The payload type of the newest `event_msg` boundary among the events, or nil.
    static func lastBoundary(in events: [CodexEvent]) -> String? {
        for event in events.reversed() where event.type == "event_msg" {
            if let payload = event.payloadType, CodexTurnRules.turnBoundaries.contains(payload) { return payload }
        }
        return nil
    }

    /// The name of the boundary that appears last in a chunk of raw file bytes, found as plain text
    /// (`"type":"task_started"`), or nil. Nothing is parsed and nothing but the name is kept. Quotes
    /// inside the log's text are escaped (`\"`), so a prompt or output that mentions a boundary does not match.
    static func lastBoundaryName(inChunk data: Data) -> String? {
        var best: (name: String, at: Int)?
        for name in boundaryNames {
            guard let marker = ("\"type\":\"" + name + "\"").data(using: .utf8),
                  let range = data.range(of: marker, options: .backwards) else { continue }
            if let current = best, current.at >= range.lowerBound { continue }
            best = (name: name, at: range.lowerBound)
        }
        return best?.name
    }

    /// Looks for a boundary in the part of the file BEFORE `windowStart`, in 64 KB chunks going back,
    /// 1 MB in all. Each chunk reads a few bytes further on, so a name cut at a chunk edge is still seen.
    private func searchBackForBoundary(path: String, windowStart: UInt64) -> String? {
        guard windowStart > 0, let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { _ = try? handle.close() }
        let chunk = UInt64(tailBytes)
        let overlap: UInt64 = 64
        var end = windowStart
        var covered: UInt64 = 0
        while end > 0 && covered < boundarySearchBytes {
            let start = end > chunk ? end - chunk : 0
            let readEnd = min(windowStart, end + overlap)
            do {
                try handle.seek(toOffset: start)
                let data = try handle.read(upToCount: Int(readEnd - start)) ?? Data()
                if let name = Self.lastBoundaryName(inChunk: data) { return name }
            } catch {
                return nil
            }
            covered += end - start
            end = start
        }
        return nil
    }

    // MARK: - Reading the tail

    /// The events of the last 64 KB of the file, and every token_count usage among them with the file offset
    /// where its line ends (oldest first). The first line of a cut-off read is dropped, because it starts in
    /// the middle.
    private func readTail(path: String, size: UInt64) -> (events: [CodexEvent], usages: [(end: UInt64, usage: CodexTokenUsage)]) {
        guard size > 0, let handle = FileHandle(forReadingAtPath: path) else { return ([], []) }
        defer { _ = try? handle.close() }
        var data = Data()
        let cutOff = size > UInt64(tailBytes)
        let windowStart = cutOff ? size - UInt64(tailBytes) : 0
        do {
            if cutOff { try handle.seek(toOffset: windowStart) }
            data = try handle.read(upToCount: tailBytes) ?? Data()
        } catch {
            return ([], [])
        }
        var events: [CodexEvent] = []
        var usages: [(end: UInt64, usage: CodexTokenUsage)] = []
        var isFirst = true
        for slice in data.split(separator: 10, omittingEmptySubsequences: true) {
            if isFirst {
                isFirst = false
                if cutOff { continue }
            }
            let parsed: CodexParsedLine? = autoreleasepool { () -> CodexParsedLine? in
                CodexEventExtractor.parse(line: Data(slice))
            }
            if let line = parsed {
                events.append(line.event)
                if let usage = line.usage, usage.blended != nil {
                    // A slice keeps the indices of `data`, so its end is its offset from the window start.
                    let end = windowStart + UInt64(slice.endIndex - data.startIndex)
                    usages.append((end: end, usage: usage))
                }
            }
        }
        // Keep only the newest events.
        if events.count > CodexTurnRules.maxEvents { events.removeFirst(events.count - CodexTurnRules.maxEvents) }
        return (events, usages)
    }
}
