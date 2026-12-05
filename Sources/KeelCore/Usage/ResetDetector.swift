// ResetDetector.swift
// Layer: KeelCore / Usage / rules (pure: no clock, no files, no network).
// Notices a usage-limit reset that nobody announced, from two looks at numbers Keel already reads
// (Codex session logs, Claude's status line). It compares the snapshot it kept with the new one:
//
//   Early reset   the window was not due yet, usage fell by 10 points or more, and the window really
//                 restarted (a new reset time, no reset time, or usage at 2% or a tenth of before).
//                 Without a new reset time the tracker waits for one more look (`needsSecondLook`).
//   Early, inferred  the numbers were seen at or after the due time, but the new window's start
//                 (its reset time minus its length) lies more than an hour before the due time: the
//                 reset came early and was only noticed late.
//   Scheduled     the new numbers were seen at or after the window's reset time, the new window began
//                 at or after the due time, and usage fell by 10 points or more. Kept for history;
//                 notified only when the user asks for it.
//
// Identity is compared only when both sides say (plan, limit, login tag, window length): Codex leaves
// plan_type out of some snapshots, and the tracker fills a missing field from the last known one. A
// known difference means another login, plan or window, and the tracker starts again without an event.
// Every guard exists to avoid a false alarm: another account, older data, or a usage dip that is only
// a smaller number.
import Foundation

public enum ResetDetector {
    /// How far before the due time a look must be to count as "not due yet" (and how far a new reset
    /// time must move to count as a new window).
    public static let margin: TimeInterval = 5 * 60
    /// The smallest drop in used percent that counts as a reset.
    public static let minimumDrop: Double = 10
    /// A window that reads this low or lower has plainly restarted.
    public static let restartedBelow: Double = 2
    /// A window also counts as restarted at this fraction of its earlier usage (60% to 6% does, 60% to 7% does not).
    public static let restartedFraction: Double = 0.1
    /// How much earlier than the due time an inferred new window may start (Claude rounds reset times to the hour).
    public static let inferTolerance: TimeInterval = 3600

    /// The reset between `previous` and `current`, or nil when there is none or when the two cannot be
    /// compared. `windowKind` says which window both snapshots are.
    public static func check(previous: LimitSnapshot, current: LimitSnapshot,
                             windowKind: LimitWindowKind) -> LimitResetEvent? {
        // Same account, plan, limit, login and window length. A known difference means these are not
        // the same thing, so nothing is concluded.
        guard sameIdentity(previous, current) else { return nil }
        // Never compare against older data.
        guard current.observedAt > previous.observedAt else { return nil }
        guard let due = previous.resetsAt else { return nil }
        // Usage must have dropped by a clear margin.
        guard previous.usedPercent >= minimumDrop,
              current.usedPercent <= previous.usedPercent - minimumDrop else { return nil }

        if current.observedAt >= due {
            // Seen after the due time, but the new window began well before it: the reset was early.
            if let next = current.resetsAt {
                let minutes = current.windowMinutes ?? windowKind.length / 60
                if next.addingTimeInterval(-minutes * 60) < due.addingTimeInterval(-inferTolerance) {
                    return event(.early, previous: previous, current: current, due: due, window: windowKind)
                }
            }
            return event(.scheduled, previous: previous, current: current, due: due, window: windowKind)
        }
        guard current.observedAt < due.addingTimeInterval(-margin) else { return nil }
        // The window really restarted (a leftover lower number from another file is not a reset).
        var restarted = current.usedPercent <= max(restartedBelow, previous.usedPercent * restartedFraction)
        if let next = current.resetsAt {
            if next > due.addingTimeInterval(margin) { restarted = true }
        } else {
            restarted = true
        }
        guard restarted else { return nil }
        return event(.early, previous: previous, current: current, due: due, window: windowKind)
    }

    /// Whether a used percent that FELL from `previous` to `current` within one account's window is a restart (the
    /// window began again), or only older numbers with a newer stamp. Every Claude Code process writes the rate
    /// limits of its own last reply (every Codex rollout those of its own last turn), so with two sessions at work a
    /// redraw can carry a lower percent than one seen a moment before. Within one window usage never goes down, so a
    /// fall is a restart only when the reset time moved by more than `margin`, when usage fell by `minimumDrop` or
    /// more, or when it fell under `restartedBelow`. Any other fall is stale: the caller ignores that reading.
    /// A reset time missing on either side counts as not moved.
    public static func fallIsRestart(from previous: Double, previousResetsAt: Date?, to current: Double,
                                     currentResetsAt: Date?) -> Bool {
        if resetMoved(from: previousResetsAt, to: currentResetsAt) { return true }
        return previous - current >= minimumDrop || current < restartedBelow
    }

    /// True when both reset times are known and lie more than `margin` apart: another window. A reset time missing on
    /// either side counts as not moved. The usage history and the token-burn rules start a window again on it.
    public static func resetMoved(from previous: Date?, to current: Date?) -> Bool {
        guard let was = previous, let next = current else { return false }
        return abs(next.timeIntervalSince(was)) > margin
    }

    /// Same account, plan, limit, login and window length. A field counts only when both sides have it
    /// (Codex leaves plan_type out of header snapshots; the tracker fills it from the last snapshot).
    public static func sameIdentity(_ a: LimitSnapshot, _ b: LimitSnapshot) -> Bool {
        guard a.provider == b.provider, a.accountKey == b.accountKey else { return false }
        return agree(a.planType, b.planType) && agree(a.limitId, b.limitId)
            && agree(a.loginTag, b.loginTag) && agree(a.windowMinutes, b.windowMinutes)
    }

    private static func agree<T: Equatable>(_ a: T?, _ b: T?) -> Bool {
        guard let a = a, let b = b else { return true }
        return a == b
    }

    /// An early event backed only by low usage or a missing reset time (no new reset time). The tracker
    /// waits for one more reading before it counts, because a leftover number from an idle session
    /// looks exactly like this. Inferred events (seen after the due time) never need it.
    public static func needsSecondLook(_ event: LimitResetEvent) -> Bool {
        guard event.kind == .early, event.until < event.wasDueAt else { return false }
        guard let next = event.newResetsAt else { return true }
        return next <= event.wasDueAt.addingTimeInterval(margin)
    }

    private static func event(_ kind: LimitResetKind, previous: LimitSnapshot, current: LimitSnapshot,
                              due: Date, window: LimitWindowKind) -> LimitResetEvent {
        LimitResetEvent(kind: kind, provider: current.provider, accountKey: current.accountKey,
                        accountLabel: current.accountLabel, window: window,
                        previousPercent: previous.usedPercent, currentPercent: current.usedPercent,
                        wasDueAt: due, newResetsAt: current.resetsAt,
                        since: previous.observedAt, until: current.observedAt)
    }
}
