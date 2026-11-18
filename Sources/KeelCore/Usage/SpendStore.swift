// SpendStore.swift
// Layer: KeelCore / Usage / services (UserDefaults).
// Saves SpendRules' book (`spendState.v1` in Keel's preferences), so a limit episode that began before a restart
// keeps its start time, its per-conversation baselines and its "already announced" marks: no second notification
// and no estimate that starts again from zero after a relaunch. Numbers, dates, account keys (provider and folder)
// and conversation ids only. Reading is tolerant: unreadable data gives an empty book and a bad account is dropped
// on its own. It also keeps token burn's small "already announced" map (`burnAnnounced.v1`).
import Foundation

public final class SpendStore {
    public static let key = "spendState.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> SpendBook {
        SpendStore.decode(defaults.data(forKey: SpendStore.key))
    }

    public func save(_ book: SpendBook) {
        if let data = SpendStore.encode(book) { defaults.set(data, forKey: SpendStore.key) }
    }

    // MARK: - Token burn: what was already announced

    /// `burnAnnounced.v1`: conversation id -> the end of the 5-hour window whose red "using your 5-hour limit fast"
    /// notification went out (`BurnRules.Observation.announced`), so a relaunch inside that window does not send it
    /// again. Conversation ids and dates only; entries whose window has ended are dropped on load.
    public static let burnAnnouncedKey = "burnAnnounced.v1"

    public func loadBurnAnnounced(now: Date) -> [String: Date] {
        guard let raw = defaults.dictionary(forKey: SpendStore.burnAnnouncedKey) else { return [:] }
        var out: [String: Date] = [:]
        for (key, value) in raw {
            guard let seconds = (value as? NSNumber)?.doubleValue, seconds.isFinite else { continue }
            let end = Date(timeIntervalSince1970: seconds)
            if end > now && !key.isEmpty { out[key] = end }
        }
        return out
    }

    public func saveBurnAnnounced(_ announced: [String: Date]) {
        if announced.isEmpty {
            defaults.removeObject(forKey: SpendStore.burnAnnouncedKey)
        } else {
            defaults.set(announced.mapValues { $0.timeIntervalSince1970 }, forKey: SpendStore.burnAnnouncedKey)
        }
    }

    // MARK: - Coding (pure, used by the tests)

    /// One account, or nil when it cannot be read.
    private struct LossyAccount: Decodable {
        let value: SpendAccountState?

        init(from decoder: Decoder) throws {
            value = try? SpendAccountState(from: decoder)
        }
    }

    private struct Stored: Decodable {
        let accounts: [String: LossyAccount]
    }

    public static func decode(_ data: Data?) -> SpendBook {
        guard let data = data, let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return SpendBook() }
        var accounts: [String: SpendAccountState] = [:]
        for (key, record) in stored.accounts {
            if let state = record.value { accounts[key] = state }
        }
        return SpendBook(accounts: accounts)
    }

    public static func encode(_ book: SpendBook) -> Data? {
        try? JSONEncoder().encode(book)
    }
}
