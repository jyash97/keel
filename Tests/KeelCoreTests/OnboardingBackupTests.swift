// OnboardingBackupTests.swift
// The setup's backup step as pure rules: where it sits (the order of the screens, the eyebrows with and without the
// folders step, where Back goes, its analytics number), its words, the list "What's in the backup" built from
// BackupRules.plan (one Claude folder, with and without Codex), "Never in it" checked against the rules that keep
// those things out of a backup, and the button and result words. No UI and no files here.
import XCTest
@testable import KeelCore

final class OnboardingBackupTests: XCTestCase {
    private typealias M = OnboardingModel
    private typealias B = OnboardingBackup

    // MARK: - Where the step is

    func testTheBackupStepComesAfterTheChoicesAndBeforeTheConsent() {
        XCTAssertEqual(M.order(), [.goals, .backup, .changes, .done])
        XCTAssertEqual(M.order(showsFolders: true), [.goals, .folders, .backup, .changes, .done])
        XCTAssertEqual(M.position(.backup), 2)
        XCTAssertEqual(M.position(.backup, showsFolders: true), 3)
        XCTAssertEqual(M.position(.folders, showsFolders: true), 2)
        XCTAssertEqual(M.position(.done), 4)
    }

    func testTheEyebrowsCountTheBackupStep() {
        XCTAssertEqual(M.eyebrow(.goals), "1 of 4")
        XCTAssertEqual(M.eyebrow(.backup), "2 of 4")
        XCTAssertEqual(M.eyebrow(.changes), "3 of 4")
        XCTAssertEqual(M.eyebrow(.done), "4 of 4", "also when the consent screen was skipped")
        XCTAssertEqual(M.eyebrow(.goals, showsFolders: true), "1 of 5")
        XCTAssertEqual(M.eyebrow(.backup, showsFolders: true), "3 of 5")
        XCTAssertEqual(M.eyebrow(.done, showsFolders: true), "5 of 5")
    }

    func testTheAnalyticsNumbersOfTheOtherScreensStay() {
        XCTAssertEqual(M.number(.goals), 1)
        XCTAssertEqual(M.number(.changes), 2)
        XCTAssertEqual(M.number(.done), 3)
        XCTAssertEqual(M.number(.folders), 4)
        XCTAssertEqual(M.number(.backup), 5)
        XCTAssertEqual(M.Screen(rawValue: 4), .backup)
    }

    func testBackGoesPastTheBackupStepToTheChoices() {
        XCTAssertEqual(M.screen(before: .changes, foldersShown: false), .goals)
        XCTAssertEqual(M.screen(before: .changes, foldersShown: true), .folders)
        XCTAssertEqual(M.screen(before: .backup, foldersShown: false), .goals)
        XCTAssertEqual(M.screen(before: .backup, foldersShown: true), .folders)
        XCTAssertEqual(M.screen(before: .folders, foldersShown: true), .goals)
        XCTAssertEqual(M.screen(before: .goals, foldersShown: false), .goals)
    }

    func testTheFlowStartsWithNoBackup() {
        XCTAssertEqual(OnboardingFlowState().backup, .notStarted)
        XCTAssertEqual(OnboardingFlowState(isReplay: true).backup, .notStarted)
    }

    // MARK: - Words

    func testTheWords() {
        XCTAssertEqual(B.title, "Back up your settings first")
        XCTAssertEqual(B.tag, "Recommended")
        XCTAssertEqual(B.subtitle,
                       "Before Keel changes anything, it can save a copy of your Claude Code and Codex settings on this Mac.")
        XCTAssertEqual(B.inItTitle, "What\u{2019}s in the backup")
        XCTAssertEqual(B.neverTitle, "Never in it")
        XCTAssertEqual(B.backUpWord, "Back up now")
        XCTAssertEqual(B.backingUpWord, "Backing up\u{2026}")
        XCTAssertEqual(B.continueWord, "Continue")
        XCTAssertEqual(B.skipWord, "Skip")
        XCTAssertEqual(B.showInFinderWord, "Show in Finder")
    }

    func testTheWhereLineNamesKeelsBackupsFolder() {
        let paths = Paths(home: "/Users/me")
        let shown = BackupRules.displayPath(paths.backupsDir, home: paths.home)
        XCTAssertEqual(B.whereLine(backupsPath: shown),
                       "Saved in ~/Library/Application Support/Keel/Backups. It stays on this Mac: nothing is sent over the network.")
    }

