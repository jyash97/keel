// QuestionNoticeTests.swift
// "Keel did not notify when an agent asked me a question." Tests for every step of that path:
//   - keel-hook.sh run with /bin/sh against a throw-away HOME, with sample payloads for each notification kind;
//   - HookEventParser (the new "tool" and "q" fields) and SessionStateResolver (questions, idle, answers, news);
//   - SessionAssembler (a question is never taken for an approval; CPU measured before a prompt does not count);
//   - AgentNoticeRules (the "is asking you a question" title and the one-line body), Codex's request_user_input;
//   - the "Answer permission prompts in Keel" gate (never for a question; a held banner goes out after a timeout);
//   - the settings entry (PreToolUse with the matcher AskUserQuestion) and its refresh for Connected profiles.
// Nothing here touches your real files.
import XCTest
@testable import KeelCore

// MARK: - keel-hook.sh, run for real

final class HookScriptQuestionTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var script: String { home + "/keel-hook.sh" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-hook-script-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try KeelScripts.hook.write(toFile: script, atomically: true, encoding: .utf8)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    /// Runs keel-hook.sh `<event>` with `payload` on stdin; returns its output and exit status.
    @discardableResult
    private func run(_ event: String, _ payload: String) throws -> (output: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, event]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (text, process.terminationStatus)
    }

    private var eventFile: String { paths.eventsDir + "/S1.json" }

    /// The session's event file, parsed the way Keel reads it.
    private func latest() -> SessionEvent? {
        guard let data = fm.contents(atPath: eventFile) else { return nil }
        return HookEventParser.parse(data: data)
    }

    private func notification(_ kind: String, _ message: String = "Claude needs your permission") -> String {
        #"{"session_id":"S1","cwd":"/w/orbit","hook_event_name":"Notification","message":"\#(message)","notification_type":"\#(kind)"}"#
    }

    private let question = #"{"session_id":"S1","cwd":"/w/orbit","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which framework, React or Vue?","header":"Framework","options":[{"label":"React"},{"label":"Vue"}]}]}}"#

    func testTheQuestionItselfIsRecordedWithItsToolNameAndNothingOfItsText() throws {
        let r = try run("PreToolUse", question)
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "", "the hook must print nothing, or Claude would read it as a decision")
        let e = try XCTUnwrap(latest())
        XCTAssertEqual(e.name, "PreToolUse")
        XCTAssertEqual(e.toolName, "AskUserQuestion")
        XCTAssertNil(e.questionSince)
        let raw = String(decoding: try XCTUnwrap(fm.contents(atPath: eventFile)), as: UTF8.self)
        XCTAssertFalse(raw.contains("framework"), "the question's text is never written")
        XCTAssertFalse(raw.contains("React"))
        XCTAssertTrue(HookEventParser.holdsOnlyCurrentFields(Data(raw.utf8)), "the launch tidy-up keeps it")
        XCTAssertTrue(SessionStateResolver.isQuestion(e))
    }

    func testANotificationWhileTheQuestionIsOpenKeepsTheQuestionsTime() throws {
        try run("PreToolUse", question)
        let asked = try XCTUnwrap(latest()).time
        // Every kind Claude might send for a question, today's permission_prompt included.
        for kind in ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
                     "question_prompt", ""] {
            try run("Notification", notification(kind))
            let e = try XCTUnwrap(latest(), kind)
            XCTAssertEqual(e.name, "Notification", kind)
            XCTAssertEqual(e.questionSince, asked, kind)
            XCTAssertTrue(SessionStateResolver.isQuestion(e), kind)
        }
    }

    func testTheQuestionEndsWithItsAnswerAnIdlePromptOrAnAnsweredForm() throws {
        try run("PreToolUse", question)
        try run("PostToolUse", #"{"session_id":"S1","cwd":"/w/orbit","tool_name":"AskUserQuestion","tool_response":{"answers":{"x":"React"}}}"#)
        XCTAssertEqual(latest()?.toolName, "AskUserQuestion")
        try run("Notification", notification("permission_prompt", "Claude needs your permission to use Bash"))
        XCTAssertNil(latest()?.questionSince, "a permission prompt after the answer is not the question")

        try run("PreToolUse", question)
        try run("Notification", notification("idle_prompt", "Claude is waiting for your input"))
        XCTAssertNil(latest()?.questionSince, "idle_prompt: the question was dismissed")

        try run("PreToolUse", question)
        try run("Notification", notification("elicitation_response", "sent"))
        XCTAssertNil(latest()?.questionSince)
    }

    func testNewsKindsAreNotWrittenSoTheyCannotHideAWaitingSession() throws {
        try run("Notification", notification("permission_prompt", "Claude needs your permission to use Bash"))
        let before = try XCTUnwrap(fm.contents(atPath: eventFile))
        for kind in ["auth_success", "agent_completed", "plugin_notification"] {
            let r = try run("Notification", notification(kind, "news"))
            XCTAssertEqual(r.status, 0, kind)
            XCTAssertEqual(r.output, "", kind)
            XCTAssertEqual(fm.contents(atPath: eventFile), before, "\(kind) left the waiting prompt alone")
        }
    }

    func testAUsageLimitStopIsWrittenAndEndsAnOpenQuestion() throws {
        // Since the usage-credits work: quota_auto_resume_disabled (stopped at a limit, not resuming) is written, so
        // Keel can tell a limit stop; it reads as Idle, and it is a limit stop sign.
        for kind in ["quota_auto_resume_disabled", "quota_auto_resume_stale", "quota_auto_resume_fired"] {
            try run("PreToolUse", question)
            let r = try run("Notification", notification(kind, "Usage limit reached"))
            XCTAssertEqual(r.status, 0, kind)
            XCTAssertEqual(r.output, "", kind)
            let e = try XCTUnwrap(latest(), kind)
            XCTAssertEqual(e.notificationType, kind)
            XCTAssertNil(e.questionSince, "\(kind) is not the question")
            XCTAssertNotNil(SpendInputs.stopSignal(for: e), kind)
        }
    }

    func testEveryKindWritesValidJsonThatKeelReads() throws {
        let kinds = ["permission_prompt", "idle_prompt", "elicitation_dialog", "elicitation_url_dialog",
                     "elicitation_complete", "elicitation_response", "agent_needs_input", "quota_auto_resume_fired",
                     "quota_auto_resume_stale", "brand_new_kind", ""]
        for kind in kinds {
            try run("Notification", notification(kind, #"Pick one of these:\n1. caf\u00e9 \\ two, then \"three\""#))
            let e = try XCTUnwrap(latest(), "unreadable file after \(kind)")
            XCTAssertEqual(e.notificationType, kind.isEmpty ? nil : kind)
            XCTAssertNil(e.toolName)
        }
    }

    func testAnOldFormatFileBeforeTheNotificationIsNoQuestion() throws {
        // Written by the previous script: no "tool" and no "q".
        try fm.createDirectory(atPath: paths.eventsDir, withIntermediateDirectories: true)
        let old = #"{"t":1700000000,"event":"PreToolUse","cfg":"/c","pid":1,"gpid":1,"payload":{"session_id":"S1","cwd":"/w","message":"","notification_type":""}}"#
        fm.createFile(atPath: eventFile, contents: Data(old.utf8))
        try run("Notification", notification("permission_prompt"))
        XCTAssertNil(latest()?.questionSince)
    }

    func testAnOddEventNameOrNoSessionWritesNothingHarmful() throws {
        try run("Pre;rm -rf /", #"{"session_id":"S1"}"#)
        XCTAssertEqual(latest()?.name, "Prermrf")
        try run("Notification", #"{"cwd":"/w"}"#)       // no session id: nothing to name the file after
        XCTAssertEqual(latest()?.name, "Prermrf")
    }

    func testTheScriptStaysLocalAndNeverBlocks() {
        let text = KeelScripts.hook
        XCTAssertFalse(text.contains("exit 2"), "exit 2 would block the tool")
        for word in ["curl", "wget", "/dev/tcp", "ssh", "nc "] { XCTAssertFalse(text.contains(word), word) }
        XCTAssertFalse(text.contains("tool_input"), "the tool's input is never read")
    }
}

// MARK: - Parser and resolver

final class QuestionStatusTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private var started: Date { now.addingTimeInterval(-3_600) }

    private func event(_ name: String, age: TimeInterval, message: String? = nil, type: String? = nil,
                       tool: String? = nil, questionAge: TimeInterval? = nil) -> SessionEvent {
        SessionEvent(name: name, sessionId: "s", cwd: "/c", message: message, time: now.addingTimeInterval(-age),
                     notificationType: type, toolName: tool,
                     questionSince: questionAge.map { now.addingTimeInterval(-$0) })
    }

    private func resolved(_ e: SessionEvent, approved: Bool = false, cpu: Double = 0) -> (status: SessionStatus, since: Date?) {
        SessionStateResolver.resolveDetailed(event: e, processStart: started, cpuPercent: cpu,
                                             toolStartedAfterPrompt: approved, now: now)
    }

    func testParserReadsToolAndQuestionTime() {
        let json = #"{"t":1700000010,"event":"Notification","tool":"","q":1700000000,"cfg":"/c","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/w","message":"m","notification_type":"permission_prompt"}}"#
        let e = HookEventParser.parse(data: Data(json.utf8))
        XCTAssertNil(e?.toolName)
        XCTAssertEqual(e?.questionSince, Date(timeIntervalSince1970: 1_700_000_000))
        let pre = #"{"t":1,"event":"PreToolUse","tool":"AskUserQuestion","q":0,"payload":{"session_id":"a"}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(pre.utf8))?.toolName, "AskUserQuestion")
        XCTAssertNil(HookEventParser.parse(data: Data(pre.utf8))?.questionSince)
    }

    func testAQuestionIsNeedsYouFromTheMomentItAppears() {
        let q = event("PreToolUse", age: 1, tool: "AskUserQuestion")
        let r = resolved(q)
        XCTAssertEqual(r.status, .needsYou(SessionStateResolver.questionFallback))
        XCTAssertEqual(r.since, q.time)
        // Any other tool's PreToolUse is plain work.
        XCTAssertEqual(resolved(event("PreToolUse", age: 1, tool: "Bash")).status, .working)
    }

    func testTheNotificationThatFollowsIsTheSameQuestionSoTheSameEvent() {
        let n = event("Notification", age: 1, message: "Claude needs your permission", type: "permission_prompt",
                      questionAge: 7)
        let r = resolved(n)
        XCTAssertEqual(r.status, .needsYou(SessionStateResolver.questionFallback), "the generic text says nothing")
        XCTAssertEqual(r.since, now.addingTimeInterval(-7), "the question's time: no second banner")
        // A message that says something is kept, on one line.
        let said = event("Notification", age: 1, message: "Claude has a question\nfor you", type: "agent_needs_input",
                         questionAge: 7)
        XCTAssertEqual(resolved(said).status, .needsYou("Claude has a question for you"))
    }

    func testAQuestionIsNeverTakenForAnApprovalNorForCpu() {
        let q = event("PreToolUse", age: 30, tool: "AskUserQuestion")
        XCTAssertTrue(resolved(q, approved: true, cpu: 80).status.isNeedsYou)
        let n = event("Notification", age: 30, type: "permission_prompt", questionAge: 36)
        XCTAssertTrue(resolved(n, approved: true, cpu: 80).status.isNeedsYou)
        XCTAssertFalse(SessionStateResolver.isApprovablePrompt(n))
        XCTAssertTrue(SessionStateResolver.isApprovablePrompt(event("Notification", age: 30, type: "permission_prompt")))
    }

    func testEveryWaitingKindIsNeedsYou() {
        for kind in ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
                     "quota_auto_resume_stale", "brand_new_kind"] {
            XCTAssertTrue(resolved(event("Notification", age: 5, message: "m", type: kind)).status.isNeedsYou, kind)
        }
    }

    func testAnswersNewsAndIdleAreNotNeedsYou() {
        for kind in ["elicitation_response", "elicitation_complete", "quota_auto_resume_fired"] {
            let r = resolved(event("Notification", age: 5, message: "m", type: kind))
            XCTAssertEqual(r.status, .working, "\(kind): the turn goes on")
        }
        for kind in ["agent_completed", "plugin_notification"] {
            XCTAssertEqual(resolved(event("Notification", age: 5, message: "m", type: kind)).status, .idle, kind)
            XCTAssertEqual(resolved(event("Notification", age: 5, message: "m", type: kind), cpu: 50).status, .working)
        }
        for kind in ["idle_prompt", "auth_success", "quota_auto_resume_disabled"] {
            XCTAssertEqual(resolved(event("Notification", age: 5, message: "m", type: kind)).status, .idle, kind)
        }
        // An idle prompt that (in a file from somewhere) still carries a question time is idle all the same.
        XCTAssertEqual(resolved(event("Notification", age: 5, type: "idle_prompt", questionAge: 90)).status, .idle)
    }

    func testAQuestionFromBeforeTheProcessStartedIsIgnored() {
        let old = SessionEvent(name: "PreToolUse", sessionId: "s", cwd: "/c", message: nil,
                               time: started.addingTimeInterval(-10), toolName: "AskUserQuestion")
        XCTAssertEqual(resolved(old).status, .idle)
    }
}

// MARK: - Assembler: approvals and the question flag

final class QuestionAssemblerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func agent(kind: ProcKind = .claudeCode) -> AgentSession {
        AgentSession(pid: 100, startSec: 999_000, kind: kind, cwd: "/w/orbit", configDir: nil,
                     rootBytes: 0, totalBytes: 0, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0)
    }

    private func assemble(_ e: SessionEvent, turnBusy: Date? = nil) -> AgentSession? {
        var busy: [String: Date] = [:]
        if let turnBusy = turnBusy { busy[SessionActivity.key(pid: 100, startSec: 999_000)] = turnBusy }
        return SessionAssembler.assemble(agents: [agent()], statuses: [], events: [e], defaultConfigDir: "/h/.claude",
                                         lastTurnBusy: busy, now: now).first
    }

    func testAQuestionStaysNeedsYouWhateverTheCpuDidAndIsFlagged() {
        let q = SessionEvent(name: "PreToolUse", sessionId: "a", cwd: "/w/orbit", message: nil,
                             time: now.addingTimeInterval(-60), pids: [100], toolName: "AskUserQuestion")
        let s = assemble(q, turnBusy: now.addingTimeInterval(-5))
        XCTAssertEqual(s?.status, .needsYou(SessionStateResolver.questionFallback))
        XCTAssertEqual(s?.asksQuestion, true)
        XCTAssertEqual(s.flatMap { AgentNoticeRules.needsYouKey($0) }, "at:" + String(q.time.timeIntervalSinceReferenceDate))
    }

    func testAPermissionPromptIsNotAQuestion() {
        let p = SessionEvent(name: "Notification", sessionId: "a", cwd: "/w/orbit", message: "Allow Bash?",
                             time: now.addingTimeInterval(-60), pids: [100], notificationType: "permission_prompt")
        let s = assemble(p)
        XCTAssertEqual(s?.status, .needsYou("Allow Bash?"))
        XCTAssertEqual(s?.asksQuestion, false)
    }

    func testCpuMeasuredMostlyBeforeThePromptIsNoApproval() {
        // With the panel closed a sample covers up to 17 s; one taken 8 s after the prompt mostly measured the
        // work that showed the prompt. It must not turn the prompt into "Working" (that hid the banner).
        let p = SessionEvent(name: "Notification", sessionId: "a", cwd: "/w/orbit", message: "Allow Bash?",
                             time: now.addingTimeInterval(-10), pids: [100], notificationType: "permission_prompt")
        XCTAssertEqual(assemble(p, turnBusy: now.addingTimeInterval(-2))?.status, .needsYou("Allow Bash?"))
        // A sample whose whole window lies after the prompt still counts.
        let older = SessionEvent(name: "Notification", sessionId: "a", cwd: "/w/orbit", message: "Allow Bash?",
                                 time: now.addingTimeInterval(-40), pids: [100], notificationType: "permission_prompt")
        XCTAssertEqual(assemble(older, turnBusy: now.addingTimeInterval(-5))?.status, .working)
    }

    func testKeelsAskAndGuardScriptsAreNoApproval() {
        let promptAt = UInt64(now.timeIntervalSince1970) - 60
        var a = agent()
        for (pid, command) in [(Int32(301), "/bin/sh /x/Keel/bin/keel-ask.sh claude PermissionRequest"),
                               (Int32(302), "/bin/sh /x/Keel/bin/keel-guard.sh claude PreToolUse")] {
            a.members.append(ProcMember(pid: pid, ppid: 100, parentName: "claude", startSec: promptAt + 10, name: "sh",
                                        shortCommand: command, footprint: 1, cpuPercent: 0, uptimeSeconds: 10,
                                        tag: .process, isZombie: false))
        }
        let p = SessionEvent(name: "Notification", sessionId: "a", cwd: "/w/orbit", message: "Allow Bash?",
                             time: now.addingTimeInterval(-60), pids: [100], notificationType: "permission_prompt")
        let s = SessionAssembler.assemble(agents: [a], statuses: [], events: [p], defaultConfigDir: "/h/.claude",
                                          now: now).first
        XCTAssertEqual(s?.status, .needsYou("Allow Bash?"))
    }

    func testACodexQuestionIsFlaggedAndAPermissionRequestIsNot() {
        let question = CodexTurnRules.evaluate(events: [CodexEvent(type: "response_item", payloadType: "function_call",
                                                                   callId: "c1", name: "request_user_input")],
                                               hasRunningChild: false, fileModified: now.addingTimeInterval(-10), now: now)
        XCTAssertEqual(question?.asksQuestion, true)
        XCTAssertEqual(question?.status, .needsYou(CodexTurnRules.answerNote))
        let permission = CodexTurnRules.evaluate(events: [CodexEvent(type: "response_item", payloadType: "function_call",
                                                                     callId: "c1", name: "request_permissions")],
                                                 hasRunningChild: false, fileModified: now.addingTimeInterval(-10), now: now)
        XCTAssertEqual(permission?.asksQuestion, false)
        // Too fresh: still Working, so not a question yet.
        let fresh = CodexTurnRules.evaluate(events: [CodexEvent(type: "response_item", payloadType: "function_call",
                                                                callId: "c1", name: "request_user_input")],
                                            hasRunningChild: false, fileModified: now, now: now)
        XCTAssertEqual(fresh?.status, .working)

        let key = SessionActivity.key(pid: 100, startSec: 999_000)
        let codex = SessionAssembler.assemble(agents: [agent(kind: .codex)], statuses: [], events: [],
                                              defaultConfigDir: "/h/.claude", codexVerdicts: [key: question!], now: now)
        XCTAssertEqual(codex.first?.asksQuestion, true)
    }
}

// MARK: - The words

final class QuestionNoticeWordsTests: XCTestCase {
    private func session(_ status: SessionStatus, question: Bool, kind: ProcKind = .claudeCode) -> AgentSession {
        var s = AgentSession(pid: 10, startSec: 1, kind: kind, cwd: "/Users/x/orbit", configDir: nil, rootBytes: 1,
                             totalBytes: 2, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0,
                             status: status)
        s.asksQuestion = question
        return s
    }

    func testAQuestionSaysSoInTheTitle() {
        let q = session(.needsYou(SessionStateResolver.questionFallback), question: true)
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(q), "Claude Code in orbit is asking you a question")
        XCTAssertEqual(AgentNoticeRules.needsYouBody(q), AgentNoticeRules.questionBody)
        let codex = session(.needsYou(CodexTurnRules.answerNote), question: true, kind: .codex)
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(codex), "Codex in orbit is asking you a question")
        XCTAssertEqual(AgentNoticeRules.needsYouBody(codex), AgentNoticeRules.questionBody)
        let said = session(.needsYou("Claude has a question for you"), question: true)
        XCTAssertEqual(AgentNoticeRules.needsYouBody(said), "Claude has a question for you")
    }

    func testAPermissionNamesTheAgentAndTheSession() {
        let p = session(.needsYou("Claude needs your permission to use Bash"), question: false)
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(p), "Claude Code in orbit needs you")
        // The session's tab title, when Keel has read one, names it as its Now row does.
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(p, name: "API refactor"), "Claude Code in API refactor needs you")
        // With two or more accounts the app passes the session's account, so the person knows which one to go to.
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(p, name: "API refactor", account: "Work"),
                       "Claude Code in API refactor needs you (Work)")
        let q = session(.needsYou(SessionStateResolver.questionFallback), question: true)
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(q, account: "Personal"),
                       "Claude Code in orbit is asking you a question (Personal)")
        XCTAssertEqual(AgentNoticeRules.needsYouTitle(q, account: nil), "Claude Code in orbit is asking you a question")
        XCTAssertEqual(AgentNoticeRules.needsYouBody(p), "Claude needs your permission to use Bash")
    }

    func testTheMessageIsMadeOneSafeLine() {
        XCTAssertNil(AgentNoticeRules.questionMessage(nil))
        XCTAssertNil(AgentNoticeRules.questionMessage("  \n\t "))
        XCTAssertNil(AgentNoticeRules.questionMessage("Claude needs your permission"))
        XCTAssertNil(AgentNoticeRules.questionMessage("Claude is waiting for your input"))
        XCTAssertEqual(AgentNoticeRules.questionMessage("  Which one?\r\n\u{0007}React\tor Vue  "), "Which one? React or Vue")
        let long = String(repeating: "word ", count: 80)
        let cut = AgentNoticeRules.questionMessage(long) ?? ""
        XCTAssertLessThanOrEqual(cut.count, AgentNoticeRules.questionMessageLimit + 1)
        XCTAssertTrue(cut.hasSuffix("word\u{2026}"), cut)
        XCTAssertFalse(cut.contains("\n"))
        XCTAssertEqual(AgentNoticeRules.oneLine(String(repeating: "x", count: 10), limit: 4), "xxxx\u{2026}")
    }
}

