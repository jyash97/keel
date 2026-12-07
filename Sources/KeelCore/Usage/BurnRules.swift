// BurnRules.swift
// Layer: KeelCore / Usage / models and rules (pure).
// "This session is using tokens fast": which live session is eating the account's 5-hour limit, and whether, at
// the current pace, the limit runs out before it resets.
//
// Inputs per account (its own folders; the app builds one BurnAccountInput per account key, with the LIVE sessions of
// every folder of that account):
//   - the account's 5-hour used percent and when it was true (a short history is kept here: 15 minutes);
//   - per session a cumulative weight: Claude Code, `cost.total_cost_usd`; Codex, CodexTokenUsage.weight
//     (new input + 0.05 x cached + 5 x output, from `total_token_usage`), and a cumulative amount for accounts
//     without rate limits (Claude: dollars; Codex: blended tokens).
//
// Attribution: the account's rise over the window (newest minus oldest reading of the last 15 minutes) is split
// across the sessions by their share of the weight added in that time (only rises count, so a counter reset is
// not negative use). When no session's weight rose, the rise is "other use" (claude.ai, another Mac ...) and no
// session is flagged.
//
// Flags (per session):
//   usingFast (amber)       the account has 2 or more readings at least 5 minutes apart, the newest under 3 minutes
//                           old, the account rose 2 points or more, the session's share of that pace is 30 points an
//                           hour or more AND 40% or more of the rise, AND at the account's pace the 5-hour limit runs
//                           out before it resets.
//   runningOutSoon (red)    the same, and the limit runs out within 60 minutes.
//   A flag stays (at its last level) until the session's pace has been under 20 points an hour for 10 minutes.
//   Without rate limits (an API key, Bedrock: no 5-hour window), a session is usingFast above
//   `BurnSettings.dollarsPerHour` (Claude) or `tokensPerHour` (Codex), measured the same way over its own readings,
//   and the flag clears after 10 minutes under two thirds of that.
// Events: `runningOutSoon` once per session and 5-hour window (red only).
import Foundation

/// The two Config numbers for accounts without rate limits.
public struct BurnSettings: Equatable {
    public var dollarsPerHour: Double
    public var tokensPerHour: Double

    public init(dollarsPerHour: Double = Config.defaultBurnDollarsPerHour,
                tokensPerHour: Double = Double(Config.defaultBurnTokensPerHour)) {
        self.dollarsPerHour = dollarsPerHour
        self.tokensPerHour = tokensPerHour
    }

    public init(config: Config) {
        self.init(dollarsPerHour: config.burnDollarsPerHour, tokensPerHour: Double(config.burnTokensPerHour))
    }
}

/// One live session's cumulative numbers at one moment.
public struct BurnSessionReading: Equatable {
    /// The conversation id (Claude session id, Codex thread id): the key of the result.
    public var key: String
    /// Cumulative attribution weight: Claude, dollars; Codex, `CodexTokenUsage.weight`.
    public var weight: Double
    /// Cumulative amount for the per-hour line without rate limits: Claude, dollars; Codex, blended tokens.
    public var amount: Double
    /// When the numbers were true (Claude: the status file's time; Codex: the rollout's last change).
    public var at: Date
    /// When the session's process started, when known (a session that started inside the window counts from 0).
    public var startedAt: Date?

    public init(key: String, weight: Double, amount: Double, at: Date, startedAt: Date? = nil) {
        self.key = key
        self.weight = weight
        self.amount = amount
        self.at = at
        self.startedAt = startedAt
    }
}

/// What one tick knows about one account.
public struct BurnAccountInput: Equatable {
    /// `UsageHistoryRules.accountKey(provider:folder:shared:)`.
    public var key: String
    public var provider: LimitProvider
    /// The 5-hour window, nil for an account without rate limits (API key, Bedrock).
    public var fiveHour: LimitWindow?
    /// When the window numbers were true.
    public var observedAt: Date
    /// The live sessions of the login.
    public var sessions: [BurnSessionReading]

    public init(key: String, provider: LimitProvider, fiveHour: LimitWindow?, observedAt: Date,
                sessions: [BurnSessionReading]) {
        self.key = key
        self.provider = provider
        self.fiveHour = fiveHour
        self.observedAt = observedAt
        self.sessions = sessions
    }
}

public enum BurnLevel: String, Codable, Equatable {
    /// Amber: using the 5-hour limit fast.
    case usingFast
    /// Red: at this pace the 5-hour limit runs out within the hour.
    case runningOutSoon
}

