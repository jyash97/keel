// BackupRules.swift
// Layer: KeelCore / Core / rules (pure: no files, no clock).
// Snapshot backups in Keel's own folder, `~/Library/Application Support/Keel/Backups/<yyyy-MM-dd HH.mm.ss>/`.
// They sit next to the one-time `<file>.keel-backup` copies (BackupFiles), which stay as they are. This file
// decides, without touching the disk:
//   - WHY a backup is made (`BackupReason`: first launch, before connecting, disconnecting or updating Keel's hooks
//     in a folder, before adding an account, before Use everywhere, or because you asked) and whether it is pruned
//     (automatic ones) or kept (the first-launch one and the ones you asked for);
//   - WHAT goes in (`plan`): settings-type files only. For every Claude folder: settings.json, CLAUDE.md,
//     keybindings.json, and the folders commands/, agents/, skills/, output-styles/ and the small json lists in
//     plugins/; ~/.claude.json; for every Codex folder: config.toml, hooks.json, AGENTS.md and prompts/. Never a
//     sign-in (.credentials.json, auth.json, the Keychain), a transcript (projects/, history.jsonl, the prompt
//     history in .claude.json), a log or a file named for a key (`isLeftOut`). BackupFilters replaces secret values in the files that can
//     hold them. The shell startup files Keel can edit are NOT copied (they often export keys, and Keel's edit
//     there is an exact, removable block): the manifest keeps their size and SHA-256 only, so a later change shows;
//   - WHERE each file goes inside the backup (`claude/<folder name>/settings.json`, `home/.claude.json`,
//     `codex/<folder name>/config.toml`), so a person can find the file and copy it back;
//   - the folder NAMES, which backups are PRUNED (the newest `keepAutomatic` automatic ones stay, yours always
//     stay) and the GUARD that every delete passes (only a backup folder directly inside Backups).
// BackupService does the file work. Read README.txt in any backup for how to restore by hand.
import Foundation

/// Why a backup was made. `why` is written to manifest.json and README.txt.
public enum BackupReason: Equatable {
    /// Once, the first time a Keel with backups starts, before it changes any file.
    case firstLaunch
    /// Before Keel first edits a folder's settings ("Show limits and status"). The folder as the screen shows it.
    case beforeConnecting(folder: String)
    /// Before "Show limits and status" is turned off and Keel takes its entries out of a folder's settings.
    case beforeDisconnecting(folder: String)
    /// Before Keel changes its own entries in a folder's settings on its own (new hooks after an update, the
    /// pause guard, permission prompts, the rename from Tend).
    case beforeUpdatingHooks(folder: String)
    /// Before Add account (or adding a folder Keel found) creates or links anything.
    case beforeAddingAccount
    /// Before a Use everywhere change makes or removes skill links.
    case beforeUseEverywhere
    /// "Back up now" in Settings.
    case manual

    /// "first launch", "before connecting ~/.claude-work", "before adding an account", "you asked".
    public var why: String {
        switch self {
        case .firstLaunch: return "first launch"
        case .beforeConnecting(let folder): return "before connecting " + folder
        case .beforeDisconnecting(let folder): return "before disconnecting " + folder
        case .beforeUpdatingHooks(let folder): return "before updating Keel's hooks in " + folder
        case .beforeAddingAccount: return "before adding an account"
        case .beforeUseEverywhere: return "before Use everywhere"
        case .manual: return "you asked"
        }
    }

    /// Automatic backups are pruned to the newest `BackupRules.keepAutomatic`. One you asked for is never deleted,
    /// and neither is the first-launch one: it is the only copy from before Keel changed anything, and a run of
    /// automatic backups must never push it out.
    public var isPruned: Bool {
        switch self {
        case .manual, .firstLaunch: return false
        default: return true
        }
    }
}

/// The Claude and Codex folders a backup looks at (accounts and folders Keel found). Absolute paths.
public struct BackupFolders: Equatable {
    public var claudeDirs: [String]
    public var codexDirs: [String]

