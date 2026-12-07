// BackupService.swift
// Layer: KeelCore / Core / services (file IO around the pure BackupRules, BackupFilters and BackupManifest).
// Makes one snapshot backup in `~/Library/Application Support/Keel/Backups/<yyyy-MM-dd HH.mm.ss>/`:
//   1. a new `.in-progress-<random>` folder (0700) inside Backups;
//   2. every item of `BackupRules.plan` that exists is read (links followed: a dotfiles setup is backed up from
//      the real file, and the manifest records the real path), filtered (secret values replaced) and written
//      there (atomic writes, files 0600, folders 0700). A file that cannot be read is listed under "skipped"
//      with the reason; it never stops the backup. Shell startup files are only fingerprinted;
//   3. manifest.json and README.txt;
//   4. the folder is renamed to its final name, so a backup that is there is always complete;
//   5. automatic backups past the newest ten are deleted, each through `BackupRules.refusal` (only a backup folder
//      directly inside Backups, never a link).
// Nothing is ever written outside the Backups folder, and a sign-in, a transcript or a log is never read
// (BackupRules.isLeftOut). A failure in steps 1, 2 (a write), 3 or 4 throws `BackupError` and leaves no backup.
// Blocking: run it on a background queue (the app runs every backup off the main thread, the first-launch one included).
import Foundation
import Darwin
import CryptoKit

public final class BackupService {
    /// One backup at a time in this process: Connect (action queue), the app's own backups and the hook updates
    /// (work queue) may ask at the same moment.
    private static let lock = NSLock()

    private let paths: Paths
    private let keelVersion: String
    private let fm = FileManager.default

    public init(paths: Paths = .standard, keelVersion: String) {
        self.paths = paths
        self.keelVersion = keelVersion
    }

    public var backupsDir: String { paths.backupsDir }

    // MARK: - Looking (cheap: folder names only)

