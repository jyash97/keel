// ShellHookInstaller.swift
// Layer: KeelCore / Accounts (service: reads and writes the user's shell files).
// Connect / Disconnect for "New terminals follow the switch". The pure text work (find, insert and
// remove the marked block, quote) is ShellHookRules; this file adds the file handling around it,
// following the same habits as ClaudeIntegration's edit of settings.json:
//
//   - only on an explicit Connect or Disconnect (the caller shows a confirm card first);
//   - the file is read first, and left alone if it cannot be read as text or has a damaged block;
//   - a backup `<file>.keel-backup` is made BEFORE the first change, only when none exists yet. It
//     sits next to the path the shell reads (~/.zshrc.keel-backup), also when that path is a
//     symlink into a dotfiles folder: the backup holds the real file's content but is never
//     placed inside your dotfiles repository;
//   - symlinks are resolved (a dotfiles setup keeps its link; the real file is edited);
//   - writes are atomic and keep the file's permissions (0644 for a file Keel creates). A file that is
//     read-only, locked (uchg) or hard-linked, a pipe, a file over 8 MB, or a link to a file that is gone is
//     refused with a plain message (UserFileGuard). Each file's edit holds Keel's lock file and is redone from a
//     fresh read when the file changed between Keel's read and its write;
//   - Disconnect removes the marked block (a line you typed inside it stays) and keeps the backup. A file that Keel created
//     (no backup exists) and that holds nothing but Keel's own block is removed again; a file with
//     anything else in it is only edited;
//   - zsh with a custom ZDOTDIR is not edited at all (zsh would not read ~/.zshrc): Connect
//     throws, and the user adds the line to the ZDOTDIR folder's .zshrc;
//   - fish: Keel writes its own file ~/.config/fish/conf.d/keel-accounts.fish, so no file of yours
//     is edited; Disconnect deletes it, but only if it still starts with Keel's marker comment.
import Foundation

/// One file of the user's that sets CLAUDE_CONFIG_DIR or CODEX_HOME itself (the path as "~/.zshrc").
public struct ShellHookUserExport: Equatable {
    public var path: String
    public var names: [String]

    public init(path: String, names: [String]) {
        self.path = path
        self.names = names
    }
}

/// One file Disconnect would change, for the confirm card (see `ShellHookInstaller.disconnectPlan`).
public struct ShellHookDisconnectStep: Equatable {
    /// The path as it is on disk ("/Users/me/.zshrc").
    public var path: String
    /// True when Disconnect deletes the file, false when it only removes Keel's block from it.
    public var deletes: Bool
    /// True for Keel's own fish file (never a file of the user's).
    public var isKeelFile: Bool

    public init(path: String, deletes: Bool, isKeelFile: Bool = false) {
        self.path = path
        self.deletes = deletes
        self.isKeelFile = isKeelFile
    }
}

public enum ShellHookState: Equatable {
    case connected
    case notConnected
    /// A file has half a block (the path). Keel changes nothing until that is fixed by hand.
    case damaged(String)
}

public struct ShellHookInstaller {
    private let paths: Paths
    private let environment: [String: String]
    private let systemZshenv: String

    /// `environment` and `systemZshenv` exist so a test can look at a throw-away home folder without
    /// the real ZDOTDIR or /etc/zshenv of the machine it runs on. An empty `systemZshenv` skips that file.
    public init(paths: Paths = .standard,
                environment: [String: String] = ProcessInfo.processInfo.environment,
                systemZshenv: String = "/etc/zshenv") {
        self.paths = paths
        self.environment = environment
        self.systemZshenv = systemZshenv
    }

    private var fm: FileManager { FileManager.default }

    // MARK: - State

    /// Looks at every file that could hold the hook (zsh, bash, fish), whatever the current shell is.
    public func state() -> ShellHookState {
        var connected = false
        let fishPath = ShellHookRules.fishFile(home: paths.home)
        for path in ShellHookRules.allFiles(home: paths.home) {
            let url = resolved(path)
            if path == fishPath {
                if fishFileIsOurs(at: url) { connected = true }
                continue
            }
            guard let text = readText(url) else { continue }
            switch ShellHookRules.state(of: text) {
            case .present: connected = true
            case .damaged: return .damaged(path)
            case .absent: break
            }
        }
        if legacyFishFileIsOurs() { connected = true }
        return connected ? .connected : .notConnected
    }

