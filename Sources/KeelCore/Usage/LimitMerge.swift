// LimitMerge.swift
// Layer: KeelCore / Usage / rules (pure: no clock, no files).
// One account, several readings of its windows at once. Every Claude Code process writes the rate limits of its OWN
// last API response to its status file, and every Codex rollout the limits of its own last turn. With two sessions at
// work, the newest file can therefore carry OLDER numbers (a lower percent) than another one: the session that
// redrew last may have had its last reply minutes ago. Taken as the account's numbers, such a dip reads as a reset.
//
// Within one window (reset times within `ResetDetector.margin` of each other) usage only goes up, so the highest
// percent of the group is the truth. A window whose reset time lies more than the margin LATER than the newest
// reading's is a newer window another session already saw (the newest reading still shows the old one), and wins.
import Foundation

public enum LimitMerge {

    /// The window to use for one kind (5-hour or weekly) of one account.
    /// - base: that window in the newest reading (by its own time). nil gives nil: the newest reading decides
    ///   which windows the account has, as before.
    /// - others: the same kind of window in every other reading of the account (base may be among them).
    /// Without a reset time on `base` there is nothing to group by, and `base` is kept as it is.
    public static func window(base: LimitWindow?, others: [LimitWindow]) -> LimitWindow? {
        guard let base = base, let baseReset = base.resetsAt else { return base }
        let timed = ([base] + others).filter { $0.resetsAt != nil && $0.usedPercent.isFinite }
        let latest = timed.compactMap { $0.resetsAt }.max() ?? baseReset
        let anchor = latest.timeIntervalSince(baseReset) > ResetDetector.margin ? latest : baseReset
        var best: LimitWindow?
        for w in timed {
            guard let at = w.resetsAt, abs(at.timeIntervalSince(anchor)) <= ResetDetector.margin else { continue }
            if let kept = best, w.usedPercent <= kept.usedPercent { continue }
            best = w
        }
        guard let top = best else { return base }
        return LimitWindow(usedPercent: top.usedPercent, resetsAt: anchor)
    }

    /// True when both windows have a reset time and the two lie within `ResetDetector.margin`: one window.
    public static func sameWindow(_ a: LimitWindow?, _ b: LimitWindow?) -> Bool {
        guard let x = a?.resetsAt, let y = b?.resetsAt else { return false }
        return abs(x.timeIntervalSince(y)) <= ResetDetector.margin
    }
}
