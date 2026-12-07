// SubagentTests.swift
// Tests for "Tell me when a subagent may be stuck": the state-file parser, the three stuck rules and the cases
// where nothing is judged (including a limit pause that holds only its own sessions), orphans and old files, one notice
// per episode (a wake or a hold is not a new one), the sleep and hold clock, the words, the hook entries
// (Claude Code and Codex), Connect and Disconnect, the script text and the two settings. Nothing here touches
// your real files: the file tests use a throw-away home folder.
import XCTest
@testable import KeelCore

final class SubagentParserTests: XCTestCase {
    private func parse(_ text: String) -> SubagentActivity? {
        SubagentParser.parse(data: Data(text.utf8), now: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private let full = #"{"v":1,"src":"claude","sid":"sess-1","aid":"a1b2","type":"general-purpose","cwd":"/code/api","tfile":"/p/sess-1/subagents/agent-a1b2.jsonl","pid":4242,"gpid":4200,"started":1700000000,"last":1700000300,"tool":"Bash","tid":"toolu_1","since":1700000290,"cmd":"pnpm test --watch"}"#

    func testAFullFileIsRead() throws {
        let a = try XCTUnwrap(parse(full))
        XCTAssertEqual(a.sessionId, "sess-1")
        XCTAssertEqual(a.agentId, "a1b2")
        XCTAssertEqual(a.agentType, "general-purpose")
        XCTAssertEqual(a.cwd, "/code/api")
        XCTAssertEqual(a.folderName, "api")
        XCTAssertEqual(a.pids, [4242, 4200])
        XCTAssertEqual(a.startedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(a.lastEventAt, Date(timeIntervalSince1970: 1_700_000_300))
        XCTAssertEqual(a.toolName, "Bash")
        XCTAssertEqual(a.toolUseId, "toolu_1")
        XCTAssertEqual(a.toolStartedAt, Date(timeIntervalSince1970: 1_700_000_290))
        XCTAssertEqual(a.commandPreview, "pnpm test --watch")
        XCTAssertEqual(a.transcriptPath, "/p/sess-1/subagents/agent-a1b2.jsonl")
        XCTAssertEqual(a.source, "claude")
        XCTAssertEqual(a.id, "sess-1:a1b2")
    }

    func testNoToolMeansNothingInFlight() throws {
        let a = try XCTUnwrap(parse(#"{"v":1,"sid":"s","aid":"a","type":"","started":1700000000,"last":1700000001,"tool":"","tid":"","since":0,"cmd":""}"#))
        XCTAssertNil(a.toolName)
        XCTAssertNil(a.toolStartedAt)
        XCTAssertNil(a.commandPreview)
        XCTAssertEqual(a.agentType, "")
    }

    func testAToolWithoutAStartTimeIsDropped() throws {
        let a = try XCTUnwrap(parse(#"{"sid":"s","aid":"a","started":1700000000,"last":1700000001,"tool":"Bash","cmd":"ls"}"#))
        XCTAssertNil(a.toolName)
        XCTAssertNil(a.commandPreview)
    }

    func testUnsafeOrMissingIdsAreRefused() {
        XCTAssertNil(parse(#"{"sid":"s","started":1700000000}"#))
        XCTAssertNil(parse(#"{"aid":"a","started":1700000000}"#))
        XCTAssertNil(parse(#"{"sid":"s/../x","aid":"a","started":1700000000}"#))
        XCTAssertNil(parse(#"{"sid":"s","aid":"a:b","started":1700000000}"#))
        XCTAssertNil(parse(#"{"sid":"s","aid":"a#e1","started":1700000000}"#))
        XCTAssertNil(parse("not json"))
        XCTAssertNil(parse(""))
    }

    func testTimesFallBackAndNeverGoBackwards() throws {
        let a = try XCTUnwrap(parse(#"{"sid":"s","aid":"a"}"#))
        XCTAssertEqual(a.startedAt, a.lastEventAt)
        let b = try XCTUnwrap(parse(#"{"sid":"s","aid":"a","started":1700000500,"last":1700000100}"#))
        XCTAssertGreaterThanOrEqual(b.lastEventAt, b.startedAt)
    }

    func testOnlyAnAbsoluteJsonlLogPathIsKept() throws {
        XCTAssertNil(try XCTUnwrap(parse(#"{"sid":"s","aid":"a","started":1700000000,"tfile":"relative/x.jsonl"}"#)).transcriptPath)
        XCTAssertNil(try XCTUnwrap(parse(#"{"sid":"s","aid":"a","started":1700000000,"tfile":"/etc/passwd"}"#)).transcriptPath)
    }

    func testAHugeFileIsRefused() {
        let pad = String(repeating: "x", count: 20_000)
        XCTAssertNil(parse(#"{"sid":"s","aid":"a","started":1700000000,"cmd":""# + pad + #""}"#))
    }

    func testSafeIds() {
        XCTAssertTrue(SubagentParser.isSafeId("a1B2-c_3"))
        XCTAssertFalse(SubagentParser.isSafeId(""))
        XCTAssertFalse(SubagentParser.isSafeId("a b"))
        XCTAssertFalse(SubagentParser.isSafeId(String(repeating: "a", count: 65)))
    }
}

final class SubagentRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_100_000)
    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    private func activity(last: Double = 0, started: Double = 60, tool: String? = nil, toolAge: Double = 0,
                          log: Double? = nil, pids: [Int32] = [10]) -> SubagentActivity {
        SubagentActivity(sessionId: "sess", agentId: "a1", agentType: "general-purpose", cwd: "/code/api", pids: pids,
                         startedAt: ago(started), lastEventAt: ago(last), toolName: tool, toolUseId: tool == nil ? nil : "t1",
                         toolStartedAt: tool == nil ? nil : ago(toolAge), commandPreview: tool == "Bash" ? "sleep 900" : nil,
                         transcriptModifiedAt: log.map { ago($0) })
    }

    private func status(_ a: SubagentActivity, parent: SubagentParent = .working, hold: Bool = false,
                        wake: Date? = nil, threshold: Double = 10) -> SubagentStatus {
        SubagentRules.status(of: a, context: SubagentContext(thresholdSeconds: threshold * 60, lastWake: wake,
                                                             parent: parent, holdActive: hold), now: now)
    }

    // MARK: The three rules

    func testRuleANoToolAndNoProgressPastTheThreshold() {
        XCTAssertEqual(status(activity(last: 9)), .working)
        XCTAssertEqual(status(activity(last: 11)), .maybeStuck(.noProgress))
        XCTAssertEqual(status(activity(last: 11), threshold: 20), .working)
        XCTAssertEqual(status(activity(last: 4), threshold: 5), .working)
        XCTAssertEqual(status(activity(last: 6), threshold: 5), .maybeStuck(.noProgress))
    }

    func testRuleAUsesTheLogsLastChangeAsProgress() {
        XCTAssertEqual(status(activity(last: 30, log: 2)), .working, "the log changed 2 min ago")
        XCTAssertEqual(status(activity(last: 30, log: 25)), .maybeStuck(.noProgress))
    }

    func testRuleBABashCommandOlderThanTwelveMinutes() {
        XCTAssertEqual(status(activity(last: 11, tool: "Bash", toolAge: 11)), .working,
                       "a running tool is not judged by silence")
        XCTAssertEqual(status(activity(last: 13, tool: "Bash", toolAge: 13)), .maybeStuck(.longCommand))
    }

    func testRuleCAnyOtherToolOlderThanThirtyFiveMinutes() {
        XCTAssertEqual(status(activity(last: 34, tool: "mcp__server__slow", toolAge: 34)), .working)
        XCTAssertEqual(status(activity(last: 36, tool: "mcp__server__slow", toolAge: 36)), .maybeStuck(.longTool))
        XCTAssertEqual(status(activity(last: 20, tool: "Read", toolAge: 20)), .working)
    }

    // MARK: Never judged

    func testNeverStuckWhileTheParentWaitsForThePerson() {
        XCTAssertEqual(status(activity(last: 60), parent: .waitingForPerson), .held)
        XCTAssertEqual(status(activity(last: 60, tool: "Bash", toolAge: 60), parent: .waitingForPerson), .held)
    }

    func testNeverStuckWhileKeelHoldsAgents() {
        XCTAssertEqual(status(activity(last: 60), hold: true), .held)
        XCTAssertEqual(status(activity(last: 60, tool: "Bash", toolAge: 60), hold: true), .held)
        XCTAssertFalse(status(activity(last: 60), hold: true).isStuck)
    }

    func testAnIdleParentSaysNothingAboutSilence() {
        XCTAssertEqual(status(activity(last: 60), parent: .idle), .held)
        XCTAssertEqual(status(activity(last: 60, tool: "Bash", toolAge: 60), parent: .idle), .maybeStuck(.longCommand),
                       "a tool that has run for an hour is still reported")
    }

    func testOnlyATurnThatEndedCountsAsIdle() {
        // A parent that waits for a hung subagent gets no hook event and uses no CPU: it reads Idle from the CPU rule
        // alone (no `statusSince`). That is not a finished turn, so the silence is judged.
        let quiet = AgentSession(pid: 10, startSec: 510, kind: .claudeCode, cwd: "/code/api", configDir: nil,
                                 rootBytes: 0, totalBytes: 0, cpuPercent: 0, mcpChildren: [], helperCount: 0,
                                 helperBytes: 0, status: .idle)
        XCTAssertEqual(SubagentParent(session: quiet), .working)
        var stopped = quiet
        stopped.statusSince = ago(1)
        XCTAssertEqual(SubagentParent(session: stopped), .idle, "a Stop event ended the turn")
        var finished = quiet
        finished.finishedToken = "stop:1"
        XCTAssertEqual(SubagentParent(session: finished), .idle)
        var waiting = quiet
        waiting.status = .needsYou("ok?")
        XCTAssertEqual(SubagentParent(session: waiting), .waitingForPerson)
        let reports = SubagentRules.reports(activities: [activity(last: 30, pids: [10])], sessions: [quiet],
                                            thresholdMinutes: 10, lastWake: nil, holdActive: false, now: now)
        XCTAssertEqual(reports.values.first?.first?.status, .maybeStuck(.noProgress))
    }

    // MARK: Sleep

    func testTimeAsleepNeverCounts() {
        let wake = ago(1)
        XCTAssertEqual(status(activity(last: 60), wake: wake), .working, "the Mac woke a minute ago")
        XCTAssertEqual(SubagentRules.lastProgress(activity(last: 60), lastWake: wake, now: now), wake)
        XCTAssertEqual(status(activity(last: 60, tool: "Bash", toolAge: 60), wake: wake), .working,
                       "the tool's age starts again at the wake")
        XCTAssertEqual(status(activity(last: 60, tool: "Bash", toolAge: 60), wake: ago(13)), .maybeStuck(.longCommand))
    }

    func testLastProgressIsTheLatestSourceAndNeverInTheFuture() {
        let a = activity(last: 10, log: 4)
        XCTAssertEqual(SubagentRules.lastProgress(a, lastWake: ago(7), now: now), ago(4))
        var future = activity(last: 0)
        future.lastEventAt = now.addingTimeInterval(3600)
        XCTAssertEqual(SubagentRules.lastProgress(future, lastWake: nil, now: now), now)
    }

    func testToolSecondsLeaveOutTheSleep() {
        let a = activity(tool: "Bash", toolAge: 30)
        XCTAssertEqual(SubagentRules.toolSeconds(a, lastWake: nil, now: now), 30 * 60)
        XCTAssertEqual(SubagentRules.toolSeconds(a, lastWake: ago(5), now: now), 5 * 60)
        XCTAssertNil(SubagentRules.toolSeconds(activity(), lastWake: nil, now: now))
    }

    // MARK: Threshold

    func testThresholdSnapsToAChoice() {
        XCTAssertEqual(SubagentRules.thresholdChoices, [5, 10, 20, 30])
        XCTAssertEqual(SubagentRules.nearestThreshold(0), 5)
        XCTAssertEqual(SubagentRules.nearestThreshold(11), 10)
        XCTAssertEqual(SubagentRules.nearestThreshold(100), 30)
        XCTAssertEqual(SubagentRules.nearestThreshold(20), 20)
        XCTAssertEqual(SubagentRules.defaultThresholdMinutes, 10)
    }

    // MARK: Clean-up

    func testOrphansAndOldFilesAreRemoved() {
        let alive: (Int32) -> Bool = { $0 == 10 }
        XCTAssertFalse(SubagentRules.shouldRemove(activity(pids: [10, 99]), now: now, isAlive: alive))
        XCTAssertTrue(SubagentRules.shouldRemove(activity(pids: [98, 99]), now: now, isAlive: alive), "the parent is gone")
        XCTAssertFalse(SubagentRules.shouldRemove(activity(pids: []), now: now, isAlive: alive), "no pid recorded: kept")
        XCTAssertTrue(SubagentRules.shouldRemove(activity(last: 25 * 60), now: now, isAlive: alive), "older than 24 h")
        XCTAssertFalse(SubagentRules.shouldRemove(activity(last: 23 * 60), now: now, isAlive: alive))
    }

    // MARK: Which session

    private func session(pid: Int32, kind: ProcKind = .claudeCode, conversation: String? = nil) -> AgentSession {
        var s = AgentSession(pid: pid, startSec: 500 + UInt64(pid), kind: kind, cwd: "/code/api", configDir: nil,
                             rootBytes: 0, totalBytes: 0, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0)
        s.conversationId = conversation
        return s
    }

    func testTheOwnerIsFoundByPidThenByConversation() {
        let one = session(pid: 10), two = session(pid: 20, conversation: "SESS")
        XCTAssertEqual(SubagentRules.owner(of: activity(pids: [20]), in: [one, two])?.pid, 20)
        XCTAssertEqual(SubagentRules.owner(of: activity(pids: [999]), in: [one, two])?.pid, 20, "by conversation id")
        XCTAssertNil(SubagentRules.owner(of: activity(pids: [999]), in: [one]))
        var codexOnly = activity(pids: [10])
        codexOnly.source = "codex"
        XCTAssertNil(SubagentRules.owner(of: codexOnly, in: [one]), "a Claude session is not a Codex agent's parent")
        XCTAssertEqual(SubagentRules.owner(of: codexOnly, in: [session(pid: 10, kind: .codex)])?.pid, 10)
        var resumed = session(pid: 30, conversation: "SESS")
        resumed.startSec = UInt64(now.timeIntervalSince1970)
        XCTAssertNil(SubagentRules.owner(of: activity(pids: [999]), in: [resumed]),
                     "a process that started after the subagent (a resumed conversation) does not inherit it")
        var wrapper = session(pid: 40, kind: .codex)
        wrapper.agentPids = [41]
        var native = activity(pids: [41])
        native.source = "codex"
        XCTAssertEqual(SubagentRules.owner(of: native, in: [wrapper])?.pid, 40,
                       "the native codex below an npm wrapper is part of the session")
    }

    func testReportsAreGroupedBySessionAndTakeTheParentsState() {
        var waiting = session(pid: 20)
        waiting.status = .needsYou("ok?")
        var working = session(pid: 10)
        working.status = .working
        let a = activity(last: 30, pids: [10])
        var b = activity(last: 30, pids: [20])
        b.agentId = "a2"
        let reports = SubagentRules.reports(activities: [a, b], sessions: [working, waiting], thresholdMinutes: 10,
                                            lastWake: nil, holdActive: false, now: now)
        XCTAssertEqual(reports.count, 2)
        let first = reports[SessionActivity.key(pid: 10, startSec: 510)]
        let second = reports[SessionActivity.key(pid: 20, startSec: 520)]
        XCTAssertEqual(first?.first?.status, .maybeStuck(.noProgress))
        XCTAssertEqual(second?.first?.status, .held)
        XCTAssertEqual(first?.first?.noProgressSeconds, 30 * 60)
        XCTAssertTrue(SubagentRules.anyStuck(reports))
        XCTAssertFalse(SubagentRules.anyStuck([:]))
    }

    func testASubagentWithNoLiveParentIsLeftOut() {
        let reports = SubagentRules.reports(activities: [activity(pids: [77])], sessions: [session(pid: 10)],
                                            thresholdMinutes: 10, lastWake: nil, holdActive: false, now: now)
        XCTAssertTrue(reports.isEmpty)
    }

    func testRowsInASessionAreOldestFirstThenByAgentId() {
        var late = activity(started: 5)
        late.agentId = "a0"
        var early = activity(started: 50)
        early.agentId = "z9"
        var twin = activity(started: 50)
        twin.agentId = "b1"
        let reports = SubagentRules.reports(activities: [late, early, twin], sessions: [session(pid: 10)],
                                            thresholdMinutes: 10, lastWake: nil, holdActive: false, now: now)
        let ids = reports[SessionActivity.key(pid: 10, startSec: 510)]?.map { $0.activity.agentId }
        XCTAssertEqual(ids, ["b1", "z9", "a0"])
    }

    func testAToolRunningBeforeTheParentWentIdleIsStillTimed() {
        // The parent is idle, but the tool rule still applies; a short tool is working, not held.
        XCTAssertEqual(status(activity(last: 60, tool: "Read", toolAge: 2), parent: .idle), .working)
    }

    // MARK: One notice per episode

    private func report(_ a: SubagentActivity, parent: SubagentParent = .working, hold: Bool = false,
                        wake: Date? = nil) -> SubagentReport {
        let context = SubagentContext(thresholdSeconds: 600, lastWake: wake, parent: parent, holdActive: hold)
        let progress = SubagentRules.lastProgress(a, lastWake: wake, now: now)
        return SubagentReport(activity: a, status: SubagentRules.status(of: a, context: context, now: now),
                              sessionKey: "10:510", sessionPid: 10, sessionStartSec: 510, lastProgress: progress,
                              noProgressSeconds: Int(now.timeIntervalSince(progress)), runningSeconds: 3600,
                              toolSeconds: SubagentRules.toolSeconds(a, lastWake: wake, now: now).map { Int($0) })
    }

    func testAnEpisodeIsAnnouncedOnce() {
        var episodes = SubagentEpisodes()
        let stuck = report(activity(last: 30))
        XCTAssertEqual(episodes.step([stuck], announce: true).count, 1)
        XCTAssertEqual(episodes.step([stuck], announce: true).count, 0, "the same silence is not announced twice")
    }

    func testItIsAnnouncedAgainOnlyAfterProgressResumedAndItStalledAgain() {
        var episodes = SubagentEpisodes()
        XCTAssertEqual(episodes.step([report(activity(last: 30))], announce: true).count, 1)
        XCTAssertEqual(episodes.step([report(activity(last: 1))], announce: true).count, 0, "working again")
        XCTAssertEqual(episodes.step([report(activity(last: 40))], announce: true).count, 1, "stalled again")
    }

    func testAHeldTickKeepsTheEpisodeAnnounced() {
        var episodes = SubagentEpisodes()
        XCTAssertEqual(episodes.step([report(activity(last: 30))], announce: true).count, 1)
        XCTAssertEqual(episodes.step([report(activity(last: 30), parent: .waitingForPerson)], announce: true).count, 0)
        XCTAssertEqual(episodes.step([report(activity(last: 30))], announce: true).count, 0, "same episode, no repeat")
    }

    func testASwitchThatIsOffRecordsNothing() {
        var episodes = SubagentEpisodes()
        XCTAssertEqual(episodes.step([report(activity(last: 30))], announce: false).count, 0)
        XCTAssertEqual(episodes.step([report(activity(last: 30))], announce: true).count, 1, "turning it on announces")
    }

    func testAGoneSubagentIsForgotten() {
        var episodes = SubagentEpisodes()
        _ = episodes.step([report(activity(last: 30))], announce: true)
        XCTAssertTrue(episodes.step([], announce: true).isEmpty)
        XCTAssertTrue(episodes.announced.isEmpty)
    }

    func testANewToolCallIsANewEpisode() {
        var episodes = SubagentEpisodes()
        XCTAssertEqual(episodes.step([report(activity(last: 20, tool: "Bash", toolAge: 20))], announce: true).count, 1)
        var other = activity(last: 20, tool: "Bash", toolAge: 25)
        other.toolUseId = "t2"
        XCTAssertEqual(episodes.step([report(other)], announce: true).count, 1)
    }

    func testAWakeOrAHoldDoesNotStartANewEpisode() {
        var episodes = SubagentEpisodes()
        let hung = activity(last: 30)
        XCTAssertEqual(episodes.step([report(hung)], announce: true).count, 1)
        // The Mac woke a minute ago: working for now (the time asleep does not count), but nothing moved.
        XCTAssertEqual(episodes.step([report(hung, wake: ago(1))], announce: true).count, 0)
        // Still silent 11 minutes after the wake: the same episode, not announced again.
        XCTAssertEqual(report(hung, wake: ago(11)).status, .maybeStuck(.noProgress))
        XCTAssertEqual(episodes.step([report(hung, wake: ago(11))], announce: true).count, 0)
        // A memory hold on, then off (its end counts like a wake): the same.
        XCTAssertEqual(episodes.step([report(hung, hold: true)], announce: true).count, 0)
        XCTAssertEqual(episodes.step([report(hung, wake: ago(2))], announce: true).count, 0)
        XCTAssertEqual(episodes.step([report(hung)], announce: true).count, 0)
        // Real progress (a hook event), then a new stall: announced again.
        var moved = hung
        moved.lastEventAt = ago(3)
        XCTAssertEqual(episodes.step([report(moved)], announce: true).count, 0, "working")
        XCTAssertEqual(episodes.step([report(activity(last: 20))], announce: true).count, 1, "a new stall")
    }

    func testAWakeDuringALongCommandDoesNotAnnounceTheSameCallAgain() {
        var episodes = SubagentEpisodes()
        let long = activity(last: 20, tool: "Bash", toolAge: 20)
        XCTAssertEqual(episodes.step([report(long)], announce: true).count, 1)
        XCTAssertEqual(report(long, wake: ago(5)).status, .working, "the tool's age starts again at the wake")
        XCTAssertEqual(episodes.step([report(long, wake: ago(5))], announce: true).count, 0)
        XCTAssertEqual(episodes.step([report(long, wake: ago(13))], announce: true).count, 0, "the same call, still running")
    }

    func testLastRealProgressLeavesOutWakesAndHolds() {
        let a = activity(last: 10, tool: "Read", toolAge: 4, log: 7)
        XCTAssertEqual(a.lastRealProgress, ago(4), "the tool's start is a hook event")
        XCTAssertEqual(activity(last: 10, log: 7).lastRealProgress, ago(7))
        XCTAssertEqual(activity(last: 10).lastRealProgress, ago(10))
    }

    // MARK: Holds per session

    private func limitPause(_ target: PauseTarget) -> LimitPause {
        LimitPause(target: target, provider: target.provider, kind: .weekly, value: 95, threshold: 90, resetsAt: nil,
                   tripped: [], title: "", detail: "", reason: "", notifyKey: target.id)
    }

    func testALimitPauseHoldsOnlyTheSessionsItAppliesTo() {
        var work = session(pid: 10)
        work.configDir = "/Users/me/.claude-work"
        let home = session(pid: 20)
        let codexA = session(pid: 30, kind: .codex, conversation: "conv-a")
        let codexB = session(pid: 40, kind: .codex, conversation: "conv-b")
        let pauses = [limitPause(.claudeProfile("/Users/me/.claude-work")), limitPause(.conversation(.codex, "conv-a"))]
        let keys = SubagentRules.limitHeldSessionKeys(sessions: [work, home, codexA, codexB], pauses: pauses,
                                                      defaultClaudeDir: "/Users/me/.claude",
                                                      defaultCodexHome: "/Users/me/.codex")
        XCTAssertEqual(keys, [SessionActivity.key(pid: 10, startSec: 510), SessionActivity.key(pid: 30, startSec: 530)],
                       "the paused profile, and the one conversation with a budget pause")
        XCTAssertTrue(SubagentRules.limitHeldSessionKeys(sessions: [work], pauses: [], defaultClaudeDir: "/c",
                                                         defaultCodexHome: "/x").isEmpty)

        let a = activity(last: 30, pids: [10])
        var b = activity(last: 30, pids: [20])
        b.agentId = "a2"
        let reports = SubagentRules.reports(activities: [a, b], sessions: [work, home], thresholdMinutes: 10,
                                            lastWake: nil, holdActive: false, heldSessions: keys, now: now)
        XCTAssertEqual(reports[SessionActivity.key(pid: 10, startSec: 510)]?.first?.status, .held)
        XCTAssertEqual(reports[SessionActivity.key(pid: 20, startSec: 520)]?.first?.status, .maybeStuck(.noProgress),
                       "a pause on another account holds nothing here")
    }

    func testTheTimeASessionWasHeldCountsLikeSleepForItsOwnSubagentsOnly() {
        let one = session(pid: 10), two = session(pid: 20)
        let a = activity(last: 30, pids: [10])
        var b = activity(last: 30, pids: [20])
        b.agentId = "a2"
        let keyOne = SessionActivity.key(pid: 10, startSec: 510)
        let reports = SubagentRules.reports(activities: [a, b], sessions: [one, two], thresholdMinutes: 10,
                                            lastWake: nil, holdActive: false, heldUntil: [keyOne: ago(2)], now: now)
        XCTAssertEqual(reports[keyOne]?.first?.status, .working, "its pause lifted two minutes ago")
        XCTAssertEqual(reports[keyOne]?.first?.noProgressSeconds, 120)
        XCTAssertEqual(reports[SessionActivity.key(pid: 20, startSec: 520)]?.first?.status, .maybeStuck(.noProgress))
    }
}

final class SubagentClockTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_100_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testASleepIsWhenTheWallClockOutrunsTheUptime() {
        XCTAssertFalse(SubagentClock.slept(previousWall: nil, previousUptime: nil, wall: t0, uptime: 100), "first reading")
        XCTAssertFalse(SubagentClock.slept(previousWall: t0, previousUptime: 100, wall: at(2), uptime: 102), "an ordinary tick")
        XCTAssertFalse(SubagentClock.slept(previousWall: t0, previousUptime: 100, wall: at(90), uptime: 190),
                       "a late tick moves both alike")
        XCTAssertFalse(SubagentClock.slept(previousWall: t0, previousUptime: 100, wall: at(32), uptime: 102),
                       "30 seconds more is not over the gap")
        XCTAssertTrue(SubagentClock.slept(previousWall: t0, previousUptime: 100, wall: at(33), uptime: 102))
        XCTAssertTrue(SubagentClock.slept(previousWall: t0, previousUptime: 100, wall: at(3600), uptime: 102), "an hour asleep")
        XCTAssertFalse(SubagentClock.slept(previousWall: t0, previousUptime: 100, wall: at(-600), uptime: 102),
                       "a clock set back")
    }

    func testTheTickDueBeforeASleepDoesNotCountTheSleepAsSilence() {
        // The subagent's last step was 2 minutes before the Mac slept for an hour. The first tick after the wake runs
        // before the wake notification has reached the work queue.
        var clock = SubagentClock()
        XCTAssertFalse(clock.noteTick(wall: t0, uptime: 1000))
        let afterWake = at(3600)
        XCTAssertTrue(clock.noteTick(wall: afterWake, uptime: 1002))
        XCTAssertEqual(clock.lastWake, afterWake)
        let a = SubagentActivity(sessionId: "s", agentId: "a", startedAt: at(-600), lastEventAt: at(-120))
        XCTAssertEqual(SubagentRules.status(of: a, context: SubagentContext(thresholdSeconds: 600, lastWake: clock.lastResume),
                                            now: afterWake), .working)
        XCTAssertEqual(SubagentRules.status(of: a, context: SubagentContext(thresholdSeconds: 600), now: afterWake),
                       .maybeStuck(.noProgress), "what it would have said without the wake")
        // The next ordinary tick is not another wake.
        XCTAssertFalse(clock.noteTick(wall: at(3602), uptime: 1004))
        // The wake notification that arrives afterwards, with an earlier time, changes nothing; a later one moves it.
        clock.noteWake(at: at(3599))
        XCTAssertEqual(clock.lastWake, afterWake)
        clock.noteWake(at: at(3605))
        XCTAssertEqual(clock.lastWake, at(3605))
    }

    func testHoldsAreKeptPerSessionAndForgottenWhenTheSessionEnds() {
        var clock = SubagentClock()
        clock.noteHolds(all: false, sessionKeys: ["1:1"], liveKeys: ["1:1", "2:2"], now: t0)
        XCTAssertEqual(clock.heldSessions, ["1:1": t0])
        XCTAssertNil(clock.lastResume, "a limit pause is not a hold of every session")
        XCTAssertEqual(clock.resume(forSessionKey: "1:1"), t0)
        XCTAssertNil(clock.resume(forSessionKey: "2:2"))
        clock.noteHolds(all: true, sessionKeys: [], liveKeys: ["1:1", "2:2"], now: at(60))
        XCTAssertEqual(clock.lastResume, at(60))
        XCTAssertEqual(clock.resume(forSessionKey: "2:2"), at(60), "the memory pause holds every session")
        XCTAssertEqual(clock.resume(forSessionKey: "1:1"), at(60))
        XCTAssertEqual(clock.heldSessions, ["1:1": t0], "the earlier limit hold stays recorded")
        clock.noteHolds(all: false, sessionKeys: [], liveKeys: ["2:2"], now: at(62))
        XCTAssertTrue(clock.heldSessions.isEmpty, "a session that ended is forgotten")
        clock.noteWake(at: at(100))
        XCTAssertEqual(clock.resume(forSessionKey: "2:2"), at(100))
    }
}

final class SubagentTextTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_100_000)

    private func report(minutes: Int = 14, tool: String? = "Bash", command: String? = "pnpm test --watch",
                        stuck: Bool = true, type: String = "general-purpose", agent: String = "ab12") -> SubagentReport {
        let a = SubagentActivity(sessionId: "s", agentId: agent, agentType: type, cwd: "/code/api", pids: [10],
                                 startedAt: now.addingTimeInterval(-3600), lastEventAt: now.addingTimeInterval(-Double(minutes) * 60),
                                 toolName: tool, toolUseId: "t", toolStartedAt: tool == nil ? nil : now.addingTimeInterval(-60),
                                 commandPreview: command)
        return SubagentReport(activity: a, status: stuck ? .maybeStuck(.noProgress) : .working, sessionKey: "10:510",
                              sessionPid: 10, sessionStartSec: 510, lastProgress: a.lastEventAt,
                              noProgressSeconds: minutes * 60, runningSeconds: 3600, toolSeconds: tool == nil ? nil : 60)
    }

    func testTheNotificationIdNamesTheSessionAndEndsInAnAgentId() {
        let id = SubagentText.notificationId(for: report())
        XCTAssertEqual(id, "stuck:10:510:ab12")
        XCTAssertNil(id.range(of: "#e[0-9]+$", options: .regularExpression), "never ends in the Notifier's suffix")
        let parsed = SubagentText.session(fromNotificationId: id)
        XCTAssertEqual(parsed?.pid, 10)
        XCTAssertEqual(parsed?.startSec, 510)
        XCTAssertNil(SubagentText.session(fromNotificationId: "stuck:10:510"))
        XCTAssertNil(SubagentText.session(fromNotificationId: "needs:10:510"))
        XCTAssertNil(SubagentText.session(fromNotificationId: "stuck:x:510:a"))
    }

    func testTheNotificationIsTimeSensitive() {
        XCTAssertTrue(SubagentText.notificationPrefix == "stuck:")
        XCTAssertEqual(SubagentText.notificationTitle, "A subagent may be stuck")
    }

    func testTheBody() {
        XCTAssertEqual(SubagentText.notificationBody(report()),
                       "general-purpose in api \u{00B7} no progress for 14 min \u{00B7} running `pnpm test --watch`")
        XCTAssertEqual(SubagentText.notificationBody(report(tool: nil, command: nil)),
                       "general-purpose in api \u{00B7} no progress for 14 min")
        XCTAssertTrue(SubagentText.notificationBody(report(type: "")).hasPrefix("Subagent in api"))
        XCTAssertTrue(SubagentText.notificationBody(report(tool: "mcp__x__y", command: nil)).hasSuffix("running mcp__x__y"))
    }

    func testASecretInACommandIsMasked() {
        let body = SubagentText.notificationBody(report(command: "curl -H sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789 x"))
        XCTAssertFalse(body.contains("abcdefghijklmnopqrstuvwxyz0123456789"))
    }

    func testTheRowLine() {
        XCTAssertNil(SubagentText.rowLine([]))
        XCTAssertEqual(SubagentText.rowLine([report(stuck: false)]), "1 subagent working")
        XCTAssertEqual(SubagentText.rowLine([report(stuck: false), report(stuck: false, agent: "b")]), "2 subagents working")
        XCTAssertEqual(SubagentText.rowLine([report(minutes: 14), report(stuck: false, agent: "b")]),
                       "1 subagent may be stuck \u{00B7} 14 min")
        XCTAssertEqual(SubagentText.rowLine([report(minutes: 14), report(minutes: 22, agent: "b")]),
                       "2 subagents may be stuck \u{00B7} 22 min")
    }

    func testTheDetailLine() {
        let line = SubagentText.detailLine(report(), now: now)
        XCTAssertEqual(line, "general-purpose \u{00B7} running 1 h \u{00B7} last step 14 min ago \u{00B7} Bash: pnpm test --watch \u{00B7} may be stuck")
        XCTAssertTrue(SubagentText.detailLine(report(minutes: 0, tool: nil, command: nil, stuck: false), now: now)
            .contains("last step just now"))
    }

    func testMinutes() {
        XCTAssertEqual(SubagentText.minutes(0), "1 min")
        XCTAssertEqual(SubagentText.minutes(14 * 60 + 5), "14 min")
        XCTAssertEqual(SubagentText.minutes(65 * 60), "1 h 5 min")
        XCTAssertEqual(SubagentText.minutes(120 * 60), "2 h")
    }

    func testTheSettingWords() {
        XCTAssertEqual(SubagentText.settingTitle, "Tell me when a subagent may be stuck")
        XCTAssertEqual(SubagentText.thresholdLabel(10), "10 min")
    }

    func testTheAnalyticsKind() {
        XCTAssertEqual(AnalyticsRules.notificationKind(forId: "stuck:10:510:ab12"), .subagentStuck)
    }
}

final class SubagentHookEditorTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private func hooks(_ doc: [String: Any]) -> [String: Any] { (doc["hooks"] as? [String: Any]) ?? [:] }

    private func groups(_ doc: [String: Any], _ event: String) -> [[String: Any]] {
        (hooks(doc)[event] as? [[String: Any]]) ?? []
    }

    func testClaudeGetsFiveEntries() throws {
        let doc = SubagentHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        XCTAssertEqual(Set(hooks(doc).keys), ["SubagentStart", "SubagentStop", "PreToolUse", "PostToolUse", "PostToolUseFailure"])
        for event in ["SubagentStart", "SubagentStop", "PreToolUse", "PostToolUse", "PostToolUseFailure"] {
            let list = groups(doc, event)
            XCTAssertEqual(list.count, 1, event)
            let entry = try XCTUnwrap((list[0]["hooks"] as? [[String: Any]])?.first)
            XCTAssertEqual(entry["type"] as? String, "command")
            XCTAssertEqual(entry["command"] as? String, "\"\(bin)/keel-subagent.sh\" claude \(event)")
            XCTAssertEqual(entry["timeout"] as? Int, 5)
            XCTAssertNil(entry["statusMessage"])
        }
        XCTAssertEqual(groups(doc, "PreToolUse")[0]["matcher"] as? String, "*")
        XCTAssertEqual(groups(doc, "PostToolUse")[0]["matcher"] as? String, "*")
        XCTAssertEqual(groups(doc, "PostToolUseFailure")[0]["matcher"] as? String, "*")
        XCTAssertNil(groups(doc, "SubagentStart")[0]["matcher"])
        XCTAssertTrue(SubagentHookEditor.hasCurrent(doc, binDir: bin, tool: "claude"))
    }

    func testCodexGetsOnlyStartAndStop() throws {
        let doc = SubagentHookEditor.add(doc: [:], binDir: bin, tool: "codex")
        XCTAssertEqual(Set(hooks(doc).keys), ["SubagentStart", "SubagentStop"])
        let entry = try XCTUnwrap((groups(doc, "SubagentStart")[0]["hooks"] as? [[String: Any]])?.first)
        XCTAssertEqual(entry["command"] as? String, "\"\(bin)/keel-subagent.sh\" codex SubagentStart")
        XCTAssertEqual(entry["statusMessage"] as? String, "Keel")
        XCTAssertTrue(SubagentHookEditor.hasCurrent(doc, binDir: bin, tool: "codex"))
    }

    func testAddingTwiceChangesNothing() {
        let once = SubagentHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        let twice = SubagentHookEditor.add(doc: once, binDir: bin, tool: "claude")
        XCTAssertTrue(NSDictionary(dictionary: once).isEqual(to: twice))
    }

    func testAMovedFolderOrOldTimeoutIsReplacedNotDoubled() {
        let old = SubagentHookEditor.add(doc: [:], binDir: "/old/bin", tool: "claude")
        let moved = SubagentHookEditor.add(doc: old, binDir: bin, tool: "claude")
        XCTAssertEqual(groups(moved, "PreToolUse").count, 1)
        XCTAssertTrue(SubagentHookEditor.hasCurrent(moved, binDir: bin, tool: "claude"))
        XCTAssertFalse(SubagentHookEditor.hasCurrent(old, binDir: bin, tool: "claude"))
    }

    func testTheUsersHooksStayAndComeBack() {
        let mine: [String: Any] = [
            "hooks": ["PreToolUse": [["matcher": "Bash", "hooks": [["type": "command", "command": "audit.sh"]]] as [String: Any]],
                      "Stop": [["hooks": [["type": "command", "command": "bye.sh"]]]]] as [String: Any],
            "model": "opus"]
        let added = SubagentHookEditor.add(doc: mine, binDir: bin, tool: "claude")
        XCTAssertEqual(groups(added, "PreToolUse").count, 2)
        XCTAssertEqual(added["model"] as? String, "opus")
        let removed = SubagentHookEditor.remove(doc: added)
        XCTAssertTrue(NSDictionary(dictionary: removed).isEqual(to: mine))
        XCTAssertFalse(SubagentHookEditor.hasAny(removed))
    }

    func testRemoveFromADocumentWithoutKeelsEntriesChangesNothing() {
        let mine: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "bye.sh"]]]]]]
        XCTAssertTrue(NSDictionary(dictionary: SubagentHookEditor.remove(doc: mine)).isEqual(to: mine))
        XCTAssertTrue(SubagentHookEditor.remove(doc: [:]).isEmpty)
    }

    func testAnEmptiedHooksTableIsDropped() {
        let added = SubagentHookEditor.add(doc: [:], binDir: bin, tool: "claude")
        XCTAssertNil(SubagentHookEditor.remove(doc: added)["hooks"])
    }

    func testOddShapesAreRefused() {
        XCTAssertNotNil(SubagentHookEditor.unexpectedShape(["hooks": ["PostToolUse": "nope"]]))
        XCTAssertNotNil(SubagentHookEditor.unexpectedShape(["hooks": ["SubagentStop": [1, 2]]]))
        XCTAssertNotNil(SubagentHookEditor.unexpectedShape(["hooks": [1]]))
        XCTAssertNil(SubagentHookEditor.unexpectedShape([:]))
        XCTAssertNil(SubagentHookEditor.unexpectedShape(["hooks": ["PostToolUse": "nope"]], tool: "codex"),
                     "Codex gets no PostToolUse entry, so that event is not Keel's concern")
    }

    func testTheRecognisersKnowKeelsOwnCommand() {
        XCTAssertTrue(MigrationRules.isSubagentCommand("\"\(bin)/keel-subagent.sh\" claude PreToolUse"))
        XCTAssertFalse(MigrationRules.isSubagentCommand("audit.sh"))
        XCTAssertTrue(FreezeRules.keelScriptNames.contains("keel-subagent.sh"))
    }

    func testTheCodexFileFollowsTheGuardAndAsk() {
        let guarded = CodexHooksEditor.addGuard(doc: [:], binDir: bin, allowWait: false)
        XCTAssertFalse(CodexHooksEditor.isManagedByKeel([:]))
        XCTAssertTrue(CodexHooksEditor.isManagedByKeel(guarded))
        let both = CodexHooksEditor.reconcilingSubagent(guarded, binDir: bin)
        XCTAssertTrue(SubagentHookEditor.hasCurrent(both, binDir: bin, tool: "codex"))
        let gone = CodexHooksEditor.reconcilingSubagent(CodexHooksEditor.removeGuard(doc: both), binDir: bin)
        XCTAssertFalse(SubagentHookEditor.hasAny(gone))
        let mine: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "bye.sh"]]]]]]
        XCTAssertTrue(NSDictionary(dictionary: CodexHooksEditor.reconcilingSubagent(mine, binDir: bin)).isEqual(to: mine),
                      "a file Keel does not manage is never given entries")
    }
}

final class SubagentFilesTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    /// Set in setUp: XCTest makes every test's instance before the run starts, so a `Date()` taken at init can be
    /// minutes old by the time the test runs.
    private var now = Date()

    override func setUpWithError() throws {
        try super.setUpWithError()
        now = Date()
        home = NSTemporaryDirectory() + "keel-subagent-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try paths.ensureSupportDirs()
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func put(_ name: String, _ text: String, age: TimeInterval = 0) {
        let path = paths.subagentsDir + "/" + name
        fm.createFile(atPath: path, contents: Data(text.utf8))
        if age > 0 { try? fm.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: path) }
    }

    private func json(sid: String = "s", aid: String = "a", last: TimeInterval = 0, pid: Int = 10, tfile: String = "") -> String {
        let t = Int(now.timeIntervalSince1970)
        let log = tfile.isEmpty ? "" : #","tfile":"\#(tfile)""#
        // Started 10 minutes before its last event: the parser never puts the last event before the start.
        let started = t - Int(last) - 600
        return #"{"v":1,"src":"claude","sid":"\#(sid)","aid":"\#(aid)","type":"Explore","pid":\#(pid),"gpid":0,"started":\#(started),"last":\#(t - Int(last)),"tool":"","tid":"","since":0,"cmd":""\#(log)}"#
    }

    func testTheFolderIsMadeWithTheSupportFolders() {
        XCTAssertTrue(fm.fileExists(atPath: paths.subagentsDir))
        XCTAssertTrue(paths.subagentsDir.hasSuffix("/Keel/subagents"))
        XCTAssertTrue(paths.subagentScript.hasSuffix("/Keel/bin/keel-subagent.sh"))
    }

    func testStateFilesAreReadAndTheRestIsTidied() {
        put("s.a.json", json())
        put("s.b.json", json(aid: "b", pid: 99))           // parent gone
        put("s.c.json", json(aid: "c", last: 25 * 3600))   // older than 24 h
        put("notes.txt", "x")
        put(".s.a.json.tmp", "half", age: 120)
        put("bad.json", "not json", age: 2 * 3600)
        let found = SubagentFiles(paths: paths).read(now: now, isAlive: { $0 == 10 })
        XCTAssertEqual(found.map { $0.agentId }, ["a"])
        XCTAssertFalse(fm.fileExists(atPath: paths.subagentsDir + "/s.b.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.subagentsDir + "/s.c.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.subagentsDir + "/notes.txt"))
        XCTAssertFalse(fm.fileExists(atPath: paths.subagentsDir + "/.s.a.json.tmp"))
        XCTAssertFalse(fm.fileExists(atPath: paths.subagentsDir + "/bad.json"))
        XCTAssertTrue(fm.fileExists(atPath: paths.subagentsDir + "/s.a.json"))
    }

    func testAnOversizedFileIsRefusedAndAnOldOneRemoved() {
        let filler: String = String(repeating: "x", count: SubagentParser.maxFileBytes)
        let padded: String = String(json().dropLast()) + #","pad":""# + filler + #""}"#
        put("big.json", padded, age: 2 * 3600)
        put("new.json", padded, age: 5)
        XCTAssertTrue(SubagentFiles(paths: paths).read(now: now, isAlive: { _ in true }).isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: paths.subagentsDir + "/big.json"))
        XCTAssertTrue(fm.fileExists(atPath: paths.subagentsDir + "/new.json"), "a fresh one may still be in the making")
    }

    func testAFreshHalfWrittenFileIsLeftAlone() {
        put("x.json", "{\"sid\":", age: 5)
        _ = SubagentFiles(paths: paths).read(now: now, isAlive: { _ in true })
        XCTAssertTrue(fm.fileExists(atPath: paths.subagentsDir + "/x.json"))
    }

    func testTheLogsModificationTimeIsFilled() throws {
        let log = home + "/agent-a.jsonl"
        fm.createFile(atPath: log, contents: Data("secret transcript text".utf8))
        let modified = now.addingTimeInterval(-120)
        try fm.setAttributes([.modificationDate: modified], ofItemAtPath: log)
        put("s.a.json", json(tfile: log))
        let found = SubagentFiles(paths: paths).read(now: now, isAlive: { _ in true })
        let got = try XCTUnwrap(found.first?.transcriptModifiedAt)
        XCTAssertEqual(got.timeIntervalSince1970, modified.timeIntervalSince1970, accuracy: 1)
    }

    func testAMissingFolderGivesNothing() throws {
        try fm.removeItem(atPath: paths.subagentsDir)
        XCTAssertTrue(SubagentFiles(paths: paths).read(now: now, isAlive: { _ in true }).isEmpty)
    }

    func testTheScriptIsInstalledExecutable() throws {
        try SubagentFiles.installScript(paths: paths)
        XCTAssertTrue(fm.isExecutableFile(atPath: paths.subagentScript))
        let text = try String(contentsOfFile: paths.subagentScript, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("#!/bin/sh"))
        XCTAssertEqual(KeelScripts.body(forName: KeelScripts.subagentName), KeelScripts.subagentScript)
    }

    func testTheScriptKeepsToItsPromises() {
        let text = KeelScripts.subagentScript
        XCTAssertTrue(text.contains("\"agent_id\""), "the fast exit looks for an agent id")
        XCTAssertFalse(text.contains("last_assistant_message"), "no output text is ever kept")
        XCTAssertFalse(text.contains("\"prompt\""), "no prompt is ever kept")
        XCTAssertFalse(text.contains("jq"), "no dependency on jq")
    }

    // MARK: Connect, Disconnect, refresh

    private func settingsPath(_ dir: String) -> String { dir + "/settings.json" }

    private func hooksOf(_ dir: String) -> [String: Any] {
        guard let data = fm.contents(atPath: settingsPath(dir)),
              let doc = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return doc
    }

    func testConnectAddsTheSubagentEntriesAndDisconnectRemovesThem() throws {
        let dir = home + "/.claude-work"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        fm.createFile(atPath: settingsPath(dir), contents: Data(#"{"model":"opus","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"audit.sh"}]}]}}"#.utf8))
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: dir)
        let connected = hooksOf(dir)
        XCTAssertTrue(SubagentHookEditor.hasCurrent(connected, binDir: paths.binDir, tool: "claude"))
        XCTAssertTrue(fm.isExecutableFile(atPath: paths.subagentScript))
        try integration.disconnect(profileDir: dir)
        let after = hooksOf(dir)
        XCTAssertFalse(SubagentHookEditor.hasAny(after))
        XCTAssertEqual(after["model"] as? String, "opus")
        let pre = ((after["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]) ?? []
        XCTAssertEqual(pre.count, 1, "the person's own hook stays")
    }

    func testRefreshAddsTheEntriesToAnOlderConnectedProfile() throws {
        let dir = home + "/.claude-old"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        fm.createFile(atPath: settingsPath(dir), contents: Data("{}".utf8))
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: dir)
        // As an older Keel left it: connected, with no subagent entries.
        let older = SubagentHookEditor.remove(doc: hooksOf(dir))
        let data = try JSONSerialization.data(withJSONObject: older)
        fm.createFile(atPath: settingsPath(dir), contents: data)
        XCTAssertFalse(SubagentHookEditor.hasAny(hooksOf(dir)))
        _ = try integration.refreshHooks(profileDir: dir)
        XCTAssertTrue(SubagentHookEditor.hasCurrent(hooksOf(dir), binDir: paths.binDir, tool: "claude"))
        XCTAssertFalse(try integration.refreshHooks(profileDir: dir), "nothing more to change")
    }

    func testRefreshNeverConnectsAProfile() throws {
        let dir = home + "/.claude-plain"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        fm.createFile(atPath: settingsPath(dir), contents: Data(#"{"model":"opus"}"#.utf8))
        _ = try ClaudeIntegration(paths: paths).refreshHooks(profileDir: dir)
        XCTAssertFalse(SubagentHookEditor.hasAny(hooksOf(dir)))
    }

    // MARK: Codex files

    func testCodexGuardBringsTheSubagentEntriesAndRemovingItTakesThemAway() throws {
        let codex = home + "/.codex"
        try fm.createDirectory(atPath: codex, withIntermediateDirectories: true)
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: codex)
        XCTAssertTrue(service.hasSubagent(codexHome: codex))
        XCTAssertFalse(try service.syncSubagent(codexHome: codex), "already in step")
        try service.removeGuard(codexHome: codex)
        XCTAssertFalse(fm.fileExists(atPath: codex + "/hooks.json"), "a file Keel made and emptied is deleted")
    }

    func testSyncAddsTheEntriesToAFileKeelAlreadyManages() throws {
        let codex = home + "/.codex"
        try fm.createDirectory(atPath: codex, withIntermediateDirectories: true)
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: codex)
        // As an older Keel left it: the guard only.
        let url = codex + "/hooks.json"
        let doc = (try JSONSerialization.jsonObject(with: try XCTUnwrap(fm.contents(atPath: url)))) as? [String: Any] ?? [:]
        fm.createFile(atPath: url, contents: try JSONSerialization.data(withJSONObject: SubagentHookEditor.remove(doc: doc)))
        XCTAssertFalse(service.hasSubagent(codexHome: codex))
        XCTAssertTrue(try service.syncSubagent(codexHome: codex))
        XCTAssertTrue(service.hasSubagent(codexHome: codex))
        XCTAssertFalse(fm.fileExists(atPath: url + ".keel-backup"), "no backup of a file Keel made")
        try service.removeGuard(codexHome: codex)
        XCTAssertFalse(fm.fileExists(atPath: url), "so it is still deleted when the guard goes")
    }

    func testSyncNeverCreatesOrChangesAFileKeelDoesNotManage() throws {
        let codex = home + "/.codex"
        try fm.createDirectory(atPath: codex, withIntermediateDirectories: true)
        let service = CodexHooksFile(paths: paths)
        XCTAssertFalse(try service.syncSubagent(codexHome: codex))
        XCTAssertFalse(fm.fileExists(atPath: codex + "/hooks.json"))
        let mine = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"bye.sh"}]}]}}"#
        fm.createFile(atPath: codex + "/hooks.json", contents: Data(mine.utf8))
        XCTAssertFalse(try service.syncSubagent(codexHome: codex))
        XCTAssertEqual(String(decoding: fm.contents(atPath: codex + "/hooks.json") ?? Data(), as: UTF8.self), mine)
    }
}

final class SubagentConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testDefaultsAreOnAndTenMinutes() throws {
        XCTAssertTrue(Config().notifyStuck)
        XCTAssertEqual(Config().stuckAfterMinutes, 10)
        let old = try decode("{}")
        XCTAssertTrue(old.notifyStuck, "an existing user gets it on")
        XCTAssertEqual(old.stuckAfterMinutes, 10)
    }

    func testValuesRoundTripAndSnapToAChoice() throws {
        let data = try JSONEncoder().encode(Config(notifyStuck: false, stuckAfterMinutes: 20))
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertFalse(back.notifyStuck)
        XCTAssertEqual(back.stuckAfterMinutes, 20)
        XCTAssertEqual(try decode(#"{"stuckAfterMinutes":14}"#).stuckAfterMinutes, 10)
        XCTAssertEqual(try decode(#"{"stuckAfterMinutes":99}"#).stuckAfterMinutes, 30)
        XCTAssertEqual(try decode(#"{"stuckAfterMinutes":-3}"#).stuckAfterMinutes, 5)
        XCTAssertEqual(Config(stuckAfterMinutes: 7).stuckAfterMinutes, 5)
    }

    func testWrongTypesFallBackWithoutLosingOtherSettings() throws {
        let odd = try decode(#"{"notifyStuck":"no","stuckAfterMinutes":"soon","notifyFinished":true}"#)
        XCTAssertTrue(odd.notifyStuck)
        XCTAssertEqual(odd.stuckAfterMinutes, 10)
        XCTAssertTrue(odd.notifyFinished)
    }
}

/// keel-subagent.sh run with /bin/sh against a throw-away HOME.
final class SubagentScriptTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-subagent-script-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try SubagentFiles.installScript(paths: paths)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    @discardableResult
    private func run(_ source: String, _ event: String, _ json: String) throws -> (output: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [paths.subagentScript, source, event]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(json.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        return (String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), process.terminationStatus)
    }

    private func files() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: paths.subagentsDir)) ?? []).sorted()
    }

    private func state(_ name: String) -> [String: Any]? {
        guard let data = fm.contents(atPath: paths.subagentsDir + "/" + name) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private let start = #"{"session_id":"S1","transcript_path":"/p/S1.jsonl","cwd":"/code/api","hook_event_name":"SubagentStart","agent_id":"ag1","agent_type":"general-purpose"}"#
    private func pre(_ tool: String, id: String, input: String) -> String {
        #"{"session_id":"S1","cwd":"/code/api","hook_event_name":"PreToolUse","agent_id":"ag1","agent_type":"general-purpose","tool_name":"\#(tool)","tool_use_id":"\#(id)","tool_input":\#(input)}"#
    }
    private func post(id: String) -> String {
        #"{"session_id":"S1","hook_event_name":"PostToolUse","agent_id":"ag1","tool_name":"Bash","tool_use_id":"\#(id)","tool_response":"SECRET OUTPUT"}"#
    }

    func testTheMainSessionsToolCallsLeaveNothing() throws {
        let r = try run("claude", "PreToolUse", #"{"session_id":"S1","tool_name":"Bash","tool_input":{"command":"ls"}}"#)
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "")
        XCTAssertEqual(files(), [])
    }

    func testAStartedSubagentIsTrackedThroughAToolAndForgottenOnStop() throws {
        try run("claude", "SubagentStart", start)
        XCTAssertEqual(files(), ["S1.ag1.json"])
        let begun = try XCTUnwrap(state("S1.ag1.json"))
        XCTAssertEqual(begun["aid"] as? String, "ag1")
        XCTAssertEqual(begun["type"] as? String, "general-purpose")
        XCTAssertEqual(begun["tfile"] as? String, "/p/S1/subagents/agent-ag1.jsonl")

        try run("claude", "PreToolUse", pre("Bash", id: "t1", input: #"{"command":"sleep 900"}"#))
        let running = try XCTUnwrap(state("S1.ag1.json"))
        XCTAssertEqual(running["tool"] as? String, "Bash")
        XCTAssertEqual(running["tid"] as? String, "t1")
        XCTAssertEqual(running["cmd"] as? String, "sleep 900")

        try run("claude", "PostToolUse", post(id: "other"))
        XCTAssertEqual(state("S1.ag1.json")?["tool"] as? String, "Bash", "another call's end does not clear it")
        try run("claude", "PostToolUse", post(id: "t1"))
        XCTAssertEqual(state("S1.ag1.json")?["tool"] as? String, "")

        try run("claude", "SubagentStop", #"{"session_id":"S1","agent_id":"ag1","last_assistant_message":"SECRET OUTPUT"}"#)
        XCTAssertEqual(files(), [])
    }

    func testAFailedToolEndsTheToolInFlight() throws {
        try run("claude", "SubagentStart", start)
        try run("claude", "PreToolUse", pre("Bash", id: "t1", input: #"{"command":"false"}"#))
        let failed = #"{"session_id":"S1","hook_event_name":"PostToolUseFailure","agent_id":"ag1","tool_name":"Bash","tool_use_id":"t1","error":"Exit code 1","is_interrupt":false}"#
        let r = try run("claude", "PostToolUseFailure", failed)
        XCTAssertEqual(r.output, "")
        XCTAssertEqual(state("S1.ag1.json")?["tool"] as? String, "")
        XCTAssertFalse(String(decoding: fm.contents(atPath: paths.subagentsDir + "/S1.ag1.json") ?? Data(), as: UTF8.self)
            .contains("Exit code"), "the error text is never kept")
    }

    func testTheLogPathNamesTheAgentOnce() throws {
        try run("claude", "SubagentStart", start.replacingOccurrences(of: "\"ag1\"", with: "\"agent-ag1\""))
        XCTAssertEqual(state("S1.agent-ag1.json")?["tfile"] as? String, "/p/S1/subagents/agent-ag1.jsonl")
    }

    func testNothingButTheAllowedFieldsIsEverWritten() throws {
        try run("claude", "SubagentStart", start)
        try run("claude", "PreToolUse", pre("Bash", id: "t1", input: #"{"command":"echo \"hi\"\nrm -rf x","description":"PRIVATE TEXT"}"#))
        let text = String(decoding: fm.contents(atPath: paths.subagentsDir + "/S1.ag1.json") ?? Data(), as: UTF8.self)
        XCTAssertFalse(text.contains("PRIVATE TEXT"))
        XCTAssertFalse(text.contains("\n\n"))
        XCTAssertNotNil(state("S1.ag1.json"), "the file stays valid JSON")
        let cmd = state("S1.ag1.json")?["cmd"] as? String ?? ""
        XCTAssertLessThanOrEqual(cmd.count, 80)
    }

    func testAToolEventForAnUnknownSubagentCreatesNothing() throws {
        try run("claude", "PreToolUse", pre("Bash", id: "t1", input: #"{"command":"ls"}"#))
        XCTAssertEqual(files(), [])
        try run("claude", "SubagentStart", start)
        try run("claude", "SubagentStop", #"{"session_id":"S1","agent_id":"ag1"}"#)
        try run("claude", "PostToolUse", post(id: "t1"))
        XCTAssertEqual(files(), [], "a late tool event after the stop leaves nothing")
    }

    func testCodexHasStartAndStopOnly() throws {
        try run("codex", "SubagentStart", start)
        XCTAssertEqual(files(), ["S1.ag1.json"])
        XCTAssertEqual(state("S1.ag1.json")?["src"] as? String, "codex")
        try run("codex", "PreToolUse", pre("Bash", id: "t1", input: #"{"command":"ls"}"#))
        XCTAssertEqual(state("S1.ag1.json")?["tool"] as? String, "")
        try run("codex", "SubagentStop", #"{"session_id":"S1","agent_id":"ag1"}"#)
        XCTAssertEqual(files(), [])
    }

    func testBadInputIsHarmless() throws {
        for (src, event, text) in [("claude", "Nope", start), ("other", "SubagentStart", start),
                                   ("claude", "SubagentStart", "not json"), ("claude", "SubagentStart", "")] {
            let r = try run(src, event, text)
            XCTAssertEqual(r.status, 0)
            XCTAssertEqual(r.output, "")
        }
        XCTAssertEqual(files(), [])
    }
}
