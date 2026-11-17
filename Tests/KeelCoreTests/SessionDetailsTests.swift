// SessionDetailsTests.swift
// Unit tests for the session name and branch: the terminal tab titles (the AppleScript output and
// how a raw title is cleaned), the git branch read from .git/HEAD (a normal branch, a detached HEAD,
// a worktree whose .git is a file), and how the parts become the lines of a session row.
import XCTest
@testable import KeelCore

// MARK: - The script output

final class TerminalTabListTests: XCTestCase {
    func testParsesOneLinePerTab() {
        let output = "/dev/ttys003\t✳ Fix login\n/dev/ttys004\tzsh\n"
        let tabs = TerminalTitleRules.parseTabList(output)
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual(tabs["/dev/ttys003"], "✳ Fix login")
        XCTAssertEqual(tabs["/dev/ttys004"], "zsh")
    }

    func testEmptyTitleAndWindowsLineEndings() {
        let tabs = TerminalTitleRules.parseTabList("/dev/ttys001\t\r\n/dev/ttys002\tdunder\r\n")
        XCTAssertEqual(tabs["/dev/ttys001"], "")
        XCTAssertEqual(tabs["/dev/ttys002"], "dunder")
    }

    func testTabsInsideATitleStayInTheTitle() {
        let tabs = TerminalTitleRules.parseTabList("/dev/ttys005\ta\tb\n")
        XCTAssertEqual(tabs["/dev/ttys005"], "a\tb")
    }

    func testLinesThatAreNotTabsAreIgnored() {
        // No tab, a first part that is not a terminal device, and the second half of a title that held a line break.
        let tabs = TerminalTitleRules.parseTabList("garbage\n/dev/ttys006\tfirst\nsecond half\nnot a tty\tx\n\n")
        XCTAssertEqual(tabs.count, 1)
        XCTAssertEqual(tabs["/dev/ttys006"], "first")
    }

    func testTheFirstLineWinsForARepeatedDevice() {
        let tabs = TerminalTitleRules.parseTabList("/dev/ttys007\tone\n/dev/ttys007\ttwo\n")
        XCTAssertEqual(tabs["/dev/ttys007"], "one")
    }

    func testEmptyOutput() {
        XCTAssertTrue(TerminalTitleRules.parseTabList("").isEmpty)
        XCTAssertTrue(TerminalTitleRules.parseTabList("\n\n").isEmpty)
    }

    func testTheThirdColumnIsTheProfileName() {
        let output = "/dev/ttys001\tDefault (codex)\tDefault\n/dev/ttys002\t✳ Fix login\tWork\n"
        let tabs = TerminalTitleRules.parseTabs(output, withProfile: true)
        XCTAssertEqual(tabs["/dev/ttys001"], TerminalTab(title: "Default (codex)", profile: "Default"))
        XCTAssertEqual(tabs["/dev/ttys002"]?.title, "✳ Fix login")
        XCTAssertEqual(tabs["/dev/ttys002"]?.profile, "Work")
    }

    func testATitleWithATabKeepsItAndTheProfileIsTheLastColumn() {
        let tabs = TerminalTitleRules.parseTabs("/dev/ttys003\ta\tb\tWork\n", withProfile: true)
        XCTAssertEqual(tabs["/dev/ttys003"], TerminalTab(title: "a\tb", profile: "Work"))
    }

    func testWithoutAProfileColumnTheRestIsTheTitle() {
        // Terminal has no profile column; a line with one tab has no profile even when one is expected.
        XCTAssertEqual(TerminalTitleRules.parseTabs("/dev/ttys004\tzsh\n", withProfile: true)["/dev/ttys004"],
                       TerminalTab(title: "zsh", profile: nil))
        XCTAssertEqual(TerminalTitleRules.parseTabs("/dev/ttys004\ta\tb\n", withProfile: false)["/dev/ttys004"],
                       TerminalTab(title: "a\tb", profile: nil))
        // An empty profile is no profile.
        XCTAssertNil(TerminalTitleRules.parseTabs("/dev/ttys004\tx\t\n", withProfile: true)["/dev/ttys004"]?.profile)
    }

    func testTheFirstLineWinsWithProfilesToo() {
        let tabs = TerminalTitleRules.parseTabs("/dev/ttys007\tone\tP\n/dev/ttys007\ttwo\tQ\n", withProfile: true)
        XCTAssertEqual(tabs["/dev/ttys007"]?.title, "one")
    }
}

// MARK: - Cleaning a title

