// WorkspaceCacheStore.swift
// Layer: KeelCore / Workspace / services.
// Remembers the last workspace scan on disk (~/Library/Application Support/Keel/workspace-cache.json)
// so Keel shows your worktrees and their sizes right after a relaunch or an update, instead of an
// empty "Scan" screen. Keel then refreshes the list in the background.
//
// What is stored: worktree paths, repo and branch names, commit ids, flags (merged, dirty,
// protected ...) and measured sizes. Never file contents. The file is owner-only (0600).
// Not stored: the folders the scan could not read (`WorktreeReport.blocked`); the refresh after launch finds them.
// Nothing here is trusted for actions: every clean-up re-checks the worktree with git right before
// it touches anything, exactly as after a fresh scan.
import Foundation

public struct WorkspaceCacheStore {
    /// Bumped only if the file layout changes in a way old code cannot read.
    public static let formatVersion = 1

    private struct File: Codable {
        var version: Int
        var report: WorktreeReport
    }

    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// The saved scan, or nil when there is none or it cannot be read.
    public func load() -> WorktreeReport? {
        guard let data = FileManager.default.contents(atPath: paths.workspaceCacheFile),
              let file = try? JSONDecoder().decode(File.self, from: data),
              file.version <= WorkspaceCacheStore.formatVersion else { return nil }
        return file.report
    }

    /// Saves a scan. Failing to save is harmless (the next launch simply scans again).
    public func save(_ report: WorktreeReport) {
        do {
            try paths.ensureSupportDirs()
            let data = try JSONEncoder().encode(File(version: WorkspaceCacheStore.formatVersion, report: report))
            try data.write(to: URL(fileURLWithPath: paths.workspaceCacheFile), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.workspaceCacheFile)
        } catch {
            // Ignored on purpose.
        }
    }
}
