// CodexTurnTests.swift
// Unit tests for Codex "Needs you": the rollout line extractor (it keeps five short fields and
// nothing else), the rules that read the event types, the file reader, how the verdict reaches a
// session, and the notification rules for "needs you" and "finished".
import XCTest
@testable import KeelCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func ev(_ type: String, _ payload: String? = nil, call: String? = nil, name: String? = nil,
                at timestamp: String? = nil) -> CodexEvent {
    CodexEvent(type: type, payloadType: payload, callId: call, name: name, timestamp: timestamp)
}

private func call(_ id: String, name: String = "shell", type: String = "function_call") -> CodexEvent {
    ev("response_item", type, call: id, name: name)
}

private func output(_ id: String, type: String = "function_call_output") -> CodexEvent {
    ev("response_item", type, call: id)
}

private func msg(_ payload: String, at timestamp: String? = nil) -> CodexEvent {
    ev("event_msg", payload, at: timestamp)
}

// MARK: - The line extractor

final class CodexEventExtractorTests: XCTestCase {
    private func parse(_ text: String) -> CodexEvent? {
        CodexEventExtractor.event(fromLine: Data(text.utf8))
    }

    func testKeepsTheFiveFacts() {
        let line = """
        {"timestamp":"2026-05-17T10:00:01.123Z","type":"response_item","payload":{"type":"function_call","name":"shell","call_id":"call_1","arguments":"{\\"command\\":[\\"echo\\",\\"hello\\"]}"}}
        """
        let event = parse(line)
        XCTAssertEqual(event, CodexEvent(type: "response_item", payloadType: "function_call", callId: "call_1",
                                         name: "shell", timestamp: "2026-05-17T10:00:01.123Z"))
    }

    func testContentFieldsAreDropped() {
        let secret = "SECRET-PROMPT-TEXT"
        let lines = [
            "{\"type\":\"response_item\",\"payload\":{\"type\":\"message\",\"role\":\"user\",\"content\":[{\"type\":\"input_text\",\"text\":\"\(secret)\"}]}}",
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"agent_message\",\"message\":\"\(secret)\"}}",
            "{\"type\":\"response_item\",\"payload\":{\"type\":\"function_call_output\",\"call_id\":\"c\",\"output\":\"\(secret)\"}}",
            "{\"type\":\"response_item\",\"payload\":{\"type\":\"function_call\",\"name\":\"shell\",\"call_id\":\"c\",\"arguments\":\"\(secret)\"}}",
            "{\"type\":\"turn_context\",\"payload\":{\"cwd\":\"/Users/me/\(secret)\",\"model\":\"gpt\"}}"
        ]
        for line in lines {
            guard let event = parse(line) else { XCTFail("not parsed: \(line)"); continue }
            let fields = Mirror(reflecting: event).children
            XCTAssertEqual(fields.compactMap { $0.label }, CodexEvent.keptFieldNames)
            for field in fields {
                let text = String(describing: field.value)
                XCTAssertFalse(text.contains(secret), "\(field.label ?? "?") kept content")
            }
        }
    }

    func testOverlongValuesAreCut() {
        let long = String(repeating: "x", count: 300)
        let event = parse("{\"type\":\"response_item\",\"payload\":{\"type\":\"function_call\",\"name\":\"\(long)\"}}")
        XCTAssertEqual(event?.name?.count, CodexEventExtractor.maxFieldLength)
    }

    func testGarbageLinesAreIgnored() {
        for text in ["", "not json", "[1, 2, 3]", "{\"nope\": 1}", "{\"type\": 5}", "{\"type\": \"\"}", "{\"type\": \"a\"", "null"] {
            XCTAssertNil(parse(text), text)
        }
    }

    func testMissingPayloadIsFine() {
        XCTAssertEqual(parse("{\"type\":\"turn_context\"}"), ev("turn_context"))
    }
}

// MARK: - The rules

final class CodexTurnRulesTests: XCTestCase {
    private func verdict(_ events: [CodexEvent], child: Bool = false, quiet: TimeInterval) -> CodexVerdict? {
        CodexTurnRules.evaluate(events: events, hasRunningChild: child, fileModified: now.addingTimeInterval(-quiet),
                                now: now)
    }

    func testAPendingCallWithNoChildAndAQuietFileNeedsYou() {
        let v = verdict([msg("task_started"), call("call_1")], quiet: 5)
        XCTAssertEqual(v?.status, .needsYou("Waiting for approval to run a command"))
        XCTAssertEqual(v?.callId, "call_1")
    }

    func testAPendingCallWithARunningChildIsWorking() {
        let v = verdict([msg("task_started"), call("call_1")], child: true, quiet: 60)
        XCTAssertEqual(v?.status, .working)
        XCTAssertEqual(v?.note, "Running a command")
        XCTAssertNil(v?.callId)
    }

    func testAFileWrittenAMomentAgoIsStillWorking() {
        XCTAssertEqual(verdict([call("call_1")], quiet: 1)?.status, .working)
        XCTAssertEqual(verdict([call("call_1")], quiet: 3)?.status, .needsYou("Waiting for approval to run a command"))
    }

    func testApplyPatchHasItsOwnWording() {
        let v = verdict([call("call_9", name: "apply_patch", type: "custom_tool_call")], quiet: 10)
        XCTAssertEqual(v?.status, .needsYou("Waiting for approval to apply changes"))
        XCTAssertEqual(v?.callId, "call_9")
    }

    func testLocalShellCallsCountToo() {
        let v = verdict([ev("response_item", "local_shell_call", call: "ls_1")], quiet: 10)
        XCTAssertEqual(v?.status, .needsYou("Waiting for approval to run a command"))
    }

    func testAMatchedCallIsNotPending() {
        let v = verdict([call("call_1"), output("call_1")], quiet: 5)
        XCTAssertEqual(v?.status, .working)   // written 5 s ago: busy, but not waiting
        XCTAssertNil(v?.callId)
        XCTAssertNil(verdict([call("call_1"), output("call_1")], quiet: 60))
    }

    func testCustomToolOutputsMatchToo() {
        let events = [call("c1", name: "apply_patch", type: "custom_tool_call"), output("c1", type: "custom_tool_call_output")]
        XCTAssertNil(verdict(events, quiet: 60))
    }

