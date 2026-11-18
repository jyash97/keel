// SpendText.swift
// Layer: KeelCore / Usage / rules (pure text).
// The words for SpendRules' verdicts: one calm card line per account, and the notification when work moves to
// credits (or stops). Fixed English, sentence case, 12-hour times ("3:45 pm", "3 pm" on the hour), the calendar
// (time zone) is a parameter so the words are the same in tests and on every Mac.
//
//   On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm      Claude (estimate, list price)
//   On usage credits · $42.10 of $50 · resets 3:45 pm                      Claude behind a gateway (exact)
//   On credits · 412 left · 38 used this hour                              Codex
//   On credits · 412 left as of 2:10 pm · resets 3:45 pm                   Codex, balance older than 10 minutes
//   On credits · unlimited · 1.2M tokens since the limit                   Codex, unlimited credits
//   Stopped at the weekly limit · resets Sat
//   Credits used up
//   Near the 5-hour limit · 92% used
import Foundation

/// A notification's two lines.
public struct SpendNotice: Equatable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public enum SpendText {
    static let dot = " \u{00B7} "
    static let approx = "\u{2248}"
    /// A Codex balance older than this is shown with its time ("412 left as of 2:10 pm").
    public static let balanceStaleAfter: TimeInterval = 10 * 60
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    // MARK: - Card line

    /// The line under an account's usage bars, or nil while it is on its plan.
    public static func cardLine(_ state: PlanState, now: Date, calendar: Calendar) -> String? {
        switch state {
        case .plan:
            return nil
        case .nearLimit(let window, let percent, let resetsAt):
            if percent >= SpendRules.limitPercent {
                return join(["At the \(windowName(window))", resetPhrase(resetsAt, window: window, now: now, calendar: calendar)])
            }
            return "Near the \(windowName(window))" + dot + "\(Int(min(max(percent, 0), 999).rounded()))% used"
        case .onCredits(let info):
            return creditsLine(info, now: now, calendar: calendar)
        case .blocked(let reason, let resetsAt):
            return blockedLine(reason, resetsAt: resetsAt, now: now, calendar: calendar)
        }
    }

    /// "On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm" (Claude), "On usage credits · $42.10 of
    /// $50 · resets 3:45 pm" (gateway), "On credits · 412 left · 38 used this hour" (Codex).
    public static func creditsLine(_ info: CreditsInfo, now: Date, calendar: Calendar) -> String {
        let window = SpendWindow(info.window)
        let resets = resetPhrase(info.resetsAt, window: window, now: now, calendar: calendar)
        switch info.provider {
        case .claude:
            if let gateway = info.gateway, let used = gateway.usedUSD, let limit = gateway.limitUSD {
                return join(["On usage credits", "\(money(used)) of \(money(limit))", resets])
            }
            var parts: [String?] = ["On usage credits"]
            if let usd = info.estimatedUSD, usd > 0 {
                parts.append("\(approx) \(money(usd)) since the \(windowName(window))")
            }
            parts.append(resets)
            return join(parts)
        case .codex:
            if info.unlimited {
                // No balance moves: the tokens since the limit say how much ran on credits.
                if let tokens = info.tokensSinceLimit, tokens >= 1 {
                    return join(["On credits", "unlimited", "\(BurnText.tokens(tokens)) tokens since the limit"])
                }
                return join(["On credits", "unlimited", resets])
            }
            guard let balance = info.balance else { return join(["On credits", resets]) }
            var left = "\(count(balance)) left"
            // Codex sends the balance only with a reply; an old one says when it was true.
            if let asOf = info.balanceAsOf, now.timeIntervalSince(asOf) > balanceStaleAfter {
                left += " as of " + when(asOf, now: now, calendar: calendar)
            }
            var parts: [String?] = ["On credits", left]
            if let hour = info.creditsUsedThisHour, hour > 0 {
                parts.append("\(count(hour)) used this hour")
            } else {
                parts.append(resets)
            }
            return join(parts)
        }
    }

