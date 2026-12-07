// ConnectJourneyTests.swift
// "Show limits and status" as a person meets it, end to end on one settings.json in a throw-away home folder: turn it
// on (Connect), turn on the pause guard and "Answer permission prompts in Keel", then turn everything off again in the
// order the app allows. The person's settings must come back byte for byte (their key order, spacing and final
// newline, their own hooks and status line), a snapshot must be asked for before every change, and the `.keel-backup`
// must be the file's bytes as they were before Keel. While Keel's entries are in, every line of the person's stays as
// it was (a `git diff` shows only Keel's). The unit tests check each edit alone; this checks them one after another.
import XCTest
@testable import KeelCore

final class ConnectJourneyTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var profile: String { home + "/.claude" }
    private var settingsFile: String { profile + "/settings.json" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        base = NSTemporaryDirectory() + "keel-connect-journey-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = GitFixture.realPath(base)
        try fm.createDirectory(atPath: home + "/.claude", withIntermediateDirectories: true)
    }

    override func tearDown() {
        if !base.isEmpty { try? fm.removeItem(atPath: base) }
        super.tearDown()
    }

    /// settings.json the way Claude Code writes it (two-space indent, its own key order), with a hook and a status
    /// line of the person's and settings Keel never touches.
    private let claudeCodeFile = """
    {
      "model": "opus",
      "permissions": {
        "allow": [
          "Bash(npm test:*)"
        ]
      },
      "hooks": {
        "PreToolUse": [
          {
            "matcher": "Bash",
            "hooks": [
              {
                "type": "command",
                "command": "~/bin/audit.sh"
              }
            ]
          }
        ]
      },
      "statusLine": {
        "type": "command",
        "command": "~/.claude/statusline.sh",
        "padding": 0
      },
      "alwaysThinkingEnabled": true
    }

    """

    private func journeyParse(_ data: Data?) throws -> NSDictionary {
        let bytes = try XCTUnwrap(data, "settings.json is there")
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: bytes) as? NSDictionary)
    }

    /// An integration that records the snapshot backups it asks for (the app's BackupService in real use).
    private func journeyIntegration(recording reasons: @escaping (BackupReason) -> Void) -> ClaudeIntegration {
        let integration = ClaudeIntegration(paths: paths)
        integration.backupBeforeChange = { _, reason in reasons(reason) }
        return integration
    }

    /// The copies of the person's status line Keel keeps while connected (none once Disconnect put it back).
    private func journeySavedStatusLines() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: paths.origStatusLineDir)) ?? []).sorted()
    }

    // MARK: - Everything on, then everything off

    func testEverythingOnThenOffGivesThePersonsSettingsBack() throws {
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: Data(claudeCodeFile.utf8)))
        let before = try journeyParse(Data(claudeCodeFile.utf8))
        var reasons: [BackupReason] = []
        let integration = journeyIntegration { reasons.append($0) }

        // On: Show limits and status, the pause guard (with the long wait), permission prompts in Keel.
        try integration.connect(profileDir: profile)
        try integration.addGuard(profileDir: profile, allowWait: true)
        try integration.addAsk(profileDir: profile)
        XCTAssertTrue(integration.isConnected(profileDir: profile))
        XCTAssertTrue(integration.hasGuard(profileDir: profile))
        XCTAssertTrue(integration.hasAsk(profileDir: profile))

        // While on, the person's own hook still runs first and their status line is kept to run and to put back.
        let on = try journeyParse(fm.contents(atPath: settingsFile))
        let pre = try XCTUnwrap((on["hooks"] as? NSDictionary)?["PreToolUse"] as? [NSDictionary])
        let firstCommand = ((pre.first?["hooks"] as? [NSDictionary])?.first)?["command"] as? String
        XCTAssertEqual(firstCommand, "~/bin/audit.sh")
        XCTAssertEqual(integration.savedStatusLineCommand(profileDir: profile), "~/.claude/statusline.sh")
        XCTAssertEqual(on["model"] as? String, "opus")
        XCTAssertEqual(on["alwaysThinkingEnabled"] as? Bool, true)
        // The person's own lines are still there as they wrote them, in their order and spacing.
        let onText = String(decoding: fm.contents(atPath: settingsFile) ?? Data(), as: UTF8.self)
        XCTAssertTrue(onText.hasPrefix("""
        {
          "model": "opus",
          "permissions": {
            "allow": [
              "Bash(npm test:*)"
            ]
          },
          "hooks": {
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "~/bin/audit.sh"
                  }
                ]
              },
        """), onText)
        XCTAssertTrue(onText.hasSuffix("    \"padding\": 0\n  },\n  \"alwaysThinkingEnabled\": true\n}\n"), onText)

        // Off, one switch at a time.
        try integration.removeAsk(profileDir: profile)
        try integration.removeGuard(profileDir: profile)
        try integration.disconnect(profileDir: profile)

        XCTAssertEqual(try journeyParse(fm.contents(atPath: settingsFile)), before, "the person's settings")
        XCTAssertEqual(fm.contents(atPath: settingsFile), Data(claudeCodeFile.utf8), "byte for byte")
        XCTAssertFalse(integration.isConnected(profileDir: profile))
        XCTAssertEqual(journeySavedStatusLines(), [], "the status line is back in the file, so Keel's copy goes")
        // The backup next to the file is the file as it was before Keel, byte for byte.
        XCTAssertEqual(fm.contents(atPath: settingsFile + ".keel-backup"), Data(claudeCodeFile.utf8))
        // A snapshot was asked for before each of the six changes, with the folder as the screen shows it.
        XCTAssertEqual(reasons, [.beforeConnecting(folder: "~/.claude"),
                                 .beforeUpdatingHooks(folder: "~/.claude"),
                                 .beforeUpdatingHooks(folder: "~/.claude"),
                                 .beforeUpdatingHooks(folder: "~/.claude"),
                                 .beforeUpdatingHooks(folder: "~/.claude"),
                                 .beforeDisconnecting(folder: "~/.claude")])
    }

    func testDisconnectAloneTakesOutTheGuardAndThePromptsToo() throws {
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: Data(claudeCodeFile.utf8)))
        let before = try journeyParse(Data(claudeCodeFile.utf8))
        let integration = journeyIntegration { _ in }
        try integration.connect(profileDir: profile)
        try integration.addGuard(profileDir: profile)
        try integration.addAsk(profileDir: profile)

        try integration.disconnect(profileDir: profile)

        XCTAssertEqual(try journeyParse(fm.contents(atPath: settingsFile)), before)
        XCTAssertEqual(fm.contents(atPath: settingsFile), Data(claudeCodeFile.utf8), "byte for byte")
        XCTAssertFalse(integration.hasGuard(profileDir: profile))
        XCTAssertFalse(integration.hasAsk(profileDir: profile))
        // Turning the other two off afterwards finds nothing to do and writes nothing.
        let afterDisconnect = fm.contents(atPath: settingsFile)
        try integration.removeGuard(profileDir: profile)
        try integration.removeAsk(profileDir: profile)
        XCTAssertEqual(fm.contents(atPath: settingsFile), afterDisconnect)
    }

    func testConnectingAgainAfterAnEditKeepsTheEditAndBacksUpTheNewFile() throws {
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: Data(claudeCodeFile.utf8)))
        let integration = journeyIntegration { _ in }
        try integration.connect(profileDir: profile)
        try integration.disconnect(profileDir: profile)

        // The person changes their model by hand, then turns limits on again.
        var edited = try XCTUnwrap(try journeyParse(fm.contents(atPath: settingsFile)).mutableCopy() as? NSMutableDictionary)
        edited["model"] = "sonnet"
        let editedData = try JSONSerialization.data(withJSONObject: edited, options: [.prettyPrinted])
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: editedData))
        try integration.connect(profileDir: profile)
        try integration.disconnect(profileDir: profile)

        XCTAssertEqual(try journeyParse(fm.contents(atPath: settingsFile)), edited as NSDictionary)
        XCTAssertEqual(fm.contents(atPath: settingsFile), editedData, "the edited file, byte for byte")
        XCTAssertEqual(fm.contents(atPath: settingsFile + ".keel-backup"), editedData,
                       "the backup always means 'before the last Connect'")
    }

    // MARK: - Byte for byte without the backup

    func testWithoutTheBackupTheFileStillComesBackByteForByte() throws {
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: Data(claudeCodeFile.utf8)))
        let integration = journeyIntegration { _ in }
        try integration.connect(profileDir: profile)
        try integration.addGuard(profileDir: profile, allowWait: true)
        try integration.addAsk(profileDir: profile)
        // The backup is gone (deleted by hand): Keel's own layout-keeping write is all there is.
        try fm.removeItem(atPath: settingsFile + ".keel-backup")

        try integration.removeAsk(profileDir: profile)
        try integration.removeGuard(profileDir: profile)
        try integration.disconnect(profileDir: profile)

        XCTAssertEqual(fm.contents(atPath: settingsFile), Data(claudeCodeFile.utf8))
    }

    func testAnEmptyHooksTableOfThePersonsStays() throws {
        let file = "{\n  \"model\": \"opus\",\n  \"hooks\": {}\n}\n"
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: Data(file.utf8)))
        let integration = journeyIntegration { _ in }
        try integration.connect(profileDir: profile)
        try integration.addGuard(profileDir: profile)
        try integration.removeGuard(profileDir: profile)
        try integration.disconnect(profileDir: profile)
        XCTAssertEqual(fm.contents(atPath: settingsFile), Data(file.utf8), "\"hooks\": {} was the person's: it stays")
    }

    // MARK: - A settings.json in a dotfiles folder

    /// `~/.claude-dot/settings.json` is a link to `<home>/dotfiles/settings.json` (made here); returns the real file.
    private func journeyLinkedSettings(_ text: String) throws -> (profile: String, real: String) {
        let dotfiles = home + "/dotfiles"
        let linkedProfile = home + "/.claude-dot"
        try fm.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: linkedProfile, withIntermediateDirectories: true)
        let real = dotfiles + "/settings.json"
        XCTAssertTrue(fm.createFile(atPath: real, contents: Data(text.utf8)))
        try fm.createSymbolicLink(atPath: linkedProfile + "/settings.json", withDestinationPath: real)
        return (linkedProfile, real)
    }

    func testALinkedFilesCopyInKeelsFolderHasNoSecretAndTheFileComesBackExactly() throws {
        let text = #"{ "model":"opus" ,"env":{"ANTHROPIC_API_KEY":"sk-ant-secret","NOTE":"café"},"statusLine":{"type":"command","command":"~/mine.sh"} }"#
        let (linked, real) = try journeyLinkedSettings(text)
        let integration = journeyIntegration { _ in }

        try integration.connect(profileDir: linked)

        let copyPath = integration.linkBackupPath(for: integration.settingsURL(profileDir: linked))
        let copy = String(decoding: fm.contents(atPath: copyPath) ?? Data(), as: UTF8.self)
        XCTAssertFalse(copy.contains("sk-ant-secret"), "Keel's folder never holds the key")
        XCTAssertTrue(copy.contains(BackupFilters.placeholder))
        XCTAssertTrue(copy.contains("café"), "the rest is kept")
        XCTAssertFalse(fm.fileExists(atPath: real + ".keel-backup"), "nothing is written into the dotfiles folder")

        try integration.disconnect(profileDir: linked)

        XCTAssertEqual(fm.contents(atPath: real), Data(text.utf8), "the key and every byte are back")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: linked + "/settings.json"), "still a link")
    }

    func testAnOlderRawCopyInKeelsFolderLosesItsSecretAtLaunch() throws {
        let folder = BackupFiles.linkCopiesFolder(supportDir: paths.supportDir)
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let raw = "{\n  \"env\": {\n    \"GH_TOKEN\": \"ghp_secret\"\n  },\n  \"model\": \"opus\"\n}\n"
        let clean = "{\n  \"model\": \"opus\"\n}\n"
        XCTAssertTrue(fm.createFile(atPath: folder + "/a.keel-backup", contents: Data(raw.utf8)))
        XCTAssertTrue(fm.createFile(atPath: folder + "/b.keel-backup", contents: Data(clean.utf8)))

        XCTAssertEqual(BackupFiles.removeSecretsFromLinkCopies(supportDir: paths.supportDir), 1)

        let scrubbed = String(decoding: fm.contents(atPath: folder + "/a.keel-backup") ?? Data(), as: UTF8.self)
        XCTAssertEqual(scrubbed, raw.replacingOccurrences(of: "ghp_secret", with: BackupFilters.placeholder),
                       "only the value changes; the layout stays")
        XCTAssertEqual(fm.contents(atPath: folder + "/b.keel-backup"), Data(clean.utf8), "nothing to take out: untouched")
        XCTAssertEqual(((try? fm.attributesOfItem(atPath: folder + "/a.keel-backup"))?[.posixPermissions] as? NSNumber)?.intValue,
                       0o600)
    }

    func testAFileKeelMadeBehindALinkIsNeverDeleted() throws {
        let (linked, real) = try journeyLinkedSettings("{}")
        let integration = journeyIntegration { _ in }
        try integration.connect(profileDir: linked)
        // Keel's folder was wiped: no copy says the file was there before Keel.
        try fm.removeItem(atPath: BackupFiles.linkCopiesFolder(supportDir: paths.supportDir))

        try integration.disconnect(profileDir: linked)

        XCTAssertEqual(fm.contents(atPath: real), Data("{}".utf8), "written as {}, not deleted from the dotfiles folder")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: linked + "/settings.json"))
    }

    // MARK: - A file Keel may not write

    func testAReadOnlyFileGetsNoSnapshotAndNoBackupBeforeTheRefusal() throws {
        try XCTSkipIf(getuid() == 0, "file permissions do not apply to root")
        XCTAssertTrue(fm.createFile(atPath: settingsFile, contents: Data(claudeCodeFile.utf8)))
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: settingsFile)
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: settingsFile) }
        var reasons: [BackupReason] = []
        let integration = journeyIntegration { reasons.append($0) }

        XCTAssertThrowsError(try integration.addGuard(profileDir: profile))
        XCTAssertThrowsError(try integration.addAsk(profileDir: profile))

        XCTAssertEqual(reasons, [], "no snapshot of a file Keel will not change")
        XCTAssertFalse(fm.fileExists(atPath: settingsFile + ".keel-backup"))
        XCTAssertEqual(fm.contents(atPath: settingsFile), Data(claudeCodeFile.utf8))
    }

    // MARK: - A folder without settings.json

    func testAFolderWithoutSettingsHasNoneAgainAfterwards() throws {
        let integration = journeyIntegration { _ in }
        try integration.connect(profileDir: profile)
        try integration.addGuard(profileDir: profile)
        try integration.addAsk(profileDir: profile)
        XCTAssertTrue(fm.fileExists(atPath: settingsFile))

        try integration.disconnect(profileDir: profile)

        XCTAssertFalse(fm.fileExists(atPath: settingsFile), "Keel made the file, so no empty {} is left behind")
        XCTAssertFalse(fm.fileExists(atPath: settingsFile + ".keel-backup"), "there was nothing to back up")
        // Turning the other switches off later does not make a file.
        try integration.removeGuard(profileDir: profile)
        try integration.removeAsk(profileDir: profile)
        try integration.disconnect(profileDir: profile)
        XCTAssertFalse(fm.fileExists(atPath: settingsFile))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: profile), [], "nothing of Keel's is left in ~/.claude")
    }
}
