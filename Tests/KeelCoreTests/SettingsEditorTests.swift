// SettingsEditorTests.swift
// Unit tests for the pure Claude settings.json transforms (connect / disconnect).
import XCTest
@testable import KeelCore

final class ClaudeSettingsEditorTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private var userSettings: [String: Any] {
        [
            "model": "opus",
            "statusLine": ["type": "command", "command": "my-line.sh"] as [String: Any],
            "hooks": [
                "Stop": [
                    ["hooks": [["type": "command", "command": "echo done"] as [String: Any]]] as [String: Any]
                ]
            ] as [String: Any]
        ]
    }

    private func groups(_ settings: [String: Any], _ event: String) -> [[String: Any]]? {
        (settings["hooks"] as? [String: Any])?[event] as? [[String: Any]]
    }

    func testConnectKeepsOtherKeysAndHooks() {
        let out = ClaudeSettingsEditor.connect(settings: userSettings, binDir: bin)
        XCTAssertEqual(out["model"] as? String, "opus")
        XCTAssertEqual(groups(out, "Stop")?.count, 2)           // user's group + Keel's group
        for event in ClaudeSettingsEditor.hookEvents {
            XCTAssertNotNil(groups(out, event), "missing hooks for \(event)")
        }
        XCTAssertTrue(ClaudeSettingsEditor.isConnected(out))
    }

    func testStatusLineCommandIsQuotedAndTypeSet() {
        let out = ClaudeSettingsEditor.connect(settings: [:], binDir: bin)
        let line = out["statusLine"] as? [String: Any]
        XCTAssertEqual(line?["type"] as? String, "command")
        XCTAssertEqual(line?["command"] as? String, "\"\(bin)/keel-statusline.sh\"")
    }

    func testPostToolUseHasWildcardMatcher() {
        let out = ClaudeSettingsEditor.connect(settings: [:], binDir: bin)
        XCTAssertEqual(groups(out, "PostToolUse")?.first?["matcher"] as? String, "*")
        XCTAssertNil(groups(out, "Stop")?.first?["matcher"])
    }

    func testHookCommandIsQuotedWithEventName() {
        let out = ClaudeSettingsEditor.connect(settings: [:], binDir: bin)
        let entry = (groups(out, "Notification")?.first?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(entry?["command"] as? String, "\"\(bin)/keel-hook.sh\" Notification")
    }

    func testForeignStatusLineDetection() {
        XCTAssertEqual(ClaudeSettingsEditor.foreignStatusLineCommand(in: userSettings), "my-line.sh")
        let connected = ClaudeSettingsEditor.connect(settings: userSettings, binDir: bin)
        XCTAssertNil(ClaudeSettingsEditor.foreignStatusLineCommand(in: connected))
        XCTAssertNil(ClaudeSettingsEditor.foreignStatusLineCommand(in: [:]))
    }

    func testConnectIsIdempotent() {
        let once = ClaudeSettingsEditor.connect(settings: userSettings, binDir: bin)
        let twice = ClaudeSettingsEditor.connect(settings: once, binDir: bin)
        XCTAssertTrue(NSDictionary(dictionary: once).isEqual(to: twice))
    }

    func testDisconnectRestoresOriginalSettings() {
        let connected = ClaudeSettingsEditor.connect(settings: userSettings, binDir: bin)
        let restored = ClaudeSettingsEditor.disconnect(settings: connected, originalStatusLine: "my-line.sh")
        XCTAssertTrue(NSDictionary(dictionary: restored).isEqual(to: userSettings))
    }

    func testDisconnectWithoutOriginalRemovesStatusLineAndEmptyHooks() {
        let connected = ClaudeSettingsEditor.connect(settings: ["model": "opus"], binDir: bin)
        let restored = ClaudeSettingsEditor.disconnect(settings: connected, originalStatusLine: nil)
        XCTAssertNil(restored["statusLine"])
        XCTAssertNil(restored["hooks"])
        XCTAssertEqual(restored["model"] as? String, "opus")
    }

    func testDisconnectLeavesForeignStatusLineAlone() {
        let restored = ClaudeSettingsEditor.disconnect(settings: userSettings, originalStatusLine: "something else")
        let line = restored["statusLine"] as? [String: Any]
        XCTAssertEqual(line?["command"] as? String, "my-line.sh")
        XCTAssertEqual(groups(restored, "Stop")?.count, 1)
    }

    func testDisconnectKeepsUserHooksInSameGroup() {
        let mixed: [String: Any] = [
            "hooks": ["Stop": [["hooks": [
                ["type": "command", "command": "echo mine"] as [String: Any],
                ["type": "command", "command": "\"/x/keel-hook.sh\" Stop"] as [String: Any]
            ]] as [String: Any]]] as [String: Any]
        ]
        let out = ClaudeSettingsEditor.disconnect(settings: mixed, originalStatusLine: nil)
        let entries = groups(out, "Stop")?.first?["hooks"] as? [[String: Any]]
        XCTAssertEqual(entries?.count, 1)
        XCTAssertEqual(entries?.first?["command"] as? String, "echo mine")
    }

    // MARK: - Shapes Keel does not know (Connect must refuse instead of replacing them)

    func testUsualSettingsHaveNoUnexpectedShape() {
        XCTAssertNil(ClaudeSettingsEditor.unexpectedShape([:]))
        XCTAssertNil(ClaudeSettingsEditor.unexpectedShape(userSettings))
        XCTAssertNil(ClaudeSettingsEditor.unexpectedShape(["hooks": NSNull(), "statusLine": NSNull()]))
    }

    func testHooksThatAreNotAnObjectAreUnexpected() {
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedShape(["hooks": ["echo hi"]]))
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedShape(["hooks": "echo hi"]))
    }

    func testAnEventListWithANonObjectIsUnexpected() {
        let odd: [String: Any] = ["hooks": ["Stop": [["hooks": [] as [Any]] as [String: Any], "echo hi"] as [Any]] as [String: Any]]
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedShape(odd))
        let notAList: [String: Any] = ["hooks": ["Stop": "echo hi"] as [String: Any]]
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedShape(notAList))
    }

    func testAnEventTendDoesNotUseIsNotChecked() {
        // PreCompact: an event none of Keel's hooks (sessions, subagents, guard, Ask) uses.
        let other: [String: Any] = ["hooks": ["PreCompact": "whatever"] as [String: Any]]
        XCTAssertNil(ClaudeSettingsEditor.unexpectedShape(other))
    }

    func testAStatusLineThatIsNotAnObjectIsUnexpected() {
        XCTAssertNotNil(ClaudeSettingsEditor.unexpectedShape(["statusLine": "my-line.sh"]))
    }
}
