// AskSummariserTests.swift
// Tests for how a permission request is put into plain words (AskSummariser): commands, edits, web, MCP, the
// cleaning of hidden characters, and when a notification may carry Allow.
import XCTest
@testable import KeelCore

final class AskSummariserTests: XCTestCase {
    private func summary(_ tool: String, _ input: [String: Any] = [:], cwd: String? = "/Users/me/api") -> AskSummary {
        AskSummariser.summary(toolName: tool, toolInput: input, cwd: cwd)
    }

    func testABashCommandIsShownAsTheCommand() {
        let s = summary("Bash", ["command": "npm test"])
        XCTAssertEqual(s.kind, .run)
        XCTAssertEqual(s.action, "wants to run")
        XCTAssertEqual(s.detail, "npm test")
        XCTAssertTrue(s.monospaced)
        XCTAssertTrue(s.fitsNotification)
    }

    func testALongCommandIsCutAndCannotBeAllowedFromANotification() {
        let long = String(repeating: "a", count: 400)
        let s = summary("Bash", ["command": long])
        XCTAssertEqual(s.detail.count, AskSummariser.commandLimit + 1, "300 characters and an ellipsis")
        XCTAssertTrue(s.detail.hasSuffix("\u{2026}"))
        XCTAssertFalse(s.fitsNotification)
    }

    func testACommandOverOneHundredTwentyCharactersIsNotAllowableFromANotification() {
        XCTAssertTrue(summary("Bash", ["command": String(repeating: "a", count: 120)]).fitsNotification)
        XCTAssertFalse(summary("Bash", ["command": String(repeating: "a", count: 121)]).fitsNotification)
    }

    func testSeveralLinesCannotBeAllowedFromANotification() {
        let s = summary("Bash", ["command": "cd x\nrm -rf y"])
        XCTAssertFalse(s.fitsNotification)
        XCTAssertTrue(s.detail.contains("\n"), "the panel still shows every line")
    }

    func testCodexShellWordsShowTheScript() {
        let s = summary("shell", ["command": ["bash", "-lc", "ls -la"]])
        XCTAssertEqual(s.kind, .run)
        XCTAssertEqual(s.detail, "ls -la")
        let plain = summary("local_shell", ["command": ["git", "status"]])
        XCTAssertEqual(plain.detail, "git status")
    }

    func testAnUnknownToolWithACommandIsStillACommand() {
        let s = summary("SomethingNew", ["command": "make"])
        XCTAssertEqual(s.kind, .run)
        XCTAssertEqual(s.detail, "make")
    }

    func testEditsNameTheFileAndShowThePathInsideTheFolder() {
        for tool in ["Edit", "Write", "MultiEdit"] {
            let s = summary(tool, ["file_path": "/Users/me/api/src/main.swift"])
            XCTAssertEqual(s.kind, .edit, tool)
            XCTAssertEqual(s.action, "wants to edit main.swift", tool)
            XCTAssertEqual(s.detail, "src/main.swift", tool)
            XCTAssertFalse(s.monospaced)
            XCTAssertTrue(s.fitsNotification)
        }
    }

    func testAFileOutsideTheFolderKeepsItsFullPath() {
        let s = summary("Write", ["file_path": "/etc/hosts"])
        XCTAssertEqual(s.detail, "/etc/hosts")
    }

    func testAnEditWithoutAPathIsNotAllowableFromANotification() {
        let s = summary("Edit", [:])
        XCTAssertEqual(s.action, "wants to edit a file")
        XCTAssertFalse(s.fitsNotification)
    }

    func testApplyPatchNamesTheFirstFileAndCountsTheRest() {
        let patch = "*** Begin Patch\n*** Update File: src/a.swift\n@@\n-x\n+y\n*** Add File: src/b.swift\n+z\n*** End Patch"
        let s = summary("apply_patch", ["input": patch])
        XCTAssertEqual(s.kind, .edit)
        XCTAssertEqual(s.action, "wants to edit a.swift")
        XCTAssertEqual(s.detail, "src/a.swift and 1 more")
    }

    func testWebFetchShowsOnlyTheHost() {
        let s = summary("WebFetch", ["url": "https://example.com/a/b?token=secret"])
        XCTAssertEqual(s.kind, .web)
        XCTAssertEqual(s.action, "wants to fetch")
        XCTAssertEqual(s.detail, "example.com")
    }

    func testAnMCPToolShowsServerAndTool() {
        let s = summary("mcp__github__create_issue")
        XCTAssertEqual(s.kind, .mcp)
        XCTAssertEqual(s.detail, "github: create_issue")
        XCTAssertEqual(summary("mcp__a__b__c").detail, "a: b__c")
    }

    func testAnyOtherToolIsNamed() {
        let s = summary("TodoWrite")
        XCTAssertEqual(s.kind, .other)
        XCTAssertEqual(s.action, "wants to use")
        XCTAssertEqual(s.detail, "TodoWrite")
    }

    func testAQuestionIsNeverAllowable() {
        let s = summary("AskUserQuestion", ["questions": [Any]()])
        XCTAssertEqual(s.kind, .question)
        XCTAssertFalse(s.fitsNotification)
    }

    func testHiddenCharactersAreDropped() {
        // A right-to-left override and a control character cannot hide what a command does.
        let s = summary("Bash", ["command": "echo hi\u{202E} ; rm -rf ~\u{07}"])
        XCTAssertFalse(s.detail.contains("\u{202E}"))
        XCTAssertFalse(s.detail.contains("\u{07}"))
        XCTAssertTrue(s.detail.contains("rm -rf ~"))
    }
}
