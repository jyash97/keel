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

    /// The Claude readings the menu bar and the Now tab show: one per account.
    ///
    /// Why: Keel keeps the newest reading of every folder for ever (so the bars survive a quiet day). A "Part of"
    /// folder (`linked`: folder -> the Claude folder of the account it counts as, both cleaned) is the same login as
    /// its account, so the two readings are one account: the newer one's time and windows count, each window the
    /// highest of the group as within one folder (`window`). Before, the account's own reading always won, so a
    /// folder used for days showed days-old numbers ("0%, reset since ...") while the work went on in the linked one.
    /// The account's own folder keeps naming the reading; a linked folder stands in only while it has none.
    ///
    /// A folder that is no account's and no link's (an account removed from Keel, a folder set to Ignore) is shown
    /// only while a Claude Code session runs in it (`runningDirs`), so a removed account does not keep a badge and a
    /// card for ever. With no account at all (before the first setup) nothing is left out.
    /// Order: as given (the caller sorts).
    public static func shownClaudeReadings(_ readings: [ProfileLimits], linked: [String: String],
                                           accountDirs: [String], runningDirs: [String]) -> [ProfileLimits] {
        let wanted = Set((accountDirs + runningDirs + Array(linked.keys)).map { ProfileDiscovery.matchKey($0) })
        var groups: [String: [ProfileLimits]] = [:]
        var order: [String] = []
        for reading in readings {
            let own = ProfileDiscovery.normalize(reading.profileDir)
            if !accountDirs.isEmpty && !wanted.contains(ProfileDiscovery.matchKey(own)) { continue }
            let key = ProfileDiscovery.matchKey(linked[own] ?? own)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(reading)
        }
        return order.compactMap { key -> ProfileLimits? in
            guard let all = groups[key], let newest = all.max(by: { $0.asOf < $1.asOf }) else { return nil }
            if all.count == 1 { return newest }
            let named = all.first { ProfileDiscovery.matchKey($0.profileDir) == key } ?? newest
            return ProfileLimits(profileDir: named.profileDir,
                                 fiveHour: window(base: newest.fiveHour, others: all.compactMap { $0.fiveHour }),
                                 weekly: window(base: newest.weekly, others: all.compactMap { $0.weekly }),
                                 asOf: newest.asOf, spendLimit: newest.spendLimit)
        }
    }
}
