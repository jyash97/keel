// TranscriptClock.swift
// Layer: KeelCore / Leftovers / services (file system: stat and one folder listing; never reads a file).
// When did an editor chat last do something? Claude Code writes every turn of a conversation to
// `<config folder>/projects/<encoded folder>/<session id>.jsonl` (the config folder is the process's
// CLAUDE_CONFIG_DIR, or ~/.claude; the encoded folder is the working folder with "/" and "." turned into "-"). The
// file's modification time is the chat's real last activity, also for the hours before Keel was started. Keel only
// asks for that time (a stat); it never opens or reads the file.
//
// Cheap on purpose:
//   - per session id, the found path and its time are kept, and stat-ed again at most once a minute;
//   - the encoded folder is tried first (two spellings: "/" and "." -> "-", and every character that is not a letter
//     or a digit -> "-");
//   - only when that misses: the names in `<config>/projects` (listed at most once per 5 minutes per config folder)
//     are tried with the same file name, at most once per 5 minutes per id.
// The id is checked first (`EditorChatArgs.isSessionId`), so the path never holds anything else from the arguments.
// Not thread safe: AppModel calls it from its work queue only.
import Foundation

public final class TranscriptClock {

    /// The two file system calls, replaceable in tests.
    public struct FileSystem {
        /// The modification time of the file at a path, nil when there is none (a stat).
        public var modified: (String) -> Date?
        /// The names in a folder, [] when it cannot be listed.
        public var names: (String) -> [String]

        public init(modified: @escaping (String) -> Date?, names: @escaping (String) -> [String]) {
            self.modified = modified
            self.names = names
        }

        /// The real file system: `attributesOfItem` (a stat) and `contentsOfDirectory` (a listing).
        public static var live: FileSystem {
            FileSystem(
                modified: { path in
                    (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                },
                names: { path in
                    (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
                })
        }
    }

    /// A known file is stat-ed again at most this often (1 minute).
    public static let restatSeconds: TimeInterval = 60
    /// `<config>/projects` is listed, and a missing id looked for in every folder of it, at most this often (5 min).
    public static let searchSeconds: TimeInterval = 5 * 60
    /// The most project folders tried for one id.
    public static let maxFolders = 2_000

    private struct Entry {
        var path: String?
        var modified: Date?
        var checkedAt: Date
        var searchedAt: Date?
    }

    private let fileSystem: FileSystem
    /// By "<config>\0<id>".
    private var entries: [String: Entry] = [:]
    /// By the projects folder.
    private var listings: [String: (names: [String], at: Date)] = [:]

    public init(fileSystem: FileSystem = .live) {
        self.fileSystem = fileSystem
    }

    /// How many ids are remembered (the tests check the pruning).
    public var trackedCount: Int { entries.count }

    /// The modification time of the chat's transcript, nil when it is not found (a new chat has none until its first
    /// message) or the id is not shaped like one.
    /// - configDir: the process's CLAUDE_CONFIG_DIR, or the default Claude folder. Must be an absolute path.
    /// - cwd: the chat's working folder, for the encoded folder name; nil goes straight to the search.
    public func modifiedAt(sessionId: String, configDir: String, cwd: String?, now: Date) -> Date? {
        guard EditorChatArgs.isSessionId(sessionId), let projects = TranscriptClock.projectsFolder(configDir) else {
            return nil
        }
        let key = projects + "\u{0}" + sessionId
        let fileName = sessionId + ".jsonl"
        var searchedAt: Date?
        if var entry = entries[key] {
            if TranscriptClock.isRecent(entry.checkedAt, now: now, within: TranscriptClock.restatSeconds) {
                return entry.modified
            }
            searchedAt = entry.searchedAt
            if let path = entry.path, let date = fileSystem.modified(path) {
                entry.modified = date
                entry.checkedAt = now
                entries[key] = entry
                return date
            }
        }

        // The encoded folder first.
        let encoded = TranscriptClock.encodedFolders(cwd)
        var found: (path: String, date: Date)?
        for folder in encoded {
            let path = projects + "/" + folder + "/" + fileName
            if let date = fileSystem.modified(path) {
                found = (path, date)
                break
            }
        }
        // Then every project folder, at most once per 5 minutes for this id.
        if found == nil, !TranscriptClock.isRecent(searchedAt, now: now, within: TranscriptClock.searchSeconds) {
            searchedAt = now
            for folder in projectFolders(projects, now: now) where !encoded.contains(folder) {
                let path = projects + "/" + folder + "/" + fileName
                if let date = fileSystem.modified(path) {
                    found = (path, date)
                    break
                }
            }
        }
        entries[key] = Entry(path: found?.path, modified: found?.date, checkedAt: now, searchedAt: searchedAt)
        return found?.date
    }

    /// Forgets the ids that no live chat uses any more, and listings older than the search interval.
    public func prune(keepingIds ids: Set<String>, now: Date) {
        entries = entries.filter { key, _ in
            guard let cut = key.lastIndex(of: "\u{0}") else { return false }
            return ids.contains(String(key[key.index(after: cut)...]))
        }
        listings = listings.filter { _, listing in
            TranscriptClock.isRecent(listing.at, now: now, within: TranscriptClock.searchSeconds)
        }
    }

    // MARK: - Pieces

    /// "<config>/projects" for an absolute config folder (a trailing "/" dropped), nil for anything else.
    static func projectsFolder(_ configDir: String) -> String? {
        var dir = configDir.trimmingCharacters(in: .whitespacesAndNewlines)
        while dir.count > 1 && dir.hasSuffix("/") { dir.removeLast() }
        guard dir.hasPrefix("/"), dir.count > 1 else { return nil }
        return dir + "/projects"
    }

    /// The folder names Claude Code may have given the working folder: "/" and "." -> "-", then (when different) every
    /// character that is not an ASCII letter or digit -> "-". Empty for no folder.
    static func encodedFolders(_ cwd: String?) -> [String] {
        guard let cwd = cwd, !cwd.isEmpty else { return [] }
        let simple = String(cwd.map { $0 == "/" || $0 == "." ? "-" : $0 })
        let strict = String(cwd.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "-" })
        return simple == strict ? [simple] : [simple, strict]
    }

    /// True when `date` is set and at most `seconds` before `now` (a clock that went back counts as not recent).
    static func isRecent(_ date: Date?, now: Date, within seconds: TimeInterval) -> Bool {
        guard let date = date else { return false }
        let age = now.timeIntervalSince(date)
        return age >= 0 && age < seconds
    }

    /// The names in "<config>/projects", listed at most once per 5 minutes (hidden names left out, at most 2,000).
    private func projectFolders(_ projects: String, now: Date) -> [String] {
        if let listing = listings[projects],
           TranscriptClock.isRecent(listing.at, now: now, within: TranscriptClock.searchSeconds) {
            return listing.names
        }
        let names = Array(fileSystem.names(projects).filter { !$0.hasPrefix(".") && !$0.contains("/") }
            .sorted().prefix(TranscriptClock.maxFolders))
        listings[projects] = (names, now)
        return names
    }
}