/// A flagged session, with the numbers its line and notification need (nil when not known this tick: a held flag).
public struct BurnFlag: Equatable {
    public var accountKey: String
    public var sessionKey: String
    public var provider: LimitProvider
    public var level: BurnLevel
    /// Limit mode: the session's share of the account's rise over the window, in points.
    public var points: Double?
    /// The length of the window those numbers cover, in minutes.
    public var minutes: Double?
    /// The session's share of the rise, 0 to 1.
    public var share: Double?
    /// The session's pace in points an hour.
    public var pointsPerHour: Double?
    /// When the account's 5-hour limit runs out at its current pace, and when it resets.
    public var runsOutAt: Date?
    public var resetsAt: Date?
    /// Without rate limits: dollars (Claude) or blended tokens (Codex) an hour.
    public var amountPerHour: Double?
    public var withoutLimits: Bool

    public init(accountKey: String, sessionKey: String, provider: LimitProvider, level: BurnLevel,
                points: Double? = nil, minutes: Double? = nil, share: Double? = nil, pointsPerHour: Double? = nil,
                runsOutAt: Date? = nil, resetsAt: Date? = nil, amountPerHour: Double? = nil,
                withoutLimits: Bool = false) {
        self.accountKey = accountKey
        self.sessionKey = sessionKey
        self.provider = provider
        self.level = level
        self.points = points
        self.minutes = minutes
        self.share = share
        self.pointsPerHour = pointsPerHour
        self.runsOutAt = runsOutAt
        self.resetsAt = resetsAt
        self.amountPerHour = amountPerHour
        self.withoutLimits = withoutLimits
    }
}

public enum BurnEvent: Equatable {
    /// A session turned red; sent once per session and 5-hour window.
    case runningOutSoon(BurnFlag)
}

// MARK: - Kept between ticks (in memory is enough; Codable in case the app wants to save it)

public struct BurnPoint: Codable, Equatable {
    public var at: Date
    public var percent: Double
}

public struct BurnSample: Codable, Equatable {
    public var at: Date
    public var weight: Double
    public var amount: Double
}

public struct BurnHold: Codable, Equatable {
    public var level: BurnLevel
    /// Since when the session's pace has been under the clear line, nil while it is above it.
    public var belowSince: Date?
}

public struct BurnAccountTrack: Codable, Equatable {
    public var percents: [BurnPoint] = []
    public var resetsAt: Date?
    public var samples: [String: [BurnSample]] = [:]
    public var startedAt: [String: Date] = [:]
    public var holds: [String: BurnHold] = [:]
    /// Session -> the window (its reset time) already announced.
    public var notified: [String: Date] = [:]
    public var lastSeen: Date?

    public init() {}
}

public struct BurnBook: Codable, Equatable {
    public var accounts: [String: BurnAccountTrack]

    public init(accounts: [String: BurnAccountTrack] = [:]) {
        self.accounts = accounts
    }
}

// MARK: - Rules

public enum BurnRules {
    public static let window: TimeInterval = 15 * 60
    public static let minSpan: TimeInterval = 5 * 60
    public static let maxAge: TimeInterval = 3 * 60
    public static let minAccountPoints: Double = 2
    public static let fastPointsPerHour: Double = 30
    public static let minShare: Double = 0.4
    public static let soonWithin: TimeInterval = 60 * 60
    public static let clearBelowPointsPerHour: Double = 20
    public static let clearAfter: TimeInterval = 10 * 60
    /// Without rate limits a flag clears under this part of the threshold.
    public static let fallbackClearRatio: Double = 2.0 / 3.0
    /// A 5-hour reset time that moved more than this is a new window (the reset detector's margin).
    public static let resetMargin: TimeInterval = ResetDetector.margin
    /// An account without input for this long is forgotten (its "already announced" marks with it).
    public static let forgetAfter: TimeInterval = 6 * 3_600

    public struct Observation: Equatable {
        public var book: BurnBook
        /// The flagged sessions, by session key.
        public var flags: [String: BurnFlag]
        public var events: [BurnEvent]
        /// Session key -> the end of the 5-hour window already announced, for every account, only windows that have
        /// not ended. Small; the app saves it (the book itself lives in memory), so a relaunch does not announce the
        /// same session and window again.
        public var announced: [String: Date]
    }

