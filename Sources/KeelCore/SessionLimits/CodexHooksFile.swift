// CodexHooksFile.swift
// Layer: KeelCore / SessionLimits / services (file IO around the pure CodexHooksEditor).
// Adds or removes Keel's guard in <CODEX_HOME>/hooks.json. The rules, in one place:
//   - A folder that does not exist is never created or edited (the error says so).
//   - A missing hooks.json is created, with only Keel's entries. Keel records that it made the file in its own
//     `codex-hooks-origins.json` (support folder), which is how a later removal knows: when nothing else is left in
//     a file Keel made, it deletes the file. A file Keel has no record of (from before that record) falls back to
//     the old sign: no backup means Keel made it.
//   - An existing hooks.json is first copied to hooks.json.keel-backup (only if no backup exists yet,
//     so the first copy, the user's own file, is never overwritten), then Keel's entries are merged in. When the
//     file is reached through a link (dotfiles), that copy goes to Keel's own folder instead (link-backups/), with
//     every secret value replaced (Keel's folder never holds a raw key; the copy next to a file stays exact).
//   - Only Keel's entries change: the rest of the file keeps its key order, spacing and final newline byte for byte
//     (UserFileJSON), and a result that is exactly the file before Keel is written as the backup's bytes.
//   - A file Keel made is deleted when nothing is left in it, unless it is reached through a link (the link would
//     point at nothing, and the file may be in a dotfiles repository): that one is written as `{}`.
//   - Every group keeps its position (`CodexHooksEditor.keepingPositions`): Codex keys hook trust by position.
//   - A file that is not JSON, or whose `hooks` has a shape Keel does not know, is left alone. So is a file that is
//     read-only, locked or hard-linked, a pipe, over 8 MB, or a link to a file that is gone (UserFileGuard).
//   - Symlinks are resolved (a dotfiles setup keeps working), the write is atomic and the file's
//     permissions are kept (0600 for a new file). Every edit holds Keel's lock file and is redone from a fresh
//     read when the file changed between Keel's read and its write.
// Codex only runs hooks the user trusted: after Keel adds the guard, the user runs `/hooks` in Codex once.
// Keel cannot tell whether that happened.
import Foundation

public final class CodexHooksFile {
    /// One edit of a user's config file at a time inside this process: Connect and the guard run on the action
    /// queue, the Tend migration on the work queue, and two read-modify-writes of one file would undo each other.
    /// Across processes, `FileLock` (see `editing`).
    private static let editLock = NSLock()

    private let paths: Paths
    private let guardFiles: GuardFiles
    private let fm = FileManager.default

    /// Takes a snapshot backup in Keel's Backups folder (BackupService) before Keel changes a Codex folder's
    /// hooks.json: the folder and why. Set once by the app at launch, before the first edit; nil in tests and before
    /// that (then no snapshot is taken). When it throws, the edit stops before anything is written and `BackupError`
    /// ("Couldn't back up first: ...") is thrown. The same hook as `ClaudeIntegration.backupBeforeChange`; the
    /// `.keel-backup` copy is made as before.
    public var backupBeforeChange: ((_ codexHome: String, _ reason: BackupReason) throws -> Void)?

    public init(paths: Paths = .standard) {
        self.paths = paths
        self.guardFiles = GuardFiles(paths: paths)
    }

    /// Runs `backupBeforeChange` (the reason is made from the folder as the screen shows it). Called after the
    /// "nothing to change" checks of each edit, right before the write.
    private func backUpFirst(_ codexHome: String) throws {
        guard let backup = backupBeforeChange else { return }
        do {
            try backup(codexHome, .beforeUpdatingHooks(folder: BackupRules.displayPath(codexHome, home: paths.home)))
        } catch let error as BackupError {
            throw error
        } catch {
            throw BackupError.failed(error.localizedDescription)
        }
    }

    /// Where hooks.json really is (symlinks resolved).
    func hooksURL(codexHome: String) -> URL {
        URL(fileURLWithPath: codexHome + "/hooks.json").resolvingSymlinksInPath()
    }

    /// This process's lock, Keel's lock file, and the edit redone when the file changed under it (UserFileGuard).
    private func editing<T>(_ attempt: () throws -> T) throws -> T {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        return try UserFileEdit.run(lockPath: FileLock.path(supportDir: paths.supportDir), attempt)
    }