final class TerminalTitleCleaningTests: XCTestCase {
    private let home = "/Users/me"
    private let cwd = "/Users/me/code/dunder"

    private func clean(_ raw: String, cwd: String? = "/Users/me/code/dunder") -> String? {
        TerminalTitleRules.clean(raw, cwd: cwd, home: home)
    }

    func testSpinnerGlyphsInFrontAreDropped() {
        XCTAssertEqual(clean("✳ Fix login redirect"), "Fix login redirect")
        XCTAssertEqual(clean("✻ Fix login redirect"), "Fix login redirect")
        XCTAssertEqual(clean("✽ Fix login redirect"), "Fix login redirect")
        XCTAssertEqual(clean("✶ Fix login redirect"), "Fix login redirect")
        XCTAssertEqual(clean("· Fix login redirect"), "Fix login redirect")
        XCTAssertEqual(clean("⠋ Fix login redirect"), "Fix login redirect")
        XCTAssertEqual(clean("⠿ ⠇ Fix login redirect"), "Fix login redirect")
    }

    func testTheHomebrewCasksFileNameSaysNothing() {
        XCTAssertNil(clean("codex-aarch64-apple-darwin"))
        XCTAssertNil(clean("codex-x86_64-apple-darwin"))
    }

    func testIterm2sStockSessionNameSaysNothing() {
        // iTerm2 names a session after its profile plus the running program until something sets a title.
        XCTAssertNil(clean("Default (codex)"))
        XCTAssertNil(clean("Default (claude)"))
        XCTAssertNil(clean("Default"))
        // The same with the profile name known: any profile name.
        XCTAssertNil(TerminalTitleRules.clean("Work (codex)", cwd: cwd, home: home, profile: "Work"))
        XCTAssertNil(TerminalTitleRules.clean("work", cwd: cwd, home: home, profile: "Work"))
        // A real title is kept whatever the profile is called.
        XCTAssertEqual(TerminalTitleRules.clean("Fix login (codex)", cwd: cwd, home: home, profile: "Work"), "Fix login")
        XCTAssertEqual(clean("Default — Fix login redirect"), "Fix login redirect")
    }

    func testAVersionNumberInBracketsIsNotPartOfTheName() {
        XCTAssertEqual(clean("Fix login (2.0.14)"), "Fix login")
        XCTAssertEqual(clean("✳ Fix login (1.2)"), "Fix login")
        XCTAssertNil(clean("(2.0.14)"))
        // Anything else in brackets stays.
        XCTAssertEqual(clean("Fix login (v2)"), "Fix login (v2)")
        XCTAssertEqual(clean("Fix login (2)"), "Fix login (2)")
        XCTAssertEqual(clean("Fix login (2.0.x)"), "Fix login (2.0.x)")
        XCTAssertEqual(clean("Fix login (.)"), "Fix login (.)")
        XCTAssertTrue(TerminalTitleRules.isVersionNumber("10.20.30"))
        XCTAssertFalse(TerminalTitleRules.isVersionNumber("1..2"))
    }

    func testTheBrailleRange() {
        XCTAssertTrue(TerminalTitleRules.isSpinner(Unicode.Scalar(UInt32(0x2800))!))
        XCTAssertTrue(TerminalTitleRules.isSpinner(Unicode.Scalar(UInt32(0x28FF))!))
        XCTAssertFalse(TerminalTitleRules.isSpinner(Unicode.Scalar(UInt32(0x2900))!))
        XCTAssertFalse(TerminalTitleRules.isSpinner(Unicode.Scalar(UInt32(0x27FF))!))
    }

    func testOnlyTheFrontIsStripped() {
        XCTAssertEqual(clean("Fix · login"), "Fix · login")
        XCTAssertEqual(clean("Add ✳ support"), "Add ✳ support")
    }

    func testShellAndProgramNamesAreDropped() {
        for word in ["zsh", "-zsh", "bash", "fish", "sh", "claude", "Claude Code", "codex", "node", "python3", "npm",
                     "tmux", "login"] {
            XCTAssertNil(clean(word), word)
            XCTAssertNil(clean("✳ " + word), word)
        }
    }

    func testTheFolderIsDroppedAsNameOrPath() {
        XCTAssertNil(clean("dunder"))
        XCTAssertNil(clean("Dunder"))
        XCTAssertNil(clean("~/code/dunder"))
        XCTAssertNil(clean("~/code/dunder/"))
        XCTAssertNil(clean("/Users/me/code/dunder"))
        XCTAssertNil(clean("✳ dunder"))
        // Another folder's name is a name.
        XCTAssertEqual(clean("~/code/other"), "~/code/other")
        XCTAssertEqual(clean("api"), "api")
    }

