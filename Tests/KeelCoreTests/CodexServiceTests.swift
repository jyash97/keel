// CodexServiceTests.swift
// Unit tests for how a terminal Codex session served by the Codex background service is tied to its
// conversation and its commands: the first line of a rollout (CodexRolloutMeta), the pairing of sessions
// and conversations (CodexThreadMatcher), the list of what the service holds open (CodexServiceIndex),
// the two environment variables of a command (CodexCommandProbe) and the rule that says whether the
// command of a waiting call runs (CodexCommandRules).
import XCTest
@testable import KeelCore

private let base: UInt64 = 1_800_000_000

private func at(_ offset: Double) -> Date {
    Date(timeIntervalSince1970: Double(base) + offset)
}

// MARK: - The first line of a rollout

final class CodexRolloutMetaTests: XCTestCase {
    private func parse(_ json: String, file: String = "/h/.codex/sessions/2026/05/17/x.jsonl") -> CodexRolloutMeta? {
        CodexRolloutMeta.parse(firstLine: Data(json.utf8), fileName: file)
    }

    func testReadsTheFactsOfASessionMeta() {
        let line = """
        {"timestamp":"2026-05-17T10:00:01.000Z","type":"session_meta","payload":{"id":"0199A213-81C0-7800-8AA1-BBAB2A035A53","timestamp":"2026-05-17T10:00:00.500Z","cwd":"/Users/me/dunder","instructions":"SECRET"}}
        """
        let meta = parse(line)
        XCTAssertEqual(meta?.threadId, "0199a213-81c0-7800-8aa1-bbab2a035a53")
        XCTAssertEqual(meta?.cwd, "/Users/me/dunder")
        XCTAssertEqual(meta?.startedAt, CodexTurnRules.parseTime("2026-05-17T10:00:00.500Z"))
        XCTAssertEqual(meta?.isSubAgent, false)
        XCTAssertNil(meta?.forkedFrom)
    }

    func testAForkNamesItsParent() {
        let line = "{\"type\":\"session_meta\",\"payload\":{\"id\":\"b\",\"forked_from_id\":\"AAA\",\"cwd\":\"/w\"}}"
        XCTAssertEqual(parse(line)?.forkedFrom, "aaa")
    }

    func testSubAgentsAreRecognisedInEveryWayCodexWritesThem() {
        let shapes = [
            "\"parent_thread_id\":\"p\"",
            "\"agent_path\":\"/root/a\"",
            "\"source\":{\"subagent\":{\"thread_spawn\":{\"parent_thread_id\":\"p\"}}}",
            "\"source\":\"subagent\"",
            "\"thread_source\":\"sub_agent\""
        ]
        for shape in shapes {
            let line = "{\"type\":\"session_meta\",\"payload\":{\"id\":\"s\",\"cwd\":\"/w\",\(shape)}}"
            XCTAssertEqual(parse(line)?.isSubAgent, true, shape)
        }
        let plain = "{\"type\":\"session_meta\",\"payload\":{\"id\":\"s\",\"cwd\":\"/w\",\"source\":\"cli\"}}"
        XCTAssertEqual(parse(plain)?.isSubAgent, false)
    }

    func testTheFileNameIsTheFallbackForIdAndTime() {
        let name = "/h/.codex/sessions/2026/05/17/rollout-2026-05-17T10-00-01-0199A213-81C0-7800-8AA1-BBAB2A035A53.jsonl"
        let meta = parse("{\"type\":\"session_meta\",\"payload\":{\"cwd\":\"/w\"}}", file: name)
        XCTAssertEqual(meta?.threadId, "0199a213-81c0-7800-8aa1-bbab2a035a53")
        XCTAssertNotNil(meta?.startedAt)
        let named = CodexRolloutMeta.parseFileName(name)
        XCTAssertEqual(named.threadId, "0199a213-81c0-7800-8aa1-bbab2a035a53")
    }

    func testOtherLinesAreNotAMeta() {
        XCTAssertNil(parse("{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}"))
        XCTAssertNil(parse("not json"))
        XCTAssertNil(parse(""))
    }