    /// True when the folder's hooks.json runs Keel's guard on both events.
    public func hasGuard(codexHome: String) -> Bool {
        guard let doc = try? read(at: hooksURL(codexHome: codexHome)).doc else { return false }
        return CodexHooksEditor.hasGuard(doc)
    }

    /// Adds the guard to the folder's hooks.json (and installs the script). Does nothing, and writes
    /// nothing, when the file already has the guard at the current script path.
    /// - allowWait: "Pause agents when memory is tight" is on: the PreToolUse entry gets the long timeout the
    ///   script's wait needs (an entry with the short one is fixed in place). Codex then asks the user to trust
    ///   the changed hook again with `/hooks`.
    public func addGuard(codexHome: String, allowWait: Bool = false) throws {
        try editing {
            try add(codexHome: codexHome, shapeProblem: { CodexHooksEditor.unexpectedShape($0) },
                    install: { try self.guardFiles.installScript() },
                    change: { CodexHooksEditor.addGuard(doc: $0, binDir: self.paths.binDir, allowWait: allowWait) })
        }
    }

    /// Removes the guard again. Other hooks stay. A file Keel created that holds nothing
    /// else is deleted. No file, or no guard in it: nothing happens.
    public func removeGuard(codexHome: String) throws {
        guard fm.fileExists(atPath: hooksURL(codexHome: codexHome).path) else { return }
        try editing {
            try remove(codexHome: codexHome, mentions: { MigrationRules.mentionsGuard($0) },
                       change: { CodexHooksEditor.removeGuard(doc: $0) })
        }
    }

    // MARK: - Answer permission prompts in Keel

    /// True when the folder's hooks.json has the current ask entry (this Keel's script path and timeout).
    public func hasAsk(codexHome: String) -> Bool {
        guard let doc = try? read(at: hooksURL(codexHome: codexHome)).doc else { return false }
        return AskHookEditor.hasCurrent(doc, binDir: paths.binDir, tool: AskAgent.codex.rawValue)
    }

    /// Adds the `PermissionRequest` entry to the folder's hooks.json (and installs `keel-ask.sh`). The rules are
    /// the guard's: a missing folder is never created, a missing file is created with only Keel's entry, an existing
    /// file is backed up once (hooks.json.keel-backup) before it changes, an unknown shape is left alone, nothing is
    /// written when the entry is already there. Codex runs the hook only after the user trusts it with `/hooks`.
    public func addAsk(codexHome: String) throws {
        try editing {
            try add(codexHome: codexHome, shapeProblem: { AskHookEditor.unexpectedShape($0) },
                    install: { try AskFolder.installScript(paths: self.paths) },
                    change: { AskHookEditor.add(doc: $0, binDir: self.paths.binDir, tool: AskAgent.codex.rawValue) })
        }
    }

    /// Removes the ask entry again. Other hooks stay. A file Keel created that holds nothing else is
    /// deleted. No file, or no entry in it: nothing happens.
    public func removeAsk(codexHome: String) throws {
        guard fm.fileExists(atPath: hooksURL(codexHome: codexHome).path) else { return }
        try editing {
            try remove(codexHome: codexHome, mentions: { $0.contains("keel-ask") },
                       change: { AskHookEditor.remove(doc: $0) })
        }
    }

    // MARK: - The two edits

    /// The guard's and the ask entry's add: checks, scripts, backup, then the write (positions kept).
    private func add(codexHome: String, shapeProblem: ([String: Any]) -> String?, install: () throws -> Void,
                     change: ([String: Any]) -> [String: Any]) throws {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: codexHome, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(codexHome)
        }
        // A hooks.json that is a link to a file that is gone: refused, never replaced by a plain file.
        try UserFileGuard.checkNotDanglingLink(codexHome + "/hooks.json")
        let url = hooksURL(codexHome: codexHome)
        let (doc, stamp) = try read(at: url)
        if let reason = shapeProblem(doc) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        try UserFileGuard.checkWritable(url.path)
        try install()
        try SubagentFiles.installScript(paths: paths)