    /// One tick for every account in `inputs`.
    /// - announced: what an earlier tick or run announced (`Observation.announced`, as saved by the app).
    public static func observe(book: BurnBook, inputs: [BurnAccountInput], settings: BurnSettings,
                               now: Date, announced: [String: Date] = [:]) -> Observation {
        var out = book
        var flags: [String: BurnFlag] = [:]
        var events: [BurnEvent] = []
        var marks = announced.filter { $0.value > now }
        for input in inputs {
            var track = out.accounts[input.key] ?? BurnAccountTrack()
            // A mark from before a relaunch counts like one this track made itself.
            for reading in input.sessions where track.notified[reading.key] == nil {
                if let end = marks[reading.key] { track.notified[reading.key] = end }
            }
            let result = step(&track, input: input, settings: settings, now: now)
            out.accounts[input.key] = track
            for (session, end) in track.notified { marks[session] = end }
            for flag in result.flags { flags[flag.sessionKey] = flag }
            events += result.events
        }
        out.accounts = out.accounts.filter { _, track in
            guard let seen = track.lastSeen else { return false }
            return now.timeIntervalSince(seen) <= forgetAfter
        }
        return Observation(book: out, flags: flags, events: events, announced: marks.filter { $0.value > now })
    }

    /// One account, one tick.
    static func step(_ t: inout BurnAccountTrack, input: BurnAccountInput, settings: BurnSettings,
                     now: Date) -> (flags: [BurnFlag], events: [BurnEvent]) {
        t.lastSeen = now
        record(&t, input: input, now: now)
        if let five = input.fiveHour {
            return evaluateLimit(&t, input: input, five: five, now: now)
        }
        return (evaluateWithoutLimits(&t, input: input, settings: settings, now: now), [])
    }

    /// Adds this tick's readings and prunes what fell out of the window.
    static func record(_ t: inout BurnAccountTrack, input: BurnAccountInput, now: Date) {
        if let five = input.fiveHour {
            let previousReset = t.resetsAt
            if ResetDetector.resetMoved(from: previousReset, to: five.resetsAt) {
                t.percents = []     // a new 5-hour window: its rise starts again
                t.holds = [:]
            }
            if let new = five.resetsAt { t.resetsAt = new }
            if let last = t.percents.last {
                if input.observedAt > last.at {
                    if five.usedPercent < last.percent - 0.5 {
                        // Fell. A reset nobody announced only when the fall is large or ends near 0; a small fall in
                        // the same window is another session's older numbers with a newer stamp: ignored.
                        if ResetDetector.fallIsRestart(from: last.percent, previousResetsAt: previousReset,
                                                       to: five.usedPercent, currentResetsAt: five.resetsAt) {
                            t.percents = [BurnPoint(at: input.observedAt, percent: five.usedPercent)]
                        }
                    } else {
                        t.percents.append(BurnPoint(at: input.observedAt, percent: five.usedPercent))
                    }
                }
            } else {
                t.percents.append(BurnPoint(at: input.observedAt, percent: five.usedPercent))
            }
        } else {
            t.percents = []
            t.resetsAt = nil
        }
        t.percents = t.percents.filter { now.timeIntervalSince($0.at) <= window }

        let cut = now.addingTimeInterval(-window)
        var live = Set<String>()
        for r in input.sessions where !r.key.isEmpty && r.weight.isFinite && r.amount.isFinite {
            live.insert(r.key)
            var list = t.samples[r.key] ?? []
            if list.last.map({ r.at > $0.at }) ?? true {
                list.append(BurnSample(at: r.at, weight: r.weight, amount: r.amount))
            }
            // Keep the window plus the newest reading before it (the baseline).
            if let index = list.lastIndex(where: { $0.at < cut }), index > 0 { list.removeFirst(index) }
            t.samples[r.key] = list
            if let started = r.startedAt { t.startedAt[r.key] = started }
        }
        t.samples = t.samples.filter { live.contains($0.key) }
        t.startedAt = t.startedAt.filter { live.contains($0.key) }
        t.holds = t.holds.filter { live.contains($0.key) }
        t.notified = t.notified.filter { $0.value > now }
    }

