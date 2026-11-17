// AnalyticsStore.swift
// Layer: KeelCore / Analytics / service (UserDefaults).
// The few values usage stats keep on this Mac, in Keel's own preferences (never in config.json):
//   analyticsId.v1          the random id (a UUID text). Exists only while stats are on: it is made when the
//                           user opts in and deleted when they opt out, so turning stats on again makes a
//                           new one. Never derived from hardware, a name, an email or any account.
//   analyticsFirstSeen.v1   when Keel first ran here (seconds). Only used for "install_age", a range.
//   analyticsLastActive.v1  the last day app_active was sent, so a relaunch the same day does not repeat it.
//   analyticsLimitsSeen.v1  which tools already sent limits_first_seen (once per install per tool).
//   analyticsLevels.v1      which usage levels (70, 90, 100) were sent for which reset window, so a relaunch
//                           inside the same window does not send them again.
// Plain values; the defaults object is a parameter so tests use their own.
import Foundation

public final class AnalyticsStore {
    public static let idKey = "analyticsId.v1"
    public static let firstSeenKey = "analyticsFirstSeen.v1"
    public static let lastActiveKey = "analyticsLastActive.v1"
    public static let limitsSeenKey = "analyticsLimitsSeen.v1"
    public static let levelsKey = "analyticsLevels.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - The random id

    /// The id, or nil when stats are off.
    public func id() -> String? {
        guard let text = defaults.string(forKey: AnalyticsStore.idKey), !text.isEmpty else { return nil }
        return text
    }

    /// Makes a new random id and keeps it.
    @discardableResult
    public func createId() -> String {
        let value = UUID().uuidString
        defaults.set(value, forKey: AnalyticsStore.idKey)
        return value
    }

    public func deleteId() {
        defaults.removeObject(forKey: AnalyticsStore.idKey)
    }

    // MARK: - First launch

    public func firstSeen() -> Date? {
        guard let seconds = defaults.object(forKey: AnalyticsStore.firstSeenKey) as? Double,
              seconds.isFinite, seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    public func saveFirstSeen(_ date: Date) {
        defaults.set(date.timeIntervalSince1970, forKey: AnalyticsStore.firstSeenKey)
    }

    // MARK: - Once a day

    public func lastActive() -> Date? {
        guard let seconds = defaults.object(forKey: AnalyticsStore.lastActiveKey) as? Double,
              seconds.isFinite, seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    public func saveLastActive(_ date: Date) {
        defaults.set(date.timeIntervalSince1970, forKey: AnalyticsStore.lastActiveKey)
    }

    // MARK: - Once per install

    public func limitsSeen() -> Set<String> {
        Set(defaults.stringArray(forKey: AnalyticsStore.limitsSeenKey) ?? [])
    }

    public func saveLimitsSeen(_ tools: Set<String>) {
        defaults.set(tools.sorted(), forKey: AnalyticsStore.limitsSeenKey)
    }

    // MARK: - Usage levels

    /// "tool.window" -> level -> reset time of the window it was sent for.
    public func levelsSent() -> [String: [Int: Double]] {
        guard let raw = defaults.dictionary(forKey: AnalyticsStore.levelsKey) as? [String: [String: Double]] else { return [:] }
        var result: [String: [Int: Double]] = [:]
        for (key, levels) in raw {
            var inner: [Int: Double] = [:]
            for (level, window) in levels { if let number = Int(level) { inner[number] = window } }
            result[key] = inner
        }
        return result
    }

    public func saveLevelsSent(_ levels: [String: [Int: Double]]) {
        var raw: [String: [String: Double]] = [:]
        for (key, inner) in levels {
            var converted: [String: Double] = [:]
            for (level, window) in inner { converted[String(level)] = window }
            raw[key] = converted
        }
        defaults.set(raw, forKey: AnalyticsStore.levelsKey)
    }
}
