// AccountEnvironmentTests.swift
// Tests for the scan that finds what makes switching accounts pointless or risky: credential variables in the
// shell files and launchd, an apiKeyHelper in an account's settings.json, and the user's own CLAUDE_CONFIG_DIR
// set to the default folder (the exact text it holds). Also the ZDOTDIR forms the shell hook must notice.
import XCTest
@testable import KeelCore

final class AccountEnvironmentTests: XCTestCase {
    private let fm = FileManager.default
    private let home = "/Users/y"
    private var tempHome = ""

    override func setUp() {
        super.setUp()
        tempHome = NSTemporaryDirectory() + "keel-env-" + UUID().uuidString
        try? fm.createDirectory(atPath: tempHome, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: tempHome)
        super.tearDown()
    }

    private func write(_ text: String, to path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: - Which credential variables a file sets

    func testTheCredentialVariablesAFileSets() {
        let text = """
        export ANTHROPIC_API_KEY=sk-x
        typeset -x CLAUDE_CODE_USE_BEDROCK=1
        set -gx ANTHROPIC_PROFILE work
        # export ANTHROPIC_AUTH_TOKEN=y
        MY_CLAUDE_CODE_OAUTH_TOKEN=z
        echo $CLAUDE_SECURESTORAGE_CONFIG_DIR
        """
        XCTAssertEqual(ShellHookRules.setNames(in: text, watched: AccountEnvironmentRules.overridingNames),
                       ["ANTHROPIC_API_KEY", "ANTHROPIC_PROFILE", "CLAUDE_CODE_USE_BEDROCK"])
        // A second command on the line counts; `declare -x` and fish's universal `set -Ux` too.
        XCTAssertEqual(ShellHookRules.setNames(in: "a=1; export ANTHROPIC_AUTH_TOKEN=t\n",
                                               watched: AccountEnvironmentRules.overridingNames),
                       ["ANTHROPIC_AUTH_TOKEN"])
        XCTAssertEqual(ShellHookRules.setNames(in: "declare -x CLAUDE_CODE_USE_VERTEX=1\nset -Ux CLAUDE_CODE_OAUTH_TOKEN t\n",
                                               watched: AccountEnvironmentRules.overridingNames),
                       ["CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_USE_VERTEX"])
        // Inside a condition or a block.
        XCTAssertEqual(ShellHookRules.setNames(in: "[ -f ~/.key ] && export ANTHROPIC_API_KEY=$(cat ~/.key)\nif true; then export CLAUDE_CODE_USE_VERTEX=1; fi\n",
                                               watched: AccountEnvironmentRules.overridingNames),
                       ["ANTHROPIC_API_KEY", "CLAUDE_CODE_USE_VERTEX"])
        // Keel's own block is not the user's.
        let block = ShellHookRules.beginMarker + "\nexport ANTHROPIC_API_KEY=x\n" + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.setNames(in: block, watched: AccountEnvironmentRules.overridingNames), [])
    }