    func testOnlyTheUnmatchedCallWaits() {
        let events = [call("a"), call("b"), output("a")]
        XCTAssertEqual(verdict(events, quiet: 10)?.callId, "b")
    }

    func testACallWithoutAnIdCannotBeTracked() {
        // An output is matched to its call by call_id: a call without one could never be cleared again,
        // so it would read as "waiting" for ever. It is ignored.
        XCTAssertNil(verdict([ev("response_item", "function_call", name: "shell")], quiet: 60))
        XCTAssertNil(verdict([ev("response_item", "function_call", name: "shell")], quiet: 10)?.callId)
    }

    func testTaskCompleteIsIdle() {
        let v = verdict([call("c"), output("c"), msg("agent_message"), msg("task_complete", at: "2026-05-17T10:05:00Z")],
                        quiet: 4)
        XCTAssertEqual(v?.status, .idle)
        XCTAssertEqual(v?.note, "Finished · your turn")
        XCTAssertEqual(v?.finishedToken, "2026-05-17T10:05:00Z")
        XCTAssertEqual(verdict([msg("turn_complete")], quiet: 100)?.status, .idle)
    }

    func testBookkeepingLinesAfterTheEndDoNotHideIt() {
        let events = [msg("task_complete", at: "t1"), msg("token_count"), ev("turn_context"), ev("session_meta")]
        XCTAssertEqual(verdict(events, quiet: 20)?.status, .idle)
        XCTAssertEqual(verdict(events, quiet: 20)?.finishedToken, "t1")
    }

    func testANewTurnAfterTheEndIsWorking() {
        let events = [msg("task_complete", at: "t1"), msg("task_started")]
        XCTAssertEqual(verdict(events, quiet: 2)?.status, .working)
        // The model can think for minutes without writing a line: an open turn stays Working ...
        XCTAssertEqual(verdict(events, quiet: 60)?.status, .working)
        // ... but not for ever (then the CPU rule decides).
        XCTAssertNil(verdict(events, quiet: SessionStateResolver.workingWindow + 60))
    }

    func testAnAgentMessageIsNotTheEndOfATurn() {
        // Codex writes messages in the middle of a turn: only task_complete ends it.
        let events = [call("c"), output("c"), msg("agent_message", at: "m1")]
        XCTAssertEqual(verdict(events, quiet: 4)?.status, .working)
        XCTAssertNil(verdict(events, quiet: 12))   // no verdict: the CPU rule decides, and nothing says "finished"
        XCTAssertNil(verdict(events, quiet: 12)?.finishedToken)
    }

    func testMessagesAndReasoningAfterTheEndDoNotHideIt() {
        let events = [msg("task_complete", at: "t1"), ev("response_item", "message"), ev("response_item", "reasoning")]
        XCTAssertEqual(verdict(events, quiet: 20)?.status, .idle)
        XCTAssertEqual(verdict(events, quiet: 20)?.finishedToken, "t1")
    }

    func testAnInterruptedTurnDoesNotLookLikeAnApprovalPrompt() {
        let events = [call("c1"), msg("turn_aborted")]
        XCTAssertNil(verdict(events, quiet: 300))
        // A new prompt voids the old call; the new turn is open, so the session is Working (for a while).
        let started = [call("c1"), msg("user_message")]
        XCTAssertEqual(verdict(started, quiet: 300)?.status, .working)
        XCTAssertNil(verdict(started, quiet: SessionStateResolver.workingWindow + 60))
    }

    func testACallBeforeANewTurnIsVoid() {
        let events = [call("old"), msg("task_complete", at: "t"), msg("task_started"), ev("response_item", "reasoning")]
        let v = verdict(events, quiet: 100)
        XCTAssertEqual(v?.status, .working)
        XCTAssertNil(v?.callId)
    }

    func testTaskCompleteClearsAWaitingCall() {
        let events = [call("c1"), msg("task_complete", at: "t")]
        XCTAssertEqual(verdict(events, quiet: 60)?.status, .idle)
    }

    func testAnMcpToolIsWorkingFirstAndSoftlyWaitingAfterThirtySeconds() {
        // An MCP tool does not normally ask, and Codex does not write whether it did: Working for 30 s ...
        for name in ["context7__get_docs", "mcp_search"] {
            XCTAssertEqual(verdict([call("c", name: name)], quiet: 29)?.status, .working, name)
            XCTAssertNil(verdict([call("c", name: name)], quiet: 29)?.note, name)
            XCTAssertNil(verdict([call("c", name: name)], quiet: 29)?.callId, name)
        }
        // ... then the row says what it waits on. Still Working: never Needs you, so no notification.
        let v = verdict([call("c", name: "context7__get_docs")], quiet: 30)
        XCTAssertEqual(v?.status, .working)
        XCTAssertEqual(v?.note, "Waiting on context7__get_docs \u{00B7} may need approval")
        XCTAssertEqual(v?.note, CodexTurnRules.mayNeedApprovalNote("context7__get_docs"))
        XCTAssertNil(v?.callId)
        XCTAssertFalse(verdict([call("c", name: "context7__get_docs")], quiet: 600)?.status.isNeedsYou ?? true)
        // A running command process says nothing about an MCP tool.
        let withChild = CodexTurnRules.evaluate(events: [call("c", name: "mcp_search")], hasRunningChild: true,
                                                fileModified: now.addingTimeInterval(-60), now: now)
        XCTAssertEqual(withChild?.status, .working)
        XCTAssertEqual(withChild?.note, "Waiting on mcp_search \u{00B7} may need approval")
    }

    func testCodexsOwnWaitingToolsNeverAsk() {
        // wait_agent blocks for minutes while a sub-agent works: Working, with no note, for as long as it takes.
        for name in ["wait_agent", "spawn_agent", "update_plan", "view_image", "sleep", "tool_search", "exec", "wait"] {
            XCTAssertTrue(CodexTurnRules.neverAsks.contains(name), name)
            let v = verdict([call("c", name: name)], quiet: 600)
            XCTAssertEqual(v?.status, .working, name)
            XCTAssertNil(v?.note, name)
            XCTAssertNil(v?.callId, name)
        }
    }

