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
        XCTAssertTrue(text.contains("export KEEL_ACCOUNT='Personal'\n"), "the shown name: an old \"Default\" label is Personal")
        XCTAssertTrue(text.contains("export TEND_ACCOUNT='Personal'\n"), "the name before v0.9.0 is still exported")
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
        XCTAssertTrue(standard.contains("set -e -g CLAUDE_CONFIG_DIR\n"))
        XCTAssertTrue(standard.contains("set -e -g CODEX_HOME\n"))
    }

    /// A bare `set -e NAME` erases the smallest scope that has the variable; with no global one (no
    /// inherited value) that is the user's own universal variable (`set -Ux CODEX_HOME ...`), deleted
    /// for every fish session for good. The fish file only ever erases the global scope.
    func testFishFileNeverErasesAUniversalVariable() {
        var noCodex = workAccount
        noCodex.codexHome = nil
        for account in [defaultAccount, noCodex] {
            let fish = ActiveAccountWriter.fishContent(for: account, home: "/Users/y")
            for line in fish.split(separator: "\n") where line.hasPrefix("set -e") {
                XCTAssertTrue(line.hasPrefix("set -e -g "), String(line))
            }
            XCTAssertFalse(fish.contains("set -e CLAUDE_CONFIG_DIR"))
            XCTAssertFalse(fish.contains("set -e CODEX_HOME"))
        }
        XCTAssertTrue(ActiveAccountWriter.fishContent(for: noCodex, home: "/Users/y").contains("set -e -g CODEX_HOME\n"))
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
        XCTAssertTrue(zsh.hasPrefix("export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'; export CODEX_HOME='/Users/y/.codex-work'; export KEEL_ACCOUNT='Work'; export TEND_ACCOUNT='Work'; clear; "))
        let fish = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .fish, extra: nil)
        XCTAssertTrue(fish.hasPrefix("set -gx CLAUDE_CONFIG_DIR '/Users/y/.claude-work'; set -gx CODEX_HOME '/Users/y/.codex-work'; set -gx KEEL_ACCOUNT 'Work'; set -gx TEND_ACCOUNT 'Work'; clear; "))
    }

    func testAPlainTerminalSaysWhichAccountItUsesOrWhyNot() {
        // "Open terminal as Work" with the shell hook off: the person must be able to see the terminal really is
        // Work, and must be told when their shell setup changed CLAUDE_CONFIG_DIR, instead of a terminal that
        // silently runs another account.
        let zsh = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: nil)
        let check = "[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude-work' ]"
        XCTAssertTrue(zsh.contains("clear; " + check + " && echo 'Keel: this terminal uses Work. Claude Code here reads /Users/y/.claude-work.'"))
        // The wrong-folder line comes last, so the line ends with status 0 when all is well.
        XCTAssertTrue(zsh.hasSuffix("; " + check + " || echo 'Keel: CLAUDE_CONFIG_DIR in this terminal is not /Users/y/.claude-work, so claude here would not use Work. Something in your shell setup changed it; close this window and try again from Keel.'"))
        XCTAssertTrue(zsh.contains("[ \"$CODEX_HOME\" = '/Users/y/.codex-work' ] || echo 'Keel: CODEX_HOME in this terminal is not /Users/y/.codex-work, so codex here would not use Work.'"))
        let defaultLine = TerminalCommandRules.setupCommand(account: defaultAccount, home: "/Users/y", shell: .bash, extra: nil)
        XCTAssertTrue(defaultLine.contains("[ -z \"$CLAUDE_CONFIG_DIR\" ] && echo 'Keel: this terminal uses Personal. Claude Code here reads ~/.claude.'"))
    }

    func testATerminalNamesWhoIsSignedInAndASharedLogin() {
        let login = TerminalLoginNote(email: "me@work.com", sharedWith: ["Personal"])
        let line = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: nil,
                                                     login: login)
        XCTAssertTrue(line.contains("echo 'Keel: this terminal uses Work. Claude Code here reads /Users/y/.claude-work, signed in as me@work.com. Personal is signed in to the same Claude login.'"))
        XCTAssertEqual(TerminalCommandRules.namesList(["A", "B", "C"]), "A, B and C")
    }

    func testATerminalNamesCredentialVariablesAndWrappersButNeverTheirValues() {
        let zsh = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: nil)
        XCTAssertTrue(zsh.contains("[ -n \"$ANTHROPIC_API_KEY\" ] && echo 'Keel: ANTHROPIC_API_KEY is set in this terminal, so Claude Code uses it instead of Work'\\''s sign-in.'"))
        XCTAssertFalse(zsh.contains("echo \"$ANTHROPIC_API_KEY"))
        XCTAssertTrue(zsh.contains("alias claude; declare -f claude;"))
        XCTAssertTrue(zsh.contains("grep -q '^#!.*sh'"))
        XCTAssertTrue(zsh.contains("unset _keel_p"))
        // fish has no `declare -f` or `$( )`: the wrapper check is left out there.
        let fish = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .fish, extra: nil)
        XCTAssertFalse(fish.contains("declare -f"))
        XCTAssertTrue(fish.contains("[ -n \"$CLAUDE_CODE_OAUTH_TOKEN\" ] && echo"))
    }

    func testTerminalLineForTheDefaultAccountUnsets() {
        let line = TerminalCommandRules.setupCommand(account: defaultAccount, home: "/Users/y", shell: .bash, extra: nil)
        XCTAssertTrue(line.hasPrefix("unset CLAUDE_CONFIG_DIR; unset CODEX_HOME; export KEEL_ACCOUNT='Personal'"))
    }

    func testTerminalLineCanRunACommand() {
        let line = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: "codex login")
        XCTAssertTrue(line.hasSuffix("; codex login"))
        XCTAssertFalse(line.contains("clear"))
    }

    func testTheFishTerminalLineNeverErasesAUniversalVariable() {
        // "Open terminal as Default" in fish: a bare `set -e CODEX_HOME` would delete the user's own
        // `set -Ux CODEX_HOME ...` for every fish session when no global one exists. Only the global scope.
        let line = TerminalCommandRules.setupCommand(account: defaultAccount, home: "/Users/y", shell: .fish, extra: nil)
        XCTAssertTrue(line.hasPrefix("set -e -g CLAUDE_CONFIG_DIR; set -e -g CODEX_HOME; set -gx KEEL_ACCOUNT 'Personal'"))
        XCTAssertFalse(line.contains("set -e CLAUDE_CONFIG_DIR"))
        XCTAssertFalse(line.contains("set -e CODEX_HOME"))
    }

    func testSignInToClaudeRunsOnlyInTheAccountsOwnFolder() {
        let command = TerminalCommandRules.claudeLoginCommand(account: workAccount, home: "/Users/y", shell: .zsh)
        let check = "[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude-work' ]"
        let intro = "Keel: signing in Work. Your browser decides which Claude account signs in. If it is signed in to"
            + " another account, sign out of claude.ai there first, or open the sign-in page in a private window."
        XCTAssertEqual(command, "clear; " + check + " && echo '" + intro + "'; "
                       + check + " && command claude auth login && echo 'Keel: Work is signed in. You can close this window.'; "
                       + check + " || echo 'Keel: CLAUDE_CONFIG_DIR in this terminal is not /Users/y/.claude-work, so"
                       + " Keel did not start the sign-in. Close this window and try again from Keel.'")
        let line = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: command)
        XCTAssertTrue(line.hasPrefix("export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'; "))
        XCTAssertTrue(line.hasSuffix("try again from Keel.'"))
        // Never "type claude, then /login" in a terminal that may run as another account.
        XCTAssertFalse(command.contains("/login"))
    }

    func testSignInToClaudeForTheDefaultAccountNeedsAnEmptyVariable() {
        let standard = TerminalCommandRules.claudeLoginCommand(account: defaultAccount, home: "/Users/y", shell: .bash)
        XCTAssertTrue(standard.hasPrefix("clear; [ -z \"$CLAUDE_CONFIG_DIR\" ] && echo 'Keel: signing in Personal. "))
        XCTAssertTrue(standard.contains("; [ -z \"$CLAUDE_CONFIG_DIR\" ] && command claude auth login && echo "))
        XCTAssertTrue(standard.hasSuffix("[ -z \"$CLAUDE_CONFIG_DIR\" ] || echo 'Keel: CLAUDE_CONFIG_DIR in this terminal is not empty, so Keel did not start the sign-in. Close this window and try again from Keel.'"))
    }

    func testSignInToClaudeOnAnOldVersionStartsClaudeAndPrintsTheNotes() {
        // Before 2.1.290 first-run setup shows its login prompt anyway, so the sign-in is `claude` itself.
        let old = TerminalCommandRules.claudeLoginCommand(account: workAccount, home: "/Users/y", shell: .zsh,
                                                          authLogin: false,
                                                          notes: ["ANTHROPIC_API_KEY is set in ~/.zshrc."])
        let check = "[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude-work' ]"
        XCTAssertTrue(old.contains("; " + check + " && echo 'ANTHROPIC_API_KEY is set in ~/.zshrc.'; " + check + " && command claude; "))
        XCTAssertFalse(old.contains("claude auth login"))
        XCTAssertFalse(old.contains("is signed in. You can close this window"))
    }

    func testSignInToClaudeQuotesOddNamesForEachShell() {
        let odd = Account(id: "odd", label: "O'Neil", colorIndex: 0, claudeDir: "/Users/y/.claude-o'neil",
                          codexHome: nil, isDefault: false)
        let zsh = TerminalCommandRules.claudeLoginCommand(account: odd, home: "/Users/y", shell: .zsh)
        XCTAssertTrue(zsh.contains("[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude-o'\\''neil' ] && echo 'Keel: signing in O'\\''Neil. "))
        let fish = TerminalCommandRules.claudeLoginCommand(account: odd, home: "/Users/y", shell: .fish)
        XCTAssertTrue(fish.contains("[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude-o\\'neil' ] && echo 'Keel: signing in O\\'Neil. "))
        XCTAssertTrue(fish.contains("is not /Users/y/.claude-o\\'neil, so Keel did not start the sign-in."))
    }

    func testTheCopiedSignInCommandCarriesTheFolderItself() {
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: workAccount, home: "/Users/y", shell: .zsh),
                       "CLAUDE_CONFIG_DIR='/Users/y/.claude-work' claude auth login")
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: workAccount, home: "/Users/y", shell: .fish),
                       "env CLAUDE_CONFIG_DIR='/Users/y/.claude-work' claude auth login")
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: workAccount, home: "/Users/y", shell: .other,
                                                                authLogin: false),
                       "env CLAUDE_CONFIG_DIR='/Users/y/.claude-work' claude")
        // The default account: the variable is removed for that one command (a subshell keeps the terminal's own).
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: defaultAccount, home: "/Users/y", shell: .bash),
                       "(unset CLAUDE_CONFIG_DIR; claude auth login)")
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: defaultAccount, home: "/Users/y", shell: .fish),
                       "env -u CLAUDE_CONFIG_DIR claude auth login")
        // The user's own kept text for the default account, exactly.
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: defaultAccount, home: "/Users/y", shell: .zsh,
                                                                keepDefaultConfigDir: "/Users/y/.claude/"),
                       "CLAUDE_CONFIG_DIR='/Users/y/.claude/' claude auth login")
        XCTAssertEqual(TerminalCommandRules.copyableCodexLogin(account: workAccount, home: "/Users/y", shell: .zsh),
                       "CODEX_HOME='/Users/y/.codex-work' codex login")
        XCTAssertEqual(TerminalCommandRules.copyableCodexLogin(account: defaultAccount, home: "/Users/y", shell: .zsh),
                       "(unset CODEX_HOME; codex login)")
        let odd = Account(id: "odd", label: "Odd", colorIndex: 0, claudeDir: "/Users/y/.claude-o'x",
                          codexHome: nil, isDefault: false)
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: odd, home: "/Users/y", shell: .zsh),
                       "CLAUDE_CONFIG_DIR='/Users/y/.claude-o'\\''x' claude auth login")
    }

    func testSignInToCodexRunsOnlyWhenCodexHomeIsTheAccountsFolder() {
        let command = TerminalCommandRules.codexLoginCommand(account: workAccount, home: "/Users/y", shell: .zsh)
        let check = "[ \"$CODEX_HOME\" = '/Users/y/.codex-work' ]"
        XCTAssertEqual(command, check + " && echo 'Keel: signing in Work to Codex. Your browser decides which ChatGPT"
                       + " account signs in. If it is signed in to another account, sign out there first, or open the"
                       + " sign-in page in a private window.'; "
                       + check + " && codex login; "
                       + check + " || echo 'Keel: CODEX_HOME in this terminal is not "
                       + "/Users/y/.codex-work, so codex login did not run. Close this window and try again from Keel.'")
        // An account on ~/.codex (the default account): the variable must be empty.
        let standard = TerminalCommandRules.codexLoginCommand(account: defaultAccount, home: "/Users/y", shell: .bash)
        XCTAssertTrue(standard.hasPrefix("[ -z \"$CODEX_HOME\" ] && echo 'Keel: signing in Personal to Codex. "))
        XCTAssertTrue(standard.contains("; [ -z \"$CODEX_HOME\" ] && codex login; [ -z \"$CODEX_HOME\" ] || echo "))
        // fish quoting.
        let odd = Account(id: "odd", label: "Odd", colorIndex: 0, claudeDir: "/Users/y/.claude-odd",
                          codexHome: "/Users/y/.codex-o'x", isDefault: false)
        XCTAssertTrue(TerminalCommandRules.codexLoginCommand(account: odd, home: "/Users/y", shell: .fish)
            .hasPrefix("[ \"$CODEX_HOME\" = '/Users/y/.codex-o\\'x' ] && echo "))
        let line = TerminalCommandRules.setupCommand(account: workAccount, home: "/Users/y", shell: .zsh, extra: command)
        XCTAssertTrue(line.hasPrefix("export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'; export CODEX_HOME='/Users/y/.codex-work'; "))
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
        let above = AccountProposal(id: "x", label: "X", claudeDir: home + "/..", codexHome: home + "/.codex-x",
                                    createClaudeDir: true, createCodexHome: false)
        XCTAssertThrowsError(try AccountDiscovery(paths: paths).createFolders(for: above))
    }

    func testOnlyAHiddenFolderDirectlyInHomeIsAccepted() {
        XCTAssertTrue(AccountDiscovery.isHiddenFolderInHome("/Users/y/.claude-personal", home: "/Users/y"))
        XCTAssertTrue(AccountDiscovery.isHiddenFolderInHome("/Users/y/.codex-personal", home: "/Users/y"))
        XCTAssertFalse(AccountDiscovery.isHiddenFolderInHome("/Users/y/..", home: "/Users/y"))
        XCTAssertFalse(AccountDiscovery.isHiddenFolderInHome("/Users/y/.", home: "/Users/y"))
        XCTAssertFalse(AccountDiscovery.isHiddenFolderInHome("/Users/y/.claude/x", home: "/Users/y"))
        XCTAssertFalse(AccountDiscovery.isHiddenFolderInHome("/Users/yz/.claude-x", home: "/Users/y"))
        XCTAssertFalse(AccountDiscovery.isHiddenFolderInHome("/Users/y/claude", home: "/Users/y"))
        XCTAssertFalse(AccountDiscovery.isHiddenFolderInHome("/.claude", home: ""))
    }

    func testAddingPersonalNeverWritesInTheWorkFolders() throws {
        // Work lives in ~/.claude and ~/.codex. Adding Personal creates two new folders and changes nothing else.
        let work = home + "/.claude"
        try fm.createDirectory(atPath: work, withIntermediateDirectories: true)
        fm.createFile(atPath: home + "/.claude.json", contents: Data(#"{"oauthAccount":{"emailAddress":"me@work.com"}}"#.utf8))
        fm.createFile(atPath: work + "/settings.json", contents: Data("{}".utf8))
        let before = (try? fm.contentsOfDirectory(atPath: home))?.sorted() ?? []
        let workBefore = (try? fm.contentsOfDirectory(atPath: work))?.sorted() ?? []
        let workAccountHere = Account(id: "default", label: "Work", colorIndex: 0, claudeDir: work,
                                      codexHome: home + "/.codex", isDefault: true)
        let discovery = AccountDiscovery(paths: paths)
        guard let proposal = AccountRules.proposal(name: "Personal", home: home, accounts: [workAccountHere],
                                                   exists: { discovery.folderExists($0) }) else {
            return XCTFail("no proposal")
        }
        try discovery.createFolders(for: proposal)
        let after = (try? fm.contentsOfDirectory(atPath: home))?.sorted() ?? []
        XCTAssertEqual(Set(after).subtracting(before), [".claude-personal", ".codex-personal"])
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: work))?.sorted() ?? [], workBefore)
        XCTAssertEqual(mode(of: home + "/.claude-personal"), 0o700)
        XCTAssertEqual(mode(of: home + "/.codex-personal"), 0o700)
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
