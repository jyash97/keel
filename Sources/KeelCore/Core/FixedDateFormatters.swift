// FixedDateFormatters.swift
// Layer: KeelCore / Core (shared helper).
// Fixed-pattern English `DateFormatter`s, made once per pattern, time zone and calendar and then only read.
// Making a DateFormatter is expensive (it loads ICU data), and some texts are built on every tick or render
// (the menu bar tooltip, the Now tab's reset and pause lines). DateFormatter is thread-safe for formatting since
// macOS 10.9; a cached formatter is never changed after it is made, so the work queue and the main thread can
// share it. The lock guards only the dictionary.
import Foundation

enum FixedDateFormatters {
    /// More keys than this (a time zone that keeps changing) empties the cache, so it never grows without end.
    static let maxEntries = 32

    private static var cache: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    /// An `en_US_POSIX` formatter for `pattern` in `timeZone`. `calendar`, when given, is set as the formatter's
    /// calendar (its time zone is still `timeZone`); `lowercaseAmPm` makes "a" read "am" / "pm".
    /// The same arguments always give the same formatter, which must not be changed by the caller.
    static func formatter(pattern: String, timeZone: TimeZone, calendar: Calendar? = nil,
                          lowercaseAmPm: Bool = false) -> DateFormatter {
        let key = [pattern, timeZone.identifier, calendar.map { "\($0.identifier)" } ?? "-",
                   lowercaseAmPm ? "ampm" : "AMPM"].joined(separator: "|")
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[key] { return hit }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let calendar = calendar { formatter.calendar = calendar }
        formatter.timeZone = timeZone
        if lowercaseAmPm {
            formatter.amSymbol = "am"
            formatter.pmSymbol = "pm"
        }
        formatter.dateFormat = pattern
        if cache.count >= maxEntries { cache.removeAll() }
        cache[key] = formatter
        return formatter
    }

    /// How many formatters are kept (tests).
    static var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }
}