    /// "Stopped at the weekly limit · resets Sat", "Credits used up", "Stopped at the monthly spend limit".
    public static func blockedLine(_ reason: BlockReason, resetsAt: Date?, now: Date, calendar: Calendar) -> String {
        switch reason {
        case .limit(let kind):
            let window = SpendWindow(kind)
            return join(["Stopped at the \(windowName(window))", resetPhrase(resetsAt, window: window, now: now, calendar: calendar)])
        case .spendLimit:
            return join(["Stopped at the monthly spend limit",
                         resetPhrase(resetsAt, window: .spendLimit, now: now, calendar: calendar)])
        case .creditsUsedUp(let role):
            let words = role == .member ? "Workspace credits used up" : "Credits used up"
            return join([words, resetPhrase(resetsAt, window: .fiveHour, now: now, calendar: calendar)])
        case .workspaceLimit(.owner):
            return "Stopped at the workspace usage limit"
        case .workspaceLimit(.member):
            return "Stopped at the limit your workspace set"
        case .billing:
            return "Stopped" + dot + "check billing"
        }
    }

    /// "$42.10 of $50 this month" for a gateway's spend limit ("42% of the spend limit" when only the percent is
    /// known), or nil when it says nothing.
    public static func gatewayLine(_ limit: ClaudeSpendLimit) -> String? {
        let period = periodPhrase(limit.period)
        if let used = limit.usedUSD, let cap = limit.limitUSD {
            return "\(money(used)) of \(money(cap))" + (period.map { " " + $0 } ?? "")
        }
        if let percent = limit.effectivePercent {
            return "\(Int(min(max(percent, 0), 999).rounded()))% of the spend limit" + (period.map { " " + $0 } ?? "")
        }
        return nil
    }

    // MARK: - Notifications

    /// "Claude · Work is now using usage credits" / "5-hour limit reached at 2:10 pm. Agents keep going on credits
    /// until 3:45 pm. ≈ $0.80 so far." Codex: "Codex · Work is now using credits" / "... 412 credits left."
    /// - accountLabel: the account's name, or "" when there is only one account.
    public static func creditsNotice(_ info: CreditsInfo, accountLabel: String, now: Date,
                                     calendar: Calendar) -> SpendNotice {
        let who = subject(info.provider, accountLabel)
        let title = who + (info.provider == .claude ? " is now using usage credits" : " is now using credits")
        var sentences = ["\(sentenceStart(windowName(SpendWindow(info.window)))) reached at \(when(info.since, now: now, calendar: calendar))."]
        if let resets = info.resetsAt, resets > now {
            sentences.append("Agents keep going on credits until \(when(resets, now: now, calendar: calendar)).")
        } else {
            sentences.append("Agents keep going on credits.")
        }
        switch info.provider {
        case .claude:
            if let gateway = info.gateway, let used = gateway.usedUSD, let limit = gateway.limitUSD {
                sentences.append("\(money(used)) of \(money(limit)) used.")
            } else if let usd = info.estimatedUSD, usd > 0 {
                sentences.append("\(approx) \(money(usd)) so far.")
            }
        case .codex:
            if info.unlimited {
                sentences.append("Credits are unlimited.")
            } else if let balance = info.balance {
                sentences.append("\(count(balance)) credits left.")
            }
        }
        return SpendNotice(title: title, body: sentences.joined(separator: " "))
    }

    /// "Claude · Work stopped at the weekly limit" / "Agents wait until it resets Sat 9 am."
    public static func blockedNotice(provider: LimitProvider, reason: BlockReason, resetsAt: Date?, accountLabel: String,
                                     now: Date, calendar: Calendar) -> SpendNotice {
        let who = subject(provider, accountLabel)
        let title: String
        switch reason {
        case .limit(let kind): title = who + " stopped at the \(windowName(SpendWindow(kind)))"
        case .spendLimit: title = who + " stopped at the monthly spend limit"
        case .creditsUsedUp(let role): title = who + (role == .member ? " · workspace credits used up" : " · credits used up")
        case .workspaceLimit(.owner): title = who + " stopped at the workspace usage limit"
        case .workspaceLimit(.member): title = who + " stopped at the limit your workspace set"
        case .billing: title = who + " stopped on a billing error"
        }
        let body: String
        if let resets = resetsAt, resets > now {
            body = "Agents wait until it resets \(when(resets, now: now, calendar: calendar))."
        } else {
            body = "Agents wait until there is room again."
        }
        return SpendNotice(title: title, body: body)
    }