    func testCodexsInternalToolsAreKnownByTheirRealNames() {
        // Names from the Codex source (core/src/tools/handlers): the clock is "curr_time".
        for name in ["curr_time", "new_context", "interrupt_agent", "list_mcp_resources",
                     "list_mcp_resource_templates", "read_mcp_resource", "list_available_plugins_to_install",
                     "send_message_to_user_async"] {
            XCTAssertTrue(CodexTurnRules.neverAsks.contains(name), name)
            XCTAssertEqual(verdict([call("c", name: name)], quiet: 600)?.status, .working, name)
            XCTAssertNil(verdict([call("c", name: name)], quiet: 600)?.note, name)
        }
        XCTAssertFalse(CodexTurnRules.neverAsks.contains("current_time"))
    }

    func testASoftWaitStopsCountingAsWorkForAwakeAfterTenMinutes() {
        let name = "context7__get_docs"
        // Working, calm line, still counted: a tool can run for minutes.
        XCTAssertEqual(verdict([call("c", name: name)], quiet: 10)?.countsAsWork, true)
        XCTAssertEqual(verdict([call("c", name: name)], quiet: 599)?.countsAsWork, true)
        XCTAssertEqual(verdict([call("c", name: name)], quiet: 599)?.note, CodexTurnRules.mayNeedApprovalNote(name))
        // After ten quiet minutes the row still says Working with the same line, but Awake lets go.
        let late = verdict([call("c", name: name)], quiet: CodexTurnRules.softWorkLimitSeconds)
        XCTAssertEqual(late?.status, .working)
        XCTAssertEqual(late?.note, CodexTurnRules.mayNeedApprovalNote(name))
        XCTAssertEqual(late?.countsAsWork, false)
    }

    func testEveryOtherVerdictCountsAsWork() {
        XCTAssertEqual(verdict([msg("task_started"), call("c")], quiet: 5)?.countsAsWork, true)     // Needs you
        XCTAssertEqual(verdict([msg("task_started"), call("c")], child: true, quiet: 5000)?.countsAsWork, true)
        XCTAssertEqual(verdict([msg("task_started")], quiet: 60)?.countsAsWork, true)
        XCTAssertEqual(verdict([call("c", name: "wait_agent")], quiet: 5000)?.countsAsWork, true)
    }

    func testAToolThatAsksTheUserWaitsForTheUser() {
        for name in ["request_user_input", "request_permissions", "request_plugin_install"] {
            XCTAssertTrue(CodexTurnRules.asksUser.contains(name), name)
            XCTAssertEqual(verdict([call("c", name: name)], quiet: 1)?.status, .working, name)
            let v = verdict([call("c", name: name)], quiet: 5)
            XCTAssertEqual(v?.status, .needsYou("Waiting for your answer"), name)
            XCTAssertEqual(v?.callId, "c", name)
        }
    }

    // MARK: - A turn start that fell out of the 64 KB window

    private func withPrior(_ events: [CodexEvent], prior: String?, quiet: TimeInterval) -> CodexVerdict? {
        CodexTurnRules.evaluate(events: events, hasRunningChild: false,
                                fileModified: now.addingTimeInterval(-quiet), now: now, priorBoundary: prior)
    }

    func testAnOpenTurnWhoseStartIsOutsideTheWindowStaysWorking() {
        let window = [ev("response_item", "reasoning"), ev("event_msg", "token_count")]
        XCTAssertNil(withPrior(window, prior: nil, quiet: 120))                       // the old blind spot
        XCTAssertEqual(withPrior(window, prior: "task_started", quiet: 120)?.status, .working)
        XCTAssertEqual(withPrior(window, prior: "turn_started", quiet: 120)?.status, .working)
        // ... but not for ever: the 15 minute limit still applies.
        XCTAssertNil(withPrior(window, prior: "task_started", quiet: SessionStateResolver.workingWindow + 60))
    }

    func testAClosedTurnBeforeTheWindowDoesNotMakeItWorking() {
        let window = [ev("response_item", "reasoning")]
        for prior in ["task_complete", "turn_complete", "turn_aborted", "shutdown_complete"] {
            XCTAssertNil(withPrior(window, prior: prior, quiet: 120), prior)
        }
    }

    func testABoundaryInsideTheWindowOverridesTheCarriedOne() {
        XCTAssertEqual(withPrior([msg("task_complete", at: "t")], prior: "task_started", quiet: 120)?.status, .idle)
        XCTAssertEqual(withPrior([msg("task_started")], prior: "task_complete", quiet: 120)?.status, .working)
        XCTAssertNil(withPrior([msg("turn_aborted")], prior: "task_started", quiet: 120))
    }

    func testOnlyApprovalCapableCallsCanAskRightAway() {
        for name in ["shell", "shell_command", "exec_command", "local_shell", "container.exec", "apply_patch", "write_stdin"] {
            XCTAssertTrue(verdict([call("c", name: name)], quiet: 5)?.status.isNeedsYou ?? false, name)
        }
        // A custom tool other than apply_patch is not one.
        XCTAssertEqual(verdict([call("c", name: "other", type: "custom_tool_call")], quiet: 5)?.status, .working)
    }

    func testOtherPendingItemsAreNeverApprovals() {
        for kind in ["web_search_call", "image_generation_call", "tool_search_call"] {
            XCTAssertNil(verdict([ev("response_item", kind, call: "w", name: "x")], quiet: 60), kind)
        }
    }

    func testACommandThatStartedBeforeTheCallDoesNotCountAsRunning() {
        // A dev server that has been running for hours is a child of Codex too, but it is not the
        // command this call is waiting to start.
        let called = ISO8601DateFormatter().date(from: "2026-05-17T10:00:10Z") ?? now
        let waiting = ev("response_item", "function_call", call: "c1", name: "shell", at: "2026-05-17T10:00:10Z")
        let later = called.addingTimeInterval(30)
        func evaluate(childStarted: Date) -> CodexVerdict? {
            CodexTurnRules.evaluate(events: [waiting], hasRunningChild: true,
                                    fileModified: later.addingTimeInterval(-20), now: later,
                                    newestChildStart: childStarted)
        }
        // The child started an hour before the call: Codex is waiting for approval.
        XCTAssertTrue(evaluate(childStarted: called.addingTimeInterval(-3_600))?.status.isNeedsYou ?? false)
        // The child started just after the call: it is the command.
        XCTAssertEqual(evaluate(childStarted: called.addingTimeInterval(1))?.status, .working)
        XCTAssertEqual(evaluate(childStarted: called.addingTimeInterval(1))?.note, "Running a command")
    }

