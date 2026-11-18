// UsageHistoryRules.swift
// Layer: KeelCore / Usage / rules (pure: no clock, no files; the caller passes `now` and the calendar).
// Turns the weekly and 5-hour used percent Keel reads every tick into a daily history, and says how the
// week is going.
//
//   record   adds one tick: per account (one login counts once), per local calendar day, the points of
//            the weekly limit used (the sum of the positive changes of the weekly percent inside one
//            window), the first and last weekly percent, and how often the 5-hour percent crossed 90.
//   pace     for the current weekly window: used percent, days left, the even pace for the rest of it,
//            and when it would run out at the recent daily rate.
//
// Honest limits, on purpose:
//   - What Keel does not see, it does not count: a day Keel was closed has no bar; the first reading
//     of an account has nothing to compare with, so it counts 0; usage between two readings that
//     straddle midnight lands on the day of the later reading.
//   - Folders that share one login are one account (`sharedFolders`); the caller maps them before `record`.
//   - A weekly window counts as restarted when its reset time moved by more than `ResetDetector.margin`,
//     or the percent fell by `ResetDetector.minimumDrop` (10) points or more, or to under 2%: the new value
//     then counts from 0 (an early reset is handled the same way). A smaller fall with the same reset time is
//     older numbers with a newer stamp (each Claude Code process writes its own last reply's numbers) and the
//     reading is ignored (`ResetDetector.fallIsRestart`).
//   - Numbers that are older than ones already kept, whose window had already ended, or that come from
//     a clock far ahead are ignored (the same guards as ResetTracker).
import Foundation

public enum UsageHistoryRules {
    /// Days kept, today included.
    public static let keepDays = 35
    /// Days the chart shows.
    public static let chartDays = 14
    /// The 5-hour percent that counts as "hit the limit".
    public static let hitThreshold: Double = 90
    /// A fall smaller than this is rounding noise, not a restart.
    public static let noise: Double = 0.5
    /// How many full days the recent daily rate averages.
    public static let rateDays = 3
    /// Under this share used and not running out: "plenty left".
    public static let plentyBelow: Double = 50
    /// The history is written at most this often (and on quit).
    public static let saveInterval: TimeInterval = 60

    // MARK: - Keys

    /// The key of an account: the provider and the folder the numbers were read from ("claude:/Users/me/.claude").
    /// Folders that share one login must be mapped to ONE folder first (`sharedFolders`).
    public static func accountKey(provider: LimitProvider, folder: String) -> String {
        "\(provider.rawValue):\(folder)"
    }

    /// The key of an account with the folders that share one login mapped first (`shared`, from `sharedFolders`).
    /// The one place the app's charts and the Now tab's cards build the key, so the two can never drift apart. Only
    /// Claude folders are ever shared; a Codex home is its own account.
    public static func accountKey(provider: LimitProvider, folder: String, shared: [String: String]) -> String {
        let account = provider == .claude ? (shared[folder] ?? folder) : folder
        return accountKey(provider: provider, folder: account)
    }

    /// For groups of Claude folders that are signed in to one account (the groups
    /// `AccountRules.sharedLoginGroups` finds, as folder paths): each folder to the group's first folder, so
    /// the group counts as one account and its usage is not added twice. Folders in no group are absent.
    public static func sharedFolders(groups: [[String]]) -> [String: String] {
        var map: [String: String] = [:]
        for group in groups {
            guard let first = group.first, group.count >= 2 else { continue }
            for folder in group where map[folder] == nil { map[folder] = first }
        }
        return map
    }

    /// "2026-11-16" for a date, in the calendar's time zone. Sorts the same as the dates do.
    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// The start of the day a key names, or nil for a key that is not one.
    public static func startOfDay(forKey key: String, calendar: Calendar) -> Date? {
        let pieces = key.split(separator: "-")
        guard pieces.count == 3, let year = Int(pieces[0]), let month = Int(pieces[1]),
              let day = Int(pieces[2]) else { return nil }
        let parts = DateComponents(calendar: calendar, year: year, month: month, day: day)
        guard let date = calendar.date(from: parts) else { return nil }
        return calendar.startOfDay(for: date)
    }

    // MARK: - Record

