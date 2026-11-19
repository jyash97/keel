// ClaudeIntegration.swift
// Layer: KeelCore / Sessions / services (file IO around the pure ClaudeSettingsEditor).
// Connects / disconnects a Claude Code profile (edits its settings.json, with a backup) and reads
// the small status and event files that Keel's scripts write. Never reads transcripts.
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
    /// One edit of a user's config file at a time: Connect and the guard run on the action queue, the
    /// Tend migration on the work queue, and two read-modify-writes of one file would undo each other.
    private static let editLock = NSLock()

    private let paths: Paths
    private let fm = FileManager.default

    public init(paths: Paths = .standard) {
        self.paths = paths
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

    public func connect(profileDir: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: profileDir, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(profileDir)
        }
        let url = settingsURL(profileDir: profileDir)
        let settings = try readSettings(at: url)   // throws if the file is not valid JSON
        // Hooks or a status line of a shape Keel does not know would be replaced by Keel's own and
        // the user's would be lost: stop before anything is written.
        if let reason = ClaudeSettingsEditor.unexpectedShape(settings) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }

        try paths.ensureSupportDirs()
        try writeScripts()

        // Back up the file as it is just before Keel changes it. Every Connect on a profile that
        // is not connected yet refreshes the backup, so it always means "before the last Connect"
        // and never an old copy from months ago. An already connected profile keeps its backup.
        if fm.fileExists(atPath: url.path), !ClaudeSettingsEditor.isConnected(settings) {
            try saveBackup(of: url)
        }

        // Remember the user's own status line so Keel can keep running it and restore it later.
        let origFile = paths.origStatusLineDir + "/" + Paths.origKey(forProfileDir: profileDir)
        if let original = ClaudeSettingsEditor.foreignStatusLineCommand(in: settings) {
            do {
                try original.write(toFile: origFile, atomically: true, encoding: .utf8)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: origFile)
            } catch {
                throw IntegrationError.writeFailed(error.localizedDescription)
            }
        } else if !ClaudeSettingsEditor.isConnected(settings) {
            // No status line of the user's own right now: drop a leftover copy from an earlier
            // connect, so Disconnect never "restores" a command the user has since removed.
            try? fm.removeItem(atPath: origFile)
        }

        // Keel's hooks, and the subagent entries next to them ("Tell me when a subagent may be stuck").
        let updated = SubagentHookEditor.add(doc: ClaudeSettingsEditor.connect(settings: settings, binDir: paths.binDir),
                                             binDir: paths.binDir, tool: AskAgent.claude.rawValue)
        // Already connected with identical content: leave the file untouched.
        if fm.fileExists(atPath: url.path), NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        try writeSettings(updated, to: url)
    }

    public func disconnect(profileDir: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = settingsURL(profileDir: profileDir)
        let origFile = paths.origStatusLineDir + "/" + Paths.origKey(forProfileDir: profileDir)
        // No settings.json: nothing to undo, and do not create one.
        guard fm.fileExists(atPath: url.path) else {
            try? fm.removeItem(atPath: origFile)
            return
        }
        let settings = try readSettings(at: url)

        let original = try? String(contentsOfFile: origFile, encoding: .utf8)

        let updated = ClaudeSettingsEditor.disconnect(settings: settings, originalStatusLine: original)
        if !NSDictionary(dictionary: updated).isEqual(to: settings) {
            if updated.isEmpty, !BackupFiles.exists(forFile: url.path) {
                // Keel created this file at Connect (there was nothing to back up) and nothing else
                // is left in it: remove it instead of leaving an empty "{}" behind.
                try? fm.removeItem(at: url)
            } else {
                try writeSettings(updated, to: url)
            }
        }
        try? fm.removeItem(atPath: origFile)
    }

    /// Brings a Connected profile's hook entries up to date after an app update, without a new Connect: adds
    /// the entries a newer Keel listens to (the `PreToolUse` entry for Claude's questions, the subagent entries
    /// of `SubagentHookEditor`). Rules, as for the
    /// Tend migration: only a profile that is Connected and whose `keel-hook.sh` is installed; Keel's own
    /// missing groups only; no new backup (the existing one still means "before Keel"); a file Keel cannot
    /// read, or whose hooks have a shape it does not know, is left alone. Returns true when the file changed.
    @discardableResult
    public func refreshHooks(profileDir: String) throws -> Bool {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        guard fm.fileExists(atPath: paths.binDir + "/" + KeelScripts.hookName) else { return false }
        let url = settingsURL(profileDir: profileDir)
        guard fm.fileExists(atPath: url.path) else { return false }
        let settings = try readSettings(at: url)
        var updated = ClaudeSettingsEditor.addingMissingHooks(settings: settings, binDir: paths.binDir)
        // The subagent entries: only for a Connected profile whose hooks have a shape Keel knows.
        if ClaudeSettingsEditor.isConnected(updated), ClaudeSettingsEditor.unexpectedShape(updated) == nil {
            updated = SubagentHookEditor.add(doc: updated, binDir: paths.binDir, tool: AskAgent.claude.rawValue)
        }
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return false }
        // The entries run this script: it has to be there before they are.
        try SubagentFiles.installScript(paths: paths)
        try writeSettings(updated, to: url)
        return true
    }

    /// Copies settings.json to settings.json.keel-backup (owner-only). The new copy is made beside
    /// the old backup first and then swapped in, so the old backup is never deleted before a new
    /// one exists. If no backup can be made this throws and the caller changes nothing.
    private func saveBackup(of url: URL) throws {
        let backup = URL(fileURLWithPath: url.path + ".keel-backup")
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
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: profileDir, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(profileDir)
        }
        let url = settingsURL(profileDir: profileDir)
        let settings = try readSettings(at: url)
        if let reason = ClaudeSettingsEditor.unexpectedGuardShape(settings) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        try paths.ensureSupportDirs()
        try writeScripts(includeGuard: true)

        let updated = ClaudeSettingsEditor.addGuard(settings: settings, binDir: paths.binDir, allowWait: allowWait)
        if fm.fileExists(atPath: url.path), NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        if fm.fileExists(atPath: url.path), !ClaudeSettingsEditor.isConnected(settings), !BackupFiles.exists(forFile: url.path) {
            try saveBackup(of: url)
        }
        try writeSettings(updated, to: url)
    }

    /// Removes the guard hooks again. Everything else in the file stays. No file, or no guard in
    /// it: nothing happens (and no file is created).
    public func removeGuard(profileDir: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = settingsURL(profileDir: profileDir)
        guard fm.fileExists(atPath: url.path) else { return }
        let settings: [String: Any]
        do {
            settings = try readSettings(at: url)
        } catch {
            // A file Keel cannot read is only Keel's business if it mentions the guard; otherwise there
            // is nothing to remove, and an error here would only get in the way of cleaning up the rest.
            guard let data = fm.contents(atPath: url.path),
                  MigrationRules.mentionsGuard(String(decoding: data, as: UTF8.self)) else { return }
            throw error
        }
        let updated = ClaudeSettingsEditor.removeGuard(settings: settings)
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        if updated.isEmpty, !BackupFiles.exists(forFile: url.path) {
            try? fm.removeItem(at: url)     // Keel made this file and nothing else is in it
        } else {
            try writeSettings(updated, to: url)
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
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: profileDir, isDirectory: &isDir), isDir.boolValue else {
            throw IntegrationError.profileMissing(profileDir)
        }
        let url = settingsURL(profileDir: profileDir)
        let settings = try readSettings(at: url)
        if let reason = AskHookEditor.unexpectedShape(settings) {
            throw IntegrationError.unexpectedShape(path: url.path, reason: reason)
        }
        try paths.ensureSupportDirs()
        try AskFolder.installScript(paths: paths)

        let updated = AskHookEditor.add(doc: settings, binDir: paths.binDir, tool: AskAgent.claude.rawValue)
        if fm.fileExists(atPath: url.path), NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        if fm.fileExists(atPath: url.path), !ClaudeSettingsEditor.isConnected(settings), !BackupFiles.exists(forFile: url.path) {
            try saveBackup(of: url)
        }
        try writeSettings(updated, to: url)
    }

    /// Removes the `PermissionRequest` entry again. Everything else in the file stays. No file, or no entry in it:
    /// nothing happens (and no file is created).
    public func removeAsk(profileDir: String) throws {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = settingsURL(profileDir: profileDir)
        guard fm.fileExists(atPath: url.path) else { return }
        let settings: [String: Any]
        do {
            settings = try readSettings(at: url)
        } catch {
            // A file Keel cannot read is only Keel's business if it mentions the ask script.
            guard let data = fm.contents(atPath: url.path),
                  String(decoding: data, as: UTF8.self).contains("keel-ask") else { return }
            throw error
        }
        let updated = AskHookEditor.remove(doc: settings)
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return }
        if updated.isEmpty, !BackupFiles.exists(forFile: url.path) {
            try? fm.removeItem(at: url)     // Keel made this file and nothing else is in it
        } else {
            try writeSettings(updated, to: url)
        }
    }

    // MARK: - From Tend (before v0.9.0)

    /// True when the profile's settings.json still runs one of the old scripts (tend-*.sh).
    public func usesLegacyScripts(profileDir: String) -> Bool {
        let url = settingsURL(profileDir: profileDir)
        guard let data = fm.contents(atPath: url.path),
              MigrationRules.mentionsLegacyScript(String(decoding: data, as: UTF8.self)) else { return false }
        guard let settings = try? readSettings(at: url) else { return true }   // unreadable but it names an old script
        return ClaudeSettingsEditor.hasLegacyEntries(settings)
    }

    /// Rewrites the entries that run tend-*.sh to run the keel-*.sh scripts, and installs those scripts.
    /// Returns true when the file changed. Rules:
    ///   - the same atomic write and permissions as Connect; the user's other settings are untouched;
    ///   - NO new backup: the existing one (settings.json.keel-backup or the old .tend-backup) still means
    ///     "the file before Keel", and a file without one still means "Keel made it";
    ///   - a file that is not valid JSON is left alone (the error is thrown and the caller keeps the old
    ///     scripts in place so nothing breaks);
    ///   - nothing to rewrite: nothing is written.
    @discardableResult
    public func migrateLegacy(profileDir: String) throws -> Bool {
        Self.editLock.lock()
        defer { Self.editLock.unlock() }
        let url = settingsURL(profileDir: profileDir)
        guard let data = fm.contents(atPath: url.path) else { return false }
        let text = String(decoding: data, as: UTF8.self)
        guard MigrationRules.mentionsLegacyScript(text) else { return false }
        let settings = try readSettings(at: url)
        guard ClaudeSettingsEditor.hasLegacyEntries(settings) else { return false }
        let updated = ClaudeSettingsEditor.migrateLegacy(settings: settings, binDir: paths.binDir)
        if NSDictionary(dictionary: updated).isEqual(to: settings) { return false }
        try paths.ensureSupportDirs()
        // The scripts the new entries point at. The guard script only when a guard entry is among them.
        try writeScripts(includeGuard: MigrationRules.mentionsGuard(text))
        try writeSettings(updated, to: url)
        return true
    }

    // MARK: - settings.json IO

    private func readSettings(at url: URL) throws -> [String: Any] {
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

    /// Writes settings.json. Keys come out in alphabetical order (JSONSerialization keeps no
    /// order). An atomic write makes a brand-new file, so the old file's permissions are read
    /// first and put back afterwards (0600 when the file is new).
    private func writeSettings(_ settings: [String: Any], to url: URL) throws {
        do {
            let existing = (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber
            let data = try JSONSerialization.data(withJSONObject: settings,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
            let mode = existing?.intValue ?? 0o600
            try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    /// Rewrites Keel's scripts if they were installed before (the guard script only if it is there), so a
    /// newer Keel version's scripts take effect without the user pressing Connect again. Touches only Keel's own
    /// bin folder, never Claude's settings.
    ///
    /// Also tidies up: event files are deleted only when they are unreadable or hold fields the
    /// current hook never writes (versions before 0.2.2 saved Claude's whole hook payload, which
    /// can include your prompt and tool output); a live "Needs you" survives a relaunch. Left-over
    /// temp files of the hook (names starting with a dot) go after a minute. Folders are made
    /// private (0o700) and the files Keel keeps owner-only (0o600).
    public func refreshScriptsIfInstalled() {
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
        guard hasHook || hasGuard else { return }
        try? paths.ensureSupportDirs()
        if hasHook {
            try? writeScripts(includeGuard: hasGuard)
        } else {
            // Session limits on a Mac that only uses Codex: no Claude hook was ever installed, but the guard
            // script still has to follow an update (its file-name rule must match Keel's).
            try? writeScript(KeelScripts.guardName, KeelScripts.guardScript)
        }
        guard hasHook else { return }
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
    }

    /// Writes Keel's scripts (0o755). The guard script (Session limits) is written only when asked: it
    /// belongs to a feature that is off until the user turns it on, so Connect alone never adds it. The subagent
    /// script always goes with the other two: Connect adds its entries.
    private func writeScripts(includeGuard: Bool = false) throws {
        var scripts = [(KeelScripts.statusLineName, KeelScripts.statusLine),
                       (KeelScripts.hookName, KeelScripts.hook),
                       (KeelScripts.subagentName, KeelScripts.subagentScript)]
        if includeGuard { scripts.append((KeelScripts.guardName, KeelScripts.guardScript)) }
        for (name, body) in scripts { try writeScript(name, body) }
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
