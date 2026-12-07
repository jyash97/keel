// AccountSwitchingTests.swift
// Tests for what a switch tells the user and what it leaves alone: the user's own shell lines that run after
// Keel's line (they win, and the toast says so), the switch sentences, and the launchd snapshot that lets "Apps
// opened from the Dock" put back a value Keel did not set. Everything runs in a throw-away home folder.
import XCTest
@testable import KeelCore

final class AccountSwitchingTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        let base = NSTemporaryDirectory() + "keel-switch-" + UUID().uuidString
        try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = GitFixture.realPath(base)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func put(_ text: String, at path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }

    private func installer() -> ShellHookInstaller {
        ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
    }

    private var block: String {
        ShellHookRules.insert(into: "")
    }

    private let both = ["CLAUDE_CONFIG_DIR", "CODEX_HOME"]

    /// Work sets both variables; Default clears both.
    private var workEnv: AccountEnvironment {
        AccountEnvironment(claudeConfigDir: home + "/.claude-work", codexHome: home + "/.codex-work", label: "Work")
    }

    private var defaultEnv: AccountEnvironment {
        AccountEnvironment(claudeConfigDir: nil, codexHome: nil, label: "Default")
    }

    // MARK: - Pure rule: which of the user's lines run after Keel's

    func testALineBeforeKeelsBlockDoesNotWin() {
        let text = "export CLAUDE_CONFIG_DIR=~/.claude-work\n" + block
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: text, watched: both), [])
    }

    func testALineAfterKeelsBlockWins() {
        let text = "alias ll='ls -l'\n" + block + "export CODEX_HOME=~/.codex-x\nexport CLAUDE_CONFIG_DIR=/x\n"
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: text, watched: both), ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
    }

    func testACommentOrAReadAfterTheBlockDoesNotCount() {
        let text = block + "# export CLAUDE_CONFIG_DIR=/x\necho $CLAUDE_CONFIG_DIR\n"
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: text, watched: both), [])
    }

    func testAFileWithoutKeelsLineCountsOnlyWhenTheShellReadsItAfterwards() {
        let text = "export CLAUDE_CONFIG_DIR=/x\n"
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: text, watched: both), [])
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: text, watched: both, hookRunsFirst: true), ["CLAUDE_CONFIG_DIR"])
    }

    func testALineAddedByHandIsWhereKeelsLineRuns() {
        let manual = ShellHookRules.displayLine(for: .zsh)
        let before = "export CLAUDE_CONFIG_DIR=/x\n" + manual + "\n"
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: before, watched: both), [])
        let after = manual + "\nexport CLAUDE_CONFIG_DIR=/x\n"
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: after, watched: both), ["CLAUDE_CONFIG_DIR"])
        // A fish config.fish that sources Keel's file itself: only what comes after that line wins.
        let fish = "set -gx CODEX_HOME /x\n" + ShellHookRules.fishSourceLine + "\n"
        XCTAssertEqual(ShellHookRules.namesSetAfterHook(in: fish, watched: both, hookRunsFirst: true), [])
    }

    func testHasManualLineStillFindsEveryName() {
        XCTAssertTrue(ShellHookRules.hasManualLine(ShellHookRules.posixSourceLine + "\n"))
        XCTAssertTrue(ShellHookRules.hasManualLine(ShellHookRules.legacyPosixSourceLine + "\n"))
        XCTAssertTrue(ShellHookRules.hasManualLine(ShellHookRules.fishSourceLine + "\n"))
        XCTAssertFalse(ShellHookRules.hasManualLine("# " + ShellHookRules.posixSourceLine + "\n"))
        XCTAssertFalse(ShellHookRules.hasManualLine(block))
    }

    // MARK: - The installer looks at the files each shell reads after Keel's line

    func testZshNamesALineAfterTheBlockAndZlogin() {
        put(block + "export CLAUDE_CONFIG_DIR=/x\n", at: home + "/.zshrc")
        put("export CODEX_HOME=/y\n", at: home + "/.zlogin")
        XCTAssertEqual(installer().userLinesThatWin(shell: .zsh, env: workEnv),
                       [ShellHookUserExport(path: "~/.zshrc", names: ["CLAUDE_CONFIG_DIR"]),
                        ShellHookUserExport(path: "~/.zlogin", names: ["CODEX_HOME"])])
    }

    func testZshWithTheUsersLineBeforeTheBlockHasNothingToSay() {
        put("export CLAUDE_CONFIG_DIR=/x\n" + block, at: home + "/.zshrc")
        XCTAssertEqual(installer().userLinesThatWin(shell: .zsh, env: workEnv), [])
        XCTAssertEqual(installer().userLinesThatWin(shell: .zsh, env: defaultEnv), [])
    }

    func testZshWithACustomZdotdirIsNotGuessed() {
        put(block + "export CLAUDE_CONFIG_DIR=/x\n", at: home + "/.zshrc")
        let custom = ShellHookInstaller(paths: paths, environment: ["ZDOTDIR": home + "/zdot"], systemZshenv: "")
        XCTAssertEqual(custom.userLinesThatWin(shell: .zsh, env: workEnv), [])
    }

    func testBashLooksAfterTheBlockInEachFile() {
        put(block + "export CODEX_HOME=/y\n", at: home + "/.bash_profile")
        put("export CLAUDE_CONFIG_DIR=/x\n" + block, at: home + "/.bashrc")
        XCTAssertEqual(installer().userLinesThatWin(shell: .bash, env: workEnv),
                       [ShellHookUserExport(path: "~/.bash_profile", names: ["CODEX_HOME"])])
    }

    func testFishConfigAlwaysWinsAndAUniversalVariableOnlyWhenKeelClearsIt() {
        put("set -gx CLAUDE_CONFIG_DIR /x\n", at: home + "/.config/fish/config.fish")
        put("# This file contains fish universal variable definitions.\nSETUVAR --export CODEX_HOME:/y\n",
            at: home + "/.config/fish/fish_variables")
        // Work sets CODEX_HOME globally, which hides the universal one.
        XCTAssertEqual(installer().userLinesThatWin(shell: .fish, env: workEnv),
                       [ShellHookUserExport(path: "~/.config/fish/config.fish", names: ["CLAUDE_CONFIG_DIR"])])
        // Default clears it with `set -e -g`, so the universal value shows again.
        XCTAssertEqual(installer().userLinesThatWin(shell: .fish, env: defaultEnv),
                       [ShellHookUserExport(path: "~/.config/fish/config.fish", names: ["CLAUDE_CONFIG_DIR"]),
                        ShellHookUserExport(path: "~/.config/fish/fish_variables", names: ["CODEX_HOME"])])
    }

    func testAnotherShellAndNoFilesSayNothing() {
        XCTAssertEqual(installer().userLinesThatWin(shell: .other, env: workEnv), [])
        XCTAssertEqual(installer().userLinesThatWin(shell: .zsh, env: workEnv), [])
        XCTAssertEqual(installer().userLinesThatWin(shell: .fish, env: workEnv), [])
    }

    // MARK: - What the switch says

    func testTheToastNamesTheUsersFileWhenItsLineWins() {
        XCTAssertEqual(AccountText.switchedButUserLineWins(label: "Work", path: "~/.zshrc", names: ["CLAUDE_CONFIG_DIR"]),
                       "Switched to Work. Your ~/.zshrc sets CLAUDE_CONFIG_DIR after Keel's line, so new terminals use your value, not Work's. Keel leaves your file as it is.")
        XCTAssertTrue(AccountText.switchedButUserLineWins(label: "Work", path: "~/.zlogin", names: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
            .contains("sets CLAUDE_CONFIG_DIR and CODEX_HOME after"))
    }

    func testAFailedSwitchWithoutTheHookDoesNotTalkAboutNewTerminals() {
        XCTAssertEqual(AccountText.switchFailedRestored(target: "Work", previous: "Home", terminalsFollow: false),
                       "Could not switch to Work. Home is still the selected account.")
        XCTAssertFalse(AccountText.switchFailedUnwritten(target: "Work", terminalsFollow: false).contains("terminals"))
        // With the hook on, the sentences stay as they were.
        XCTAssertEqual(AccountText.switchFailedRestored(target: "Work", previous: "Home"),
                       "Could not switch to Work. New terminals still use Home.")
    }

    func testAGoneFolderIsNamedByTheAccountOnly() {
        let text = AccountText.claudeFolderGone(label: "Work")
        XCTAssertTrue(text.hasPrefix("Work's Claude folder is gone"))
        XCTAssertFalse(text.contains("/"))
    }

    func testTheDockSentencesNameVariablesNeverValues() {
        XCTAssertEqual(AccountText.dockSavedEarlierValues(names: ["CLAUDE_CONFIG_DIR"]),
                       "Keel saved the CLAUDE_CONFIG_DIR launchd already had (set outside Keel) and puts it back when you turn this off.")
        XCTAssertEqual(AccountText.dockRestoredEarlierValues(names: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"]),
                       "Apps opened from the Dock no longer use the selected account. Keel put back the CLAUDE_CONFIG_DIR and CODEX_HOME launchd had before.")
    }

    // MARK: - launchd: put back what was there before

    func testRestoreSetsASavedValueAgainAndClearsTheRest() {
        XCTAssertEqual(LaunchctlEnv.restoreCommands(saved: ["CLAUDE_CONFIG_DIR": "/Users/me/.claude"]),
                       [["setenv", "CLAUDE_CONFIG_DIR", "/Users/me/.claude"], ["unsetenv", "CODEX_HOME"]])
        XCTAssertEqual(LaunchctlEnv.restoreCommands(saved: ["CODEX_HOME": ""]),
                       [["unsetenv", "CLAUDE_CONFIG_DIR"], ["unsetenv", "CODEX_HOME"]])
        XCTAssertEqual(LaunchctlEnv.restoreCommands(saved: [:]), LaunchctlEnv.clearCommands())
    }

    func testCurrentValuesKeepsOnlyTheTwoFolderVariablesThatAreSet() {
        let fake: (String) -> String? = { name in
            switch name {
            case "CLAUDE_CONFIG_DIR": return "/Users/me/my folder/.claude"
            case "CODEX_HOME": return ""
            default: return "never asked"
            }
        }
        let values = LaunchctlEnv.currentValues(getenv: fake)
        XCTAssertEqual(values, ["CLAUDE_CONFIG_DIR": "/Users/me/my folder/.claude"])
        XCTAssertEqual(LaunchctlEnv.names(in: values), ["CLAUDE_CONFIG_DIR"])
    }

    func testTheSnapshotRoundTripsWithMode0600() throws {
        let path = LaunchctlEnv.snapshotPath(supportDir: paths.supportDir)
        XCTAssertNil(LaunchctlEnv.loadSnapshot(at: path))
        let values = ["CLAUDE_CONFIG_DIR": "/Users/me/.claude-o'x", "CODEX_HOME": "/Users/me/.codex"]
        try LaunchctlEnv.saveSnapshot(values, to: path)
        XCTAssertEqual(LaunchctlEnv.loadSnapshot(at: path), values)
        let mode = ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o600)
        LaunchctlEnv.removeSnapshot(at: path)
        XCTAssertNil(LaunchctlEnv.loadSnapshot(at: path))
    }

    func testASnapshotWithOtherKeysKeepsOnlyTheFolderVariables() {
        let path = home + "/snap.json"
        put("{\"CLAUDE_CONFIG_DIR\":\"/x\",\"PATH\":\"/bin\",\"CODEX_HOME\":5}", at: path)
        XCTAssertEqual(LaunchctlEnv.loadSnapshot(at: path), ["CLAUDE_CONFIG_DIR": "/x"])
    }
}