    func testOverlongValuesAreCut() {
        let long = String(repeating: "x", count: 5_000)
        let meta = parse("{\"type\":\"session_meta\",\"payload\":{\"id\":\"a\",\"cwd\":\"\(long)\"}}")
        XCTAssertEqual(meta?.cwd?.count, CodexRolloutMeta.maxFieldLength)
    }
}

// MARK: - Which conversation is whose

final class CodexThreadMatcherTests: XCTestCase {
    private func client(_ pid: Int32, cwd: String? = "/w/a", start: Double = 0, resume: String? = nil) -> CodexClient {
        CodexClient(key: ProcKey(pid: pid, startSec: base + UInt64(start)), cwd: cwd, resumeId: resume)
    }

    private func thread(_ id: String, cwd: String? = "/w/a", started: Double, modified: Double? = nil,
                        sub: Bool = false, forkedFrom: String? = nil) -> CodexThreadFile {
        CodexThreadFile(path: "/h/.codex/sessions/2026/05/17/rollout-\(id).jsonl", threadId: id, cwd: cwd,
                        startedAt: at(started), modified: at(modified ?? started + 5), isSubAgent: sub,
                        forkedFrom: forkedFrom)
    }

    private func match(_ clients: [CodexClient], _ threads: [CodexThreadFile],
                       previous: [ProcKey: CodexAssignment] = [:], claimed: Set<String> = []) -> [ProcKey: CodexAssignment] {
        CodexThreadMatcher.match(clients: clients, threads: threads, previous: previous, claimed: claimed)
    }

    func testAConversationCreatedRightAfterTheStartIsAnchored() {
        let a = client(1, start: 100)
        let result = match([a], [thread("t1", started: 101)])
        XCTAssertEqual(result[a.key]?.threadId, "t1")
        XCTAssertEqual(result[a.key]?.confidence, .anchored)
    }

    func testTheFolderMustBeTheSame() {
        let a = client(1, cwd: "/w/a", start: 100)
        XCTAssertNil(match([a], [thread("t1", cwd: "/w/b", started: 101)])[a.key])
        // The /private prefix and a trailing slash do not make a different folder.
        let b = client(2, cwd: "/private/var/w/", start: 100)
        XCTAssertEqual(match([b], [thread("t2", cwd: "/var/w", started: 101)])[b.key]?.threadId, "t2")
        XCTAssertTrue(CodexThreadMatcher.sameFolder("/a/b/", "/a/b"))
        XCTAssertFalse(CodexThreadMatcher.sameFolder(nil, "/a"))
    }

    func testTwoSessionsInOneFolderGetTheirOwnConversation() {
        let a = client(1, start: 100)
        let b = client(2, start: 200)
        let result = match([b, a], [thread("t2", started: 201), thread("t1", started: 101)])
        XCTAssertEqual(result[a.key]?.threadId, "t1")
        XCTAssertEqual(result[b.key]?.threadId, "t2")
    }

    func testAConversationGoesToOneSessionOnly() {
        let a = client(1, start: 100)
        let b = client(2, start: 101)
        let result = match([a, b], [thread("t1", started: 102)])
        XCTAssertEqual(result.count, 1)
    }

    func testResumeNamesTheConversationExactly() {
        // An old conversation: far outside the window after the start.
        let a = client(1, start: 5_000, resume: "OLD-ID")
        let result = match([a], [thread("old-id", started: -86_400, modified: 5_100), thread("other", started: 5_001)])
        XCTAssertEqual(result[a.key]?.threadId, "old-id")
        XCTAssertEqual(result[a.key]?.confidence, .exact)
    }

    func testForkNamesItsParentAndMatchesTheNewConversation() {
        let a = client(1, start: 5_000, resume: "parent")
        // The parent is not open in the service; only the fork is.
        let result = match([a], [thread("child", started: 5_002, forkedFrom: "parent")])
        XCTAssertEqual(result[a.key]?.threadId, "child")
        XCTAssertEqual(result[a.key]?.confidence, .exact)
    }

