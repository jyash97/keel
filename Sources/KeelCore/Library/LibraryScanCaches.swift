// LibraryScanCaches.swift
// Layer: KeelCore / Library (small in-memory caches, owned by LibraryScanner).
// Two things are worth remembering between scans, and both live only in memory:
//
//  1. `ClaudeJSONCache`: the MCP servers read from `~/.claude.json`. The file is big and Claude Code
//     rewrites it constantly, so a Rescan first looks at its size, date and inode; when they are
//     unchanged the file is not read at all. When Claude Code is in the middle of a rewrite and the
//     file cannot be read, the servers from the last good read are shown instead (with a calm
//     note), so they do not all turn into "Missing". Privacy: the servers are cached with their
//     arguments and address already masked (LibraryRedaction.masked), and nothing else from the
//     file is kept.
//
//  2. `FindingsCache`: the security findings of the text files of an item, keyed by the item, its
//     content hash and the rule version. A Rescan then re-reads only the items that changed.
//
// Both are pruned at the end of every scan (entries that were not visited are dropped), so they
// never grow, and they are never written to disk.
import Foundation

/// What `~/.claude.json` looked like when it was read.
struct FileStamp: Equatable {
    var size: UInt64
    /// Modification time in nanoseconds since 1970 (as far as a Date can tell).
    var modifiedNs: Int64
    var inode: UInt64
}

final class ClaudeJSONCache {
    struct Entry {
        var stamp: FileStamp
        var servers: [RawMcpServer]
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var touched = Set<String>()

    /// Number of remembered files (for tests).
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    func beginScan() {
        lock.lock()
        touched.removeAll()
        lock.unlock()
    }

    /// Forgets everything (the panel closed; see LibraryScanner.dropCaches).
    func removeAll() {
        lock.lock()
        entries = [:]
        touched = Set<String>()
        lock.unlock()
    }

    func finishScan() {
        lock.lock()
        let seen = touched
        entries = entries.filter { seen.contains($0.key) }
        touched.removeAll()
        lock.unlock()
    }

    /// The remembered servers when the file still has exactly this stamp.
    func servers(for path: String, matching stamp: FileStamp) -> [RawMcpServer]? {
        lock.lock()
        defer { lock.unlock() }
        touched.insert(path)
        if let entry = entries[path], entry.stamp == stamp { return entry.servers }
        return nil
    }

    /// The servers from the last good read, whatever the file looks like now.
    func lastServers(for path: String) -> [RawMcpServer]? {
        lock.lock()
        defer { lock.unlock() }
        touched.insert(path)
        return entries[path]?.servers
    }

    func store(_ servers: [RawMcpServer], for path: String, stamp: FileStamp) {
        lock.lock()
        entries[path] = Entry(stamp: stamp, servers: servers)
        touched.insert(path)
        lock.unlock()
    }
}

final class FindingsCache {
    private let lock = NSLock()
    private var entries: [String: [SecurityFinding]] = [:]
    private var touched = Set<String>()

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    func beginScan() {
        lock.lock()
        touched.removeAll()
        lock.unlock()
    }

    /// Forgets everything (the panel closed; see LibraryScanner.dropCaches).
    func removeAll() {
        lock.lock()
        entries = [:]
        touched = Set<String>()
        lock.unlock()
    }

    func finishScan() {
        lock.lock()
        let seen = touched
        entries = entries.filter { seen.contains($0.key) }
        touched.removeAll()
        lock.unlock()
    }

    /// `itemId`, the item's content hash and the rule version, so a change to any of them misses.
    static func key(itemId: String, hash: String) -> String {
        itemId + "\u{0}" + hash + "\u{0}" + String(SecurityScanRules.version)
    }

    func findings(for key: String) -> [SecurityFinding]? {
        lock.lock()
        defer { lock.unlock() }
        touched.insert(key)
        return entries[key]
    }

    func store(_ findings: [SecurityFinding], for key: String) {
        lock.lock()
        entries[key] = findings
        touched.insert(key)
        lock.unlock()
    }
}
