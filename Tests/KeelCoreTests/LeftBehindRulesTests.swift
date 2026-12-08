// LeftBehindRulesTests.swift
// Editor chats left behind (Sources/KeelCore/Leftovers/LeftBehindRules.swift and LeftBehindText.swift): which
// sessions an editor left running (certain when the editor let go of them, likely when they did nothing for hours and
// a newer chat of the same folder exists), which never are (terminal sessions, agent apps, Working, Needs you, held,
// with a running subagent, the newest chat of a folder), the grouping by editor and the words.
import XCTest
@testable import KeelCore

private let mb: UInt64 = 1_048_576
private let minute: TimeInterval = 60
private let hour: TimeInterval = 3_600
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func editor(_ name: String = "Cursor", fromExtension: Bool = true) -> SessionHost {
    SessionHost(name: name, bundleIds: ["id.\(name)"], kind: .editor, surface: .chatPanel, isKnown: true,
                fromExtension: fromExtension)
}

/// One session. `ppid` 1 means the app let go of it. `ageHours`: how long ago it started.
private func chat(_ pid: Int32, host: SessionHost? = editor(), ppid: Int32 = 50, tty: Bool = false,
                  cwd: String = "/Users/me/dunder", status: SessionStatus = .idle, ageHours: Double = 13,
                  megabytes: UInt64 = 200, leftoverMegabytes: UInt64 = 0, kind: ProcKind = .claudeCode,
                  hidden: [StopTarget] = []) -> AgentSession {
    let start = UInt64(t0.timeIntervalSince1970 - ageHours * hour)
    let root = ProcMember(pid: pid, ppid: ppid, parentName: "Code Helper", startSec: start, name: "claude",
                          shortCommand: "claude", footprint: megabytes * mb, cpuPercent: 0, uptimeSeconds: 0,
                          tag: .agent, isSessionRoot: true)
    var s = AgentSession(pid: pid, startSec: start, kind: kind, cwd: cwd, configDir: nil, rootBytes: megabytes * mb,
                         totalBytes: megabytes * mb, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0,
                         status: status, members: [root], host: host?.name, leftoverBytes: leftoverMegabytes * mb,
                         hiddenTargets: hidden)
    s.hostInfo = host
    s.rootPpid = ppid
    s.rootHasTTY = tty
    s.sdkDriven = !tty
    return s
}

final class LeftBehindRulesTests: XCTestCase {

    /// Runs the rules. `quiet` and `events` are keyed by pid; a missing quiet time means "not idle".
    private func judge(_ sessions: [AgentSession], quiet: [Int32: TimeInterval], events: [Int32: Date] = [:],
                       held: Set<String> = [], subagents: Set<String> = []) -> [LeftBehindSession] {
        LeftBehindRules.judge(sessions: sessions, quietSeconds: { quiet[$0.pid] }, lastEventAt: { events[$0.pid] },
                              now: t0, held: held, withSubagents: subagents)
    }

    // MARK: - Certain: the editor let go of it

    func testOwnerGoneQuietFifteenMinutesIsCertain() {
        let s = chat(10, ppid: 1, ageHours: 1)
        let found = judge([s], quiet: [10: 15 * minute])
        XCTAssertEqual(found.map { $0.pid }, [10])
        XCTAssertEqual(found.first?.certainty, .ownerGone)
        XCTAssertEqual(found.first?.host, "Cursor")
        XCTAssertEqual(found.first?.key, s.sessionKey)
        XCTAssertEqual(found.first?.quietSeconds, 900)
    }

    func testOwnerGoneButQuietFiveMinutesIsNotYet() {
        XCTAssertTrue(judge([chat(10, ppid: 1)], quiet: [10: 5 * minute]).isEmpty)
        XCTAssertTrue(judge([chat(10, ppid: 1)], quiet: [:]).isEmpty)   // no quiet clock yet
    }

    func testOwnerGoneIsCertainEvenWhenItIsTheOnlyChatOfItsFolder() {
        // The newest-of-its-folder rule protects an open tab; a chat the editor let go of has no tab.
        XCTAssertEqual(judge([chat(10, ppid: 1)], quiet: [10: 12 * hour]).map { $0.certainty }, [.ownerGone])
    }

    // MARK: - Never