    func testTheHomeFolderIsDropped() {
        XCTAssertNil(clean("~", cwd: "/Users/me"))
        XCTAssertNil(clean("me", cwd: "/Users/me"))
    }

    func testEmptyTitles() {
        XCTAssertNil(clean(""))
        XCTAssertNil(clean("   "))
        XCTAssertNil(clean("✳"))
        XCTAssertNil(clean("✳  ⠋ "))
        XCTAssertNil(clean("\n\t"))
    }

    func testTerminalAppsComposedTitle() {
        // Terminal.app: "<folder> — <program> — <size>".
        XCTAssertNil(clean("dunder — zsh — 80×24"))
        XCTAssertNil(clean("dunder — claude — 120x40"))
        XCTAssertEqual(clean("dunder — ✳ Fix login — 80×24"), "Fix login")
    }

    func testITermsProgramInBrackets() {
        XCTAssertEqual(clean("Fix login redirect (node)"), "Fix login redirect")
        XCTAssertNil(clean("✳ Claude Code (node)"))
        // Brackets that do not name a program stay.
        XCTAssertEqual(clean("Fix login (urgent)"), "Fix login (urgent)")
    }

    func testControlCharactersAndRunsOfSpaces() {
        XCTAssertEqual(clean("Fix\tlogin\n  redirect"), "Fix login redirect")
    }

    func testTrimmedToSixtyCharacters() {
        let long = String(repeating: "a", count: 59) + "bcdef"
        let result = clean(long)
        XCTAssertEqual(result?.count, 60)
        XCTAssertTrue(result?.hasSuffix("\u{2026}") ?? false)
        XCTAssertEqual(result, String(repeating: "a", count: 59) + "\u{2026}")
        // Exactly 60 stays as it is.
        let exact = String(repeating: "b", count: 60)
        XCTAssertEqual(clean(exact), exact)
        // 61 is cut.
        XCTAssertEqual(clean(exact + "c")?.count, 60)
        XCTAssertEqual(TerminalTitleRules.maxLength, 60)
    }

    func testWithoutAFolderOnlyProgramNamesAreDropped() {
        XCTAssertNil(clean("zsh", cwd: nil))
        XCTAssertEqual(clean("dunder", cwd: nil), "dunder")
    }

    func testSizeText() {
        XCTAssertTrue(TerminalTitleRules.isSizeText("80×24"))
        XCTAssertTrue(TerminalTitleRules.isSizeText("120x40"))
        XCTAssertFalse(TerminalTitleRules.isSizeText("x"))
        XCTAssertFalse(TerminalTitleRules.isSizeText("3x"))
        XCTAssertFalse(TerminalTitleRules.isSizeText("Fix 2x faster"))
    }
}

// MARK: - The branch

final class GitBranchRulesTests: XCTestCase {
    func testNormalBranch() {
        XCTAssertEqual(GitBranchRules.parseHead("ref: refs/heads/main\n"), "main")
        XCTAssertEqual(GitBranchRules.parseHead("ref: refs/heads/feat/login\n"), "feat/login")
        XCTAssertEqual(GitBranchRules.parseHead("ref: refs/heads/user/yash/fix-1"), "user/yash/fix-1")
        XCTAssertEqual(GitBranchRules.parseHead("ref:   refs/heads/main  \r\n"), "main")
    }

    func testDetachedHeadIsAShortId() {
        let sha = "4f2c9d1e8a7b6c5d4e3f2a1b0c9d8e7f6a5b4c3d"
        XCTAssertEqual(sha.count, 40)
        XCTAssertEqual(GitBranchRules.parseHead(sha + "\n"), "4f2c9d1")
        let sha256 = String(repeating: "ab", count: 32)
        XCTAssertEqual(GitBranchRules.parseHead(sha256), "abababa")
    }

    func testOtherHeadTextGivesNothing() {
        XCTAssertNil(GitBranchRules.parseHead(""))
        XCTAssertNil(GitBranchRules.parseHead("\n"))
        XCTAssertNil(GitBranchRules.parseHead("ref: \n"))
        XCTAssertNil(GitBranchRules.parseHead("not a head"))
        XCTAssertNil(GitBranchRules.parseHead("4f2c9d1"))                       // too short to be a commit id
        XCTAssertNil(GitBranchRules.parseHead(String(repeating: "g", count: 40)))   // not hexadecimal
    }