    /// The history after one tick. Several entries with one key count once (the newest numbers win).
    /// Entries without a weekly window are ignored. Days older than `keepDays` are dropped.
    public static func record(history: UsageHistory, sample: UsageSample, now: Date,
                              calendar: Calendar) -> UsageHistory {
        var result = history
        var best: [String: UsageSampleAccount] = [:]
        var order: [String] = []
        for item in sample.accounts {
            if let kept = best[item.key] {
                if item.observedAt > kept.observedAt { best[item.key] = item }
            } else {
                best[item.key] = item
                order.append(item.key)
            }
        }
        for key in order {
            guard let item = best[key],
                  let updated = apply(item, to: result.accounts[key], now: now, calendar: calendar) else { continue }
            result.accounts[key] = updated
        }
        return prune(result, now: now, calendar: calendar)
    }

    /// Drops days older than `keepDays` (today counts as one) and accounts left with no day.
    public static func prune(_ history: UsageHistory, now: Date, calendar: Calendar) -> UsageHistory {
        let today = calendar.startOfDay(for: now)
        let oldest = calendar.date(byAdding: .day, value: -(keepDays - 1), to: today) ?? today
        let cutoff = dayKey(oldest, calendar: calendar)
        var result = history
        for (key, account) in history.accounts {
            var kept = account
            kept.days = account.days.filter { $0.key >= cutoff }
            if kept.days.isEmpty {
                result.accounts[key] = nil
            } else if kept.days.count != account.days.count {
                result.accounts[key] = kept
            }
        }
        return result
    }

    /// One account after one reading, or nil when the reading is ignored.
    private static func apply(_ item: UsageSampleAccount, to existing: AccountUsage?, now: Date,
                              calendar: Calendar) -> AccountUsage? {
        guard let weekly = item.weekly, weekly.usedPercent.isFinite else { return nil }
        // A clock far ahead, or numbers older than anything kept.
        if item.observedAt > now.addingTimeInterval(ResetTracker.futureSlack) { return nil }
        if now.timeIntervalSince(item.observedAt) > Double(keepDays) * 86_400 { return nil }
        // A window that had already ended when the numbers were stamped: a re-rendered status line.
        if let resets = weekly.resetsAt, resets < item.observedAt.addingTimeInterval(-ResetTracker.staleSlack) {
            return nil
        }
        var account = existing ?? AccountUsage(provider: item.provider)
        if let seen = account.lastObservedAt, item.observedAt <= seen { return nil }
        // The window's reset time never moves back: such numbers are older numbers with a fresh stamp.
        if let was = account.lastWeeklyResetsAt, let next = weekly.resetsAt,
           next < was.addingTimeInterval(-ResetDetector.margin) { return nil }

        let percent = min(max(weekly.usedPercent, 0), 100)
        var delta = 0.0
        var restarted = false
        if let previous = account.lastWeekly {
            var timeMoved = false
            if let was = account.lastWeeklyResetsAt, let next = weekly.resetsAt {
                timeMoved = abs(next.timeIntervalSince(was)) > ResetDetector.margin
            }
            if timeMoved {
                restarted = true
                delta = percent
            } else if percent < previous - noise {
                // A fall within the same window is a restart only when it is large or ends near 0; any other fall
                // is older numbers with a newer stamp (another session's last reply): ignore this reading.
                guard ResetDetector.fallIsRestart(from: previous, previousResetsAt: account.lastWeeklyResetsAt,
                                                  to: percent, currentResetsAt: weekly.resetsAt) else { return nil }
                restarted = true
                delta = percent
            } else {
                delta = max(0, percent - previous)
            }
        }

        let day = dayKey(min(item.observedAt, now), calendar: calendar)
        var entry = account.days[day] ?? UsageDay(firstWeekly: percent, lastWeekly: percent, usedPoints: 0)
        entry.lastWeekly = percent
        entry.usedPoints += delta
        entry.sawReading = true
        if restarted { entry.sawWeeklyReset = true }

        // The 5-hour window: a crossing of 90 needs an earlier look below it. A first look has none.
        if let five = item.fiveHour, five.usedPercent.isFinite,
           !(five.resetsAt.map { $0 < item.observedAt.addingTimeInterval(-ResetTracker.staleSlack) } ?? false) {
            let now5 = min(max(five.usedPercent, 0), 100)
            if let before = account.lastFiveHour, before < hitThreshold, now5 >= hitThreshold {
                entry.hit5hAt90 += 1
            }
            account.lastFiveHour = now5
        }

        account.days[day] = entry
        account.lastWeekly = percent
        account.lastWeeklyResetsAt = weekly.resetsAt
        account.lastObservedAt = item.observedAt
        return account
    }

    // MARK: - Reading the history

