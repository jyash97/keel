// CodexTurnRules.swift
// Layer: KeelCore / Codex / rules (pure: values in, values out; no files, no clock).
// Works out what a Codex session is doing from the TYPES of the events in its rollout log.
//
// Background: Codex writes every session to a JSON-lines file ("rollout"), one event per line:
//   {"timestamp": "...", "type": "response_item", "payload": {"type": "function_call", "name": "shell",
//    "call_id": "call_1", "arguments": "..."}}
// Keel needs only five small facts per line, and keeps nothing else (the arguments, the outputs and
// the messages are prompts and file contents: they are dropped the moment the line is parsed):
//   - the top-level `type`            ("session_meta", "response_item", "event_msg", "turn_context")
//   - `payload.type`                  ("function_call", "function_call_output", "task_complete" ...)
//   - `payload.call_id`               (ties a call to its output)
//   - `payload.name`                  (the tool's name, e.g. "shell" or "apply_patch")
//   - `timestamp`
// (A `token_count` line also gives four plain numbers, the conversation's token totals; they are kept
// apart from the events, in CodexTokenUsage, for Session limits. They are counts, never text.)
// `CodexEvent` has exactly those fields, so there is nowhere to put anything else.
//
// What the log can and cannot say (checked against the Codex source, `codex-rs/core/src/
// stream_events_utils.rs` and `codex-rs/rollout/src/{policy,recorder}.rs`): a tool call is written to
// the rollout the moment the model emits it, before it is approved or run, and every write is
// flushed. Codex's approval requests themselves (ExecApprovalRequest, ApplyPatchApprovalRequest) are
// never written. So "waiting for approval" can only be INFERRED: a call that has no output yet.
// Codex names a turn's start `task_started` and its end `task_complete` (or `turn_aborted`).
//
// The rules (first match wins):
//   1. A call with no output yet (its `call_id` has no function_call_output / custom_tool_call_output):
//        - a tool that asks the USER something (request_user_input, request_permissions): Working for
//          3 seconds, then Needs you, "Waiting for your answer";
//        - a Codex-internal tool that waits on something else (wait_agent, spawn_agent, sleep,
//          update_plan, view_image ...): Working, however long it takes. These never ask;
//        - a call that can ask for approval (a shell / exec_command / local_shell / container.exec /
//          apply_patch / write_stdin function call, a local_shell_call, or the apply_patch custom
//          tool). Is its command running? The caller says (CodexCommandRules, by the environment ids
//          Codex gives every command) or, in the old way, by looking at the session's child processes:
//            - running: Working, "Running a command";
//            - not started, and the conversation was found for certain, and the file has not changed for
//              3 seconds: Needs you. Codex is waiting for the user to approve the command ("Waiting
//              for approval to run a command") or the edit ("Waiting for approval to apply changes");
//            - not started, the file changed a moment ago: Working;
//            - cannot tell (the command state is unknown, or the conversation is only a guess): Working,
//              and after 30 seconds of quiet the same state with the calm line "Running a command or
//              waiting for approval". Never Needs you, so never a notification;
//        - any other tool (an MCP tool ...): Working, and after 30 seconds of quiet the same state with
//          "Waiting on <tool> · may need approval". Never Needs you: an MCP tool can run for minutes
//          and Codex does not write whether it asked.
//        web_search_call, image_generation_call and tool_search_call have no output pair; they are
//        never calls here.
//   2. The turn ended (the last real event is task_complete / turn_complete): Idle, "Finished · your
//      turn". A lone agent_message is NOT an end: Codex writes messages in the middle of a turn.
//   3. A turn is open (the last turn boundary is task_started / user_message) and the file changed in
//      the last 15 minutes: Working. The model can think for a long time without writing a line.
//   4. The file changed in the last 10 seconds: Working.
//   5. Otherwise: no answer; the caller uses the CPU rule.
// A new turn, an interrupted turn (turn_aborted) or a finished turn (task_complete) voids calls that
// came before it, so a call that never got an output (Esc pressed) does not look like an approval
// prompt for ever.
import Foundation

/// The five facts Keel keeps from one rollout line. Nothing else survives parsing.
public struct CodexEvent: Equatable {
    /// Top-level `type`.
    public var type: String
    /// `payload.type`.
    public var payloadType: String?
    /// `payload.call_id`.
    public var callId: String?
    /// `payload.name` (the tool).
    public var name: String?
    /// `timestamp`, as written.
    public var timestamp: String?

