// ClaudeGuardTests.swift
// Tests for the Claude Code side of Session limits: the pure settings.json edits for the guard hooks,
// the file side in a throw-away home folder (backups, Connect interplay), and the status line cost.
import XCTest
@testable import KeelCore

final class ClaudeGuardEditorTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private var userSettings: [String: Any] {
        [
            "model": "opus",
            "hooks": [
                "PreToolUse": [
                    ["matcher": "Bash", "hooks": [["type": "command", "command": "my-check.sh"] as [String: Any]]] as [String: Any]
                ],
                "Stop": [
                    ["hooks": [["type": "command", "command": "echo done"] as [String: Any]]] as [String: Any]
                ]
            ] as [String: Any]
        ]
    }

    private func groups(_ settings: [String: Any], _ event: String) -> [[String: Any]] {
        ((settings["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }

    private func commands(_ settings: [String: Any], _ event: String) -> [String] {
        groups(settings, event).flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }
    }

    func testAddGuardAddsBothEventsAndKeepsEverythingElse() {
        let out = ClaudeSettingsEditor.addGuard(settings: userSettings, binDir: bin)
        XCTAssertEqual(out["model"] as? String, "opus")
        XCTAssertEqual(commands(out, "Stop"), ["echo done"])
        XCTAssertEqual(commands(out, "PreToolUse"), ["my-check.sh", "\"\(bin)/keel-guard.sh\" claude PreToolUse"])
        XCTAssertEqual(commands(out, "UserPromptSubmit"), ["\"\(bin)/keel-guard.sh\" claude UserPromptSubmit"])
        XCTAssertTrue(ClaudeSettingsEditor.hasGuard(out))
    }

    func testGuardGroupsHaveTheRightMatcherAndTimeout() {
        let out = ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin)
        let pre = groups(out, "PreToolUse").first
        XCTAssertEqual(pre?["matcher"] as? String, "*")
        XCTAssertNil(groups(out, "UserPromptSubmit").first?["matcher"])
        let entry = (pre?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(entry?["type"] as? String, "command")
        XCTAssertEqual((entry?["timeout"] as? NSNumber)?.intValue, 5)
    }

    func testAddGuardTwiceChangesNothing() {
        let once = ClaudeSettingsEditor.addGuard(settings: userSettings, binDir: bin)
        let twice = ClaudeSettingsEditor.addGuard(settings: once, binDir: bin)
        XCTAssertTrue(NSDictionary(dictionary: once).isEqual(to: twice))
    }

    func testAStaleGuardPathIsReplacedNotDoubled() {
        let old = ClaudeSettingsEditor.addGuard(settings: userSettings, binDir: "/old/bin")
        let moved = ClaudeSettingsEditor.addGuard(settings: old, binDir: bin)
        XCTAssertEqual(commands(moved, "PreToolUse"), ["my-check.sh", "\"\(bin)/keel-guard.sh\" claude PreToolUse"])
        XCTAssertEqual(commands(moved, "UserPromptSubmit").count, 1)
    }

    func testRemoveGuardRestoresTheOriginal() {
        let added = ClaudeSettingsEditor.addGuard(settings: userSettings, binDir: bin)
        let removed = ClaudeSettingsEditor.removeGuard(settings: added)
        XCTAssertTrue(NSDictionary(dictionary: removed).isEqual(to: userSettings))
        XCTAssertFalse(ClaudeSettingsEditor.hasGuard(removed))
    }

    func testRemoveGuardFromAnEmptyFileLeavesNothing() {
        let removed = ClaudeSettingsEditor.removeGuard(settings: ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin))
        XCTAssertTrue(removed.isEmpty)
    }

    func testRemoveGuardKeepsTendsOtherHooks() {
        let connected = ClaudeSettingsEditor.connect(settings: userSettings, binDir: bin)
        let both = ClaudeSettingsEditor.addGuard(settings: connected, binDir: bin)
        let removed = ClaudeSettingsEditor.removeGuard(settings: both)
        XCTAssertTrue(ClaudeSettingsEditor.isConnected(removed))
        XCTAssertFalse(ClaudeSettingsEditor.hasGuard(removed))
        XCTAssertTrue(NSDictionary(dictionary: removed).isEqual(to: connected))
    }

    func testDisconnectAlsoRemovesTheGuard() {
        let both = ClaudeSettingsEditor.addGuard(settings: ClaudeSettingsEditor.connect(settings: userSettings, binDir: bin), binDir: bin)
        let out = ClaudeSettingsEditor.disconnect(settings: both, originalStatusLine: nil)
        XCTAssertFalse(ClaudeSettingsEditor.hasGuard(out))
        XCTAssertFalse(ClaudeSettingsEditor.isConnected(out))
        XCTAssertEqual(commands(out, "PreToolUse"), ["my-check.sh"])
        XCTAssertEqual(commands(out, "Stop"), ["echo done"])
    }

    // MARK: - Removing the guard must not touch anything that is not Keel's

    func testRemoveGuardOnAnEmptyHooksTableChangesNothing() {
        let input: [String: Any] = ["hooks": [String: Any]()]
        XCTAssertTrue(NSDictionary(dictionary: ClaudeSettingsEditor.removeGuard(settings: input)).isEqual(to: input))
        let withModel: [String: Any] = ["model": "opus", "hooks": [String: Any]()]
        XCTAssertTrue(NSDictionary(dictionary: ClaudeSettingsEditor.removeGuard(settings: withModel)).isEqual(to: withModel))
    }

    func testRemoveGuardKeepsTheUsersEmptyEventList() {
        let input: [String: Any] = ["hooks": ["Stop": [[String: Any]]()]]
        XCTAssertTrue(NSDictionary(dictionary: ClaudeSettingsEditor.removeGuard(settings: input)).isEqual(to: input))
        // And after an add / remove round trip.
        let back = ClaudeSettingsEditor.removeGuard(settings: ClaudeSettingsEditor.addGuard(settings: input, binDir: bin))
        XCTAssertTrue(NSDictionary(dictionary: back).isEqual(to: input))
    }

    func testDisconnectKeepsAnEmptyEventListItNeverTouched() {
        let input: [String: Any] = ["hooks": ["PreCompact": [[String: Any]]()]]
        let connected = ClaudeSettingsEditor.connect(settings: input, binDir: bin)
        let out = ClaudeSettingsEditor.disconnect(settings: connected, originalStatusLine: nil)
        XCTAssertEqual(((out["hooks"] as? [String: Any])?["PreCompact"] as? [[String: Any]])?.count, 0)
    }

    func testHasGuardNeedsBothEvents() {
        var out = ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin)
        var hooks = out["hooks"] as? [String: Any] ?? [:]
        hooks["UserPromptSubmit"] = nil
        out["hooks"] = hooks
        XCTAssertFalse(ClaudeSettingsEditor.hasGuard(out))
    }

    func testAnUnknownShapeIsRefused() {
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedGuardShape(["hooks": "nope"]))
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedGuardShape(["hooks": ["PreToolUse": "nope"]]))
        XCTAssertNil(ClaudeSettingsEditor.unexpectedGuardShape([:]))
        XCTAssertNil(ClaudeSettingsEditor.unexpectedGuardShape(userSettings))
        // An odd shape in an event the guard does not touch is not our business.
        XCTAssertNil(ClaudeSettingsEditor.unexpectedGuardShape(["hooks": ["Stop": "nope"]]))
    }
}