    /// Limit mode (the account has a 5-hour window).
    static func evaluateLimit(_ t: inout BurnAccountTrack, input: BurnAccountInput, five: LimitWindow,
                              now: Date) -> (flags: [BurnFlag], events: [BurnEvent]) {
        var start = now.addingTimeInterval(-window)
        var rate = 0.0
        var rise = 0.0
        var span = 0.0
        var accountReady = false
        var runsOut: Date?
        if t.percents.count >= 2, let first = t.percents.first, let last = t.percents.last {
            start = first.at
            span = last.at.timeIntervalSince(first.at)
            if span >= minSpan && now.timeIntervalSince(last.at) < maxAge {
                rise = max(0, last.percent - first.percent)
                rate = rise / span * 3_600
                accountReady = rise >= minAccountPoints
                if rate > 0 {
                    runsOut = last.percent >= 100 ? last.at
                        : last.at.addingTimeInterval((100 - last.percent) / rate * 3_600)
                }
            }
        }
        var added: [String: Double] = [:]
        for (key, list) in t.samples {
            added[key] = increase(list, from: start, startedAt: t.startedAt[key]) { $0.weight }
        }
        let total = added.values.reduce(0, +)

        var flags: [BurnFlag] = []
        var events: [BurnEvent] = []
        for key in t.samples.keys.sorted() {
            let share = total > 0 ? (added[key] ?? 0) / total : 0
            let pace = rate * share
            var strict: BurnLevel?
            if accountReady && pace >= fastPointsPerHour && share >= minShare,
               let out = runsOut, let resets = five.resetsAt, out < resets {
                strict = out.timeIntervalSince(now) <= soonWithin ? .runningOutSoon : .usingFast
            }
            guard let level = hold(&t, key: key, strict: strict, quiet: pace < clearBelowPointsPerHour, now: now) else {
                continue
            }
            let known = accountReady && total > 0
            let flag = BurnFlag(accountKey: input.key, sessionKey: key, provider: input.provider, level: level,
                                points: known ? rise * share : nil, minutes: known ? span / 60 : nil,
                                share: known ? share : nil, pointsPerHour: known ? pace : nil,
                                runsOutAt: runsOut, resetsAt: five.resetsAt)
            flags.append(flag)
            if level == .runningOutSoon {
                let windowEnd = five.resetsAt ?? now.addingTimeInterval(5 * 3_600)
                let already = t.notified[key].map { abs($0.timeIntervalSince(windowEnd)) <= resetMargin } ?? false
                if !already {
                    t.notified[key] = windowEnd
                    events.append(.runningOutSoon(flag))
                }
            }
        }
        return (flags, events)
    }

    /// Without rate limits: dollars or tokens an hour per session.
    static func evaluateWithoutLimits(_ t: inout BurnAccountTrack, input: BurnAccountInput, settings: BurnSettings,
                                      now: Date) -> [BurnFlag] {
        let threshold = input.provider == .claude ? settings.dollarsPerHour : settings.tokensPerHour
        guard threshold > 0 else { return [] }
        var flags: [BurnFlag] = []
        for key in t.samples.keys.sorted() {
            let list = t.samples[key] ?? []
            var perHour: Double?
            var minutes: Double?
            if let first = list.first, let last = list.last, now.timeIntervalSince(last.at) < maxAge {
                let span = last.at.timeIntervalSince(first.at)
                if span >= minSpan {
                    let added = increase(list, from: first.at, startedAt: nil) { $0.amount }
                    perHour = added / span * 3_600
                    minutes = span / 60
                }
            }
            let rate = perHour ?? 0
            let strict: BurnLevel? = rate >= threshold ? .usingFast : nil
            guard let level = hold(&t, key: key, strict: strict, quiet: rate < threshold * fallbackClearRatio,
                                   now: now) else { continue }
            flags.append(BurnFlag(accountKey: input.key, sessionKey: key, provider: input.provider, level: level,
                                  minutes: minutes, amountPerHour: perHour, withoutLimits: true))
        }
        return flags
    }

    /// The hysteresis: a strict verdict sets the flag; without one the flag stays at its level until `quiet` has
    /// held for `clearAfter`. Returns the level to show, nil for none.
    static func hold(_ t: inout BurnAccountTrack, key: String, strict: BurnLevel?, quiet: Bool, now: Date) -> BurnLevel? {
        if let level = strict {
            t.holds[key] = BurnHold(level: level, belowSince: nil)
            return level
        }
        guard var h = t.holds[key] else { return nil }
        if quiet {
            let since = h.belowSince ?? now
            if now.timeIntervalSince(since) >= clearAfter {
                t.holds[key] = nil
                return nil
            }
            h.belowSince = since
        } else {
            h.belowSince = nil
        }
        t.holds[key] = h
        return h.level
    }

    /// What a session added after `start`: the sum of the rises between its readings (a fall is a counter reset,
    /// not negative use). The baseline is its newest reading at or before `start`; a session that started after
    /// `start` counts from 0; otherwise its first reading after `start` is the baseline.
    static func increase(_ list: [BurnSample], from start: Date, startedAt: Date?,
                         value: (BurnSample) -> Double) -> Double {
        var previous: Double? = list.last(where: { $0.at <= start }).map(value)
        if previous == nil, let started = startedAt, started >= start { previous = 0 }
        var total = 0.0
        for sample in list where sample.at > start {
            let v = value(sample)
            if let p = previous, v > p { total += v - p }
            previous = v
        }
        return total
    }
}