// MARK: - The "Answer permission prompts in Keel" gate

final class QuestionAskGateTests: XCTestCase {
    private func waiting(pid: Int32?) -> AskPending {
        let request = AskRequest(id: "ab", agent: .claude, sessionId: "s", cwd: "/w/orbit", toolName: "Bash",
                                 summary: AskSummariser.summary(toolName: "Bash", toolInput: ["command": "ls"], cwd: "/w/orbit"),
                                 pids: [100], time: Date(), capSeconds: 120)
        return AskPending(request: request, sessionPid: pid, folder: "orbit")
    }

    func testAQuestionIsNeverHeldBack() {
        let list = [waiting(pid: 100)]
        XCTAssertTrue(AskRules.suppressesNeedsYou(sessionPid: 100, settingOn: true, pending: list))
        XCTAssertFalse(AskRules.suppressesNeedsYou(sessionPid: 100, settingOn: true, pending: list, isQuestion: true))
    }

    func testAHeldBannerGoesOutOnlyAfterATimeoutWhileTheSamePromptWaits() {
        XCTAssertTrue(AskRules.sendsHeldNeedsYou(heldKey: "at:1", currentKey: "at:1", released: true, stillAsking: false))
        XCTAssertFalse(AskRules.sendsHeldNeedsYou(heldKey: "at:1", currentKey: "at:1", released: false, stillAsking: false),
                       "answered in Keel or in the terminal: nothing more")
        XCTAssertFalse(AskRules.sendsHeldNeedsYou(heldKey: "at:1", currentKey: "at:2", released: true, stillAsking: false),
                       "a new prompt is announced on its own")
        XCTAssertFalse(AskRules.sendsHeldNeedsYou(heldKey: "at:1", currentKey: nil, released: true, stillAsking: false))
        XCTAssertFalse(AskRules.sendsHeldNeedsYou(heldKey: "at:1", currentKey: "at:1", released: true, stillAsking: true))
    }
}