    func testWriteStdinCountsAnyRunningCommand() {
        let waiting = ev("response_item", "function_call", call: "c1", name: "write_stdin", at: "2026-05-17T10:00:10Z")
        let long = CodexTurnRules.evaluate(events: [waiting], hasRunningChild: true,
                                           fileModified: now.addingTimeInterval(-60), now: now,
                                           newestChildStart: now.addingTimeInterval(-86_400))
        XCTAssertEqual(long?.status, .working)
    }

    // The state of the command, answered by the caller (CodexCommandRules, from the environment ids).

    private func ask(_ events: [CodexEvent], quiet: TimeInterval, observable: Bool = true,
                     state: CodexCommandState, asked: ((CodexPendingCall) -> Void)? = nil) -> CodexVerdict? {
        CodexTurnRules.evaluate(events: events, hasRunningChild: false,
                                fileModified: now.addingTimeInterval(-quiet), now: now,
                                command: { pending in
                                    asked?(pending)
                                    return state
                                }, observable: observable)
    }

    func testARunningCommandIsWorkingWhatEverTheQuiet() {
        let v = ask([call("c1")], quiet: 60, state: .running)
        XCTAssertEqual(v?.status, .working)
        XCTAssertEqual(v?.note, "Running a command")
        XCTAssertNil(v?.callId)
    }

    func testACommandThatHasNotStartedWaitsForApprovalWhenTheConversationIsKnown() {
        let v = ask([call("c1")], quiet: 10, state: .notStarted)
        XCTAssertEqual(v?.status, .needsYou("Waiting for approval to run a command"))
        XCTAssertEqual(v?.callId, "c1")
        XCTAssertEqual(ask([call("c1")], quiet: 1, state: .notStarted)?.status, .working)
        let patch = ask([call("c2", name: "apply_patch", type: "custom_tool_call")], quiet: 10, state: .notStarted)
        XCTAssertEqual(patch?.status, .needsYou("Waiting for approval to apply changes"))
    }

    func testAGuessedConversationNeverMakesNeedsYou() {
        // Not observable: the pairing between the session and the conversation is a guess.
        let early = ask([call("c1")], quiet: 10, observable: false, state: .notStarted)
        XCTAssertEqual(early?.status, .working)
        XCTAssertNil(early?.callId)
        let late = ask([call("c1")], quiet: 45, observable: false, state: .notStarted)
        XCTAssertEqual(late?.status, .working)
        XCTAssertEqual(late?.note, "Running a command or waiting for approval")
        XCTAssertNil(late?.callId)
        // A running command is still a running command.
        XCTAssertEqual(ask([call("c1")], quiet: 45, observable: false, state: .running)?.note, "Running a command")
    }

    func testAnUnknownCommandStateNeverMakesNeedsYou() {
        for quiet in [1.0, 10.0, 29.0, 31.0, 600.0] {
            let v = ask([call("c1")], quiet: quiet, state: .unknown)
            XCTAssertEqual(v?.status, .working, "\(quiet)")
            XCTAssertNil(v?.callId, "\(quiet)")
        }
        XCTAssertNil(ask([call("c1")], quiet: 10, state: .unknown)?.note)
        XCTAssertEqual(ask([call("c1")], quiet: 31, state: .unknown)?.note, CodexTurnRules.unsureCommandNote)
    }

    func testWithoutAClosureAnUnobservableSessionIsSoftToo() {
        let v = CodexTurnRules.evaluate(events: [call("c1")], hasRunningChild: false,
                                        fileModified: now.addingTimeInterval(-60), now: now, observable: false)
        XCTAssertEqual(v?.status, .working)
        XCTAssertEqual(v?.note, CodexTurnRules.unsureCommandNote)
    }

    func testTheCommandIsAskedOnlyForACallThatCouldBeAnApprovalAndOnlyOnce() {
        var asked: [CodexPendingCall] = []
        _ = ask([call("c1", name: "shell")], quiet: 10, state: .running) { asked.append($0) }
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(asked.first?.callId, "c1")
        XCTAssertEqual(asked.first?.name, "shell")

        asked = []
        for name in ["context7__get_docs", "wait_agent", "request_user_input"] {
            _ = ask([call("c1", name: name)], quiet: 10, state: .running) { asked.append($0) }
        }
        _ = ask([msg("task_complete"), msg("task_started")], quiet: 10, state: .running) { asked.append($0) }
        XCTAssertTrue(asked.isEmpty, "the process environments are read only when an approval is possible")
    }

    func testThePendingCallCarriesItsTime() {
        var seen: CodexPendingCall?
        let waiting = ev("response_item", "function_call", call: "c1", name: "shell", at: "2026-05-17T10:00:10Z")
        _ = ask([waiting], quiet: 10, state: .running) { seen = $0 }
        XCTAssertNotNil(seen?.timestamp)
        XCTAssertEqual(seen?.timestamp, CodexTurnRules.parseTime("2026-05-17T10:00:10Z"))
    }

    func testTheSoftVerdictsCarryNoCallIdSoNothingIsAnnounced() {
        // No call id and not Needs you: AgentNoticeRules has nothing to announce.
        let candidates: [CodexVerdict?] = [
            ask([call("c")], quiet: 100, state: .unknown),
            ask([call("c")], quiet: 100, observable: false, state: .notStarted),
            verdict([call("c", name: "mcp_x")], quiet: 100),
            verdict([call("c", name: "wait_agent")], quiet: 100)
        ]
        for candidate in candidates {
            XCTAssertEqual(candidate?.status, .working)
            XCTAssertNil(candidate?.callId)
        }
    }

    func testRolloutTimestamps() {
        XCTAssertNotNil(CodexTurnRules.parseTime("2026-05-17T10:00:01.123Z"))
        XCTAssertNotNil(CodexTurnRules.parseTime("2026-05-17T10:00:01Z"))
        XCTAssertNil(CodexTurnRules.parseTime("yesterday"))
        XCTAssertNil(CodexTurnRules.parseTime(nil))
    }

