// Fmt.swift
// Layer: KeelCore / Core / rules (pure formatting helpers, no side effects).
// Turns bytes and dates into the short strings the UI shows ("4.2 GB", "1 h 44 m", "2 min ago").
import Foundation

public enum Fmt {
    private static let kb: Double = 1024
    private static let mb: Double = 1024 * 1024
    private static let gb: Double = 1024 * 1024 * 1024

    /// "4.2 GB", "850 MB", "12 KB". Binary units, like Activity Monitor.
    public static func bytes(_ value: UInt64) -> String {
        let v = Double(value)
        if v >= gb { return String(format: "%.1f GB", v / gb) }
        if v >= mb { return String(format: "%.0f MB", v / mb) }
        if v >= kb { return String(format: "%.0f KB", v / kb) }
        return "0 KB"
    }

    /// Just the number of gigabytes with one decimal, e.g. "62.1".
    public static func gigabytesNumber(_ value: UInt64) -> String {
        String(format: "%.1f", Double(value) / gb)
    }

    /// "64 GB" for a RAM size (no decimals when it is a whole number).
    public static func ramSize(_ value: UInt64) -> String {
        let g = Double(value) / gb
        if abs(g - g.rounded()) < 0.05 { return String(format: "%.0f GB", g) }
        return String(format: "%.1f GB", g)
    }

    /// "dev server" / "dev servers": the word in lower case, with an "s" unless the count is 1. A word that
    /// starts with "MCP" keeps its capitals ("MCP server" / "MCP servers").
    public static func plural(_ word: String, count: Int) -> String {
        let base = word.hasPrefix("MCP") ? word : word.lowercased()
        return count == 1 ? base : base + "s"
    }

    /// Duration in seconds -> "1 h 44 m", "12 m", "2 d 3 h".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "\(days) d \(hours) h" }
        if hours > 0 { return "\(hours) h \(minutes) m" }
        return "\(max(minutes, 1)) m"
    }

    /// "just now", "2 min ago", "3 h ago", "5 d ago".
    public static func relative(from date: Date, now: Date) -> String {
        let s = max(0, now.timeIntervalSince(date))
        if s < 45 { return "just now" }
        if s < 3_600 { return "\(max(1, Int((s / 60).rounded()))) min ago" }
        if s < 86_400 { return "\(Int((s / 3_600).rounded())) h ago" }
        return "\(Int(s / 86_400)) d ago"
    }

    /// "3:40 pm" in the user's locale and time zone.
    public static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date).lowercased()
    }

    /// "Thu" in the user's locale.
    public static func weekday(_ date: Date) -> String {
        weekdayFormatter.string(from: date)
    }

    /// Whole days between two dates (rounded down, never negative).
    public static func wholeDays(from date: Date, to now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(date) / 86_400))
    }

    // DateFormatter is expensive to create, so they are created once and reused.
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE")
        return f
    }()
}
