// ResetNotice.swift
// Layer: KeelCore / Usage / rules (pure text; the time zone is a parameter so tests do not depend on
// the machine).
// The words for a noticed reset: the notification, the line in Settings > Usage, and the small note on a
// usage row. Times are 12-hour with lower-case am / pm ("Thu 9:00 am", "4:40 pm") in English, like every other
// time in the app.
// The copy is honest about timing: Keel only learns of a reset when Codex or Claude next reports
// usage, so it says what it read and when ("Still 72% at 1:05 pm, 0% by 4:40 pm"), never an exact moment.
import Foundation

/// One notification: every reset found for one account in one look (both windows share it).
public struct ResetNotice: Equatable {
    /// "limitreset:codex:/Users/me/.codex:1760000000", unique per look, so a later reset never replaces
    /// an unread banner.
    public var id: String
    public var title: String
    public var body: String

    public init(id: String, title: String, body: String) {
        self.id = id
        self.title = title
        self.body = body
    }

    /// The notifications for `events` (found in one look): one per account, early resets always,
    /// scheduled ones only when `includeScheduled`. Accounts with nothing to say get none. An early reset
    /// that is the same server window as one in `alreadyNoticed` (or earlier in `events`) is left out.
    public static func make(from events: [LimitResetEvent], includeScheduled: Bool,
                            alreadyNoticed: [LimitResetEvent] = [],
                            timeZone: TimeZone = .current) -> [ResetNotice] {
        var order: [String] = []
        var groups: [String: [LimitResetEvent]] = [:]
        var seen = alreadyNoticed
        for event in events where event.kind == .early || includeScheduled {
            if event.kind == .early, seen.contains(where: { ResetNotice.sameServerReset($0, event) }) { continue }
            seen.append(event)
            let key = "\(event.provider.rawValue):\(event.accountKey)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(event)
        }
        var notices: [ResetNotice] = []
        for key in order {
            guard let group = groups[key], let first = group.first else { continue }
            let anyEarly = group.contains { $0.kind == .early }
            let name = ResetText.accountName(provider: first.provider, label: first.accountLabel)
            let title = anyEarly ? "\(name) limits were reset early" : "\(name) limits reset on schedule"
            let body = group.map { ResetText.noticeLine($0, timeZone: timeZone) }.joined(separator: "\n")
            // Clamped like `LimitResetEvent.id`, so an odd time can never trap in the Int conversion.
            let raw = first.until.timeIntervalSince1970
            let seconds = raw.isFinite ? Int(Swift.max(-1.0e15, Swift.min(1.0e15, raw))) : 0
            notices.append(ResetNotice(id: "limitreset:\(key):\(seconds)", title: title, body: body))
        }
        return notices
    }

    /// The same server window seen from two folders (two profiles sharing one login, or two Codex folders
    /// on one account): same provider and window, another folder, due and new reset time within 5 minutes.
    static func sameServerReset(_ a: LimitResetEvent, _ b: LimitResetEvent) -> Bool {
        guard a.kind == .early, b.kind == .early, a.provider == b.provider, a.window == b.window,
              a.accountKey != b.accountKey, let an = a.newResetsAt, let bn = b.newResetsAt else { return false }
        return abs(a.wasDueAt.timeIntervalSince(b.wasDueAt)) <= ResetDetector.margin
            && abs(an.timeIntervalSince(bn)) <= ResetDetector.margin
    }
}

public enum ResetText {
    /// An early reset noted on a usage row stays for this long.
    public static let noteDuration: TimeInterval = 24 * 3600

    /// "Codex", or "Codex · Work" when the account has a label: named the way every notification names an account
    /// (`NoticeNames.account`). The label is "" when there is nothing to tell apart (one account).
    public static func accountName(provider: LimitProvider, label: String) -> String {
        NoticeNames.account(provider: provider.displayName, name: label)
    }

    /// "72%" (rounded, kept between 0 and 999, so an odd number can never trap or print "-0").
    public static func percent(_ value: Double) -> String {
        guard value.isFinite else { return "0%" }
        let shown = Int(min(max(value, 0), 999).rounded())
        return "\(shown)%"
    }

