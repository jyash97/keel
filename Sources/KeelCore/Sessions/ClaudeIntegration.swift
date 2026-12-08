// ClaudeIntegration.swift
// Layer: KeelCore / Sessions / services (file IO around the pure ClaudeSettingsEditor).
// Connects / disconnects a Claude Code profile (edits its settings.json, with a backup) and reads
// the small status and event files that Keel's scripts write. Never reads transcripts.
// Every write changes Keel's own entries only and keeps the rest of settings.json as the person wrote it, byte for
// byte (key order, spacing, final newline: UserFileJSON). A result that is the file as it was before Keel (every
// entry of Keel's taken out again) is written as the exact bytes of the backup made before Connect.
import Foundation
import Darwin

public enum IntegrationError: LocalizedError {
    case profileMissing(String)
    case unparsable(String)
    case writeFailed(String)
    /// settings.json is valid JSON, but `hooks` or `statusLine` has a shape Keel does not know.
    case unexpectedShape(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .profileMissing(let dir):
            return "The folder \(dir) does not exist."
        case .unparsable(let path):
            return "Keel could not read \(path) as JSON, so it changed nothing. Fix or remove the file and try again."
        case .writeFailed(let message):
            return "Keel could not save the change: \(message)"
        case .unexpectedShape(let path, let reason):
            return "Keel did not recognise the hooks in \(path) (\(reason)), so it changed nothing. Fix the file and try again."
        }
    }
}

/// What the scripts have written so far.
public struct ClaudeFileState {
    public var statuses: [StatusSnapshot]
    public var events: [SessionEvent]

    public init(statuses: [StatusSnapshot], events: [SessionEvent]) {
        self.statuses = statuses
        self.events = events
    }
}

public final class ClaudeIntegration {
    /// One edit of a user's config file at a time inside this process: Connect and the guard run on the action
    /// queue, the Tend migration on the work queue, and two read-modify-writes of one file would undo each other.
    /// Across processes (a second copy of Keel) `FileLock` does the same, and every write first checks that the
    /// file is still what Keel read (Claude Code writes settings.json too); see `editing`.
    private static let editLock = NSLock()

    private let paths: Paths
    private let fm = FileManager.default

    /// Takes a snapshot backup in Keel's Backups folder (BackupService) before Keel changes a profile's
    /// settings.json: the profile folder and why. Set once by the app at launch, before the first edit; nil in tests
    /// and before that (then no snapshot is taken). When it throws, the edit stops before anything is written and
    /// `BackupError` ("Couldn't back up first: ...") is thrown, so a change never runs silently without a backup.
    /// The `.keel-backup` copy next to the file is made as before.
    public var backupBeforeChange: ((_ profileDir: String, _ reason: BackupReason) throws -> Void)?

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// Runs `backupBeforeChange` for `reason` (made from the folder as the screen shows it).
    private func backUpFirst(_ profileDir: String, _ reason: (String) -> BackupReason) throws {
        guard let backup = backupBeforeChange else { return }
        do {
            try backup(profileDir, reason(BackupRules.displayPath(profileDir, home: paths.home)))
        } catch let error as BackupError {
            throw error
        } catch {
            throw BackupError.failed(error.localizedDescription)
        }
    }

    /// The frame of every edit of a settings.json: this process's lock, then Keel's lock file (another copy of Keel
    /// waits for it, a few seconds at most), then `attempt`, which is run again from a fresh read (up to three
    /// times) when the file changed between its read and its write. See UserFileGuard.
    private func editing<T>(_ attempt: () throws -> T) throws -> T {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        return try UserFileEdit.run(lockPath: FileLock.path(supportDir: paths.supportDir), attempt)
    }

    // MARK: - Connect / disconnect

    /// Where settings.json really is: symlinks are resolved so dotfile setups keep working
    /// (we edit the target file and never replace the link).
    func settingsURL(profileDir: String) -> URL {
        URL(fileURLWithPath: profileDir + "/settings.json").resolvingSymlinksInPath()
    }

    /// True when the profile's settings.json points at Keel's status line.
    public func isConnected(profileDir: String) -> Bool {
        guard let settings = try? readSettings(at: settingsURL(profileDir: profileDir)) else { return false }
        return ClaudeSettingsEditor.isConnected(settings)
    }

    /// - skipBackup: the person saw "Couldn't back up first" and chose to go on without a snapshot.
    public func connect(profileDir: String, skipBackup: Bool = false) throws {
        try editing { try connectOnce(profileDir: profileDir, skipBackup: skipBackup) }
    }

    private func connectOnce(profileDir: String, skipBackup: Bool) throws {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: profileDir, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(profileDir)
        }
        // A settings.json that is a link to a file that is gone: refused, never replaced by a plain file.
        try UserFileGuard.checkNotDanglingLink(profileDir + "/settings.json")
        let url = settingsURL(profileDir: profileDir)
        let (settings, stamp) = try load(url)   // throws if the file is not valid JSON, or not one Keel may read
        // Hooks or a status line of a shape Keel does not know would be replaced by Keel's own and
        // the user's would be lost: stop before anything is written.
        if let reason = ClaudeSettingsEditor.unexpectedShape(settings) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        // A read-only, locked or hard-linked file: stop before anything (backup, saved status line) is written.
        try UserFileGuard.checkWritable(url.path)