    func testAFileOlderThanTheProcessSaysNothingAboutIt() {
        let start: UInt64 = 1_799_999_000
        XCTAssertFalse(CodexTurnRules.fileCoversProcess(modified: Date(timeIntervalSince1970: 1_799_998_000), startSec: start))
        XCTAssertTrue(CodexTurnRules.fileCoversProcess(modified: Date(timeIntervalSince1970: 1_799_999_000), startSec: start))
        XCTAssertTrue(CodexTurnRules.fileCoversProcess(modified: Date(timeIntervalSince1970: 1_800_000_000), startSec: start))
    }

    func testOtherItemTypesAreNeverPending() {
        // A web search is not a command the user approves.
        XCTAssertNil(verdict([ev("response_item", "web_search_call", call: "w"), ev("response_item", "reasoning")], quiet: 60))
    }

    func testARecentWriteIsWorking() {
        XCTAssertEqual(verdict([ev("response_item", "reasoning")], quiet: 2)?.status, .working)
        XCTAssertNil(verdict([ev("response_item", "reasoning")], quiet: 30))
    }

    func testNoEventsNoOpinion() {
        XCTAssertNil(verdict([], quiet: 60))
        XCTAssertEqual(verdict([], quiet: 1)?.status, .working)
    }

    func testOnlyTheNewestEventsAreLookedAt() {
        var events = [call("ancient")]
        for _ in 0..<CodexTurnRules.maxEvents { events.append(ev("response_item", "reasoning")) }
        XCTAssertNil(verdict(events, quiet: 60))
    }

    func testTheNoticeKeyIsTheCallId() {
        let first = verdict([call("call_A")], quiet: 10)
        let second = verdict([call("call_A"), output("call_A"), call("call_B")], quiet: 10)
        XCTAssertNotEqual(first?.callId, second?.callId)
    }
}

// MARK: - The reader