    public init(claudeDirs: [String], codexDirs: [String]) {
        self.claudeDirs = claudeDirs
        self.codexDirs = codexDirs
    }
}

/// How a file's content is checked before it is saved (see BackupFilters).
public enum BackupFilter: String, Equatable {
    /// Saved byte for byte (instructions, keybindings).
    case none
    /// settings.json and Codex's hooks.json: secret values under `env` and header values replaced.
    case jsonSecrets
    /// .claude.json: the prompt history of every project removed, secret values replaced.
    case claudeState
    /// config.toml: the values of secret-looking keys replaced, every other line kept byte for byte.
    case codexConfig
}

/// One file or folder of a backup.
public enum BackupItemKind: Equatable {
    case file(BackupFilter)
    /// A folder copied whole (links followed), left out when it holds more than `BackupRules.folderCapBytes`.
    case folder
    /// Only the `.json` files directly inside (plugins' small lists), each at most `BackupRules.jsonListCapBytes`.
    case jsonLists
    /// Never copied: only its size and SHA-256 go into the manifest (shell startup files).
    case fingerprint
}

public struct BackupItem: Equatable {
    /// Where the file or folder is (absolute).
    public var source: String
    /// Where it goes inside the backup folder ("claude/.claude/settings.json"). Always relative.
    public var saved: String
    public var kind: BackupItemKind

    public init(source: String, saved: String, kind: BackupItemKind) {
        self.source = source
        self.saved = saved
        self.kind = kind
    }
}

/// One backup folder as listed for pruning: its name, when it was made and whether it may be pruned (nil when
/// its manifest could not be read: such a backup is never pruned).
public struct BackupListing: Equatable {
    public var name: String
    public var when: Date?
    public var pruned: Bool?

    public init(name: String, when: Date?, pruned: Bool?) {
        self.name = name
        self.when = when
        self.pruned = pruned
    }
}

public enum BackupRules {
    /// Automatic backups kept; older automatic ones are deleted. Backups you asked for are all kept.
    public static let keepAutomatic = 10
    /// commands/, agents/, skills/, output-styles/ or prompts/ holding more than this in total is left out.
    public static let folderCapBytes = 5 * 1024 * 1024
    /// More files than this in one folder: left out too (a folder that big is not settings).
    public static let folderCapFiles = 2000
    /// A single file bigger than this is left out (settings files are a few KB).
    public static let fileCapBytes = 5 * 1024 * 1024
    /// .claude.json holds the prompt history (taken out before saving), so it may be read up to this size.
    public static let claudeStateCapBytes = 32 * 1024 * 1024
    /// Each json list in plugins/.
    public static let jsonListCapBytes = 256 * 1024
    /// Folders inside a copied folder deeper than this are left out (and a link loop ends here at the latest).
    public static let maxDepth = 12

    public static let manifestName = "manifest.json"
    public static let readmeName = "README.txt"
    /// A backup is written into `.in-progress-<random>` and renamed to its final name only when complete.
    public static let inProgressPrefix = ".in-progress-"

    // MARK: - What goes in

    /// The files of a Claude folder, in the backup's order.
    public static let claudeFiles: [(name: String, filter: BackupFilter)] = [
        ("settings.json", .jsonSecrets), ("CLAUDE.md", .none), ("keybindings.json", .none)
    ]
    public static let claudeFolders = ["commands", "agents", "skills", "output-styles"]
    /// The folder whose small json lists are kept (installed plugins, marketplaces), never the plugins themselves.
    public static let claudeJsonListFolder = "plugins"
    public static let codexFiles: [(name: String, filter: BackupFilter)] = [
        ("config.toml", .codexConfig), ("hooks.json", .jsonSecrets), ("AGENTS.md", .none)
    ]
    public static let codexFolders = ["prompts"]
    /// The shell startup files Keel's shell hook can edit, in the home folder (fingerprinted, never copied).
    public static let shellFiles = [".zshrc", ".zprofile", ".bashrc", ".bash_profile", ".bash_login", ".profile"]
    /// fish's own startup file (Keel writes its own file in conf.d; this one is fingerprinted too).
    public static let fishConfig = ".config/fish/config.fish"

