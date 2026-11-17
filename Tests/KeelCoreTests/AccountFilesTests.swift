// AccountFilesTests.swift
// Tests for what a switch writes and runs: the two active-account files (default account and another
// one, odd folder names), the line typed into a new terminal, the terminal choice, the launchctl plan,
// and how a Mac's disk is looked at (Codex folders, creating the two empty folders for Add account).
import XCTest
@testable import KeelCore

final class AccountFilesTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-acct-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func mode(of path: String) -> Int? {
        ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber)?.intValue
    }

    private var defaultAccount: Account {
        Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/Users/y/.claude",
                codexHome: "/Users/y/.codex", isDefault: true)
    }

    private var workAccount: Account {
        Account(id: "work", label: "Work", colorIndex: 1, claudeDir: "/Users/y/.claude-work",
                codexHome: "/Users/y/.codex-work", isDefault: false)
    }

    // MARK: - active-account.sh and .fish

    func testShFileForTheDefaultAccountUnsetsBothVariables() {
        let text = ActiveAccountWriter.shContent(for: defaultAccount, home: "/Users/y")
        XCTAssertTrue(text.contains("unset CLAUDE_CONFIG_DIR\n"))
        XCTAssertTrue(text.contains("unset CODEX_HOME\n"))
        XCTAssertTrue(text.contains("export KEEL_ACCOUNT='Default'\n"))
        XCTAssertTrue(text.contains("export TEND_ACCOUNT='Default'\n"), "the name before v0.9.0 is still exported")
        XCTAssertFalse(text.contains("export CLAUDE_CONFIG_DIR"))
        XCTAssertTrue(text.hasSuffix("\n"))
    }

    func testShFileForAnotherAccountExportsItsFolders() {
        let text = ActiveAccountWriter.shContent(for: workAccount, home: "/Users/y")
        XCTAssertTrue(text.contains("export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'\n"))
        XCTAssertTrue(text.contains("export CODEX_HOME='/Users/y/.codex-work'\n"))
        XCTAssertTrue(text.contains("export KEEL_ACCOUNT='Work'\n"))
        XCTAssertFalse(text.contains("unset"))
    }

    func testAnAccountWithoutACodexFolderLeavesCodexAlone() {
        var account = workAccount
        account.codexHome = nil
        let text = ActiveAccountWriter.shContent(for: account, home: "/Users/y")
        XCTAssertTrue(text.contains("unset CODEX_HOME\n"))
        XCTAssertTrue(text.contains("export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'\n"))
    }

    func testAnAccountPairedWithTheDefaultCodexFolderNeedsNoVariable() {
        var account = workAccount
        account.codexHome = "/Users/y/.codex"
        let text = ActiveAccountWriter.shContent(for: account, home: "/Users/y")
        XCTAssertTrue(text.contains("unset CODEX_HOME\n"))
    }

    func testFoldersWithSpacesAndQuotesAreQuoted() {
        let account = Account(id: "odd", label: "O'Neil", colorIndex: 2, claudeDir: "/Users/my name/.claude-o'neil",
                              codexHome: "/Users/my name/.codex-o'neil", isDefault: false)
        let sh = ActiveAccountWriter.shContent(for: account, home: "/Users/my name")
        XCTAssertTrue(sh.contains("export CLAUDE_CONFIG_DIR='/Users/my name/.claude-o'\\''neil'\n"))
        XCTAssertTrue(sh.contains("export KEEL_ACCOUNT='O'\\''Neil'\n"))
        let fish = ActiveAccountWriter.fishContent(for: account, home: "/Users/my name")
        XCTAssertTrue(fish.contains("set -gx CLAUDE_CONFIG_DIR '/Users/my name/.claude-o\\'neil'\n"))
        XCTAssertTrue(fish.contains("set -gx KEEL_ACCOUNT 'O\\'Neil'\n"))
    }

    func testFishFileUsesFishWords() {
        let work = ActiveAccountWriter.fishContent(for: workAccount, home: "/Users/y")
        XCTAssertTrue(work.contains("set -gx CLAUDE_CONFIG_DIR '/Users/y/.claude-work'\n"))
        XCTAssertTrue(work.contains("set -gx CODEX_HOME '/Users/y/.codex-work'\n"))
        XCTAssertFalse(work.contains("export "))
        let standard = ActiveAccountWriter.fishContent(for: defaultAccount, home: "/Users/y")
        XCTAssertTrue(standard.contains("set -e CLAUDE_CONFIG_DIR\n"))
        XCTAssertTrue(standard.contains("set -e CODEX_HOME\n"))
    }

    func testTheFilesHoldNoSecretWords() {
        let text = ActiveAccountWriter.shContent(for: workAccount, home: "/Users/y").lowercased()
        for word in ["token", "password", "secret", "key"] {
            XCTAssertFalse(text.contains(word.lowercased() + "="), word)
        }
    }

    func testWriteMakesBothFilesAtomicallyWithMode0600() throws {
        let writer = ActiveAccountWriter(paths: paths)
        try writer.write(workAccount)
        XCTAssertEqual(mode(of: paths.activeAccountShFile), 0o600)
        XCTAssertEqual(mode(of: paths.activeAccountFishFile), 0o600)
        let text = try String(contentsOfFile: paths.activeAccountShFile, encoding: .utf8)
        XCTAssertEqual(text, ActiveAccountWriter.shContent(for: workAccount, home: home))
        // A second write replaces the first.
        try writer.write(defaultAccount)
        let again = try String(contentsOfFile: paths.activeAccountShFile, encoding: .utf8)
        XCTAssertTrue(again.contains("unset CLAUDE_CONFIG_DIR"))
        let names = (try? fm.contentsOfDirectory(atPath: paths.supportDir)) ?? []
        XCTAssertEqual(names.filter { $0.hasPrefix("active-account") }.sorted(),
                       ["active-account.fish", "active-account.sh"])
    }

    // MARK: - The line typed into a new terminal

    func testTerminalLineForZshAndFish() {
        let zsh = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: nil)
        XCTAssertEqual(zsh, "export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'; export CODEX_HOME='/Users/y/.codex-work'; export KEEL_ACCOUNT='Work'; export TEND_ACCOUNT='Work'; clear")
        let fish = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .fish, extra: nil)
        XCTAssertEqual(fish, "set -gx CLAUDE_CONFIG_DIR '/Users/y/.claude-work'; set -gx CODEX_HOME '/Users/y/.codex-work'; set -gx KEEL_ACCOUNT 'Work'; set -gx TEND_ACCOUNT 'Work'; clear")
    }

    func testTerminalLineForTheDefaultAccountUnsets() {
        let line = TerminalCommandRules.setupCommand(account: defaultAccount, home: "/Users/y", shell: .bash, extra: nil)
        XCTAssertTrue(line.hasPrefix("unset CLAUDE_CONFIG_DIR; unset CODEX_HOME; export KEEL_ACCOUNT='Default'"))
    }

    func testTerminalLineCanRunACommand() {
        let line = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: "codex login")
        XCTAssertTrue(line.hasSuffix("; codex login"))
        XCTAssertFalse(line.contains("clear"))
    }

    func testWhichTerminalOpens() {
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .terminal, hosts: ["iTerm2", "iTerm2"], iterm2Installed: true), .terminal)
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .iterm2, hosts: [], iterm2Installed: true), .iterm2)
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .iterm2, hosts: [], iterm2Installed: false), .terminal)
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .automatic, hosts: [], iterm2Installed: true), .terminal)
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .automatic, hosts: ["iTerm2", "Terminal", "iTerm2"], iterm2Installed: true), .iterm2)
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .automatic, hosts: ["iTerm2", "Terminal"], iterm2Installed: true), .terminal)
        XCTAssertEqual(TerminalCommandRules.resolveApp(choice: .automatic, hosts: ["iTerm2", "iTerm2"], iterm2Installed: false), .terminal)
        XCTAssertEqual(TerminalApp.terminal.bundleId, "com.apple.Terminal")
        XCTAssertEqual(TerminalApp.iterm2.bundleId, "com.googlecode.iterm2")
    }

    // MARK: - launchctl plan

    func testLaunchctlCommands() {
        XCTAssertEqual(LaunchctlEnv.commands(for: workAccount, home: "/Users/y"),
                       [["setenv", "CLAUDE_CONFIG_DIR", "/Users/y/.claude-work"],
                        ["setenv", "CODEX_HOME", "/Users/y/.codex-work"]])
        XCTAssertEqual(LaunchctlEnv.commands(for: defaultAccount, home: "/Users/y"),
                       [["unsetenv", "CLAUDE_CONFIG_DIR"], ["unsetenv", "CODEX_HOME"]])
        XCTAssertEqual(LaunchctlEnv.clearCommands(), [["unsetenv", "CLAUDE_CONFIG_DIR"], ["unsetenv", "CODEX_HOME"]])
        XCTAssertEqual(LaunchctlEnv.executable, "/bin/launchctl")
    }

    func testLaunchctlArgumentsAreNotQuotedBecauseNoShellIsUsed() {
        let account = Account(id: "odd", label: "Odd", colorIndex: 0, claudeDir: "/Users/my name/.claude-o'x",
                              codexHome: nil, isDefault: false)
        let commands = LaunchctlEnv.commands(for: account, home: "/Users/my name")
        XCTAssertEqual(commands.first, ["setenv", "CLAUDE_CONFIG_DIR", "/Users/my name/.claude-o'x"])
    }

    // MARK: - Folders on disk

    func testCodexFoldersListsOnlyFoldersThatLookLikeCodex() throws {
        try fm.createDirectory(atPath: home + "/.codex", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: home + "/.codex-work/sessions", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: home + "/.codex-other-tool", withIntermediateDirectories: true)
        fm.createFile(atPath: home + "/.codex-file", contents: Data())
        let found = AccountDiscovery(paths: paths).codexFolders()
        XCTAssertEqual(found, [home + "/.codex", home + "/.codex-work"])
    }

    func testCreateFoldersMakesPrivateEmptyFoldersAndNothingElse() throws {
        let proposal = AccountProposal(id: "client-x", label: "Client X", claudeDir: home + "/.claude-client-x",
                                       codexHome: home + "/.codex-client-x", createClaudeDir: true, createCodexHome: true)
        try AccountDiscovery(paths: paths).createFolders(for: proposal)
        XCTAssertEqual(mode(of: proposal.claudeDir), 0o700)
        XCTAssertEqual(mode(of: proposal.codexHome), 0o700)
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: proposal.claudeDir)) ?? ["x"], [])
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: proposal.codexHome)) ?? ["x"], [])
    }

    func testCreateFoldersLeavesExistingFoldersAlone() throws {
        let existing = home + "/.claude-work"
        try fm.createDirectory(atPath: existing, withIntermediateDirectories: true)
        fm.createFile(atPath: existing + "/settings.json", contents: Data("{}".utf8))
        let proposal = AccountProposal(id: "work", label: "Work", claudeDir: existing, codexHome: home + "/.codex-work",
                                       createClaudeDir: false, createCodexHome: true)
        try AccountDiscovery(paths: paths).createFolders(for: proposal)
        XCTAssertTrue(fm.fileExists(atPath: existing + "/settings.json"))
        XCTAssertTrue(fm.fileExists(atPath: home + "/.codex-work"))
    }

    func testCreateFoldersRefusesPathsThatAreNotHiddenFoldersInHome() {
        let outside = AccountProposal(id: "x", label: "X", claudeDir: "/tmp/.claude-x", codexHome: home + "/.codex-x",
                                      createClaudeDir: true, createCodexHome: false)
        XCTAssertThrowsError(try AccountDiscovery(paths: paths).createFolders(for: outside))
        let visible = AccountProposal(id: "x", label: "X", claudeDir: home + "/Documents", codexHome: home + "/.codex-x",
                                      createClaudeDir: true, createCodexHome: false)
        XCTAssertThrowsError(try AccountDiscovery(paths: paths).createFolders(for: visible))
        let nested = AccountProposal(id: "x", label: "X", claudeDir: home + "/.config/deep", codexHome: home + "/.codex-x",
                                     createClaudeDir: true, createCodexHome: false)
        XCTAssertThrowsError(try AccountDiscovery(paths: paths).createFolders(for: nested))
        XCTAssertFalse(fm.fileExists(atPath: home + "/Documents"))
    }

    // MARK: - Keel's own CODEX_HOME

    func testCodexHomeReadsTheLiveEnvironmentAndIgnoresAnEmptyValue() {
        let saved = getenv("CODEX_HOME").map { String(cString: $0) }
        defer {
            if let value = saved {
                setenv("CODEX_HOME", value, 1)
            } else {
                unsetenv("CODEX_HOME")
            }
        }
        setenv("CODEX_HOME", "/somewhere/.codex-x", 1)
        XCTAssertEqual(paths.codexHome, "/somewhere/.codex-x")
        // Keel removes the variable at launch when the Dock setting is on: the default comes back.
        unsetenv("CODEX_HOME")
        XCTAssertEqual(paths.codexHome, home + "/.codex")
        setenv("CODEX_HOME", "", 1)
        XCTAssertEqual(paths.codexHome, home + "/.codex")
        XCTAssertEqual(paths.defaultCodexDir, home + "/.codex")
    }
}