    /// The names of the finished backups, oldest first.
    func backupNames() -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: backupsDir)) ?? []
        return names.filter { BackupRules.isBackupFolderName($0) }.sorted()
    }

    /// True once any backup exists (the first-launch backup is made only while this is false).
    public var hasAnyBackup: Bool { !backupNames().isEmpty }

    /// The newest backup folder, by the time in its name.
    public func newestBackup() -> (path: String, when: Date)? {
        var best: (path: String, when: Date)? = nil
        for name in backupNames() {
            guard let when = BackupRules.date(fromFolderName: name) else { continue }
            if let current = best, current.when > when { continue }
            best = (path: backupsDir + "/" + name, when: when)
        }
        return best
    }

    /// manifest.json of a backup folder, nil when it is missing or cannot be read.
    public func manifest(inFolder folder: String) -> BackupManifest? {
        guard case .data(let data) = Self.readRegular(folder + "/" + BackupRules.manifestName, maxBytes: 16 * 1024 * 1024) else {
            return nil
        }
        return BackupManifest.decode(data)
    }

    /// Every Claude and Codex folder Keel knows: the accounts in config.json (read without changing anything),
    /// the folders discovery finds (~/.claude, ~/.claude-*, ~/.codex, ~/.codex-*, $CODEX_HOME) and the extra ones
    /// the caller names. Only folders that exist. Safe on any queue.
    public func knownFolders(extraClaudeDirs: [String] = [], extraCodexDirs: [String] = []) -> BackupFolders {
        var claude: [String] = []
        var codex: [String] = []
        if let data = fm.contents(atPath: paths.configFile),
           let config = try? JSONDecoder().decode(Config.self, from: data) {
            claude += config.accounts.map { $0.claudeDir }
            codex += config.accounts.compactMap { $0.codexHome }
        }
        claude += extraClaudeDirs
        let found = ProfileDiscovery(paths: paths).discover(extraDirs: claude, config: Config(), isConnected: { _ in false })
        codex += AccountDiscovery(paths: paths).codexFolders()
        codex.append(paths.codexHome)
        codex += extraCodexDirs
        let codexDirs = BackupRules.uniqueFolders(codex).filter { isFolder($0) }
        return BackupFolders(claudeDirs: found.map { $0.dir }, codexDirs: codexDirs)
    }

    // MARK: - Making a backup

    /// Makes a backup unless the newest one already holds the Claude folder `claudeFolder` exactly as it is now
    /// (`BackupRules.holdsUnchanged`); then that one is returned with `reused` true. For the automatic backups
    /// before Keel edits one folder's settings.
    @discardableResult
    public func backUp(reason: BackupReason, claudeFolder: String, folders: BackupFolders, now: Date = Date()) throws -> BackupResult {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let newest = newestBackup(), let manifest = self.manifest(inFolder: newest.path) {
            var current: [String: String] = [:]
            for name in BackupRules.claudeFileNames {
                let path = ProfileDiscovery.normalize(claudeFolder) + "/" + name
                if case .data(let data) = Self.readRegular(path, maxBytes: BackupRules.fileCapBytes) {
                    current[path] = Self.sha256(data)
                }
            }
            if BackupRules.holdsUnchanged(manifest, folder: claudeFolder, fileNames: BackupRules.claudeFileNames,
                                          current: current) {
                return BackupResult(folder: newest.path, when: manifest.when, fileCount: manifest.files.count,
                                    skippedCount: manifest.skipped.count, reused: true)
            }
        }
        var withFolder = folders
        withFolder.claudeDirs.append(claudeFolder)
        return try makeBackup(reason: reason, folders: withFolder, now: now)
    }

    /// The same for one Codex folder, before Keel edits its hooks.json: one Session limits change can touch several
    /// Codex folders, and each would otherwise make a full backup of its own.
    @discardableResult
    public func backUp(reason: BackupReason, codexFolder: String, folders: BackupFolders, now: Date = Date()) throws -> BackupResult {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let newest = newestBackup(), let manifest = self.manifest(inFolder: newest.path) {
            var current: [String: String] = [:]
            for name in BackupRules.codexFileNames {
                let path = ProfileDiscovery.normalize(codexFolder) + "/" + name
                if case .data(let data) = Self.readRegular(path, maxBytes: BackupRules.fileCapBytes) {
                    current[path] = Self.sha256(data)
                }
            }
            if BackupRules.holdsUnchanged(manifest, folder: codexFolder, fileNames: BackupRules.codexFileNames,
                                          current: current) {
                return BackupResult(folder: newest.path, when: manifest.when, fileCount: manifest.files.count,
                                    skippedCount: manifest.skipped.count, reused: true)
            }
        }
        var withFolder = folders
        withFolder.codexDirs.append(codexFolder)
        return try makeBackup(reason: reason, folders: withFolder, now: now)
    }

    /// Makes a backup of `folders` unless the newest one already holds every one of them exactly as it is now (each
    /// Claude folder's and each Codex folder's single files, compared as the two methods above compare one folder);
    /// then that one is returned with `reused` true. For the setup's "Back up now": right after the first-launch backup
    /// it would only repeat it.
    @discardableResult
    public func backUpUnlessHeld(reason: BackupReason, folders: BackupFolders, now: Date = Date()) throws -> BackupResult {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let newest = newestBackup(), let manifest = self.manifest(inFolder: newest.path) {
            var checks: [(dir: String, names: Set<String>)] = []
            for dir in BackupRules.uniqueFolders(folders.claudeDirs) {
                checks.append((dir: dir, names: BackupRules.claudeFileNames))
            }
            for dir in BackupRules.uniqueFolders(folders.codexDirs) {
                checks.append((dir: dir, names: BackupRules.codexFileNames))
            }
            let held = checks.allSatisfy { check in
                BackupRules.holdsUnchanged(manifest, folder: check.dir, fileNames: check.names,
                                           current: currentHashes(of: check.dir, fileNames: check.names))
            }
            if held {
                return BackupResult(folder: newest.path, when: manifest.when, fileCount: manifest.files.count,
                                    skippedCount: manifest.skipped.count, reused: true)
            }
        }
        return try makeBackup(reason: reason, folders: folders, now: now)
    }

    /// The SHA-256 of each of `fileNames` that is a plain file in `folder` now (keyed by its path).
    private func currentHashes(of folder: String, fileNames: Set<String>) -> [String: String] {
        var current: [String: String] = [:]
        for name in fileNames {
            let path = ProfileDiscovery.normalize(folder) + "/" + name
            if case .data(let data) = Self.readRegular(path, maxBytes: BackupRules.fileCapBytes) {
                current[path] = Self.sha256(data)
            }
        }
        return current
    }

    /// Makes a new backup of everything in `folders` (and ~/.claude.json and the shell files' fingerprints).
    @discardableResult
    public func backUp(reason: BackupReason, folders: BackupFolders, now: Date = Date()) throws -> BackupResult {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return try makeBackup(reason: reason, folders: folders, now: now)
    }

    /// What one backup collected.
    private struct Collected {
        var files: [BackupManifestFile] = []
        var fingerprints: [BackupManifestFingerprint] = []
        var skipped: [BackupManifestSkip] = []
    }

    /// Call with `lock` held.
    private func makeBackup(reason: BackupReason, folders: BackupFolders, now: Date) throws -> BackupResult {
        try prepareBackupsFolder()
        removeOldUnfinished(now: now)
        let temp = backupsDir + "/" + BackupRules.inProgressPrefix + UUID().uuidString
        do {
            try fm.createDirectory(atPath: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch {
            throw BackupError.failed("Keel could not make a folder in Backups (\(error.localizedDescription))")
        }
        do {
            let claude = BackupRules.uniqueFolders(folders.claudeDirs)
            let codex = BackupRules.uniqueFolders(folders.codexDirs)
            var collected = Collected()
            for item in BackupRules.plan(folders: BackupFolders(claudeDirs: claude, codexDirs: codex), home: paths.home) {
                try save(item, into: temp, collected: &collected)
            }
            let manifest = BackupManifest(when: now, reason: reason, keelVersion: keelVersion, folders: claude + codex,
                                          files: collected.files, fingerprints: collected.fingerprints,
                                          skipped: collected.skipped)
            try write(try manifest.encoded(), to: BackupRules.manifestName, in: temp)
            try write(Data(manifest.readme(home: paths.home).utf8), to: BackupRules.readmeName, in: temp)
            let name = BackupRules.folderName(for: now, taken: Set(backupNames()))
            let finished = backupsDir + "/" + name
            try fm.moveItem(atPath: temp, toPath: finished)
            prune()
            return BackupResult(folder: finished, when: now, fileCount: collected.files.count,
                                skippedCount: collected.skipped.count, reused: false)
        } catch {
            removeGuarded(temp)
            if let known = error as? BackupError { throw known }
            throw BackupError.failed("Keel could not write the backup (\(error.localizedDescription))")
        }
    }

    /// Creates the Backups folder (0700) and checks that it is a real folder, not a link to somewhere else.
    private func prepareBackupsFolder() throws {
        do {
            try paths.ensureSupportDirs()
            try fm.createDirectory(atPath: backupsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            throw BackupError.failed("Keel could not make its Backups folder (\(error.localizedDescription))")
        }
        // attributesOfItem describes a link itself: a link in Keel's own folder is never written (or chmod-ed) through.
        let type = (try? fm.attributesOfItem(atPath: backupsDir))?[.type] as? FileAttributeType
        guard type == .typeDirectory else {
            throw BackupError.failed("the Backups folder in Keel's folder is not a plain folder")
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backupsDir)
    }

    // MARK: - One item

    private func save(_ item: BackupItem, into root: String, collected: inout Collected) throws {
        // Nothing there (not even a link): nothing to back up.
        guard (try? fm.attributesOfItem(atPath: item.source)) != nil else { return }
        guard let real = Self.realPath(item.source) else {
            collected.skipped.append(BackupManifestSkip(original: item.source, why: "a link to something that is gone"))
            return
        }
        let link: String? = real == item.source ? nil : real
        switch item.kind {
        case .file(let filter):
            let cap = filter == .claudeState ? BackupRules.claudeStateCapBytes : BackupRules.fileCapBytes
            guard let data = readForBackup(item.source, cap: cap, collected: &collected) else { return }
            let hash = Self.sha256(data)
            let filtered = BackupFilters.apply(filter, to: data)
            guard let out = filtered.data else {
                collected.skipped.append(BackupManifestSkip(original: item.source, why: filtered.note ?? "Left out", sha256: hash))
                return
            }
            try write(out, to: item.saved, in: root)
            collected.files.append(BackupManifestFile(original: item.source, saved: item.saved, bytes: out.count,
                                                      link: link, note: filtered.note, sha256: hash))
        case .fingerprint:
            guard let data = readForBackup(item.source, cap: BackupRules.fileCapBytes, collected: &collected) else { return }
            collected.fingerprints.append(BackupManifestFingerprint(original: item.source, bytes: data.count,
                                                                    sha256: Self.sha256(data)))
        case .folder:
            try saveFolder(item, into: root, collected: &collected)
        case .jsonLists:
            let names = ((try? fm.contentsOfDirectory(atPath: item.source)) ?? []).sorted()
            for name in names where name.lowercased().hasSuffix(".json") && !BackupRules.isLeftOut(name: name) {
                let path = item.source + "/" + name
                guard case .data(let data) = Self.readRegular(path, maxBytes: BackupRules.jsonListCapBytes) else { continue }
                let filtered = BackupFilters.apply(.jsonSecrets, to: data)
                guard let out = filtered.data else { continue }
                let saved = item.saved + "/" + name
                try write(out, to: saved, in: root)
                let real = Self.realPath(path)
                collected.files.append(BackupManifestFile(original: path, saved: saved, bytes: out.count,
                                                          link: real == path ? nil : real, note: filtered.note,
                                                          sha256: Self.sha256(data)))
            }
        }
    }

    /// The bytes of a file for the backup, or nil after noting why it was skipped.
    private func readForBackup(_ path: String, cap: Int, collected: inout Collected) -> Data? {
        switch Self.readRegular(path, maxBytes: cap) {
        case .data(let data):
            return data
        case .tooBig:
            collected.skipped.append(BackupManifestSkip(original: path, why: "larger than \(cap / (1024 * 1024)) MB, so it was left out"))
        case .notPlain:
            collected.skipped.append(BackupManifestSkip(original: path, why: "not a plain file"))
        case .unreadable:
            collected.skipped.append(BackupManifestSkip(original: path, why: "Keel could not read it"))
        }
        return nil
    }

    /// commands/, agents/, skills/, output-styles/, prompts/: every file (links followed, loops cut), or nothing
    /// with the reason when the folder holds more than the cap.
    private func saveFolder(_ item: BackupItem, into root: String, collected: inout Collected) throws {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: item.source, isDirectory: &isDir), isDir.boolValue else {
            collected.skipped.append(BackupManifestSkip(original: item.source, why: "not a folder"))
            return
        }
        var walk = FolderWalk()
        walkFolder(item.source, relative: "", depth: 0, walk: &walk)
        if let problem = walk.problem {
            collected.skipped.append(BackupManifestSkip(original: item.source, why: problem))
            return
        }
        for entry in walk.found {
            guard case .data(let data) = Self.readRegular(entry.path, maxBytes: BackupRules.folderCapBytes) else {
                collected.skipped.append(BackupManifestSkip(original: entry.path, why: "Keel could not read it"))
                continue
            }
            let saved = item.saved + "/" + entry.relative
            try write(data, to: saved, in: root)
            let real = Self.realPath(entry.path)
            collected.files.append(BackupManifestFile(original: entry.path, saved: saved, bytes: data.count,
                                                      link: real == entry.path ? nil : real, sha256: Self.sha256(data)))
        }
    }

    private struct FolderWalk {
        var found: [(relative: String, path: String)] = []
        var total = 0
        var visited = Set<String>()
        var problem: String?
    }

    private func walkFolder(_ dir: String, relative: String, depth: Int, walk: inout FolderWalk) {
        guard walk.problem == nil, depth <= BackupRules.maxDepth else { return }
        // A folder reached twice through links (a loop) is read once.
        guard let real = Self.realPath(dir), walk.visited.insert(real).inserted else { return }
        let names = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted()
        for name in names where !BackupRules.isLeftOut(name: name) {
            let path = dir + "/" + name
            let childRelative = relative.isEmpty ? name : relative + "/" + name
            // The real file behind any link; a broken link has none and is passed over.
            guard let target = Self.realPath(path), let attributes = try? fm.attributesOfItem(atPath: target),
                  let type = attributes[.type] as? FileAttributeType else { continue }
            if type == .typeDirectory {
                walkFolder(path, relative: childRelative, depth: depth + 1, walk: &walk)
                if walk.problem != nil { return }
            } else if type == .typeRegular {
                walk.total += (attributes[.size] as? NSNumber)?.intValue ?? 0
                walk.found.append((relative: childRelative, path: path))
                if walk.total > BackupRules.folderCapBytes {
                    walk.problem = "over \(BackupRules.folderCapBytes / (1024 * 1024)) MB in total, so it was left out"
                    return
                }
                if walk.found.count > BackupRules.folderCapFiles {
                    walk.problem = "more than \(BackupRules.folderCapFiles) files, so it was left out"
                    return
                }
            }
        }
    }

    // MARK: - Writing (inside the backup folder only)

    /// Writes `data` to `relative` inside `root` (atomic, 0600), making the folders on the way (0700). A path that
    /// could leave `root` is refused.
    private func write(_ data: Data, to relative: String, in root: String) throws {
        guard BackupRules.isSafeRelativePath(relative) else {
            throw BackupError.failed("a file name Keel cannot use (\(relative))")
        }
        let parts = relative.components(separatedBy: "/")
        var dir = root
        for part in parts.dropLast() {
            dir += "/" + part
            var isDir: ObjCBool = false
            if !fm.fileExists(atPath: dir, isDirectory: &isDir) {
                try fm.createDirectory(atPath: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            }
        }
        let path = root + "/" + relative
        try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    // MARK: - Pruning

    /// Deletes the automatic backups past the newest `BackupRules.keepAutomatic`. Failures are ignored: a backup
    /// that stays is harmless.
    private func prune() {
        let listings = backupNames().map { (name: String) -> BackupListing in
            let manifest = self.manifest(inFolder: self.backupsDir + "/" + name)
            return BackupListing(name: name, when: manifest?.when ?? BackupRules.date(fromFolderName: name),
                                 pruned: manifest?.isPruned)
        }
        for name in BackupRules.toPrune(listings) {
            removeGuarded(backupsDir + "/" + name)
        }
    }

    /// An unfinished backup older than an hour was left by a Keel that quit in the middle: it goes.
    private func removeOldUnfinished(now: Date) {
        for name in (try? fm.contentsOfDirectory(atPath: backupsDir)) ?? [] where name.hasPrefix(BackupRules.inProgressPrefix) {
            let path = backupsDir + "/" + name
            let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            if let modified = modified, now.timeIntervalSince(modified) > 3600 { removeGuarded(path) }
        }
    }

    /// Deletes a backup folder, only when `BackupRules.refusal` allows the path and it is a real folder (a link
    /// is never followed or deleted through).
    private func removeGuarded(_ path: String) {
        guard BackupRules.refusal(forDeleting: path, backupsDir: backupsDir) == nil else { return }
        guard let attributes = try? fm.attributesOfItem(atPath: path),
              (attributes[.type] as? FileAttributeType) == .typeDirectory else { return }
        try? fm.removeItem(atPath: path)
    }

    // MARK: - Small helpers

    private func isFolder(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    /// `realpath(3)`: every link resolved. nil when the path (or a link's target) does not exist.
    static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    enum ReadOutcome {
        case data(Data)
        case tooBig
        case notPlain
        case unreadable
    }

    /// A plain file of at most `maxBytes`, links followed. Opened with O_NONBLOCK and checked on the open descriptor,
    /// so a pipe in its place is never waited on.
    static func readRegular(_ path: String, maxBytes: Int) -> ReadOutcome {
        let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return .unreadable }
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            Darwin.close(fd)
            return .unreadable
        }
        guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            Darwin.close(fd)
            return .notPlain
        }
        if Int(info.st_size) > maxBytes {
            Darwin.close(fd)
            return .tooBig
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)   // closes `fd` when it goes
        let chunk: Data?
        do { chunk = try handle.read(upToCount: maxBytes + 1) } catch { return .unreadable }
        let data = chunk ?? Data()
        return data.count <= maxBytes ? .data(data) : .tooBig
    }
}
