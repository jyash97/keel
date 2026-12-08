// AccountSwitchJourneyTests.swift
// Switching accounts as a person meets it, end to end on a throw-away home folder, with a REAL shell as the "new
// terminal" (the unit tests check the text of each file; this checks that the files work together):
//
//   Connect the shell hook (one block in ~/.zshrc or ~/.bash_profile) -> switch to Work (ActiveAccountWriter rewrites
//   active-account.sh) -> a new terminal reads its startup file and gets Work's CLAUDE_CONFIG_DIR, CODEX_HOME and
//   KEEL_ACCOUNT -> switch back to Default: a new terminal, even one opened from a Work terminal, has neither folder
//   variable -> Disconnect: the startup file is byte for byte what it was.
//
// The shell is started with HOME set to the temp folder and with the account variables of the machine running the
// tests removed (a developer may run them from a Claude Code terminal), and it sources the startup file itself: zsh -f
// and bash --norc skip the Mac's own /etc files, so only the test's files are read. No real home folder is touched.
import XCTest
@testable import KeelCore

final class AccountSwitchJourneyTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        base = NSTemporaryDirectory() + "keel-switch-journey-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = GitFixture.realPath(base)
    }

    override func tearDown() {
        if !base.isEmpty { try? fm.removeItem(atPath: base) }
        super.tearDown()
    }

    private func put(_ text: String, at path: String) throws {
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        XCTAssertTrue(fm.createFile(atPath: path, contents: Data(text.utf8)), path)
    }

    private var defaultAccount: Account {
        Account(id: "default", label: "Default", colorIndex: 0, claudeDir: home + "/.claude", codexHome: home + "/.codex",
                isDefault: true)
    }

    private var workAccount: Account {
        Account(id: "work", label: "Work", colorIndex: 1, claudeDir: home + "/.claude-work",
                codexHome: home + "/.codex-work", isDefault: false)
    }

    /// The variables a terminal of the machine running the tests may have, and the ones that would make a shell read
    /// other startup files.
    private static let journeyShellVariables = ["CLAUDE_CONFIG_DIR", "CODEX_HOME", "KEEL_ACCOUNT",
                                                MigrationRules.legacyAccountVariable, "ZDOTDIR", "ENV", "BASH_ENV"]

    /// What a new terminal sees: a real shell with this home reads `startupFile` and prints the three variables ("-"
    /// for one that is not set). `inherited` is the environment of the terminal it was opened from.
    /// Callers skip first when a shell is missing (`journeySkipWithoutShells`): a skip thrown inside an assertion
    /// would count as a failure.
    private func journeyNewTerminal(reading startupFile: String, bash: Bool = false,
                                    inherited: [String: String] = [:]) -> String {
        let script = #". "$1"; printf '%s|%s|%s' "${CLAUDE_CONFIG_DIR--}" "${CODEX_HOME--}" "${KEEL_ACCOUNT--}""#
        let executable: String
        let args: [String]
        if bash {
            executable = "/bin/bash"
            args = ["--noprofile", "--norc", "-c", script, "keel-journey", startupFile]
        } else if fm.isExecutableFile(atPath: "/bin/zsh") {
            executable = "/bin/zsh"
            args = ["-f", "-c", script, "keel-journey", startupFile]
        } else {
            executable = "/bin/sh"   // the block is POSIX: any sh reads it the same way
            args = ["-c", script, "keel-journey", startupFile]
        }
        var environment = inherited
        environment["HOME"] = home
        let unset = Self.journeyShellVariables.filter { inherited[$0] == nil }
        let result = Shell.run(executable: executable, args: args, timeout: 30, environment: environment,
                               unsetting: unset)
        XCTAssertFalse(result.timedOut, "the shell did not finish")
        XCTAssertEqual(result.exitCode, 0, "the shell failed")
        return result.stdout
    }

    private func journeySkipWithoutShells(bash: Bool = false) throws {
        try XCTSkipUnless(fm.isExecutableFile(atPath: bash ? "/bin/bash" : "/bin/sh"), "no shell to start")
    }

    /// The person's own files in their folders, as bytes, to prove that nothing in them changes.
    private func journeyTheirFiles() throws -> [String: Data] {
        let files: [String: String] = [
            home + "/.claude/settings.json": #"{"model":"opus"}"#,
            home + "/.claude-work/CLAUDE.md": "# Work notes\n",
            home + "/.codex-work/config.toml": "model = \"o3\"\n",
            home + "/.claude.json": #"{"oauthAccount":{"emailAddress":"me@example.com"}}"#
        ]
        var result: [String: Data] = [:]
        for (path, text) in files {
            try put(text, at: path)
            result[path] = Data(text.utf8)
        }
        return result
    }

    // MARK: - zsh (the macOS default)

    func testASwitchReachesTheNextNewTerminalAndDisconnectGivesZshrcBack() throws {
        try journeySkipWithoutShells()
        let theirs = try journeyTheirFiles()
        let zshrc = home + "/.zshrc"
        let original = "export EDITOR=vim\nalias gs='git status'\n"
        try put(original, at: zshrc)
        let installer = ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
        let writer = ActiveAccountWriter(paths: paths)

        // Without the hook, an account Keel writes reaches no terminal.
        try writer.write(workAccount)
        XCTAssertEqual(journeyNewTerminal(reading: zshrc), "-|-|-")

        // Connect: one block at the end of ~/.zshrc; the file as it was is kept next to it.
        XCTAssertEqual(try installer.connect(shell: .zsh), [zshrc])
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertTrue(installer.follows(shell: .zsh))
        XCTAssertEqual(fm.contents(atPath: zshrc + ".keel-backup"), Data(original.utf8))

        // Work is the active account: the next new terminal uses Work's two folders.
        XCTAssertEqual(journeyNewTerminal(reading: zshrc), "\(home)/.claude-work|\(home)/.codex-work|Work")

        // Back to Default: a new terminal has neither folder variable, even one opened from a Work terminal.
        try writer.write(defaultAccount)
        let fromWork = ["CLAUDE_CONFIG_DIR": home + "/.claude-work", "CODEX_HOME": home + "/.codex-work",
                        "KEEL_ACCOUNT": "Work"]
        XCTAssertEqual(journeyNewTerminal(reading: zshrc, inherited: fromWork), "-|-|Personal")

        // Disconnect: ~/.zshrc is byte for byte what it was, and new terminals no longer follow Keel.
        XCTAssertEqual(try installer.disconnect(), [zshrc])
        XCTAssertEqual(fm.contents(atPath: zshrc), Data(original.utf8))
        XCTAssertEqual(installer.state(), .notConnected)
        XCTAssertFalse(installer.follows(shell: .zsh))
        try writer.write(workAccount)
        XCTAssertEqual(journeyNewTerminal(reading: zshrc), "-|-|-")

        // Nothing of the person's changed on the way, and the backup Connect made is still theirs.
        for (path, bytes) in theirs { XCTAssertEqual(fm.contents(atPath: path), bytes, path) }
        XCTAssertEqual(fm.contents(atPath: zshrc + ".keel-backup"), Data(original.utf8))
    }

    func testAFolderNameWithASpaceAndAQuoteReachesTheTerminalExactly() throws {
        try journeySkipWithoutShells()
        let zshrc = home + "/.zshrc"
        try put("export A=1\n", at: zshrc)
        _ = try ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "").connect(shell: .zsh)
        let odd = Account(id: "client", label: "Client's \"X\"", colorIndex: 2, claudeDir: home + "/.claude-o'brien x",
                          codexHome: home + "/.codex $HOME `x`", isDefault: false)
        try ActiveAccountWriter(paths: paths).write(odd)
        XCTAssertEqual(journeyNewTerminal(reading: zshrc),
                       "\(home)/.claude-o'brien x|\(home)/.codex $HOME `x`|Client's \"X\"")
    }

    // MARK: - bash

    func testBashReadsTheSameSwitchFromItsLoginFile() throws {
        try journeySkipWithoutShells(bash: true)
        let profile = home + "/.bash_profile"
        let original = "export PATH=\"$PATH:/opt/bin\"\n"
        try put(original, at: profile)
        let installer = ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
        XCTAssertEqual(try installer.connect(shell: .bash), [profile])

        try ActiveAccountWriter(paths: paths).write(workAccount)
        XCTAssertEqual(journeyNewTerminal(reading: profile, bash: true),
                       "\(home)/.claude-work|\(home)/.codex-work|Work")
        try ActiveAccountWriter(paths: paths).write(defaultAccount)
        XCTAssertEqual(journeyNewTerminal(reading: profile, bash: true,
                                              inherited: ["CLAUDE_CONFIG_DIR": home + "/.claude-work"]),
                       "-|-|Personal")

        XCTAssertEqual(try installer.disconnect(), [profile])
        XCTAssertEqual(fm.contents(atPath: profile), Data(original.utf8))
    }
}