    func testTheWordsKeepTheHouseStyle() {
        let all = [B.title, B.subtitle, B.inItTitle, B.neverTitle, B.whereLine(backupsPath: "~/x")]
            + B.neverLines + B.inItLines(claude: [OnboardingBackupFolder(name: "Work", path: "~/.claude")],
                                         codexPaths: ["~/.codex"])
        for text in all {
            let lower = " " + text.lowercased() + " "
            XCTAssertFalse(lower.contains(" simply "), text)
            XCTAssertFalse(lower.contains(" just "), text)
            XCTAssertFalse(lower.contains(" we "), text)
            XCTAssertFalse(text.contains("!"), text)
        }
    }

    // MARK: - What's in the backup

    func testOneClaudeFolderWithoutCodex() {
        let lines = B.inItLines(claude: [OnboardingBackupFolder(name: "Work", path: "~/.claude")], codexPaths: [])
        XCTAssertEqual(lines, [
            "Claude Code \u{00B7} Work (~/.claude): settings.json, CLAUDE.md, keybindings.json, commands, agents, skills, output styles",
            "~/.claude.json, without your prompt history",
        ])
    }

    func testOneClaudeFolderWithCodex() {
        let lines = B.inItLines(claude: [OnboardingBackupFolder(name: "Work", path: "~/.claude")],
                                codexPaths: ["~/.codex"])
        XCTAssertEqual(lines, [
            "Claude Code \u{00B7} Work (~/.claude): settings.json, CLAUDE.md, keybindings.json, commands, agents, skills, output styles",
            "~/.claude.json, without your prompt history",
            "Codex (~/.codex): config.toml, hooks.json, AGENTS.md, prompts",
        ])
    }

