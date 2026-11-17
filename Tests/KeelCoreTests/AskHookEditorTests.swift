// AskHookEditorTests.swift
// Tests for the PermissionRequest entry Keel adds to Claude Code's settings.json and Codex's hooks.json:
// its exact shape, the timeout, adding twice, a moved folder, removing only Keel's entry, and the file service.
import XCTest
@testable import KeelCore

final class AskHookEditorTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private func entries(_ doc: [String: Any]) -> [[String: Any]] {
        let groups = ((doc["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]]) ?? []
        return groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
    }

    func testTheNumbersAreConsistent() {
        XCTAssertEqual(AskHookEditor.waitSeconds, AskRules.defaultCapSeconds)
        XCTAssertEqual(AskHookEditor.timeoutSeconds, AskHookEditor.waitSeconds + 30)
        XCTAssertTrue(KeelScripts.askScript.contains("cap=\(AskHookEditor.waitSeconds)"))
    }

    func testTheClaudeEntry() {
        let doc = AskHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        let groups = (doc["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]]
        XCTAssertEqual(groups?.count, 1)
        XCTAssertNil(groups?.first?["matcher"], "no matcher: every permission prompt")
        let entry = entries(doc).first
        XCTAssertEqual(entry?["type"] as? String, "command")
        XCTAssertEqual(entry?["command"] as? String, "\"\(bin)/keel-ask.sh\" claude PermissionRequest")
        XCTAssertEqual((entry?["timeout"] as? NSNumber)?.intValue, 150)
        XCTAssertNil(entry?["statusMessage"])
        XCTAssertTrue(AskHookEditor.hasAny(doc))
        XCTAssertTrue(AskHookEditor.hasCurrent(doc, binDir: bin, tool: "claude"))
    }

    func testTheCodexEntryAlsoHasAStatusMessage() {
        let doc = AskHookEditor.add(doc: [:], binDir: bin, tool: "codex")
        let entry = entries(doc).first
        XCTAssertEqual(entry?["command"] as? String, "\"\(bin)/keel-ask.sh\" codex PermissionRequest")
        XCTAssertEqual((entry?["timeout"] as? NSNumber)?.intValue, 150)
        XCTAssertEqual(entry?["statusMessage"] as? String, "Keel")
    }

    func testAddingTwiceChangesNothingAndAMovedFolderIsReplaced() {
        let once = AskHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        XCTAssertTrue(NSDictionary(dictionary: AskHookEditor.add(doc: once, binDir: bin, tool: "claude")).isEqual(to: once))
        let moved = AskHookEditor.add(doc: AskHookEditor.add(doc: [:], binDir: "/old", tool: "claude"), binDir: bin, tool: "claude")
        XCTAssertEqual(entries(moved).count, 1)
        XCTAssertTrue(AskHookEditor.hasCurrent(moved, binDir: bin, tool: "claude"))
        XCTAssertFalse(AskHookEditor.hasCurrent(once, binDir: "/elsewhere", tool: "claude"))
    }

    func testAnEntryWithAnotherTimeoutIsNotCurrent() {
        var doc = AskHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        var hooks = doc["hooks"] as! [String: Any]
        var groups = hooks["PermissionRequest"] as! [[String: Any]]
        var inner = groups[0]["hooks"] as! [[String: Any]]
        inner[0]["timeout"] = 5
        groups[0]["hooks"] = inner
        hooks["PermissionRequest"] = groups
        doc["hooks"] = hooks
        XCTAssertFalse(AskHookEditor.hasCurrent(doc, binDir: bin, tool: "claude"))
        XCTAssertEqual((entries(AskHookEditor.add(doc: doc, binDir: bin, tool: "claude")).first?["timeout"] as? NSNumber)?.intValue, 150)
    }

    func testRemovingKeepsEverythingElse() {
        let user: [String: Any] = [
            "model": "opus",
            "hooks": ["PermissionRequest": [["hooks": [["type": "command", "command": "mine.sh"] as [String: Any]]] as [String: Any]],
                      "Stop": [["hooks": [["type": "command", "command": "bye.sh"] as [String: Any]]] as [String: Any]]]
        ]
        let added = AskHookEditor.add(doc: user, binDir: bin, tool: "claude")
        XCTAssertEqual(entries(added).count, 2)
        let removed = AskHookEditor.remove(doc: added)
        XCTAssertEqual(entries(removed).compactMap { $0["command"] as? String }, ["mine.sh"])
        XCTAssertEqual(removed["model"] as? String, "opus")
        XCTAssertNotNil((removed["hooks"] as? [String: Any])?["Stop"])
        XCTAssertFalse(AskHookEditor.hasAny(removed))
    }

    func testRemovingTheOnlyEntryLeavesNoHooksKey() {
        let removed = AskHookEditor.remove(doc: AskHookEditor.add(doc: [:], binDir: bin, tool: "codex"))
        XCTAssertTrue(removed.isEmpty)
        XCTAssertTrue(AskHookEditor.remove(doc: [:]).isEmpty)
    }

    func testAnUnexpectedShapeIsReported() {
        XCTAssertNotNil(AskHookEditor.unexpectedShape(["hooks": "nope"]))
        XCTAssertNil(AskHookEditor.unexpectedShape([:]))
    }

    func testDisconnectingAProfileTakesKeelsAskEntryOutToo() {
        let doc = AskHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        XCTAssertFalse(AskHookEditor.hasAny(ClaudeSettingsEditor.disconnect(settings: doc, originalStatusLine: nil)))
    }
}

// MARK: - The file service

final class AskHookFileTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var profile: String { home + "/.claude" }
    private var codex: String { home + "/.codex" }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-ask-files-" + UUID().uuidString
        try? fm.createDirectory(atPath: profile, withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: codex, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    func testClaudeAddMakesABackupKeepsTheUsersKeysAndRemoveRestoresTheShape() throws {
        let settings = profile + "/settings.json"
        fm.createFile(atPath: settings, contents: Data(#"{"model":"opus"}"#.utf8))
        let integration = ClaudeIntegration(paths: paths)
        XCTAssertFalse(integration.hasAsk(profileDir: profile))
        try integration.addAsk(profileDir: profile)
        XCTAssertTrue(integration.hasAsk(profileDir: profile))
        XCTAssertEqual(String(decoding: fm.contents(atPath: settings + ".keel-backup") ?? Data(), as: UTF8.self), #"{"model":"opus"}"#)
        let after = fm.contents(atPath: settings)
        try integration.addAsk(profileDir: profile)
        XCTAssertEqual(fm.contents(atPath: settings), after, "a second add writes nothing")
        try integration.removeAsk(profileDir: profile)
        XCTAssertFalse(integration.hasAsk(profileDir: profile))
        let object = try JSONSerialization.jsonObject(with: try XCTUnwrap(fm.contents(atPath: settings))) as? [String: Any]
        XCTAssertEqual(object?["model"] as? String, "opus")
    }

    func testCodexAddCreatesTheFileAndRemoveTakesOnlyKeelsEntry() throws {
        let service = CodexHooksFile(paths: paths)
        XCTAssertFalse(service.hasAsk(codexHome: codex))
        try service.addAsk(codexHome: codex)
        XCTAssertTrue(service.hasAsk(codexHome: codex))
        try service.addGuard(codexHome: codex)
        try service.removeAsk(codexHome: codex)
        XCTAssertFalse(service.hasAsk(codexHome: codex))
        XCTAssertTrue(service.hasGuard(codexHome: codex), "the guard is not touched")
    }

    func testRemovingFromAFolderWithoutTheFileChangesNothing() throws {
        XCTAssertNoThrow(try CodexHooksFile(paths: paths).removeAsk(codexHome: codex))
        XCTAssertFalse(fm.fileExists(atPath: codex + "/hooks.json"))
        XCTAssertNoThrow(try ClaudeIntegration(paths: paths).removeAsk(profileDir: profile))
    }
}