    /// True when a block or a fish file written before v0.9.0 (when Keel was called Tend) is still in
    /// place. It sources the old folder name, so the link Tend -> Keel has to stay until Disconnect or the
    /// next Connect replaces it.
    public func usesOldNames() -> Bool {
        if legacyFishFileIsOurs() { return true }
        for path in ShellHookRules.allFiles(home: paths.home) {
            guard path != ShellHookRules.fishFile(home: paths.home),
                  let text = readText(resolved(path)) else { continue }
            if ShellHookRules.hasLegacyBlock(text) { return true }
        }
        return false
    }

    /// True when a NEW terminal of `shell` would source Keel's file: a Keel block in a file that shell
    /// reads, or a line the user added by hand (fish: also in config.fish). Unlike `state()` this
    /// looks only at the current shell's files, so a block left in another shell's file does not count.
    /// zsh with a custom ZDOTDIR counts only when that folder is known from the environment.
    public func follows(shell: ShellKind) -> Bool {
        switch shell {
        case .other:
            return false
        case .fish:
            if fishFileIsOurs(at: resolved(ShellHookRules.fishFile(home: paths.home))) { return true }
            if legacyFishFileIsOurs() { return true }
            return fileHasHook(paths.home + "/.config/fish/config.fish")
        case .zsh:
            var files = targets(for: .zsh)
            if zdotdirSource() != nil {
                guard let folder = environment["ZDOTDIR"], !folder.isEmpty else { return false }
                files = [folder + "/.zshrc"]
            }
            return files.contains { fileHasHook($0) }
        case .bash:
            return targets(for: .bash).contains { fileHasHook($0) }
        }
    }

    private func fileHasHook(_ path: String) -> Bool {
        guard let text = readText(resolved(path)) else { return false }
        return ShellHookRules.state(of: text) == .present || ShellHookRules.hasManualLine(text)
    }

    /// Where ZDOTDIR is set, as words for a message ("~/.zshenv"), or nil when it is not set. When it
    /// is, zsh reads its startup files from that folder and not from ~/, so a block in ~/.zshrc would
    /// do nothing. Looks at this app's environment, then ~/.zshenv, ~/.zprofile and /etc/zshenv.
    public func zdotdirSource() -> String? {
        if let value = environment["ZDOTDIR"], !value.isEmpty { return "the environment" }
        var files = [paths.home + "/.zshenv", paths.home + "/.zprofile"]
        if !systemZshenv.isEmpty { files.append(systemZshenv) }
        for path in files {
            guard let text = readText(resolved(path)) else { continue }
            if ShellHookRules.setsZdotdir(text) { return displayPath(path) }
        }
        return nil
    }

    /// Where the user's own lines set CLAUDE_CONFIG_DIR or CODEX_HOME in the files Connect would edit
    /// (fish: config.fish), one entry per file that does. In zsh and bash Keel's block is appended at
    /// the end, so it wins over such a line; fish reads config.fish AFTER conf.d, so there the user's
    /// line wins. The confirm card says which.
    public func userExports(for shell: ShellKind) -> [ShellHookUserExport] {
        var files: [String] = []
        switch shell {
        case .fish: files = [paths.home + "/.config/fish/config.fish"]
        case .zsh, .bash: files = targets(for: shell)
        case .other: files = []
        }
        var found: [ShellHookUserExport] = []
        for path in files {
            guard let text = readText(resolved(path)) else { continue }
            let names = ShellHookRules.userExportNames(in: text)
            if !names.isEmpty { found.append(ShellHookUserExport(path: displayPath(path), names: names)) }
        }
        return found
    }

    /// One file to look at for `userLinesThatWin`.
    private struct LaterFile {
        var path: String
        /// The shell reads the whole file after Keel's line (see `ShellHookRules.namesSetAfterHook`).
        var hookRunsFirst: Bool
        /// Only a variable that `env` clears counts (fish's universal variables: Keel's global value hides
        /// one, but `set -e -g` leaves it in place, so it shows again).
        var onlyCleared: Bool
    }