    /// `set -Ux ANTHROPIC_API_KEY ...` typed once at a fish prompt is kept only in fish_variables, as an exported
    /// SETUVAR line. It reaches every fish terminal, so it is named like a line in config.fish. A universal variable
    /// that is not exported never reaches Claude Code.
    func testAFishUniversalVariableIsNamed() {
        let text = """
        # This file contains fish universal variable definitions.
        # VERSION: 3.0
        SETUVAR --export ANTHROPIC_API_KEY:sk\\x2dsecret
        SETUVAR ANTHROPIC_AUTH_TOKEN:not\\x20exported
        SETUVAR --export --path CLAUDE_CODE_USE_BEDROCK:1
        SETUVAR --export ANTHROPIC_PROFILE_OLD:x
        SETUVAR fish_greeting:
        """
        XCTAssertEqual(ShellHookRules.setNames(in: text, watched: AccountEnvironmentRules.overridingNames),
                       ["ANTHROPIC_API_KEY", "CLAUDE_CODE_USE_BEDROCK"])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "SETUVAR --export CLAUDE_CONFIG_DIR:/Users/y/\\x2eclaude\n"),
                       ["CLAUDE_CONFIG_DIR"])
        // The value is escaped by fish, so Keel never reads one from this file.
        XCTAssertEqual(ShellHookRules.assignedValueWords(of: "CLAUDE_CONFIG_DIR",
                                                         in: "SETUVAR --export CLAUDE_CONFIG_DIR:/Users/y/\\x2eclaude\n"), [])
    }

    func testTheScannerReadsFishUniversalVariables() {
        write("SETUVAR --export ANTHROPIC_API_KEY:sk\\x2dsecret\n", to: tempHome + "/.config/fish/fish_variables")
        let scanner = AccountEnvironmentScanner(paths: Paths(home: tempHome), getenv: { _ in nil })
        let report = scanner.scan(shell: .fish, accounts: [], keelSetsConfigDir: false)
        XCTAssertEqual(report.overrides, [CredentialOverride(name: "ANTHROPIC_API_KEY", source: "~/.config/fish/fish_variables")])
        XCTAssertFalse(String(describing: report).contains("secret"))
    }

    func testTheOldExportNamesStillWork() {
        XCTAssertEqual(ShellHookRules.userExportNames(in: "typeset -gx CODEX_HOME=/x\n"), ["CODEX_HOME"])
        // A prefix before a command sets the variable for that command only (a `claude-personal` wrapper), not for
        // the shell: it is not "your terminals use this folder".
        XCTAssertEqual(ShellHookRules.userExportNames(in: "A=1 CLAUDE_CONFIG_DIR=/y claude\n"), [])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "  CLAUDE_CONFIG_DIR=~/.claude-personal claude \"$@\"\n"), [])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "A=1 CLAUDE_CONFIG_DIR=/y\n"), ["CLAUDE_CONFIG_DIR"])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "CLAUDE_CONFIG_DIR=/y\n"), ["CLAUDE_CONFIG_DIR"])
        XCTAssertEqual(ShellHookRules.assignedValueWords(of: "CLAUDE_CONFIG_DIR", in: "CLAUDE_CONFIG_DIR=/y claude \"$@\"\n"), [])
        XCTAssertEqual(ShellHookRules.assignedValueWords(of: "CLAUDE_CONFIG_DIR", in: "export CLAUDE_CONFIG_DIR=/y\n"), ["/y"])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "alias c='CLAUDE_CONFIG_DIR=/y claude'\n"), [])
    }

    // MARK: - The value a line gives CLAUDE_CONFIG_DIR

    private func value(_ line: String) -> String? {
        guard let word = ShellHookRules.assignedValueWords(of: "CLAUDE_CONFIG_DIR", in: line + "\n").last else { return nil }
        return ShellHookRules.literalValue(word, home: home)
    }

    func testTheValueIsTheTextTheVariableHolds() {
        XCTAssertEqual(value("export CLAUDE_CONFIG_DIR=\"$HOME/.claude\""), "/Users/y/.claude")
        XCTAssertEqual(value("CLAUDE_CONFIG_DIR=~/.claude # personal"), "/Users/y/.claude")
        XCTAssertEqual(value("export CLAUDE_CONFIG_DIR=\"${HOME}/.claude/\""), "/Users/y/.claude/")   // the slash stays
        XCTAssertEqual(value("export CLAUDE_CONFIG_DIR='~/.claude'"), "~/.claude")                   // a quoted ~ stays
        XCTAssertEqual(value("export CLAUDE_CONFIG_DIR=\"~/.claude\""), "~/.claude")
        XCTAssertEqual(value("export CLAUDE_CONFIG_DIR=/Users/y//.claude"), "/Users/y//.claude")      // as written
        XCTAssertEqual(value("export CLAUDE_CONFIG_DIR=\"/Users/y/my folder/.claude\""), "/Users/y/my folder/.claude")
        XCTAssertEqual(value("set -gx CLAUDE_CONFIG_DIR ~/.claude"), "/Users/y/.claude")
        XCTAssertEqual(value("typeset -x CLAUDE_CONFIG_DIR=$HOME/.claude"), "/Users/y/.claude")
    }

    func testAValueKeelCannotKnowWithoutTheShellIsNil() {
        XCTAssertNil(value("export CLAUDE_CONFIG_DIR=$XDG_CONFIG_HOME/claude"))
        XCTAssertNil(value("export CLAUDE_CONFIG_DIR=$HOMEDIR/.claude"))
        XCTAssertNil(value("export CLAUDE_CONFIG_DIR=\"$(pwd)/.claude\""))
        XCTAssertNil(value("export CLAUDE_CONFIG_DIR=~bob/.claude"))
        XCTAssertNil(value("export CLAUDE_CONFIG_DIR=`echo /x`"))
        // Not an assignment of this variable at all.
        XCTAssertNil(value("export MY_CLAUDE_CONFIG_DIR=/x"))
        XCTAssertNil(value("# export CLAUDE_CONFIG_DIR=/x"))
    }

    func testTheDefaultFolderInAnySpelling() {
        XCTAssertTrue(AccountEnvironmentRules.isDefaultClaudeFolder("/Users/y/.claude", home: home))
        XCTAssertTrue(AccountEnvironmentRules.isDefaultClaudeFolder("/Users/y/.claude/", home: home))
        XCTAssertTrue(AccountEnvironmentRules.isDefaultClaudeFolder("/Users/y//.claude", home: home))
        XCTAssertTrue(AccountEnvironmentRules.isDefaultClaudeFolder("~/.claude", home: home))
        XCTAssertFalse(AccountEnvironmentRules.isDefaultClaudeFolder("/Users/y/.claude-work", home: home))
        XCTAssertFalse(AccountEnvironmentRules.isDefaultClaudeFolder("", home: home))
    }

    func testTheLastAssignmentInReadOrderDecides() {
        let zshenv = (path: "~/.zshenv", text: "export CLAUDE_CONFIG_DIR=~/.claude-work\n")
        let zshrc = (path: "~/.zshrc", text: "export CLAUDE_CONFIG_DIR=\"$HOME/.claude\"\n")
        XCTAssertEqual(AccountEnvironmentRules.defaultConfigDir(files: [zshenv, zshrc], launchdValue: nil, home: home),
                       DefaultConfigDirSetting(source: "~/.zshrc", value: "/Users/y/.claude"))
        // The other way round the user's terminals end on another folder: nothing to warn about, even with launchd.
        XCTAssertNil(AccountEnvironmentRules.defaultConfigDir(files: [zshrc, zshenv], launchdValue: "/Users/y/.claude",
                                                              home: home))
        // A last value Keel cannot read is not guessed.
        let unknown = (path: "~/.zshrc", text: "export CLAUDE_CONFIG_DIR=$DIR\n")
        XCTAssertNil(AccountEnvironmentRules.defaultConfigDir(files: [zshrc, unknown], launchdValue: nil, home: home))
    }

    func testLaunchdCountsOnlyWhenNoFileSetsIt() {
        let plain = (path: "~/.zshrc", text: "export A=1\n")
        XCTAssertEqual(AccountEnvironmentRules.defaultConfigDir(files: [plain], launchdValue: "/Users/y/.claude/", home: home),
                       DefaultConfigDirSetting(source: "launchctl", value: "/Users/y/.claude/"))
        XCTAssertNil(AccountEnvironmentRules.defaultConfigDir(files: [plain], launchdValue: "/Users/y/.claude-work", home: home))
        XCTAssertNil(AccountEnvironmentRules.defaultConfigDir(files: [plain], launchdValue: "", home: home))
        XCTAssertNil(AccountEnvironmentRules.defaultConfigDir(files: [], launchdValue: nil, home: home))
    }

    // MARK: - The list of findings

    func testFindingsKeepTheirOrderAndAreNamedOnce() {
        let files = [(path: "~/.zshrc", text: "export ANTHROPIC_API_KEY=x\n")]
        let found = AccountEnvironmentRules.overrides(files: files,
                                                      launchdSet: ["ANTHROPIC_API_KEY", "CLAUDE_CODE_USE_VERTEX"],
                                                      helpers: [(accountId: "work", path: "~/.claude-work/settings.json")])
        XCTAssertEqual(found, [
            CredentialOverride(name: "ANTHROPIC_API_KEY", source: "~/.zshrc"),
            CredentialOverride(name: "CLAUDE_CODE_USE_VERTEX", source: "launchctl"),
            CredentialOverride(name: "apiKeyHelper", source: "~/.claude-work/settings.json", accountId: "work")
        ])
        XCTAssertEqual(AccountEnvironmentRules.overrides(files: [], launchdSet: [], helpers: []), [])
    }

    func testApiKeyHelperIsOnlyLookedFor() {
        XCTAssertTrue(AccountEnvironmentRules.settingsHasApiKeyHelper(Data(#"{"apiKeyHelper": "~/bin/key.sh"}"#.utf8)))
        XCTAssertFalse(AccountEnvironmentRules.settingsHasApiKeyHelper(Data(#"{"apiKeyHelper": "  "}"#.utf8)))
        XCTAssertFalse(AccountEnvironmentRules.settingsHasApiKeyHelper(Data(#"{"env": {"apiKeyHelper": "x"}}"#.utf8)))
        XCTAssertFalse(AccountEnvironmentRules.settingsHasApiKeyHelper(Data("not json".utf8)))
    }

    func testTheFilesEachShellIsScannedIn() {
        XCTAssertEqual(AccountEnvironmentRules.scanFiles(for: .zsh, home: home, exists: { _ in false }),
                       ["/Users/y/.zshenv", "/Users/y/.zprofile", "/Users/y/.zshrc"])
        XCTAssertEqual(AccountEnvironmentRules.scanFiles(for: .bash, home: home, exists: { $0 == "/Users/y/.bashrc" }),
                       ["/Users/y/.bash_profile", "/Users/y/.bashrc"])
        XCTAssertEqual(AccountEnvironmentRules.scanFiles(for: .fish, home: home, exists: { _ in false }),
                       ["/Users/y/.config/fish/fish_variables", "/Users/y/.config/fish/config.fish"])
        XCTAssertEqual(AccountEnvironmentRules.scanFiles(for: .other, home: home, exists: { _ in true }), [])
    }

    // MARK: - The scanner on a throw-away home folder

    func testTheScannerNamesEachFindingAndNeverKeepsAValue() {
        write("export ANTHROPIC_API_KEY=sk-ant-secret\nexport CLAUDE_CONFIG_DIR=~/.claude\n", to: tempHome + "/.zshrc")
        write(#"{"apiKeyHelper": "/secret/helper.sh"}"#, to: tempHome + "/.claude-work/settings.json")
        let accounts = [
            Account(id: "default", label: "Default", colorIndex: 0, claudeDir: tempHome + "/.claude", codexHome: nil, isDefault: true),
            Account(id: "work", label: "Work", colorIndex: 1, claudeDir: tempHome + "/.claude-work", codexHome: nil, isDefault: false)
        ]
        let launchd = ["ANTHROPIC_PROFILE": "p-secret", "CLAUDE_CONFIG_DIR": tempHome + "/.claude-x"]
        let scanner = AccountEnvironmentScanner(paths: Paths(home: tempHome), getenv: { launchd[$0] })
        let report = scanner.scan(shell: .zsh, accounts: accounts, keelSetsConfigDir: false)
        XCTAssertEqual(report.overrides, [
            CredentialOverride(name: "ANTHROPIC_API_KEY", source: "~/.zshrc"),
            CredentialOverride(name: "ANTHROPIC_PROFILE", source: "launchctl"),
            CredentialOverride(name: "apiKeyHelper", source: "~/.claude-work/settings.json", accountId: "work")
        ])
        // The shell file wins over launchd for CLAUDE_CONFIG_DIR, and the text is what the shell gives it.
        XCTAssertEqual(report.defaultConfigDir, DefaultConfigDirSetting(source: "~/.zshrc", value: tempHome + "/.claude"))
        XCTAssertFalse(String(describing: report).contains("secret"))
    }

    func testLaunchdsConfigDirIsKeelsOwnWhileTheDockSettingIsOn() {
        let launchd = ["CLAUDE_CONFIG_DIR": tempHome + "/.claude"]
        let scanner = AccountEnvironmentScanner(paths: Paths(home: tempHome), getenv: { launchd[$0] })
        XCTAssertEqual(scanner.scan(shell: .zsh, accounts: [], keelSetsConfigDir: false).defaultConfigDir,
                       DefaultConfigDirSetting(source: "launchctl", value: tempHome + "/.claude"))
        XCTAssertNil(scanner.scan(shell: .zsh, accounts: [], keelSetsConfigDir: true).defaultConfigDir)
    }

    // MARK: - ZDOTDIR in its other forms

    func testZdotdirSetWithAParameterDefaultOrABareExport() {
        XCTAssertTrue(ShellHookRules.setsZdotdir(": ${ZDOTDIR:=$HOME/.config/zsh}\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir(": ${ZDOTDIR=/z}\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir(": ${ZDOTDIR:=$HOME}\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("export ZDOTDIR\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("typeset -x ZDOTDIR\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("typeset -gx ZDOTDIR=$HOME/z\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("declare -x ZDOTDIR\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("typeset ZDOTDIR\n"))          // not exported
        XCTAssertFalse(ShellHookRules.setsZdotdir("export ZDOTDIR_OLD\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("# export ZDOTDIR\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("echo ${ZDOTDIR:-$HOME}\n"))  // only reads it
    }

    func testTheInstallerSeesABareExportInZshenv() {
        write(": ${ZDOTDIR:=$HOME/.config/zsh}\nexport ZDOTDIR\n", to: tempHome + "/.zshenv")
        let installer = ShellHookInstaller(paths: Paths(home: tempHome), environment: [:], systemZshenv: "")
        XCTAssertEqual(installer.zdotdirSource(), "~/.zshenv")
        XCTAssertThrowsError(try installer.connect(shell: .zsh))
        XCTAssertFalse(fm.fileExists(atPath: tempHome + "/.zshrc"))
    }
}