    /// Every file and folder a backup looks at, in order. Pure: what does not exist is skipped by the service.
    public static func plan(folders: BackupFolders, home: String) -> [BackupItem] {
        var items: [BackupItem] = []
        let claude = uniqueFolders(folders.claudeDirs)
        for (dir, key) in zip(claude, folderKeys(claude)) {
            let base = "claude/" + key
            for file in claudeFiles {
                items.append(BackupItem(source: dir + "/" + file.name, saved: base + "/" + file.name, kind: .file(file.filter)))
            }
            for name in claudeFolders {
                items.append(BackupItem(source: dir + "/" + name, saved: base + "/" + name, kind: .folder))
            }
            items.append(BackupItem(source: dir + "/" + claudeJsonListFolder, saved: base + "/" + claudeJsonListFolder,
                                    kind: .jsonLists))
        }
        if !home.isEmpty {
            items.append(BackupItem(source: home + "/.claude.json", saved: "home/.claude.json", kind: .file(.claudeState)))
        }
        let codex = uniqueFolders(folders.codexDirs)
        for (dir, key) in zip(codex, folderKeys(codex)) {
            let base = "codex/" + key
            for file in codexFiles {
                items.append(BackupItem(source: dir + "/" + file.name, saved: base + "/" + file.name, kind: .file(file.filter)))
            }
            for name in codexFolders {
                items.append(BackupItem(source: dir + "/" + name, saved: base + "/" + name, kind: .folder))
            }
        }
        if !home.isEmpty {
            for name in shellFiles {
                items.append(BackupItem(source: home + "/" + name, saved: "shell/" + name, kind: .fingerprint))
            }
            items.append(BackupItem(source: home + "/" + fishConfig, saved: "shell/fish/config.fish", kind: .fingerprint))
        }
        return items
    }

    /// Absolute folders without a trailing slash, each once (the first spelling wins), in the given order.
    public static func uniqueFolders(_ dirs: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for dir in dirs {
            let clean = ProfileDiscovery.normalize(dir)
            guard clean.hasPrefix("/"), clean != "/" else { continue }
            if seen.insert(ProfileDiscovery.matchKey(clean)).inserted { result.append(clean) }
        }
        return result
    }

    /// The folder name each folder gets inside the backup: its last path component (".claude", ".codex-work"),
    /// with " 2", " 3" ... added when two folders share a name (letter case ignored, as on a Mac disk).
    public static func folderKeys(_ dirs: [String]) -> [String] {
        var used = Set<String>()
        var keys: [String] = []
        for dir in dirs {
            var base = (dir as NSString).lastPathComponent
            if base.isEmpty || base == "." || base == ".." || base == "/" { base = "folder" }
            var key = base
            var number = 2
            while used.contains(key.lowercased()) {
                key = base + " \(number)"
                number += 1
            }
            used.insert(key.lowercased())
            keys.append(key)
        }
        return keys
    }

    /// Names that are never copied from inside a folder (any letter case): sign-ins, transcripts, logs, caches,
    /// databases and files that usually hold a key (.env, *.pem, ssh keys).
    private static let leftOutNames: Set<String> = [
        ".credentials.json", "auth.json", ".claude.json", "projects", "history.jsonl", "todos", "shell-snapshots",
        "statsig", "ide", "logs", "sessions", ".git", "node_modules", ".ds_store", ".netrc", ".npmrc", ".pypirc",
        "id_rsa", "id_ecdsa", "id_ed25519", "id_dsa"
    ]
    private static let leftOutSuffixes = [".pem", ".key", ".p12", ".pfx", ".keystore", ".jsonl", ".log",
                                          ".sqlite", ".sqlite3", ".sqlite-wal", ".sqlite-shm", ".db"]

