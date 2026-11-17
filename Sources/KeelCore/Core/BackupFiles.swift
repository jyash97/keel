// BackupFiles.swift
// Layer: KeelCore / Core / services (one tiny file check).
// Keel keeps a copy of a file it is about to edit next to it: `settings.json.keel-backup`. Before
// v0.9.0 (when Keel was called Tend) the suffix was `.tend-backup`. The rule "no backup exists, so
// Keel created this file" must hold for both: a file that has an old backup was NOT created by Keel.
import Foundation

public enum BackupFiles {
    public static let suffix = ".keel-backup"
    public static let legacySuffix = ".tend-backup"   // old name, kept so files from Tend still load

    /// `<file>.keel-backup`: where a new backup goes.
    public static func path(forFile file: String) -> String {
        file + suffix
    }

    /// Both spellings, new first.
    public static func allPaths(forFile file: String) -> [String] {
        [file + suffix, file + legacySuffix]
    }

    /// True when a backup of `file` exists under either name.
    public static func exists(forFile file: String) -> Bool {
        allPaths(forFile: file).contains { FileManager.default.fileExists(atPath: $0) }
    }
}
