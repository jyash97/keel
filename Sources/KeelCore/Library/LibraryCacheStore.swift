// LibraryCacheStore.swift
// Layer: KeelCore / Library (service: reads and writes one file).
// Remembers the last inventory at ~/Library/Application Support/Keel/library/last-scan.json (0600)
// so the Library tab shows results at once after a relaunch, then refreshes in the background.
//
// What is stored: item names, descriptions (200 characters at most), "~" paths, hashes, masked
// command lines, environment variable NAMES, findings and instruction file facts. Never file text,
// environment values or tokens. It is the same kind of tolerant cache as WorkspaceCacheStore:
// a file from another Keel version either loads what it can or is ignored.
import Foundation

public struct LibraryCacheStore {
    /// Bumped only if the file layout changes in a way old code cannot read.
    public static let formatVersion = 1

    private struct File: Codable {
        var version: Int
        var snapshot: LibrarySnapshot
    }

    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// The saved inventory, or nil when there is none or it cannot be read.
    public func load() -> LibrarySnapshot? {
        guard let data = FileManager.default.contents(atPath: paths.libraryScanFile),
              let file = try? JSONDecoder().decode(File.self, from: data),
              file.version <= LibraryCacheStore.formatVersion else { return nil }
        return file.snapshot
    }

    /// Saves an inventory. Failing to save is harmless (the next launch simply scans again).
    public func save(_ snapshot: LibrarySnapshot) {
        do {
            try paths.ensureSupportDirs()
            let data = try JSONEncoder().encode(File(version: LibraryCacheStore.formatVersion, snapshot: snapshot))
            try data.write(to: URL(fileURLWithPath: paths.libraryScanFile), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.libraryScanFile)
        } catch {
            // Ignored on purpose.
        }
    }
}