        // Keel's hooks, and the subagent entries next to them ("Tell me when a subagent may be stuck").
        let updated = SubagentHookEditor.add(doc: ClaudeSettingsEditor.connect(settings: settings, binDir: paths.binDir),
                                             binDir: paths.binDir, tool: AskAgent.claude.rawValue)
        // Already connected with identical content: the file is left untouched (and no backup is needed).
        let unchanged = stamp != nil && NSDictionary(dictionary: updated).isEqual(to: settings)
        if !unchanged && !skipBackup {
            let connected = ClaudeSettingsEditor.isConnected(settings)
            try backUpFirst(profileDir) { connected ? .beforeUpdatingHooks(folder: $0) : .beforeConnecting(folder: $0) }
        }

        try paths.ensureSupportDirs()
        try writeScripts()

        // Back up the file as it is just before Keel changes it. Every Connect on a profile that
        // is not connected yet refreshes the backup, so it always means "before the last Connect"
        // and never an old copy from months ago. An already connected profile keeps its backup.
        if stamp != nil, !ClaudeSettingsEditor.isConnected(settings) {
            try saveBackup(of: url, profileDir: profileDir)
        }

        // Remember the user's own status line so Keel can keep running it and restore it later.
        try saveOriginalStatusLine(from: settings, profileDir: profileDir)

