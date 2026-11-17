// MigrationEditorTests.swift
// The settings.json / hooks.json editors and the shell-hook text rules, with the names Tend used before
// v0.9.0: recognising them, rewriting them, removing them. Pure dictionaries and strings, no files.
import XCTest
@testable import KeelCore

final class MigrationEditorTests: XCTestCase {
    private let bin = "/h/Library/Application Support/Keel/bin"
    private let oldBin = "/h/Library/Application Support/Tend/bin"

    private func command(_ settings: [String: Any], event: String, group: Int = 0, entry: Int = 0) -> String? {
        let hooks = settings["hooks"] as? [String: Any]
        let groups = hooks?[event] as? [[String: Any]]
        let entries = groups?[group]["hooks"] as? [[String: Any]]
        return entries?[entry]["command"] as? String
    }

    /// A settings dictionary from JSON text (mixed literals in Swift need casts everywhere; JSON does not).
    private func object(_ json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            XCTFail("bad test JSON")
            return [:]
        }
        return value
    }

    private func oldSettings() -> [String: Any] {
        object("""
        {
          "statusLine": {"type": "command", "command": "\\"\(oldBin)/tend-statusline.sh\\"", "padding": 1},
          "theme": "dark",
          "hooks": {
            "Stop": [{"hooks": [{"type": "command", "command": "\\"\(oldBin)/tend-hook.sh\\" Stop"}]}],
            "PostToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "\\"\(oldBin)/tend-hook.sh\\" PostToolUse"}]}],
            "PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "\\"\(oldBin)/tend-guard.sh\\" claude PreToolUse", "timeout": 5}]}]
          }
        }
        """)
    }

    // MARK: - Recognising

    func testAProfileWithTheOldScriptsIsConnectedButNotCurrent() {
        let settings = oldSettings()
        XCTAssertTrue(ClaudeSettingsEditor.isConnected(settings))
        XCTAssertTrue(ClaudeSettingsEditor.hasLegacyEntries(settings))
        XCTAssertFalse(ClaudeSettingsEditor.hasGuard(settings), "only keel-guard counts as the current guard")
    }

    func testTheUsersOwnStatusLineIsStillForeign() {
        let settings = object("{\"statusLine\": {\"type\": \"command\", \"command\": \"/opt/mine.sh\"}}")
        XCTAssertFalse(ClaudeSettingsEditor.isConnected(settings))
        XCTAssertEqual(ClaudeSettingsEditor.foreignStatusLineCommand(in: settings), "/opt/mine.sh")
        let old = object("{\"statusLine\": {\"type\": \"command\", \"command\": \"\\\"\(oldBin)/tend-statusline.sh\\\"\"}}")
        XCTAssertNil(ClaudeSettingsEditor.foreignStatusLineCommand(in: old), "Keel's own old wrapper is not the user's")
    }

    // MARK: - Rewriting

    func testMigrateRewritesEveryOldCommandAndKeepsEverythingElse() {
        let result = ClaudeSettingsEditor.migrateLegacy(settings: oldSettings(), binDir: bin)
        XCTAssertEqual((result["statusLine"] as? [String: Any])?["command"] as? String, "\"\(bin)/keel-statusline.sh\"")
        XCTAssertEqual((result["statusLine"] as? [String: Any])?["padding"] as? Int, 1)
        XCTAssertEqual(result["theme"] as? String, "dark")
        XCTAssertEqual(command(result, event: "Stop"), "\"\(bin)/keel-hook.sh\" Stop")
        XCTAssertEqual(command(result, event: "PostToolUse"), "\"\(bin)/keel-hook.sh\" PostToolUse")
        XCTAssertEqual(command(result, event: "PreToolUse"), "\"\(bin)/keel-guard.sh\" claude PreToolUse")
        let guardGroup = (result["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]
        XCTAssertEqual(guardGroup?.first?["matcher"] as? String, "*")
        XCTAssertFalse(ClaudeSettingsEditor.hasLegacyEntries(result))
    }

    func testMigrateIsIdempotentAndHandsBackTheSameThingWhenThereIsNothingOld() {
        let once = ClaudeSettingsEditor.migrateLegacy(settings: oldSettings(), binDir: bin)
        let twice = ClaudeSettingsEditor.migrateLegacy(settings: once, binDir: bin)
        XCTAssertTrue(NSDictionary(dictionary: once).isEqual(to: twice))
        let plain = object("{\"theme\": \"light\"}")
        XCTAssertTrue(NSDictionary(dictionary: ClaudeSettingsEditor.migrateLegacy(settings: plain, binDir: bin)).isEqual(to: plain))
    }

    func testAnOldEntryNextToItsNewTwinIsDroppedNotDoubled() {
        let settings = object("""
        {"hooks": {"Stop": [
          {"hooks": [{"type": "command", "command": "\\"\(oldBin)/tend-hook.sh\\" Stop"}]},
          {"hooks": [{"type": "command", "command": "\\"\(bin)/keel-hook.sh\\" Stop"},
                     {"type": "command", "command": "/opt/mine.sh"}]}
        ]}}
        """)
        let result = ClaudeSettingsEditor.migrateLegacy(settings: settings, binDir: bin)
        let groups = (result["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        XCTAssertEqual(groups?.count, 1, "the group that only held the old duplicate went with it")
        let entries = groups?.first?["hooks"] as? [[String: Any]]
        XCTAssertEqual(entries?.compactMap { $0["command"] as? String }, ["\"\(bin)/keel-hook.sh\" Stop", "/opt/mine.sh"])
    }

    func testConnectOnAnOldProfileMovesItInsteadOfDoubling() {
        let result = ClaudeSettingsEditor.connect(settings: oldSettings(), binDir: bin)
        let stop = (result["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        XCTAssertEqual(stop?.count, 1)
        XCTAssertEqual(command(result, event: "Stop"), "\"\(bin)/keel-hook.sh\" Stop")
        XCTAssertFalse(ClaudeSettingsEditor.hasLegacyEntries(result))
        XCTAssertEqual(command(result, event: "PreToolUse"), "\"\(bin)/keel-guard.sh\" claude PreToolUse")
    }

    // MARK: - Removing

    func testDisconnectRemovesTheOldHooksAndStatusLineToo() {
        let result = ClaudeSettingsEditor.disconnect(settings: oldSettings(), originalStatusLine: "/opt/mine.sh")
        XCTAssertNil(result["hooks"], "the old hooks and the old guard are all Keel's")
        XCTAssertEqual((result["statusLine"] as? [String: Any])?["command"] as? String, "/opt/mine.sh")
        XCTAssertEqual(result["theme"] as? String, "dark")
    }

    func testRemoveGuardTakesAnOldGuardOutToo() {
        let result = ClaudeSettingsEditor.removeGuard(settings: oldSettings())
        let hooks = result["hooks"] as? [String: Any]
        XCTAssertNil(hooks?["PreToolUse"])
        XCTAssertNotNil(hooks?["Stop"], "the event hooks stay")
    }

    // MARK: - Codex

    func testCodexGuardEntriesMigrateAndTheMessageSaysKeel() {
        let doc = object("""
        {"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "statusMessage": "Tend", "timeout": 5,
          "command": "\\"\(oldBin)/tend-guard.sh\\" codex PreToolUse"}]}]}}
        """)
        XCTAssertTrue(CodexHooksEditor.hasLegacyEntries(doc))
        let result = CodexHooksEditor.migrateLegacy(doc: doc, binDir: bin)
        XCTAssertEqual(command(result, event: "PreToolUse"), "\"\(bin)/keel-guard.sh\" codex PreToolUse")
        let entry = (((result["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(entry?["statusMessage"] as? String, "Keel")
        XCTAssertEqual(entry?["timeout"] as? Int, 5)
        XCTAssertFalse(CodexHooksEditor.hasLegacyEntries(result))
    }

    // MARK: - Shell hook text

    private let rc = "export PATH=\"$HOME/bin:$PATH\"\n"

    func testAnOldBlockIsRecognisedAsPresent() {
        let text = rc + ShellHookRules.legacyBlockText()
        XCTAssertEqual(ShellHookRules.state(of: text), .present)
        XCTAssertTrue(ShellHookRules.hasLegacyBlock(text))
        XCTAssertFalse(ShellHookRules.hasLegacyBlock(rc + ShellHookRules.insert(into: "")))
        XCTAssertFalse(ShellHookRules.hasLegacyBlock(rc))
    }

    func testUpgradeRewritesTheMarkersAndTheSourceLineInPlace() {
        let text = rc + ShellHookRules.legacyBlockText() + "alias a=b\n"
        let upgraded = ShellHookRules.upgradeLegacy(in: text)
        XCTAssertEqual(upgraded, rc + [ShellHookRules.beginMarker, ShellHookRules.posixSourceLine, ShellHookRules.endMarker].joined(separator: "\n") + "\nalias a=b\n")
        XCTAssertEqual(ShellHookRules.state(of: upgraded), .present)
        XCTAssertFalse(ShellHookRules.hasLegacyBlock(upgraded))
        XCTAssertEqual(ShellHookRules.upgradeLegacy(in: upgraded), upgraded, "idempotent")
    }

    func testUpgradeKeepsWindowsLineEndings() {
        let block = ShellHookRules.legacyBlockText().replacingOccurrences(of: "\n", with: "\r\n")
        let upgraded = ShellHookRules.upgradeLegacy(in: "a\r\n" + block)
        XCTAssertFalse(upgraded.replacingOccurrences(of: "\r\n", with: "").contains("\n"), "every line break is still CRLF")
        XCTAssertTrue(upgraded.contains(ShellHookRules.beginMarker))
    }

    func testRemoveTakesAnOldBlockOutAndNothingElse() {
        let text = rc + ShellHookRules.legacyBlockText() + "alias a=b\n"
        XCTAssertEqual(ShellHookRules.remove(from: text), rc + "alias a=b\n")
        XCTAssertEqual(ShellHookRules.remove(from: ShellHookRules.upgradeLegacy(in: text)), rc + "alias a=b\n")
    }

    func testAnOldBeginWithANewEndIsDamagedAndLeftAlone() {
        let text = rc + ShellHookRules.legacyBeginMarker + "\n" + ShellHookRules.posixSourceLine + "\n" + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.state(of: text), .damaged)
        XCTAssertEqual(ShellHookRules.remove(from: text), text)
        XCTAssertEqual(ShellHookRules.upgradeLegacy(in: text), text)
    }

    func testAHalfOldBlockIsDamaged() {
        XCTAssertEqual(ShellHookRules.state(of: rc + ShellHookRules.legacyBeginMarker + "\n"), .damaged)
        XCTAssertEqual(ShellHookRules.state(of: rc + ShellHookRules.legacyEndMarker + "\n"), .damaged)
    }

    func testAManualLineThatSourcesTheOldFolderCounts() {
        let line = "source \"$HOME/Library/Application Support/Tend/active-account.sh\"\n"
        XCTAssertTrue(ShellHookRules.hasManualLine(rc + line))
        XCTAssertFalse(ShellHookRules.hasManualLine(rc + ShellHookRules.legacyBlockText()), "inside the block it is the block's own")
    }

    func testTheOldSourceLinePointsAtTheOldFolderAndTheNewOneAtTheNew() {
        XCTAssertTrue(ShellHookRules.legacyPosixSourceLine.contains("/Application Support/Tend/"))
        XCTAssertTrue(ShellHookRules.posixSourceLine.contains("/Application Support/Keel/"))
        XCTAssertEqual(ShellHookRules.legacyBeginMarker, "# >>> tend accounts >>>")
        XCTAssertEqual(ShellHookRules.beginMarker, "# >>> keel accounts >>>")
    }
}
