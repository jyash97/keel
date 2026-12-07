// OnboardingBackup.swift
// Layer: KeelCore / Onboarding / rules (pure: words and lists, no files, no clock).
// The setup's backup step, "Back up your settings first": after screen 1 (and the folders step when it is shown),
// before the consent screen. It offers one backup of the Claude Code and Codex settings before Keel changes
// anything, says what is in it and what never is, and where it is kept. Recommended, never required: Skip goes on
// without one (Keel still backs up by itself before its first change to any file, see BackupsActions in the app).
//
// The list "What's in the backup" is built from `BackupRules.plan`, the same list the backup itself saves, so the
// words cannot drift from what is really copied. "Never in it" names the groups `BackupRules.isLeftOut`,
// `BackupFilters` and the shell fingerprints keep out (OnboardingModelTests checks each against those rules).
// The step's state (`OnboardingBackupState`) lives in OnboardingFlowState; the view is BackupScreen in the app.
import Foundation

/// Where the setup's backup step is. Memory only (OnboardingFlowState), like the rest of the setup.
public enum OnboardingBackupState: Equatable {
    /// Nothing pressed yet (or the person skipped it).
    case notStarted
    /// "Back up now" was pressed; the backup runs off the main thread.
    case running
    /// The backup that holds the settings now: a new one, or the newest one when it already held them unchanged.
    case done(folder: String, when: Date, fileCount: Int)
    /// Why the backup could not be made, in plain words.
    case failed(reason: String)
}

/// One Claude folder in the step's list: the name of its account and its path as the screen shows it.
public struct OnboardingBackupFolder: Equatable {
    public let name: String
    /// "~/.claude-work".
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

public enum OnboardingBackup {

    // MARK: - Words

    public static let title = "Back up your settings first"
    /// The tag next to the title.
    public static let tag = "Recommended"
    public static let subtitle = "Before Keel changes anything, it can save a copy of your Claude Code and Codex settings on this Mac."
    public static let inItTitle = "What\u{2019}s in the backup"
    public static let neverTitle = "Never in it"
    /// The primary button, the same words as Settings > Backups.
    public static let backUpWord = BackupText.backUpNow
    /// The primary button while the backup runs (disabled).
    public static let backingUpWord = BackupText.backingUp
    /// The primary button once the backup is done.
    public static let continueWord = "Continue"
    /// The secondary button (and Esc): on without a backup.
    public static let skipWord = "Skip"
    public static let showInFinderWord = BackupText.showInFinder
    /// The label on the box in the step's picture (decoration only, hidden from VoiceOver).
    public static let boxLabel = "On this Mac"

    /// "Saved in ~/Library/Application Support/Keel/Backups. It stays on this Mac: nothing is sent over the network."
    /// - backupsPath: `Paths.backupsDir` as the screen shows it (`BackupRules.displayPath`).
    public static func whereLine(backupsPath: String) -> String {
        "Saved in \(backupsPath). It stays on this Mac: nothing is sent over the network."
    }

    // MARK: - What's in the backup (from BackupRules.plan)

    /// A stand-in folder to ask `BackupRules.plan` what it saves from one folder.
    private static let sampleDir = "/keel-sample"
    private static let sampleHome = "/keel-home"

    /// What the backup saves from each Claude folder, in the plan's order: "settings.json", "CLAUDE.md",
    /// "keybindings.json", "commands", "agents", "skills", "output styles". The small json lists in plugins/ (which
    /// plugins are installed) are saved too but not named, to keep the line short; they hold no settings to restore.
    public static var claudeItemNames: [String] {
        itemNames(BackupRules.plan(folders: BackupFolders(claudeDirs: [sampleDir], codexDirs: []), home: ""))
    }

    /// The same for each Codex folder: "config.toml", "hooks.json", "AGENTS.md", "prompts".
    public static var codexItemNames: [String] {
        itemNames(BackupRules.plan(folders: BackupFolders(claudeDirs: [], codexDirs: [sampleDir]), home: ""))
    }

    /// The single files and folders of `sampleDir` in `items`, as the screen names them (a folder's "-" as a space).
    private static func itemNames(_ items: [BackupItem]) -> [String] {
        items.compactMap { item -> String? in
            guard item.source.hasPrefix(sampleDir + "/") else { return nil }
            let name = String(item.source.dropFirst(sampleDir.count + 1))
            switch item.kind {
            case .file: return name
            case .folder: return name.replacingOccurrences(of: "-", with: " ")
            case .jsonLists, .fingerprint: return nil
            }
        }
    }

    /// "~/.claude.json, without your prompt history": the file the plan saves with the prompt history taken out
    /// (`BackupFilter.claudeState`). nil if the plan ever stops saving it.
    public static var claudeStateLine: String? {
        let items = BackupRules.plan(folders: BackupFolders(claudeDirs: [], codexDirs: []), home: sampleHome)
        guard let item = items.first(where: { $0.kind == .file(.claudeState) }) else { return nil }
        return BackupRules.displayPath(item.source, home: sampleHome) + ", without your prompt history"
    }

    /// One line per item of "What's in the backup": a line per Claude folder ("Claude Code · Work (~/.claude): settings.json,
    /// ..."), ~/.claude.json, then a line per Codex folder ("Codex (~/.codex): config.toml, ..."). `codexPaths` is empty
    /// when Codex is not on this Mac.
    public static func inItLines(claude: [OnboardingBackupFolder], codexPaths: [String]) -> [String] {
        var lines = claude.map { folder in
            "Claude Code \u{00B7} \(folder.name) (\(folder.path)): " + claudeItemNames.joined(separator: ", ")
        }
        if let state = claudeStateLine { lines.append(state) }
        lines += codexPaths.map { path in "Codex (\(path)): " + codexItemNames.joined(separator: ", ") }
        return lines
    }

    // MARK: - Never in it

    /// The words a secret value is replaced with in a backup: "removed by Keel: secret" (`BackupFilters.placeholder`
    /// without its angle brackets).
    public static var secretWord: String {
        BackupFilters.placeholder.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
    }

    /// The groups a backup never holds, one per line.
    public static var neverLines: [String] {
        [
            "Sign-ins and passwords",
            "Your conversations and prompt history",
            "Secret values: they are replaced with \u{201C}\(secretWord)\u{201D}",
            "Shell files: Keel only notes their size and fingerprint",
        ]
    }

    // MARK: - The buttons and the result

    /// "Back up now", "Backing up..." while it runs, "Continue" once it is done (and "Back up now" again after a
    /// failure: try again).
    public static func primaryTitle(_ state: OnboardingBackupState) -> String {
        switch state {
        case .notStarted, .failed: return backUpWord
        case .running: return backingUpWord
        case .done: return continueWord
        }
    }

    /// The primary button is disabled only while the backup runs.
    public static func primaryEnabled(_ state: OnboardingBackupState) -> Bool {
        state != .running
    }

    /// "Backed up: 12 files · 3:40 pm" (the clock time on the same day, else how long ago: "Backed up: 12 files · 2 d
    /// ago", when the newest backup already held the settings unchanged).
    public static func backedUpLine(fileCount: Int, when: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = calendar.isDate(when, inSameDayAs: now) ? Fmt.clock(when) : Fmt.relative(from: when, now: now)
        return "Backed up: \(fileCount) \(fileCount == 1 ? "file" : "files") \u{00B7} \(time)"
    }

    /// "Couldn't back up: <reason>.", the same words as the toast after Settings > Backups > Back up now.
    public static func failedLine(_ reason: String) -> String {
        BackupText.manualFailed(reason)
    }
}