        if unchanged { return }
        try writeSettings(updated, to: url, expecting: stamp)
    }

    /// - skipBackup: the person saw "Couldn't back up first" and chose to go on without a snapshot.
    public func disconnect(profileDir: String, skipBackup: Bool = false) throws {
        let url = settingsURL(profileDir: profileDir)
        // No settings.json (and no link to one that is gone): nothing to undo, and do not create one. The saved
        // status line stays: it is the user's, and the next Connect replaces or forgets it.
        if UserFileGuard.facts(atPath: url.path) == nil { return }
        try editing { try disconnectOnce(profileDir: profileDir, skipBackup: skipBackup) }
    }

    private func disconnectOnce(profileDir: String, skipBackup: Bool) throws {
        let url = settingsURL(profileDir: profileDir)
        let keys = savedStatusLineKeys(profileDir: profileDir)
        // A link to a file that is gone, a pipe or a huge file is refused here, and nothing is forgotten.
        let (settings, stamp) = try load(url)
        guard stamp != nil else { return }

        // The user's own status line: Keel's saved copy, or else the one in the backup made before Connect. Never
        // "no status line" just because Keel's copy is missing (two profiles that are one folder, Keel's folder
        // wiped, a folder spelled another way).
        let connected = ClaudeSettingsEditor.isConnected(settings)
        let original = connected ? savedStatusLine(keys: keys, settingsURL: url) : nil
        let updated = keepingEmptyHooksIfChanged(
            ClaudeSettingsEditor.disconnect(settings: settings, originalStatusLineObject: original),
            from: settings, url: url)
        if !NSDictionary(dictionary: updated).isEqual(to: settings) {
            // A read-only, locked or hard-linked file: stop before a snapshot is made of it.
            try UserFileGuard.checkWritable(url.path)
            if !skipBackup { try backUpFirst(profileDir) { .beforeDisconnecting(folder: $0) } }
            try writeOrRemove(updated, to: url, profileDir: profileDir, expecting: stamp)
        }
        // Only now is the saved copy done with: the line is back in the file, or the file no longer runs Keel's
        // status line (then the copy is out of date). A failed write above throws first and keeps it.
        for key in keys { forgetSavedStatusLine(key: key) }
    }

    /// Brings a Connected profile's hook entries up to date after an app update, without a new Connect: adds
    /// the entries a newer Keel listens to (the `PreToolUse` entry for Claude's questions, the subagent entries
    /// of `SubagentHookEditor`). Rules, as for the
    /// Tend migration: only a profile that is Connected and whose `keel-hook.sh` is installed; Keel's own
    /// missing groups only; no new `.keel-backup` (the existing one still means "before Keel"; a snapshot goes to the
    /// Backups folder first, through `backupBeforeChange`); a file Keel cannot
    /// read, or whose hooks have a shape it does not know, is left alone. Returns true when the file changed.
    @discardableResult
    public func refreshHooks(profileDir: String) throws -> Bool {
        guard fm.fileExists(atPath: paths.binDir + "/" + KeelScripts.hookName) else { return false }
        guard fm.fileExists(atPath: settingsURL(profileDir: profileDir).path) else { return false }
        return try editing { try refreshHooksOnce(profileDir: profileDir) }
    }

    private func refreshHooksOnce(profileDir: String) throws -> Bool {
        let url = settingsURL(profileDir: profileDir)
        let (settings, stamp) = try load(url)
        guard stamp != nil else { return false }
        var updated = ClaudeSettingsEditor.addingMissingHooks(settings: settings, binDir: paths.binDir)
        // The subagent entries: only for a Connected profile whose hooks have a shape Keel knows.
        if ClaudeSettingsEditor.isConnected(updated), ClaudeSettingsEditor.unexpectedShape(updated) == nil {
            updated = SubagentHookEditor.add(doc: updated, binDir: paths.binDir, tool: AskAgent.claude.rawValue)
        }
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return false }
        try UserFileGuard.checkWritable(url.path)
        try backUpFirst(profileDir) { .beforeUpdatingHooks(folder: $0) }
        // The entries run this script: it has to be there before they are.
        try SubagentFiles.installScript(paths: paths)
        try writeSettings(updated, to: url, expecting: stamp)
        return true
    }

    // MARK: - Backups next to the file

    /// True when settings.json is reached through a link: the file itself, or the profile folder, is one (a dotfiles
    /// setup such as `~/.claude -> ~/dotfiles/claude`). Its `.keel-backup` then goes to Keel's own folder, never into
    /// the dotfiles repository the link leads to, where it could be committed with the keys in `env`.
    func isReachedThroughLink(profileDir: String) -> Bool {
        UserFileGuard.isReachedThroughLink(folder: profileDir, fileName: "settings.json")
    }

    /// Where the backup of a linked settings.json goes: `<support>/link-backups/<real path as a key>.keel-backup`.
    func linkBackupPath(for url: URL) -> String {
        UserFileGuard.linkBackupPath(supportDir: paths.supportDir, realFile: url.path)
    }

    /// Every place a backup of this settings.json may be: Keel's own folder (a linked file, since this version), and
    /// next to the real file under both names (every other file, and where earlier versions put every backup).
    func backupCandidates(for url: URL) -> [String] {
        [linkBackupPath(for: url)] + BackupFiles.allPaths(forFile: url.path)
    }

    /// True when Keel backed this file up before (so Keel did not create it).
    private func backupExists(for url: URL) -> Bool {
        backupCandidates(for: url).contains { fm.fileExists(atPath: $0) }
    }

    /// Copies settings.json to its `.keel-backup` (owner-only): next to the file, exactly as it is, or in Keel's own
    /// folder when the file is reached through a link (`isReachedThroughLink`), with every secret value replaced
    /// (`BackupFiles.saveLinkCopy`: Keel's folder never holds a raw key). The new copy is made beside the old backup
    /// first and then swapped in, so the old backup is never deleted before a new one exists. If no backup can be
    /// made this throws and the caller changes nothing.
    private func saveBackup(of url: URL, profileDir: String) throws {
        if isReachedThroughLink(profileDir: profileDir) {
            do {
                try BackupFiles.saveLinkCopy(of: url.path, to: linkBackupPath(for: url))
            } catch {
                throw IntegrationError.writeFailed("could not save a backup of settings.json first, so nothing was changed")
            }
            return
        }
        let backup = URL(fileURLWithPath: BackupFiles.path(forFile: url.path))
        let temp = URL(fileURLWithPath: backup.path + ".tmp")
        try? fm.removeItem(at: temp)
        do {
            try fm.copyItem(at: url, to: temp)
            if fm.fileExists(atPath: backup.path) {
                _ = try fm.replaceItemAt(backup, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: backup)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        } catch {
            try? fm.removeItem(at: temp)
            throw IntegrationError.writeFailed("could not save a backup of settings.json first, so nothing was changed")
        }
    }

    // MARK: - The user's own status line

    /// `<key>.json` beside `<key>`: the whole statusLine object (type, command, padding, any other key).
    static let savedObjectSuffix = ".json"

    /// The folder's real path (every link resolved, "//" folded, /private kept), the same as `pwd -P` in
    /// keel-statusline.sh. nil when it cannot be resolved.
    static func realFolderPath(_ dir: String) -> String? {
        guard let real = realpath(dir, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// The names the user's own status line is kept under in `orig-statusline/`: one for the folder as Keel knows
    /// it, and one for its real path when that differs (a folder reached through a link, two Keel profiles that are
    /// one folder, "//" in a path). keel-statusline.sh looks for the first, then the second. Each name has two files:
    /// `<key>` holds the command (the wrapper runs it) and `<key>.json` the whole statusLine object (Disconnect puts
    /// it back).
    func savedStatusLineKeys(profileDir: String) -> [String] {
        var keys = [Paths.origKey(forProfileDir: profileDir)]
        if let real = Self.realFolderPath(profileDir) {
            let key = Paths.origKey(forProfileDir: real)
            if !keys.contains(key) { keys.append(key) }
        }
        return keys
    }

    /// The command of the user's own status line for a Connected profile, as the wrapper finds it (first key that
    /// has one). nil when Keel keeps none. Used when a new account copies the settings of this one.
    public func savedStatusLineCommand(profileDir: String) -> String? {
        for key in savedStatusLineKeys(profileDir: profileDir) {
            if let command = savedCommand(at: paths.origStatusLineDir + "/" + key) { return command }
        }
        return nil
    }

    /// Keeps the user's own status line, under every key of `savedStatusLineKeys`, so Keel can run it while connected
    /// and put it back at Disconnect. A profile already connected keeps what was saved; one with no status line of
    /// its own forgets an old copy, so Disconnect never "restores" a line the user has since removed.
    private func saveOriginalStatusLine(from settings: [String: Any], profileDir: String) throws {
        let keys = savedStatusLineKeys(profileDir: profileDir)
        guard let line = ClaudeSettingsEditor.foreignStatusLine(in: settings) else {
            if !ClaudeSettingsEditor.isConnected(settings) {
                for key in keys { forgetSavedStatusLine(key: key) }
            }
            return
        }
        let command = ClaudeSettingsEditor.foreignStatusLineCommand(in: settings)
        do {
            let object = try JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes])
            for key in keys {
                let base = paths.origStatusLineDir + "/" + key
                try writePrivate(object, to: base + Self.savedObjectSuffix)
                if let command = command {
                    try writePrivate(Data(command.utf8), to: base)
                } else {
                    try? fm.removeItem(atPath: base)   // no command of the user's: the wrapper shows Keel's own line
                }
            }
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    private func writePrivate(_ data: Data, to path: String) throws {
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    private func forgetSavedStatusLine(key: String) {
        let base = paths.origStatusLineDir + "/" + key
        try? fm.removeItem(atPath: base)
        try? fm.removeItem(atPath: base + Self.savedObjectSuffix)
    }

    /// A saved command file's text, when it holds a command that is not Keel's own.
    private func savedCommand(at path: String) -> String? {
        guard case .file(let data, _) = UserFileGuard.read(path),
              let command = String(data: data, encoding: .utf8),
              !command.isEmpty, !MigrationRules.isStatusLineCommand(command) else { return nil }
        return command
    }

    /// The user's own statusLine object for a Connected profile, from the first place that has one: Keel's saved
    /// object (either key), the command an older Keel saved (either key), then the status line in a backup made
    /// before Connect when it is not Keel's. nil only when none of them has one: the user had no status line.
    func savedStatusLine(keys: [String], settingsURL url: URL) -> [String: Any]? {
        for key in keys {
            let base = paths.origStatusLineDir + "/" + key
            if case .file(let data, _) = UserFileGuard.read(base + Self.savedObjectSuffix),
               let object = try? JSONSerialization.jsonObject(with: data),
               let saved = object as? [String: Any],
               let line = ClaudeSettingsEditor.foreignStatusLine(in: ["statusLine": saved]) {
                return line
            }
            if let command = savedCommand(at: base) { return ["type": "command", "command": command] }
        }
        for path in backupCandidates(for: url) {
            guard case .file(let data, _) = UserFileGuard.read(path),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let saved = object as? [String: Any] else { continue }
            if let line = ClaudeSettingsEditor.foreignStatusLine(in: saved) { return line }
        }
        return nil
    }

    // MARK: - Session limits guard

    /// True when the profile's settings.json runs Keel's guard on both events.
    public func hasGuard(profileDir: String) -> Bool {
        guard let settings = try? readSettings(at: settingsURL(profileDir: profileDir)) else { return false }
        return ClaudeSettingsEditor.hasGuard(settings)
    }

    /// Adds the guard hooks (Session limits) to a profile's settings.json and installs the script.
    /// Called for profiles that are already Connected: Connect already saved the "before Keel"
    /// backup, so a connected profile gets no second one. A profile that is not connected yet and
    /// has a settings.json is backed up first. Nothing is written when the guard is already there.
    /// - allowWait: "Pause agents when memory is tight" is on: the PreToolUse entry gets the long timeout the
    ///   script's wait needs (an entry from an earlier Keel with the short one is fixed in place).
    public func addGuard(profileDir: String, allowWait: Bool = false) throws {
        try editing {
            try addEntries(profileDir: profileDir,
                           shapeProblem: { ClaudeSettingsEditor.unexpectedGuardShape($0) },
                           install: { _ = try self.writeScripts(includeGuard: true) },
                           change: { ClaudeSettingsEditor.addGuard(settings: $0, binDir: self.paths.binDir,
                                                                    allowWait: allowWait) })
        }
    }

    /// Removes the guard hooks again. Everything else in the file stays. No file, or no guard in
    /// it: nothing happens (and no file is created).
    public func removeGuard(profileDir: String) throws {
        guard fm.fileExists(atPath: settingsURL(profileDir: profileDir).path) else { return }
        try editing {
            // A file Keel cannot read is only Keel's business if it mentions the guard; otherwise there is nothing
            // to remove, and an error here would only get in the way of cleaning up the rest.
            try removeEntries(profileDir: profileDir, mentions: { MigrationRules.mentionsGuard($0) },
                              change: { ClaudeSettingsEditor.removeGuard(settings: $0) })
        }
    }

    // MARK: - Answer permission prompts in Keel

    /// True when the profile's settings.json has the current ask entry (`PermissionRequest`, this Keel's script path
    /// and timeout).
    public func hasAsk(profileDir: String) -> Bool {
        guard let settings = try? readSettings(at: settingsURL(profileDir: profileDir)) else { return false }
        return AskHookEditor.hasCurrent(settings, binDir: paths.binDir, tool: AskAgent.claude.rawValue)
    }

    /// Adds the `PermissionRequest` entry to a profile's settings.json and installs `keel-ask.sh`. Same rules as
    /// `addGuard`: called for Connected profiles (Connect already saved the "before Keel" backup; a file that is
    /// not connected and has no backup yet is backed up first), nothing is written when the entry is already there,
    /// and a file whose `hooks` has a shape Keel does not know is left alone.
    public func addAsk(profileDir: String) throws {
        try editing {
            try addEntries(profileDir: profileDir,
                           shapeProblem: { AskHookEditor.unexpectedShape($0) },
                           install: { try AskFolder.installScript(paths: self.paths) },
                           change: { AskHookEditor.add(doc: $0, binDir: self.paths.binDir, tool: AskAgent.claude.rawValue) })
        }
    }

    /// Removes the `PermissionRequest` entry again. Everything else in the file stays. No file, or no entry in it:
    /// nothing happens (and no file is created).
    public func removeAsk(profileDir: String) throws {
        guard fm.fileExists(atPath: settingsURL(profileDir: profileDir).path) else { return }
        try editing {
            // A file Keel cannot read is only Keel's business if it mentions the ask script.
            try removeEntries(profileDir: profileDir, mentions: { $0.contains("keel-ask") },
                              change: { AskHookEditor.remove(doc: $0) })
        }
    }

    // MARK: - The guard's and the ask entry's edits

    /// Adds entries of Keel's (`change`) to a profile's settings.json, after `install` put their script in place.
    /// Checks first, so a file Keel will not change gets no snapshot and no `.keel-backup`: the folder is there, the
    /// file is not a link to nothing, it reads as JSON, its hooks have a shape Keel knows (`shapeProblem`), and, when
    /// something is to change, it may be written (not read-only, locked or hard-linked). Nothing is written when the
    /// entries are already there.
    /// A Connected profile already has its "before Keel" backup; a file that is not connected and has none yet gets
    /// one first.
    private func addEntries(profileDir: String, shapeProblem: ([String: Any]) -> String?, install: () throws -> Void,
                            change: ([String: Any]) -> [String: Any]) throws {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: profileDir, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(profileDir)
        }
        try UserFileGuard.checkNotDanglingLink(profileDir + "/settings.json")
        let url = settingsURL(profileDir: profileDir)
        let (settings, stamp) = try load(url)
        if let reason = shapeProblem(settings) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        try paths.ensureSupportDirs()
        try install()

        let updated = change(settings)
        if stamp != nil, NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        try UserFileGuard.checkWritable(url.path)
        try backUpFirst(profileDir) { .beforeUpdatingHooks(folder: $0) }
        if stamp != nil, !ClaudeSettingsEditor.isConnected(settings), !backupExists(for: url) {
            try saveBackup(of: url, profileDir: profileDir)
        }
        try writeSettings(updated, to: url, expecting: stamp)
    }

    /// Takes entries of Keel's out (`change`). A file Keel cannot read is left alone unless its text `mentions` the
    /// entry (then the error goes to the caller). Nothing is written when the entries are not there.
    private func removeEntries(profileDir: String, mentions: (String) -> Bool,
                               change: ([String: Any]) -> [String: Any]) throws {
        let url = settingsURL(profileDir: profileDir)
        let loaded: (doc: [String: Any], stamp: FileStamp?)
        do {
            loaded = try load(url)
        } catch {
            guard case .file(let data, _) = UserFileGuard.read(url.path),
                  mentions(String(decoding: data, as: UTF8.self)) else { return }
            throw error
        }
        let (settings, stamp) = loaded
        guard stamp != nil else { return }
        let updated = keepingEmptyHooksIfChanged(change(settings), from: settings, url: url)
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        try UserFileGuard.checkWritable(url.path)
        try backUpFirst(profileDir) { .beforeUpdatingHooks(folder: $0) }
        try writeOrRemove(updated, to: url, profileDir: profileDir, expecting: stamp)
    }

    /// Writes what is left after Keel took its entries out, or deletes the file when Keel made it (there is no backup
    /// of it, so nothing was there before Keel) and nothing is left in it, instead of leaving an empty "{}" behind.
    /// A file reached through a link is never deleted: the link would point at nothing, and the file it leads to may
    /// be in a dotfiles repository. It is written as `{}` instead.
    private func writeOrRemove(_ updated: [String: Any], to url: URL, profileDir: String,
                               expecting stamp: FileStamp?) throws {
        if updated.isEmpty, !backupExists(for: url), !isReachedThroughLink(profileDir: profileDir) {
            try UserFileGuard.checkUnchanged(url.path, since: stamp)
            try? fm.removeItem(at: url)
        } else {
            try writeSettings(updated, to: url, expecting: stamp)
        }
    }

    // MARK: - From Tend (before v0.9.0)

    /// True when the profile's settings.json still runs one of the old scripts (tend-*.sh).
    public func usesLegacyScripts(profileDir: String) -> Bool {
        let url = settingsURL(profileDir: profileDir)
        guard case .file(let data, _) = UserFileGuard.read(url.path),
              MigrationRules.mentionsLegacyScript(String(decoding: data, as: UTF8.self)) else { return false }
        guard let settings = try? readSettings(at: url) else { return true }   // unreadable but it names an old script
        return ClaudeSettingsEditor.hasLegacyEntries(settings)
    }

    /// Rewrites the entries that run tend-*.sh to run the keel-*.sh scripts, and installs those scripts.
    /// Returns true when the file changed. Rules:
    ///   - the same atomic write and permissions as Connect; the user's other settings are untouched;
    ///   - NO new `.keel-backup`: the existing one (settings.json.keel-backup or the old .tend-backup) still means
    ///     "the file before Keel", and a file without one still means "Keel made it" (a snapshot still goes to the
    ///     Backups folder first, through `backupBeforeChange`);
    ///   - a file that is not valid JSON is left alone (the error is thrown and the caller keeps the old
    ///     scripts in place so nothing breaks);
    ///   - nothing to rewrite: nothing is written.
    @discardableResult
    public func migrateLegacy(profileDir: String) throws -> Bool {
        // Nothing old in the file: no lock, and nothing is created.
        guard usesLegacyScripts(profileDir: profileDir) else { return false }
        return try editing { try migrateLegacyOnce(profileDir: profileDir) }
    }

    private func migrateLegacyOnce(profileDir: String) throws -> Bool {
        let url = settingsURL(profileDir: profileDir)
        guard case .file(let data, _) = UserFileGuard.read(url.path) else { return false }
        let text = String(decoding: data, as: UTF8.self)
        guard MigrationRules.mentionsLegacyScript(text) else { return false }
        let (settings, stamp) = try load(url)
        guard ClaudeSettingsEditor.hasLegacyEntries(settings) else { return false }
        let updated = ClaudeSettingsEditor.migrateLegacy(settings: settings, binDir: paths.binDir)
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return false }
        try UserFileGuard.checkWritable(url.path)
        try backUpFirst(profileDir) { .beforeUpdatingHooks(folder: $0) }
        try paths.ensureSupportDirs()
        // The scripts the new entries point at. The guard script only when a guard entry is among them.
        try writeScripts(includeGuard: MigrationRules.mentionsGuard(text))
        try writeSettings(updated, to: url, expecting: stamp)
        return true
    }

    // MARK: - settings.json IO

    private func readSettings(at url: URL) throws -> [String: Any] {
        try load(url).doc
    }

    /// settings.json as a dictionary, and the stamp of what was read (nil: there is no file; an empty file is `[:]`
    /// with a stamp). At most 8 MB of a plain file is read: a pipe, a huge file or a link to a file that is gone is
    /// refused with a plain message (UserFileGuard).
    private func load(_ url: URL) throws -> (doc: [String: Any], stamp: FileStamp?) {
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

    /// Writes settings.json in the person's own layout: what Keel did not change stays byte for byte, keys keep
    /// their order (UserFileJSON), and a result that is exactly the file as it was before Keel is written as the
    /// backup's bytes (`exactBackup`), so Connect then Disconnect gives the file back to the byte. An atomic write
    /// makes a brand-new file, so the old file's permissions are read first and put back afterwards (0600 when the
    /// file is new). Refused for a read-only, locked or hard-linked file (the atomic write would get round each of
    /// those without a word), and redone from a fresh read when the file is no longer what was read (`stamp`, nil:
    /// there was no file).
    private func writeSettings(_ settings: [String: Any], to url: URL, expecting stamp: FileStamp?) throws {
        try UserFileGuard.checkWritable(url.path)
        let current = try UserFileGuard.dataIfUnchanged(url.path, since: stamp)
        guard JSONSerialization.isValidJSONObject(settings) else {
            throw IntegrationError.writeFailed("the new settings are not valid JSON")
        }
        do {
            let existing = (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber
            let data = exactBackup(of: settings, for: url) ?? UserFileJSON.data(for: settings, like: current)
            try data.write(to: url, options: .atomic)
            let mode = existing?.intValue ?? 0o600
            try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    /// `updated` (what is left after Keel took its entries out of `settings`) with the empty `hooks` table and lists
    /// of the file before Keel put back (`ClaudeSettingsEditor.keepingEmptyHooks`), only when Keel took something
    /// out: an edit that had nothing to remove never adds back an empty table or list the person deleted since.
    private func keepingEmptyHooksIfChanged(_ updated: [String: Any], from settings: [String: Any],
                                            url: URL) -> [String: Any] {
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return updated }
        return ClaudeSettingsEditor.keepingEmptyHooks(updated, original: beforeKeel(url))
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

    /// The bytes of a backup of this settings.json that holds exactly `settings`: the file as it was before Keel
    /// (the `.keel-backup` next to it, or the copy in Keel's folder when that one had no secret value to replace).
    /// nil when no backup does.
    private func exactBackup(of settings: [String: Any], for url: URL) -> Data? {
        for path in backupCandidates(for: url) {
            guard case .file(let data, _) = UserFileGuard.read(path),
                  let saved = UserFileJSON.object(in: data),
                  UserFileJSON.same(settings, saved) else { continue }
            return data
        }
        return nil
    }

    /// Rewrites Keel's scripts if they were installed before (the guard script only if it is there), so a
    /// newer Keel version's scripts take effect without the user pressing Connect again. Touches only Keel's own
    /// folder (its scripts, and the secret values in the copies in `link-backups/`), never Claude's settings.
    ///
    /// Also tidies up: event files are deleted only when they are unreadable or hold fields the
    /// current hook never writes (versions before 0.2.2 saved Claude's whole hook payload, which
    /// can include your prompt and tool output); a live "Needs you" survives a relaunch. Left-over
    /// temp files of the hook (names starting with a dot) go after a minute. Folders are made
    /// private (0o700) and the files Keel keeps owner-only (0o600).
    ///
    /// Returns the path of the copy kept of an edited keel-statusline.sh (`keepEditedStatusLine`), so the app can
    /// tell the user once (`editedStatusLineNotice`); nil almost always.
    @discardableResult
    public func refreshScriptsIfInstalled() -> String? {
        // Copies an earlier Keel kept of linked settings files in its own folder held their secret values as they
        // were: those values are replaced now (the copies next to the person's files stay exact).
        BackupFiles.removeSecretsFromLinkCopies(supportDir: paths.supportDir)
        // "Answer permission prompts in Keel": the ask script follows an update too (and is never created here).
        if fm.fileExists(atPath: paths.askScript) {
            try? paths.ensureSupportDirs()
            try? AskFolder.installScript(paths: paths)
        }
        // The subagent script follows an update too (and is never created here: Connect and Codex's hooks.json do that).
        if fm.fileExists(atPath: paths.subagentScript) {
            try? paths.ensureSupportDirs()
            try? SubagentFiles.installScript(paths: paths)
        }
        let hasHook = fm.fileExists(atPath: paths.binDir + "/" + KeelScripts.hookName)
        let hasGuard = fm.fileExists(atPath: paths.guardScript)
        guard hasHook || hasGuard else { return nil }
        try? paths.ensureSupportDirs()
        var kept: String?
        if hasHook {
            kept = try? writeScripts(includeGuard: hasGuard)
        } else {
            // Session limits on a Mac that only uses Codex: no Claude hook was ever installed, but the guard
            // script still has to follow an update (its file-name rule must match Keel's).
            try? writeScript(KeelScripts.guardName, KeelScripts.guardScript)
        }
        guard hasHook else { return kept }
        let now = Date()
        for name in (try? fm.contentsOfDirectory(atPath: paths.eventsDir)) ?? [] {
            let path = paths.eventsDir + "/" + name
            if name.hasPrefix(".") {
                let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                if let modified = modified, now.timeIntervalSince(modified) > 60 { try? fm.removeItem(atPath: path) }
                continue
            }
            if let data = fm.contents(atPath: path), HookEventParser.holdsOnlyCurrentFields(data) { continue }
            try? fm.removeItem(atPath: path)
        }
        // A saved "original" status line that is Keel's own command (an old Tend Connect that ran next to
        // Keel saved it) would make the wrapper call itself. It is not the user's: forget it.
        for name in (try? fm.contentsOfDirectory(atPath: paths.origStatusLineDir)) ?? [] {
            let path = paths.origStatusLineDir + "/" + name
            if let text = try? String(contentsOfFile: path, encoding: .utf8),
               MigrationRules.isStatusLineCommand(text) {
                try? fm.removeItem(atPath: path)
            }
        }
        for dir in [paths.statusDir, paths.origStatusLineDir] {
            for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dir + "/" + name)
            }
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.configFile)
        return kept
    }

    /// Writes Keel's scripts (0o755). The guard script (Session limits) is written only when asked: it
    /// belongs to a feature that is off until the user turns it on, so Connect alone never adds it. The subagent
    /// script always goes with the other two: Connect adds its entries. Returns the path of the copy kept of an
    /// edited status line script, if one was made.
    @discardableResult
    private func writeScripts(includeGuard: Bool = false) throws -> String? {
        let kept = try keepEditedStatusLine()
        var scripts = [(KeelScripts.statusLineName, KeelScripts.statusLine),
                       (KeelScripts.hookName, KeelScripts.hook),
                       (KeelScripts.subagentName, KeelScripts.subagentScript)]
        if includeGuard { scripts.append((KeelScripts.guardName, KeelScripts.guardScript)) }
        for (name, body) in scripts { try writeScript(name, body) }
        return kept
    }

    /// Before keel-statusline.sh is rewritten: when the installed file matches no Keel version (someone edited it;
    /// often Claude Code, asked to "change my status line", edits the file the settings point at), a copy is kept
    /// beside it as `keel-statusline.sh.user-edited-<yyyy-MM-dd>` (a number is added when that name is taken), so
    /// the edit is never lost. Returns the copy's path; nil when the file is missing or is one of Keel's versions.
    /// Throws when the copy cannot be made: the script is then not rewritten.
    private func keepEditedStatusLine(now: Date = Date()) throws -> String? {
        let path = paths.binDir + "/" + KeelScripts.statusLineName
        guard case .file(let data, _) = UserFileGuard.read(path),
              !KeelScripts.isKnownStatusLine(data) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let base = path + ".user-edited-" + formatter.string(from: now)
        var copy = base
        var number = 2
        while UserFileGuard.facts(atPath: copy) != nil {
            copy = base + "-\(number)"
            number += 1
        }
        do {
            try data.write(to: URL(fileURLWithPath: copy), options: .withoutOverwriting)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy)
        } catch {
            throw IntegrationError.writeFailed("could not keep a copy of your edited \(KeelScripts.statusLineName) (\(error.localizedDescription)), so Keel left it as it is")
        }
        return copy
    }

    /// What the app tells the user, once, after `keepEditedStatusLine` kept a copy.
    public static func editedStatusLineNotice(copyPath: String) -> String {
        let name = (copyPath as NSString).lastPathComponent
        return "\(KeelScripts.statusLineName) had been changed, so Keel kept your version as \(name) next to it and put "
            + "its own back. Keel runs your own status line from its orig-statusline folder; change it there."
    }

    private func writeScript(_ name: String, _ body: String) throws {
        let path = paths.binDir + "/" + name
        do {
            try body.write(toFile: path, atomically: true, encoding: .utf8)
            // 0o755 = owner can read/write/execute, everyone else read/execute.
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    // MARK: - Reading what the scripts wrote

    /// One parsed state file, kept between reads: a file whose size and modification time have not changed is
    /// not opened or parsed again (the scripts replace a file with `mv`, so every write gives it a new time).
    /// `value` is nil for a file that did not parse. A value that took the read's `now` (no "t" in the file) is never
    /// kept, so it is the same as a fresh parse on every read.
    private struct CachedParse<Value> {
        var size: Int
        var modified: Date
        var value: Value?
    }
    private var eventCache: [String: CachedParse<SessionEvent>] = [:]
    private var statusCache: [String: CachedParse<StatusSnapshot>] = [:]
    /// `readState` runs on the work queue; the lock only guards the two caches in case it is ever called elsewhere.
    private let cacheLock = NSLock()

    /// How many parsed files are remembered (tests check that files that are gone are forgotten).
    var cachedStateFileCount: Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return eventCache.count + statusCache.count
    }

    /// Reads all status and event files (cheap: a handful of tiny files, and only the ones that changed since the
    /// last read are opened and parsed; the rest come from a small cache keyed by path, size and modification time).
    /// - Event files older than 24 hours are deleted.
    /// - Status files older than 24 hours are deleted too, except the newest one per profile that
    ///   holds rate limits: it is kept so the limits do not vanish after a day off. That old
    ///   snapshot comes back without its pids and folder, so it can never be matched to a session.
    public func readState(now: Date = Date()) -> ClaudeFileState {
        cacheLock.lock()
        defer { cacheLock.unlock() }

        var events: [SessionEvent] = []
        var nextEvents: [String: CachedParse<SessionEvent>] = [:]
        for entry in stateEntries(in: paths.eventsDir, now: now) {
            guard let value = parsed(entry, cache: eventCache, into: &nextEvents, now: now,
                                     parse: { HookEventParser.parse(data: $0, now: $1) }, time: { $0.time }) else {
                continue   // unreadable right now: skipped, as before
            }
            if isOld(entry.modified, now: now) {
                try? fm.removeItem(atPath: entry.path)
                nextEvents[entry.path] = nil
                continue
            }
            if let e = value { events.append(e) }
        }
        eventCache = nextEvents

        var parsedStatuses: [(entry: StateEntry, snapshot: StatusSnapshot)] = []
        var nextStatuses: [String: CachedParse<StatusSnapshot>] = [:]
        for entry in stateEntries(in: paths.statusDir, now: now) {
            guard let value = parsed(entry, cache: statusCache, into: &nextStatuses, now: now,
                                     parse: { ClaudeStatusParser.parse(data: $0, now: $1) },
                                     time: { $0.capturedAt }) else { continue }
            if let s = value {
                parsedStatuses.append((entry: entry, snapshot: s))
            } else if isOld(entry.modified, now: now) {
                try? fm.removeItem(atPath: entry.path)
                nextStatuses[entry.path] = nil
            }
        }
        // Per profile, the index of the newest snapshot that carries limits.
        var newestWithLimits: [String: Int] = [:]
        for (index, item) in parsedStatuses.enumerated() where item.snapshot.fiveHour != nil || item.snapshot.weekly != nil {
            if let best = newestWithLimits[item.snapshot.configDir],
               parsedStatuses[best].snapshot.capturedAt >= item.snapshot.capturedAt { continue }
            newestWithLimits[item.snapshot.configDir] = index
        }
        let keepIndexes = Set(newestWithLimits.values)

        var statuses: [StatusSnapshot] = []
        for (index, item) in parsedStatuses.enumerated() {
            if !isOld(item.entry.modified, now: now) {
                statuses.append(item.snapshot)
            } else if keepIndexes.contains(index) {
                var limitsOnly = item.snapshot
                limitsOnly.pids = []
                limitsOnly.cwd = nil
                statuses.append(limitsOnly)
            } else {
                try? fm.removeItem(atPath: item.entry.path)
                nextStatuses[item.entry.path] = nil
            }
        }
        statusCache = nextStatuses
        return ClaudeFileState(statuses: statuses, events: events)
    }

    /// One plain file listed in a state folder: where it is, when it was last written and how big it is.
    private struct StateEntry {
        var path: String
        var modified: Date?
        var size: Int?
    }

    /// The most a status or event file may hold. The scripts write a few KB at most (the status line's payload is the
    /// biggest); a larger file is not Keel's and is never read.
    static let maxStateFileBytes = 256 * 1024
    /// A file over the limit is skipped; once it is older than this it is deleted too.
    static let oversizedFileGraceSeconds: TimeInterval = 60

    private func isOld(_ modified: Date?, now: Date) -> Bool {
        guard let modified = modified else { return false }
        return now.timeIntervalSince(modified) > 24 * 3600
    }

    /// Every non-hidden .json plain file in a folder of at most `maxStateFileBytes`, with its modification time and
    /// size (one listing and one `lstat` per file; nothing is opened here). The scripts write plain files only, so
    /// anything else with such a name is not Keel's and is deleted: a link (never followed), a folder, or a pipe
    /// (which would make a read wait for ever). A bigger file is skipped, and deleted once it is a minute old.
    private func stateEntries(in dir: String, now: Date) -> [StateEntry] {
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        var result: [StateEntry] = []
        for name in names where !name.hasPrefix(".") && name.hasSuffix(".json") {
            let path = dir + "/" + name
            // `attributesOfItem` describes a link itself (lstat). No attributes: it is gone already.
            guard let attrs = try? fm.attributesOfItem(atPath: path) else { continue }
            guard (attrs[.type] as? FileAttributeType) == .typeRegular else {
                try? fm.removeItem(atPath: path)
                continue
            }
            let modified = attrs[.modificationDate] as? Date
            let size = (attrs[.size] as? NSNumber)?.intValue
            if let size = size, size > Self.maxStateFileBytes {
                if let modified = modified, now.timeIntervalSince(modified) > Self.oversizedFileGraceSeconds {
                    try? fm.removeItem(atPath: path)
                }
                continue
            }
            result.append(StateEntry(path: path, modified: modified, size: size))
        }
        return result
    }

    /// The bytes of a plain file of at most `maxBytes`, read in one bounded read. nil when it is gone, is not a plain
    /// file, or holds more. The type is checked again on the open descriptor, so a file swapped for a pipe or a link
    /// after the listing is never waited on or followed (`O_NONBLOCK`: opening a pipe does not wait for a writer;
    /// `O_NOFOLLOW`: a link is refused).
    static func readPlainFile(atPath path: String, maxBytes: Int) -> Data? {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            Darwin.close(fd)
            return nil
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)   // closes `fd` when it goes
        let chunk: Data?
        do { chunk = try handle.read(upToCount: maxBytes + 1) } catch { return nil }
        let data = chunk ?? Data()   // nil: an empty file
        return data.count <= maxBytes ? data : nil
    }

    /// The parsed value of one state file: from `cache` when its size and time are unchanged, else read and parsed
    /// now (and kept in `next`, unless the value took `now` because the file has no time of its own). The outer nil
    /// means the file could not be read (it vanished, grew past the limit or stopped being a plain file between the
    /// listing and the read); the inner nil, that it did not parse.
    private func parsed<Value>(_ entry: StateEntry, cache: [String: CachedParse<Value>],
                               into next: inout [String: CachedParse<Value>], now: Date,
                               parse: (Data, Date) -> Value?, time: (Value) -> Date) -> Value?? {
        let path = entry.path
        if let size = entry.size, let modified = entry.modified, let hit = cache[path],
           hit.size == size, hit.modified == modified {
            next[path] = hit
            return .some(hit.value)
        }
        // A file that grew past the limit since the listing is skipped like one that vanished.
        guard let data = Self.readPlainFile(atPath: path, maxBytes: Self.maxStateFileBytes) else { return nil }
        let value = parse(data, now)
        if let size = entry.size, let modified = entry.modified, value.map({ time($0) != now }) ?? true {
            next[path] = CachedParse(size: size, modified: modified, value: value)
        }
        return .some(value)
    }
}
