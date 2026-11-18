// AskSummariserTests.swift
// Tests for how a permission request is put into plain words (AskSummariser): commands, edits, web, MCP, the
// marking of hidden characters, and when a notification may carry Allow.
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
        XCTAssertTrue(s.cut)
        XCTAssertFalse(summary("Bash", ["command": String(repeating: "a", count: 300)]).cut)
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

    func testHiddenCharactersAreMarkedNotDropped() {
        // A right-to-left override and a control character cannot hide what a command does: each is shown.
        let s = summary("Bash", ["command": "echo hi\u{202E} ; rm -rf ~\u{07}"])
        XCTAssertFalse(s.detail.contains("\u{202E}"))
        XCTAssertFalse(s.detail.contains("\u{07}"))
        XCTAssertEqual(s.detail, "echo hi<U+202E> ; rm -rf ~<U+0007>")
        XCTAssertTrue(s.hiddenCharacters)
        XCTAssertFalse(s.cut)
    }

    func testEscapesZeroWidthCharactersAndOddSpacesAreMarked() {
        XCTAssertEqual(summary("Bash", ["command": "echo \u{1B}[31mred"]).detail, "echo <U+001B>[31mred", "an ANSI escape")
        XCTAssertEqual(summary("Bash", ["command": "rm\u{200B} -rf x"]).detail, "rm<U+200B> -rf x", "a zero-width space")
        XCTAssertEqual(summary("Bash", ["command": "ls\u{00A0}-la"]).detail, "ls<U+00A0>-la", "a no-break space")
        XCTAssertEqual(summary("Bash", ["command": "a\rb"]).detail, "a<U+000D>b", "a carriage return writes over a line")
        XCTAssertEqual(summary("Bash", ["command": "x\u{9B}y"]).detail, "x<U+009B>y", "the one-byte CSI")
        XCTAssertEqual(summary("Bash", ["command": "a\u{E0041}b"]).detail, "a<U+E0041>b", "a tag character")
        XCTAssertEqual(summary("Bash", ["command": "a\u{2066}b\u{2069}"]).detail, "a<U+2066>b<U+2069>", "an isolate")
        XCTAssertTrue(summary("Bash", ["command": "\u{FEFF}ls"]).hiddenCharacters, "a byte order mark")
        let plain = summary("Bash", ["command": "ls -la\tsrc"])
        XCTAssertEqual(plain.detail, "ls -la src", "a tab is a space")
        XCTAssertFalse(plain.hiddenCharacters)
        XCTAssertFalse(summary("Bash", ["command": "echo 'h\u{E9}llo' && echo \u{65E5}\u{672C}"]).hiddenCharacters,
                       "letters of any script are not hidden")
        XCTAssertFalse(summary("Bash", ["command": "cd x\nrm -rf y"]).hiddenCharacters, "a line break shows")
    }

    func testHiddenCharactersInAPathOrAQueryAreMarkedToo() {
        let s = summary("Write", ["file_path": "/Users/me/api/report\u{202E}fdp.exe"])
        XCTAssertEqual(s.detail, "report<U+202E>fdp.exe")
        XCTAssertTrue(s.hiddenCharacters)
        XCTAssertTrue(summary("WebSearch", ["query": "a\u{200D}b"]).hiddenCharacters)
        XCTAssertFalse(summary("WebFetch", ["url": "https://example.com/x"]).hiddenCharacters)
        XCTAssertFalse(summary("mcp__github__create_issue").hiddenCharacters)
    }
}