    public init(type: String, payloadType: String? = nil, callId: String? = nil, name: String? = nil,
                timestamp: String? = nil) {
        self.type = type
        self.payloadType = payloadType
        self.callId = callId
        self.name = name
        self.timestamp = timestamp
    }

    /// The names of the stored fields (a test checks nothing else was added).
    public static let keptFieldNames: [String] = ["type", "payloadType", "callId", "name", "timestamp"]
}

/// One parsed rollout line: the five facts, plus (for a `token_count` line) the conversation's token usage.
public struct CodexParsedLine: Equatable {
    public var event: CodexEvent
    public var usage: CodexTokenUsage?

    public init(event: CodexEvent, usage: CodexTokenUsage? = nil) {
        self.event = event
        self.usage = usage
    }
}

public enum CodexEventExtractor {
    /// Longest value kept for any field (they are short identifiers; a long one is not an identifier).
    static let maxFieldLength = 80

    /// The five facts of one line, or nil when the line is not a JSON object with a `type`.
    /// The parsed object is dropped when this returns.
    public static func event(fromLine line: Data) -> CodexEvent? {
        parse(line: line)?.event
    }

    /// Like `event(fromLine:)`, and for a `token_count` line also the conversation's cumulative token
    /// usage (four numbers, see CodexTokenUsage). Nothing else of the line survives.
    public static func parse(line: Data) -> CodexParsedLine? {
        guard !line.isEmpty,
              let object = (try? JSONSerialization.jsonObject(with: line, options: [])) as? [String: Any],
              let type = short(object["type"]) else { return nil }
        let payload = object["payload"] as? [String: Any]
        let event = CodexEvent(type: type, payloadType: short(payload?["type"]), callId: short(payload?["call_id"]),
                               name: short(payload?["name"]), timestamp: short(object["timestamp"]))
        var usage: CodexTokenUsage?
        if type == "event_msg", event.payloadType == "token_count", let body = payload {
            usage = CodexTokenUsage.parse(payload: body)
        }
        return CodexParsedLine(event: event, usage: usage)
    }

    /// A string value cut to `maxFieldLength`, or nil for anything that is not a non-empty string.
    private static func short(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text.count > maxFieldLength ? String(text.prefix(maxFieldLength)) : text
    }
}

/// What the rollout says a Codex session is doing.
public struct CodexVerdict: Equatable {
    public var status: SessionStatus
    /// An extra line for the row ("Finished · your turn"), or nil.
    public var note: String?
    /// For Needs you: the call that waits. One notification is sent per call.
    public var callId: String?
    /// For a finished turn: names the turn, so "finished" is announced once.
    public var finishedToken: String?
    /// False when the row still says Working but Agent Awake should no longer hold the Mac awake for
    /// it: a call Keel cannot classify has been waiting for a long time (see `softWorkLimitSeconds`).
    public var countsAsWork: Bool
    /// True for a Needs you that is a question the model asked (`request_user_input`), not an approval.
    public var asksQuestion: Bool

    public init(status: SessionStatus, note: String? = nil, callId: String? = nil, finishedToken: String? = nil,
                countsAsWork: Bool = true, asksQuestion: Bool = false) {
        self.status = status
        self.note = note
        self.callId = callId
        self.finishedToken = finishedToken
        self.countsAsWork = countsAsWork
        self.asksQuestion = asksQuestion
    }
}

public enum CodexTurnRules {
    /// The file must have been still for this long before a waiting call counts as "needs you".
    public static let approvalQuietSeconds: TimeInterval = 3
    /// A write this recent means Codex is busy.
    public static let recentWriteSeconds: TimeInterval = 10
    /// A call that does not normally ask for approval (an MCP tool ...), or whose command state cannot be
    /// told, counts as plain Working for this long after the file last changed; after that the row says
    /// it may need approval (still Working, with no notification).
    public static let otherToolQuietSeconds: TimeInterval = 30
    /// A command process counts as started for a call when it started no more than this long before
    /// the call's time (process start times are whole seconds).
    public static let childStartSlackSeconds: TimeInterval = 2
    /// A soft "Working" (a call Keel cannot classify) stops counting as work for Agent Awake after this
    /// long without a write. The row keeps its calm line; Awake then follows its usual idle grace.
    public static let softWorkLimitSeconds: TimeInterval = 10 * 60
    /// Only this many of the newest events are looked at.
    public static let maxEvents = 400