    func testTerminalSessionQuietTwelveHoursIsNever() {
        let iterm = SessionHost(name: "iTerm2", kind: .terminal, surface: .terminal, isKnown: true)
        let inTerminal = chat(10, host: iterm, ppid: 1, tty: true)
        // An editor's own terminal is a terminal too.
        let cursorTerminal = SessionHost(name: "Cursor", kind: .editor, surface: .terminal, isKnown: true)
        let inEditorTerminal = chat(11, host: cursorTerminal, tty: true)
        // No host at all.
        let unknown = chat(12, host: nil, ppid: 1)
        let quiet: [Int32: TimeInterval] = [10: 12 * hour, 11: 12 * hour, 12: 12 * hour]
        XCTAssertTrue(judge([inTerminal, inEditorTerminal, unknown], quiet: quiet).isEmpty)
    }

    func testAHeadlessRunFromAnEditorTerminalIsNever() {
        // `claude -p` started in Cursor's own terminal, whose terminal closed: no tty, parent launchd, the environment
        // names Cursor, but no SDK flags and no extension folder. A terminal session, not a chat.
        var run = chat(10, host: editor(fromExtension: false), ppid: 1)
        run.sdkDriven = false
        XCTAssertTrue(judge([run], quiet: [10: 12 * hour]).isEmpty)
        // The same with the SDK flags is the chat panel's.
        run.sdkDriven = true
        XCTAssertEqual(judge([run], quiet: [10: 12 * hour]).map { $0.pid }, [10])
    }

    func testNeedsYouAndWorkingAreNever() {
        let waiting = chat(10, ppid: 1, status: .needsYou("Allow Bash?"))
        let working = chat(11, ppid: 1, status: .working)
        XCTAssertTrue(judge([waiting, working], quiet: [10: 12 * hour, 11: 12 * hour]).isEmpty)
    }

    func testHeldIsNever() {
        let s = chat(10, ppid: 1)
        XCTAssertTrue(judge([s], quiet: [10: 12 * hour], held: [s.sessionKey]).isEmpty)
    }

    func testASessionWithARunningSubagentIsNever() {
        let s = chat(10, ppid: 1)
        XCTAssertTrue(judge([s], quiet: [10: 12 * hour], subagents: [s.sessionKey]).isEmpty)
    }

    func testAgentAppIsNever() {
        // Superconductor (super.engineering) is not in the host table: an app found by its .app folder.
        let superconductor = SessionHost(name: "Superconductor", kind: .otherApp, surface: .chatPanel, isKnown: false)
        let claudeApp = SessionHost(name: "Claude", kind: .agentApp, surface: .chatPanel, isKnown: true)
        let sessions = [chat(10, host: superconductor), chat(11, host: superconductor),
                        chat(12, host: claudeApp), chat(13, host: claudeApp),
                        chat(14, host: superconductor, ppid: 1)]
        var quiet: [Int32: TimeInterval] = [:]
        for pid in Int32(10)...Int32(14) { quiet[pid] = 12 * hour }
        var events: [Int32: Date] = [:]
        for pid in Int32(10)...Int32(14) { events[pid] = t0.addingTimeInterval(-12 * hour) }
        XCTAssertTrue(judge(sessions, quiet: quiet, events: events).isEmpty)
    }

    func testAnEditorExtensionProgramCountsWhateverTheAppKind() {
        // The program sits in ~/.cursor/extensions/ but the chain named an app Keel does not know.
        let other = SessionHost(name: "Cursor", kind: .otherApp, surface: .chatPanel, isKnown: false, fromExtension: true)
        XCTAssertEqual(judge([chat(10, host: other, ppid: 1)], quiet: [10: hour]).count, 1)
    }

    // MARK: - Likely: still held by the editor

    func testThreeInOneFolderTwoListedNewestKept() {
        let sessions = [chat(10), chat(11), chat(12)]
        let quiet: [Int32: TimeInterval] = [10: 12 * hour, 11: 11 * hour, 12: 3 * hour]
        let events: [Int32: Date] = [10: t0.addingTimeInterval(-12 * hour), 11: t0.addingTimeInterval(-11 * hour),
                                     12: t0.addingTimeInterval(-3 * hour)]
        let found = judge(sessions, quiet: quiet, events: events)
        XCTAssertEqual(found.map { $0.pid }, [10, 11])
        XCTAssertEqual(Set(found.map { $0.certainty }), [.likely])
    }