    /// The user's own lines that a new terminal of `shell` runs AFTER Keel's line and that set a folder variable of
    /// `env`, one entry per file: those lines win, so new terminals keep the user's value instead of the account's.
    /// Keel never edits them; the switch toast says so. zsh: lines after Keel's block in ~/.zshrc, and ~/.zlogin (a
    /// login shell, which is what Terminal, iTerm2 and Ghostty start, reads it after ~/.zshrc). bash: lines after
    /// the block in each file it is in. fish: config.fish (read after conf.d), and an exported universal variable in
    /// fish_variables when `env` clears that variable. Empty for another shell, and for zsh with a custom ZDOTDIR
    /// (Keel cannot tell which files zsh then reads).
    public func userLinesThatWin(shell: ShellKind, env: AccountEnvironment) -> [ShellHookUserExport] {
        let names = env.folderVariables.map { $0.name }
        let cleared = Set(env.folderVariables.filter { $0.value == nil }.map { $0.name })
        var files: [LaterFile] = []
        switch shell {
        case .other:
            return []
        case .zsh:
            if zdotdirSource() != nil { return [] }
            files = targets(for: .zsh).map { LaterFile(path: $0, hookRunsFirst: false, onlyCleared: false) }
            files.append(LaterFile(path: paths.home + "/.zlogin", hookRunsFirst: true, onlyCleared: false))
        case .bash:
            files = targets(for: .bash).map { LaterFile(path: $0, hookRunsFirst: false, onlyCleared: false) }
        case .fish:
            files = [LaterFile(path: paths.home + "/.config/fish/config.fish", hookRunsFirst: true, onlyCleared: false),
                     LaterFile(path: paths.home + "/.config/fish/fish_variables", hookRunsFirst: true, onlyCleared: true)]
        }
        var found: [ShellHookUserExport] = []
        for file in files {
            guard let text = readText(resolved(file.path)) else { continue }
            var hits = ShellHookRules.namesSetAfterHook(in: text, watched: names, hookRunsFirst: file.hookRunsFirst)
            if file.onlyCleared { hits = hits.filter { cleared.contains($0) } }
            if !hits.isEmpty { found.append(ShellHookUserExport(path: displayPath(file.path), names: hits)) }
        }
        return found
    }

    /// The backup file for `path`: right next to it (a symlink is not followed). An older backup
    /// (`.tend-backup`, from before v0.9.0) is the one returned when only that exists.
    public static func backupPath(forFile path: String) -> String {
        BackupFiles.allPaths(forFile: path).first { FileManager.default.fileExists(atPath: $0) }
            ?? BackupFiles.path(forFile: path)
    }

    /// True when the backup for `path` exists, under either name.
    public func backupExists(forFile path: String) -> Bool {
        BackupFiles.exists(forFile: path)
    }

    /// "/Users/me/.zshrc" as "~/.zshrc".
    public func displayPath(_ path: String) -> String {
        if path.hasPrefix(paths.home + "/") { return "~" + String(path.dropFirst(paths.home.count)) }
        return path
    }

    // MARK: - Connect

    /// The files Connect would edit or create for `shell` (the confirm card lists them).
    public func targets(for shell: ShellKind) -> [String] {
        ShellHookRules.targetFiles(for: shell, home: paths.home,
                                   exists: { FileManager.default.fileExists(atPath: $0) })
    }

    /// Adds the hook for `shell`. Returns the files that changed (empty when it was already there).
    @discardableResult
    public func connect(shell: ShellKind) throws -> [String] {
        switch shell {
        case .other:
            throw AccountError.shellUnsupported
        case .fish:
            let path = ShellHookRules.fishFile(home: paths.home)
            try UserFileGuard.checkNotDanglingLink(path)
            try UserFileEdit.run(lockPath: lockPath) {
                let existing = resolved(path)
                let (data, stamp) = try UserFileGuard.readData(existing.path)
                if data != nil && !fishFileIsOurs(at: existing) {
                    throw AccountError.writeFailed("\(path) already exists and was not made by Keel")
                }
                // The real file (a link into a dotfiles folder stays a link).
                try write(ShellHookRules.fishFileContent(), to: existing, expecting: stamp)
            }
            // The file Tend wrote would source the same account file a second time.
            if legacyFishFileIsOurs() { try? fm.removeItem(atPath: ShellHookRules.legacyFishFile(home: paths.home)) }
            return [path]
        case .zsh, .bash:
            if shell == .zsh, let source = zdotdirSource() {
                throw AccountError.customZdotdir(source)
            }
            let targets = ShellHookRules.targetFiles(for: shell, home: paths.home,
                                                     exists: { FileManager.default.fileExists(atPath: $0) })
            var changed: [String] = []
            for path in targets {
                if try UserFileEdit.run(lockPath: lockPath, { try addBlock(toPath: path) }) { changed.append(path) }
            }
            return changed
        }
    }

