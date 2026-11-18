// ClaudeParsingTests.swift
// Unit tests for the status line parser, hook event parser and session state resolver.
import XCTest
@testable import KeelCore

final class ClaudeStatusParserTests: XCTestCase {
    private func parse(_ json: String) -> StatusSnapshot? {
        ClaudeStatusParser.parse(data: Data(json.utf8))
    }

    func testParsesFullPayload() {
        let json = """
        {"t":1700000000,"cfg":"/Users/me/.claude","payload":{"session_id":"abc",
         "workspace":{"current_dir":"/Users/me/code/app"},"model":{"display_name":"Opus"},
         "context_window":{"used_percentage":42.5},
         "rate_limits":{"five_hour":{"used_percentage":41,"resets_at":1700003600},
                        "seven_day":{"used_percentage":58,"resets_at":1700500000000}}}}
        """
        let s = parse(json)
        XCTAssertEqual(s?.sessionId, "abc")
        XCTAssertEqual(s?.cwd, "/Users/me/code/app")
        XCTAssertEqual(s?.model, "Opus")
        XCTAssertEqual(s?.contextPercent, 42.5)
        XCTAssertEqual(s?.configDir, "/Users/me/.claude")
        XCTAssertEqual(s?.fiveHour?.usedPercent, 41)
        XCTAssertEqual(s?.fiveHour?.resetsAt, Date(timeIntervalSince1970: 1_700_003_600))
        XCTAssertEqual(s?.weekly?.usedPercent, 58)
        // Milliseconds are converted to seconds.
        XCTAssertEqual(s?.weekly?.resetsAt, Date(timeIntervalSince1970: 1_700_500_000))
    }

    func testFallbackFieldNames() {
        let json = """
        {"t":1,"cfg":"/c","payload":{"session_id":"s","cwd":"/work",
         "context_window":{"used_percent":10},
         "rate_limits":{"five_hour":{"used_percent":5},"seven_day":{"utilization":7}}}}
        """
        let s = parse(json)
        XCTAssertEqual(s?.cwd, "/work")
        XCTAssertEqual(s?.contextPercent, 10)
        XCTAssertEqual(s?.fiveHour?.usedPercent, 5)
        XCTAssertNil(s?.fiveHour?.resetsAt)
        XCTAssertEqual(s?.weekly?.usedPercent, 7)
    }

    func testIsoDates() {
        XCTAssertEqual(ClaudeStatusParser.parseResetDate("2025-01-02T03:04:05Z"),
                       Date(timeIntervalSince1970: 1_735_787_045))
        let withFraction = ClaudeStatusParser.parseResetDate("2025-01-02T03:04:05.500Z")
        XCTAssertEqual(withFraction?.timeIntervalSince1970 ?? 0, 1_735_787_045.5, accuracy: 0.01)
        XCTAssertNil(ClaudeStatusParser.parseResetDate("not a date"))
        XCTAssertNil(ClaudeStatusParser.parseResetDate(nil))
    }

    func testPastResetCountsAsZero() {
        let now = Date()
        let past = LimitWindow(usedPercent: 80, resetsAt: now.addingTimeInterval(-60))
        XCTAssertTrue(past.hasReset(now: now))
        XCTAssertEqual(past.effectivePercent(now: now), 0)
        let future = LimitWindow(usedPercent: 80, resetsAt: now.addingTimeInterval(60))
        XCTAssertFalse(future.hasReset(now: now))
        XCTAssertEqual(future.effectivePercent(now: now), 80)
    }

    func testMissingSessionIdIsRejected() {
        XCTAssertNil(parse("{\"t\":1,\"cfg\":\"/c\",\"payload\":{}}"))
        XCTAssertNil(parse("not json"))
    }

    func testLimitsOrderDoesNotDependOnWhichProfileUpdatedLast() {
        let w = LimitWindow(usedPercent: 10, resetsAt: nil)
        func snap(_ dir: String, _ t: Double) -> StatusSnapshot {
            StatusSnapshot(sessionId: dir, cwd: nil, model: nil, contextPercent: nil, fiveHour: w, weekly: nil,
                           capturedAt: Date(timeIntervalSince1970: t), configDir: dir)
        }
        let a = ClaudeStatusParser.limits(from: [snap("/a", 100), snap("/b", 200)])
        let b = ClaudeStatusParser.limits(from: [snap("/a", 300), snap("/b", 200)])
        XCTAssertEqual(a.map { $0.profileDir }, ["/a", "/b"])
        XCTAssertEqual(b.map { $0.profileDir }, ["/a", "/b"])
    }

