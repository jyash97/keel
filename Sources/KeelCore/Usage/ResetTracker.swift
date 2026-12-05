// ResetTracker.swift
// Layer: KeelCore / Usage / rules (pure state machine; no clock, no files).
// Holds the last snapshot of every account and window, and the history of noticed resets. Feed it a
// `LimitReading` each time Keel reads usage; it returns the resets found. The caller saves
// `snapshots` and `history` (LimitResetStore) and decides what to announce.
//
// Rules on top of ResetDetector:
//  - a reading is skipped, never compared or kept, when its clock runs more than an hour ahead, it is a
//    month old, it is another Codex bucket than "codex", or one of its windows had already ended
//    30 minutes before the reading was stamped (a re-rendered status line, a forked Codex log);
//  - older or equal data never replaces a snapshot, so a file that lags behind cannot undo a reset;
//  - a snapshot kept by a clock that ran ahead is replaced by the next normal reading;
//  - a field the new numbers leave out (plan, window length, login tag) keeps its last known value
//    (Codex's own rule); a known difference starts again from the new numbers, with no event;
//  - a window's reset time never moves back: such numbers are older numbers with a fresh stamp;
//  - an early event with no new reset time is held until one more reading confirms it (a stale
//    re-render repeats the same numbers, the next fresh reading cancels it); the hold is in memory only;
//  - a window the account did not report is left alone;
//  - a snapshot that has not been seen for 30 days is forgotten;
//  - a reset that duplicates one already in the history (same account and window, within 30 minutes)
//    is dropped, but the snapshot is still replaced.
import Foundation

/// What `ResetTracker.observe` found.
public struct ResetObservation: Equatable {
    /// New resets, in window order (5-hour first). Already added to the history.
    public var events: [LimitResetEvent]
    /// True when a stored number, reset time or identity field changed (worth saving at once).
    public var numbersChanged: Bool
    /// True when only the time a snapshot was last seen moved (worth saving now and then).
    public var touched: Bool

    public init(events: [LimitResetEvent], numbersChanged: Bool, touched: Bool) {
        self.events = events
        self.numbersChanged = numbersChanged
        self.touched = touched
    }
}

public struct ResetTracker: Equatable {
    /// How long a snapshot is kept without being seen again.
    public static let forgetAfter: TimeInterval = 30 * 24 * 3600
    /// A reading whose own reset time is this much earlier than its time stamp belongs to a window that had ended.
    public static let staleSlack: TimeInterval = 30 * 60
    /// A reading stamped further ahead of the clock than this comes from a clock that runs ahead.
    public static let futureSlack: TimeInterval = 60 * 60

    /// An early event waiting for one more look, with the numbers that raised it.
    private struct Held: Equatable {
        var event: LimitResetEvent
        var snapshot: LimitSnapshot
    }

    /// Last snapshot per account, window and Codex limit bucket, keyed by `key(provider:accountKey:window:limitId:)`.
    public private(set) var snapshots: [String: LimitSnapshot]
    /// Newest first, at most `ResetHistory.limit`.
    public private(set) var history: [LimitResetEvent]
    /// Early events waiting for a second look, per snapshot key. In memory only: losing it at a relaunch
    /// only delays an event.
    private var held: [String: Held] = [:]

    public init(snapshots: [String: LimitSnapshot] = [:], history: [LimitResetEvent] = []) {
        self.snapshots = snapshots
        self.history = ResetHistory.trimmed(history)
    }

    /// "codex|/Users/me/.codex|weekly|codex". The limit id is part of the key because Codex writes the
    /// numbers of whichever limit bucket the last turn used ("codex", "codex_other"): keeping one
    /// snapshot per bucket lets a bucket be compared with its own earlier numbers instead of with
    /// another bucket's. A bucket never seen before has nothing to compare with, so no event.
    public static func key(provider: LimitProvider, accountKey: String, window: LimitWindowKind,
                           limitId: String?) -> String {
        "\(provider.rawValue)|\(accountKey)|\(window.rawValue)|\(limitId ?? "")"
    }

