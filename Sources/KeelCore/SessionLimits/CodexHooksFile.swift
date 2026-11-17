// CodexHooksFile.swift
// Layer: KeelCore / SessionLimits / services (file IO around the pure CodexHooksEditor).
// Adds or removes Keel's guard in <CODEX_HOME>/hooks.json. The rules, in one place:
//   - A folder that does not exist is never created or edited (the error says so).
//   - A missing hooks.json is created, with only Keel's entries. There is then no backup, which is how a
//     later removal knows Keel made the file: when nothing else is left in it, it deletes the file.
//   - An existing hooks.json is first copied to hooks.json.keel-backup (only if no backup exists yet,
//     so the first copy, the user's own file, is never overwritten), then Keel's entries are merged in.
//   - A file that is not JSON, or whose `hooks` has a shape Keel does not know, is left alone.
//   - Symlinks are resolved (a dotfiles setup keeps working), the write is atomic and the file's
//     permissions are kept (0600 for a new file).
// Codex only runs hooks the user trusted: after Keel adds the guard, the user runs `/hooks` in Codex once.
// Keel cannot tell whether that happened.
import Foundation

public final class CodexHooksFile {
    /// One edit of a user's config file at a time: Connect and the guard run on the action queue, the
    /// Tend migration on the work queue, and two read-modify-writes of one file would undo each other.
    private static let editLock = NSLock()

    private let paths: Paths
    private let guardFiles: GuardFiles
    private let fm = FileManager.default

    public init(paths: Paths = .standard) {
        self.paths = paths
        self.guardFiles = GuardFiles(paths: paths)
    }

    /// Where hooks.json really is (symlinks resolved).
    func hooksURL(codexHome: String) -> URL {
        URL(fileURLWithPath: codexHome + "/hooks.json").resolvingSymlinksInPath()
    }

    /// True when the folder's hooks.json runs Keel's guard on both events.
    public func hasGuard(codexHome: String) -> Bool {
        guard let doc = try? read(at: hooksURL(codexHome: codexHome)) else { return false }
        return CodexHooksEditor.hasGuard(doc)
    }

