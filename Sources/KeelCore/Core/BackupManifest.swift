// BackupManifest.swift
// Layer: KeelCore / Core / models and words (pure).
// What a backup says about itself: `manifest.json` (when, why, which Keel, every file with the place it came
// from and its size, and what was left out and why), the `README.txt` a person reads before copying a file
// back, and the words Settings and the "Couldn't back up first" card use (`BackupText`). Never a value from a
// file: only paths, sizes and the names of entries that were left out.
import Foundation

/// One saved file: where it came from and where it is in the backup.
public struct BackupManifestFile: Codable, Equatable {
    /// The file's path as Keel read it ("/Users/me/.claude/settings.json").
    public var original: String
    /// Its place inside the backup folder ("claude/.claude/settings.json").
    public var saved: String
    /// Bytes saved.
    public var bytes: Int
    /// The real file, when the original path is (or is inside) a symbolic link: the backup holds what the
    /// link pointed at, and a restore copies onto the real file.
    public var link: String?
    /// What was replaced or left out of this file, by name ("Secret values replaced ...: env.ANTHROPIC_API_KEY");
    /// nil when it was saved as it was.
    public var note: String?
    /// SHA-256 (hex) of the file as Keel read it, before any value was replaced: tells whether it changed since.
    public var sha256: String?

    public init(original: String, saved: String, bytes: Int, link: String? = nil, note: String? = nil,
                sha256: String? = nil) {
        self.original = original
        self.saved = saved
        self.bytes = bytes
        self.link = link
        self.note = note
        self.sha256 = sha256
    }
}

/// A file that is never copied (a shell startup file: it often exports keys), only described, so a later change
/// to it can be noticed.
public struct BackupManifestFingerprint: Codable, Equatable {
    public var original: String
    public var bytes: Int
    /// SHA-256 (hex) of the file as it was.
    public var sha256: String

    public init(original: String, bytes: Int, sha256: String) {
        self.original = original
        self.bytes = bytes
        self.sha256 = sha256
    }
}

/// A file or folder that exists but was not saved, and why ("over 5 MB in total").
public struct BackupManifestSkip: Codable, Equatable {
    public var original: String
    public var why: String
    /// SHA-256 (hex) of a single file that was read but not saved; nil for a folder.
    public var sha256: String?

    public init(original: String, why: String, sha256: String? = nil) {
        self.original = original
        self.why = why
        self.sha256 = sha256
    }
}

/// `manifest.json` of one backup.
public struct BackupManifest: Codable, Equatable {
    /// The shape of this file; a later Keel that changes it raises the number.
    public var format: Int
    public var when: Date
    /// "first launch", "before connecting ~/.claude-work", "before adding an account", "you asked" ...
    public var why: String
    /// "automatic" (the newest ten are kept), "first launch" or "manual" (both kept until you delete them).
    public var kind: String
    public var keelVersion: String
    /// The Claude and Codex folders this backup looked at.
    public var folders: [String]
    public var files: [BackupManifestFile]
    /// Shell startup files: described, never copied.
    public var fingerprints: [BackupManifestFingerprint]
    public var skipped: [BackupManifestSkip]

    public static let automaticKind = "automatic"
    public static let firstLaunchKind = "first launch"
    public static let manualKind = "manual"

    public init(when: Date, reason: BackupReason, keelVersion: String, folders: [String],
                files: [BackupManifestFile], fingerprints: [BackupManifestFingerprint] = [],
                skipped: [BackupManifestSkip]) {
        self.format = 1
        self.when = when
        self.why = reason.why
        switch reason {
        case .manual: self.kind = BackupManifest.manualKind
        case .firstLaunch: self.kind = BackupManifest.firstLaunchKind
        default: self.kind = BackupManifest.automaticKind
        }
        self.keelVersion = keelVersion
        self.folders = folders
        self.files = files
        self.fingerprints = fingerprints
        self.skipped = skipped
    }

    /// True for an automatic backup (pruned), false for one that is kept; nil for a kind this Keel does not know
    /// (never pruned).
    public var isPruned: Bool? {
        switch kind {
        case BackupManifest.automaticKind: return true
        case BackupManifest.manualKind, BackupManifest.firstLaunchKind: return false
        default: return nil
        }
    }