    func testTheConversationIsKeptWhileTheServiceHoldsIt() {
        let a = client(1, start: 100)
        let b = client(2, start: 110)
        let first = match([a, b], [thread("t1", started: 101), thread("t2", started: 111)])
        // A third conversation appears in the same folder, and two sessions share it: nobody can say who
        // typed /new, so both keep what they had.
        let second = match([a, b], [thread("t1", started: 101), thread("t2", started: 111),
                                    thread("t3", started: 500)], previous: first)
        XCTAssertEqual(second[a.key]?.threadId, "t1")
        XCTAssertEqual(second[b.key]?.threadId, "t2")
        // When the service lets a conversation go, the session has none (it is searched for again).
        let third = match([a, b], [thread("t2", started: 111)], previous: first)
        XCTAssertNil(third[a.key])
        XCTAssertEqual(third[b.key]?.threadId, "t2")
    }

    func testTheOnlySessionOfAFolderFollowsANewConversation() {
        let a = client(1, start: 100)
        let first = match([a], [thread("t1", started: 101)])
        let second = match([a], [thread("t1", started: 101), thread("t2", started: 900)], previous: first)
        XCTAssertEqual(second[a.key]?.threadId, "t2")
        XCTAssertEqual(second[a.key]?.confidence, .anchored)
        // A session in another folder is not moved by it.
        let c = client(3, cwd: "/w/c", start: 100)
        let third = match([a, c], [thread("t1", started: 101), thread("t2", cwd: "/w/c", started: 900)], previous: first)
        XCTAssertEqual(third[a.key]?.threadId, "t1")
    }

    func testSubAgentsAndClaimedFilesAreNeverOffered() {
        let a = client(1, start: 100)
        let sub = thread("sub", started: 101, sub: true)
        XCTAssertNil(match([a], [sub])[a.key])
        let mine = thread("t1", started: 101)
        XCTAssertNil(match([a], [mine], claimed: [mine.path])[a.key])
    }

    func testAGuessIsOnlyMadeForOneSessionAndOneConversation() {
        let a = client(1, start: 1_000)
        // Older than the window, but written to since the session started (picked from the resume list).
        let old = thread("old", started: -86_400, modified: 1_050)
        let guessed = match([a], [old])
        XCTAssertEqual(guessed[a.key]?.threadId, "old")
        XCTAssertEqual(guessed[a.key]?.confidence, .guessed)
        // Two candidates: no guess.
        XCTAssertNil(match([a], [old, thread("old2", started: -80_000, modified: 1_060)])[a.key])
        // Written before the session started: not its conversation.
        XCTAssertNil(match([a], [thread("stale", started: -86_400, modified: 900)])[a.key])
        // Two waiting sessions in the folder: no guess.
        let b = client(2, start: 1_001)
        XCTAssertNil(match([a, b], [old])[a.key])
    }

    func testTheWindowAfterTheStartIsFiveMinutes() {
        let a = client(1, start: 1_000)
        XCTAssertEqual(match([a], [thread("t", started: 1_299)])[a.key]?.confidence, .anchored)
        // Later than that is not "right after the start" (it can still be a guess).
        XCTAssertNotEqual(match([a], [thread("t", started: 1_400)])[a.key]?.confidence, .anchored)
        XCTAssertEqual(match([a], [thread("t", started: 996)])[a.key]?.confidence, .anchored)
    }
}

// MARK: - Does the command of a waiting call run?

final class CodexCommandRulesTests: XCTestCase {
    private func proc(_ pid: Int32, start: Double, thread: String? = nil, tool: String? = nil, ok: Bool = true,
                      cwd: String? = nil) -> CodexProbedProc {
        CodexProbedProc(key: ProcKey(pid: pid, startSec: base + UInt64(start)), threadId: thread, toolCallId: tool,
                        cwd: cwd, readOK: ok)
    }