    public static let runApproval = "Waiting for approval to run a command"
    public static let patchApproval = "Waiting for approval to apply changes"
    public static let finishedNote = "Finished · your turn"
    public static let runningNote = "Running a command"

    public static let answerNote = "Waiting for your answer"
    /// The soft line for a command call whose state cannot be told.
    public static let unsureCommandNote = "Running a command or waiting for approval"

    /// "Waiting on context7__get_docs \u{00B7} may need approval": a soft line, never a Needs you.
    public static func mayNeedApprovalNote(_ name: String?) -> String {
        "Waiting on \(name ?? "a tool") \u{00B7} may need approval"
    }

    /// Event types that start, end or interrupt a turn: calls before them are over.
    static let turnBoundaries: Set<String> = [
        "task_started", "turn_started", "user_message", "task_complete", "turn_complete", "turn_aborted",
        "shutdown_complete"
    ]
    /// Boundaries after which a turn is open (running, or waiting for the model).
    private static let turnOpeners: Set<String> = ["task_started", "turn_started", "user_message"]
    private static let finishTypes: Set<String> = ["task_complete", "turn_complete"]
    /// Lines that say nothing about what the agent is doing.
    private static let ignorablePayloads: Set<String> = ["token_count"]
    private static let ignorableTypes: Set<String> = ["turn_context", "session_meta"]
    /// Response items that are the model talking or thinking: they come before or after the closing
    /// event of a turn and must not hide it.
    private static let narrationItems: Set<String> = ["message", "reasoning"]
    /// `function_call` names that can ask the user for approval (running a command, applying a patch,
    /// or writing to a running command). Any other function is an MCP tool or a Codex-internal tool.
    private static let approvalFunctions: Set<String> = [
        "shell", "shell_command", "exec_command", "local_shell", "container.exec", "apply_patch", "write_stdin"
    ]
    /// Codex-internal tools that wait on something other than the user (a sub-agent, a timer, the
    /// model's own plan ...). They never ask for approval, however long they take: `wait_agent`
    /// routinely blocks for minutes. Checked against the Codex source, `core/src/tools/handlers`.
    static let neverAsks: Set<String> = [
        "wait_agent", "spawn_agent", "send_input", "resume_agent", "close_agent", "list_agents",
        "send_message", "followup_task", "update_plan", "view_image", "sleep", "wait_for_environment",
        "tool_search", "exec", "wait", "get_context_remaining", "curr_time",
        "new_context", "interrupt_agent", "list_mcp_resources", "list_mcp_resource_templates",
        "read_mcp_resource", "list_available_plugins_to_install", "send_message_to_user_async",
        "request_user_input_async"
    ]
    /// Tools that really do wait for the user: the model asked a question, asked for a permission, or
    /// asked to install a plugin (the install request is an MCP elicitation the user answers).
    static let asksUser: Set<String> = ["request_user_input", "request_permissions", "request_plugin_install"]
    /// Of those, the ones that are a question (the notification says "... is asking you a question").
    static let questionTools: Set<String> = ["request_user_input"]

    private struct PendingCall {
        var callId: String
        var name: String?
        var payloadType: String
        var timestamp: String?
    }