    /// "Weekly: 72% → 0%. It was due Thu 9:00 am. Still 72% at 1:05 pm, 0% by 4:40 pm."
    /// A new window found after the due time: "Weekly: 72% → 5%. It was due Thu 9:00 am, but a new
    /// window started before then. Still 72% at Mon 1:05 pm, 5% by Fri 10:00 am."
    /// A scheduled one: "Weekly: 72% → 0%. It reset as scheduled (due Thu 9:00 am)."
    public static func noticeLine(_ event: LimitResetEvent, timeZone: TimeZone = .current) -> String {
        let head = "\(event.window.label): \(percent(event.previousPercent)) \u{2192} \(percent(event.currentPercent))."
        switch event.kind {
        case .early:
            let due = weekdayClock(event.wasDueAt, timeZone)
            let seen = "Still \(percent(event.previousPercent)) at \(when(event.since, other: event.until, timeZone)), "
                + "\(percent(event.currentPercent)) by \(when(event.until, other: event.since, timeZone))."
            if event.until >= event.wasDueAt {
                return "\(head) It was due \(due), but a new window started before then. \(seen)"
            }
            return "\(head) It was due \(due). \(seen)"
        case .scheduled:
            return "\(head) It reset as scheduled (due \(weekdayClock(event.wasDueAt, timeZone)))."
        }
    }

    /// "Codex · Weekly · reset early · Oct 23 4:40 pm · 72% → 0%" (the list in Settings).
    public static func historyLine(_ event: LimitResetEvent, timeZone: TimeZone = .current) -> String {
        let what: String
        switch event.kind {
        case .early: what = "reset early"
        case .scheduled: what = "reset on schedule"
        }
        let name = accountName(provider: event.provider, label: event.accountLabel)
        let when = format(event.until, "MMM d h:mm a", timeZone)
        return [name, event.window.label, what, when,
                "\(percent(event.previousPercent)) \u{2192} \(percent(event.currentPercent))"].joined(separator: " · ")
    }

    /// "Reset early · today 4:40 pm" (the note next to a usage row's bars).
    public static func noteLine(_ event: LimitResetEvent, now: Date, timeZone: TimeZone = .current) -> String {
        "Reset early · \(dayWord(event.until, now: now, timeZone: timeZone)) \(format(event.until, "h:mm a", timeZone))"
    }

    /// The newest early reset of this account that was noticed within the last 24 hours, or nil.
    public static func latestEarly(in events: [LimitResetEvent], provider: LimitProvider, accountKey: String,
                                   now: Date) -> LimitResetEvent? {
        var best: LimitResetEvent?
        for event in events where event.kind == .early && event.provider == provider
            && event.accountKey == accountKey {
            let age = now.timeIntervalSince(event.until)
            guard age < noteDuration else { continue }
            if let current = best, current.until >= event.until { continue }
            best = event
        }
        return best
    }

    // MARK: - Time words

    /// "4:40 pm" on the same day as `other`, "Tue 4:40 pm" within 6 days, else "Oct 20 4:40 pm".
    private static func when(_ date: Date, other: Date, _ timeZone: TimeZone) -> String {
        if sameDay(date, other, timeZone) { return format(date, "h:mm a", timeZone) }
        if abs(date.timeIntervalSince(other)) <= 6 * 86_400 { return weekdayClock(date, timeZone) }
        return format(date, "MMM d h:mm a", timeZone)
    }

    /// "Thu 9:00 am".
    private static func weekdayClock(_ date: Date, _ timeZone: TimeZone) -> String {
        format(date, "EEE h:mm a", timeZone)
    }

    /// "today", "yesterday", or the weekday ("Tue").
    private static func dayWord(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "yesterday" }
        return format(date, "EEE", timeZone)
    }

    private static func sameDay(_ a: Date, _ b: Date, _ timeZone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(a, inSameDayAs: b)
    }

    /// A fixed English pattern in the given time zone, with lower-case am / pm like the other times in the app
    /// ("4:40 pm"). The formatter is kept per pattern and time zone (`FixedDateFormatters`): this runs for the menu
    /// bar tooltip and the Now tab for a day after an early reset, and a change of time zone simply gets its own
    /// formatter.
    private static func format(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
        FixedDateFormatters.formatter(pattern: pattern, timeZone: timeZone, lowercaseAmPm: true).string(from: date)
    }
}