    func testAnUnusualRefKeepsItsName() {
        XCTAssertEqual(GitBranchRules.parseHead("ref: refs/remotes/origin/main"), "remotes/origin/main")
    }

    func testGitdirFile() {
        XCTAssertEqual(GitBranchRules.parseGitdirFile("gitdir: /repo/.git/worktrees/x\n", baseDir: "/wt/x"),
                       "/repo/.git/worktrees/x")
        XCTAssertEqual(GitBranchRules.parseGitdirFile("gitdir: ../.git/worktrees/x", baseDir: "/wt/x"),
                       "/wt/x/../.git/worktrees/x")
        XCTAssertNil(GitBranchRules.parseGitdirFile("something else", baseDir: "/wt/x"))
        XCTAssertNil(GitBranchRules.parseGitdirFile("gitdir:", baseDir: "/wt/x"))
    }
}

final class GitBranchReaderTests: XCTestCase {
    private var root = ""

    override func setUp() {
        super.setUp()
        root = NSTemporaryDirectory() + "tend-branch-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: root)
        super.tearDown()
    }

    private func write(_ text: String, to path: String) {
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    func testReadsABranchFromTheRepoFolder() {
        write("ref: refs/heads/feat/login\n", to: root + "/repo/.git/HEAD")
        XCTAssertEqual(GitBranchReader.readBranch(cwd: root + "/repo"), "feat/login")
    }

    func testWalksUpFromASubfolder() {
        write("ref: refs/heads/main\n", to: root + "/repo/.git/HEAD")
        try? FileManager.default.createDirectory(atPath: root + "/repo/packages/web/src", withIntermediateDirectories: true)
        XCTAssertEqual(GitBranchReader.readBranch(cwd: root + "/repo/packages/web/src"), "main")
    }

    func testAHeadThatIsALinkStillWorks() {
        write("ref: refs/heads/linked\n", to: root + "/real/HEAD")
        try? FileManager.default.createDirectory(atPath: root + "/repo/.git", withIntermediateDirectories: true)
        try? FileManager.default.createSymbolicLink(atPath: root + "/repo/.git/HEAD", withDestinationPath: root + "/real/HEAD")
        XCTAssertEqual(GitBranchReader.readBranch(cwd: root + "/repo"), "linked")
    }

    func testAHeadThatIsAPipeIsNeverOpened() {
        // Opening a FIFO waits for a writer; the reader must give up at once instead of hanging.
        try? FileManager.default.createDirectory(atPath: root + "/repo/.git", withIntermediateDirectories: true)
        XCTAssertEqual(mkfifo(root + "/repo/.git/HEAD", 0o600), 0)
        XCTAssertNil(GitBranchReader.readBranch(cwd: root + "/repo"))
    }

    func testDetachedHead() {
        write("4f2c9d1e8a7b6c5d4e3f2a1b0c9d8e7f6a5b4c3d\n", to: root + "/repo/.git/HEAD")
        XCTAssertEqual(GitBranchReader.readBranch(cwd: root + "/repo"), "4f2c9d1")
    }

    func testWorktreeWhoseGitIsAFileWithAnAbsolutePath() {
        write("ref: refs/heads/other\n", to: root + "/main/.git/worktrees/wt/HEAD")
        write("gitdir: \(root)/main/.git/worktrees/wt\n", to: root + "/wt/.git")
        XCTAssertEqual(GitBranchReader.readBranch(cwd: root + "/wt"), "other")
    }

    func testWorktreeWhoseGitdirIsRelative() {
        write("ref: refs/heads/rel\n", to: root + "/main/.git/worktrees/wt/HEAD")
        write("gitdir: ../main/.git/worktrees/wt\n", to: root + "/wt/.git")
        XCTAssertEqual(GitBranchReader.readBranch(cwd: root + "/wt"), "rel")
    }

    func testNoRepoMeansNoBranch() {
        try? FileManager.default.createDirectory(atPath: root + "/plain/deeper", withIntermediateDirectories: true)
        // Nothing above the temporary folder is a repo on a normal machine, but do not depend on it:
        // a relative path is refused outright.
        XCTAssertNil(GitBranchReader.readBranch(cwd: "relative/path"))
        XCTAssertNil(GitBranchReader.readBranch(cwd: ""))
    }

    func testAGitFileThatIsNotGitdirGivesNothing() {
        write("garbage\n", to: root + "/odd/.git")
        XCTAssertNil(GitBranchReader.readBranch(cwd: root + "/odd"))
    }

    func testTheDepthIsLimited() {
        write("ref: refs/heads/deep\n", to: root + "/repo/.git/HEAD")
        var path = root + "/repo"
        for i in 0..<(GitBranchReader.maxDepth + 2) { path += "/d\(i)" }
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        XCTAssertNil(GitBranchReader.readBranch(cwd: path))
        // Within the limit it is found.
        var near = root + "/repo"
        for i in 0..<5 { near += "/d\(i)" }
        XCTAssertEqual(GitBranchReader.readBranch(cwd: near), "deep")
    }

    func testTheAnswerIsKeptThirtySeconds() {
        let reader = GitBranchReader()
        let t0 = Date(timeIntervalSince1970: 3_000_000)
        write("ref: refs/heads/one\n", to: root + "/repo/.git/HEAD")
        XCTAssertEqual(reader.branch(forCwd: root + "/repo", now: t0), "one")
        // The branch changes; the old answer is still used for a while ...
        write("ref: refs/heads/two\n", to: root + "/repo/.git/HEAD")
        XCTAssertEqual(reader.branch(forCwd: root + "/repo", now: t0.addingTimeInterval(10)), "one")
        // ... and then the file is read again.
        XCTAssertEqual(reader.branch(forCwd: root + "/repo", now: t0.addingTimeInterval(31)), "two")
    }

    func testPruneForgetsFolders() {
        let reader = GitBranchReader()
        let t0 = Date(timeIntervalSince1970: 3_000_000)
        write("ref: refs/heads/one\n", to: root + "/repo/.git/HEAD")
        _ = reader.branch(forCwd: root + "/repo", now: t0)
        reader.prune(keeping: [])
        write("ref: refs/heads/two\n", to: root + "/repo/.git/HEAD")
        XCTAssertEqual(reader.branch(forCwd: root + "/repo", now: t0.addingTimeInterval(1)), "two")
    }
}

// MARK: - The lines of a row

final class SessionLabelTests: XCTestCase {
    func testTitleLine() {
        XCTAssertEqual(SessionLabelRules.titleLine(name: "Fix login", folder: "dunder"), "Fix login")
        XCTAssertEqual(SessionLabelRules.titleLine(name: nil, folder: "dunder"), "dunder")
        XCTAssertEqual(SessionLabelRules.titleLine(name: "", folder: "dunder"), "dunder")
    }

