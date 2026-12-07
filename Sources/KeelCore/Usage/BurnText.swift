// BurnText.swift
// Layer: KeelCore / Usage / rules (pure text).
// The words for BurnRules' flags: the line on a session row, and the notification (red only). Fixed English,
// sentence case, 12-hour times; a run-out time is rounded to 5 minutes ("around 3:40 pm").
//
//   Using your 5-hour limit fast · 18% in 15 min                  amber
//   At this pace the 5-hour limit runs out around 3:40 pm          red
//   Spending fast · about $18 an hour                              Claude without rate limits
//   Using tokens fast · about 1.4M an hour                         Codex without rate limits
//   api is using your 5-hour limit fast
//   18% in the last 15 min, 70% of your use. At this pace it runs out around 3:40 pm; resets 5:10 pm.
import Foundation

public enum BurnText {
    /// The line on the session's row.
    public static func rowLine(_ flag: BurnFlag, now: Date, calendar: Calendar) -> String {
        if flag.withoutLimits {
            guard let perHour = flag.amountPerHour else {
                return flag.provider == .claude ? "Spending fast" : "Using tokens fast"
            }
            if flag.provider == .claude {
                return "Spending fast" + SpendText.dot + "about \(SpendText.money(perHour)) an hour"
            }
            return "Using tokens fast" + SpendText.dot + "about \(tokens(perHour)) an hour"
        }
        if flag.level == .runningOutSoon, let out = flag.runsOutAt {
            return "At this pace the 5-hour limit runs out around \(around(out, now: now, calendar: calendar))"
        }
        if let points = flag.points, let minutes = flag.minutes {
            return "Using your 5-hour limit fast" + SpendText.dot + "\(percent(points)) in \(wholeMinutes(minutes)) min"
        }
        return "Using your 5-hour limit fast"
    }

    /// The notification for a red flag (`BurnEvent.runningOutSoon`): "api is using your 5-hour limit fast" / "18% in
    /// the last 15 min, 70% of your use. At this pace it runs out around 3:40 pm; resets 5:10 pm."
    /// - sessionLabel: the session's name as every notification says it ("Claude Code in api", `NoticeNames.session`).
    public static func notice(_ flag: BurnFlag, sessionLabel: String, now: Date, calendar: Calendar) -> SpendNotice {
        let name = sessionLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (name.isEmpty ? "A session" : name) + " is using your 5-hour limit fast"
        var sentences: [String] = []
        if let points = flag.points, let minutes = flag.minutes {
            var first = "\(percent(points)) in the last \(wholeMinutes(minutes)) min"
            if let share = flag.share { first += ", \(Int((min(max(share, 0), 1) * 100).rounded()))% of your use" }
            sentences.append(first + ".")
        }
        var pace = ""
        if let out = flag.runsOutAt { pace = "At this pace it runs out around \(around(out, now: now, calendar: calendar))" }
        if let resets = flag.resetsAt, resets > now {
            let when = "resets \(SpendText.when(resets, now: now, calendar: calendar))"
            pace = pace.isEmpty ? SpendText.sentenceStart(when) : pace + "; " + when
        }
        if !pace.isEmpty { sentences.append(pace + ".") }
        return SpendNotice(title: title, body: sentences.joined(separator: " "))
    }

    // MARK: - Pieces

    /// A time rounded to the nearest 5 minutes: "3:40 pm", "Sat 1:05 am".
    public static func around(_ date: Date, now: Date, calendar: Calendar) -> String {
        let seconds = date.timeIntervalSince1970
        let rounded = Date(timeIntervalSince1970: (seconds / 300).rounded() * 300)
        return SpendText.when(rounded, now: now, calendar: calendar)
    }

    /// "18%" (whole points, at least 1 when there was any rise).
    static func percent(_ points: Double) -> String {
        guard points.isFinite, points > 0 else { return "0%" }
        return "\(max(1, Int(points.rounded())))%"
    }

    static func wholeMinutes(_ minutes: Double) -> Int {
        guard minutes.isFinite else { return 0 }
        return max(1, Int(minutes.rounded()))
    }

    /// "1.4M", "850K", "12K", "900".
    public static func tokens(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let v = max(value, 0)
        if v >= 1_000_000 {
            let tenths = Int((v / 100_000).rounded())
            return tenths % 10 == 0 ? "\(tenths / 10)M" : "\(tenths / 10).\(tenths % 10)M"
        }
        if v >= 1_000 {
            let thousands = Int((v / 1_000).rounded())
            return thousands >= 1_000 ? "1M" : "\(thousands)K"
        }
        return "\(Int(v.rounded()))"
    }
}