    func testEachClaudeFolderHasItsOwnLine() {
        let lines = B.inItLines(claude: [OnboardingBackupFolder(name: "Work", path: "~/.claude"),
                                         OnboardingBackupFolder(name: "Personal", path: "~/.claude-personal")],
                                codexPaths: [])
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines.first?.hasPrefix("Claude Code \u{00B7} Work (~/.claude): ") ?? false)
        XCTAssertTrue(lines.dropFirst().first?.hasPrefix("Claude Code \u{00B7} Personal (~/.claude-personal): ") ?? false)
    }

    /// The names on the step are the plan's single files and copied folders, in its order: a file BackupRules starts
    /// (or stops) saving shows (or goes) on the step by itself.
    func testTheListNamesWhatThePlanSaves() {
        let dir = "/Users/me/.claude-work"
        let plan = BackupRules.plan(folders: BackupFolders(claudeDirs: [dir], codexDirs: []), home: "")
        let copied = plan.filter { item in
            switch item.kind {
            case .file, .folder: return true
            case .jsonLists, .fingerprint: return false
            }
        }
        let names = copied.map { String($0.source.dropFirst(dir.count + 1)).replacingOccurrences(of: "-", with: " ") }
        XCTAssertEqual(B.claudeItemNames, names)
        XCTAssertEqual(B.claudeItemNames.count, BackupRules.claudeFiles.count + BackupRules.claudeFolders.count)

        let codexDir = "/Users/me/.codex"
        let codexPlan = BackupRules.plan(folders: BackupFolders(claudeDirs: [], codexDirs: [codexDir]), home: "")
        XCTAssertEqual(B.codexItemNames, codexPlan.map { String($0.source.dropFirst(codexDir.count + 1)) })
        XCTAssertEqual(B.codexItemNames, BackupRules.codexFiles.map { $0.name } + BackupRules.codexFolders)
    }

    func testClaudeJSONIsSavedWithoutThePromptHistory() {
        let plan = BackupRules.plan(folders: BackupFolders(claudeDirs: [], codexDirs: []), home: "/Users/me")
        let state = plan.first { $0.source == "/Users/me/.claude.json" }
        XCTAssertEqual(state?.kind, .file(.claudeState), "the filter that takes the prompt history out")
        XCTAssertEqual(B.claudeStateLine, "~/.claude.json, without your prompt history")
    }

    // MARK: - Never in it

    func testNeverInItWords() {
        XCTAssertEqual(B.neverLines, [
            "Sign-ins and passwords",
            "Your conversations and prompt history",
            "Secret values: they are replaced with \u{201C}removed by Keel: secret\u{201D}",
            "Shell files: Keel only notes their size and fingerprint",
        ])
    }

    func testSignInsAreLeftOut() {
        for name in [".credentials.json", "auth.json", "credentials.json", "token.json", "github-token", "api_key.txt",
                     "secrets.yaml", "id_ed25519", "server.pem", ".env", ".netrc"] {
            XCTAssertTrue(BackupRules.isLeftOut(name: name), name)
        }
        // And none of them is a file the plan names in a Claude or Codex folder.
        let plan = BackupRules.plan(folders: BackupFolders(claudeDirs: ["/h/.claude"], codexDirs: ["/h/.codex"]), home: "/h")
        let saved = Set(plan.map { ($0.source as NSString).lastPathComponent.lowercased() })
        XCTAssertFalse(saved.contains(".credentials.json"))
        XCTAssertFalse(saved.contains("auth.json"))
    }

    func testConversationsAndPromptHistoryAreLeftOut() {
        for name in ["projects", "history.jsonl", "one-session.jsonl", "sessions", "todos", "shell-snapshots"] {
            XCTAssertTrue(BackupRules.isLeftOut(name: name), name)
        }
        let plan = BackupRules.plan(folders: BackupFolders(claudeDirs: ["/h/.claude"], codexDirs: []), home: "/h")
        XCTAssertFalse(plan.contains { $0.source.hasSuffix("/projects") || $0.source.hasSuffix("history.jsonl") })
        // ~/.claude.json holds the prompt history: it goes through the filter that takes it out.
        XCTAssertEqual(plan.first(where: { $0.source == "/h/.claude.json" })?.kind, .file(.claudeState))
    }

    func testSecretValuesAreReplacedWithTheWordsOnTheStep() {
        XCTAssertEqual(BackupFilters.placeholder, "<removed by Keel: secret>")
        XCTAssertEqual(B.secretWord, "removed by Keel: secret")
        XCTAssertTrue(B.neverLines.contains { $0.contains("\u{201C}\(B.secretWord)\u{201D}") })
    }

    func testShellFilesAreOnlyFingerprinted() {
        let plan = BackupRules.plan(folders: BackupFolders(claudeDirs: [], codexDirs: []), home: "/h")
        for name in BackupRules.shellFiles + [BackupRules.fishConfig] {
            let item = plan.first { $0.source == "/h/" + name }
            XCTAssertEqual(item?.kind, .fingerprint, name)
        }
    }

    // MARK: - The buttons and the result

    func testThePrimaryButtonFollowsTheBackup() {
        let done = OnboardingBackupState.done(folder: "/b/2026-12-08 10.00.00", when: Date(timeIntervalSince1970: 0),
                                              fileCount: 3)
        XCTAssertEqual(B.primaryTitle(.notStarted), "Back up now")
        XCTAssertEqual(B.primaryTitle(.running), "Backing up\u{2026}")
        XCTAssertEqual(B.primaryTitle(done), "Continue")
        XCTAssertEqual(B.primaryTitle(.failed(reason: "the disk is full")), "Back up now", "the button tries again")
        XCTAssertTrue(B.primaryEnabled(.notStarted))
        XCTAssertFalse(B.primaryEnabled(.running))
        XCTAssertTrue(B.primaryEnabled(done))
        XCTAssertTrue(B.primaryEnabled(.failed(reason: "x")))
    }

    func testTheBackedUpLine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        let when = Date(timeIntervalSince1970: 1_796_724_000)   // 2026-12-08 10:00 UTC
        let soon = when.addingTimeInterval(300)
        XCTAssertEqual(B.backedUpLine(fileCount: 12, when: when, now: soon, calendar: calendar),
                       "Backed up: 12 files \u{00B7} " + Fmt.clock(when))
        XCTAssertEqual(B.backedUpLine(fileCount: 1, when: when, now: soon, calendar: calendar),
                       "Backed up: 1 file \u{00B7} " + Fmt.clock(when))
        // The newest backup from an earlier day, used again: how long ago.
        let later = when.addingTimeInterval(2 * 86_400 + 60)
        XCTAssertEqual(B.backedUpLine(fileCount: 3, when: when, now: later, calendar: calendar),
                       "Backed up: 3 files \u{00B7} 2 d ago")
    }

    func testTheFailedLine() {
        XCTAssertEqual(B.failedLine("the disk is full"), "Couldn't back up: the disk is full.")
    }
}