    /// The last `days` days of one account for the chart, oldest first, today last. A day Keel did not
    /// read has `hasReading == false` and 0 points.
    public static func dailyPoints(history: UsageHistory, accountKey: String, days: Int = UsageHistoryRules.chartDays,
                                   now: Date, calendar: Calendar) -> [UsageDayPoint] {
        let count = max(days, 1)
        let today = calendar.startOfDay(for: now)
        let account = history.accounts[accountKey]
        var result: [UsageDayPoint] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            let start = calendar.date(byAdding: .day, value: -back, to: today) ?? today
            let entry = account?.days[dayKey(start, calendar: calendar)]
            result.append(UsageDayPoint(day: start, points: entry?.usedPoints ?? 0, isToday: back == 0,
                                        hasReading: entry?.sawReading ?? false,
                                        hit5hLimit: (entry?.hit5hAt90 ?? 0) > 0,
                                        isWeeklyResetDay: entry?.sawWeeklyReset ?? false))
        }
        return result
    }

    /// The accounts with at least one reading in the last `days` days, in key order.
    public static func accountKeys(history: UsageHistory, days: Int = UsageHistoryRules.chartDays, now: Date,
                                   calendar: Calendar) -> [String] {
        history.accounts.keys.sorted().filter { key in
            dailyPoints(history: history, accountKey: key, days: days, now: now, calendar: calendar)
                .contains { $0.hasReading }
        }
    }

    /// The start of the oldest day with a reading, or nil when there is none ("Tracking since Tue").
    public static func trackedSince(history: UsageHistory, accountKey: String, calendar: Calendar) -> Date? {
        guard let account = history.accounts[accountKey] else { return nil }
        let keys = account.days.filter { $0.value.sawReading }.keys.sorted()
        guard let first = keys.first else { return nil }
        return startOfDay(forKey: first, calendar: calendar)
    }

    // MARK: - Pace

    /// How the current weekly window is going, or nil when there is no usable window: no reading, no reset
    /// time, or the window already ended (the next reading brings the new one).
    ///
    /// The rate is the average of the last `rateDays` full days (before today, within the last week) that
    /// have a reading. With none, today's points so far are used as a floor: it can say "ahead" (the day
    /// is not over, so the real rate is at least that) but never "on pace" or "plenty".
    public static func pace(history: UsageHistory, accountKey: String, now: Date,
                            calendar: Calendar) -> UsagePace? {
        guard let account = history.accounts[accountKey], let used = account.lastWeekly,
              let resetsAt = account.lastWeeklyResetsAt, resetsAt > now else { return nil }
        let usedPercent = min(max(used, 0), 100)
        let daysLeft = resetsAt.timeIntervalSince(now) / 86_400
        let remaining = max(0, 100 - usedPercent)
        let evenPace: Double? = daysLeft > 0 ? remaining / daysLeft : nil

        let todayKey = dayKey(now, calendar: calendar)
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) ?? now
        let weekKey = dayKey(weekAgo, calendar: calendar)
        let full = account.days
            .filter { $0.key < todayKey && $0.key >= weekKey && $0.value.sawReading }
            .sorted { $0.key > $1.key }
            .prefix(rateDays)
        var rate: Double?
        if !full.isEmpty {
            rate = full.reduce(0.0) { $0 + $1.value.usedPoints } / Double(full.count)
        } else if let today = account.days[todayKey], today.usedPoints > 0 {
            rate = today.usedPoints
        }

        var runsOutAt: Date?
        if usedPercent >= 100 {
            runsOutAt = now
        } else if let rate = rate, rate > 0 {
            let out = now.addingTimeInterval(remaining / rate * 86_400)
            if out < resetsAt { runsOutAt = out }
        }

        let verdict: UsagePaceVerdict
        if let out = runsOutAt {
            verdict = .ahead(runsOutAt: out)
        } else if full.isEmpty {
            verdict = .unknown
        } else if usedPercent < plentyBelow {
            verdict = .plenty
        } else {
            verdict = .onPace
        }
        return UsagePace(usedPercent: usedPercent, resetsAt: resetsAt, daysLeft: daysLeft,
                         evenPacePerDay: evenPace, recentPerDay: rate, verdict: verdict)
    }

    // MARK: - Saving

    /// Whether the history should be written now: only when something changed, and at most once a minute
    /// (a quit always writes, whatever this says).
    public static func shouldSave(dirty: Bool, lastSavedAt: Date?, now: Date) -> Bool {
        guard dirty else { return false }
        guard let last = lastSavedAt else { return true }
        return now.timeIntervalSince(last) >= saveInterval || now < last
    }
}