    private func state(_ call: CodexPendingCall, thread: String? = "T1", cwd: String? = "/w/a",
                       _ procs: [CodexProbedProc]) -> CodexCommandState {
        CodexCommandRules.state(call: call, threadId: thread, sessionCwd: cwd, procs: procs)
    }

    private let shell = CodexPendingCall(callId: "call_1", name: "shell", timestamp: at(100))

    func testAProcessWithTheCallIdIsTheCommand() {
        let procs = [proc(5, start: 101, thread: "T1", tool: "call_1")]
        XCTAssertEqual(state(shell, procs), .running)
    }

    func testTheCallIdMustBelongToTheSameConversation() {
        // The same call id from another conversation is not ours: every recent process is identified, so
        // nothing of this call has started.
        let procs = [proc(5, start: 101, thread: "T2", tool: "call_1")]
        XCTAssertEqual(state(shell, procs), .notStarted)
        // A process that does not name its thread still matches by the call id.
        XCTAssertEqual(state(shell, [proc(6, start: 101, tool: "call_1")]), .running)
    }

    func testNothingStartedMeansNotStarted() {
        XCTAssertEqual(state(shell, []), .notStarted)
        // Processes that were already running before the call say nothing about it, even unreadable ones.
        XCTAssertEqual(state(shell, [proc(5, start: 10, ok: false)]), .notStarted)
        XCTAssertEqual(state(shell, [proc(5, start: 97, ok: false)]), .notStarted)
    }

    func testRecentProcessesOfOtherCallsMeanNotStarted() {
        // Another conversation's command started just now, and its ids were read: it is not ours.
        let procs = [proc(5, start: 101, thread: "T9", tool: "call_9"),
                     proc(6, start: 150, thread: "T1", tool: "call_0")]
        XCTAssertEqual(state(shell, procs), .notStarted)
    }

    func testAProcessThatCannotBeReadMakesItUnknown() {
        XCTAssertEqual(state(shell, [proc(5, start: 101, ok: false)]), .unknown)
        // Read, but with neither id (a process Codex did not start with them): also unknown.
        XCTAssertEqual(state(shell, [proc(5, start: 101)]), .unknown)
        // One identified as somebody else's and one that could not be read: still unknown.
        let procs = [proc(5, start: 101, thread: "T9", tool: "x"), proc(6, start: 102, ok: false)]
        XCTAssertEqual(state(shell, procs), .unknown)
    }

    func testAnUnreadableProcessInTheSessionsFolderIsMostLikelyTheCommand() {
        let procs = [proc(5, start: 101, ok: false, cwd: "/w/a/sub")]
        XCTAssertEqual(state(shell, procs), .running)
        XCTAssertEqual(state(shell, [proc(5, start: 101, ok: false, cwd: "/w/other")]), .unknown)
        XCTAssertEqual(state(shell, [proc(5, start: 101, ok: false, cwd: "/w/ab")]), .unknown)
    }

    func testWithoutATimeEveryProcessIsConsidered() {
        let call = CodexPendingCall(callId: "call_1", name: "shell", timestamp: nil)
        XCTAssertEqual(state(call, [proc(5, start: 10, ok: false)]), .unknown)
        XCTAssertEqual(state(call, [proc(5, start: 10, thread: "T9", tool: "c")]), .notStarted)
    }

    func testWriteStdinTalksToAnEarlierCommandOfTheSameConversation() {
        let write = CodexPendingCall(callId: "call_2", name: "write_stdin", timestamp: at(500))
        // The command started long before, by an earlier call of this conversation.
        XCTAssertEqual(state(write, [proc(5, start: 100, thread: "T1", tool: "call_1")]), .running)
        XCTAssertEqual(state(write, [proc(5, start: 100, thread: "t1", tool: "call_1")]), .running)
        // Nobody in this conversation runs a command: the write is waiting.
        XCTAssertEqual(state(write, [proc(5, start: 100, thread: "T9", tool: "call_1")]), .notStarted)
        // Without the conversation's id it cannot be told.
        XCTAssertEqual(state(write, thread: nil, [proc(5, start: 100, thread: "T1", tool: "call_1")]), .unknown)
    }
}