final class CodexRolloutReaderTests: XCTestCase {
    private var root: URL!
    /// The fake session's start time, fixed once per test: `request()` must name the same session (pid and start)
    /// on every call. Read from the clock on each call, a second boundary between two reads made a new session,
    /// which is not offered the file the first one already holds.
    private var started: UInt64 = 0

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tend-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        started = UInt64(Date().timeIntervalSince1970) - 600
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(day: String = "2026/05/17", file: String = "rollout-2026-05-17T10-00-00-abc.jsonl",
                       lines: [String]) throws -> String {
        let folder = root.appendingPathComponent("sessions/" + day)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent(file).path
        try (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    private func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    private func meta(_ cwd: String) -> String {
        "{\"timestamp\":\"t0\",\"type\":\"session_meta\",\"payload\":{\"id\":\"abc\",\"cwd\":\"\(cwd)\"}}"
    }

    private func request(cwd: String? = "/work/app", pid: Int32 = 2_000_000_001) -> CodexRolloutRequest {
        CodexRolloutRequest(pid: pid, startSec: started, cwd: cwd, codexHome: root.path)
    }

    func testFindsTheFileByWorkingDirectoryAndReadsTheEvents() throws {
        _ = try write(lines: [
            meta("/work/app"),
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}",
            "{\"type\":\"response_item\",\"payload\":{\"type\":\"function_call\",\"name\":\"shell\",\"call_id\":\"c1\",\"arguments\":\"SECRET\"}}"
        ])
        let reader = CodexRolloutReader()
        let result = reader.read(request(), now: Date())
        XCTAssertEqual(result?.events.map { $0.type }, ["session_meta", "event_msg", "response_item"])
        XCTAssertEqual(result?.events.last?.callId, "c1")
        XCTAssertEqual(reader.trackedCount, 1)
    }

    func testAnotherFoldersFileIsNotUsed() throws {
        _ = try write(lines: [meta("/work/other"), "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}"])
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date()))
    }

    func testNoWorkingDirectoryNoGuess() throws {
        _ = try write(lines: [meta("/work/app")])
        XCTAssertNil(CodexRolloutReader().read(request(cwd: nil), now: Date()))
    }

    func testAFileOlderThanTheProcessIsNotOurs() throws {
        let path = try write(lines: [meta("/work/app")])
        let old = Date().addingTimeInterval(-86_400)
        try FileManager.default.setAttributes([.modificationDate: old, .creationDate: old], ofItemAtPath: path)
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date()))
    }

    func testTwoSessionsInOneFolderDoNotShareAFile() throws {
        _ = try write(file: "rollout-2026-05-17T10-00-00-aaa.jsonl", lines: [meta("/work/app")])
        let reader = CodexRolloutReader()
        XCTAssertNotNil(reader.read(request(pid: 2_000_000_001), now: Date()))
        // The only file is taken, so a second session finds none.
        XCTAssertNil(reader.read(request(pid: 2_000_000_002), now: Date()))
    }

    func testOnlyTheTailOfABigFileIsRead() throws {
        var lines = [meta("/work/app")]
        let filler = String(repeating: "y", count: 400)
        for i in 0..<1_000 {
            lines.append("{\"type\":\"response_item\",\"payload\":{\"type\":\"reasoning\",\"summary\":\"\(filler)\(i)\"}}")
        }
        lines.append("{\"timestamp\":\"end\",\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}")
        let path = try write(lines: lines)
        let size = (try FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.intValue ?? 0
        XCTAssertGreaterThan(size, 300_000)

        let result = CodexRolloutReader().read(request(), now: Date())
        XCTAssertEqual(result?.events.last?.payloadType, "task_complete")
        XCTAssertEqual(result?.events.last?.timestamp, "end")
        XCTAssertLessThanOrEqual(result?.events.count ?? 0, CodexTurnRules.maxEvents)
        // Every kept line was a whole line (a cut first line is dropped).
        XCTAssertTrue(result?.events.allSatisfy { $0.type == "response_item" || $0.type == "event_msg" } ?? false)
    }

    func testAChangedFileIsReadAgainAndAnUnchangedOneIsNot() throws {
        let path = try write(lines: [meta("/work/app")])
        let reader = CodexRolloutReader()
        XCTAssertEqual(reader.read(request(), now: Date())?.events.count, 1)
        let handle = FileHandle(forWritingAtPath: path)
        handle?.seekToEndOfFile()
        handle?.write(Data("{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n".utf8))
        try? handle?.close()
        XCTAssertEqual(reader.read(request(), now: Date())?.events.count, 2)
        XCTAssertEqual(reader.read(request(), now: Date())?.events.count, 2)
    }

    // MARK: - A turn start outside the 64 KB window

    private func fillerLine(_ i: Int) -> String {
        let filler = String(repeating: "y", count: 400)
        return "{\"type\":\"response_item\",\"payload\":{\"type\":\"reasoning\",\"summary\":\"\(filler)\(i)\"}}"
    }

    private func append(_ lines: [String], to path: String) throws {
        let handle = FileHandle(forWritingAtPath: path)
        handle?.seekToEndOfFile()
        handle?.write(Data((lines.joined(separator: "\n") + "\n").utf8))
        try handle?.close()
    }

    func testATurnStartOutsideTheWindowIsFoundAndCarried() throws {
        var lines = [meta("/work/app"), "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}"]
        for i in 0..<600 { lines.append(fillerLine(i)) }     // about 250 KB: the start is far outside the last 64 KB
        let path = try write(lines: lines)
        let reader = CodexRolloutReader()

        let first = reader.read(request(), now: Date())
        XCTAssertFalse(first?.events.contains { $0.payloadType == "task_started" } ?? true)
        XCTAssertEqual(first?.carriedBoundary, "task_started")

        // More output, still no boundary in the window: the answer is carried, not searched for again.
        try append((0..<50).map { fillerLine(1_000 + $0) }, to: path)
        XCTAssertEqual(reader.read(request(), now: Date())?.carriedBoundary, "task_started")

        // The turn ends: the boundary is now inside the window and wins.
        try append(["{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}"], to: path)
        XCTAssertEqual(reader.read(request(), now: Date())?.carriedBoundary, "task_complete")
    }

    func testAFileWithoutAnyBoundaryCarriesNone() throws {
        var lines = [meta("/work/app")]
        for i in 0..<600 { lines.append(fillerLine(i)) }
        _ = try write(lines: lines)
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date())?.carriedBoundary)
    }

    func testTheBoundarySearchReadsNamesAsTextAndIgnoresQuotedMentions() throws {
        // A log line whose TEXT mentions a boundary (quotes are escaped in the file) is not a boundary.
        var lines = [meta("/work/app"),
                     "{\"type\":\"response_item\",\"payload\":{\"type\":\"reasoning\",\"summary\":\"it printed \\\"type\\\":\\\"task_started\\\"\"}}"]
        for i in 0..<600 { lines.append(fillerLine(i)) }
        _ = try write(lines: lines)
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date())?.carriedBoundary)
    }

    func testTheNewestBoundaryOfAChunkWins() {
        let chunk = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n"
            + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}\n"
            + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n"
        XCTAssertEqual(CodexRolloutReader.lastBoundaryName(inChunk: Data(chunk.utf8)), "task_started")
        let ended = "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n"
            + "{\"type\":\"event_msg\",\"payload\":{\"type\":\"turn_aborted\"}}\n"
        XCTAssertEqual(CodexRolloutReader.lastBoundaryName(inChunk: Data(ended.utf8)), "turn_aborted")
        XCTAssertNil(CodexRolloutReader.lastBoundaryName(inChunk: Data("{\"type\":\"event_msg\"}".utf8)))
    }

    func testEndedSessionsAreForgotten() throws {
        _ = try write(lines: [meta("/work/app")])
        let reader = CodexRolloutReader()
        let req = request()
        XCTAssertNotNil(reader.read(req, now: Date()))
        XCTAssertEqual(reader.trackedCount, 1)
        reader.prune(alive: [])
        XCTAssertEqual(reader.trackedCount, 0)
        reader.prune(alive: [req.key])
        XCTAssertEqual(reader.trackedCount, 0)
    }

    func testFindsTheFileAChildProcessHasOpen() throws {
        // An npm-installed Codex is a node wrapper: the root holds no log, the native child does. Here
        // the test process plays the child, and nothing else (no folder) could lead to the file.
        let path = try write(lines: [meta("/work/app"), "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}"])
        let handle = try XCTUnwrap(FileHandle(forReadingAtPath: path))
        defer { try? handle.close() }
        let wrapper = CodexRolloutRequest(pid: 2_000_000_003, startSec: UInt64(Date().timeIntervalSince1970) - 600,
                                          cwd: nil, codexHome: root.path, filePids: [getpid()])
        XCTAssertEqual(CodexRolloutReader().read(wrapper, now: Date())?.events.count, 2)
        // Without the child's pid there is nothing to find.
        let alone = CodexRolloutRequest(pid: 2_000_000_003, startSec: wrapper.startSec, cwd: nil,
                                        codexHome: root.path)
        XCTAssertNil(CodexRolloutReader().read(alone, now: Date()))
    }

    func testAFileOpenedLaterReplacesAGuessedOne() throws {
        let started = UInt64(Date().timeIntervalSince1970) - 600
        _ = try write(file: "rollout-2026-05-17T10-00-00-aaa.jsonl", lines: [meta("/work/app")])
        let reader = CodexRolloutReader()
        let t0 = Date()
        let guess = CodexRolloutRequest(pid: 2_000_000_004, startSec: started, cwd: "/work/app", codexHome: root.path)
        XCTAssertEqual(reader.read(guess, now: t0)?.events.count, 1)

        // The session opens another log (for example after /new); 31 seconds later it is picked up.
        let path = try write(file: "rollout-2026-05-17T10-30-00-bbb.jsonl",
                             lines: [meta("/work/app"), "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}",
                                     "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}"])
        let handle = try XCTUnwrap(FileHandle(forReadingAtPath: path))
        defer { try? handle.close() }
        let real = CodexRolloutRequest(pid: 2_000_000_004, startSec: started, cwd: "/work/app", codexHome: root.path,
                                       filePids: [getpid()])
        XCTAssertEqual(reader.read(real, now: t0.addingTimeInterval(5))?.events.count, 1)    // too soon: not asked again
        XCTAssertEqual(reader.read(real, now: t0.addingTimeInterval(31))?.events.count, 3)
    }

    func testAFolderGuessSaysSo() throws {
        _ = try write(lines: [meta("/work/app")])
        let result = CodexRolloutReader().read(request(), now: Date())
        XCTAssertEqual(result?.source, .folderGuess)
        XCTAssertEqual(result?.threadId, "abc")
    }

    func testAGivenPathIsReadAndSaysWhereItCameFrom() throws {
        let path = try write(lines: [meta("/work/other"), "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}"])
        let reader = CodexRolloutReader()
        // From the session's own open file: the folder does not matter.
        XCTAssertEqual(reader.read(request(), now: Date(), pathHint: path)?.source, .ownFile)
        // From the service index: the confidence is kept.
        let other = request(pid: 2_000_000_009)
        let viaService = reader.read(other, now: Date(), pathHint: path, hintConfidence: .anchored)
        XCTAssertEqual(viaService?.source, .service(.anchored))
        XCTAssertEqual(viaService?.events.count, 2)
        XCTAssertEqual(reader.read(other, now: Date(), pathHint: path, hintConfidence: .guessed)?.source,
                       .service(.guessed))
    }

    func testAPathThatIsGoneGivesNothing() {
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date(), pathHint: root.path + "/sessions/none.jsonl"))
    }

    func testAnOpenFileIsFoundOnceAndKeptBetweenLookups() throws {
        let path = try write(lines: [meta("/work/app")])
        let handle = try XCTUnwrap(FileHandle(forReadingAtPath: path))
        defer { try? handle.close() }
        let reader = CodexRolloutReader()
        let t0 = Date()
        let mine = CodexRolloutRequest(pid: 2_000_000_010, startSec: UInt64(t0.timeIntervalSince1970) - 600, cwd: nil,
                                       codexHome: root.path, filePids: [getpid()])
        // libproc spells /var as /private/var, so the paths are compared resolved.
        XCTAssertEqual(reader.ownOpenFile(mine, now: t0).map(resolved), resolved(path))
        // Within 30 seconds the last answer is returned without asking again.
        XCTAssertEqual(reader.ownOpenFile(mine, now: t0.addingTimeInterval(10)).map(resolved), resolved(path))
        // A session that has nothing open has none (and no folder is searched).
        let none = CodexRolloutRequest(pid: 2_000_000_011, startSec: mine.startSec, cwd: "/work/app", codexHome: root.path)
        XCTAssertNil(reader.ownOpenFile(none, now: t0))
        reader.prune(alive: [])
        XCTAssertEqual(reader.trackedCount, 0)
    }

    func testASubAgentsFileIsSkippedAndTheNewestOpenFileWins() throws {
        let subAgent = "{\"timestamp\":\"t0\",\"type\":\"session_meta\",\"payload\":{\"id\":\"sub\",\"cwd\":\"/work/app\",\"source\":{\"subagent\":{\"thread_spawn\":{\"parent_thread_id\":\"abc\"}}}}}"
        let old = try write(file: "rollout-2026-05-17T10-00-00-aaa.jsonl", lines: [meta("/work/app")])
        let fresh = try write(file: "rollout-2026-05-17T10-30-00-bbb.jsonl", lines: [meta("/work/app")])
        let child = try write(file: "rollout-2026-05-17T10-40-00-ccc.jsonl", lines: [subAgent])
        let ago = Date().addingTimeInterval(-300)
        try FileManager.default.setAttributes([.modificationDate: ago], ofItemAtPath: old)
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: child)
        let handles = try [old, fresh, child].map { try XCTUnwrap(FileHandle(forReadingAtPath: $0)) }
        defer { for handle in handles { try? handle.close() } }
        let mine = CodexRolloutRequest(pid: getpid(), startSec: UInt64(Date().timeIntervalSince1970) - 600, cwd: nil,
                                       codexHome: root.path)
        // The sub-agent's file was written last but is not the session's; of the other two, the newer wins.
        XCTAssertEqual(CodexRolloutReader().ownOpenFile(mine, now: Date()).map(resolved), resolved(fresh))
    }

    func testAMissingSessionsFolderIsNotAnError() {
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date()))
    }
}