    /// - events: oldest first.
    /// - hasRunningChild: the Codex process has a child that is not an MCP server (a command runs).
    /// - fileModified: when the rollout file last changed.
    /// - newestChildStart: when the newest such child started. With it, a child that was already
    ///   running before the waiting call (a dev server, a kept shell, an MCP server the classifier
    ///   missed) is not mistaken for the command that call started. nil: use `hasRunningChild` alone.
    /// - command: asked (at most once, and only when an approval-capable call is waiting) whether the
    ///   command of that call is running. When it is given, `hasRunningChild` and `newestChildStart` are
    ///   not used. nil: the old way, by the child processes.
    /// - priorBoundary: the type of the newest turn boundary that is NOT among `events` (the reader
    ///   found it before the 64 KB window: "task_started" means a turn is open). Boundaries inside
    ///   `events` override it. nil: unknown, the window alone decides.
    /// - observable: false when the conversation was only guessed (or not found for certain). Then a
    ///   command that has not started is NOT taken to be waiting for approval: the answer is the soft
    ///   "Working" line, never Needs you.
    /// - Returns: nil when the rollout says nothing useful (the CPU rule decides).
    public static func evaluate(events: [CodexEvent], hasRunningChild: Bool, fileModified: Date,
                                now: Date, newestChildStart: Date? = nil,
                                command: ((CodexPendingCall) -> CodexCommandState)? = nil,
                                observable: Bool = true, priorBoundary: String? = nil) -> CodexVerdict? {
        let quietFor = max(0, now.timeIntervalSince(fileModified))
        let recent = events.suffix(maxEvents)

        // Calls without an output yet, in order. A turn boundary clears the list.
        var pending: [PendingCall] = []
        var turnOpen = priorBoundary.map { turnOpeners.contains($0) } ?? false
        for event in recent {
            let payload = event.payloadType ?? ""
            if event.type == "response_item" {
                if isCall(payload) {
                    // An output is matched to its call by call_id, so a call without one cannot be
                    // tracked (it could never be cleared again).
                    if let id = event.callId {
                        pending.append(PendingCall(callId: id, name: event.name, payloadType: payload,
                                                   timestamp: event.timestamp))
                    }
                } else if payload.hasSuffix("_call_output"), let id = event.callId {
                    pending.removeAll { $0.callId == id }
                }
            } else if event.type == "event_msg", turnBoundaries.contains(payload) {
                pending.removeAll()
                turnOpen = turnOpeners.contains(payload)
            }
        }

        // 1. A call is waiting for its output.
        if let waiting = pending.last {
            return verdict(waiting: waiting, quietFor: quietFor, hasRunningChild: hasRunningChild,
                           newestChildStart: newestChildStart, command: command, observable: observable)
        }

        // 2. The turn ended.
        if let last = lastRealEvent(recent), last.type == "event_msg",
           finishTypes.contains(last.payloadType ?? "") {
            return finished(last)
        }

        // 3. A turn is open: the model may think for minutes without writing a line.
        if turnOpen && quietFor < SessionStateResolver.workingWindow { return CodexVerdict(status: .working) }

        // 4. Written to a moment ago.
        if quietFor < recentWriteSeconds { return CodexVerdict(status: .working) }

        // 5. No opinion.
        return nil
    }

    /// The ids of the calls that have no output yet (a turn boundary clears them, as in `evaluate`).
    /// The service's command trees use it: a tree started by one of these calls is still wanted.
    public static func pendingCallIds(events: [CodexEvent]) -> Set<String> {
        var pending: [String] = []
        for event in events.suffix(maxEvents) {
            let payload = event.payloadType ?? ""
            if event.type == "response_item" {
                if isCall(payload) {
                    if let id = event.callId { pending.append(id) }
                } else if payload.hasSuffix("_call_output"), let id = event.callId {
                    pending.removeAll { $0 == id }
                }
            } else if event.type == "event_msg", turnBoundaries.contains(payload) {
                pending.removeAll()
            }
        }
        return Set(pending)
    }

    // MARK: - Helpers

    private static func verdict(waiting call: PendingCall, quietFor: TimeInterval, hasRunningChild: Bool,
                                newestChildStart: Date?, command: ((CodexPendingCall) -> CodexCommandState)?,
                                observable: Bool) -> CodexVerdict {
        let tool = call.name ?? ""

        // The model asks the user something: that really waits for the user.
        if asksUser.contains(tool) {
            if quietFor >= approvalQuietSeconds {
                return CodexVerdict(status: .needsYou(answerNote), callId: call.callId,
                                    asksQuestion: questionTools.contains(tool))
            }
            return CodexVerdict(status: .working)
        }
        // Codex's own waiting tools never ask.
        if neverAsks.contains(tool) { return CodexVerdict(status: .working) }

        if canAskForApproval(call) {
            if let ask = command {
                let state = ask(CodexPendingCall(callId: call.callId, name: call.name, timestamp: parseTime(call.timestamp)))
                switch state {
                case .running:
                    return CodexVerdict(status: .working, note: runningNote)
                case .notStarted:
                    if observable { return approvalVerdict(call, quietFor: quietFor) }
                    return softVerdict(note: unsureCommandNote, quietFor: quietFor)
                case .unknown:
                    return softVerdict(note: unsureCommandNote, quietFor: quietFor)
                }
            }
            if !observable { return softVerdict(note: unsureCommandNote, quietFor: quietFor) }
            if commandRunning(for: call, hasRunningChild: hasRunningChild, newestChildStart: newestChildStart) {
                return CodexVerdict(status: .working, note: runningNote)
            }
            return approvalVerdict(call, quietFor: quietFor)
        }
        // An MCP tool or an unknown one: it runs somewhere Keel cannot see, so the row says so, calmly.
        return softVerdict(note: mayNeedApprovalNote(call.name), quietFor: quietFor)
    }

