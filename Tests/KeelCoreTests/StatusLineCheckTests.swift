// StatusLineCheckTests.swift
// The rules that tell, from evidence only, that Keel's status line does not run where Claude Code runs
// (Sources/KeelCore/Sessions/StatusLineCheck.swift): silent sessions, what a settings file says, which project file
// wins, "no limits", the order of the problems and their words. One test reads real files in a temp folder.
import XCTest
@testable import KeelCore

final class StatusLineCheckTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let defaultDir = "/Users/me/.claude"

    private func session(pid: Int32 = 100, command: String = "claude", configDir: String? = nil,
                         cwd: String = "/Users/me/api") -> AgentSession {
        let root = ProcMember(pid: pid, ppid: 1, parentName: "zsh", startSec: 999_000, name: "claude",
                              shortCommand: command, footprint: 1, cpuPercent: 0, uptimeSeconds: 1000,
                              tag: .agent, isSessionRoot: true)
        return AgentSession(pid: pid, startSec: 999_000, kind: .claudeCode, cwd: cwd, configDir: configDir,
                            rootBytes: 0, totalBytes: 0, cpuPercent: 0, mcpChildren: [], helperCount: 0,
                            helperBytes: 0, members: command.isEmpty ? [] : [root])
    }

    private func event(_ name: String, ago: TimeInterval, pids: [Int32] = [100], id: String = "s1") -> SessionEvent {
        SessionEvent(name: name, sessionId: id, cwd: "/Users/me/api", message: nil,
                     time: now.addingTimeInterval(-ago), pids: pids)
    }

    private func status(id: String = "s1", pids: [Int32] = [], configDir: String = "/Users/me/.claude",
                        fiveHour: LimitWindow? = nil, cost: Double? = nil, durationMs: Double? = nil) -> StatusSnapshot {
        StatusSnapshot(sessionId: id, cwd: nil, model: nil, contextPercent: nil, fiveHour: fiveHour, weekly: nil,
                       capturedAt: now.addingTimeInterval(-10), configDir: configDir, pids: pids, costUSD: cost,
                       durationMs: durationMs)
    }

    private func silent(_ sessions: [AgentSession], _ events: [SessionEvent], _ statuses: [StatusSnapshot] = [],
                        clocks: [String: Date] = [:]) -> (silent: [SilentStatusLineSession], clocks: [String: Date]) {
        StatusLineCheck.silentSessions(sessions: sessions, events: events, statuses: statuses,
                                       defaultConfigDir: defaultDir, clocks: clocks, now: now)
    }

    // MARK: - Headless

    func testPrintAndSdkRunsNeverShowAStatusLine() {
        XCTAssertTrue(StatusLineCheck.isHeadless(commandLine: "claude -p \u{2022}\u{2022}\u{2022}"))
        XCTAssertTrue(StatusLineCheck.isHeadless(commandLine: "claude --print"))
        XCTAssertTrue(StatusLineCheck.isHeadless(commandLine: "claude --output-format stream-json --verbose"))
        XCTAssertTrue(StatusLineCheck.isHeadless(commandLine: "node cli.js --input-format=stream-json"))
        XCTAssertFalse(StatusLineCheck.isHeadless(commandLine: "claude"))
        XCTAssertFalse(StatusLineCheck.isHeadless(commandLine: "claude --resume"))
        XCTAssertFalse(StatusLineCheck.isHeadless(commandLine: "/opt/homebrew/bin/claude-print"))
    }

    // MARK: - Silent sessions

    func testAReplyTwoMinutesAgoWithNoStatusFileIsSilent() {
        let found = silent([session()], [event("Stop", ago: 180)])
        XCTAssertEqual(found.silent.map { $0.folderName }, ["api"])
        XCTAssertEqual(found.silent.first?.profileKey, defaultDir)
        XCTAssertEqual(found.silent.first?.cwd, "/Users/me/api")
    }

    func testAStatusFileForTheSessionIdOrTheProcessClearsIt() {
        XCTAssertTrue(silent([session()], [event("Stop", ago: 180)], [status(id: "s1")]).silent.isEmpty)
        XCTAssertTrue(silent([session()], [event("Stop", ago: 180)], [status(id: "other", pids: [100])]).silent.isEmpty)
        let cleared = silent([session()], [event("Stop", ago: 180)], [status(id: "s1")],
                             clocks: [session().sessionKey: now.addingTimeInterval(-600)])
        XCTAssertTrue(cleared.clocks.isEmpty)
    }

    func testARecentReplyWaitsButIsRemembered() {
        let first = silent([session()], [event("PostToolUse", ago: 30)])
        XCTAssertTrue(first.silent.isEmpty)
        XCTAssertEqual(first.clocks[session().sessionKey], now.addingTimeInterval(-30))
        // The next turn started (only the newest event is on disk): the remembered reply still counts.
        let later = silent([session()], [event("UserPromptSubmit", ago: 5)],
                           clocks: [session().sessionKey: now.addingTimeInterval(-200)])
        XCTAssertEqual(later.silent.count, 1)
    }

    func testNoEvidenceMeansNoVerdict() {
        // A prompt alone, no reply yet.
        XCTAssertTrue(silent([session()], [event("UserPromptSubmit", ago: 600)]).silent.isEmpty)
        // A headless run, an unknown command line, events without pids (old scripts), another process's event.
        XCTAssertTrue(silent([session(command: "claude -p x")], [event("Stop", ago: 600)]).silent.isEmpty)
        XCTAssertTrue(silent([session(command: "")], [event("Stop", ago: 600)]).silent.isEmpty)
        XCTAssertTrue(silent([session()], [event("Stop", ago: 600, pids: [])]).silent.isEmpty)
        XCTAssertTrue(silent([session()], [event("Stop", ago: 600, pids: [555])]).silent.isEmpty)
        // An event older than the process belongs to an earlier one.
        XCTAssertTrue(silent([session()], [event("Stop", ago: 2000)]).silent.isEmpty)
        // A clock of a session that is gone is dropped.
        XCTAssertTrue(silent([], [], clocks: ["gone": now]).clocks.isEmpty)
    }

    func testTheSessionsFolderGivesTheKey() {
        let found = silent([session(configDir: "/Users/me//.claude-work/")], [event("Stop", ago: 180)])
        XCTAssertEqual(found.silent.first?.profileKey, "/Users/me/.claude-work")
    }

    // MARK: - Settings files

    func testWhatASettingsFileSays() {
        XCTAssertEqual(StatusLineCheck.setting(in: [:]), .unset)
        XCTAssertEqual(StatusLineCheck.setting(in: ["statusLine": ["type": "command"]]), .unset)
        XCTAssertEqual(StatusLineCheck.setting(in: ["statusLine": NSNull()]), .unset)
        let keel = "\"/Users/me/Library/Application Support/Keel/bin/keel-statusline.sh\""
        XCTAssertEqual(StatusLineCheck.setting(in: ["statusLine": ["type": "command", "command": keel]]), .keel)
        XCTAssertEqual(StatusLineCheck.setting(in: ["statusLine": ["type": "command", "command": "npx ccstatusline"]]), .other)
        XCTAssertEqual(StatusLineCheck.setting(inJSON: Data("{\"statusLine\":{\"command\":\"x.sh\"}}".utf8)), .other)
        XCTAssertEqual(StatusLineCheck.setting(inJSON: Data("  ".utf8)), .unset)
        XCTAssertNil(StatusLineCheck.setting(inJSON: Data("{ not json".utf8)))
        XCTAssertNil(StatusLineCheck.setting(inJSON: Data("[1]".utf8)))
    }

    func testAFolderThatLostKeelsStatusLineButKeptItsHooks() {
        let hooks: [String: Any] = ["Stop": [["hooks": [["type": "command",
            "command": "\"/Users/me/Library/Application Support/Keel/bin/keel-hook.sh\" Stop"]]]]]
        XCTAssertEqual(StatusLineCheck.lostFromSettings(["hooks": hooks]), .lostFromSettings(replaced: false))
        XCTAssertEqual(StatusLineCheck.lostFromSettings(["hooks": hooks, "statusLine": ["command": "bunx ccstatusline"]]),
                       .lostFromSettings(replaced: true))
        // Never turned on here: no Keel hook.
        XCTAssertNil(StatusLineCheck.lostFromSettings(["statusLine": ["command": "bunx ccstatusline"]]))
        let keel = "\"/Users/me/Library/Application Support/Keel/bin/keel-statusline.sh\""
        XCTAssertNil(StatusLineCheck.lostFromSettings(["hooks": hooks, "statusLine": ["command": keel]]))
    }

    func testProjectFilesInPrecedenceOrder() {
        let inRepo = StatusLineCheck.projectFiles(cwd: "/Users/me/api/web", repoRoot: "/Users/me/api", home: "/Users/me")
        XCTAssertEqual(inRepo.map { $0.path }, ["/Users/me/api/.claude/settings.local.json",
                                               "/Users/me/api/web/.claude/settings.local.json",
                                               "/Users/me/api/web/.claude/settings.json"])
        let atRoot = StatusLineCheck.projectFiles(cwd: "/Users/me/api", repoRoot: "/Users/me/api", home: "/Users/me")
        XCTAssertEqual(atRoot.map { $0.path }, ["/Users/me/api/.claude/settings.local.json",
                                               "/Users/me/api/.claude/settings.json"])
        // A repository at the home folder keeps the local file in the start folder.
        let homeRepo = StatusLineCheck.projectFiles(cwd: "/Users/me/api", repoRoot: "/Users/me", home: "/Users/me")
        XCTAssertEqual(homeRepo.count, 2)
    }

    func testTheHighestFileThatSetsAStatusLineWins() {
        let files = StatusLineCheck.projectFiles(cwd: "/w/api", repoRoot: nil, home: "/Users/me")
        let local = "/w/api/.claude/settings.local.json"
        func winner(_ map: [String: StatusLineSetting]) -> String? {
            StatusLineCheck.projectOverride(files) { map[$0.path] }?.path
        }
        XCTAssertEqual(winner(["/w/api/.claude/settings.json": .other]), "/w/api/.claude/settings.json")
        XCTAssertNil(winner([local: .keel, "/w/api/.claude/settings.json": .other]))
        XCTAssertEqual(winner([local: .other, "/w/api/.claude/settings.json": .keel]), local)
        XCTAssertNil(winner([local: .unset]))
        XCTAssertNil(winner([:]))
    }

    func testProjectOverrideReadsRealFiles() throws {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("keel-sl-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let root = GitFixture.realPath(base.path) + "/api"
        let cwd = root + "/web"
        try fm.createDirectory(atPath: root + "/.git", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: cwd + "/.claude", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: root + "/.claude", withIntermediateDirectories: true)
        XCTAssertNil(StatusLineFiles.projectOverride(cwd: cwd, home: "/nowhere"))
        try Data("{\"statusLine\":{\"type\":\"command\",\"command\":\"~/.claude/mine.sh\"},\"env\":{}}".utf8)
            .write(to: URL(fileURLWithPath: cwd + "/.claude/settings.json"))
        XCTAssertEqual(StatusLineFiles.projectOverride(cwd: cwd, home: "/nowhere")?.path, cwd + "/.claude/settings.json")
        try Data("{\"statusLine\":{\"command\":\"other.sh\"}}".utf8)
            .write(to: URL(fileURLWithPath: root + "/.claude/settings.local.json"))
        let winner = StatusLineFiles.projectOverride(cwd: cwd, home: "/nowhere")
        XCTAssertEqual(winner?.path, root + "/.claude/settings.local.json")
        XCTAssertEqual(winner?.folderName, "api")
    }

    // MARK: - No limits

    func testNoLimitsOnlyAfterARealReplyAndNeverAfterLimitsWereSeen() {
        let key = defaultDir
        let replied = status(cost: 0.4, durationMs: 300_000)
        XCTAssertTrue(StatusLineCheck.sendsNoLimits(statuses: [replied], profileKey: key, defaultConfigDir: defaultDir,
                                                    everHadLimits: false))
        XCTAssertFalse(StatusLineCheck.sendsNoLimits(statuses: [replied], profileKey: key, defaultConfigDir: defaultDir,
                                                     everHadLimits: true))
        XCTAssertFalse(StatusLineCheck.sendsNoLimits(statuses: [status(cost: 0, durationMs: 300_000)], profileKey: key,
                                                     defaultConfigDir: defaultDir, everHadLimits: false))
        XCTAssertFalse(StatusLineCheck.sendsNoLimits(statuses: [status(cost: 0.4, durationMs: 30_000)], profileKey: key,
                                                     defaultConfigDir: defaultDir, everHadLimits: false))
        let withLimits = status(id: "s2", fiveHour: LimitWindow(usedPercent: 10, resetsAt: nil))
        XCTAssertFalse(StatusLineCheck.sendsNoLimits(statuses: [replied, withLimits], profileKey: key,
                                                     defaultConfigDir: defaultDir, everHadLimits: false))
        // Another folder's status files do not count.
        XCTAssertFalse(StatusLineCheck.sendsNoLimits(statuses: [replied], profileKey: "/Users/me/.claude-work",
                                                     defaultConfigDir: defaultDir, everHadLimits: false))
    }

    // MARK: - One problem per folder

    func testTheMostSpecificProblemWins() {
        let quiet = SilentStatusLineSession(sessionKey: "k", profileKey: defaultDir, cwd: "/w/api", folderName: "api")
        let overriding = ProjectSettingsFile(folder: "/w/api", file: ".claude/settings.json")
        func problem(connected: Bool = true, lost: StatusLineProblem? = nil, silent: [SilentStatusLineSession] = [],
                     scriptReady: Bool = true, file: ProjectSettingsFile? = nil,
                     noLimits: Bool = false) -> StatusLineProblem? {
            StatusLineCheck.problem(connected: connected, lost: lost, silent: silent, scriptReady: scriptReady,
                                    projectFile: { _ in file }, sendsNoLimits: noLimits)
        }
        XCTAssertEqual(problem(connected: false, lost: .lostFromSettings(replaced: true)), .lostFromSettings(replaced: true))
        XCTAssertNil(problem(connected: false, silent: [quiet]))
        XCTAssertEqual(problem(silent: [quiet], scriptReady: false, file: overriding), .scriptMissing)
        XCTAssertEqual(problem(silent: [quiet], file: overriding), .projectOverride(folder: "api", file: ".claude/settings.json"))
        XCTAssertEqual(problem(silent: [quiet]), .notRunning(folder: "api"))
        XCTAssertEqual(problem(noLimits: true), .noLimits)
        XCTAssertNil(problem())
    }

    func testTheWords() {
        XCTAssertEqual(StatusLineText.hint(.projectOverride(folder: "api", file: ".claude/settings.json")),
                       "Keel's status line isn't running in api. Its .claude/settings.json sets its own status line, which replaces Keel's, so limits can't be read.")
        XCTAssertEqual(StatusLineText.hint(.notRunning(folder: "api")),
                       "Keel's status line isn't running in api, so limits can't be read.")
        XCTAssertTrue(StatusLineText.fix(.projectOverride(folder: "api", file: ".claude/settings.local.json"))
            .hasPrefix("Remove \"statusLine\" from api/.claude/settings.local.json"))
        XCTAssertTrue(StatusLineText.fix(.projectOverride(folder: "api", file: ".claude/settings.json"))
            .contains("api/.claude/settings.local.json"))
        XCTAssertTrue(StatusLineProblem.lostFromSettings(replaced: false).keelCanFix)
        XCTAssertTrue(StatusLineProblem.scriptMissing.keelCanFix)
        XCTAssertFalse(StatusLineProblem.projectOverride(folder: "a", file: "b").keelCanFix)
        XCTAssertFalse(StatusLineProblem.noLimits.keelCanFix)
        // The plan sign-in happens in a terminal Keel opens for the account, never "/login" in any terminal.
        let planFix = StatusLineText.fix(.noLimits)
        XCTAssertFalse(planFix.contains("/login"), planFix)
        XCTAssertTrue(planFix.contains("Open terminal"), planFix)
        // House style: no "simply" / "just", and Keel, not "we".
        let all: [StatusLineProblem] = [.lostFromSettings(replaced: true), .lostFromSettings(replaced: false), .scriptMissing,
                                        .projectOverride(folder: "api", file: ".claude/settings.json"),
                                        .notRunning(folder: "api"), .noLimits]
        for problem in all {
            for text in [StatusLineText.hint(problem), StatusLineText.fix(problem)] {
                let lower = text.lowercased()
                XCTAssertFalse(lower.contains("simply") || lower.contains("just ") || lower.contains(" we "), text)
            }
        }
    }
}