// MARK: - From verdict to session

final class CodexVerdictAssemblyTests: XCTestCase {
    private func agent(_ pid: Int32, kind: ProcKind) -> AgentSession {
        AgentSession(pid: pid, startSec: 999_000, kind: kind, cwd: "/w/dunder", configDir: nil, rootBytes: 100,
                     totalBytes: 200, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0)
    }

    private func assemble(_ agents: [AgentSession], verdicts: [String: CodexVerdict] = [:],
                          events: [SessionEvent] = []) -> [AgentSession] {
        SessionAssembler.assemble(agents: agents, statuses: [], events: events, defaultConfigDir: "/h/.claude",
                                  codexVerdicts: verdicts, now: now)
    }

    func testACodexVerdictSetsStatusNoteAndToken() {
        let codex = agent(10, kind: .codex)
        let key = SessionActivity.key(pid: 10, startSec: 999_000)
        let waiting = CodexVerdict(status: .needsYou("Waiting for approval to run a command"), callId: "call_7")
        let result = assemble([codex], verdicts: [key: waiting]).first
        XCTAssertEqual(result?.status, .needsYou("Waiting for approval to run a command"))
        XCTAssertEqual(result?.statusToken, "call_7")
        XCTAssertNil(result?.statusSince)

        let done = CodexVerdict(status: .idle, note: "Finished · your turn", finishedToken: "t9")
        let finished = assemble([codex], verdicts: [key: done]).first
        XCTAssertEqual(finished?.status, .idle)
        XCTAssertEqual(finished?.statusNote, "Finished · your turn")
        XCTAssertEqual(finished?.finishedToken, "t9")
        XCTAssertNil(finished?.statusToken)
    }

    func testTheVerdictSaysWhetherAwakeShouldCountTheSession() {
        let codex = agent(10, kind: .codex)
        let key = SessionActivity.key(pid: 10, startSec: 999_000)
        let soft = CodexVerdict(status: .working, note: "Waiting on x \u{00B7} may need approval", countsAsWork: false)
        let result = assemble([codex], verdicts: [key: soft]).first
        XCTAssertEqual(result?.status, .working)
        XCTAssertEqual(result?.countsAsWork, false)
        // Everything else counts, a Claude session included.
        XCTAssertEqual(assemble([codex]).first?.countsAsWork, true)
        XCTAssertEqual(assemble([agent(11, kind: .claudeCode)], verdicts: [key: soft]).first?.countsAsWork, true)
    }

