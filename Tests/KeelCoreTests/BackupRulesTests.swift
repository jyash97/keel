// BackupRulesTests.swift
// The pure rules of snapshot backups: the reasons, the folder names, what goes in and where, what is never read,
// pruning (the newest ten automatic ones; yours and the first-launch one always stay), the delete guard and when
// the newest backup is used again.
import XCTest
@testable import KeelCore

final class BackupRulesTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? .current

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: - Reasons

    func testReasonWordsAndWhichArePruned() {
        XCTAssertEqual(BackupReason.firstLaunch.why, "first launch")
        XCTAssertEqual(BackupReason.beforeConnecting(folder: "~/.claude-work").why, "before connecting ~/.claude-work")
        XCTAssertEqual(BackupReason.beforeAddingAccount.why, "before adding an account")
        XCTAssertEqual(BackupReason.manual.why, "you asked")
        XCTAssertFalse(BackupReason.manual.isPruned)
        XCTAssertFalse(BackupReason.firstLaunch.isPruned, "the only copy from before Keel changed anything")
        XCTAssertTrue(BackupReason.beforeConnecting(folder: "~/.claude").isPruned)
        XCTAssertTrue(BackupReason.beforeUseEverywhere.isPruned)
    }

    // MARK: - Names

    func testFolderNameUsesDotsAndANumberWhenTaken() {
        let when = date(2026, 12, 7, 14, 40, 12)
        XCTAssertEqual(BackupRules.folderName(for: when, timeZone: utc, taken: []), "2026-12-07 14.40.12")
        XCTAssertEqual(BackupRules.folderName(for: when, timeZone: utc, taken: ["2026-12-07 14.40.12"]),
                       "2026-12-07 14.40.12 2")
        XCTAssertEqual(BackupRules.folderName(for: when, timeZone: utc,
                                              taken: ["2026-12-07 14.40.12", "2026-12-07 14.40.12 2"]),
                       "2026-12-07 14.40.12 3")
    }

    func testOnlyBackupNamesMatch() {
        XCTAssertTrue(BackupRules.isBackupFolderName("2026-12-07 14.40.12"))
        XCTAssertTrue(BackupRules.isBackupFolderName("2026-12-07 14.40.12 2"))
        for name in ["2026-12-07", "2026-12-07 14:40:12", "2026-12-07 14.40.12 x", "2026-12-07 14.40.12 12345",
                     ".in-progress-ABC", "Backups", "", "2026-12-07  14.40.12"] {
            XCTAssertFalse(BackupRules.isBackupFolderName(name), name)
        }
    }

    func testDateComesBackFromTheName() {
        let when = date(2026, 12, 7, 14, 40, 12)
        XCTAssertEqual(BackupRules.date(fromFolderName: "2026-12-07 14.40.12", timeZone: utc), when)
        XCTAssertEqual(BackupRules.date(fromFolderName: "2026-12-07 14.40.12 2", timeZone: utc), when)
        XCTAssertNil(BackupRules.date(fromFolderName: "notes", timeZone: utc))
    }

    // MARK: - What goes in

    func testPlanLaysFilesOutByTheirPlace() {
        let folders = BackupFolders(claudeDirs: ["/h/.claude", "/h/.claude/", "/h/.claude-work", "/x/.claude"],
                                    codexDirs: ["/h/.codex"])
        let items = BackupRules.plan(folders: folders, home: "/h")
        func item(_ saved: String) -> BackupItem? { items.first { $0.saved == saved } }

        XCTAssertEqual(item("claude/.claude/settings.json")?.source, "/h/.claude/settings.json")
        XCTAssertEqual(item("claude/.claude/settings.json")?.kind, .file(.jsonSecrets))
        XCTAssertEqual(item("claude/.claude-work/CLAUDE.md")?.source, "/h/.claude-work/CLAUDE.md")
        XCTAssertEqual(item("claude/.claude 2/settings.json")?.source, "/x/.claude/settings.json",
                       "two folders with one name do not overwrite each other")
        XCTAssertEqual(item("claude/.claude/skills")?.kind, .folder)
        XCTAssertEqual(item("claude/.claude/plugins")?.kind, .jsonLists)
        XCTAssertEqual(item("home/.claude.json")?.kind, .file(.claudeState))
        XCTAssertEqual(item("codex/.codex/config.toml")?.kind, .file(.codexConfig))
        XCTAssertEqual(item("codex/.codex/hooks.json")?.kind, .file(.jsonSecrets))
        XCTAssertEqual(item("codex/.codex/prompts")?.kind, .folder)
        XCTAssertEqual(item("shell/.zshrc")?.kind, .fingerprint, "shell files are never copied")
        XCTAssertEqual(item("shell/fish/config.fish")?.source, "/h/.config/fish/config.fish")
        XCTAssertEqual(items.filter { $0.saved == "claude/.claude/settings.json" }.count, 1, "a folder is backed up once")

        for item in items {
            for never in [".credentials.json", "auth.json", "projects", "history.jsonl", "todos", "sessions"] {
                XCTAssertFalse(item.source.hasSuffix("/" + never), item.source)
            }
            XCTAssertTrue(BackupRules.isSafeRelativePath(item.saved), item.saved)
            XCTAssertFalse(item.saved.hasPrefix("claude/") && item.saved.hasSuffix(".claude.json"),
                           "only ~/.claude.json, never an account folder's sign-in file")
        }
    }

    func testFolderKeysIgnoreLetterCase() {
        XCTAssertEqual(BackupRules.folderKeys(["/a/.claude", "/b/.CLAUDE", "/c/.claude"]), [".claude", ".CLAUDE 2", ".claude 3"])
        XCTAssertEqual(BackupRules.uniqueFolders(["/a/", "/a", "relative", "/"]), ["/a"])
    }

    func testNamesThatAreNeverCopied() {
        for name in [".credentials.json", "auth.json", "projects", "history.jsonl", "todos", "shell-snapshots", "statsig",
                     "ide", "logs", "sessions", ".env", ".env.local", "server.pem", "id_ed25519", "chat.jsonl", ".git",
                     "node_modules", "state.sqlite", "AUTH.JSON"] {
            XCTAssertTrue(BackupRules.isLeftOut(name: name), name)
        }
        for name in ["SKILL.md", "review.md", "scripts", "settings.json", "environment.md"] {
            XCTAssertFalse(BackupRules.isLeftOut(name: name), name)
        }
    }

    func testFilesNamedForAKeyAreNeverCopied() {
        // What a skill's sign-in keeps next to its script: never read into a backup.
        for name in ["credentials.json", "token.json", "Tokens.json", "access_token", "github-token.txt", "secrets.yaml",
                     "client_secret.json", "api_key.txt", "OPENAI_APIKEY", "my-api-key", ".token"] {
            XCTAssertTrue(BackupRules.isLeftOut(name: name), name)
        }
        for name in ["tokenizer.py", "tokenize.md", "keybindings.json", "README.md", "run.sh"] {
            XCTAssertFalse(BackupRules.isLeftOut(name: name), name)
        }
    }

    func testSafeRelativePaths() {
        XCTAssertTrue(BackupRules.isSafeRelativePath("claude/.claude/settings.json"))
        for path in ["", "/etc/passwd", "a/../b", "./a", "a//b", "a/", ".."] {
            XCTAssertFalse(BackupRules.isSafeRelativePath(path), path)
        }
    }

    // MARK: - Pruning

    func testPruningKeepsTheNewestTenAutomaticAndEverythingElse() {
        var listings: [BackupListing] = []
        for index in 0..<12 {
            listings.append(BackupListing(name: "auto\(index)", when: Date(timeIntervalSince1970: Double(1000 + index)),
                                          pruned: true))
        }
        listings.append(BackupListing(name: "mine", when: Date(timeIntervalSince1970: 1), pruned: false))
        listings.append(BackupListing(name: "first", when: Date(timeIntervalSince1970: 0), pruned: false))
        listings.append(BackupListing(name: "unknown", when: nil, pruned: nil))

        XCTAssertEqual(Set(BackupRules.toPrune(listings)), ["auto0", "auto1"])
        XCTAssertEqual(BackupRules.toPrune(Array(listings.prefix(10))), [])
    }

    // MARK: - The delete guard

    func testOnlyBackupFoldersDirectlyInBackupsMayBeDeleted() {
        let backups = "/Users/me/Library/Application Support/Keel/Backups"
        XCTAssertNil(BackupRules.refusal(forDeleting: backups + "/2026-12-07 14.40.12", backupsDir: backups))
        XCTAssertNil(BackupRules.refusal(forDeleting: backups + "/2026-12-07 14.40.12 2", backupsDir: backups))
        XCTAssertNil(BackupRules.refusal(forDeleting: backups + "/.in-progress-0A1B-2C3D", backupsDir: backups))
        for path in [backups, backups + "/..", backups + "/../config.json", backups + "/notes",
                     backups + "/.in-progress-", backups + "/2026-12-07 14.40.12/claude",
                     "/Users/me/2026-12-07 14.40.12", backups + "/2026-12-07 14.40.12/", "relative/2026-12-07 14.40.12"] {
            XCTAssertNotNil(BackupRules.refusal(forDeleting: path, backupsDir: backups), path)
        }
        XCTAssertNotNil(BackupRules.refusal(forDeleting: "/Users/me/Other/2026-12-07 14.40.12", backupsDir: "/Users/me/Other"),
                        "only a folder called Backups")
    }

    // MARK: - Using the newest backup again

    func testTheNewestBackupIsUsedAgainOnlyWhenTheFolderIsUnchanged() {
        let files = [BackupManifestFile(original: "/h/.claude/settings.json", saved: "claude/.claude/settings.json",
                                        bytes: 2, sha256: "aa"),
                     BackupManifestFile(original: "/h/.claude/commands/a.md", saved: "claude/.claude/commands/a.md",
                                        bytes: 2, sha256: "cc")]
        let skipped = [BackupManifestSkip(original: "/h/.claude/keybindings.json", why: "not valid JSON", sha256: "bb")]
        let manifest = BackupManifest(when: Date(), reason: .firstLaunch, keelVersion: "1", folders: ["/h/.claude"],
                                      files: files, skipped: skipped)
        let names = BackupRules.claudeFileNames
        let same = ["/h/.claude/settings.json": "aa", "/h/.claude/keybindings.json": "bb"]

        XCTAssertTrue(BackupRules.holdsUnchanged(manifest, folder: "/h/.claude/", fileNames: names, current: same))
        XCTAssertFalse(BackupRules.holdsUnchanged(manifest, folder: "/h/.claude", fileNames: names,
                                                  current: ["/h/.claude/settings.json": "zz", "/h/.claude/keybindings.json": "bb"]))
        var added = same
        added["/h/.claude/CLAUDE.md"] = "dd"
        XCTAssertFalse(BackupRules.holdsUnchanged(manifest, folder: "/h/.claude", fileNames: names, current: added))
        XCTAssertFalse(BackupRules.holdsUnchanged(manifest, folder: "/h/.claude-work", fileNames: names, current: [:]),
                       "a folder the backup did not look at")
    }

    func testDisplayPath() {
        XCTAssertEqual(BackupRules.displayPath("/Users/me/.claude-work", home: "/Users/me"), "~/.claude-work")
        XCTAssertEqual(BackupRules.displayPath("/Users/meme/.claude", home: "/Users/me"), "/Users/meme/.claude")
        XCTAssertEqual(BackupRules.displayPath("/Users/me", home: "/Users/me"), "~")
    }

    // MARK: - Words

    func testWords() {
        XCTAssertEqual(BackupError.failed("the disk is full").localizedDescription, "Couldn't back up first: the disk is full.")
        let caption = BackupText.caption(last: nil, now: Date(), problem: nil)
        XCTAssertTrue(caption.hasPrefix("No backup yet."))
        XCTAssertTrue(caption.contains("README"))
        let now = Date()
        XCTAssertTrue(BackupText.caption(last: now.addingTimeInterval(-120), now: now, problem: nil)
            .hasPrefix("Last backup 2 min ago."))
    }
}