    /// Pretty, sorted, dates as ISO 8601.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) -> BackupManifest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BackupManifest.self, from: data)
    }

    /// README.txt: what this backup is, how to put a file back, and every file with the place it goes.
    public func readme(home: String) -> String {
        var lines: [String] = []
        lines.append("Keel backup")
        lines.append("")
        lines.append("Made \(BackupText.readmeDate(when)) (\(why)) by Keel \(keelVersion).")
        lines.append("It holds copies of your Claude Code and Codex settings as they were then.")
        lines.append("")
        lines.append("What is NOT in it, on purpose:")
        lines.append("- Secret values. Where a file had a key, a token or a password (for example under \"env\"),")
        lines.append("  the copy says \"\(BackupFilters.placeholder)\" instead. Put your own value back by hand if you restore it.")
        lines.append("- Sign-ins. Claude Code keeps yours in the macOS Keychain (or .credentials.json), Codex in auth.json.")
        lines.append("  Keel never reads or copies them, so a restore never changes who you are signed in as.")
        lines.append("- Conversations and your prompt history.")
        lines.append("- Shell startup files (~/.zshrc and the like): they often hold keys, so only their size and a")
        lines.append("  fingerprint (SHA-256) are listed in manifest.json, to tell whether they changed since.")
        lines.append("")
        lines.append("To restore a file:")
        lines.append("1. Quit Claude Code and Codex.")
        lines.append("2. Copy the file from this folder back to the place listed below, over the file that is there now.")
        lines.append("   In Terminal, for example:")
        lines.append("   cp \"<this folder>/claude/.claude/settings.json\" ~/.claude/settings.json")
        lines.append("3. Start Claude Code or Codex again.")
        lines.append("A file with a note below had secret values replaced or entries left out; the note names them.")
        lines.append("Keel has no Restore button: you choose what goes back.")
        lines.append("")
        if files.isEmpty {
            lines.append("No files were found to back up.")
        } else {
            lines.append("Files (in this folder  ->  where it goes):")
            for file in files {
                lines.append("- " + file.saved + "  ->  " + BackupRules.displayPath(file.original, home: home))
                if let link = file.link {
                    // `cp` onto a link writes through it, so the place above is still the right one.
                    lines.append("  (a link: the file it points at is " + BackupRules.displayPath(link, home: home) + ")")
                }
                if let note = file.note { lines.append("  " + note) }
            }
        }
        if !skipped.isEmpty {
            lines.append("")
            lines.append("Not in this backup:")
            for skip in skipped {
                lines.append("- " + BackupRules.displayPath(skip.original, home: home) + ": " + skip.why)
            }
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }
}

/// A backup could not be made. The reason is plain words without a final full stop.
public enum BackupError: LocalizedError, Equatable {
    case failed(String)

    public var reason: String {
        switch self {
        case .failed(let reason): return reason
        }
    }

    /// "Couldn't back up first: <reason>." (what Settings shows when Connect stopped for it).
    public var errorDescription: String? { BackupText.couldNotBackUpFirst(reason) }
}

/// What a finished backup did.
public struct BackupResult: Equatable {
    /// The backup folder.
    public var folder: String
    public var when: Date
    public var fileCount: Int
    public var skippedCount: Int
    /// True when a backup made a moment earlier already covered the folder, so no new one was made.
    public var reused: Bool

    public init(folder: String, when: Date, fileCount: Int, skippedCount: Int, reused: Bool) {
        self.folder = folder
        self.when = when
        self.fileCount = fileCount
        self.skippedCount = skippedCount
        self.reused = reused
    }

    /// The folder's name ("2026-12-07 14.40.12").
    public var name: String { (folder as NSString).lastPathComponent }
}

/// The words of the backups feature: Settings > Backups, the toast, the card that asks to go on.
public enum BackupText {
    public static let sectionTitle = "Backups"
    public static let rowTitle = "Settings backups"
    public static let backUpNow = "Back up now"
    public static let backingUp = "Backing up\u{2026}"
    public static let showInFinder = "Show in Finder"

    /// "Last backup 2 min ago." or "No backup yet.", then what Keel backs up and how to restore by hand. A problem
    /// with the last automatic backup comes first.
    public static func caption(last: Date?, now: Date, problem: String?) -> String {
        var parts: [String] = []
        if let problem = problem { parts.append(problem) }
        if let last = last {
            parts.append("Last backup " + Fmt.relative(from: last, now: now) + ".")
        } else {
            parts.append("No backup yet.")
        }
        parts.append("Keel copies your Claude and Codex settings before it changes them, without secret values, sign-ins or conversations.")
        parts.append("There is no Restore button: copy a file back yourself. Each backup has a README that says where each file goes.")
        return parts.joined(separator: " ")
    }

    /// "Couldn't back up first: <reason>."
    public static func couldNotBackUpFirst(_ reason: String) -> String {
        "Couldn't back up first: " + reason + "."
    }

    /// The card that asks whether to go on without a backup.
    public static let goOnTitle = "Go on without a backup?"
    public static let goOnConfirm = "Go on"

    /// The card's detail line: "Keel was about to connect ~/.claude-work."
    public static func goOnDetail(doing: String) -> String {
        "Keel was about to " + doing + ". Nothing has changed yet."
    }

    /// The toast after "Back up now".
    public static func done(_ result: BackupResult) -> String {
        let count = result.fileCount
        return "Backed up \(count) \(count == 1 ? "file" : "files") to Backups/\(result.name)."
    }

    /// The toast when "Back up now" failed.
    public static func manualFailed(_ reason: String) -> String {
        "Couldn't back up: " + reason + "."
    }

    /// The line in Settings after an automatic backup failed.
    public static func automaticFailed(_ reason: String) -> String {
        "The last automatic backup did not finish: " + reason + "."
    }

    /// "Dec 7, 2026 at 2:40 pm" in README.txt (local time, English).
    static func readmeDate(_ date: Date) -> String {
        FixedDateFormatters.formatter(pattern: "MMM d, yyyy 'at' h:mm a", timeZone: .current,
                                      calendar: Calendar(identifier: .gregorian), lowercaseAmPm: true).string(from: date)
    }
}