    /// A command or patch that has not started and nobody has answered: Needs you after a short quiet.
    private static func approvalVerdict(_ call: PendingCall, quietFor: TimeInterval) -> CodexVerdict {
        if quietFor >= approvalQuietSeconds {
            let text = call.name == "apply_patch" ? patchApproval : runApproval
            return CodexVerdict(status: .needsYou(text), callId: call.callId)
        }
        return CodexVerdict(status: .working)
    }

    /// Working; after `otherToolQuietSeconds` of quiet the same state with a calm line. It has no call
    /// id and is not Needs you, so it sends no notification and sets no attention dot.
    private static func softVerdict(note: String, quietFor: TimeInterval) -> CodexVerdict {
        if quietFor >= otherToolQuietSeconds {
            return CodexVerdict(status: .working, note: note, callId: nil,
                                countsAsWork: quietFor < softWorkLimitSeconds)
        }
        return CodexVerdict(status: .working)
    }

    private static func isCall(_ payloadType: String) -> Bool {
        payloadType == "function_call" || payloadType == "local_shell_call" || payloadType == "custom_tool_call"
    }

    /// Only these calls can ask the user for approval (see the Codex source: shell-like function
    /// calls, local_shell_call, and the apply_patch custom tool).
    private static func canAskForApproval(_ call: PendingCall) -> Bool {
        switch call.payloadType {
        case "local_shell_call": return true
        case "function_call": return approvalFunctions.contains(call.name ?? "")
        case "custom_tool_call": return call.name == "apply_patch"
        default: return false
        }
    }

    /// Is a command that was started for this call running now?
    private static func commandRunning(for call: PendingCall, hasRunningChild: Bool,
                                       newestChildStart: Date?) -> Bool {
        // write_stdin talks to a command that is already running: any running command counts.
        if call.name == "write_stdin" { return hasRunningChild }
        guard let started = newestChildStart, let calledAt = parseTime(call.timestamp) else {
            return hasRunningChild
        }
        let earliest = floor(calledAt.timeIntervalSince1970) - childStartSlackSeconds
        return started.timeIntervalSince1970 >= earliest
    }

    private static let fractionalTime: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainTime: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    /// A rollout timestamp ("2026-05-17T10:00:01.123Z", with or without fractional seconds), or nil.
    static func parseTime(_ text: String?) -> Date? {
        guard let text = text, !text.isEmpty else { return nil }
        return fractionalTime.date(from: text) ?? plainTime.date(from: text)
    }

    /// True when a rollout file written at `modified` can describe a process that started at `startSec`.
    /// A file nobody has written since the process started belongs to an earlier run (a resumed
    /// session reopens the old file): it says nothing about this process yet.
    public static func fileCoversProcess(modified: Date, startSec: UInt64) -> Bool {
        modified.timeIntervalSince1970 >= TimeInterval(startSec)
    }

    private static func lastRealEvent(_ events: ArraySlice<CodexEvent>) -> CodexEvent? {
        for event in events.reversed() {
            if ignorableTypes.contains(event.type) { continue }
            if event.type == "event_msg", let payload = event.payloadType, ignorablePayloads.contains(payload) { continue }
            if event.type == "response_item", let payload = event.payloadType, narrationItems.contains(payload) { continue }
            return event
        }
        return nil
    }

    private static func finished(_ event: CodexEvent) -> CodexVerdict {
        // The timestamp names the turn. Every real line carries one; the payload type is the fallback.
        let token = event.timestamp ?? "turn-\(event.payloadType ?? "end")"
        return CodexVerdict(status: .idle, note: finishedNote, finishedToken: token)
    }
}
