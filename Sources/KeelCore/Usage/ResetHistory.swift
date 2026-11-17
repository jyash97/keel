// ResetHistory.swift
// Layer: KeelCore / Usage / rules (pure).
// The list of resets that were noticed: newest first, never more than 20 early and 5 scheduled ones
// (scheduled resets are frequent and must not push early ones out), and never the same reset twice
// (a log fallback that flaps between two files must not repeat a notification).
import Foundation

public enum ResetHistory {
    /// How many early events are kept.
    public static let limit = 20
    /// How many scheduled events are kept.
    public static let scheduledLimit = 5
    /// Two events of the same account and window closer than this count as one.
    public static let dedupeInterval: TimeInterval = 30 * 60

    /// True when `history` already holds an event for the same account and window within 30 minutes.
    public static func isDuplicate(_ event: LimitResetEvent, in history: [LimitResetEvent]) -> Bool {
        history.contains { old in
            old.provider == event.provider && old.accountKey == event.accountKey && old.window == event.window
                && abs(old.until.timeIntervalSince(event.until)) < dedupeInterval
        }
    }

    /// `history` with `events` added: duplicates dropped, newest first, trimmed to `limit`.
    public static func adding(_ events: [LimitResetEvent], to history: [LimitResetEvent]) -> [LimitResetEvent] {
        var result = history
        for event in events where !isDuplicate(event, in: result) {
            result.append(event)
        }
        return trimmed(result)
    }

    /// Newest first (ties broken by id so the order is stable), at most `limit` early events and
    /// `scheduledLimit` scheduled ones.
    public static func trimmed(_ history: [LimitResetEvent]) -> [LimitResetEvent] {
        let ordered = history.sorted { a, b in
            if a.until != b.until { return a.until > b.until }
            return a.id < b.id
        }
        var early = 0
        var scheduled = 0
        var kept: [LimitResetEvent] = []
        for event in ordered {
            switch event.kind {
            case .early:
                early += 1
                if early <= limit { kept.append(event) }
            case .scheduled:
                scheduled += 1
                if scheduled <= scheduledLimit { kept.append(event) }
            }
        }
        return kept
    }
}
