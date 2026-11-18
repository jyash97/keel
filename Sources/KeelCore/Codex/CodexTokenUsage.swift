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
//
// A total that goes DOWN is a reset, not negative use. When a conversation overflows its context window Codex
// rewrites `total_token_usage` to {total_tokens: <window>, everything else 0}, so the blended total fell to 0 and
// the per-conversation budget amount went backwards. `CodexTokenAccumulator` keeps the totals seen before such a
// drop as a base and adds the new totals on top, so the amount never falls (CodexRolloutReader feeds it, in file
// order, each token_count line once).
//
// `weight` is the "how hard is this conversation using the plan" number of the token-burn rules (see
// Usage/BurnRules): new input + 0.05 x cached input + 5 x output.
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

    /// The token-burn weight: new input + 0.05 x cached input + 5 x output (output costs about five times input,
    /// cached input about a twentieth). `total` alone when that is all there is; nil when nothing is known.
    public var weight: Double? {
        if let input = input, let output = output {
            let cached = cachedInput ?? 0
            return Double(max(0, input - cached)) + 0.05 * Double(min(cached, input)) + 5 * Double(output)
        }
        return total.map { Double($0) }
    }

    /// Field by field sum; a field missing on both sides stays missing.
    public static func + (lhs: CodexTokenUsage, rhs: CodexTokenUsage) -> CodexTokenUsage {
        func add(_ a: Int?, _ b: Int?) -> Int? {
            switch (a, b) {
            case let (x?, y?): return x + y
            case let (x?, nil): return x
            case let (nil, y?): return y
            default: return nil
            }
        }
        return CodexTokenUsage(input: add(lhs.input, rhs.input), cachedInput: add(lhs.cachedInput, rhs.cachedInput),
                               output: add(lhs.output, rhs.output), total: add(lhs.total, rhs.total))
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

/// A conversation's cumulative usage that never goes backwards. Feed it every `token_count` usage of one rollout
/// file in file order, each line once. When the blended total falls (Codex reset the counters after the context
/// window overflowed: {total_tokens: <window>, everything else 0}), the usage before the drop becomes part of the
/// base and the new numbers are added on top of it.
public struct CodexTokenAccumulator: Equatable {
    /// The sum of the totals that were reset away.
    public private(set) var base = CodexTokenUsage()
    /// The newest total fed.
    public private(set) var last: CodexTokenUsage?
    /// How many drops (resets) were seen.
    public private(set) var resets = 0

    public init() {}

    public mutating func add(_ usage: CodexTokenUsage) {
        if let previous = last, let before = previous.blended, let now = usage.blended, now < before {
            base = base + previous
            resets += 1
        }
        last = usage
    }

    /// Base plus the newest total; nil before anything was fed.
    public var current: CodexTokenUsage? {
        guard let last = last else { return nil }
        return resets == 0 ? last : base + last
    }
}

/// The conversation of a Codex session and what it has used so far. Only built when Keel is sure the
/// rollout belongs to the session (its own file, or a match that is anchored or exact), because a
/// budget pause is written under this id.
public struct CodexConversationFacts: Equatable {
    /// The thread id, lowercased. It is the `session_id` Codex sends to hooks.
    public var threadId: String
    /// The blended token total, nil when the log held no token_count yet. Never goes backwards (see
    /// `CodexTokenAccumulator`).
    public var tokens: Int?
    /// The cumulative usage behind `tokens` (four counts, reset-safe), for the token-burn weight. nil when unknown.
    public var usage: CodexTokenUsage?

    public init(threadId: String, tokens: Int?, usage: CodexTokenUsage? = nil) {
        self.threadId = threadId
        self.tokens = tokens
        self.usage = usage
    }
}