// MARK: - The environment of a command

final class CodexCommandProbeTests: XCTestCase {
    private func key(_ pid: Int32) -> ProcKey { ProcKey(pid: pid, startSec: base + UInt64(pid)) }

    func testOnlyTheTwoNamesAreLookedAt() {
        XCTAssertEqual(CodexCommandProbe.envKeys, ["CODEX_THREAD_ID", "CODEX_TOOL_CALL_ID"])
    }

    func testAProcessIsReadOnceAndRememberedByIdentity() {
        var reads = 0
        let probe = CodexCommandProbe(reader: { _ in
            reads += 1
            return CodexCommandProbe.Reading(env: ["CODEX_THREAD_ID": "T1", "CODEX_TOOL_CALL_ID": "call_1"], cwd: "/w")
        })
        probe.beginTick()
        let first = probe.probe([key(5)])
        XCTAssertEqual(first.first?.threadId, "T1")
        XCTAssertEqual(first.first?.toolCallId, "call_1")
        XCTAssertEqual(first.first?.cwd, "/w")
        XCTAssertEqual(first.first?.readOK, true)
        probe.beginTick()
        _ = probe.probe([key(5)])
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(probe.trackedCount, 1)
        // The same pid with another start time is another process.
        _ = probe.probe([ProcKey(pid: 5, startSec: base + 999)])
        XCTAssertEqual(reads, 2)
    }

    func testAFailedReadIsNotKeptAndIsTriedAgain() {
        var attempts = 0
        let probe = CodexCommandProbe(reader: { _ in
            attempts += 1
            return attempts == 1 ? nil : CodexCommandProbe.Reading(env: [:], cwd: nil)
        })
        probe.beginTick()
        XCTAssertEqual(probe.probe([key(5)]).first?.readOK, false)
        XCTAssertEqual(probe.trackedCount, 0)
        let again = probe.probe([key(5)])
        XCTAssertEqual(again.first?.readOK, true)
        XCTAssertNil(again.first?.threadId)
    }

    func testAtMostSixtyFourNewProcessesAreReadPerTick() {
        var reads = 0
        let probe = CodexCommandProbe(reader: { _ in
            reads += 1
            return CodexCommandProbe.Reading(env: ["CODEX_THREAD_ID": "T"], cwd: nil)
        })
        let keys = (1...100).map { key(Int32($0)) }
        probe.beginTick()
        let first = probe.probe(keys)
        XCTAssertEqual(reads, CodexCommandProbe.maxReadsPerTick)
        XCTAssertEqual(first.count, 100)
        XCTAssertEqual(first.filter { $0.readOK }.count, CodexCommandProbe.maxReadsPerTick)
        XCTAssertEqual(first.last?.readOK, false)
        probe.beginTick()
        let second = probe.probe(keys)
        XCTAssertEqual(second.filter { $0.readOK }.count, 100)
        XCTAssertEqual(reads, 100)
    }

    func testValuesAreCutAndEmptyOnesAreNil() {
        let long = String(repeating: "z", count: 300)
        let probe = CodexCommandProbe(reader: { _ in
            CodexCommandProbe.Reading(env: ["CODEX_THREAD_ID": long, "CODEX_TOOL_CALL_ID": "", "HOME": "/Users/me"], cwd: nil)
        })
        probe.beginTick()
        let found = probe.probe([key(5)]).first
        XCTAssertEqual(found?.threadId?.count, 80)
        XCTAssertNil(found?.toolCallId)
    }

    func testEndedProcessesAreForgotten() {
        let probe = CodexCommandProbe(reader: { _ in CodexCommandProbe.Reading(env: [:], cwd: nil) })
        probe.beginTick()
        _ = probe.probe([key(5), key(6)])
        XCTAssertEqual(probe.trackedCount, 2)
        probe.prune(alive: [key(6)])
        XCTAssertEqual(probe.trackedCount, 1)
        probe.prune(alive: [])
        XCTAssertEqual(probe.trackedCount, 0)
    }
}