    /// Readings that are never compared or kept: from a clock that runs ahead, a month old, another
    /// Codex limit bucket than "codex", or leftover numbers whose window had already ended when they
    /// were stamped (a re-rendered status line, a forked Codex log, a re-emitted token count).
    static func shouldSkip(_ r: LimitReading, now: Date) -> Bool {
        if r.observedAt > now.addingTimeInterval(futureSlack) { return true }
        if now.timeIntervalSince(r.observedAt) > forgetAfter { return true }
        if r.provider == .codex, let id = r.limitId, id != CodexUsageReading.defaultBucket { return true }
        for window in [r.fiveHour, r.weekly] {
            if let resets = window?.resetsAt, resets < r.observedAt.addingTimeInterval(-staleSlack) { return true }
        }
        return false
    }

    /// Compares each window of `reading` with the snapshot kept for it, stores the new snapshot and
    /// returns what changed. `now` is used to skip readings from a wrong clock and to forget snapshots
    /// nobody has seen for a month.
    public mutating func observe(_ reading: LimitReading, now: Date) -> ResetObservation {
        var found: [LimitResetEvent] = []
        var numbersChanged = false
        var touched = false

        if !ResetTracker.shouldSkip(reading, now: now) {
            for kind in LimitWindowKind.allCases {
                guard var current = reading.snapshot(for: kind) else { continue }
                let key = ResetTracker.key(provider: current.provider, accountKey: current.accountKey,
                                           window: kind, limitId: current.limitId)
                // Nothing kept yet, or kept by a clock that ran ahead: start from these numbers.
                guard let previous = snapshots[key],
                      previous.observedAt <= now.addingTimeInterval(ResetTracker.futureSlack) else {
                    snapshots[key] = current
                    held[key] = nil
                    numbersChanged = true
                    continue
                }
                // Older (or the very same) data never replaces what is kept.
                if current.observedAt <= previous.observedAt { continue }
                // Codex's own rule: a field the new numbers leave out keeps its last known value.
                if current.planType == nil { current.planType = previous.planType }
                if current.windowMinutes == nil { current.windowMinutes = previous.windowMinutes }
                if current.loginTag == nil { current.loginTag = previous.loginTag }
                // Another login, plan or window length: start again from these numbers, never an event.
                if !ResetDetector.sameIdentity(previous, current) {
                    snapshots[key] = current
                    held[key] = nil
                    numbersChanged = true
                    continue
                }
                // A window's reset time never moves back: these are older numbers with a fresh stamp.
                if let was = previous.resetsAt, let next = current.resetsAt,
                   next < was.addingTimeInterval(-ResetDetector.margin) { continue }

                if let event = ResetDetector.check(previous: previous, current: current, windowKind: kind) {
                    if ResetDetector.needsSecondLook(event) {
                        if let first = held[key], current.usedPercent > first.snapshot.usedPercent {
                            record(first.event, into: &found)   // confirmed by live, rising numbers
                            held[key] = nil
                        } else {
                            if held[key] == nil { held[key] = Held(event: event, snapshot: current) }
                            continue   // keep the old snapshot until a second look confirms
                        }
                    } else {
                        record(event, into: &found)
                        held[key] = nil
                    }
                } else {
                    held[key] = nil
                }
                if previous.sameNumbers(as: current) { touched = true } else { numbersChanged = true }
                snapshots[key] = current
            }
        }

        // Forget accounts that have not reported for a month (a removed account, an old folder).
        let stale = snapshots.filter { now.timeIntervalSince($0.value.observedAt) > ResetTracker.forgetAfter }
        if !stale.isEmpty {
            for entry in stale {
                snapshots[entry.key] = nil
                held[entry.key] = nil
            }
            numbersChanged = true
        }
        return ResetObservation(events: found, numbersChanged: numbersChanged, touched: touched)
    }

    private mutating func record(_ event: LimitResetEvent, into found: inout [LimitResetEvent]) {
        guard !ResetHistory.isDuplicate(event, in: history) else { return }
        found.append(event)
        history = ResetHistory.adding([event], to: history)
    }

    /// Empties the history (Settings > Usage > Clear). Snapshots stay, so the next look still compares.
    public mutating func clearHistory() {
        history = []
    }
}