    func testTheNewestIsDecidedByActivityNotByStartTime() {
        // 12 started last but has been quiet longest; 10 was used most recently, so 10 is the open tab.
        let sessions = [chat(10, ageHours: 20), chat(11, ageHours: 15), chat(12, ageHours: 13)]
        let quiet: [Int32: TimeInterval] = [10: 3 * hour, 11: 10 * hour, 12: 12 * hour]
        let events: [Int32: Date] = [10: t0.addingTimeInterval(-3 * hour), 11: t0.addingTimeInterval(-10 * hour),
                                     12: t0.addingTimeInterval(-12 * hour)]
        XCTAssertEqual(judge(sessions, quiet: quiet, events: events).map { $0.pid }, [11, 12])
    }

    func testAWorkingChatOfTheFolderIsTheOneKept() {
        // The working one is the open tab; the old idle one of the same folder may go.
        let sessions = [chat(10), chat(11, status: .working)]
        let found = judge(sessions, quiet: [10: 12 * hour], events: [10: t0.addingTimeInterval(-12 * hour)])
        XCTAssertEqual(found.map { $0.pid }, [10])
    }

    func testTheOnlyChatOfAFolderIsKept() {
        XCTAssertTrue(judge([chat(10)], quiet: [10: 12 * hour], events: [10: t0.addingTimeInterval(-12 * hour)]).isEmpty)
        // Folders and editors are apart: one chat each is kept.
        let two = [chat(10, cwd: "/a"), chat(11, cwd: "/b"), chat(12, host: editor("VS Code"), cwd: "/a")]
        let quiet: [Int32: TimeInterval] = [10: 12 * hour, 11: 12 * hour, 12: 12 * hour]
        XCTAssertTrue(judge(two, quiet: quiet).isEmpty)
    }

    func testLikelyNeedsTwoHoursOfQuietAgeAndNoRecentEvent() {
        let old = t0.addingTimeInterval(-12 * hour)
        // Quiet only 1 h 50 min.
        XCTAssertEqual(judge([chat(10), chat(11)], quiet: [10: 110 * minute, 11: 1 * minute],
                             events: [10: old, 11: t0]).count, 0)
        // A hook event 1 hour ago.
        XCTAssertEqual(judge([chat(10), chat(11)], quiet: [10: 3 * hour, 11: 1 * minute],
                             events: [10: t0.addingTimeInterval(-hour), 11: t0]).count, 0)
        // Started 1 hour ago.
        XCTAssertEqual(judge([chat(10, ageHours: 1.5), chat(11)], quiet: [10: 3 * hour, 11: 1 * minute],
                             events: [10: old, 11: t0]).count, 0)
        // All three hold.
        XCTAssertEqual(judge([chat(10), chat(11)], quiet: [10: 3 * hour, 11: 1 * minute],
                             events: [10: old, 11: t0]).map { $0.pid }, [10])
    }

    func testWithoutAnyHookEventItNeedsSixHoursOfQuiet() {
        // The folder is not connected (or Keel never saw an event): the careful 6 hours.
        XCTAssertTrue(judge([chat(10), chat(11)], quiet: [10: 5 * hour, 11: 1 * minute]).isEmpty)
        XCTAssertEqual(judge([chat(10), chat(11)], quiet: [10: 7 * hour, 11: 1 * minute]).map { $0.pid }, [10])
    }

    // MARK: - What is reported

    func testBytesLeaveOutLeftoversAndTargetsReachTheWholeTree() {
        let extra = StopTarget(pid: 99, startSec: 5, name: "node", footprint: 10 * mb, detail: "Helper")
        let s = chat(10, ppid: 1, megabytes: 500, leftoverMegabytes: 100, hidden: [extra])
        let found = judge([s], quiet: [10: hour])
        XCTAssertEqual(found.first?.bytes, 400 * mb)
        XCTAssertEqual(found.first?.targets.map { $0.pid }, [10, 99])
    }