    /// Adds the guard to the folder's hooks.json (and installs the script). Does nothing, and writes
    /// nothing, when the file already has the guard at the current script path.
    /// - allowWait: "Pause agents when memory is tight" is on: the PreToolUse entry gets the long timeout the
    ///   script's wait needs (an entry with the short one is fixed in place). Codex then asks the user to trust
    ///   the changed hook again with `/hooks`.
    public func addGuard(codexHome: String, allowWait: Bool = false) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: codexHome, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(codexHome)
        }
        let url = hooksURL(codexHome: codexHome)
        let doc = try read(at: url)
        if let reason = CodexHooksEditor.unexpectedShape(doc) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        try guardFiles.installScript()
        try SubagentFiles.installScript(paths: paths)

        let updated = CodexHooksEditor.reconcilingSubagent(
            CodexHooksEditor.addGuard(doc: doc, binDir: paths.binDir, allowWait: allowWait), binDir: paths.binDir)
        if fm.fileExists(atPath: url.path), NSDictionary(dictionary: updated).isEqual(to: doc) { return }
        if fm.fileExists(atPath: url.path) {
            let backup = BackupFiles.path(forFile: url.path)
            if !BackupFiles.exists(forFile: url.path) {
                do {
                    try fm.copyItem(atPath: url.path, toPath: backup)
                    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup)
                } catch {
                    throw IntegrationError.writeFailed("could not save a backup of hooks.json first, so nothing was changed")
                }
            }
        }
        try write(updated, to: url)
    }

    /// Removes the guard again. Other hooks stay. A file Keel created (no backup) that holds nothing
    /// else is deleted. No file, or no guard in it: nothing happens.
    public func removeGuard(codexHome: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = hooksURL(codexHome: codexHome)
        guard fm.fileExists(atPath: url.path) else { return }
        let doc: [String: Any]
        do {
            doc = try read(at: url)
        } catch {
            // Not readable and no mention of the guard: nothing of Keel's to remove (see ClaudeIntegration).
            guard let data = fm.contents(atPath: url.path),
                  MigrationRules.mentionsGuard(String(decoding: data, as: UTF8.self)) else { return }
            throw error
        }
        let updated = CodexHooksEditor.reconcilingSubagent(CodexHooksEditor.removeGuard(doc: doc), binDir: paths.binDir)
        if NSDictionary(dictionary: updated).isEqual(to: doc) { return }
        if CodexHooksEditor.isEmpty(updated), !BackupFiles.exists(forFile: url.path) {
            try? fm.removeItem(at: url)
        } else {
            try write(updated, to: url)
        }
    }

    // MARK: - Answer permission prompts in Keel

    /// True when the folder's hooks.json has the current ask entry (this Keel's script path and timeout).
    public func hasAsk(codexHome: String) -> Bool {
        guard let doc = try? read(at: hooksURL(codexHome: codexHome)) else { return false }
        return AskHookEditor.hasCurrent(doc, binDir: paths.binDir, tool: AskAgent.codex.rawValue)
    }

    /// Adds the `PermissionRequest` entry to the folder's hooks.json (and installs `keel-ask.sh`). The rules are
    /// the guard's: a missing folder is never created, a missing file is created with only Keel's entry, an existing
    /// file is backed up once (hooks.json.keel-backup) before it changes, an unknown shape is left alone, nothing is
    /// written when the entry is already there. Codex runs the hook only after the user trusts it with `/hooks`.
    public func addAsk(codexHome: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: codexHome, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(codexHome)
        }
        let url = hooksURL(codexHome: codexHome)
        let doc = try read(at: url)
        if let reason = AskHookEditor.unexpectedShape(doc) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        try AskFolder.installScript(paths: paths)
        try SubagentFiles.installScript(paths: paths)

        let updated = CodexHooksEditor.reconcilingSubagent(
            AskHookEditor.add(doc: doc, binDir: paths.binDir, tool: AskAgent.codex.rawValue), binDir: paths.binDir)
        if fm.fileExists(atPath: url.path), NSDictionary(dictionary: updated).isEqual(to: doc) { return }
        if fm.fileExists(atPath: url.path) {
            let backup = BackupFiles.path(forFile: url.path)
            if !BackupFiles.exists(forFile: url.path) {
                do {
                    try fm.copyItem(atPath: url.path, toPath: backup)
                    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup)
                } catch {
                    throw IntegrationError.writeFailed("could not save a backup of hooks.json first, so nothing was changed")
                }
            }
        }
        try write(updated, to: url)
    }

    /// Removes the ask entry again. Other hooks stay. A file Keel created (no backup) that holds nothing else is
    /// deleted. No file, or no entry in it: nothing happens.
    public func removeAsk(codexHome: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = hooksURL(codexHome: codexHome)
        guard fm.fileExists(atPath: url.path) else { return }
        let doc: [String: Any]
        do {
            doc = try read(at: url)
        } catch {
            guard let data = fm.contents(atPath: url.path),
                  String(decoding: data, as: UTF8.self).contains("keel-ask") else { return }
            throw error
        }
        let updated = CodexHooksEditor.reconcilingSubagent(AskHookEditor.remove(doc: doc), binDir: paths.binDir)
        if NSDictionary(dictionary: updated).isEqual(to: doc) { return }
        if CodexHooksEditor.isEmpty(updated), !BackupFiles.exists(forFile: url.path) {
            try? fm.removeItem(at: url)
        } else {
            try write(updated, to: url)
        }
    }

    // MARK: - Subagent entries ("Tell me when a subagent may be stuck")

    /// True when the folder's hooks.json has Keel's two subagent entries (SubagentStart, SubagentStop) for this Keel.
    public func hasSubagent(codexHome: String) -> Bool {
        guard let doc = try? read(at: hooksURL(codexHome: codexHome)) else { return false }
        return SubagentHookEditor.hasCurrent(doc, binDir: paths.binDir, tool: "codex")
    }

    /// Brings the folder's subagent entries in step with Keel's other entries (the launch refresh, for a file Keel
    /// already manages from before this feature): added when the file has Keel's guard or ask entry, taken out when it
    /// has neither. A folder or file that is not there, or that Keel does not manage, is never created or changed. No
    /// new backup is made (like `ClaudeIntegration.refreshHooks`): the file already has Keel's entries, so an existing
    /// backup still means "before Keel", and a file without one is a file Keel made, which must stay deletable when
    /// the guard and the ask entry go. Returns true when the file changed. Codex runs the new hooks only after the
    /// user trusts them with `/hooks`; Keel cannot see whether that happened.
    @discardableResult
    public func syncSubagent(codexHome: String) throws -> Bool {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = hooksURL(codexHome: codexHome)
        guard fm.fileExists(atPath: url.path) else { return false }
        let doc = try read(at: url)
        let updated = CodexHooksEditor.reconcilingSubagent(doc, binDir: paths.binDir)
        if NSDictionary(dictionary: updated).isEqual(to: doc) { return false }
        if SubagentHookEditor.hasAny(updated) { try SubagentFiles.installScript(paths: paths) }
        if CodexHooksEditor.isEmpty(updated), !BackupFiles.exists(forFile: url.path) {
            try? fm.removeItem(at: url)
        } else {
            try write(updated, to: url)
        }
        return true
    }

    // MARK: - From Tend (before v0.9.0)

    /// True when the folder's hooks.json still runs tend-guard.sh.
    public func usesLegacyScripts(codexHome: String) -> Bool {
        let url = hooksURL(codexHome: codexHome)
        guard let data = fm.contents(atPath: url.path),
              MigrationRules.mentionsLegacyScript(String(decoding: data, as: UTF8.self)) else { return false }
        guard let doc = try? read(at: url) else { return true }
        return CodexHooksEditor.hasLegacyEntries(doc)
    }

    /// Rewrites the guard entries that run tend-guard.sh to run keel-guard.sh, and installs the script.
    /// Returns true when the file changed. No new backup (the existing one, under either name, still
    /// means "the file before Keel"); a file that is not JSON is left alone and the error is thrown.
    /// Codex runs only hooks the user trusted, and the command is new: the user runs `/hooks` in Codex
    /// once to trust it again. Keel cannot see whether that happened.
    @discardableResult
    public func migrateLegacy(codexHome: String) throws -> Bool {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = hooksURL(codexHome: codexHome)
        guard let data = fm.contents(atPath: url.path),
              MigrationRules.mentionsLegacyScript(String(decoding: data, as: UTF8.self)) else { return false }
        let doc = try read(at: url)
        guard CodexHooksEditor.hasLegacyEntries(doc) else { return false }
        let updated = CodexHooksEditor.migrateLegacy(doc: doc, binDir: paths.binDir)
        if NSDictionary(dictionary: updated).isEqual(to: doc) { return false }
        try guardFiles.installScript()
        try write(updated, to: url)
        return true
    }

    // MARK: - hooks.json IO

    private func read(at url: URL) throws -> [String: Any] {
        guard fm.fileExists(atPath: url.path) else { return [:] }
        guard let data = fm.contents(atPath: url.path) else { throw IntegrationError.unparsable(url.path) }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else {
            throw IntegrationError.unparsable(url.path)
        }
        return dict
    }

    private func write(_ doc: [String: Any], to url: URL) throws {
        do {
            let existing = (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber
            let data = try JSONSerialization.data(withJSONObject: doc,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: existing?.intValue ?? 0o600], ofItemAtPath: url.path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }
}
