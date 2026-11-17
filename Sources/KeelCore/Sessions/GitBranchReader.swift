// GitBranchReader.swift
// Layer: KeelCore / Sessions / services.
// "Which branch is this session's folder on?" answered by reading files, never by running git:
//   1. Walk up from the session's folder (at most 20 levels) to the first folder that has a `.git`.
//   2. `.git` is a folder: read `.git/HEAD`.  `.git` is a file (a linked worktree or a submodule):
//      it says "gitdir: <folder>", and that folder holds the HEAD to read.
//   3. GitBranchRules turns the HEAD text into "feat/login" or a short commit id.
// Only a few hundred bytes are read per folder. Answers are kept per folder and looked at again
// after 30 seconds, so a `git switch` shows up soon without reading on every refresh.
// Not thread safe: use one reader from one queue (AppModel keeps it on its work queue).
import Foundation

public final class GitBranchReader {
    /// How many folders are climbed looking for `.git`.
    public static let maxDepth = 20
    /// How long an answer is trusted before the files are read again.
    public static let refreshSeconds: TimeInterval = 30
    /// The most folders remembered; older answers are dropped first.
    static let maxEntries = 64
    /// A HEAD or gitdir file is a line or two; anything longer is not read.
    static let maxFileBytes = 4096

    private struct Entry {
        var branch: String?
        var checked: Date
    }

    private var cache: [String: Entry] = [:]

    public init() {}

    /// The branch for a folder, from the cache when it is younger than `refreshSeconds`.
    public func branch(forCwd cwd: String, now: Date) -> String? {
        if let entry = cache[cwd], now.timeIntervalSince(entry.checked) < GitBranchReader.refreshSeconds,
           now >= entry.checked {
            return entry.branch
        }
        let found = GitBranchReader.readBranch(cwd: cwd)
        cache[cwd] = Entry(branch: found, checked: now)
        trim()
        return found
    }

    /// Forgets folders that no session uses any more.
    public func prune(keeping cwds: Set<String>) {
        cache = cache.filter { cwds.contains($0.key) }
    }

    /// Keeps the cache bounded even if prune is never called: drops the oldest answers.
    private func trim() {
        guard cache.count > GitBranchReader.maxEntries else { return }
        let oldestFirst = cache.sorted { a, b in
            (a.value.checked, a.key) < (b.value.checked, b.key)
        }
        for item in oldestFirst.prefix(cache.count - GitBranchReader.maxEntries) {
            cache[item.key] = nil
        }
    }

    // MARK: - Reading the files (no cache)

    /// The branch for a folder, read now. Static so tests can point it at a temporary folder.
    public static func readBranch(cwd: String) -> String? {
        guard cwd.hasPrefix("/") else { return nil }
        var dir = cwd
        for _ in 0...maxDepth {
            if let head = headFile(inDir: dir) {
                guard let text = readSmallFile(head) else { return nil }
                return GitBranchRules.parseHead(text)
            }
            let parent = (dir as NSString).deletingLastPathComponent
            if parent == dir || parent.isEmpty { break }
            dir = parent
        }
        return nil
    }

    /// The HEAD file for the repo whose root is `dir`, or nil when `dir` has no `.git`.
    private static func headFile(inDir dir: String) -> String? {
        let dotGit = (dir as NSString).appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue {
            return (dotGit as NSString).appendingPathComponent("HEAD")
        }
        // A file: "gitdir: <folder>". A file that says something else ends the search for this folder
        // (it is not a repository we understand), so no branch is shown.
        guard let text = readSmallFile(dotGit),
              let gitDir = GitBranchRules.parseGitdirFile(text, baseDir: dir) else { return "" }
        return (gitDir as NSString).appendingPathComponent("HEAD")
    }

    private static func readSmallFile(_ path: String) -> String? {
        if path.isEmpty { return nil }
        // Only a regular file is opened: opening a FIFO named HEAD would wait for a writer, and this
        // runs on the work queue. (A symbolic link is followed first, so a linked HEAD still works.)
        let resolved = (path as NSString).resolvingSymlinksInPath
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: resolved),
              (attributes[.type] as? FileAttributeType) == FileAttributeType.typeRegular else { return nil }
        guard let handle = FileHandle(forReadingAtPath: resolved) else { return nil }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: maxFileBytes)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
