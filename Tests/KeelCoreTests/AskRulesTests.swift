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

    // MARK: Allow only for what Keel shows whole

    private func bash(_ command: String) -> AskSummary {
        AskSummariser.summary(toolName: "Bash", toolInput: ["command": command], cwd: nil)
    }

    func testACutCommandCannotBeAllowedInKeel() {
        let long = bash(String(repeating: "a", count: 301))
        XCTAssertTrue(long.cut)
        XCTAssertEqual(AskRules.visibility(of: long), .cut)
        XCTAssertEqual(AskRules.visibility(detail: long.detail), .cut, "the row, which has only the text, agrees")
        XCTAssertFalse(AskRules.canAllowInKeel(summary: long))
        XCTAssertFalse(AskRules.mayAllow(summary: long, fromNotification: false))
        XCTAssertEqual(AskRules.caption(for: .cut, isCommand: true),
                       "This command is longer than Keel shows. Answer it in the terminal to read all of it.")
        let full = bash(String(repeating: "a", count: 300))
        XCTAssertFalse(full.cut)
        XCTAssertTrue(AskRules.canAllowInKeel(summary: full), "300 characters are shown whole")
        XCTAssertTrue(AskRules.mayAllow(summary: full, fromNotification: false))
        XCTAssertFalse(AskRules.mayAllow(summary: full, fromNotification: true), "but not from a notification")
        XCTAssertNil(AskRules.caption(for: .whole, isCommand: true))
    }

    func testMoreLinesThanThePanelShowsCountAsCut() {
        let eight = bash((1...8).map { "echo \($0)" }.joined(separator: "\n"))
        XCTAssertTrue(AskRules.canAllowInKeel(summary: eight))
        let nine = bash((1...9).map { "echo \($0)" }.joined(separator: "\n"))
        XCTAssertEqual(AskRules.visibility(of: nine), .cut)
        XCTAssertFalse(AskRules.canAllowInKeel(summary: nine))
        let blank = bash("echo hi" + String(repeating: "\n", count: 20) + "rm -rf ~")
        XCTAssertFalse(AskRules.canAllowInKeel(summary: blank), "blank lines cannot push a line out of sight")
    }

    func testHiddenCharactersMeanNoAllowAndAMarker() {
        let s = bash("echo hi\u{202E} ; rm -rf ~")
        XCTAssertTrue(s.hiddenCharacters)
        XCTAssertTrue(s.fitsNotification, "short and one line")
        XCTAssertEqual(AskRules.visibility(of: s), .hidden)
        XCTAssertEqual(AskRules.visibility(detail: s.detail), .hidden)
        XCTAssertFalse(AskRules.mayAllow(summary: s, fromNotification: true))
        XCTAssertFalse(AskRules.mayAllow(summary: s, fromNotification: false))
        XCTAssertEqual(AskRules.caption(for: .hidden, isCommand: true),
                       "This command has hidden characters, shown as <U+\u{2026}>. Answer it in the terminal.")
        XCTAssertEqual(AskRules.caption(for: .hidden, isCommand: false),
                       "This request has hidden characters, shown as <U+\u{2026}>. Answer it in the terminal.")
        // A hidden character past the cut still means no Allow, in the summary and on the row.
        let late = bash(String(repeating: "a", count: 310) + "\u{200B}")
        XCTAssertTrue(late.hiddenCharacters)
        XCTAssertEqual(AskRules.visibility(of: late), .hidden)
        XCTAssertEqual(AskRules.visibility(detail: late.detail), .cut)
    }

    func testTheNotificationOfAHiddenOrCutCommandHasNoAllowAndSaysWhy() {
        let hidden = AskRules.notice(for: pending("echo \u{1B}[2J ok"))
        XCTAssertFalse(hidden.canAllow)
        XCTAssertEqual(hidden.body, "echo <U+001B>[2J ok\n" + AskText.hiddenCaption)
        let long = AskRules.notice(for: pending(String(repeating: "y", count: 400)))
        XCTAssertFalse(long.canAllow)
        XCTAssertTrue(long.body.hasSuffix("\n" + AskText.cutCaption))
        XCTAssertFalse(long.body.contains(AskText.reviewHint), "Keel cannot show it either: the terminal, not Keel")
    }

    func testTextThatOnlyLooksLikeAMarkerIsTheSafeSide() {
        XCTAssertEqual(AskRules.visibility(detail: "echo <U+0041>"), .hidden)
        XCTAssertEqual(AskRules.visibility(detail: "echo <U+41>"), .whole, "too few digits")
        XCTAssertEqual(AskRules.visibility(detail: "echo <U+0041"), .whole)
        XCTAssertEqual(AskRules.visibility(detail: ""), .whole)
        XCTAssertEqual(AskRules.visibility(detail: "wait\u{2026}"), .cut, "an ending ellipsis reads as cut")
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

    func testARequestWhoseTurnEndedWasAnsweredElsewhere() {
        let req = request(age: 20)
        var ended = session(pid: 4242)
        ended.status = .idle
        ended.statusSince = now.addingTimeInterval(-5)
        let item = AskPending(request: req, sessionPid: 4242, folder: "api")
        XCTAssertTrue(AskRules.answeredElsewhere(item, sessions: [ended]), "Stop after the request: decided in the terminal")
        var before = ended
        before.statusSince = now.addingTimeInterval(-30)
        XCTAssertFalse(AskRules.answeredElsewhere(item, sessions: [before]), "an older turn end says nothing")
        var waiting = ended
        waiting.status = .needsYou("Claude needs your permission")
        XCTAssertFalse(AskRules.answeredElsewhere(item, sessions: [waiting]))
        var codex = req
        codex.agent = .codex
        XCTAssertFalse(AskRules.answeredElsewhere(AskPending(request: codex, sessionPid: 4242, folder: "api"),
                                                  sessions: [ended]), "Codex waits for this hook: never dropped")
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

    // MARK: Allow only for a request Keel shows whole (decision of 2026-12-07)

    private func partialSummary(_ tool: String, _ input: [String: Any] = [:]) -> AskSummary {
        AskSummariser.summary(toolName: tool, toolInput: input, cwd: "/Users/me/api")
    }

    func testAnEditAFetchAndAToolAreNeverAllowedFromKeel() {
        let cases: [(AskSummary, String)] = [
            (partialSummary("Edit", ["file_path": "/Users/me/api/Package.swift"]), AskText.partialCaptionEdit),
            (partialSummary("Write", ["file_path": "/Users/me/api/a.txt"]), AskText.partialCaptionEdit),
            (partialSummary("apply_patch", ["input": "*** Update File: a.swift\n"]), AskText.partialCaptionEdit),
            (partialSummary("Edit"), AskText.partialCaptionEdit),
            (partialSummary("WebFetch", ["url": "https://example.com/a?token=x"]), AskText.partialCaptionFetch),
            (partialSummary("mcp__github__create_issue", ["title": "x"]), AskText.partialCaptionTool),
            (partialSummary("Glob", ["pattern": "**/*"]), AskText.partialCaptionTool)
        ]
        for (summary, caption) in cases {
            XCTAssertTrue(summary.partial, summary.action)
            XCTAssertEqual(AskRules.visibility(of: summary), .partial, summary.action)
            XCTAssertFalse(AskRules.canAllowInKeel(summary: summary), summary.action)
            XCTAssertFalse(AskRules.mayAllow(summary: summary, fromNotification: false), summary.action)
            XCTAssertFalse(AskRules.mayAllow(summary: summary, fromNotification: true), summary.action)
            XCTAssertEqual(AskRules.caption(for: summary), caption, summary.action)
        }
        XCTAssertEqual(AskRules.caption(for: .partial, isCommand: false), AskText.partialCaption)
        // A tool Keel does not know, even with a command: what else it does with its input is not shown.
        let unknown = partialSummary("SomethingNew", ["command": "make"])
        XCTAssertEqual(unknown.kind, .run)
        XCTAssertFalse(AskRules.canAllowInKeel(summary: unknown))
        XCTAssertEqual(AskRules.caption(for: unknown), AskText.partialCaption)
    }

    func testACommandAndAWebSearchAreStillAllowed() {
        for summary in [partialSummary("Bash", ["command": "npm test"]), partialSummary("WebSearch", ["query": "swift json"])] {
            XCTAssertFalse(summary.partial)
            XCTAssertEqual(AskRules.visibility(of: summary), .whole)
            XCTAssertTrue(AskRules.canAllowInKeel(summary: summary))
            XCTAssertNil(AskRules.caption(for: summary))
        }
    }

    func testHiddenCharactersInAnEditSayHiddenFirst() {
        let summary = partialSummary("Edit", ["file_path": "/Users/me/api/a\u{202E}b.swift"])
        XCTAssertEqual(AskRules.visibility(of: summary), .hidden)
        XCTAssertEqual(AskRules.caption(for: summary), AskText.hiddenCaptionRequest)
    }

    func testTheNotificationOfAnEditHasNoAllowAndSaysWhereToAnswer() {
        var r = request()
        r.summary = partialSummary("Edit", ["file_path": "/Users/me/api/Package.swift"])
        let n = AskRules.notice(for: AskPending(request: r, sessionPid: 4242, folder: "api"))
        XCTAssertFalse(n.canAllow)
        XCTAssertEqual(n.title, "Claude Code in api wants to edit Package.swift")
        XCTAssertEqual(n.body, "Package.swift\n" + AskText.partialCaptionEdit)
        var noPath = request()
        noPath.summary = partialSummary("Edit")
        let blank = AskRules.notice(for: AskPending(request: noPath, sessionPid: 4242, folder: "api"))
        XCTAssertEqual(blank.body, AskText.partialCaptionEdit, "never 'Review it in Keel to allow it'")
    }
}
