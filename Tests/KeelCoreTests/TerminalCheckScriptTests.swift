// TerminalCheckScriptTests.swift
// The script a terminal opened by "Open terminal as" runs to say which account it uses, and the short typed line that
// runs it (a shell still starting keeps at most 1,024 typed bytes).
import XCTest
@testable import KeelCore

final class TerminalCheckScriptTests: XCTestCase {
    private let fm = FileManager.default
    private var dir = ""

    override func setUp() {
        super.setUp()
        dir = NSTemporaryDirectory() + "keel-termcheck-" + UUID().uuidString
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: dir)
        super.tearDown()
    }

    private let work = Account(id: "work", label: "Work", colorIndex: 0, claudeDir: "/Users/yash/.claude-work",
                               codexHome: "/Users/yash/.codex-work", isDefault: false)

    private func run(_ args: [String], env: [String: String]) throws -> String {
        try TerminalCheckScript.install(binDir: dir)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [dir + "/" + TerminalCheckScript.name] + args
        process.environment = ["PATH": "/usr/bin:/bin"].merging(env) { _, new in new }
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    func testTheTypedLineStaysShortAndRunsTheScript() {
        let path = "/Users/yash/Library/Application Support/Keel/bin/" + TerminalCheckScript.name
        let login = TerminalLoginNote(email: "yash.someone@company-name.com", sharedWith: ["Personal"])
        for shell in [ShellKind.zsh, .bash, .fish] {
            let line = TerminalCommandRules.setupCommand(account: work, home: "/Users/yash", shell: shell, extra: nil,
                                                         login: login, tabTitles: true, checkScript: path)
            XCTAssertLessThan(line.utf8.count, 900, "\(shell): a shell still starting keeps at most 1,024 typed bytes")
            XCTAssertTrue(line.contains("sh '\(path)' 'Work' '/Users/yash/.claude-work' '/Users/yash/.codex-work' '~/.claude-work' 'yash.someone@company-name.com' 'Personal is signed in to the same Claude login.'"))
        }
    }

    func testTheScriptSaysWhichAccountAndWhoIsSignedIn() throws {
        let text = try run(["Work", "/w", "/c", "~/.claude-work", "me@x.com", "Personal is signed in to the same Claude login."],
                           env: ["CLAUDE_CONFIG_DIR": "/w", "CODEX_HOME": "/c"])
        XCTAssertEqual(text, "Keel: this terminal uses Work. Claude Code here reads ~/.claude-work, signed in as me@x.com. Personal is signed in to the same Claude login.\n")
    }

    func testTheScriptNamesCredentialsButNeverTheirValues() throws {
        let text = try run(["Work", "/w", "", "~/.claude-work", "", ""],
                           env: ["CLAUDE_CONFIG_DIR": "/w", "ANTHROPIC_API_KEY": "sk-secret-value"])
        XCTAssertTrue(text.contains("Keel: ANTHROPIC_API_KEY is set in this terminal, so Claude Code uses it instead of Work's sign-in."))
        XCTAssertFalse(text.contains("sk-secret-value"))
    }

    func testTheScriptSaysWhenTheFoldersAreNotTheAccounts() throws {
        let text = try run(["Work", "/w", "/c", "~/.claude-work", "", ""], env: ["CLAUDE_CONFIG_DIR": "/other"])
        XCTAssertFalse(text.contains("this terminal uses"))
        XCTAssertTrue(text.contains("Keel: CODEX_HOME in this terminal is not /c, so codex here would not use Work."))
        XCTAssertTrue(text.hasSuffix("Something in your shell setup changed it; close this window and try again from Keel.\n"))
        // The default account: nothing set is right.
        XCTAssertTrue(try run(["Personal", "", "", "~/.claude", "", ""], env: [:])
            .hasPrefix("Keel: this terminal uses Personal. Claude Code here reads ~/.claude."))
    }

    func testInstallWritesOnceAndMakesItRunnable() throws {
        try TerminalCheckScript.install(binDir: dir)
        let path = dir + "/" + TerminalCheckScript.name
        XCTAssertTrue(fm.isExecutableFile(atPath: path))
        XCTAssertTrue(TerminalCheckScript.body.contains("for v in ANTHROPIC_API_KEY "))
        XCTAssertFalse(TerminalCheckScript.body.contains("curl"))
    }
}
