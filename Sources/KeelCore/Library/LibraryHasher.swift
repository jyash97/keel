// LibraryHasher.swift
// Layer: KeelCore / Library (service: reads file contents to hash them).
// Gives every item a fingerprint, so a lockfile can say "this skill is exactly the one you had".
//
// How the hash of an item is made (from the spec):
//   for each file of the item, sorted by relative path:
//       relativePath + "\0" + hex(sha256(file content)) + "\n"
//   and the item hash is sha256 of all those lines together, written "sha256:<64 hex characters>".
//   - A symlink inside the folder is not followed; its "content" is the link's target text.
//   - A file over 10 MB is not read; it contributes "size + modification time" instead, and the
//     item is marked `approximate`. So does a folder with more than 2,000 files.
//
// Memory and speed: file hashes are cached in memory by path + size + modification time, so a
// rescan only reads files that changed. `beginScan` / `finishScan` drop cache entries for files
// that were not seen in the latest scan. Nothing is written to disk.
import Foundation
import CryptoKit

public struct ItemDigest: Equatable {
    /// "sha256:<hex>".
    public var hash: String
    public var approximate: Bool
    public var fileCount: Int
    /// Bytes of the files that were hashed or sized.
    public var totalBytes: UInt64

    public init(hash: String, approximate: Bool, fileCount: Int, totalBytes: UInt64) {
        self.hash = hash
        self.approximate = approximate
        self.fileCount = fileCount
        self.totalBytes = totalBytes
    }
}

public final class LibraryHasher {
    /// Files bigger than this contribute size + modification time instead of their content.
    public static let maxFileBytes: UInt64 = 10 * 1024 * 1024

    private let lock = NSLock()
    /// "path\0size\0mtimeMillis" to the hex SHA-256 of the content.
    private var cache: [String: String] = [:]
    private var touched = Set<String>()

    public init() {}

    /// How many file hashes are remembered (for tests).
    public var cachedFileCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    /// Forgets every remembered hash (the panel closed: the next scan reads the files again).
    public func dropCache() {
        lock.lock()
        cache = [:]
        touched = Set<String>()
        lock.unlock()
    }

    /// Call before a scan: starts a fresh list of the files that are still there.
    public func beginScan() {
        lock.lock()
        touched.removeAll()
        lock.unlock()
    }

    /// Call after a scan: forgets the hashes of files that were not seen.
    public func finishScan() {
        lock.lock()
        let seen = touched
        cache = cache.filter { seen.contains($0.key) }
        touched.removeAll()
        lock.unlock()
    }

    // MARK: - Hashing an item

    public func hash(walk: WalkResult) -> ItemDigest {
        var payload = Data()
        var approximate = walk.truncated
        var bytes: UInt64 = 0
        for file in walk.files {
            let content: String
            if file.isSymlink {
                content = LibraryHasher.sha256Hex(file.linkTarget ?? "")
            } else if file.size > LibraryHasher.maxFileBytes {
                content = "size:\(file.size),mtime:\(Int64(file.mtime))"
                approximate = true
                bytes += file.size
            } else if let hex = contentHash(of: file) {
                content = hex
                bytes += file.size
            } else {
                content = "unreadable"
                approximate = true
            }
            payload.append(Data((file.relativePath + "\0" + content + "\n").utf8))
        }
        return ItemDigest(hash: "sha256:" + LibraryHasher.sha256Hex(payload), approximate: approximate,
                          fileCount: walk.files.count, totalBytes: bytes)
    }

    /// The hex SHA-256 of one file's content, from the cache when size and date are unchanged.
    private func contentHash(of file: WalkedFile) -> String? {
        let key = file.path + "\0" + String(file.size) + "\0" + String(Int64(file.mtime * 1000))
        lock.lock()
        touched.insert(key)
        let hit = cache[key]
        lock.unlock()
        if let hit = hit { return hit }

        // autoreleasepool: a scan reads many files; free the temporary Foundation objects each time.
        let computed: String? = autoreleasepool { () -> String? in
            guard let data = FileManager.default.contents(atPath: file.path) else { return nil }
            return LibraryHasher.sha256Hex(data)
        }
        guard let value = computed else { return nil }
        lock.lock()
        cache[key] = value
        lock.unlock()
        return value
    }

    // MARK: - Hex helpers

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return hex(Array(digest))
    }

    public static func sha256Hex(_ text: String) -> String {
        sha256Hex(Data(text.utf8))
    }

    /// Lower-case hexadecimal.
    public static func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        var out = ""
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0F)])
        }
        return out
    }

    /// "sha256:a1b2c3d4e5…" to "a1b2c3d4".
    public static func short(_ hash: String) -> String {
        var h = hash
        if h.hasPrefix("sha256:") { h = String(h.dropFirst(7)) }
        return String(h.prefix(8))
    }
}