// MARK: - What the service holds open

final class CodexServiceIndexTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tend-service-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func rollout(_ name: String, id: String, cwd: String, started: String, sub: Bool = false) throws -> String {
        let source = sub ? ",\"source\":{\"subagent\":{\"thread_spawn\":{}}}" : ""
        let line = "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(id)\",\"cwd\":\"\(cwd)\",\"timestamp\":\"\(started)\"\(source)}}\n"
        let path = root.appendingPathComponent(name).path
        try line.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    private let server = ProcKey(pid: 10, startSec: base)

    func testListsTheConversationsTheServiceHoldsOpenOldestFirst() throws {
        let newer = try rollout("rollout-b.jsonl", id: "B", cwd: "/w/b", started: "2026-05-17T11:00:00Z")
        let older = try rollout("rollout-a.jsonl", id: "A", cwd: "/w/a", started: "2026-05-17T10:00:00Z")
        let child = try rollout("rollout-c.jsonl", id: "C", cwd: "/w/a", started: "2026-05-17T10:30:00Z", sub: true)
        let index = CodexServiceIndex(openFiles: { _ in [newer, older, child] })
        index.refresh(servers: [server], now: at(0))
        let threads = index.threads(forServer: 10)
        XCTAssertEqual(threads.filter { !$0.isSubAgent }.map { $0.threadId }, ["a", "b"])
        XCTAssertEqual(threads.first?.cwd, "/w/a")
        XCTAssertEqual(threads.first?.path, older)
        // The sub-agent's conversation is listed but flagged: it never pairs with a session ...
        XCTAssertEqual(threads.first { $0.threadId == "c" }?.isSubAgent, true)
        // ... and it does not keep the service in use.
        XCTAssertEqual(index.openThreadCounts[10], 2)
        XCTAssertTrue(index.threads(forServer: 99).isEmpty)
    }

    func testAFileWhoseFirstLineCannotBeReadStillCountsAsOpen() throws {
        let empty = root.appendingPathComponent("rollout-empty.jsonl").path
        FileManager.default.createFile(atPath: empty, contents: Data())
        let index = CodexServiceIndex(openFiles: { _ in [empty] })
        index.refresh(servers: [server], now: at(0))
        XCTAssertTrue(index.threads(forServer: 10).isEmpty)
        XCTAssertEqual(index.openThreadCounts[10], 1)
    }

    func testItLooksOnlyEveryThirtySecondsUnlessAskedOrTheServersChange() throws {
        let path = try rollout("rollout-a.jsonl", id: "A", cwd: "/w/a", started: "2026-05-17T10:00:00Z")
        var looks = 0
        let index = CodexServiceIndex(openFiles: { _ in
            looks += 1
            return [path]
        })
        index.refresh(servers: [server], now: at(0))
        index.refresh(servers: [server], now: at(10))
        XCTAssertEqual(looks, 1)
        index.refresh(servers: [server], now: at(10), force: true)
        XCTAssertEqual(looks, 2)
        index.refresh(servers: [server], now: at(41))
        XCTAssertEqual(looks, 3)
        index.refresh(servers: [server, ProcKey(pid: 11, startSec: base + 5)], now: at(42))
        XCTAssertEqual(looks, 5)
    }

    func testAConversationTheServiceLetGoIsForgotten() throws {
        let path = try rollout("rollout-a.jsonl", id: "A", cwd: "/w/a", started: "2026-05-17T10:00:00Z")
        var open = [path]
        let index = CodexServiceIndex(openFiles: { _ in open })
        index.refresh(servers: [server], now: at(0))
        XCTAssertEqual(index.threads(forServer: 10).count, 1)
        open = []
        index.refresh(servers: [server], now: at(60))
        XCTAssertTrue(index.threads(forServer: 10).isEmpty)
        XCTAssertEqual(index.openThreadCounts[10], 0)
    }
}