    /// True for one file or folder name inside a copied folder that is never copied.
    public static func isLeftOut(name: String) -> Bool {
        let lower = name.lowercased()
        if leftOutNames.contains(lower) { return true }
        if lower == ".env" || lower.hasPrefix(".env.") { return true }
        if leftOutSuffixes.contains(where: { lower.hasSuffix($0) }) { return true }
        return namesASecret(lower)
    }

    /// A file a skill or command keeps its key in, by its name: "credentials.json" and "token.json" (what Google's
    /// sign-in samples write next to the script), "secrets.yaml", "github-token", "api_key.txt". Files inside the copied
    /// folders are saved byte for byte, so such a file is left out rather than read. `lower` is the lower-cased name.
    static func namesASecret(_ lower: String) -> Bool {
        if lower.contains("credential") || lower.contains("secret") { return true }
        if ["apikey", "api_key", "api-key"].contains(where: { lower.contains($0) }) { return true }
        // "token.json", "access_token", "tokens.json"; not "tokenizer.py".
        let stem = lower.split(separator: ".").first.map(String.init) ?? lower
        return stem.hasSuffix("token") || stem.hasSuffix("tokens")
    }

    /// True for a relative path that stays inside the folder it is joined to: not empty, not absolute, no "." or
    /// ".." part and no empty part. Every path a backup writes passes this.
    public static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/") else { return false }
        let parts = path.components(separatedBy: "/")
        return !parts.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    // MARK: - Names

    /// The pattern of a backup folder's name (local time; dots, because a Mac file name cannot hold ":" in Finder).
    public static let namePattern = "yyyy-MM-dd HH.mm.ss"

    private static func nameFormatter(_ timeZone: TimeZone) -> DateFormatter {
        FixedDateFormatters.formatter(pattern: namePattern, timeZone: timeZone, calendar: Calendar(identifier: .gregorian))
    }

    /// "2026-12-07 14.40.12", or "2026-12-07 14.40.12 2" when that name is taken (two backups in one second).
    public static func folderName(for date: Date, timeZone: TimeZone = .current, taken: Set<String>) -> String {
        let base = nameFormatter(timeZone).string(from: date)
        if !taken.contains(base) { return base }
        for number in 2...9999 {
            let candidate = base + " \(number)"
            if !taken.contains(candidate) { return candidate }
        }
        return base
    }

