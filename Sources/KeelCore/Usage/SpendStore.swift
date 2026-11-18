// SpendStore.swift
// Layer: KeelCore / Usage / services (UserDefaults).
// Saves SpendRules' book (`spendState.v1` in Keel's preferences), so a limit episode that began before a restart
// keeps its start time, its per-conversation baselines and its "already announced" marks: no second notification
// and no estimate that starts again from zero after a relaunch. Numbers, dates, account keys (provider and folder)
// and conversation ids only. Reading is tolerant: unreadable data gives an empty book and a bad account is dropped
// on its own.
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