        let updated = CodexHooksEditor.keepingPositions(
            before: doc, after: CodexHooksEditor.reconcilingSubagent(change(doc), binDir: paths.binDir))
        if stamp != nil, NSDictionary(dictionary: updated).isEqual(to: doc) { return }
        try backUpFirst(codexHome)
        if stamp != nil, !backupExists(for: url) {
            try saveBackup(of: url, codexHome: codexHome)
        }
        try write(updated, to: url, expecting: stamp)
    }

    /// The guard's and the ask entry's removal. A file Keel cannot read is only Keel's business when its text
    /// `mentions` the entry; otherwise there is nothing to remove (see ClaudeIntegration).
    private func remove(codexHome: String, mentions: (String) -> Bool,
                        change: ([String: Any]) -> [String: Any]) throws {
        let url = hooksURL(codexHome: codexHome)
        let loaded: (doc: [String: Any], stamp: FileStamp?)
        do {
            loaded = try read(at: url)
        } catch {
            guard case .file(let data, _) = UserFileGuard.read(url.path),
                  mentions(String(decoding: data, as: UTF8.self)) else { return }
            throw error
        }
        let (doc, stamp) = loaded
        guard stamp != nil else { return }
        let removed = CodexHooksEditor.keepingPositions(
            before: doc, after: CodexHooksEditor.reconcilingSubagent(change(doc), binDir: paths.binDir))
        if NSDictionary(dictionary: removed).isEqual(to: doc) { return }
        // Only now, when Keel took something out, are the empty table and lists the file had before Keel put back:
        // an edit with nothing to remove never adds back one the person deleted since.
        let updated = ClaudeSettingsEditor.keepingEmptyHooks(removed, original: beforeKeel(url))
        if NSDictionary(dictionary: updated).isEqual(to: doc) { return }
        try UserFileGuard.checkWritable(url.path)
        try backUpFirst(codexHome)
        try writeOrDelete(updated, to: url, codexHome: codexHome, expecting: stamp)
    }

    // MARK: - Subagent entries ("Tell me when a subagent may be stuck")

    /// True when the folder's hooks.json has Keel's two subagent entries (SubagentStart, SubagentStop) for this Keel.
    public func hasSubagent(codexHome: String) -> Bool {
        guard let doc = try? read(at: hooksURL(codexHome: codexHome)).doc else { return false }
        return SubagentHookEditor.hasCurrent(doc, binDir: paths.binDir, tool: "codex")
    }

    /// Brings the folder's subagent entries in step with Keel's other entries (the launch refresh, for a file Keel
    /// already manages from before this feature): added when the file has Keel's guard or ask entry, taken out when it
    /// has neither. A folder or file that is not there, or that Keel does not manage, is never created or changed. No
    /// new backup is made (like `ClaudeIntegration.refreshHooks`): the file already has Keel's entries, so an existing
    /// backup still means "before Keel", and a file Keel made must stay deletable when the guard and the ask entry go.
    /// Returns true when the file changed. Codex runs the new hooks only after the user trusts them with `/hooks`; Keel
    /// cannot see whether that happened.
    @discardableResult
    public func syncSubagent(codexHome: String) throws -> Bool {
        guard fm.fileExists(atPath: hooksURL(codexHome: codexHome).path) else { return false }
        return try editing { () throws -> Bool in
            let url = hooksURL(codexHome: codexHome)
            let (doc, stamp) = try read(at: url)
            guard stamp != nil else { return false }
            let updated = CodexHooksEditor.keepingPositions(
                before: doc, after: CodexHooksEditor.reconcilingSubagent(doc, binDir: paths.binDir))
            if NSDictionary(dictionary: updated).isEqual(to: doc) { return false }
            try UserFileGuard.checkWritable(url.path)
            try backUpFirst(codexHome)
            if SubagentHookEditor.hasAny(updated) { try SubagentFiles.installScript(paths: paths) }
            try writeOrDelete(updated, to: url, codexHome: codexHome, expecting: stamp)
            return true
        }
    }

    // MARK: - From Tend (before v0.9.0)

    /// True when the folder's hooks.json still runs tend-guard.sh.
    public func usesLegacyScripts(codexHome: String) -> Bool {
        let url = hooksURL(codexHome: codexHome)
        guard case .file(let data, _) = UserFileGuard.read(url.path),
              MigrationRules.mentionsLegacyScript(String(decoding: data, as: UTF8.self)) else { return false }
        guard let doc = try? read(at: url).doc else { return true }
        return CodexHooksEditor.hasLegacyEntries(doc)
    }

    /// Rewrites the guard entries that run tend-guard.sh to run keel-guard.sh, and installs the script.
    /// Returns true when the file changed. No new backup (the existing one, under either name, still
    /// means "the file before Keel"); a file that is not JSON is left alone and the error is thrown.
    /// Codex runs only hooks the user trusted, and the command is new: the user runs `/hooks` in Codex
    /// once to trust it again. Keel cannot see whether that happened.
    @discardableResult
    public func migrateLegacy(codexHome: String) throws -> Bool {
        // Nothing old in the file: no lock, and nothing is created.
        guard usesLegacyScripts(codexHome: codexHome) else { return false }
        return try editing { () throws -> Bool in
            let url = hooksURL(codexHome: codexHome)
            let (doc, stamp) = try read(at: url)
            guard stamp != nil, CodexHooksEditor.hasLegacyEntries(doc) else { return false }
            let updated = CodexHooksEditor.keepingPositions(
                before: doc, after: CodexHooksEditor.migrateLegacy(doc: doc, binDir: paths.binDir))
            if NSDictionary(dictionary: updated).isEqual(to: doc) { return false }
            try UserFileGuard.checkWritable(url.path)
            try backUpFirst(codexHome)
            try guardFiles.installScript()
            try write(updated, to: url, expecting: stamp)
            return true
        }
    }

    // MARK: - Who made the file

    /// Keel's record of the hooks.json files it has edited: the real path, and whether Keel created the file (true)
    /// or it was there before Keel's first change (false). Keel's own file, 0600.
    private var originsFile: String { paths.supportDir + "/codex-hooks-origins.json" }

    private func loadOrigins() -> [String: Bool] {
        guard case .file(let data, _) = UserFileGuard.read(originsFile),
              let object = try? JSONSerialization.jsonObject(with: data),
              let origins = object as? [String: Bool] else { return [:] }
        return origins
    }

    private func saveOrigins(_ origins: [String: Bool]) {
        guard let data = try? JSONSerialization.data(withJSONObject: origins, options: [.sortedKeys]) else { return }
        try? FileManager.default.createDirectory(atPath: paths.supportDir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try? data.write(to: URL(fileURLWithPath: originsFile), options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: originsFile)
    }

    /// True when Keel created this hooks.json. From Keel's record; for a file it has no record of (an older Keel
    /// made the change), the old sign: Keel made a backup of every file that was there before its first change.
    func madeByKeel(_ url: URL) -> Bool {
        if let known = loadOrigins()[url.path] { return known }
        return !backupExists(for: url)
    }

    /// Notes, before a write, whether Keel is creating the file (`existed` false) or changing one that was there.
    /// A file already on record keeps its first answer, unless it is created again (the user deleted it).
    private func recordOrigin(of url: URL, existed: Bool) {
        var origins = loadOrigins()
        if !existed {
            origins[url.path] = true
        } else if origins[url.path] == nil {
            origins[url.path] = !backupExists(for: url)   // an older Keel's file: the old sign
        } else {
            return
        }
        saveOrigins(origins)
    }

    private func forgetOrigin(of url: URL) {
        var origins = loadOrigins()
        guard origins.removeValue(forKey: url.path) != nil else { return }
        saveOrigins(origins)
    }

    // MARK: - Backups

    /// Every place a backup of this hooks.json may be: Keel's own folder (a linked file), and next to the real file
    /// under both names (every other file, and where earlier versions put every backup).
    func backupCandidates(for url: URL) -> [String] {
        [UserFileGuard.linkBackupPath(supportDir: paths.supportDir, realFile: url.path)]
            + BackupFiles.allPaths(forFile: url.path)
    }

    private func backupExists(for url: URL) -> Bool {
        backupCandidates(for: url).contains { fm.fileExists(atPath: $0) }
    }

    /// The first copy of the user's file: next to it, exactly as it is, or in Keel's own folder when it is reached
    /// through a link (never inside a dotfiles repository), with every secret value replaced
    /// (`BackupFiles.saveLinkCopy`). Throws, and the caller changes nothing, when it cannot be made.
    private func saveBackup(of url: URL, codexHome: String) throws {
        if UserFileGuard.isReachedThroughLink(folder: codexHome, fileName: "hooks.json") {
            do {
                try BackupFiles.saveLinkCopy(of: url.path,
                                             to: UserFileGuard.linkBackupPath(supportDir: paths.supportDir, realFile: url.path))
            } catch {
                throw IntegrationError.writeFailed("could not save a backup of hooks.json first, so nothing was changed")
            }
            return
        }
        let backup = BackupFiles.path(forFile: url.path)
        // Copied beside it first and then moved into place, so an interrupted copy never leaves a half backup behind
        // (a backup that is there also means "Keel did not make this file", see `madeByKeel`).
        let temp = backup + ".tmp"
        try? fm.removeItem(atPath: temp)
        do {
            try fm.copyItem(atPath: url.path, toPath: temp)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp)
            try fm.moveItem(atPath: temp, toPath: backup)
        } catch {
            try? fm.removeItem(atPath: temp)
            throw IntegrationError.writeFailed("could not save a backup of hooks.json first, so nothing was changed")
        }
    }

    /// The file as it was before Keel, from its first backup that reads as a JSON object; nil when there is none.
    private func beforeKeel(_ url: URL) -> [String: Any]? {
        for path in backupCandidates(for: url) {
            guard case .file(let data, _) = UserFileGuard.read(path),
                  let saved = UserFileJSON.object(in: data) else { continue }
            return saved
        }
        return nil
    }

    /// The bytes of a backup of this hooks.json that holds exactly `doc` (the file as it was before Keel); nil when
    /// none does.
    private func exactBackup(of doc: [String: Any], for url: URL) -> Data? {
        for path in backupCandidates(for: url) {
            guard case .file(let data, _) = UserFileGuard.read(path),
                  let saved = UserFileJSON.object(in: data),
                  UserFileJSON.same(doc, saved) else { continue }
            return data
        }
        return nil
    }

    // MARK: - hooks.json IO

    /// The document and the stamp of what was read (nil: no file). A pipe, a file over 8 MB or a link to a file
    /// that is gone is refused (UserFileGuard); text that is not a JSON object throws `unparsable`.
    private func read(at url: URL) throws -> (doc: [String: Any], stamp: FileStamp?) {
        let read = try UserFileGuard.readData(url.path)
        guard let data = read.data else { return ([:], nil) }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return ([:], read.stamp) }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else {
            throw IntegrationError.unparsable(url.path)
        }
        return (dict, read.stamp)
    }

    /// Writes `doc`, or deletes the file when nothing is left in it and Keel made it. A file reached through a link
    /// is never deleted (it is written as `{}`): the link would point at nothing.
    private func writeOrDelete(_ doc: [String: Any], to url: URL, codexHome: String, expecting stamp: FileStamp?) throws {
        if CodexHooksEditor.isEmpty(doc), madeByKeel(url),
           !UserFileGuard.isReachedThroughLink(folder: codexHome, fileName: "hooks.json") {
            try UserFileGuard.checkUnchanged(url.path, since: stamp)
            try? fm.removeItem(at: url)
            if !fm.fileExists(atPath: url.path) { forgetOrigin(of: url) }
        } else {
            try write(doc, to: url, expecting: stamp)
        }
    }

    /// The atomic write, refused for a read-only, locked or hard-linked file and redone from a fresh read when the
    /// file is no longer what was read (`stamp`, nil: there was no file). Records whether Keel made the file first.
    /// The file keeps its own layout (UserFileJSON); a result that is exactly the file before Keel is written as the
    /// backup's bytes.
    private func write(_ doc: [String: Any], to url: URL, expecting stamp: FileStamp?) throws {
        try UserFileGuard.checkWritable(url.path)
        let current = try UserFileGuard.dataIfUnchanged(url.path, since: stamp)
        guard JSONSerialization.isValidJSONObject(doc) else {
            throw IntegrationError.writeFailed("the new hooks are not valid JSON")
        }
        recordOrigin(of: url, existed: stamp != nil)
        do {
            let existing = (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber
            let data = exactBackup(of: doc, for: url) ?? UserFileJSON.data(for: doc, like: current)
            try data.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: existing?.intValue ?? 0o600], ofItemAtPath: url.path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }
}
