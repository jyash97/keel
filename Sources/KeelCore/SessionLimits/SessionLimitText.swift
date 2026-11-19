// SessionLimitText.swift
// Layer: KeelCore / SessionLimits / rules (pure text; the time zone is a parameter so tests do not
// depend on the machine).
// The words of Session limits: the sentence the agent prints when it is stopped, the two lines of a row
// in the Now tab, and the formatting of money, tokens and times. Plain and specific, no drama:
//   "Keel paused Claude Code (Work): the weekly limit is at 93%. Resume in Keel or wait until Thu 9:00 am,
//    then send a message to continue."
//   "Keel paused this Codex conversation: it has used 2.1M tokens (budget 2M). Resume in Keel, then send
//    a message to continue."
// A row in the Now tab reads "Claude · Work" over "5-hour at 91%, back at 2:00 pm".
// The agent has already ended its turn when it prints this, so after Resume the user has to send it a
// message; the words say so.
// Times are 12-hour English with a lower-case am / pm ("2:00 pm", "Thu 9:00 am", "Oct 20 2:00 pm"), the
// same look as Fmt.clock on the Now tab.
import Foundation

public enum SessionLimitText {

    // MARK: - Names

    /// "Claude Code" or "Codex" (the tool, as people say it; LimitProvider.displayName says "Claude").
    public static func toolName(_ provider: LimitProvider) -> String {
        switch provider {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    /// "Claude Code (Work)", or "Codex" with no label.
    public static func accountName(_ provider: LimitProvider, label: String) -> String {
        label.isEmpty ? toolName(provider) : "\(toolName(provider)) (\(label))"
    }

    /// "Claude" or "Codex": the short name a pause row leads with (limits belong to the Claude plan, so
    /// "Claude" is the honest word there).
    public static func shortToolName(_ provider: LimitProvider) -> String {
        switch provider {
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }

    /// "Claude · Work", or "Codex" with no label (the first part of a row).
    public static func rowTitle(_ provider: LimitProvider, label: String) -> String {
        label.isEmpty ? shortToolName(provider) : "\(shortToolName(provider)) \u{00B7} \(label)"
    }

    // MARK: - Numbers

    /// "91%" (rounded, clamped so an odd number can never print "-0%").
    public static func percent(_ value: Double) -> String {
        ResetText.percent(value)
    }

    /// "$5.20" (a cost estimate, two decimals).
    public static func dollars(_ value: Double) -> String {
        guard value.isFinite else { return "$0.00" }
        return String(format: "$%.2f", max(0, value))
    }

    /// "$5" (a whole-dollar budget).
    public static func wholeDollars(_ value: Int) -> String { "$\(value)" }

    /// "2.1M", "2M", "850K", "640". Rounded for reading, never used for a decision.
    public static func tokens(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "0" }
        if value >= 1_000_000 { return trimmed(value / 1_000_000) + "M" }
        if value >= 1_000 { return "\(Int((value / 1_000).rounded()))K" }
        return "\(Int(value.rounded()))"
    }

    private static func trimmed(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    // MARK: - Times

    /// When a pause lifts: "2:00 pm" today, "Thu 9:00 am" within 6 days, else "Oct 20 2:00 pm".
    public static func lifts(_ date: Date, now: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(date, inSameDayAs: now) { return format(date, "h:mm a", timeZone) }
        if abs(date.timeIntervalSince(now)) <= 6 * 86_400 { return format(date, "EEE h:mm a", timeZone) }
        return format(date, "MMM d h:mm a", timeZone)
    }

    /// "at 2:00 pm" today, else "Thu 9:00 am" (the words after "back" in a row).
    private static func backAt(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let when = lifts(date, now: now, timeZone: timeZone)
        return calendar.isDate(date, inSameDayAs: now) ? "at " + when : when
    }

    /// "back at 2:00 pm" today, else "back Thu 9:00 am": the reset line of a paused window's meter on the Now tab.
    public static func back(_ date: Date, now: Date, timeZone: TimeZone = .current) -> String {
        "back " + backAt(date, now: now, timeZone: timeZone)
    }

    /// A fixed English pattern (lower-case am / pm) in the given time zone, from a formatter kept per pattern and
    /// time zone (`FixedDateFormatters`): pause lines are rebuilt on every tick while a pause is shown.
    private static func format(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
        FixedDateFormatters.formatter(pattern: pattern, timeZone: timeZone, lowercaseAmPm: true).string(from: date)
    }

    // MARK: - Sentences

    /// The sentence for a pause caused by a usage window.
    public static func windowReason(provider: LimitProvider, label: String, kind: LimitWindowKind,
                                    usedPercent: Double, resetsAt: Date?, now: Date,
                                    timeZone: TimeZone = .current) -> String {
        var text = "Keel paused \(accountName(provider, label: label)): the \(kind.label.lowercased()) limit is at "
            + "\(percent(usedPercent)). Resume in Keel"
        if let reset = resetsAt { text += " or wait until \(lifts(reset, now: now, timeZone: timeZone))" }
        return text + ", then send a message to continue."
    }

    /// The sentence for a pause before credits ("Pause agents instead of using credits"): the window is used up and
    /// carrying on would be paid with usage credits. "Keel paused Claude Code: the 5-hour limit is used up, so agents
    /// would start using credits. Resume in Keel to keep going on credits, or wait until 4:10 pm."
    public static func creditsReason(provider: LimitProvider, label: String, kind: LimitWindowKind, resetsAt: Date?,
                                     now: Date, timeZone: TimeZone = .current) -> String {
        var text = "Keel paused \(accountName(provider, label: label)): the \(kind.label.lowercased()) limit is used up, "
            + "so agents would start using credits. Resume in Keel to keep going on credits"
        if let reset = resetsAt { text += ", or wait until \(lifts(reset, now: now, timeZone: timeZone))" }
        return text + "."
    }

    /// "5-hour at 91%, back at 2:00 pm" or "Weekly at 93%, back Thu 9:00 am" (the second part of a row).
    /// When the numbers are more than an hour old (`asOf`), it says so: "..., as of 11:20 am", because a
    /// paused agent sends nothing, so nothing refreshes them.
    public static func windowDetail(kind: LimitWindowKind, usedPercent: Double, resetsAt: Date?, now: Date,
                                    asOf: Date? = nil, timeZone: TimeZone = .current) -> String {
        var text = "\(kind.label) at \(percent(usedPercent))"
        if let reset = resetsAt { text += ", back \(backAt(reset, now: now, timeZone: timeZone))" }
        if let seen = asOf, now.timeIntervalSince(seen) > staleAfter {
            text += ", as of \(lifts(seen, now: now, timeZone: timeZone))"
        }
        return text
    }

    /// Numbers older than this are labelled "as of ..." on the card.
    public static let staleAfter: TimeInterval = 3600

    /// The sentence for a conversation that went over its budget.
    public static func budgetReason(provider: LimitProvider, amount: Double, budget: Int) -> String {
        switch provider {
        case .claude:
            return "Keel paused this Claude Code conversation: it has cost about \(dollars(amount)) "
                + "(budget \(wholeDollars(budget))). Resume in Keel, then send a message to continue."
        case .codex:
            return "Keel paused this Codex conversation: it has used \(tokens(amount)) tokens "
                + "(budget \(tokens(Double(budget)))). Resume in Keel, then send a message to continue."
        }
    }

    /// "$5.20 of $5 budget", "2.1M of 2M tokens".
    public static func budgetDetail(provider: LimitProvider, amount: Double, budget: Int) -> String {
        switch provider {
        case .claude: return "\(dollars(amount)) of \(wholeDollars(budget)) budget"
        case .codex: return "\(tokens(amount)) of \(tokens(Double(budget))) tokens"
        }
    }
}