    // MARK: - Pieces

    /// "5-hour limit", "weekly limit", "spend limit".
    public static func windowName(_ window: SpendWindow) -> String {
        switch window {
        case .fiveHour: return "5-hour limit"
        case .weekly: return "weekly limit"
        case .spendLimit: return "spend limit"
        }
    }

    /// "resets 3:45 pm" (today), "resets Sat 1:10 am" (5-hour window, another day), "resets Sat" (weekly), "resets
    /// Dec 1" (spend limit, a later month or day); nil without a time or when it has passed.
    public static func resetPhrase(_ resetsAt: Date?, window: SpendWindow, now: Date, calendar: Calendar) -> String? {
        guard let resets = resetsAt, resets > now else { return nil }
        if calendar.isDate(resets, inSameDayAs: now) { return "resets " + clock(resets, calendar: calendar) }
        switch window {
        case .fiveHour: return "resets " + when(resets, now: now, calendar: calendar)
        case .weekly: return "resets " + UsageHistoryText.shortWeekday(resets, calendar: calendar)
        case .spendLimit:
            if resets.timeIntervalSince(now) < 6 * 86_400 {
                return "resets " + UsageHistoryText.shortWeekday(resets, calendar: calendar)
            }
            let month = calendar.component(.month, from: resets)
            return "resets \(months[min(max(month - 1, 0), 11)]) \(calendar.component(.day, from: resets))"
        }
    }

    /// "3:45 pm", or "3 pm" on the hour.
    public static func clock(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        let half = hour < 12 ? "am" : "pm"
        if minute == 0 { return "\(twelve) \(half)" }
        return "\(twelve):\(minute < 10 ? "0" : "")\(minute) \(half)"
    }

    /// "3:45 pm" today, "Sat 3:45 pm" another day.
    public static func when(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return clock(date, calendar: calendar) }
        return UsageHistoryText.shortWeekday(date, calendar: calendar) + " " + clock(date, calendar: calendar)
    }

    /// "$4.20", "$0.80", "$50" (whole amounts of 10 or more), "$120".
    public static func money(_ value: Double) -> String {
        guard value.isFinite else { return "$0" }
        let v = max(value, 0)
        if v >= 100 { return "$\(Int(v.rounded()))" }
        let cents = Int((v * 100).rounded())
        if v >= 10 && cents % 100 == 0 { return "$\(cents / 100)" }
        let rest = cents % 100
        return "$\(cents / 100).\(rest < 10 ? "0" : "")\(rest)"
    }

    /// Credits: "412", "38", "2.5" (one decimal below 10, none when whole).
    public static func count(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let v = max(value, 0)
        if v >= 10 { return "\(Int(v.rounded()))" }
        let tenths = Int((v * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    /// "this month", "this week", "today" for the gateway's period word; nil for anything else.
    static func periodPhrase(_ period: String?) -> String? {
        guard let word = period?.lowercased() else { return nil }
        switch word {
        case "month", "monthly", "calendar_month": return "this month"
        case "week", "weekly": return "this week"
        case "day", "daily": return "today"
        default: return nil
        }
    }

    /// "Claude · Work", or "Claude" without a name.
    static func subject(_ provider: LimitProvider, _ label: String) -> String {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? provider.displayName : provider.displayName + dot + name
    }

    /// The non-empty parts joined with " · ".
    static func join(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: dot)
    }

    /// The first letter upper-cased ("weekly limit" -> "Weekly limit").
    static func sentenceStart(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