    func testGroupingByHostWithByteSums() {
        let sessions = [chat(10, ppid: 1, megabytes: 300), chat(11, ppid: 1, megabytes: 200),
                        chat(12, host: editor("VS Code"), ppid: 1, megabytes: 100)]
        let found = judge(sessions, quiet: [10: 2 * hour, 11: hour, 12: hour])
        let groups = LeftBehindRules.groups(found)
        XCTAssertEqual(groups.map { $0.host }, ["Cursor", "VS Code"])
        XCTAssertEqual(groups.map { $0.id }, ["editor:Cursor", "editor:VS Code"])
        XCTAssertEqual(groups.map { $0.bytes }, [500 * mb, 100 * mb])
        XCTAssertEqual(groups.map { $0.count }, [2, 1])
        XCTAssertEqual(groups.first?.shortestQuietSeconds, 3_600)
        XCTAssertEqual(groups.first?.hasLikely, false)
    }

    // MARK: - The newest hook event of each session

    func testLastEventTimesMatchByTreeOrConversation() {
        var a = chat(10, ageHours: 5)
        a.conversationId = "conv-a"
        let b = chat(11, ageHours: 5)
        let started = Date(timeIntervalSince1970: TimeInterval(a.startSec))
        let events = [
            SessionEvent(name: "Stop", sessionId: "x", cwd: nil, message: nil, time: t0.addingTimeInterval(-hour),
                         pids: [10]),
            // An older one of the same process: the newest wins.
            SessionEvent(name: "Stop", sessionId: "x", cwd: nil, message: nil, time: t0.addingTimeInterval(-2 * hour),
                         pids: [10]),
            // By conversation id (no pids).
            SessionEvent(name: "Stop", sessionId: "conv-a", cwd: nil, message: nil, time: t0.addingTimeInterval(-30),
                         pids: []),
            // Before the process started: an earlier process of the folder.
            SessionEvent(name: "Stop", sessionId: "y", cwd: nil, message: nil, time: started.addingTimeInterval(-60),
                         pids: [11]),
            // No pids and no known conversation: not matched.
            SessionEvent(name: "Stop", sessionId: "z", cwd: "/Users/me/dunder", message: nil, time: t0, pids: [])
        ]
        let times = LeftBehindRules.lastEventTimes(sessions: [a, b], events: events)
        XCTAssertEqual(times[a.sessionKey], t0.addingTimeInterval(-30))
        XCTAssertNil(times[b.sessionKey])
    }
}

final class LeftBehindTextTests: XCTestCase {

    private func left(_ pid: Int32, certainty: LeftBehindCertainty, quiet: TimeInterval = 12 * hour,
                      bytes: UInt64 = 200 * mb, host: String = "Cursor", folder: String = "dunder") -> LeftBehindSession {
        LeftBehindSession(key: "\(pid):1", pid: pid, startSec: UInt64(pid), kind: .claudeCode, host: host,
                          cwd: "/Users/me/" + folder, folderName: folder, certainty: certainty,
                          quietSeconds: Int(quiet), bytes: bytes, targets: [])
    }

    /// `count` chats that use `gigabytes` together (the first one holds it all).
    private func many(_ count: Int, gigabytes: Double, certainty: LeftBehindCertainty,
                      quiet: TimeInterval = 12 * hour) -> [LeftBehindSession] {
        (0..<count).map { i in
            left(Int32(100 + i), certainty: certainty, quiet: quiet,
                 bytes: i == 0 ? UInt64(gigabytes * 1_073_741_824) : 0)
        }
    }

    func testGroupWords() {
        let group = LeftBehindGroup(host: "Cursor", sessions: many(49, gigabytes: 9.8, certainty: .likely))
        XCTAssertEqual(LeftBehindText.groupTitle(host: "Cursor"), "Left behind by Cursor")
        XCTAssertEqual(LeftBehindText.groupSubtitle(group), "49 Claude Code chats \u{00B7} quiet 12 h")
        XCTAssertEqual(LeftBehindText.nowLine(group), "49 chats left behind by Cursor \u{00B7} 9.8 GB")
        XCTAssertEqual(LeftBehindText.worthALookTitle([group]), "9.8 GB \u{00B7} 49 chats left behind by Cursor")
        XCTAssertEqual(LeftBehindText.groupStopHelp(group), "Stop 49 chats \u{00B7} 9.8 GB")
        XCTAssertNil(LeftBehindText.worthALookTitle([]))
        let one = LeftBehindGroup(host: "Cursor", sessions: [left(1, certainty: .ownerGone, quiet: 15 * minute)])
        XCTAssertEqual(LeftBehindText.groupSubtitle(one), "1 Claude Code chat \u{00B7} quiet 15 min")
    }

