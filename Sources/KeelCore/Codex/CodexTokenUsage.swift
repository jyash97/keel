// CodexTokenUsage.swift
// Layer: KeelCore / Codex / rules (pure).
// How many tokens a Codex conversation has used so far, read from the newest `token_count` line of its
// rollout log. Session limits (Sessions > Settings) uses it for the per-conversation budget.
//
// A token_count line looks like
//   {"type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1200,
//    "cached_input_tokens":800,"output_tokens":300,"reasoning_output_tokens":120,"total_tokens":1500},
//    "last_token_usage":{...},"model_context_window":272000},"rate_limits":{...}}}
// `total_token_usage` is CUMULATIVE for the conversation (`last_token_usage` is just the latest request).
// `info` can be null on the first lines. Only the four numbers below are read; nothing else of the line
// is kept (the rest can hold prompts and outputs).
//
// The number Keel compares with the budget is the BLENDED total, which is what Codex itself shows as
// "tokens used":
//     (input_tokens - cached_input_tokens) + output_tokens
// Cached input is re-read context that costs almost nothing, so it is left out; reasoning tokens are
// already inside output_tokens, so they are not added again.
// Tolerant: a missing cached_input_tokens counts as 0; when only total_tokens is there, it is used.
import Foundation

public struct CodexTokenUsage: Equatable {
    public var input: Int?
    public var cachedInput: Int?
    public var output: Int?
    public var total: Int?

    public init(input: Int? = nil, cachedInput: Int? = nil, output: Int? = nil, total: Int? = nil) {
        self.input = input
        self.cachedInput = cachedInput
        self.output = output
        self.total = total
    }

    /// The blended total (see the file comment), or nil when the line holds nothing usable.
    public var blended: Int? {
        if let input = input, let output = output {
            return max(0, input - (cachedInput ?? 0)) + output
        }
        return total
    }

    /// The usage inside a rollout line's `payload` (`payload.info.total_token_usage`), or nil when the
    /// payload has no usable numbers (`info` null, `total_token_usage` missing, nothing numeric).
    public static func parse(payload: [String: Any]) -> CodexTokenUsage? {
        guard let info = payload["info"] as? [String: Any],
              let usage = info["total_token_usage"] as? [String: Any] else { return nil }
        let found = CodexTokenUsage(input: count(usage["input_tokens"]),
                                    cachedInput: count(usage["cached_input_tokens"]),
                                    output: count(usage["output_tokens"]),
                                    total: count(usage["total_tokens"]))
        return found.blended == nil ? nil : found
    }

    /// A whole, non-negative count from a JSON number (or numeric string); nil for anything else.
    private static func count(_ value: Any?) -> Int? {
        guard let number = ClaudeStatusParser.number(value), number.isFinite, number >= 0, number < 1e15 else {
            return nil
        }
        return Int(number)
    }
}

/// The conversation of a Codex session and what it has used so far. Only built when Keel is sure the
/// rollout belongs to the session (its own file, or a match that is anchored or exact), because a
/// budget pause is written under this id.
public struct CodexConversationFacts: Equatable {
    /// The thread id, lowercased. It is the `session_id` Codex sends to hooks.
    public var threadId: String
    /// The blended token total, nil when the log held no token_count yet.
    public var tokens: Int?

    public init(threadId: String, tokens: Int?) {
        self.threadId = threadId
        self.tokens = tokens
    }
}
