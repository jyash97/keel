// BackupFiles.swift
// Layer: KeelCore / Core / services (small file checks and the copies Keel keeps of a file before its first edit).
// Keel keeps a copy of a file it is about to edit next to it: `settings.json.keel-backup`. Before
// v0.9.0 (when Keel was called Tend) the suffix was `.tend-backup`. The rule "no backup exists, so
// Keel created this file" must hold for both: a file that has an old backup was NOT created by Keel.
// That copy is the exact file (so `cp settings.json.keel-backup settings.json` restores it). A file reached through a
// link (a dotfiles setup) gets its copy in Keel's own folder instead, `<support>/link-backups/`, and that copy never
// holds a secret value: it goes through the same filter as Backups (`BackupFilters.jsonSecrets`), which replaces a
// key's value under `env` or `headers` with "<removed by Keel: secret>" and keeps everything else byte for byte.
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

    // MARK: - Copies in Keel's own folder (link-backups/)

    /// The folder of the copies of linked files, `<support>/link-backups`.
    public static func linkCopiesFolder(supportDir: String) -> String {
        supportDir + "/link-backups"
    }

    /// The bytes of the copy Keel keeps in its own folder of a JSON file with these bytes: the file itself when it
    /// holds no secret value, otherwise the file with each one replaced (the rest keeps its layout). nil when it is
    /// not JSON Keel can check.
    public static func linkCopyData(of data: Data) -> Data? {
        BackupFilters.apply(.jsonSecrets, to: data).data
    }

    /// Saves the copy of the linked JSON file `file` (links resolved) at `backup` in Keel's folder: without secret
    /// values (`linkCopyData`), owner-only (folder 0700, file 0600), written beside it and moved into place, so an
    /// older copy is replaced only by a complete new one. Throws when it cannot be made; the caller then changes
    /// nothing.
    public static func saveLinkCopy(of file: String, to backup: String) throws {
        let fm = FileManager.default
        guard case .file(let data, _) = UserFileGuard.read(file), let safe = linkCopyData(of: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try fm.createDirectory(atPath: (backup as NSString).deletingLastPathComponent, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let temp = backup + ".tmp"
        try? fm.removeItem(atPath: temp)
        do {
            guard fm.createFile(atPath: temp, contents: safe, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            if fm.fileExists(atPath: backup) {
                _ = try fm.replaceItemAt(URL(fileURLWithPath: backup), withItemAt: URL(fileURLWithPath: temp))
            } else {
                try fm.moveItem(atPath: temp, toPath: backup)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup)
        } catch {
            try? fm.removeItem(atPath: temp)
            throw error
        }
    }

    /// Takes the secret values out of every copy already in `link-backups/` (an earlier Keel copied linked files
    /// byte for byte). A copy without one, or one that is not JSON, is left as it is. Returns how many were
    /// rewritten. Run at launch; cheap (a handful of small files at most).
    @discardableResult
    public static func removeSecretsFromLinkCopies(supportDir: String) -> Int {
        let fm = FileManager.default
        let folder = linkCopiesFolder(supportDir: supportDir)
        var rewritten = 0
        for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(suffix) {
            let path = folder + "/" + name
            // A plain file only (UserFileGuard.read follows no pipe and reads at most 8 MB).
            guard UserFileGuard.facts(atPath: path)?.isPlainFile == true,
                  case .file(let data, _) = UserFileGuard.read(path) else { continue }
            let filtered = BackupFilters.apply(.jsonSecrets, to: data)
            guard filtered.note != nil, let safe = filtered.data else { continue }
            let temp = path + ".tmp"
            try? fm.removeItem(atPath: temp)
            guard fm.createFile(atPath: temp, contents: safe, attributes: [.posixPermissions: 0o600]) else { continue }
            do {
                _ = try fm.replaceItemAt(URL(fileURLWithPath: path), withItemAt: URL(fileURLWithPath: temp))
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
                rewritten += 1
            } catch {
                try? fm.removeItem(atPath: temp)
            }
        }
        return rewritten
    }
}
