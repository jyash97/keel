// CodexRolloutMeta.swift
// Layer: KeelCore / Codex / rules (pure: bytes and names in, values out; no files, no clock).
// The few facts Keel keeps from the FIRST line of a Codex rollout file (the `session_meta` line):
//   - `payload.id`          the thread id (also the end of the file name)
//   - `payload.cwd`         the folder the thread works in
//   - `payload.timestamp`   when the thread was created (the file name carries the same time in local time)
//   - whether the thread is a sub-agent's (`parent_thread_id`, `agent_path`, or a `source` that names a
//     sub-agent): such a thread runs inside another thread's turn and is nobody's session
//   - `payload.forked_from_id`  the thread a fork was made from
// Nothing else of the line survives parsing (it also holds the base instructions, which are text the
// person did not write and Keel does not need). The parsed object is dropped when `parse` returns.
//
// File name (checked against the Codex source, `rollout/src/rollout_file_name.rs`):
//   rollout-YYYY-MM-DDTHH-MM-SS-<thread id>.jsonl, in LOCAL time, taken when the thread was created.
import Foundation

public struct CodexRolloutMeta: Equatable {
    public var threadId: String?
    public var cwd: String?
    public var startedAt: Date?
    public var isSubAgent: Bool
    public var forkedFrom: String?

    public init(threadId: String? = nil, cwd: String? = nil, startedAt: Date? = nil,
                isSubAgent: Bool = false, forkedFrom: String? = nil) {
        self.threadId = threadId
        self.cwd = cwd
        self.startedAt = startedAt
        self.isSubAgent = isSubAgent
        self.forkedFrom = forkedFrom
    }

    /// Longest id or path kept (they are short; a longer value is not one).
    static let maxFieldLength = 1024

    /// The facts of a `session_meta` first line, or nil when the line is not one.
    /// - fileName: the rollout's file name (or path), the fallback for the id and the start time.
    public static func parse(firstLine: Data, fileName: String) -> CodexRolloutMeta? {
        guard !firstLine.isEmpty,
              let object = (try? JSONSerialization.jsonObject(with: firstLine, options: [])) as? [String: Any],
              (object["type"] as? String) == "session_meta",
              let payload = object["payload"] as? [String: Any] else { return nil }
        let named = parseFileName(fileName)
        let id = text(payload["id"]) ?? named.threadId
        let started = CodexTurnRules.parseTime(text(payload["timestamp"])) ?? named.startedAt
        return CodexRolloutMeta(threadId: id?.lowercased(), cwd: text(payload["cwd"]), startedAt: started,
                                isSubAgent: detectSubAgent(payload),
                                forkedFrom: text(payload["forked_from_id"])?.lowercased())
    }

    /// A sub-agent thread says so in one of four ways; any one is enough.
    static func detectSubAgent(_ payload: [String: Any]) -> Bool {
        if text(payload["parent_thread_id"]) != nil { return true }
        if text(payload["agent_path"]) != nil { return true }
        if let source = payload["source"] {
            if let table = source as? [String: Any] {
                if table.keys.contains(where: { isSubAgentWord($0) }) { return true }
            } else if let word = source as? String, isSubAgentWord(word) {
                return true
            }
        }
        if let origin = text(payload["thread_source"]), isSubAgentWord(origin) { return true }
        return false
    }

    private static func isSubAgentWord(_ word: String) -> Bool {
        let lower = word.lowercased()
        return lower == "subagent" || lower == "sub_agent" || lower == "sub-agent"
    }

    /// A non-empty string value, cut to `maxFieldLength`; nil for anything else.
    private static func text(_ value: Any?) -> String? {
        guard let found = value as? String, !found.isEmpty else { return nil }
        return found.count > maxFieldLength ? String(found.prefix(maxFieldLength)) : found
    }

    /// "rollout-2026-05-17T10-00-01-<thread id>.jsonl" -> the creation time (local time zone) and the
    /// thread id (lowercased). Either is nil when the name does not have that shape.
    static func parseFileName(_ fileName: String) -> (startedAt: Date?, threadId: String?) {
        var stem = fileName
        if let slash = stem.lastIndex(of: "/") { stem = String(stem[stem.index(after: slash)...]) }
        guard stem.hasPrefix("rollout-") else { return (nil, nil) }
        stem = String(stem.dropFirst("rollout-".count))
        if stem.hasSuffix(".jsonl") { stem = String(stem.dropLast(".jsonl".count)) }
        let chars = Array(stem)
        guard chars.count >= 19 else { return (nil, nil) }
        let stamp = String(chars[0..<19])
        let rest = chars.count > 20 ? String(chars[20...]) : ""
        let id: String? = rest.isEmpty ? nil : rest.lowercased()

        let numbers = stamp.split(whereSeparator: { $0 == "-" || $0 == "T" }).compactMap { Int($0) }
        guard numbers.count == 6 else { return (nil, id) }
        var parts = DateComponents()
        parts.year = numbers[0]
        parts.month = numbers[1]
        parts.day = numbers[2]
        parts.hour = numbers[3]
        parts.minute = numbers[4]
        parts.second = numbers[5]
        return (Calendar.current.date(from: parts), id)
    }
}