    func testMissingTimestampUsesTheGivenNow() {
        let at = Date(timeIntervalSince1970: 77)
        let json = #"{"cfg":"/c","payload":{"session_id":"abc"}}"#
        XCTAssertEqual(ClaudeStatusParser.parse(data: Data(json.utf8), now: at)?.capturedAt, at)
    }

    func testBrokenUtf8IsRepairedInsteadOfDropped() {
        // A shell `cut` can slice a multi-byte character; the bytes are then not valid UTF-8.
        var bytes = Array(#"{"t":1,"cfg":"/c","payload":{"session_id":"abc","cwd":"/x/"#.utf8)
        bytes.append(0xC3)   // the first half of a two-byte character, then the string ends
        bytes.append(contentsOf: Array(#""}}"#.utf8))
        let s = ClaudeStatusParser.parse(data: Data(bytes))
        XCTAssertEqual(s?.sessionId, "abc")
        let e = HookEventParser.parse(data: Data(bytes))
        XCTAssertNil(e)   // no "event" field, but parsing must not crash
    }

    func testLimitsPickLatestSnapshotWithLimitsPerProfile() {
        let w = LimitWindow(usedPercent: 10, resetsAt: nil)
        let older = StatusSnapshot(sessionId: "a", cwd: nil, model: nil, contextPercent: nil, fiveHour: w, weekly: nil,
                                   capturedAt: Date(timeIntervalSince1970: 100), configDir: "/p1")
        let newer = StatusSnapshot(sessionId: "b", cwd: nil, model: nil, contextPercent: nil, fiveHour: nil,
                                   weekly: LimitWindow(usedPercent: 20, resetsAt: nil),
                                   capturedAt: Date(timeIntervalSince1970: 200), configDir: "/p1")
        let noLimits = StatusSnapshot(sessionId: "c", cwd: nil, model: nil, contextPercent: nil, fiveHour: nil, weekly: nil,
                                      capturedAt: Date(timeIntervalSince1970: 300), configDir: "/p1")
        let other = StatusSnapshot(sessionId: "d", cwd: nil, model: nil, contextPercent: nil, fiveHour: w, weekly: nil,
                                   capturedAt: Date(timeIntervalSince1970: 150), configDir: "/p2")
        let limits = ClaudeStatusParser.limits(from: [older, newer, noLimits, other])
        XCTAssertEqual(limits.count, 2)
        XCTAssertEqual(limits[0].profileDir, "/p1")       // sorted by profile folder, not by freshness
        XCTAssertEqual(limits[0].weekly?.usedPercent, 20)
        XCTAssertEqual(limits[1].profileDir, "/p2")
    }

    /// Each Claude Code process writes the numbers of its own last reply: with two sessions, the one that redrew last
    /// can show an older, lower percent. Within one window the highest percent is the truth.
    func testLimitsTakeTheHighestPercentOfOneWindowAcrossSessions() {
        let reset = Date(timeIntervalSince1970: 10_000)
        func snap(_ id: String, _ five: Double, resets: Date, at t: Double, week: Double = 40) -> StatusSnapshot {
            StatusSnapshot(sessionId: id, cwd: nil, model: nil, contextPercent: nil,
                           fiveHour: LimitWindow(usedPercent: five, resetsAt: resets),
                           weekly: LimitWindow(usedPercent: week, resetsAt: Date(timeIntervalSince1970: 500_000)),
                           capturedAt: Date(timeIntervalSince1970: t), configDir: "/p")
        }
        // b saw 62% a minute ago; a redraws now with the 61% of its own last reply (its reset time a minute off).
        let merged = ClaudeStatusParser.limits(from: [snap("b", 62, resets: reset, at: 100, week: 41),
                                                      snap("a", 61, resets: reset.addingTimeInterval(60), at: 160)])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].fiveHour?.usedPercent, 62)
        XCTAssertEqual(merged[0].fiveHour?.resetsAt, reset.addingTimeInterval(60), "the newest reading's reset time")
        XCTAssertEqual(merged[0].weekly?.usedPercent, 41)
        XCTAssertEqual(merged[0].asOf, Date(timeIntervalSince1970: 160), "the newest time")

        // A reading of the window before a reset never raises the new one.
        let before = snap("c", 95, resets: Date(timeIntervalSince1970: 5_000), at: 90)
        XCTAssertEqual(ClaudeStatusParser.limits(from: [before, snap("a", 3, resets: reset, at: 160)]).first?.fiveHour?.usedPercent, 3)

        // The newest reading still shows the old window while another session already saw the new one: the new one.
        let stale = snap("c", 95, resets: Date(timeIntervalSince1970: 5_000), at: 200)
        let picked = ClaudeStatusParser.limits(from: [stale, snap("a", 3, resets: reset, at: 160)]).first
        XCTAssertEqual(picked?.fiveHour?.usedPercent, 3)
        XCTAssertEqual(picked?.fiveHour?.resetsAt, reset)
    }
}

final class HookEventParserTests: XCTestCase {
    func testParsesNotification() {
        let json = """
        {"t":1700000000,"event":"Notification","cfg":"/Users/me/.claude-work",
         "payload":{"session_id":"abc","cwd":"/code/app","message":"Claude needs your permission"}}
        """
        let e = HookEventParser.parse(data: Data(json.utf8))
        XCTAssertEqual(e?.name, "Notification")
        XCTAssertEqual(e?.sessionId, "abc")
        XCTAssertEqual(e?.cwd, "/code/app")
        XCTAssertEqual(e?.message, "Claude needs your permission")
        XCTAssertEqual(e?.configDir, "/Users/me/.claude-work")
        XCTAssertEqual(e?.time, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testReadsNotificationType() {
        let json = #"""
        {"t":1700000000,"event":"Notification","cfg":"/c","pid":10,"gpid":9,
         "payload":{"session_id":"abc","cwd":"/code/app","message":"Claude is waiting for your input","notification_type":"idle_prompt"}}
        """#
        XCTAssertEqual(HookEventParser.parse(data: Data(json.utf8))?.notificationType, "idle_prompt")
    }

    func testMissingOrEmptyNotificationTypeIsNil() {
        let old = #"{"t":1,"event":"Notification","payload":{"session_id":"abc","message":"hi"}}"#
        XCTAssertNil(HookEventParser.parse(data: Data(old.utf8))?.notificationType)
        let empty = #"{"t":1,"event":"Stop","payload":{"session_id":"abc","notification_type":""}}"#
        XCTAssertNil(HookEventParser.parse(data: Data(empty.utf8))?.notificationType)
    }

    func testMissingTimestampUsesTheGivenNow() {
        let at = Date(timeIntervalSince1970: 42)
        let json = #"{"event":"Stop","payload":{"session_id":"abc"}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(json.utf8), now: at)?.time, at)
    }

    func testHookScriptSavesNotificationType() {
        // The field name here must match what HookEventParser reads (and what the launch cleanup keeps).
        XCTAssertTrue(KeelScripts.hook.contains("notification_type"))
    }

    func testBothScriptsEscapeTheConfigFolderBeforeWritingJson() {
        for script in [KeelScripts.hook, KeelScripts.statusLine] {
            XCTAssertTrue(script.contains("cfgj="))
            XCTAssertFalse(script.contains("\"$cfg\" \"${PPID"), "the raw folder name must not go into the JSON")
        }
        // A cut message must not end in half a \uXXXX escape.
        XCTAssertTrue(KeelScripts.hook.contains("\\u[0-9a-fA-F]"))
    }

    func testRejectsMissingFields() {
        XCTAssertNil(HookEventParser.parse(data: Data("{\"t\":1,\"payload\":{\"session_id\":\"x\"}}".utf8)))
        XCTAssertNil(HookEventParser.parse(data: Data("{\"event\":\"Stop\",\"payload\":{}}".utf8)))
        XCTAssertNil(HookEventParser.parse(data: Data("garbage".utf8)))
    }
}

final class SessionStateResolverTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private var started: Date { now.addingTimeInterval(-3_600) }

    private func event(_ name: String, ageSeconds: TimeInterval, message: String? = nil,
                       type: String? = nil) -> SessionEvent {
        SessionEvent(name: name, sessionId: "s", cwd: "/c", message: message,
                     time: now.addingTimeInterval(-ageSeconds), notificationType: type)
    }

    func testNotificationMeansNeedsYou() {
        let status = SessionStateResolver.resolve(event: event("Notification", ageSeconds: 30, message: "Allow Bash?"),
                                                  processStart: started, cpuPercent: 0, now: now)
        XCTAssertEqual(status, .needsYou("Allow Bash?"))
    }

    func testNotificationWithoutMessage() {
        let status = SessionStateResolver.resolve(event: event("Notification", ageSeconds: 30),
                                                  processStart: started, cpuPercent: 0, now: now)
        XCTAssertEqual(status, .needsYou("Waiting for you"))
    }

    func testRecentPromptOrToolMeansWorking() {
        XCTAssertEqual(SessionStateResolver.resolve(event: event("UserPromptSubmit", ageSeconds: 60),
                                                    processStart: started, cpuPercent: 0, now: now), .working)
        XCTAssertEqual(SessionStateResolver.resolve(event: event("PostToolUse", ageSeconds: 4 * 60),
                                                    processStart: started, cpuPercent: 0, now: now), .working)
    }

    func testInterruptedTurnStopsCountingAsWorkingAfterFiveMinutes() {
        // Esc fires no Stop hook: the last event is a prompt or tool, and nothing is busy any more.
        for name in ["UserPromptSubmit", "PreToolUse", "PostToolUse"] {
            XCTAssertEqual(SessionStateResolver.resolve(event: event(name, ageSeconds: 6 * 60),
                                                        processStart: started, cpuPercent: 0, now: now), .idle)
        }
        // Busy CPU long ago does not keep it alive either.
        XCTAssertEqual(SessionStateResolver.resolve(event: event("PostToolUse", ageSeconds: 14 * 60),
                                                    processStart: started, cpuPercent: 0,
                                                    lastBusy: now.addingTimeInterval(-6 * 60), now: now), .idle)
    }

    func testALongQuietModelCallWithRecentCpuStaysWorking() {
        // 14 minutes since the last tool, but the turn's CPU showed life two minutes ago.
        XCTAssertEqual(SessionStateResolver.resolve(event: event("PostToolUse", ageSeconds: 14 * 60),
                                                    processStart: started, cpuPercent: 0,
                                                    lastBusy: now.addingTimeInterval(-2 * 60), now: now), .working)
    }

    func testAnApprovedPromptIsWorkingOnceSomethingStarted() {
        let ask = event("Notification", ageSeconds: 60, message: "Claude needs your permission to use Bash",
                        type: "permission_prompt")
        XCTAssertEqual(SessionStateResolver.resolve(event: ask, processStart: started, cpuPercent: 0,
                                                    toolStartedAfterPrompt: true, now: now), .working)
        let r = SessionStateResolver.resolveDetailed(event: ask, processStart: started, cpuPercent: 0,
                                                     toolStartedAfterPrompt: true, now: now)
        XCTAssertNil(r.since)   // the status no longer comes from the event
    }

    func testAPendingPromptStaysNeedsYou() {
        let ask = event("Notification", ageSeconds: 60, message: "Allow Bash?", type: "permission_prompt")
        XCTAssertEqual(SessionStateResolver.resolve(event: ask, processStart: started, cpuPercent: 0,
                                                    toolStartedAfterPrompt: false, now: now), .needsYou("Allow Bash?"))
    }

    func testTheIdlePromptIsStillIdleWhateverStarted() {
        let idle = event("Notification", ageSeconds: 60, message: "Claude is waiting for your input", type: "idle_prompt")
        XCTAssertEqual(SessionStateResolver.resolve(event: idle, processStart: started, cpuPercent: 0,
                                                    toolStartedAfterPrompt: true, now: now), .idle)
    }

    func testPermissionPromptMeansNeedsYou() {
        let e = event("Notification", ageSeconds: 30, message: "Claude needs your permission to use Bash",
                      type: "permission_prompt")
        XCTAssertEqual(SessionStateResolver.resolve(event: e, processStart: started, cpuPercent: 0, now: now),
                       .needsYou("Claude needs your permission to use Bash"))
    }

    func testUnknownNotificationTypeMeansNeedsYou() {
        // Safety first: an unknown kind is treated as a real prompt, never hidden.
        let e = event("Notification", ageSeconds: 30, message: "Pick one", type: "elicitation_dialog")
        XCTAssertEqual(SessionStateResolver.resolve(event: e, processStart: started, cpuPercent: 0, now: now),
                       .needsYou("Pick one"))
        let odd = event("Notification", ageSeconds: 30, message: "Something", type: "brand_new_kind")
        XCTAssertTrue(SessionStateResolver.resolve(event: odd, processStart: started, cpuPercent: 0, now: now).isNeedsYou)
    }

    func testIdlePromptMeansIdle() {
        let e = event("Notification", ageSeconds: 30, message: "Claude is waiting for your input", type: "idle_prompt")
        XCTAssertEqual(SessionStateResolver.resolve(event: e, processStart: started, cpuPercent: 0, now: now), .idle)
        let auth = event("Notification", ageSeconds: 30, message: "Signed in", type: "auth_success")
        XCTAssertEqual(SessionStateResolver.resolve(event: auth, processStart: started, cpuPercent: 0, now: now), .idle)
    }

    func testIdleTextFallbackForOlderClaudeVersions() {
        // No notification_type: the message text is the only clue.
        let e = event("Notification", ageSeconds: 30, message: "Claude is waiting for your input")
        XCTAssertEqual(SessionStateResolver.resolve(event: e, processStart: started, cpuPercent: 0, now: now), .idle)
        // A typed notification is never overruled by its text.
        let typed = event("Notification", ageSeconds: 30, message: "Claude is waiting for your input",
                          type: "permission_prompt")
        XCTAssertTrue(SessionStateResolver.resolve(event: typed, processStart: started, cpuPercent: 0, now: now).isNeedsYou)
    }

    func testStatusSinceIsTheEventTimeForEventStatuses() {
        let e = event("Notification", ageSeconds: 30, message: "Allow?", type: "permission_prompt")
        let r = SessionStateResolver.resolveDetailed(event: e, processStart: started, cpuPercent: 0, now: now)
        XCTAssertEqual(r.since, e.time)
        let cpu = SessionStateResolver.resolveDetailed(event: nil, processStart: started, cpuPercent: 50, now: now)
        XCTAssertEqual(cpu.status, .working)
        XCTAssertNil(cpu.since)
    }

    func testOldWorkingEventFallsBackToCpu() {
        // A 20 minute test run: the last event is old, but the tree is still burning CPU.
        XCTAssertEqual(SessionStateResolver.resolve(event: event("PostToolUse", ageSeconds: 16 * 60),
                                                    processStart: started, cpuPercent: 50, now: now), .working)
    }

    func testOldWorkingEventWithQuietCpuMeansIdle() {
        // An interrupted turn (no Stop hook fires): old event, no CPU, nothing busy lately.
        XCTAssertEqual(SessionStateResolver.resolve(event: event("PostToolUse", ageSeconds: 16 * 60),
                                                    processStart: started, cpuPercent: 0, now: now), .idle)
        XCTAssertEqual(SessionStateResolver.resolve(event: event("UserPromptSubmit", ageSeconds: 16 * 60),
                                                    processStart: started, cpuPercent: 0,
                                                    lastBusy: now.addingTimeInterval(-30), now: now), .working)
    }

    func testStopAndSessionEventsMeanIdle() {
        for name in ["Stop", "SessionEnd", "SessionStart", "StopFailure"] {
            XCTAssertEqual(SessionStateResolver.resolve(event: event(name, ageSeconds: 10),
                                                        processStart: started, cpuPercent: 80, now: now), .idle)
        }
    }

    func testEventBeforeProcessStartIsIgnored() {
        let old = event("Notification", ageSeconds: 7_200)   // older than the process
        XCTAssertEqual(SessionStateResolver.resolve(event: old, processStart: started, cpuPercent: 0, now: now), .idle)
    }

    func testCpuFallback() {
        XCTAssertEqual(SessionStateResolver.resolve(event: nil, processStart: started, cpuPercent: 12, now: now), .working)
        XCTAssertEqual(SessionStateResolver.resolve(event: nil, processStart: started, cpuPercent: 1, now: now), .idle)
    }
}

final class SessionStabilityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func agent(pid: Int32, cpu: Double, cwd: String = "/w/dunder") -> AgentSession {
        AgentSession(pid: pid, startSec: 999_000, kind: .claudeCode, cwd: cwd, configDir: nil,
                     rootBytes: 0, totalBytes: 0, cpuPercent: cpu, mcpChildren: [],
                     helperCount: 0, helperBytes: 0)
    }

    func testQuietGapKeepsWorking() {
        let busy = now.addingTimeInterval(-30)
        XCTAssertEqual(SessionStateResolver.resolve(event: nil, processStart: .distantPast, cpuPercent: 0,
                                                    lastBusy: busy, now: now), .working)
        let longAgo = now.addingTimeInterval(-(SessionStateResolver.quietHold + 1))
        XCTAssertEqual(SessionStateResolver.resolve(event: nil, processStart: .distantPast, cpuPercent: 0,
                                                    lastBusy: longAgo, now: now), .idle)
    }

    func testActivityRemembersAndPrunes() {
        let a = agent(pid: 10, cpu: 20)
        var map = SessionActivity.update(previous: [:], agents: [a], now: now)
        XCTAssertEqual(map[SessionActivity.key(pid: 10, startSec: 999_000)], now)
        // Quiet tick: the last busy time is kept.
        map = SessionActivity.update(previous: map, agents: [agent(pid: 10, cpu: 0)], now: now.addingTimeInterval(2))
        XCTAssertEqual(map[SessionActivity.key(pid: 10, startSec: 999_000)], now)
        // Session gone: dropped.
        XCTAssertTrue(SessionActivity.update(previous: map, agents: [], now: now).isEmpty)
    }

    func testEventsWithPidsOnlyMatchTheirOwnSession() {
        let one = agent(pid: 100, cpu: 0)
        let two = agent(pid: 200, cpu: 0)
        let prompt = SessionEvent(name: "UserPromptSubmit", sessionId: "a", cwd: "/w/dunder", message: nil,
                                  time: now.addingTimeInterval(-5), pids: [555, 100])
        let result = SessionAssembler.assemble(agents: [one, two], statuses: [], events: [prompt],
                                               defaultConfigDir: "/h/.claude", now: now)
        XCTAssertEqual(result.first { $0.pid == 100 }?.status, .working)
        XCTAssertEqual(result.first { $0.pid == 200 }?.status, .idle)
    }

    func testEventsWithoutPidsAreIgnoredWhenFolderIsShared() {
        let old = SessionEvent(name: "UserPromptSubmit", sessionId: "a", cwd: "/w/dunder", message: nil,
                               time: now.addingTimeInterval(-5))
        let shared = SessionAssembler.assemble(agents: [agent(pid: 1_00, cpu: 0), agent(pid: 2_00, cpu: 0)],
                                               statuses: [], events: [old], defaultConfigDir: "/h/.claude", now: now)
        XCTAssertTrue(shared.allSatisfy { $0.status == .idle })
        let alone = SessionAssembler.assemble(agents: [agent(pid: 100, cpu: 0)], statuses: [], events: [old],
                                              defaultConfigDir: "/h/.claude", now: now)
        XCTAssertEqual(alone.first?.status, .working)
    }

    func testAssemblerUsesWorkCpuAndSetsStatusSince() {
        // Tree CPU is high (a polling MCP server), work CPU is not: the session is idle.
        var noisy = agent(pid: 100, cpu: 40)
        noisy.workCpuPercent = 0
        XCTAssertEqual(SessionAssembler.assemble(agents: [noisy], statuses: [], events: [],
                                                 defaultConfigDir: "/h/.claude", now: now).first?.status, .idle)
        var busy = agent(pid: 100, cpu: 0)
        busy.workCpuPercent = 30
        XCTAssertEqual(SessionAssembler.assemble(agents: [busy], statuses: [], events: [],
                                                 defaultConfigDir: "/h/.claude", now: now).first?.status, .working)

        let ask = SessionEvent(name: "Notification", sessionId: "a", cwd: "/w/dunder", message: "Allow Bash?",
                               time: now.addingTimeInterval(-5), pids: [100], notificationType: "permission_prompt")
        let result = SessionAssembler.assemble(agents: [agent(pid: 100, cpu: 0)], statuses: [], events: [ask],
                                               defaultConfigDir: "/h/.claude", now: now)
        XCTAssertEqual(result.first?.status, .needsYou("Allow Bash?"))
        XCTAssertEqual(result.first?.statusSince, ask.time)
    }

    func testActivityUsesWorkCpu() {
        var a = agent(pid: 10, cpu: 90)
        a.workCpuPercent = 0
        XCTAssertTrue(SessionActivity.update(previous: [:], agents: [a], now: now).isEmpty)
    }

    func testWorkCpuDefaultsToTreeCpu() {
        XCTAssertEqual(agent(pid: 1, cpu: 33).workCpuPercent, 33)
    }

    // A long tool run: the helper process is older than the 30 minute "work CPU" limit, so
    // workCpuPercent is 0, but turnCpuPercent still sees it.
    private func longToolAgent() -> AgentSession {
        var a = agent(pid: 100, cpu: 50)
        a.startSec = 990_000
        a.workCpuPercent = 0
        a.turnCpuPercent = 50
        return a
    }

    private func event(_ name: String, minutesAgo: Double) -> SessionEvent {
        SessionEvent(name: name, sessionId: "a", cwd: "/w/dunder", message: nil,
                     time: now.addingTimeInterval(-minutesAgo * 60), pids: [100])
    }

    func testLongToolInsideATurnStaysWorking() {
        let turnBusy = [SessionActivity.key(pid: 100, startSec: 990_000): now]
        let result = SessionAssembler.assemble(agents: [longToolAgent()], statuses: [],
                                               events: [event("PostToolUse", minutesAgo: 20)],
                                               defaultConfigDir: "/h/.claude", lastTurnBusy: turnBusy, now: now)
        XCTAssertEqual(result.first?.status, .working)
    }

    func testLongToolWithoutAnEventIsStillIdle() {
        let result = SessionAssembler.assemble(agents: [longToolAgent()], statuses: [], events: [],
                                               defaultConfigDir: "/h/.claude", now: now)
        XCTAssertEqual(result.first?.status, .idle)
    }

    func testLongToolAfterStopIsIdle() {
        let result = SessionAssembler.assemble(agents: [longToolAgent()], statuses: [],
                                               events: [event("Stop", minutesAgo: 20)],
                                               defaultConfigDir: "/h/.claude", now: now)
        XCTAssertEqual(result.first?.status, .idle)
    }

    func testTurnActivityMapUsesTurnCpu() {
        let a = longToolAgent()
        XCTAssertTrue(SessionActivity.update(previous: [:], agents: [a], now: now).isEmpty)
        let map = SessionActivity.update(previous: [:], agents: [a], now: now, cpu: { $0.turnCpuPercent })
        XCTAssertEqual(map[SessionActivity.key(pid: 100, startSec: 990_000)], now)
    }

    func testTurnCpuDefaultsToWorkCpu() {
        var a = AgentSession(pid: 1, startSec: 1, kind: .claudeCode, cwd: nil, configDir: nil,
                             rootBytes: 0, totalBytes: 0, cpuPercent: 40, mcpChildren: [],
                             helperCount: 0, helperBytes: 0, workCpuPercent: 5)
        XCTAssertEqual(a.turnCpuPercent, 5)
        a = AgentSession(pid: 1, startSec: 1, kind: .claudeCode, cwd: nil, configDir: nil,
                         rootBytes: 0, totalBytes: 0, cpuPercent: 40, mcpChildren: [],
                         helperCount: 0, helperBytes: 0)
        XCTAssertEqual(a.turnCpuPercent, 40)
    }

    // MARK: - A prompt that was approved (no hook fires on approval)

    private func child(pid: Int32, startSec: UInt64, tag: MemberTag = .process, name: String = "bash",
                       command: String = "", zombie: Bool = false) -> ProcMember {
        ProcMember(pid: pid, ppid: 100, parentName: "claude", startSec: startSec, name: name,
                   shortCommand: command, footprint: 1_000_000, cpuPercent: 0, uptimeSeconds: 10,
                   tag: tag, isZombie: zombie)
    }

    /// A session whose newest event is a permission prompt shown `promptAge` seconds before `now`.
    private func promptedSession(promptAge: TimeInterval, members: [ProcMember],
                                 turnBusy: Date? = nil) -> AgentSession? {
        var a = agent(pid: 100, cpu: 0)
        a.members = members
        let ask = SessionEvent(name: "Notification", sessionId: "a", cwd: "/w/dunder", message: "Allow Bash?",
                               time: now.addingTimeInterval(-promptAge), pids: [100],
                               notificationType: "permission_prompt")
        var busy: [String: Date] = [:]
        if let turnBusy = turnBusy { busy[SessionActivity.key(pid: 100, startSec: 999_000)] = turnBusy }
        return SessionAssembler.assemble(agents: [a], statuses: [], events: [ask],
                                         defaultConfigDir: "/h/.claude", lastTurnBusy: busy, now: now).first
    }

    func testACommandStartedAfterThePromptMeansItWasApproved() {
        let promptAt = UInt64(now.timeIntervalSince1970) - 60
        let session = promptedSession(promptAge: 60, members: [child(pid: 300, startSec: promptAt + 5)])
        XCTAssertEqual(session?.status, .working)
    }

    func testNothingNewMeansThePromptIsStillPending() {
        let promptAt = UInt64(now.timeIntervalSince1970) - 60
        let session = promptedSession(promptAge: 60, members: [child(pid: 300, startSec: promptAt - 500)])
        XCTAssertEqual(session?.status, .needsYou("Allow Bash?"))
        XCTAssertEqual(promptedSession(promptAge: 60, members: [])?.status, .needsYou("Allow Bash?"))
    }

    func testAProcessThatStartedWithTheHookDoesNotCountAsApproval() {
        let promptAt = UInt64(now.timeIntervalSince1970) - 60
        let atTheSameTime = promptedSession(promptAge: 60, members: [child(pid: 300, startSec: promptAt + 1)])
        XCTAssertEqual(atTheSameTime?.status, .needsYou("Allow Bash?"))
    }

    func testAnMcpServerOrZombieStartedLaterDoesNotCountAsApproval() {
        let promptAt = UInt64(now.timeIntervalSince1970) - 60
        let mcp = child(pid: 300, startSec: promptAt + 10, tag: .mcp, name: "node")
        let zombie = child(pid: 301, startSec: promptAt + 10, tag: .zombie, zombie: true)
        XCTAssertEqual(promptedSession(promptAge: 60, members: [mcp, zombie])?.status, .needsYou("Allow Bash?"))
    }

    func testTendsOwnScriptsDoNotCountAsApproval() {
        let promptAt = UInt64(now.timeIntervalSince1970) - 60
        let hook = child(pid: 300, startSec: promptAt + 10, command: "/bin/sh /x/Keel/bin/keel-statusline.sh")
        XCTAssertEqual(promptedSession(promptAge: 60, members: [hook])?.status, .needsYou("Allow Bash?"))
    }

    func testBusyCpuAfterThePromptMeansItWasApproved() {
        let busyAfter = now.addingTimeInterval(-10)
        XCTAssertEqual(promptedSession(promptAge: 60, members: [], turnBusy: busyAfter)?.status, .working)
    }

    func testBusyCpuBeforeThePromptOrLongAgoDoesNotCount() {
        // Busy 20 s ago, but the prompt came 15 s ago: that CPU was before the prompt.
        XCTAssertEqual(promptedSession(promptAge: 15, members: [],
                                       turnBusy: now.addingTimeInterval(-20))?.status, .needsYou("Allow Bash?"))
        // After the prompt, but more than a minute ago: the command has finished or stalled.
        XCTAssertEqual(promptedSession(promptAge: 300, members: [],
                                       turnBusy: now.addingTimeInterval(-120))?.status, .needsYou("Allow Bash?"))
    }

    func testHookParserReadsPids() {
        let json = #"{"t":1,"event":"Stop","pid":4321,"gpid":0,"payload":{"session_id":"x"}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(json.utf8))?.pids, [4321])
    }
}

final class BrokenNumberTests: XCTestCase {
    func testNonFiniteNumbersAreIgnored() {
        // Turned into an Int later, these would crash the app on every tick.
        XCTAssertNil(ClaudeStatusParser.number("nan"))
        XCTAssertNil(ClaudeStatusParser.number("inf"))
        XCTAssertNil(ClaudeStatusParser.number("1e999"))
        XCTAssertEqual(ClaudeStatusParser.number("42.5"), 42.5)
        XCTAssertEqual(ClaudeStatusParser.number(NSNumber(value: 7)), 7)
    }

    func testAnAbsurdResetTimeIsDropped() {
        XCTAssertNil(ClaudeStatusParser.parseResetDate("1e300"))
        XCTAssertNil(ClaudeStatusParser.parseResetDate(Double.infinity))
        XCTAssertEqual(ClaudeStatusParser.parseResetDate(1_800_000_000)?.timeIntervalSince1970, 1_800_000_000)
        XCTAssertEqual(ClaudeStatusParser.parseResetDate(1_800_000_000_000)?.timeIntervalSince1970, 1_800_000_000)
    }
}