    func testACodexSessionWithoutAVerdictKeepsTheCpuRule() {
        let result = assemble([agent(10, kind: .codex)]).first
        XCTAssertEqual(result?.status, .idle)
        XCTAssertNil(result?.statusNote)
        XCTAssertNil(result?.finishedToken)
    }

    func testAVerdictNeverTouchesAClaudeSession() {
        let claude = agent(10, kind: .claudeCode)
        let key = SessionActivity.key(pid: 10, startSec: 999_000)
        let verdict = CodexVerdict(status: .needsYou("x"), callId: "c")
        XCTAssertEqual(assemble([claude], verdicts: [key: verdict]).first?.status, .idle)
    }

    func testAStopHookNamesTheFinishedTurn() {
        let claude = agent(10, kind: .claudeCode)
        let stop = SessionEvent(name: "Stop", sessionId: "s", cwd: "/w/dunder", message: nil,
                                time: now.addingTimeInterval(-30), pids: [10])
        let result = assemble([claude], events: [stop]).first
        XCTAssertEqual(result?.status, .idle)
        XCTAssertEqual(result?.finishedToken, "stop:\(Int(now.timeIntervalSince1970) - 30)")
        // Without the hook there is nothing to name.
        XCTAssertNil(assemble([claude]).first?.finishedToken)
    }
}

// MARK: - The notification rules

final class AgentNoticeRulesTests: XCTestCase {
    private func session(status: SessionStatus, since: Date? = nil, token: String? = nil, finished: String? = nil,
                         kind: ProcKind = .codex) -> AgentSession {
        AgentSession(pid: 10, startSec: 1, kind: kind, cwd: "/Users/x/dunder", configDir: nil, rootBytes: 1,
                     totalBytes: 2, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0, status: status,
                     statusSince: since, statusToken: token, finishedToken: finished)
    }

    func testNeedsYouKeyNamesTheEvent() {
        let waiting = SessionStatus.needsYou("Waiting")
        XCTAssertEqual(AgentNoticeRules.needsYouKey(session(status: waiting, token: "call_1")), "call:call_1")
        let since = now.addingTimeInterval(-10)
        XCTAssertEqual(AgentNoticeRules.needsYouKey(session(status: waiting, since: since)),
                       "at:" + String(since.timeIntervalSinceReferenceDate))
        XCTAssertNil(AgentNoticeRules.needsYouKey(session(status: waiting)))
        XCTAssertNil(AgentNoticeRules.needsYouKey(session(status: .idle, token: "call_1")))
        XCTAssertNil(AgentNoticeRules.needsYouKey(session(status: .working, since: since)))
    }

    func testEachPromptIsAnnouncedOnce() {
        let waiting = SessionStatus.needsYou("Waiting")
        let first = session(status: waiting, token: "call_1")
        XCTAssertTrue(AgentNoticeRules.shouldAnnounceNeedsYou(first, lastAnnouncedKey: nil))
        XCTAssertFalse(AgentNoticeRules.shouldAnnounceNeedsYou(first, lastAnnouncedKey: "call:call_1"))
        // The next prompt in the same session is a new event.
        let second = session(status: waiting, token: "call_2")
        XCTAssertTrue(AgentNoticeRules.shouldAnnounceNeedsYou(second, lastAnnouncedKey: "call:call_1"))
        XCTAssertFalse(AgentNoticeRules.shouldAnnounceNeedsYou(session(status: .idle), lastAnnouncedKey: nil))
    }

    private func finished(_ s: AgentSession, previous: SessionStatus? = .working, lastToken: String? = nil,
                          lastNotified: Date? = nil, enabled: Bool = true, at when: Date = now) -> Bool {
        AgentNoticeRules.shouldAnnounceFinished(s, previous: previous, lastToken: lastToken,
                                                lastNotified: lastNotified, enabled: enabled, now: when)
    }

    func testFinishedNeedsTheSettingAndANewTurnToken() {
        let done = session(status: .idle, finished: "t1")
        XCTAssertTrue(finished(done))
        XCTAssertFalse(finished(done, enabled: false))
        XCTAssertFalse(finished(done, previous: nil))          // first time Keel sees it: ended before Keel started
        XCTAssertFalse(finished(session(status: .working, finished: "t1")))
        XCTAssertFalse(finished(session(status: .idle)))       // nothing names the turn
    }

    func testATurnThatBeganAndEndedBetweenTwoRefreshesIsAnnounced() {
        // The previous refresh saw Idle (or Needs you, after an approval): the turn in between still counts.
        let done = session(status: .idle, finished: "t2")
        XCTAssertTrue(finished(done, previous: .idle, lastToken: "t1"))
        XCTAssertTrue(finished(done, previous: .needsYou("x"), lastToken: "t1"))
        // The same turn, seen again, is not announced twice.
        XCTAssertFalse(finished(done, previous: .idle, lastToken: "t2"))
    }

    func testFinishedIsOncePerTurnAndAtMostEveryTwoMinutes() {
        let done = session(status: .idle, finished: "t1")
        XCTAssertFalse(finished(done, lastToken: "t1"))
        XCTAssertTrue(finished(done, lastToken: "t0"))
        XCTAssertFalse(finished(done, lastNotified: now.addingTimeInterval(-119)))
        XCTAssertTrue(finished(done, lastNotified: now.addingTimeInterval(-120)))
        XCTAssertEqual(AgentNoticeRules.finishedMinGap, 120)
    }

    func testFinishedWords() {
        XCTAssertEqual(AgentNoticeRules.finishedTitle(session(status: .idle, kind: .claudeCode)),
                       "Claude Code in dunder finished")
        XCTAssertEqual(AgentNoticeRules.finishedTitle(session(status: .idle, kind: .codex)), "Codex in dunder finished")
        XCTAssertEqual(AgentNoticeRules.finishedTitle(session(status: .idle, kind: .codex), name: "Docs pass"),
                       "Codex in Docs pass finished")
        XCTAssertEqual(AgentNoticeRules.finishedTitle(session(status: .idle, kind: .codex), name: "Docs pass",
                                                      account: "Work"),
                       "Codex in Docs pass finished (Work)")
        XCTAssertFalse(AgentNoticeRules.finishedBody.isEmpty)
    }
}