    func testSubtitleLeavesOutMissingParts() {
        XCTAssertEqual(SessionLabelRules.subtitle(["dunder", "Claude Code", "Default", "iTerm2", "feat/login", "2 h"]),
                       "dunder · Claude Code · Default · iTerm2 · feat/login · 2 h")
        XCTAssertEqual(SessionLabelRules.subtitle([nil, "Codex", nil, "Terminal", nil, "5 m"]),
                       "Codex · Terminal · 5 m")
        XCTAssertEqual(SessionLabelRules.subtitle(["", "  ", nil]), "")
    }

    func testDetailsIsEmpty() {
        XCTAssertTrue(SessionDetails().isEmpty)
        XCTAssertFalse(SessionDetails(title: "x").isEmpty)
        XCTAssertFalse(SessionDetails(branch: "main").isEmpty)
    }
}

// MARK: - The model name

final class SessionModelNameTests: XCTestCase {
    private func agent(_ kind: ProcKind, cwd: String, pid: Int32) -> AgentSession {
        AgentSession(pid: pid, startSec: 100, kind: kind, cwd: cwd, configDir: nil, rootBytes: 1, totalBytes: 1,
                     cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0, members: [])
    }

    func testClaudeSessionGetsTheModelFromItsStatusLine() {
        let status = StatusSnapshot(sessionId: "s", cwd: "/a", model: "Opus 4.1", contextPercent: 10, fiveHour: nil,
                                    weekly: nil, capturedAt: Date(), configDir: "/h/.claude", pids: [10])
        let out = SessionAssembler.assemble(agents: [agent(.claudeCode, cwd: "/a", pid: 10)], statuses: [status],
                                            events: [], defaultConfigDir: "/h/.claude", now: Date())
        XCTAssertEqual(out[0].model, "Opus 4.1")
    }

    func testNoStatusLineMeansNoModelAndCodexNeverHasOne() {
        let out = SessionAssembler.assemble(agents: [agent(.claudeCode, cwd: "/a", pid: 10),
                                                     agent(.codex, cwd: "/b", pid: 20)],
                                            statuses: [], events: [], defaultConfigDir: "/h/.claude", now: Date())
        XCTAssertNil(out[0].model)
        XCTAssertNil(out[1].model)
    }
}
