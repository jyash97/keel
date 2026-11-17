// LimitResetStore.swift
// Layer: KeelCore / Usage / services (UserDefaults).
// Saves what `ResetTracker` keeps, so a reset that happened while Keel was closed is still noticed
// at the next launch:
//   limitSnapshots.v1     the last snapshot per account and window (a few numbers and strings each)
//   limitResetHistory.v1  the last 20 early and 5 scheduled resets
// Only numbers, dates, the account's folder and its label are stored. No prompts, no log text.
// Reading is tolerant: unreadable data gives an empty result and a bad record is dropped on its own.
import Foundation

/// Decodes one element, or yields nil for an element that cannot be read, so one bad record does not
/// cost the others.
private struct LossyRecord<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

public final class LimitResetStore {
    public static let snapshotsKey = "limitSnapshots.v1"
    public static let historyKey = "limitResetHistory.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Saved copies

    public func loadSnapshots() -> [String: LimitSnapshot] {
        LimitResetStore.decodeSnapshots(defaults.data(forKey: LimitResetStore.snapshotsKey))
    }

    public func saveSnapshots(_ snapshots: [String: LimitSnapshot]) {
        if let data = LimitResetStore.encode(snapshots) {
            defaults.set(data, forKey: LimitResetStore.snapshotsKey)
        }
    }

    public func loadHistory() -> [LimitResetEvent] {
        LimitResetStore.decodeHistory(defaults.data(forKey: LimitResetStore.historyKey))
    }

    public func saveHistory(_ history: [LimitResetEvent]) {
        if let data = LimitResetStore.encode(history) {
            defaults.set(data, forKey: LimitResetStore.historyKey)
        }
    }

    // MARK: - Coding (pure, used by the tests)

    /// Unreadable data gives an empty dictionary; a record that cannot be read is dropped.
    public static func decodeSnapshots(_ data: Data?) -> [String: LimitSnapshot] {
        guard let data = data,
              let raw = try? JSONDecoder().decode([String: LossyRecord<LimitSnapshot>].self, from: data) else { return [:] }
        var result: [String: LimitSnapshot] = [:]
        for (key, record) in raw {
            if let snapshot = record.value { result[key] = snapshot }
        }
        return result
    }

    /// Unreadable data gives an empty list; a record that cannot be read is dropped. At most 20 early and
    /// 5 scheduled are kept, newest first.
    public static func decodeHistory(_ data: Data?) -> [LimitResetEvent] {
        guard let data = data,
              let raw = try? JSONDecoder().decode([LossyRecord<LimitResetEvent>].self, from: data) else { return [] }
        return ResetHistory.trimmed(raw.compactMap { $0.value })
    }

    private static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }
}
