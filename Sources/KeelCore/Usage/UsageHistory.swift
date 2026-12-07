// UsageHistory.swift
// Layer: KeelCore / Usage / models (pure values, no I/O).
// The daily usage history: for each account, for each local calendar day, how many points of the WEEKLY
// limit were used that day. Built only from the used percent Keel already reads every tick; it never
// sees tokens, prompts, projects or file names. Saved as numbers and account keys in usage-history.json
// (UsageHistoryStore). The decoders are tolerant: a bad record is dropped, never an error.
//
//   UsageHistory   every account Keel has seen
//   AccountUsage   one account: the last weekly and 5-hour numbers (to take differences) and its days
//   UsageDay       one local calendar day of one account
import Foundation

/// A decoder that never throws: a record that cannot be read is nil, so one bad record costs one record.
struct UsageLossy<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// One local calendar day of one account.
public struct UsageDay: Equatable, Codable {
    /// The weekly used percent at the first reading of the day.
    public var firstWeekly: Double
    /// The weekly used percent at the last reading of the day.
    public var lastWeekly: Double
    /// Points of the weekly limit used that day: the sum of the positive changes of the weekly percent
    /// inside one weekly window. When the window restarted, the new value counts, starting from 0.
    public var usedPoints: Double
    /// How many times the 5-hour percent crossed 90 that day.
    public var hit5hAt90: Int
    /// True when Keel read the account that day (a day Keel was closed has no record at all).
    public var sawReading: Bool
    /// True when the weekly window restarted that day (on schedule or early).
    public var sawWeeklyReset: Bool

    public init(firstWeekly: Double, lastWeekly: Double, usedPoints: Double, hit5hAt90: Int = 0,
                sawReading: Bool = true, sawWeeklyReset: Bool = false) {
        self.firstWeekly = firstWeekly
        self.lastWeekly = lastWeekly
        self.usedPoints = usedPoints
        self.hit5hAt90 = hit5hAt90
        self.sawReading = sawReading
        self.sawWeeklyReset = sawWeeklyReset
    }

    private enum CodingKeys: String, CodingKey {
        case first, last, used, hit, saw, reset
    }

    /// Throws when a number is missing or not finite; the optional fields fall back to their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let first = try c.decode(Double.self, forKey: .first)
        let last = try c.decode(Double.self, forKey: .last)
        let used = try c.decode(Double.self, forKey: .used)
        guard first.isFinite, last.isFinite, used.isFinite else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "Unusable usage day"))
        }
        self.firstWeekly = min(max(first, 0), 100)
        self.lastWeekly = min(max(last, 0), 100)
        self.usedPoints = min(max(used, 0), 10_000)
        self.hit5hAt90 = min(max((try? c.decodeIfPresent(Int.self, forKey: .hit)) ?? 0, 0), 1_000)
        self.sawReading = (try? c.decodeIfPresent(Bool.self, forKey: .saw)) ?? true
        self.sawWeeklyReset = (try? c.decodeIfPresent(Bool.self, forKey: .reset)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(firstWeekly, forKey: .first)
        try c.encode(lastWeekly, forKey: .last)
        try c.encode(usedPoints, forKey: .used)
        try c.encode(hit5hAt90, forKey: .hit)
        try c.encode(sawReading, forKey: .saw)
        try c.encode(sawWeeklyReset, forKey: .reset)
    }
}

/// One account (its own folder and the folders counted as part of it) with its days. The label and colour are not
/// kept: they are looked up when the chart is drawn, so renaming an account renames its history.
public struct AccountUsage: Equatable, Codable {
    public var provider: LimitProvider
    /// The newest weekly numbers seen: the base for the next difference, and for the pace.
    public var lastWeekly: Double?
    public var lastWeeklyResetsAt: Date?
    /// The newest 5-hour percent seen, to notice a crossing of 90.
    public var lastFiveHour: Double?
    /// When the newest numbers were true. Older or equal numbers are ignored.
    public var lastObservedAt: Date?
    /// Local calendar day ("2026-11-16", see `UsageHistoryRules.dayKey`) to its numbers.
    public var days: [String: UsageDay]

    public init(provider: LimitProvider, lastWeekly: Double? = nil, lastWeeklyResetsAt: Date? = nil,
                lastFiveHour: Double? = nil, lastObservedAt: Date? = nil, days: [String: UsageDay] = [:]) {
        self.provider = provider
        self.lastWeekly = lastWeekly
        self.lastWeeklyResetsAt = lastWeeklyResetsAt
        self.lastFiveHour = lastFiveHour
        self.lastObservedAt = lastObservedAt
        self.days = days
    }

