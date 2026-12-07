// BackupServiceTests.swift
// Snapshot backups end to end in a throw-away home folder: the layout, the modes, the manifest and README, that a
// sign-in, a transcript or a secret value never lands in a backup, links followed and recorded, the 5 MB folder cap,
// pruning, reuse when nothing changed, no write through a linked Backups folder, and Connect / Disconnect taking
// the snapshot first (and changing nothing when it fails). Nothing here touches your real files.
import XCTest
@testable import KeelCore

final class BackupServiceTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        base = NSTemporaryDirectory() + "keel-backup-test-" + UUID().uuidString
        try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        // The real path (/var is a link to /private/var), so the paths Keel records are the ones compared here.
        home = GitFixture.realPath(base)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: base)
        super.tearDown()
    }

    // MARK: - Helpers

    private func write(_ text: String, to path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }

    private func read(_ path: String) -> String? {
        fm.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    private func mode(of path: String) -> Int? {
        ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber)?.intValue
    }

    /// Every file in a folder, as paths relative to it.
    private func allFiles(in folder: String) -> [String] {
        (fm.enumerator(atPath: folder)?.allObjects as? [String] ?? []).filter { relative in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: folder + "/" + relative, isDirectory: &isDir) && !isDir.boolValue
        }
    }

    private var claudeDir: String { home + "/.claude" }
    private var codexDir: String { home + "/.codex" }
    private var folders: BackupFolders { BackupFolders(claudeDirs: [claudeDir], codexDirs: [codexDir]) }
    private var service: BackupService { BackupService(paths: paths, keelVersion: "9.9.9") }

    /// A home folder with a bit of everything, including things a backup must never hold.
    private func makeHome() {
        write(#"{"env":{"ANTHROPIC_API_KEY":"sk-ant-SECRET1"},"apiKeyHelper":"~/bin/key.sh","model":"opus"}"#,
              to: claudeDir + "/settings.json")
        write("# Be brief\n", to: claudeDir + "/CLAUDE.md")
        write("Review the diff.\n", to: claudeDir + "/commands/review.md")
        write("token\n", to: claudeDir + "/commands/.env")
        write(#"{"claudeAiOauth":{"accessToken":"SIGNIN-SECRET"}}"#, to: claudeDir + "/.credentials.json")
        write(#"{"type":"user","message":"TRANSCRIPT-TEXT"}"#, to: claudeDir + "/projects/-code-app/one.jsonl")
        write(#"{"display":"HISTORY-TEXT"}"#, to: claudeDir + "/history.jsonl")
        write(#"{"plugins":{}}"#, to: claudeDir + "/plugins/installed_plugins.json")
        write(#"{"projects":{"/code/app":{"history":[{"display":"PROMPT-TEXT"}],"allowedTools":[]}}}"#,
              to: home + "/.claude.json")
        write("model = \"o3\"\n[mcp_servers.gh.env]\nGITHUB_TOKEN = \"ghp_SECRET2\"\n", to: codexDir + "/config.toml")
        write(#"{"OPENAI_API_KEY":"SIGNIN-CODEX"}"#, to: codexDir + "/auth.json")
        write("Ship small.\n", to: codexDir + "/prompts/ship.md")
        write("export OPENAI_API_KEY=sk-SHELL-SECRET\n", to: home + "/.zshrc")
    }

    // MARK: - One backup

    func testABackupHoldsSettingsOnlyWithTheRightModes() throws {
        makeHome()
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let result = try service.backUp(reason: .manual, folders: folders, now: when)

        XCTAssertEqual((result.folder as NSString).deletingLastPathComponent, paths.backupsDir)
        XCTAssertTrue(BackupRules.isBackupFolderName(result.name), result.name)
        XCTAssertFalse(result.reused)
        let files = Set(allFiles(in: result.folder))
        for expected in ["claude/.claude/settings.json", "claude/.claude/CLAUDE.md", "claude/.claude/commands/review.md",
                         "claude/.claude/plugins/installed_plugins.json", "home/.claude.json",
                         "codex/.codex/config.toml", "codex/.codex/prompts/ship.md", "manifest.json", "README.txt"] {
            XCTAssertTrue(files.contains(expected), expected)
        }
        XCTAssertFalse(files.contains { $0.hasPrefix("shell/") }, "shell files are never copied")
        for file in files {
            for never in [".credentials.json", "auth.json", "history.jsonl", ".env"] {
                XCTAssertFalse(file.hasSuffix("/" + never), file)
            }
            XCTAssertFalse(file.contains("projects/"), file)
            let content = read(result.folder + "/" + file) ?? ""
            for secret in ["sk-ant-SECRET1", "SIGNIN-SECRET", "TRANSCRIPT-TEXT", "HISTORY-TEXT", "PROMPT-TEXT",
                           "ghp_SECRET2", "SIGNIN-CODEX", "sk-SHELL-SECRET"] {
                XCTAssertFalse(content.contains(secret), "\(secret) in \(file)")
            }
            XCTAssertEqual(mode(of: result.folder + "/" + file), 0o600, file)
        }
        XCTAssertEqual(mode(of: result.folder), 0o700)
        XCTAssertEqual(mode(of: paths.backupsDir), 0o700)
        XCTAssertTrue(read(result.folder + "/claude/.claude/settings.json")?.contains("~/bin/key.sh") ?? false,
                      "the helper command is kept")

        let manifest = try XCTUnwrap(service.manifest(inFolder: result.folder))
        XCTAssertEqual(manifest.why, "you asked")
        XCTAssertEqual(manifest.kind, BackupManifest.manualKind)
        XCTAssertEqual(manifest.keelVersion, "9.9.9")
        XCTAssertEqual(manifest.when, when)
        let settings = try XCTUnwrap(manifest.files.first { $0.original == claudeDir + "/settings.json" })
        XCTAssertEqual(settings.saved, "claude/.claude/settings.json")
        XCTAssertEqual(settings.bytes, fm.contents(atPath: result.folder + "/" + settings.saved)?.count)
        XCTAssertNil(settings.link)
        let zshrc = try XCTUnwrap(manifest.fingerprints.first { $0.original == home + "/.zshrc" })
        XCTAssertEqual(zshrc.bytes, "export OPENAI_API_KEY=sk-SHELL-SECRET\n".utf8.count)
        XCTAssertEqual(zshrc.sha256.count, 64)

        let readme = read(result.folder + "/README.txt") ?? ""
        XCTAssertTrue(readme.contains("<removed by Keel: secret>"))
        XCTAssertTrue(readme.contains("Keychain"))
        XCTAssertTrue(readme.contains("claude/.claude/settings.json  ->  ~/.claude/settings.json"))

        XCTAssertEqual(service.newestBackup()?.path, result.folder)
        XCTAssertTrue(service.hasAnyBackup)
    }

    func testALinkIsFollowedAndRecorded() throws {
        let real = home + "/dotfiles/claude-settings.json"
        write(#"{"model":"opus"}"#, to: real)
        try fm.createDirectory(atPath: claudeDir, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: claudeDir + "/settings.json", withDestinationPath: real)

        let result = try service.backUp(reason: .manual, folders: folders)

        XCTAssertEqual(read(result.folder + "/claude/.claude/settings.json"), #"{"model":"opus"}"#)
        let manifest = try XCTUnwrap(service.manifest(inFolder: result.folder))
        let entry = try XCTUnwrap(manifest.files.first { $0.saved == "claude/.claude/settings.json" })
        XCTAssertEqual(entry.link, real)
        XCTAssertEqual(entry.original, claudeDir + "/settings.json")
        let link = try fm.destinationOfSymbolicLink(atPath: claudeDir + "/settings.json")
        XCTAssertEqual(link, real, "the link itself is left as it was")
    }

    func testAFolderOverTheCapIsLeftOutAndSaysSo() throws {
        write("small\n", to: claudeDir + "/skills/a/SKILL.md")
        fm.createFile(atPath: claudeDir + "/skills/a/big.bin", contents: Data(count: BackupRules.folderCapBytes + 1))

        let result = try service.backUp(reason: .manual, folders: folders)

        XCTAssertFalse(fm.fileExists(atPath: result.folder + "/claude/.claude/skills"))
        let manifest = try XCTUnwrap(service.manifest(inFolder: result.folder))
        let skip = try XCTUnwrap(manifest.skipped.first { $0.original == claudeDir + "/skills" })
        XCTAssertTrue(skip.why.contains("5 MB"), skip.why)
    }

    // MARK: - Pruning and reuse

    func testTheNewestTenAutomaticBackupsStayWithYoursAndTheFirstOne() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try service.backUp(reason: .firstLaunch, folders: folders, now: start)
        let mine = try service.backUp(reason: .manual, folders: folders, now: start.addingTimeInterval(1))
        var automatic: [BackupResult] = []
        for index in 0..<12 {
            automatic.append(try service.backUp(reason: .beforeAddingAccount, folders: folders,
                                                now: start.addingTimeInterval(Double(10 + index))))
        }
        let names = Set(service.backupNames())
        XCTAssertEqual(names.count, 12, "ten automatic, yours and the first-launch one")
        XCTAssertTrue(names.contains(first.name))
        XCTAssertTrue(names.contains(mine.name))
        XCTAssertFalse(names.contains(automatic[0].name))
        XCTAssertFalse(names.contains(automatic[1].name))
        XCTAssertTrue(names.contains(automatic[11].name))
    }

    func testAnUnchangedFolderUsesTheNewestBackupAgain() throws {
        write(#"{"model":"opus"}"#, to: claudeDir + "/settings.json")
        let one = try service.backUp(reason: .beforeConnecting(folder: "~/.claude"), claudeFolder: claudeDir,
                                     folders: folders, now: Date(timeIntervalSince1970: 1_800_000_000))
        let two = try service.backUp(reason: .beforeConnecting(folder: "~/.claude"), claudeFolder: claudeDir,
                                     folders: folders, now: Date(timeIntervalSince1970: 1_800_000_100))
        XCTAssertFalse(one.reused)
        XCTAssertTrue(two.reused)
        XCTAssertEqual(two.folder, one.folder)

        write(#"{"model":"sonnet"}"#, to: claudeDir + "/settings.json")
        let three = try service.backUp(reason: .beforeConnecting(folder: "~/.claude"), claudeFolder: claudeDir,
                                       folders: folders, now: Date(timeIntervalSince1970: 1_800_000_200))
        XCTAssertFalse(three.reused)
        XCTAssertEqual(service.backupNames().count, 2)
    }

    func testAnUnchangedCodexFolderUsesTheNewestBackupAgain() throws {
        write(#"{"hooks":{}}"#, to: codexDir + "/hooks.json")
        let one = try service.backUp(reason: .beforeUpdatingHooks(folder: "~/.codex"), codexFolder: codexDir,
                                     folders: folders, now: Date(timeIntervalSince1970: 1_800_000_000))
        let two = try service.backUp(reason: .beforeUpdatingHooks(folder: "~/.codex"), codexFolder: codexDir,
                                     folders: folders, now: Date(timeIntervalSince1970: 1_800_000_100))
        XCTAssertFalse(one.reused)
        XCTAssertTrue(two.reused)
        XCTAssertEqual(two.folder, one.folder)

        write(#"{"hooks":{"Stop":[]}}"#, to: codexDir + "/hooks.json")
        let three = try service.backUp(reason: .beforeUpdatingHooks(folder: "~/.codex"), codexFolder: codexDir,
                                       folders: folders, now: Date(timeIntervalSince1970: 1_800_000_200))
        XCTAssertFalse(three.reused)
        XCTAssertEqual(service.backupNames().count, 2)
    }

    /// The setup's "Back up now": the newest backup (usually the first-launch one) while it holds every folder as it
    /// is; a new one once a file changed or a folder it never looked at is asked for.
    func testTheSetupsBackupUsesTheNewestOneWhileEveryFolderIsUnchanged() throws {
        write(#"{"model":"opus"}"#, to: claudeDir + "/settings.json")
        write("model = \"o3\"\n", to: codexDir + "/config.toml")
        let one = try service.backUp(reason: .firstLaunch, folders: folders, now: Date(timeIntervalSince1970: 1_800_000_000))
        let two = try service.backUpUnlessHeld(reason: .manual, folders: folders,
                                               now: Date(timeIntervalSince1970: 1_800_000_100))
        XCTAssertFalse(one.reused)
        XCTAssertTrue(two.reused)
        XCTAssertEqual(two.folder, one.folder)
        XCTAssertEqual(two.fileCount, one.fileCount)

        write("model = \"o4\"\n", to: codexDir + "/config.toml")
        let three = try service.backUpUnlessHeld(reason: .manual, folders: folders,
                                                 now: Date(timeIntervalSince1970: 1_800_000_200))
        XCTAssertFalse(three.reused, "a Codex file changed")

        let work = home + "/.claude-work"
        write(#"{"model":"sonnet"}"#, to: work + "/settings.json")
        let four = try service.backUpUnlessHeld(reason: .manual,
                                                folders: BackupFolders(claudeDirs: [claudeDir, work], codexDirs: [codexDir]),
                                                now: Date(timeIntervalSince1970: 1_800_000_300))
        XCTAssertFalse(four.reused, "the newest backup never looked at ~/.claude-work")
        XCTAssertEqual(service.backupNames().count, 3)
    }

    // MARK: - Never outside Backups

    func testABackupsFolderThatIsALinkIsNeverWrittenThrough() throws {
        makeHome()
        try paths.ensureSupportDirs()
        let elsewhere = home + "/elsewhere"
        try fm.createDirectory(atPath: elsewhere, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: paths.backupsDir, withDestinationPath: elsewhere)

        XCTAssertThrowsError(try service.backUp(reason: .manual, folders: folders)) { error in
            XCTAssertNotNil(error as? BackupError)
        }
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: elsewhere)) ?? ["?"], [])
    }

    func testKnownFoldersFindsTheAccountFoldersOnDisk() throws {
        write("{}", to: claudeDir + "/settings.json")
        write("{}", to: home + "/.claude-work/settings.json")
        write("model = \"o3\"\n", to: codexDir + "/config.toml")
        let known = service.knownFolders()
        XCTAssertTrue(known.claudeDirs.contains(claudeDir))
        XCTAssertTrue(known.claudeDirs.contains(home + "/.claude-work"))
        XCTAssertTrue(known.codexDirs.contains(codexDir))
    }

    // MARK: - Connect and Disconnect take the snapshot first

    func testConnectTakesTheSnapshotBeforeAnyChange() throws {
        let original = #"{"model":"opus"}"#
        write(original, to: claudeDir + "/settings.json")
        let integration = ClaudeIntegration(paths: paths)
        var calls: [(String, BackupReason, String?)] = []
        let settingsPath = claudeDir + "/settings.json"
        integration.backupBeforeChange = { dir, reason in
            calls.append((dir, reason, self.read(settingsPath)))
        }

        try integration.connect(profileDir: claudeDir)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.0, claudeDir)
        XCTAssertEqual(calls.first?.1, .beforeConnecting(folder: "~/.claude"))
        XCTAssertEqual(calls.first?.2, original, "the file was still as the user left it")
        XCTAssertTrue(integration.isConnected(profileDir: claudeDir))

        try integration.connect(profileDir: claudeDir)
        XCTAssertEqual(calls.count, 1, "nothing to change, so no backup")

        try integration.disconnect(profileDir: claudeDir)
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.last?.1, .beforeDisconnecting(folder: "~/.claude"))
    }

    func testAFailedSnapshotStopsConnectUntilThePersonSaysGoOn() throws {
        let original = #"{"model":"opus"}"#
        write(original, to: claudeDir + "/settings.json")
        let integration = ClaudeIntegration(paths: paths)
        integration.backupBeforeChange = { _, _ in throw BackupError.failed("the disk is full") }

        XCTAssertThrowsError(try integration.connect(profileDir: claudeDir)) { error in
            XCTAssertEqual(error as? BackupError, .failed("the disk is full"))
            XCTAssertEqual(error.localizedDescription, "Couldn't back up first: the disk is full.")
        }
        XCTAssertEqual(read(claudeDir + "/settings.json"), original, "nothing changed")
        XCTAssertFalse(BackupFiles.exists(forFile: claudeDir + "/settings.json"))

        try integration.connect(profileDir: claudeDir, skipBackup: true)
        XCTAssertTrue(integration.isConnected(profileDir: claudeDir))
    }
}