    private func addBlock(toPath path: String) throws -> Bool {
        // A link to a file that is gone: refused, never replaced by a plain file.
        try UserFileGuard.checkNotDanglingLink(path)
        let url = resolved(path)
        let (data, stamp) = try UserFileGuard.readData(url.path)
        let existed = data != nil
        var original = ""
        if let data = data {
            guard let text = String(data: data, encoding: .utf8) else {
                throw AccountError.unreadable(path)
            }
            original = text
        }
        switch ShellHookRules.state(of: original) {
        case .present:
            // A block from before v0.9.0 gets the new markers and source line, in place. Its backup (if
            // the file had one) already exists, so no new one is made.
            guard ShellHookRules.hasLegacyBlock(original) else { return false }
            try write(ShellHookRules.upgradeLegacy(in: original), to: url, expecting: stamp)
            return true
        case .damaged: throw AccountError.damagedBlock(path)
        case .absent: break
        }
        // A read-only, locked or hard-linked file: refused before the backup is made.
        try UserFileGuard.checkWritable(url.path)
        // The backup comes first. If it cannot be made, nothing is changed.
        if existed {
            // Next to the path the shell reads, not next to the real file behind a symlink.
            let backup = URL(fileURLWithPath: BackupFiles.path(forFile: path))
            if !BackupFiles.exists(forFile: path) {
                do {
                    try fm.copyItem(at: url, to: backup)
                } catch {
                    throw AccountError.writeFailed("could not save a backup of \(path) first (\(error.localizedDescription))")
                }
            }
        }
        try write(ShellHookRules.insert(into: original), to: url, expecting: stamp)
        return true
    }

    // MARK: - Disconnect

    /// Removes the hook from every file that has it. The backups stay. Returns the files that changed.
    @discardableResult
    public func disconnect() throws -> [String] {
        var changed: [String] = []
        let fishPath = ShellHookRules.fishFile(home: paths.home)
        for path in ShellHookRules.allFiles(home: paths.home) {
            if path == fishPath {
                if try removeFishFile(at: path) { changed.append(path) }
                continue
            }
            if try UserFileEdit.run(lockPath: lockPath, { try removeBlock(fromPath: path) }) { changed.append(path) }
        }
        let legacyFish = ShellHookRules.legacyFishFile(home: paths.home)
        if legacyFishFileIsOurs() {
            do {
                try fm.removeItem(atPath: legacyFish)
            } catch {
                throw AccountError.writeFailed(error.localizedDescription)
            }
            changed.append(legacyFish)
        }
        return changed
    }

    /// What Disconnect would do right now, file by file, without changing anything. It uses the same
    /// checks as `disconnect()`, so the confirm card lists exactly the files that will be edited or
    /// deleted. (A file can change between the card and the click; `disconnect()` checks again.)
    public func disconnectPlan() -> [ShellHookDisconnectStep] {
        var plan: [ShellHookDisconnectStep] = []
        let fishPath = ShellHookRules.fishFile(home: paths.home)
        for path in ShellHookRules.allFiles(home: paths.home) {
            if path == fishPath {
                if fishFileIsOurs(at: URL(fileURLWithPath: path)) {
                    plan.append(ShellHookDisconnectStep(path: path, deletes: true, isKeelFile: true))
                }
                continue
            }
            guard let text = readText(resolved(path)), ShellHookRules.state(of: text) == .present else { continue }
            plan.append(ShellHookDisconnectStep(path: path, deletes: onlyHoldsKeelBlock(path: path, text: text)))
        }
        if legacyFishFileIsOurs() {
            plan.append(ShellHookDisconnectStep(path: ShellHookRules.legacyFishFile(home: paths.home),
                                                deletes: true, isKeelFile: true))
        }
        return plan
    }

