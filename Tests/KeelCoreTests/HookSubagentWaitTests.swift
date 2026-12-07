// HookSubagentWaitTests.swift
// keel-hook.sh keeps one event file per session. A subagent's tool events carry the same session id, so before this
// rule one of them could replace a waiting permission prompt or question before Keel read it, and the person never got
// the notification. Now a subagent's tool event (its JSON has "agent_id") never replaces a prompt that waits; the main
// session's own next event still does. Run for real with /bin/sh against a throw-away HOME.
import XCTest
@testable import KeelCore

final class HookSubagentWaitTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var script: String { home + "/keel-hook.sh" }
    private var eventFile: String { paths.eventsDir + "/S1.json" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        base = NSTemporaryDirectory() + "keel-hook-subagent-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = GitFixture.realPath(base)
        try KeelScripts.hook.write(toFile: script, atomically: true, encoding: .utf8)
    }

    override func tearDown() {
        if !base.isEmpty { try? fm.removeItem(atPath: base) }
        super.tearDown()
    }

    private func waitRun(_ event: String, _ payload: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, event]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    private func waitLatest() -> SessionEvent? {
        guard let data = fm.contents(atPath: eventFile) else { return nil }
        return HookEventParser.parse(data: data)
    }

    private func waitNotification(_ kind: String, _ message: String) -> String {
        #"{"session_id":"S1","cwd":"/w/orbit","hook_event_name":"Notification","message":"\#(message)","notification_type":"\#(kind)"}"#
    }

    private let subagentTool = #"{"session_id":"S1","cwd":"/w/orbit","agent_id":"a1","agent_type":"Explore","hook_event_name":"PostToolUse","tool_name":"Read"}"#
    private let mainTool = #"{"session_id":"S1","cwd":"/w/orbit","hook_event_name":"PostToolUse","tool_name":"Bash"}"#

    func testASubagentsToolEventNeverReplacesAWaitingPermissionPrompt() throws {
        try waitRun("Notification", waitNotification("permission_prompt", "Claude needs your permission to use Bash"))
        let before = try XCTUnwrap(fm.contents(atPath: eventFile))
        try waitRun("PostToolUse", subagentTool)
        XCTAssertEqual(fm.contents(atPath: eventFile), before, "the prompt is still there for Keel to read")
        XCTAssertEqual(waitLatest().map { SessionStateResolver.isApprovablePrompt($0) }, true)

        // The main session's own next event ends the wait, as before.
        try waitRun("PostToolUse", mainTool)
        XCTAssertEqual(waitLatest()?.name, "PostToolUse")
        XCTAssertEqual(waitLatest()?.toolName, "Bash")
    }

    func testASubagentsToolEventNeverReplacesAnOpenQuestion() throws {
        try waitRun("PreToolUse", #"{"session_id":"S1","cwd":"/w/orbit","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}"#)
        try waitRun("PostToolUse", subagentTool)
        XCTAssertEqual(waitLatest()?.toolName, "AskUserQuestion")
        XCTAssertEqual(waitLatest().map { SessionStateResolver.isQuestion($0) }, true)
    }

    func testWithNothingWaitingASubagentsEventIsWrittenAsBefore() throws {
        for waitingNot in [waitNotification("idle_prompt", "Claude is waiting for your input"),
                           waitNotification("", "Claude is waiting for your input"),
                           waitNotification("elicitation_response", "sent")] {
            try waitRun("Notification", waitingNot)
            try waitRun("PostToolUse", subagentTool)
            XCTAssertEqual(waitLatest()?.toolName, "Read", waitingNot)
        }
        try fm.removeItem(atPath: eventFile)
        try waitRun("PostToolUse", subagentTool)
        XCTAssertEqual(waitLatest()?.toolName, "Read", "no file yet")
    }

    func testAnAgentIdInsideATextIsNotASubagent() throws {
        try waitRun("Notification", waitNotification("permission_prompt", "Claude needs your permission"))
        // A main-session event whose text mentions "agent_id": escaped inside a string, so it is not the field.
        try waitRun("PostToolUse", #"{"session_id":"S1","cwd":"/w/orbit","tool_name":"Bash","tool_response":{"stdout":"\"agent_id\": 1"}}"#)
        XCTAssertEqual(waitLatest()?.name, "PostToolUse")
    }
}
