// UsageHistoryText.swift
// Layer: KeelCore / Usage / rules (pure text).
// The words of the daily usage chart: the one calm headline sentence, the run-out time and the spoken
// summary of the bars. Fixed English with 12-hour times ("Thu around 3 pm"), like the rest of the app;
// the calendar (time zone) is a parameter so the words are the same in tests and on every Mac.
import Foundation

public enum UsageHistoryText {
    /// Shown when no account has a reading yet.
    public static let emptyNote = "Daily usage starts today. Keel keeps 14 days on this Mac."

    private static let shortWeekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let longWeekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// "Thu", "Monday" and "M" (the letter under a bar) for a date.
    public static func shortWeekday(_ date: Date, calendar: Calendar) -> String {
        shortWeekdays[weekdayIndex(date, calendar)]
    }

    public static func longWeekday(_ date: Date, calendar: Calendar) -> String {
        longWeekdays[weekdayIndex(date, calendar)]
    }

    public static func weekdayInitial(_ date: Date, calendar: Calendar) -> String {
        String(shortWeekdays[weekdayIndex(date, calendar)].prefix(1))
    }

    private static func weekdayIndex(_ date: Date, _ calendar: Calendar) -> Int {
        min(max(calendar.component(.weekday, from: date) - 1, 0), 6)
    }

    /// "Thu around 3 pm", or "today around 3 pm" when it is today: the time rounded to the nearest hour.
    public static func runOutPhrase(_ date: Date, now: Date, calendar: Calendar) -> String {
        let minute = calendar.component(.minute, from: date)
        let second = calendar.component(.second, from: date)
        let shift = (minute >= 30 ? 3600 - minute * 60 : -minute * 60) - second
        let rounded = date.addingTimeInterval(TimeInterval(shift))
        let hour = calendar.component(.hour, from: rounded)
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        let clock = "\(twelve) \(hour < 12 ? "am" : "pm")"
        let day = calendar.isDate(rounded, inSameDayAs: now) ? "today" : shortWeekday(rounded, calendar: calendar)
        return "\(day) around \(clock)"
    }

    /// "58% of week used · on pace", "71% of week used · at this pace you run out Thu around 3 pm",
    /// "12% of week used · plenty left", "Tracking since Tue" (not enough data yet).
    public static func headline(pace: UsagePace?, trackedSince: Date?, now: Date, calendar: Calendar) -> String {
        guard let pace = pace else {
            guard trackedSince != nil else { return "Daily usage starts today" }
            return "Weekly limit reset \u{00B7} waiting for new numbers"
        }
        let used = "\(percentText(pace.usedPercent)) of week used"
        switch pace.verdict {
        case .plenty:
            return "\(used) \u{00B7} plenty left"
        case .onPace:
            return "\(used) \u{00B7} on pace"
        case .ahead(let runsOutAt):
            if pace.usedPercent >= 99.5 {
                return "Weekly limit reached \u{00B7} resets \(runOutPhrase(pace.resetsAt, now: now, calendar: calendar))"
            }
            return "\(used) \u{00B7} at this pace you run out \(runOutPhrase(runsOutAt, now: now, calendar: calendar))"
        case .unknown:
            guard let since = trackedSince else { return used }
            if calendar.isDate(since, inSameDayAs: now) { return "Tracking since today" }
            return "Tracking since \(shortWeekday(since, calendar: calendar))"
        }
    }

    /// The headline for one account straight from the history. An account whose numbers come without a reset time
    /// has no pace, but its window has not reset either: it says only how much of the week is used.
    public static func headline(history: UsageHistory, accountKey: String, now: Date, calendar: Calendar) -> String {
        let pace = UsageHistoryRules.pace(history: history, accountKey: accountKey, now: now, calendar: calendar)
        if pace == nil, let account = history.accounts[accountKey], let used = account.lastWeekly,
           account.lastWeeklyResetsAt == nil {
            return "\(percentText(used)) of week used"
        }
        let since = UsageHistoryRules.trackedSince(history: history, accountKey: accountKey, calendar: calendar)
        return headline(pace: pace, trackedSince: since, now: now, calendar: calendar)
    }

    /// "Last 14 days: Monday 18 percent, Tuesday no reading, ..., today 12 percent." For VoiceOver.
    public static func chartSummary(_ days: [UsageDayPoint], calendar: Calendar) -> String {
        guard !days.isEmpty else { return "No daily usage yet" }
        let parts = days.map { day -> String in
            let name = day.isToday ? "today" : longWeekday(day.day, calendar: calendar)
            guard day.hasReading else { return "\(name) no reading" }
            var text = "\(name) \(Int(min(max(day.points, 0), 999).rounded())) percent"
            if day.hit5hLimit { text += ", 5-hour limit reached" }
            if day.isWeeklyResetDay { text += ", weekly limit reset" }
            return text
        }
        return "Last \(days.count) days: " + parts.joined(separator: ", ")
    }

    /// "58%" (rounded, kept between 0 and 100).
    public static func percentText(_ value: Double) -> String {
        guard value.isFinite else { return "0%" }
        return "\(Int(min(max(value, 0), 100).rounded()))%"
    }
}