    /// True when Keel made this file at Connect (no backup exists) and it holds exactly what Keel
    /// writes into a new file, byte for byte. A file with anything else in it, even only blank
    /// lines, is edited, never deleted.
    private func onlyHoldsKeelBlock(path: String, text: String) -> Bool {
        guard !backupExists(forFile: path) else { return false }
        // Exactly the block Keel writes into a new file, or the one Tend wrote before v0.9.0.
        return text == ShellHookRules.insert(into: "")
            || text == ShellHookRules.legacyBlockText()
    }

    private func removeBlock(fromPath path: String) throws -> Bool {
        let url = resolved(path)
        guard case .file(let data, let stamp) = UserFileGuard.read(url.path),
              let text = String(data: data, encoding: .utf8),
              ShellHookRules.state(of: text) == .present else { return false }
        let updated = ShellHookRules.remove(from: text)
        if onlyHoldsKeelBlock(path: path, text: text) {
            // Keel made this file at Connect (there was nothing to back up) and it holds exactly what
            // Keel wrote into a new file, byte for byte: remove it instead of leaving an empty file.
            // A file with anything else in it, even only blank lines, is edited, never deleted.
            try UserFileGuard.checkUnchanged(url.path, since: stamp)
            do {
                try fm.removeItem(at: url)
            } catch {
                throw AccountError.writeFailed(error.localizedDescription)
            }
            return true
        }
        try write(updated, to: url, expecting: stamp)
        return true
    }

    private func removeFishFile(at path: String) throws -> Bool {
        let url = URL(fileURLWithPath: path)
        guard fishFileIsOurs(at: url) else { return false }
        do {
            try fm.removeItem(at: url)
        } catch {
            throw AccountError.writeFailed(error.localizedDescription)
        }
        return true
    }

    // MARK: - File helpers

    /// Keel's lock file: one edit of a user's file at a time, across copies of Keel (FileLock).
    private var lockPath: String { FileLock.path(supportDir: paths.supportDir) }

    /// Where the file really is (symlinks followed), so a dotfiles link is kept.
    private func resolved(_ path: String) -> URL {
        URL(fileURLWithPath: path).resolvingSymlinksInPath()
    }

    /// The file as text; nil when it is missing, is not UTF-8 text, or is not a file Keel reads (a pipe, a file
    /// over 8 MB: see UserFileGuard).
    private func readText(_ url: URL) -> String? {
        guard case .file(let data, _) = UserFileGuard.read(url.path) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func fishFileIsOurs(at url: URL) -> Bool {
        guard let text = readText(url) else { return false }
        return text.hasPrefix(ShellHookRules.fishFileMarker)
    }

    /// The fish file an older version (Tend) wrote, when it is still there and still starts with its marker.
    private func legacyFishFileIsOurs() -> Bool {
        let url = URL(fileURLWithPath: ShellHookRules.legacyFishFile(home: paths.home))
        guard let text = readText(url) else { return false }
        return text.hasPrefix(ShellHookRules.legacyFishFileMarker)
    }

    /// Atomic write that keeps the file's permissions (0644 for a new file) and makes the folder
    /// first when needed (~/.config/fish/conf.d). Refused for a read-only, locked or hard-linked file, and redone
    /// from a fresh read (`UserFileEdit.run`) when the file is no longer what was read (`stamp`; nil: no file).
    private func write(_ text: String, to url: URL, expecting stamp: FileStamp?) throws {
        try UserFileGuard.checkWritable(url.path)
        try UserFileGuard.checkUnchanged(url.path, since: stamp)
        let existing = (try? fm.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber
        do {
            try fm.createDirectory(atPath: url.deletingLastPathComponent().path, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: existing?.intValue ?? 0o644], ofItemAtPath: url.path)
        } catch {
            throw AccountError.writeFailed(error.localizedDescription)
        }
    }
}
