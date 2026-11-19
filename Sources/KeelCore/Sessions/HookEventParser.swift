// HookEventParser.swift
// Layer: KeelCore / Sessions / rules (pure).
// Parses the files written by `keel-hook.sh`:
//   {"t": <unix seconds>, "event": "Notification", "cfg": "<config dir>",
//    "pid": <script's parent pid>, "gpid": <grandparent pid>,
//    "tool": "<PreToolUse / PostToolUse tool name>", "q": <unix seconds the open question appeared, or 0>,
//    "fail": "<StopFailure class: limit-session | limit-weekly | limit-spend | limit | billing | other, or empty>",
//    "payload": {"session_id", "cwd", "message", "notification_type"}}
// "notification_type" is only present for Notification events (a short word such as "idle_prompt").
// "fail" is only filled for StopFailure events, and only with one of those words (never the error text).
import Foundation

public enum HookEventParser {
    /// - now: used only when the file has no "t" timestamp. The caller passes it in, so this rule
    ///   does not read the clock itself.
    public static func parse(data: Data, now: Date = Date()) -> SessionEvent? {
        guard let root = ClaudeStatusParser.jsonObject(data) else { return nil }
        guard let name = root["event"] as? String, !name.isEmpty else { return nil }
        let payload = (root["payload"] as? [String: Any]) ?? [:]
        guard let sessionId = payload["session_id"] as? String, !sessionId.isEmpty else { return nil }

        // A time no clock could give (a broken or tampered file) is not trusted: it would overflow when turned into
        // whole seconds later.
        let time: Date
        if let t = ClaudeStatusParser.number(root["t"]),
           let plausible = ClaudeStatusParser.plausibleDate(Date(timeIntervalSince1970: t)) {
            time = plausible
        } else {
            time = now
        }
        let kind = (payload["notification_type"] as? String).flatMap { (s: String) -> String? in s.isEmpty ? nil : s }
        let tool = (root["tool"] as? String).flatMap { (s: String) -> String? in s.isEmpty ? nil : s }
        // "q": when the open question appeared (unix seconds); 0 or missing means no question.
        var questionSince: Date?
        if let q = ClaudeStatusParser.number(root["q"]), q > 0 {
            questionSince = ClaudeStatusParser.plausibleDate(Date(timeIntervalSince1970: q))
        }
        // "fail": the StopFailure class word. Only a StopFailure has one; a missing or unknown word (an older or
        // newer script) reads as "other".
        var failure: StopFailureKind?
        if name == "StopFailure" {
            failure = (root["fail"] as? String).flatMap { StopFailureKind(rawValue: $0) } ?? .other
        }
        return SessionEvent(name: name,
                            sessionId: sessionId,
                            cwd: payload["cwd"] as? String,
                            message: payload["message"] as? String,
                            time: time,
                            configDir: root["cfg"] as? String,
                            pids: scriptPids(root),
                            notificationType: kind,
                            toolName: tool,
                            questionSince: questionSince,
                            stopFailure: failure)
    }

    /// The only payload fields the current hook script writes.
    public static let currentPayloadFields: Set<String> = ["session_id", "cwd", "message", "notification_type"]

    /// True when the file is readable and its payload holds nothing but the current fields.
    /// Older Keel versions saved Claude's whole hook payload (prompts, tool output); such a file
    /// must be deleted, while a file in the current format is kept.
    public static func holdsOnlyCurrentFields(_ data: Data) -> Bool {
        guard let root = ClaudeStatusParser.jsonObject(data),
              let payload = root["payload"] as? [String: Any] else { return false }
        return Set(payload.keys).isSubset(of: currentPayloadFields)
    }

    /// "pid" and "gpid" written by the scripts (0 or missing means unknown).
    public static func scriptPids(_ root: [String: Any]) -> [Int32] {
        ["pid", "gpid"].compactMap { key -> Int32? in
            guard let n = ClaudeStatusParser.number(root[key]), n > 1, n < Double(Int32.max) else { return nil }
            return Int32(n)
        }
    }
}