    private enum CodingKeys: String, CodingKey {
        case provider, weekly, resets, five, seen, days
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.provider = try c.decode(LimitProvider.self, forKey: .provider)
        func number(_ key: CodingKeys) -> Double? {
            guard let value = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil, value.isFinite else { return nil }
            return value
        }
        self.lastWeekly = number(.weekly).map { min(max($0, 0), 100) }
        self.lastFiveHour = number(.five).map { min(max($0, 0), 100) }
        self.lastWeeklyResetsAt = number(.resets).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        self.lastObservedAt = number(.seen).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        var days: [String: UsageDay] = [:]
        if let raw = try? c.decode([String: UsageLossy<UsageDay>].self, forKey: .days) {
            for (key, entry) in raw where key.count == 10 {
                if let day = entry.value { days[key] = day }
            }
        }
        self.days = days
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(provider, forKey: .provider)
        try c.encodeIfPresent(lastWeekly, forKey: .weekly)
        try c.encodeIfPresent(lastWeeklyResetsAt?.timeIntervalSince1970, forKey: .resets)
        try c.encodeIfPresent(lastFiveHour, forKey: .five)
        try c.encodeIfPresent(lastObservedAt?.timeIntervalSince1970, forKey: .seen)
        try c.encode(days, forKey: .days)
    }
}

/// Every account Keel has read, keyed by the account key (`UsageHistoryRules.accountKey`).
public struct UsageHistory: Equatable, Codable {
    /// Bumped only if the layout changes in a way old code cannot read.
    public static let formatVersion = 1

    public var accounts: [String: AccountUsage]

    public init(accounts: [String: AccountUsage] = [:]) {
        self.accounts = accounts
    }

    public var isEmpty: Bool { accounts.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case version, accounts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        guard version <= UsageHistory.formatVersion else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "Newer usage history"))
        }
        var accounts: [String: AccountUsage] = [:]
        if let raw = try? c.decode([String: UsageLossy<AccountUsage>].self, forKey: .accounts) {
            for (key, entry) in raw where !key.isEmpty {
                if let account = entry.value { accounts[key] = account }
            }
        }
        self.accounts = accounts
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(UsageHistory.formatVersion, forKey: .version)
        try c.encode(accounts, forKey: .accounts)
    }
}

// MARK: - What goes into `record`

/// What one account reported in one tick. `key` comes from `UsageHistoryRules.accountKey`.
public struct UsageSampleAccount: Equatable {
    public var key: String
    public var provider: LimitProvider
    public var fiveHour: LimitWindow?
    public var weekly: LimitWindow?
    /// When the numbers were true (the status line's or the Codex log line's time), not when Keel looked.
    public var observedAt: Date

    public init(key: String, provider: LimitProvider, fiveHour: LimitWindow?, weekly: LimitWindow?,
                observedAt: Date) {
        self.key = key
        self.provider = provider
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.observedAt = observedAt
    }
}

/// Everything one tick reported. Several entries with one key (two folders of one account) count once.
public struct UsageSample: Equatable {
    public var accounts: [UsageSampleAccount]

    public init(accounts: [UsageSampleAccount]) {
        self.accounts = accounts
    }
}

// MARK: - What comes out for the chart

/// One day for the chart, oldest first in a list, today last.
public struct UsageDayPoint: Equatable {
    /// Start of the local day.
    public var day: Date
    public var points: Double
    public var isToday: Bool
    public var hasReading: Bool
    public var hit5hLimit: Bool
    public var isWeeklyResetDay: Bool

    public init(day: Date, points: Double, isToday: Bool, hasReading: Bool, hit5hLimit: Bool,
                isWeeklyResetDay: Bool) {
        self.day = day
        self.points = points
        self.isToday = isToday
        self.hasReading = hasReading
        self.hit5hLimit = hit5hLimit
        self.isWeeklyResetDay = isWeeklyResetDay
    }
}

/// How the week is going.
public enum UsagePaceVerdict: Equatable {
    /// Under half used and not running out.
    case plenty
    /// Half used or more, and not running out before the reset.
    case onPace
    /// At the recent daily rate the limit runs out at this time, before the reset.
    case ahead(runsOutAt: Date)
    /// Not enough days yet to say.
    case unknown
}

/// The current weekly window of one account.
public struct UsagePace: Equatable {
    public var usedPercent: Double
    public var resetsAt: Date
    /// Days until the reset, fractional.
    public var daysLeft: Double
    /// Points per day that would use exactly what is left by the reset. Nil in the last minutes.
    public var evenPacePerDay: Double?
    /// The recent daily rate the projection used (points per day), or nil when there is none.
    public var recentPerDay: Double?
    public var verdict: UsagePaceVerdict

    public init(usedPercent: Double, resetsAt: Date, daysLeft: Double, evenPacePerDay: Double?,
                recentPerDay: Double?, verdict: UsagePaceVerdict) {
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.daysLeft = daysLeft
        self.evenPacePerDay = evenPacePerDay
        self.recentPerDay = recentPerDay
        self.verdict = verdict
    }
}