    /// True only for names `folderName` makes: "dddd-dd-dd dd.dd.dd", optionally a space and 1 to 4 digits.
    public static func isBackupFolderName(_ name: String) -> Bool {
        let parts = name.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return false }
        guard matches(parts[0], "dddd-dd-dd"), matches(parts[1], "dd.dd.dd") else { return false }
        if parts.count == 3 {
            let number = parts[2]
            guard (1...4).contains(number.count), number.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        }
        return true
    }

    /// The time in a backup folder's name (nil for any other name).
    public static func date(fromFolderName name: String, timeZone: TimeZone = .current) -> Date? {
        guard isBackupFolderName(name) else { return nil }
        let stamp = name.split(separator: " ").prefix(2).joined(separator: " ")
        return nameFormatter(timeZone).date(from: stamp)
    }

    /// `text` has the shape of `shape`, where "d" is an ASCII digit and any other character must be itself.
    private static func matches(_ text: String, _ shape: String) -> Bool {
        guard text.count == shape.count else { return false }
        for (c, s) in zip(text, shape) {
            if s == "d" {
                guard c.isASCII, c.isNumber else { return false }
            } else if c != s {
                return false
            }
        }
        return true
    }

    // MARK: - Pruning

    /// The names of the automatic backups to delete: all but the newest `keep` (by time, then name). Backups you
    /// asked for, the first-launch one, and any whose manifest could not be read, are never in the list.
    public static func toPrune(_ backups: [BackupListing], keep: Int = keepAutomatic) -> [String] {
        let automatic = backups.filter { $0.pruned == true }
        let newestFirst = automatic.sorted { a, b in
            let ta = a.when ?? .distantPast
            let tb = b.when ?? .distantPast
            if ta != tb { return ta > tb }
            return a.name > b.name
        }
        return newestFirst.dropFirst(max(0, keep)).map { $0.name }
    }

    /// Why a folder must NOT be deleted, or nil when it may. Checked on the text of the path before the disk is
    /// touched: an absolute, clean path whose parent is exactly the Backups folder and whose name is a backup
    /// folder's name or an unfinished one (`.in-progress-<random>`).
    public static func refusal(forDeleting path: String, backupsDir: String) -> String? {
        guard isCleanAbsolute(path), isCleanAbsolute(backupsDir) else { return "not a clean absolute path" }
        guard (backupsDir as NSString).lastPathComponent == "Backups" else { return "not Keel's Backups folder" }
        guard (path as NSString).deletingLastPathComponent == backupsDir else { return "not directly in the Backups folder" }
        let name = (path as NSString).lastPathComponent
        if isBackupFolderName(name) { return nil }
        if name.hasPrefix(inProgressPrefix), name.count > inProgressPrefix.count,
           name.dropFirst(inProgressPrefix.count).allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == "-") }) {
            return nil
        }
        return "not a backup folder"
    }

    private static func isCleanAbsolute(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path.count > 1, !path.hasSuffix("/") else { return false }
        return isSafeRelativePath(String(path.dropFirst()))
    }

    // MARK: - Using the newest backup again

    /// True when the newest backup already holds `folder` exactly as it is now, so an automatic backup before a
    /// change there would only repeat it (and a change that keeps failing cannot fill the list with copies and
    /// push the older backups out). `current` maps each of the folder's files named in `fileNames` that exists now
    /// to the SHA-256 of its bytes. The backup must have looked at the folder, and hold
    /// exactly those files with those hashes. A Claude folder's commands/, skills/ ... are not compared.
    public static func holdsUnchanged(_ manifest: BackupManifest, folder: String, fileNames: Set<String>,
                                      current: [String: String]) -> Bool {
        let key = ProfileDiscovery.matchKey(folder)
        guard manifest.folders.contains(where: { ProfileDiscovery.matchKey($0) == key }) else { return false }
        let prefix = key + "/"
        // A file read but left out (not valid JSON ...) counts too: it was looked at as it is.
        var looked: [(path: String, hash: String?)] = manifest.files.map { (path: $0.original, hash: $0.sha256) }
        looked += manifest.skipped.map { (path: $0.original, hash: $0.sha256) }
        var saved: [String: String] = [:]
        for entry in looked {
            let path = ProfileDiscovery.matchKey(entry.path)
            guard path.hasPrefix(prefix), let hash = entry.hash else { continue }
            if fileNames.contains(String(path.dropFirst(prefix.count))) { saved[path] = hash }
        }
        var now: [String: String] = [:]
        for (path, hash) in current { now[ProfileDiscovery.matchKey(path)] = hash }
        return saved == now
    }

    /// The names of the single files of a Claude folder (what `holdsUnchanged` compares for one).
    public static var claudeFileNames: Set<String> { Set(claudeFiles.map { $0.name }) }

    /// The same for a Codex folder (config.toml, hooks.json, AGENTS.md ...).
    public static var codexFileNames: Set<String> { Set(codexFiles.map { $0.name }) }

    /// "~/.claude-work" for "/Users/me/.claude-work": a path the way the screen and the README show it.
    public static func displayPath(_ path: String, home: String) -> String {
        guard !home.isEmpty else { return path }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + String(path.dropFirst(home.count)) }
        return path
    }
}
