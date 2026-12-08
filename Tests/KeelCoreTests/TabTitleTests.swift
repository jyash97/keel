// TabTitleTests.swift
// "Show the account in terminal tab titles" (TabTitleRules): the folder list Keel keeps, the lines the active-account
// files get while the setting is on (and that the files are byte for byte the same while it is off), the line typed by
// "Open terminal as", keel-hook.sh's one line of terminalSequence JSON (run for real with /bin/sh against a throw-away
// HOME), the prompt function (run with /bin/bash, and /bin/zsh when it is there), and the panel name without the
// account in front.
import XCTest
@testable import KeelCore

final class TabTitleTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var script: String { base + "/keel-hook.sh" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        let made = NSTemporaryDirectory() + "keel-tab-titles-" + UUID().uuidString
        try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
        base = GitFixture.realPath(made)
        home = base + "/home"
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try KeelScripts.hook.write(toFile: script, atomically: true, encoding: .utf8)
    }

    override func tearDown() {
        if !base.isEmpty { try? fm.removeItem(atPath: base) }
        super.tearDown()
    }

    // MARK: - Fixtures

    private func personal(_ home: String) -> Account {
        Account(id: "default", label: "Default", colorIndex: 0, claudeDir: home + "/.claude",
                codexHome: home + "/.codex", isDefault: true)
    }

    private func work(_ home: String) -> Account {
        Account(id: "work", label: "Work", colorIndex: 1, claudeDir: home + "/.claude-work",
                codexHome: home + "/.codex-work", isDefault: false)
    }

    /// A folder with `.git/HEAD` on `branch` (no git needed: the readers only read that file).
    private func repo(_ name: String, branch: String) throws -> String {
        let dir = base + "/" + name
        try fm.createDirectory(atPath: dir + "/.git", withIntermediateDirectories: true)
        try ("ref: refs/heads/" + branch + "\n").write(toFile: dir + "/.git/HEAD", atomically: true, encoding: .utf8)
        return dir
    }

    private func writeList() throws {
        let text = TabTitleRules.mapText(accounts: [personal(home), work(home)], linkedFolders: [:], home: home)
        XCTAssertTrue(try TabTitleRules.sync(text, paths: paths))
    }

    /// Runs `executable` with `arguments`, the environment and stdin given; returns stdout and the exit status.
    private func run(_ executable: String, _ arguments: [String], env: [String: String], stdin: String = "",
                     in folder: String? = nil) throws -> (out: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = env
        if let folder = folder { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
        try? input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), process.terminationStatus)
    }

    private func hook(_ event: String, _ payload: String, extra: [String: String] = [:]) throws -> String {
        var env = ["HOME": home, "PATH": "/usr/bin:/bin"]
        for (key, value) in extra { env[key] = value }
        let result = try run("/bin/sh", [script, event], env: env, stdin: payload)
        XCTAssertEqual(result.status, 0)
        return result.out
    }

    /// The terminalSequence of the hook's output, after checking it is exactly one line of valid JSON.
    private func titleSequence(_ output: String, file: StaticString = #filePath, line: UInt = #line) -> String? {
        XCTAssertTrue(output.hasSuffix("\n"), "one line", file: file, line: line)
        XCTAssertEqual(output.split(separator: "\n", omittingEmptySubsequences: false).count, 2, "one line",
                       file: file, line: line)
        guard let object = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any] else {
            XCTFail("not valid JSON: \(output)", file: file, line: line)
            return nil
        }
        XCTAssertEqual(object.count, 1, file: file, line: line)
        return object["terminalSequence"] as? String
    }

    private func title(_ text: String) -> String { "\u{1B}]0;" + text + "\u{07}" }

    // MARK: - Names and the folder list

    func testALabelLosesControlCharactersAndIsCutTo24() {
        XCTAssertEqual(TabTitleRules.label("Wo\trk\u{1B}[31m\n"), "Work[31m")
        XCTAssertEqual(TabTitleRules.label(String(repeating: "a", count: 30)), String(repeating: "a", count: 24))
        let laptop = "Work \u{1F9D1}\u{200D}\u{1F4BB}"
        XCTAssertEqual(TabTitleRules.label(laptop), laptop, "an emoji keeps its joiner")
        XCTAssertEqual(TabTitleRules.label(for: personal("/Users/y")), "Personal", "the name every screen shows")
    }

    func testTheListHasOneLinePerFolderWithTheAccountsName() {
        let accounts = [personal("/Users/y"), work("/Users/y"),
                        Account(id: "lab", label: "Lab", colorIndex: 2, claudeDir: "/Users/y/.claude-l\tab",
                                codexHome: nil, isDefault: false)]
        let text = TabTitleRules.mapText(accounts: accounts,
                                         linkedFolders: ["/Users/y/.claude-old/": "work", "/Users/y/.claude-x": "gone"],
                                         home: "/Users/y", keepDefaultConfigDir: "/Users/y//.claude/")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(lines, [
            TabTitleRules.mapHeader,
            "/Users/y/.claude\tPersonal",
            "/Users/y//.claude\tPersonal",          // the kept text as written (one trailing "/" off)
            "/Users/y/.claude-work\tWork",
            "/Users/y/.claude-old\tWork",           // part of Work
            "",
        ], "a folder with a tab is left out, a link to an account that is gone too")
        XCTAssertTrue(text.hasSuffix("\n"))
    }

    func testTheListIsWritten0600AndRemovedWhenTheSettingIsOff() throws {
        try writeList()
        let mode = (try fm.attributesOfItem(atPath: paths.tabTitlesFile)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(paths.tabTitlesFile, home + "/Library/Application Support/Keel/tab-titles")
        XCTAssertFalse(try TabTitleRules.sync(nil, paths: paths))
        XCTAssertFalse(fm.fileExists(atPath: paths.tabTitlesFile))
        XCTAssertFalse(try TabTitleRules.sync(nil, paths: paths), "removing a list that is not there is fine")
    }

    // MARK: - The active-account files

    func testWithTheSettingOffTheFilesAreExactlyAsBefore() {
        let account = work("/Users/y")
        XCTAssertEqual(ActiveAccountWriter.shContent(for: account, home: "/Users/y"), """
            # Written by Keel. It is rewritten every time you switch accounts, so edits here are lost.
            # It holds folder names only: no login, no token.
            export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'
            export CODEX_HOME='/Users/y/.codex-work'
            export KEEL_ACCOUNT='Work'
            export TEND_ACCOUNT='Work'

            """)
        XCTAssertEqual(ActiveAccountWriter.fishContent(for: account, home: "/Users/y"), """
            # Written by Keel. It is rewritten every time you switch accounts, so edits here are lost.
            # It holds folder names only: no login, no token.
            set -gx CLAUDE_CONFIG_DIR '/Users/y/.claude-work'
            set -gx CODEX_HOME '/Users/y/.codex-work'
            set -gx KEEL_ACCOUNT 'Work'
            set -gx TEND_ACCOUNT 'Work'

            """)
        XCTAssertEqual(ActiveAccountWriter.shContent(for: account, home: "/Users/y", tabTitlesMap: nil),
                       ActiveAccountWriter.shContent(for: account, home: "/Users/y"))
    }

    func testWithTheSettingOnTheFilesEndWithTheTitleLines() {
        let account = work("/Users/y")
        let map = "/Users/y/Library/Application Support/Keel/tab-titles"
        let off = ActiveAccountWriter.shContent(for: account, home: "/Users/y")
        let on = ActiveAccountWriter.shContent(for: account, home: "/Users/y", tabTitlesMap: map)
        XCTAssertTrue(on.hasPrefix(off), "the account's lines come first, unchanged")
        XCTAssertTrue(on.contains("\nexport CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1\n"))
        XCTAssertTrue(on.contains("'/Users/y/Library/Application Support/Keel/tab-titles'"), "the list's path is quoted")
        XCTAssertTrue(on.contains("add-zsh-hook precmd _keel_title && add-zsh-hook preexec _keel_title"))
        XCTAssertTrue(on.contains("PROMPT_COMMAND=\"_keel_title${PROMPT_COMMAND:+;$PROMPT_COMMAND}\""))
        XCTAssertTrue(on.contains("case $- in"), "the prompt function only in an interactive shell")
        XCTAssertFalse(on.contains("KEEL_ACCOUNT}"), "the account is looked up by folder, never by KEEL_ACCOUNT")
        XCTAssertTrue(on.hasSuffix("\n"))

        let fishOff = ActiveAccountWriter.fishContent(for: account, home: "/Users/y")
        let fish = ActiveAccountWriter.fishContent(for: account, home: "/Users/y", tabTitlesMap: map)
        XCTAssertTrue(fish.hasPrefix(fishOff))
        XCTAssertTrue(fish.contains("\nset -gx CLAUDE_CODE_DISABLE_TERMINAL_TITLE 1\n"))
        XCTAssertTrue(fish.contains("if status is-interactive"))
        XCTAssertTrue(fish.contains("function fish_title"))
        XCTAssertTrue(fish.contains("functions --details fish_title"), "only fish's own fish_title is replaced")
        XCTAssertFalse(fish.contains("export "))
    }

    func testTheWriterAddsTheLinesOnlyWhileTheListExists() throws {
        let writer = ActiveAccountWriter(paths: paths)
        let account = work(home)
        try writer.write(account)
        XCTAssertEqual(try String(contentsOfFile: paths.activeAccountShFile, encoding: .utf8),
                       ActiveAccountWriter.shContent(for: account, home: home))
        try writeList()
        try writer.write(account)
        XCTAssertTrue(try String(contentsOfFile: paths.activeAccountShFile, encoding: .utf8)
            .contains("export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1"))
        XCTAssertTrue(try String(contentsOfFile: paths.activeAccountFishFile, encoding: .utf8)
            .contains("set -gx CLAUDE_CODE_DISABLE_TERMINAL_TITLE 1"))
        try TabTitleRules.sync(nil, paths: paths)
        try writer.write(account)
        XCTAssertEqual(try String(contentsOfFile: paths.activeAccountShFile, encoding: .utf8),
                       ActiveAccountWriter.shContent(for: account, home: home), "off again: exactly as before")
        XCTAssertEqual(try String(contentsOfFile: paths.activeAccountFishFile, encoding: .utf8),
                       ActiveAccountWriter.fishContent(for: account, home: home))
    }

    func testTheVariableIsNeverALaunchctlVariable() {
        let names = LaunchctlEnv.commands(for: work("/Users/y"), home: "/Users/y").flatMap { $0 }
        XCTAssertFalse(names.contains(TabTitleRules.disableVariable))
    }

    // MARK: - The prompt function, run for real

    private func promptTitle(shell: String, folder: String, configDir: String?) throws -> String {
        try writeList()
        let file = base + "/active-account.sh"
        try ActiveAccountWriter.shContent(for: work(home), home: home, tabTitlesMap: paths.tabTitlesFile)
            .write(toFile: file, atomically: true, encoding: .utf8)
        let env = ["HOME": home, "PATH": "/usr/bin:/bin"]
        // The file exports Work's folder; a shell opened "as" another account sets its own afterwards.
        let setFolder = configDir.map { "CLAUDE_CONFIG_DIR='\($0)'; " } ?? "unset CLAUDE_CONFIG_DIR; "
        let args = shell.hasSuffix("zsh") ? ["-f", "-c", ". '\(file)'; \(setFolder)_keel_title"]
                                          : ["--norc", "-c", ". '\(file)'; \(setFolder)_keel_title"]
        let result = try run(shell, args, env: env, in: folder)
        XCTAssertEqual(result.status, 0)
        return result.out
    }

    func testThePromptSaysTheAccountOfThisShellsFolderAndTheBranch() throws {
        let feature = try repo("app", branch: "fix-login")
        let plain = try repo("site", branch: "main")
        try fm.createDirectory(atPath: feature + "/src", withIntermediateDirectories: true)
        var shells = ["/bin/bash"]
        if fm.isExecutableFile(atPath: "/bin/zsh") { shells.append("/bin/zsh") }
        for shell in shells {
            XCTAssertEqual(try promptTitle(shell: shell, folder: feature + "/src", configDir: home + "/.claude-work/"),
                           title("Work \u{00B7} fix-login"), shell)
            XCTAssertEqual(try promptTitle(shell: shell, folder: plain, configDir: nil),
                           title("Personal \u{00B7} site"), "\(shell): unset is ~/.claude; main shows the folder")
            XCTAssertEqual(try promptTitle(shell: shell, folder: plain, configDir: "/elsewhere"),
                           title("site"), "\(shell): a folder Keel does not know: no account")
        }
    }

    func testAnInteractiveBashAddsThePromptOnce() throws {
        try writeList()
        let file = base + "/active-account.sh"
        try ActiveAccountWriter.shContent(for: work(home), home: home, tabTitlesMap: paths.tabTitlesFile)
            .write(toFile: file, atomically: true, encoding: .utf8)
        let env = ["HOME": home, "PATH": "/usr/bin:/bin", "PROMPT_COMMAND": "mine"]
        let result = try run("/bin/bash", ["--norc", "-i", "-c", ". '\(file)'; . '\(file)'; printf '%s' \"$PROMPT_COMMAND\""],
                             env: env)
        XCTAssertEqual(result.out, "_keel_title;mine")
        let quiet = try run("/bin/bash", ["--norc", "-c", ". '\(file)'; printf '%s|%s' \"$PROMPT_COMMAND\" \"$CLAUDE_CODE_DISABLE_TERMINAL_TITLE\""],
                            env: env)
        XCTAssertEqual(quiet.out, "mine|1", "not interactive: only the variable")
    }

    // MARK: - keel-hook.sh

    private let on = ["CLAUDE_CODE_DISABLE_TERMINAL_TITLE": "1"]

    func testTheHookPrintsOneLineOfJSONWithTheAccountAndTheBranch() throws {
        try writeList()
        let feature = try repo("app", branch: "fix-login")
        let payload = #"{"session_id":"S1","cwd":"\#(feature)","hook_event_name":"UserPromptSubmit","prompt":"hi"}"#
        var env = on
        env["CLAUDE_CONFIG_DIR"] = home + "/.claude-work"
        XCTAssertEqual(titleSequence(try hook("UserPromptSubmit", payload, extra: env)), title("Work \u{00B7} fix-login"))
        // The event file is written as before.
        XCTAssertTrue(fm.fileExists(atPath: paths.eventsDir + "/S1.json"))
        // No CLAUDE_CONFIG_DIR: ~/.claude, Personal. SessionStart too.
        XCTAssertEqual(titleSequence(try hook("SessionStart", payload, extra: on)), title("Personal \u{00B7} fix-login"))
    }

    func testTheSessionNameWinsAndQuotesBackslashesAndLineBreaksAreDropped() throws {
        try writeList()
        let feature = try repo("app", branch: "fix-login")
        let payload = #"{"session_id":"S1","cwd":"\#(feature)","prompt":"say \"session_title\":\"evil\"","session_title":"Fix \"login\" \\ now\nplease\u001b[31m"}"#
        XCTAssertEqual(titleSequence(try hook("UserPromptSubmit", payload, extra: on)),
                       title("Personal \u{00B7} Fix login  now please[31m"))
    }

    func testAWorktreeShowsItsBranchAndMainShowsTheFolder() throws {
        try writeList()
        let main = try repo("orbit", branch: "main")
        let gitdir = main + "/.git/worktrees/orbit-fix"
        try fm.createDirectory(atPath: gitdir, withIntermediateDirectories: true)
        try "ref: refs/heads/feat/fix\n".write(toFile: gitdir + "/HEAD", atomically: true, encoding: .utf8)
        let worktree = base + "/orbit-fix"
        try fm.createDirectory(atPath: worktree, withIntermediateDirectories: true)
        try ("gitdir: " + gitdir + "\n").write(toFile: worktree + "/.git", atomically: true, encoding: .utf8)
        XCTAssertEqual(titleSequence(try hook("SessionStart", #"{"session_id":"S1","cwd":"\#(worktree)"}"#, extra: on)),
                       title("Personal \u{00B7} feat/fix"))
        XCTAssertEqual(titleSequence(try hook("SessionStart", #"{"session_id":"S1","cwd":"\#(main)"}"#, extra: on)),
                       title("Personal \u{00B7} orbit"))
    }

    func testTheHookPrintsNothingWithoutTheVariableTheListOrForOtherEvents() throws {
        let feature = try repo("app", branch: "fix-login")
        let payload = #"{"session_id":"S1","cwd":"\#(feature)","session_title":"Fix login"}"#
        XCTAssertEqual(try hook("UserPromptSubmit", payload, extra: on), "", "no list: the setting is off")
        try writeList()
        XCTAssertEqual(try hook("UserPromptSubmit", payload), "", "Claude Code's own title is on in this terminal")
        XCTAssertEqual(try hook("UserPromptSubmit", payload, extra: ["CLAUDE_CODE_DISABLE_TERMINAL_TITLE": "0"]), "")
        for event in ["PreToolUse", "PostToolUse", "Notification", "SessionEnd", "StopFailure"] {
            XCTAssertEqual(try hook(event, payload, extra: on), "", event)
        }
        // Stop has no session title of its own: without one it keeps the title it has.
        XCTAssertEqual(try hook("Stop", #"{"session_id":"S1","cwd":"\#(feature)"}"#, extra: on), "")
        XCTAssertEqual(titleSequence(try hook("Stop", payload, extra: on)), title("Personal \u{00B7} Fix login"))
    }

    // MARK: - Open terminal as

    func testOpenTerminalTurnsClaudeCodesTitleOffRightAfterTheFolders() {
        let account = work("/Users/y")
        let zsh = TerminalCommandRules.setupCommand(account: account, home: "/Users/y", shell: .zsh, extra: nil,
                                                    tabTitles: true)
        XCTAssertTrue(zsh.hasPrefix("export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'; export CODEX_HOME='/Users/y/.codex-work'; export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1; export KEEL_ACCOUNT='Work'; "))
        let fish = TerminalCommandRules.setupCommand(account: account, home: "/Users/y", shell: .fish, extra: nil,
                                                     tabTitles: true)
        XCTAssertTrue(fish.hasPrefix("set -gx CLAUDE_CONFIG_DIR '/Users/y/.claude-work'; set -gx CODEX_HOME '/Users/y/.codex-work'; set -gx CLAUDE_CODE_DISABLE_TERMINAL_TITLE 1; set -gx KEEL_ACCOUNT 'Work'; "))
        let off = TerminalCommandRules.setupCommand(account: account, home: "/Users/y", shell: .zsh, extra: nil)
        XCTAssertFalse(off.contains("CLAUDE_CODE_DISABLE_TERMINAL_TITLE"))
        XCTAssertEqual(off, TerminalCommandRules.setupCommand(account: account, home: "/Users/y", shell: .zsh, extra: nil,
                                                              tabTitles: false))
    }

    // MARK: - Panel names

    func testThePanelNameDropsTheAccountInFront() {
        let labels = ["Personal", "Work"]
        XCTAssertEqual(TerminalTitleRules.clean("Work \u{00B7} Fix login", cwd: "/w/app", home: "/Users/y",
                                                accountLabels: labels), "Fix login")
        XCTAssertNil(TerminalTitleRules.clean("Personal \u{00B7} app", cwd: "/w/app", home: "/Users/y",
                                              accountLabels: labels), "only the folder is left: said already")
        XCTAssertEqual(TerminalTitleRules.clean("Work \u{00B7} Fix login", cwd: "/w/app", home: "/Users/y"),
                       "Work \u{00B7} Fix login", "without the labels nothing changes")
        XCTAssertEqual(TerminalTitleRules.clean("Workshop \u{00B7} plan", cwd: "/w/app", home: "/Users/y",
                                                accountLabels: labels), "Workshop \u{00B7} plan")
    }

    // MARK: - Words

    func testTheSettingsWords() {
        XCTAssertEqual(TabTitleText.settingTitle, "Show the account in terminal tab titles")
        XCTAssertTrue(TabTitleText.settingCaption.contains("${sequence}"))
        XCTAssertTrue(TabTitleText.settingCaption.hasPrefix("Tabs read \"Personal \u{00B7} fix-login\"."))
    }
}
