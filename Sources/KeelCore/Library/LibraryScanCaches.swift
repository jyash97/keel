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
// never grow, and they are never written to disk. The pruning itself is `ScanMemo`, which
// LibraryHasher uses for its file hashes too.
import Foundation

/// What `~/.claude.json` looked like when it was read.
struct ScanFileStamp: Equatable {
    var size: UInt64
    /// Modification time in nanoseconds since 1970 (as far as a Date can tell).
    var modifiedNs: Int64
    var inode: UInt64
}

/// A small map, safe from any queue, that forgets at the end of a scan every key the scan did not ask
/// for or store. The three scan caches (the hasher's file hashes, `ClaudeJSONCache`, `FindingsCache`)
/// are built on it, so the "prune what was not visited" logic lives in one place.
final class ScanMemo<Value> {
    private let lock = NSLock()
    private var entries: [String: Value] = [:]
    private var touched = Set<String>()

    /// Number of remembered keys (for tests).
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    /// Call before a scan: starts a fresh list of the keys still in use.
    func beginScan() {
        lock.lock()
        touched.removeAll()
        lock.unlock()
    }

    /// Call after a scan: forgets every key the scan did not ask for or store.
    func finishScan() {
        lock.lock()
        let seen = touched
        entries = entries.filter { seen.contains($0.key) }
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

    /// The remembered value, or nil. Either way the key counts as still in use.
    func value(for key: String) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        touched.insert(key)
        return entries[key]
    }

    func store(_ value: Value, for key: String) {
        lock.lock()
        entries[key] = value
        touched.insert(key)
        lock.unlock()
    }
}

final class ClaudeJSONCache {
    struct Entry {
        var stamp: ScanFileStamp
        var servers: [RawMcpServer]
    }

    private let memo = ScanMemo<Entry>()

    /// Number of remembered files (for tests).
    var count: Int { memo.count }

    func beginScan() { memo.beginScan() }

    /// Forgets everything (the panel closed; see LibraryScanner.dropCaches).
    func removeAll() { memo.removeAll() }

    func finishScan() { memo.finishScan() }

    /// The remembered servers when the file still has exactly this stamp.
    func servers(for path: String, matching stamp: ScanFileStamp) -> [RawMcpServer]? {
        guard let entry = memo.value(for: path), entry.stamp == stamp else { return nil }
        return entry.servers
    }

    /// The servers from the last good read, whatever the file looks like now.
    func lastServers(for path: String) -> [RawMcpServer]? {
        memo.value(for: path)?.servers
    }

    func store(_ servers: [RawMcpServer], for path: String, stamp: ScanFileStamp) {
        memo.store(Entry(stamp: stamp, servers: servers), for: path)
    }
}

final class FindingsCache {
    private let memo = ScanMemo<[SecurityFinding]>()

    var count: Int { memo.count }

    func beginScan() { memo.beginScan() }

    /// Forgets everything (the panel closed; see LibraryScanner.dropCaches).
    func removeAll() { memo.removeAll() }

    func finishScan() { memo.finishScan() }

    /// `itemId`, the item's content hash and the rule version, so a change to any of them misses.
    static func key(itemId: String, hash: String) -> String {
        itemId + "\u{0}" + hash + "\u{0}" + String(SecurityScanRules.version)
    }

    func findings(for key: String) -> [SecurityFinding]? {
        memo.value(for: key)
    }

    func store(_ findings: [SecurityFinding], for key: String) {
        memo.store(findings, for: key)
    }
}