// MARK: - The settings entry and its refresh

final class QuestionHookEntryTests: XCTestCase {
    private let fm = FileManager.default
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private func groups(_ settings: [String: Any], _ event: String) -> [[String: Any]] {
        ((settings["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }

    func testConnectAddsTheQuestionEntryWithItsMatcher() {
        let out = ClaudeSettingsEditor.connect(settings: [:], binDir: bin)
        let pre = groups(out, "PreToolUse")
        XCTAssertEqual(pre.count, 1)
        XCTAssertEqual(pre.first?["matcher"] as? String, "AskUserQuestion")
        let entry = (pre.first?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(entry?["command"] as? String, "\"\(bin)/keel-hook.sh\" PreToolUse")
        XCTAssertNil(entry?["timeout"])
    }

    func testTheGuardAndTheQuestionEntryLiveSideBySide() {
        let both = ClaudeSettingsEditor.addGuard(settings: ClaudeSettingsEditor.connect(settings: [:], binDir: bin), binDir: bin)
        XCTAssertEqual(groups(both, "PreToolUse").count, 2)
        let noGuard = ClaudeSettingsEditor.removeGuard(settings: both)
        XCTAssertEqual(groups(noGuard, "PreToolUse").first?["matcher"] as? String, "AskUserQuestion",
                       "removing the guard keeps the question entry")
        let gone = ClaudeSettingsEditor.disconnect(settings: both, originalStatusLine: nil)
        XCTAssertNil((gone["hooks"] as? [String: Any])?["PreToolUse"], "Disconnect removes both")
    }

    /// A profile Connected by an earlier Keel: every event but PreToolUse, plus a hook of the user's own.
    private var connectedBefore: [String: Any] {
        var hooks: [String: Any] = [:]
        for event in ClaudeSettingsEditor.hookEvents where event != "PreToolUse" {
            var group: [String: Any] = ["hooks": [["type": "command", "command": "\"\(bin)/keel-hook.sh\" \(event)"]]]
            if event == "PostToolUse" { group["matcher"] = "*" }
            hooks[event] = [group]
        }
        hooks["PreToolUse"] = [["matcher": "Bash", "hooks": [["type": "command", "command": "my-check.sh"]]]] as [[String: Any]]
        return ["statusLine": ["type": "command", "command": "\"\(bin)/keel-statusline.sh\""], "hooks": hooks,
                "model": "opus"]
    }

    func testAnEarlierConnectGetsOnlyTheMissingEntry() {
        let out = ClaudeSettingsEditor.addingMissingHooks(settings: connectedBefore, binDir: bin)
        let pre = groups(out, "PreToolUse")
        XCTAssertEqual(pre.count, 2)
        XCTAssertEqual(pre.first?["matcher"] as? String, "Bash", "the user's own group stays first")
        XCTAssertEqual(pre.last?["matcher"] as? String, "AskUserQuestion")
        XCTAssertEqual(out["model"] as? String, "opus")
        let again = ClaudeSettingsEditor.addingMissingHooks(settings: out, binDir: bin)
        XCTAssertTrue(NSDictionary(dictionary: again).isEqual(to: out), "nothing is doubled")
        // A profile that is not Connected is never touched.
        var notConnected = connectedBefore
        notConnected.removeValue(forKey: "statusLine")
        XCTAssertTrue(NSDictionary(dictionary: ClaudeSettingsEditor.addingMissingHooks(settings: notConnected, binDir: bin))
                        .isEqual(to: notConnected))
    }

    func testTheLaunchRefreshWritesTheEntryIntoAConnectedProfile() throws {
        let home = NSTemporaryDirectory() + "keel-question-refresh-" + UUID().uuidString
        defer { try? fm.removeItem(atPath: home) }
        let paths = Paths(home: home)
        let profile = home + "/.claude"
        try fm.createDirectory(atPath: profile, withIntermediateDirectories: true)
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: profile)
        // Take the entry out again, as an earlier Keel would have left the file.
        let url = profile + "/settings.json"
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: url)))
        var settings = try XCTUnwrap(written as? [String: Any])
        var hooks = try XCTUnwrap(settings["hooks"] as? [String: Any])
        hooks.removeValue(forKey: "PreToolUse")
        settings["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: settings).write(to: URL(fileURLWithPath: url))

        XCTAssertTrue(try integration.refreshHooks(profileDir: profile))
        XCTAssertFalse(try integration.refreshHooks(profileDir: profile), "the second time there is nothing to add")
        let reread = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: url)))
        let after = try XCTUnwrap(reread as? [String: Any])
        XCTAssertEqual(groups(after, "PreToolUse").first?["matcher"] as? String, "AskUserQuestion")

        // Not Connected, or no settings file: nothing is written, nothing is created.
        let other = home + "/.claude-other"
        try fm.createDirectory(atPath: other, withIntermediateDirectories: true)
        XCTAssertFalse(try integration.refreshHooks(profileDir: other))
        XCTAssertFalse(fm.fileExists(atPath: other + "/settings.json"))
    }
}