    func testWorthALookNamesTwoEditorsOrYourEditors() {
        let cursor = LeftBehindGroup(host: "Cursor", sessions: [left(1, certainty: .ownerGone, bytes: 0)])
        let code = LeftBehindGroup(host: "VS Code", sessions: [left(2, certainty: .ownerGone, bytes: 0, host: "VS Code")])
        let wind = LeftBehindGroup(host: "Windsurf", sessions: [left(3, certainty: .ownerGone, bytes: 0, host: "Windsurf")])
        XCTAssertEqual(LeftBehindText.worthALookTitle([cursor, code]),
                       "0 KB \u{00B7} 2 chats left behind by Cursor and VS Code")
        XCTAssertEqual(LeftBehindText.worthALookTitle([cursor, code, wind]),
                       "0 KB \u{00B7} 3 chats left behind by your editors")
    }

    func testRowLines() {
        XCTAssertEqual(LeftBehindText.rowLine(left(1, certainty: .ownerGone)),
                       "Cursor reloaded or closed its window \u{00B7} quiet 12 h")
        XCTAssertEqual(LeftBehindText.rowLine(left(1, certainty: .likely)),
                       "No activity for 12 h \u{00B7} may still be open in a tab")
        XCTAssertEqual(LeftBehindText.tag(.ownerGone), "Left behind")
        XCTAssertEqual(LeftBehindText.tag(.likely), "Quiet")
        XCTAssertEqual(LeftBehindText.detailLine(left(1, certainty: .likely)), "200 MB \u{00B7} dunder \u{00B7} quiet 12 h")
        XCTAssertEqual(LeftBehindText.span(30), "1 min")
        XCTAssertEqual(LeftBehindText.span(3 * 86_400), "3 d")
    }

    func testConfirmCardWords() {
        let certain = many(12, gigabytes: 2.4, certainty: .ownerGone)
        XCTAssertEqual(LeftBehindText.confirmTitle(certain, host: "Cursor"),
                       "Stop 12 Claude Code chats left behind by Cursor?")
        XCTAssertEqual(LeftBehindText.confirmBody(certain, host: "Cursor"),
                       "They use 2.4 GB. Cursor reloaded or closed the window that started them, so nothing can reach "
                       + "them now. Their conversations stay saved.")
        let likely = many(49, gigabytes: 9.8, certainty: .likely)
        XCTAssertEqual(LeftBehindText.confirmBody(likely, host: "Cursor"),
                       "They use 9.8 GB and have done nothing for at least 2 hours. If one is still open in a Cursor "
                       + "tab, that tab stops answering: reopen the conversation from its history, or with /resume.")
        XCTAssertEqual(LeftBehindText.confirmLabel(count: 49), "Stop 49 chats")
        XCTAssertEqual(LeftBehindText.confirmLabel(count: 1), "Stop 1 chat")
    }

    func testConfirmBodyStaysTrueForAShortQuietAndForOneChat() {
        // A chat the editor let go of 15 minutes ago, next to a likely one: never "at least 2 hours".
        let mixed = [left(1, certainty: .ownerGone, quiet: 15 * minute), left(2, certainty: .likely)]
        XCTAssertTrue(LeftBehindText.confirmBody(mixed, host: "Cursor").contains("for at least 15 minutes."))
        XCTAssertEqual(LeftBehindText.confirmTitle([left(1, certainty: .ownerGone)], host: "Cursor"),
                       "Stop 1 Claude Code chat left behind by Cursor?")
        XCTAssertEqual(LeftBehindText.confirmBody([left(1, certainty: .ownerGone)], host: "Cursor"),
                       "It uses 200 MB. Cursor reloaded or closed the window that started it, so nothing can reach it "
                       + "now. Its conversation stays saved.")
        XCTAssertTrue(LeftBehindText.confirmBody([left(1, certainty: .likely)], host: "VS Code")
            .hasPrefix("It uses 200 MB and has done nothing for at least 2 hours. If it is still open in a VS Code tab"))
    }
}
