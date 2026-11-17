// AskRulesTests.swift
// Tests for reading a request file (tolerant), which requests are still live, which session one belongs to,
// the notification text and the other small rules of "Answer permission prompts in Keel".
import XCTest
@testable import KeelCore

final class AskRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func file(_ payload: String, t: Double? = nil, tool: String = "claude", cap: Int? = 120,
                      pid: Int = 4242, gpid: Int = 4141) -> Data {
        let stamp = Int(t ?? now.timeIntervalSince1970)
        var json = #"{"t":\#(stamp),"id":"ab12","tool":"\#(tool)","pid":\#(pid),"gpid":\#(gpid)"#
        if let cap = cap { json += #","cap":\#(cap)"# }
        json += #","payload":\#(payload)}"#
        return Data(json.utf8)
    }

    private let bash = #"{"hook_event_name":"PermissionRequest","session_id":"S1","cwd":"/Users/me/api","tool_name":"Bash","tool_input":{"command":"npm test"}}"#

    // MARK: Parsing

    func testAWellFormedRequestIsRead() throws {
        let r = try XCTUnwrap(AskRules.parse(data: file(bash), fileId: "ab12", now: now))
        XCTAssertEqual(r.id, "ab12")
        XCTAssertEqual(r.agent, .claude)
        XCTAssertEqual(r.sessionId, "S1")
        XCTAssertEqual(r.cwd, "/Users/me/api")
        XCTAssertEqual(r.toolName, "Bash")
        XCTAssertEqual(r.summary.detail, "npm test")
        XCTAssertEqual(r.capSeconds, 120)
        XCTAssertEqual(Set(r.pids), [4242, 4141])
    }

    func testGarbageIsIgnored() {
        for text in ["", "not json", "[]", "{}", #"{"tool":"claude"}"#, #"{"tool":"nobody","payload":{"tool_name":"Bash"}}"#] {
            XCTAssertNil(AskRules.parse(data: Data(text.utf8), fileId: "ab12", now: now), text)
        }
    }

    func testAPayloadWithoutAToolNameOrOfAnotherEventIsIgnored() {
        XCTAssertNil(AskRules.parse(data: file(#"{"cwd":"/x"}"#), fileId: "ab12", now: now))
        XCTAssertNil(AskRules.parse(data: file(#"{"hook_event_name":"PreToolUse","tool_name":"Bash"}"#), fileId: "ab12", now: now))
    }

    func testAMissingEventNameIsTolerated() {
        XCTAssertNotNil(AskRules.parse(data: file(#"{"tool_name":"Bash","tool_input":{"command":"ls"}}"#), fileId: "ab12", now: now))
    }

    func testAQuestionIsNeverARequest() {
        let q = #"{"hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{}}"#
        XCTAssertNil(AskRules.parse(data: file(q), fileId: "ab12", now: now))
    }

    func testAnOutOfRangeCapFallsBackToTheDefault() throws {
        XCTAssertEqual(try XCTUnwrap(AskRules.parse(data: file(bash, cap: 0), fileId: "ab12", now: now)).capSeconds, 120)
        XCTAssertEqual(try XCTUnwrap(AskRules.parse(data: file(bash, cap: 9999), fileId: "ab12", now: now)).capSeconds, 120)
        XCTAssertEqual(try XCTUnwrap(AskRules.parse(data: file(bash, cap: nil), fileId: "ab12", now: now)).capSeconds, 120)
        XCTAssertEqual(try XCTUnwrap(AskRules.parse(data: file(bash, cap: 30), fileId: "ab12", now: now)).capSeconds, 30)
    }

    func testOnlyHexIdsAreAccepted() {
        XCTAssertTrue(AskRules.isValidId("0123456789abcdef"))
        for bad in ["", "../x", "AB12", "a b", "ab12.json", String(repeating: "a", count: 41)] {
            XCTAssertFalse(AskRules.isValidId(bad), bad)
            XCTAssertNil(AskRules.parse(data: file(bash), fileId: bad, now: now), bad)
        }
    }

    // MARK: Which are live

    private func request(age: TimeInterval = 5, cap: Int = 120, pids: [Int32] = [4242]) -> AskRequest {
        AskRequest(id: "ab12", agent: .claude, sessionId: "S1", cwd: "/Users/me/api", toolName: "Bash",
                   summary: AskSummariser.summary(toolName: "Bash", toolInput: ["command": "ls"], cwd: nil),
                   pids: pids, time: now.addingTimeInterval(-age), capSeconds: cap)
    }

    func testARequestPastItsCapIsDropped() {
        XCTAssertTrue(AskRules.isLive(request(age: 100), now: now, pidAlive: { _ in true }))
        XCTAssertTrue(AskRules.isLive(request(age: 124), now: now, pidAlive: { _ in true }), "a short grace after the cap")
        XCTAssertFalse(AskRules.isLive(request(age: 130), now: now, pidAlive: { _ in true }))
    }

    func testARequestWhoseAgentIsGoneIsDropped() {
        XCTAssertFalse(AskRules.isLive(request(), now: now, pidAlive: { _ in false }))
        XCTAssertTrue(AskRules.isLive(request(pids: [1, 2]), now: now, pidAlive: { $0 == 2 }), "one pid is enough")
        XCTAssertTrue(AskRules.isLive(request(pids: []), now: now, pidAlive: { _ in false }), "no pid: judged by age alone")
    }

    func testARequestFromTheFarFutureIsDropped() {
        XCTAssertFalse(AskRules.isLive(request(age: -3600), now: now, pidAlive: { _ in true }))
    }

    func testLiveRequestsKeepTheirOrder() {
        var older = request(age: 50)
        older.id = "bb"
        var newer = request(age: 5)
        newer.id = "aa"
        XCTAssertEqual(AskRules.live([newer, older], now: now, pidAlive: { _ in true }).map { $0.id }, ["bb", "aa"])
    }

    // MARK: Notices and the rest

    private func pending(_ command: String, session: Int32? = 4242) -> AskPending {
        var r = request()
        r.summary = AskSummariser.summary(toolName: "Bash", toolInput: ["command": command], cwd: nil)
        return AskPending(request: r, sessionPid: session, folder: "api")
    }

    func testTheNoticeNamesAgentFolderAndTheCommand() {
        let n = AskRules.notice(for: pending("npm test"))
        XCTAssertEqual(n.title, "Claude Code in api wants to run")
        XCTAssertEqual(n.body, "npm test")
        XCTAssertTrue(n.canAllow)
        XCTAssertEqual(n.id, "ask:ab12")
    }

    func testALongCommandGetsNoAllowAndAReviewHint() {
        let n = AskRules.notice(for: pending(String(repeating: "x", count: 200)))
        XCTAssertFalse(n.canAllow)
        XCTAssertTrue(n.body.contains(AskText.reviewHint))
        XCTAssertLessThan(n.body.count, 200)
    }

    func testNotificationIdsRoundTrip() {
        XCTAssertEqual(AskRules.requestId(fromNotificationId: "ask:ab12"), "ab12")
        XCTAssertNil(AskRules.requestId(fromNotificationId: "ask:../x"))
        XCTAssertNil(AskRules.requestId(fromNotificationId: "needs:1:2"))
    }

    func testHowAVanishedRequestIsCalled() {
        XCTAssertEqual(AskRules.vanishedOutcome(request(age: 118), now: now), .timeout)
        XCTAssertEqual(AskRules.vanishedOutcome(request(age: 10), now: now), .terminal)
    }

    func testTheNeedsYouBannerIsLeftOutOnlyWhileKeelAsks() {
        let list = [pending("ls")]
        XCTAssertTrue(AskRules.suppressesNeedsYou(sessionPid: 4242, settingOn: true, pending: list))
        XCTAssertFalse(AskRules.suppressesNeedsYou(sessionPid: 4242, settingOn: false, pending: list))
        XCTAssertFalse(AskRules.suppressesNeedsYou(sessionPid: 7, settingOn: true, pending: list))
        XCTAssertFalse(AskRules.suppressesNeedsYou(sessionPid: 4242, settingOn: true, pending: []))
    }

    func testPendingFallsBackToTheRequestFolderThenTheAgent() {
        let withCwd = AskRules.pending([request()], sessions: [])
        XCTAssertEqual(withCwd.first?.folder, "api")
        XCTAssertNil(withCwd.first?.sessionPid)
        var none = request()
        none.cwd = nil
        XCTAssertEqual(AskRules.pending([none], sessions: []).first?.folder, "Claude Code")
    }

    private func session(pid: Int32, kind: ProcKind = .claudeCode, cwd: String = "/Users/me/api",
                         conversation: String? = nil, agentPids: [Int32] = []) -> AgentSession {
        var s = AgentSession(pid: pid, startSec: 100, kind: kind, cwd: cwd, configDir: nil, rootBytes: 0, totalBytes: 0,
                             cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0, agentPids: agentPids)
        s.conversationId = conversation
        return s
    }

    func testTheSessionIsFoundByPidThenConversationThenTheOnlyOneInTheFolder() {
        let mine = session(pid: 4242), other = session(pid: 7)
        XCTAssertEqual(AskRules.match(request(), sessions: [other, mine])?.pid, 4242, "by the script's pid")
        XCTAssertEqual(AskRules.match(request(pids: [55]), sessions: [session(pid: 9, agentPids: [55])])?.pid, 9,
                       "an agent process inside the tree counts")
        XCTAssertEqual(AskRules.match(request(pids: [1]), sessions: [other, session(pid: 8, conversation: "s1")])?.pid, 8,
                       "by conversation id, case ignored")
        XCTAssertEqual(AskRules.match(request(pids: []), sessions: [session(pid: 8, cwd: "/elsewhere"), other])?.pid, 7,
                       "the only Claude Code session in the folder")
        XCTAssertNil(AskRules.match(request(pids: []), sessions: [other, session(pid: 8)]), "two in the folder: no guess")
        XCTAssertNil(AskRules.match(request(), sessions: [session(pid: 4242, kind: .codex)]), "the agent kind has to fit")
    }

    func testTheAnswerWordsAreTheOnesTheScriptReads() {
        XCTAssertEqual([AskAnswer.allow, .deny, .terminal].map { $0.rawValue }, ["allow", "deny", "terminal"])
        XCTAssertEqual(AskRules.analyticsAnswer(.deny), .deny)
    }
}
