// CodexCommandRules.swift
// Layer: KeelCore / Codex / rules (pure).
// Is a command running for the tool call a Codex session is waiting on?
//
// "Waiting for approval" can only be inferred from the rollout (a call with no output yet), and the
// inference needs one more fact: has the command of that call been started? If it has, Codex is not
// waiting for approval, it is running the command.
//
// For a terminal session served by the Codex background service the session's own process tree says
// nothing (the service starts the commands, and one service serves every session). Codex gives the
// answer itself: every command it starts gets two environment variables (checked against the Codex
// source, `protocol/src/shell_environment.rs`):
//   CODEX_THREAD_ID     the conversation it belongs to
//   CODEX_TOOL_CALL_ID  the id of the tool call that started it (the same id the rollout writes as
//                       `call_id`)
// The processes below the service are looked at once each (CodexCommandProbe keeps just these two
// values and the folder), and this file decides:
//   running     a process carries this call's id (for write_stdin: this conversation's id);
//   notStarted  nothing carries it, and every process that started since the call can be told apart
//               from it (its ids were read and are somebody else's), or none started at all;
//   unknown     it cannot be told: a process that started since the call could not be read, or has
//               no ids. The caller then shows "Working" (and, after 30 seconds, a calm "may need
//               approval" line) and sends NO notification. A guess must never become "Needs you".
import Foundation

/// The answer: is the command of a waiting call running?
public enum CodexCommandState: Equatable {
    case running
    case notStarted
    case unknown
}

/// The tool call a session waits on, as the turn rules found it.
public struct CodexPendingCall: Equatable {
    public var callId: String
    public var name: String?
    /// When the call was written to the rollout, nil when the line had no usable time.
    public var timestamp: Date?

    public init(callId: String, name: String?, timestamp: Date?) {
        self.callId = callId
        self.name = name
        self.timestamp = timestamp
    }
}

/// What the probe found out about one process below a Codex session or service.
public struct CodexProbedProc: Equatable {
    public var key: ProcKey
    /// CODEX_THREAD_ID of its environment, nil when absent.
    public var threadId: String?
    /// CODEX_TOOL_CALL_ID of its environment, nil when absent.
    public var toolCallId: String?
    public var cwd: String?
    /// The environment could be read at all.
    public var readOK: Bool

    public init(key: ProcKey, threadId: String?, toolCallId: String?, cwd: String?, readOK: Bool) {
        self.key = key
        self.threadId = threadId
        self.toolCallId = toolCallId
        self.cwd = cwd
        self.readOK = readOK
    }
}

public enum CodexCommandRules {
    /// A process counts as started since the call when it started no more than this long before the
    /// call's time (process start times are whole seconds).
    public static let startSlackSeconds: TimeInterval = 2

    /// - threadId: the conversation the call belongs to, nil when it is not known.
    /// - sessionCwd: the session's folder (a last resort when the environment cannot be read).
    /// - procs: the processes below the service (or below the session, without the service).
    public static func state(call: CodexPendingCall, threadId: String?, sessionCwd: String?,
                             procs: [CodexProbedProc]) -> CodexCommandState {
        let thread = threadId?.lowercased()

        if call.name == "write_stdin" {
            // It talks to a command that is already running, started by an earlier call of the same
            // conversation: the conversation's id is what ties them.
            guard let thread = thread else { return .unknown }
            if procs.contains(where: { $0.threadId?.lowercased() == thread }) { return .running }
        } else if procs.contains(where: { proc in
            proc.toolCallId == call.callId && sameThread(proc.threadId, thread)
        }) {
            return .running
        }

        // Nothing carries the call's id. Look at what started since the call.
        var recent = procs
        if let calledAt = call.timestamp {
            let earliest = max(0, floor(calledAt.timeIntervalSince1970) - startSlackSeconds)
            recent = procs.filter { Double($0.key.startSec) >= earliest }
        }
        if recent.isEmpty { return .notStarted }

        // Every process that started since is identified as somebody else's: not started yet.
        if recent.allSatisfy({ $0.readOK && ($0.threadId != nil || $0.toolCallId != nil) }) {
            return .notStarted
        }

        // Some cannot be told apart. One that works in the session's folder is most likely the command.
        if let cwd = sessionCwd, recent.contains(where: { isInside($0.cwd, folder: cwd) }) {
            return .running
        }
        return .unknown
    }

    /// The process belongs to the conversation, or one of the two does not say.
    private static func sameThread(_ procThread: String?, _ thread: String?) -> Bool {
        guard let mine = procThread?.lowercased(), let theirs = thread else { return true }
        return mine == theirs
    }

    /// `path` is the folder or somewhere below it.
    private static func isInside(_ path: String?, folder: String) -> Bool {
        guard let path = path, !path.isEmpty, !folder.isEmpty else { return false }
        var root = folder
        while root.count > 1 && root.hasSuffix("/") { root.removeLast() }
        return path == root || path.hasPrefix(root == "/" ? "/" : root + "/")
    }
}