final class ClaudeGuardFileTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var profile: String { home + "/.claude" }
    private var settingsPath: String { profile + "/settings.json" }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-claude-guard-" + UUID().uuidString
        try? fm.createDirectory(atPath: profile, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func readSettings() -> [String: Any] {
        guard let data = fm.contents(atPath: settingsPath),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    private func writeSettings(_ text: String) {
        fm.createFile(atPath: settingsPath, contents: Data(text.utf8))
    }

    func testAddGuardOnAProfileThatWasNeverConnectedSavesABackupFirst() throws {
        writeSettings(#"{"model":"opus"}"#)
        let integration = ClaudeIntegration(paths: paths)
        try integration.addGuard(profileDir: profile)
        XCTAssertTrue(integration.hasGuard(profileDir: profile))
        XCTAssertEqual(readSettings()["model"] as? String, "opus")
        XCTAssertTrue(fm.fileExists(atPath: settingsPath + ".keel-backup"))
        let backup = String(decoding: fm.contents(atPath: settingsPath + ".keel-backup") ?? Data(), as: UTF8.self)
        XCTAssertFalse(backup.contains("keel-guard"))
        // The script was written and is executable.
        XCTAssertTrue(fm.isExecutableFile(atPath: paths.guardScript))
    }

    func testAddGuardOnAConnectedProfileMakesNoSecondBackup() throws {
        writeSettings(#"{"model":"opus"}"#)
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: profile)
        let backupBefore = fm.contents(atPath: settingsPath + ".keel-backup")
        try integration.addGuard(profileDir: profile)
        XCTAssertEqual(fm.contents(atPath: settingsPath + ".keel-backup"), backupBefore)
        XCTAssertTrue(integration.hasGuard(profileDir: profile))
        XCTAssertTrue(ClaudeSettingsEditor.isConnected(readSettings()))
    }

    func testAddGuardIsIdempotent() throws {
        writeSettings("{}")
        let integration = ClaudeIntegration(paths: paths)
        try integration.addGuard(profileDir: profile)
        let first = fm.contents(atPath: settingsPath)
        try integration.addGuard(profileDir: profile)
        XCTAssertEqual(fm.contents(atPath: settingsPath), first)
    }

    func testRemoveGuardKeepsTheRest() throws {
        writeSettings(#"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo done"}]}]}}"#)
        let integration = ClaudeIntegration(paths: paths)
        try integration.addGuard(profileDir: profile)
        try integration.removeGuard(profileDir: profile)
        XCTAssertFalse(integration.hasGuard(profileDir: profile))
        XCTAssertEqual(readSettings()["model"] as? String, "opus")
        XCTAssertNotNil((readSettings()["hooks"] as? [String: Any])?["Stop"])
    }

    func testRemoveGuardDeletesAFileTendCreatedAndNothingElse() throws {
        let integration = ClaudeIntegration(paths: paths)
        try integration.addGuard(profileDir: profile)       // no settings.json before: Keel creates it
        XCTAssertTrue(fm.fileExists(atPath: settingsPath))
        try integration.removeGuard(profileDir: profile)
        XCTAssertFalse(fm.fileExists(atPath: settingsPath))
    }

    func testRemoveGuardLeavesAFileWithAnEmptyHooksTableAlone() throws {
        writeSettings(#"{"hooks":{}}"#)
        try ClaudeIntegration(paths: paths).removeGuard(profileDir: profile)
        XCTAssertTrue(fm.fileExists(atPath: settingsPath))
        XCTAssertEqual(String(decoding: fm.contents(atPath: settingsPath) ?? Data(), as: UTF8.self), #"{"hooks":{}}"#)
    }

    func testRemoveGuardOnAFileTendCannotReadAndNeverTouchedDoesNotThrow() {
        writeSettings("// my notes, not JSON")
        XCTAssertNoThrow(try ClaudeIntegration(paths: paths).removeGuard(profileDir: profile))
        XCTAssertEqual(String(decoding: fm.contents(atPath: settingsPath) ?? Data(), as: UTF8.self), "// my notes, not JSON")
    }

    func testRemoveGuardOnAnUnreadableFileThatMentionsTheGuardStillReportsIt() {
        writeSettings("{ broken keel-guard.sh")
        XCTAssertThrowsError(try ClaudeIntegration(paths: paths).removeGuard(profileDir: profile))
    }

    func testRefreshKeepsTheGuardScriptCurrentOnAMacWithoutTheClaudeHook() throws {
        try fm.createDirectory(atPath: paths.binDir, withIntermediateDirectories: true)
        fm.createFile(atPath: paths.guardScript, contents: Data("old".utf8))
        ClaudeIntegration(paths: paths).refreshScriptsIfInstalled()
        let script = String(decoding: fm.contents(atPath: paths.guardScript) ?? Data(), as: UTF8.self)
        XCTAssertTrue(script.hasPrefix("#!/bin/sh"))
        XCTAssertFalse(fm.fileExists(atPath: paths.binDir + "/" + KeelScripts.hookName), "no Claude hook was added")
    }

    func testRemoveGuardWithNoFileDoesNothing() throws {
        XCTAssertNoThrow(try ClaudeIntegration(paths: paths).removeGuard(profileDir: profile))
        XCTAssertFalse(fm.fileExists(atPath: settingsPath))
    }

    func testAnUnknownHooksShapeLeavesTheFileAlone() {
        writeSettings(#"{"hooks":{"PreToolUse":"custom"}}"#)
        let before = fm.contents(atPath: settingsPath)
        XCTAssertThrowsError(try ClaudeIntegration(paths: paths).addGuard(profileDir: profile))
        XCTAssertEqual(fm.contents(atPath: settingsPath), before)
        XCTAssertFalse(fm.fileExists(atPath: settingsPath + ".keel-backup"))
    }

    func testAMissingProfileFolderIsRefused() {
        XCTAssertThrowsError(try ClaudeIntegration(paths: paths).addGuard(profileDir: home + "/.nope"))
        XCTAssertFalse(fm.fileExists(atPath: home + "/.nope"))
    }

    func testDisconnectRemovesTheGuardToo() throws {
        writeSettings("{}")
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: profile)
        try integration.addGuard(profileDir: profile)
        try integration.disconnect(profileDir: profile)
        XCTAssertFalse(integration.hasGuard(profileDir: profile))
        XCTAssertFalse(ClaudeSettingsEditor.isConnected(readSettings()))
    }

    func testScriptsRefreshKeepsTheGuardScriptOnlyWhenItWasInstalled() throws {
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: profile)
        XCTAssertFalse(fm.fileExists(atPath: paths.guardScript), "Connect alone installs no guard script")
        try integration.addGuard(profileDir: profile)
        XCTAssertTrue(fm.fileExists(atPath: paths.guardScript))
    }
}

final class ClaudeCostParserTests: XCTestCase {
    private func parse(_ payload: String) -> StatusSnapshot? {
        let json = #"{"t":1800000000,"cfg":"/p","payload":\#(payload)}"#
        return ClaudeStatusParser.parse(data: Data(json.utf8), now: Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testCostIsRead() {
        XCTAssertEqual(parse(#"{"session_id":"s","cost":{"total_cost_usd":5.25,"total_duration_ms":99}}"#)?.costUSD, 5.25)
    }

    func testMissingOrOddCostIsNil() {
        XCTAssertNil(parse(#"{"session_id":"s"}"#)?.costUSD)
        XCTAssertNil(parse(#"{"session_id":"s","cost":{}}"#)?.costUSD)
        XCTAssertNil(parse(#"{"session_id":"s","cost":{"total_cost_usd":-1}}"#)?.costUSD)
        XCTAssertNil(parse(#"{"session_id":"s","cost":"free"}"#)?.costUSD)
    }

    func testContextWindowTokensAreNotACost() {
        let s = parse(#"{"session_id":"s","context_window":{"total_input_tokens":900000,"total_output_tokens":1}}"#)
        XCTAssertNil(s?.costUSD)
    }

    func testZeroCostIsZero() {
        XCTAssertEqual(parse(#"{"session_id":"s","cost":{"total_cost_usd":0}}"#)?.costUSD, 0)
    }
}
