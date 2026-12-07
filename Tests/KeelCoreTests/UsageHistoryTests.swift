// UsageHistoryTests.swift
// The daily usage history: points per day from the weekly percent, a window that restarts (on schedule
// or early), one login counted once, the 5-hour crossings, pruning, the pace verdicts, the words and the
// saved file. Fixed UTC calendar: Mon 2026-11-16 is the base day.
import XCTest
@testable import KeelCore

private var utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? .current
    return calendar
}()

/// A moment in November 2026 (UTC): `t(16, 9)` is Mon 16 Nov 09:00.
private func t(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    var parts = DateComponents()
    parts.year = 2026
    parts.month = 11
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return utc.date(from: parts) ?? Date(timeIntervalSince1970: 0)
}

private let key = "claude:/Users/me/.claude"

private func weekly(_ percent: Double, resets: Date?) -> LimitWindow {
    LimitWindow(usedPercent: percent, resetsAt: resets)
}

private func reading(_ percent: Double, resets: Date?, at: Date, five: LimitWindow? = nil,
                     account: String = key) -> UsageSample {
    UsageSample(accounts: [UsageSampleAccount(key: account, provider: .claude, fiveHour: five,
                                              weekly: weekly(percent, resets: resets), observedAt: at)])
}

private func replay(_ readings: [(sample: UsageSample, now: Date)]) -> UsageHistory {
    var history = UsageHistory()
    for item in readings {
        history = UsageHistoryRules.record(history: history, sample: item.sample, now: item.now, calendar: utc)
    }
    return history
}

private func dayOf(_ history: UsageHistory, _ day: Int, account: String = key) -> UsageDay? {
    history.accounts[account]?.days[String(format: "2026-11-%02d", day)]
}

/// A history built by hand for the pace tests.
private func built(weekly used: Double, resets: Date?, days: [String: UsageDay]) -> UsageHistory {
    var account = AccountUsage(provider: .claude)
    account.lastWeekly = used
    account.lastWeeklyResetsAt = resets
    account.lastObservedAt = t(17, 12)
    account.days = days
    return UsageHistory(accounts: [key: account])
}

private func day(_ used: Double) -> UsageDay {
    UsageDay(firstWeekly: 0, lastWeekly: used, usedPoints: used)
}

final class UsageHistoryRecordTests: XCTestCase {
    private let friReset = t(20, 9)

    func testFirstReadingCountsZeroThenPositiveChangesAdd() {
        let history = replay([
            (reading(10, resets: friReset, at: t(16, 9)), t(16, 9)),
            (reading(14, resets: friReset, at: t(16, 11)), t(16, 11)),
            (reading(20, resets: friReset, at: t(16, 15)), t(16, 15)),
        ])
        let monday = dayOf(history, 16)
        XCTAssertEqual(monday?.firstWeekly, 10)
        XCTAssertEqual(monday?.lastWeekly, 20)
        XCTAssertEqual(monday?.usedPoints ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(monday?.sawReading, true)
        XCTAssertEqual(monday?.hit5hAt90, 0)
    }

    func testUsageBetweenDaysLandsOnTheDayOfTheLaterReading() {
        let history = replay([
            (reading(20, resets: friReset, at: t(16, 22)), t(16, 22)),
            (reading(31, resets: friReset, at: t(17, 8)), t(17, 8)),
        ])
        XCTAssertEqual(dayOf(history, 16)?.usedPoints ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 17)?.usedPoints ?? -1, 11, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 17)?.firstWeekly, 31)
    }

    func testTheSameNumbersTwiceAndSmallNoiseAddNothing() {
        let history = replay([
            (reading(20, resets: friReset, at: t(16, 9)), t(16, 9)),
            (reading(20, resets: friReset, at: t(16, 9)), t(16, 10)),
            (reading(19.8, resets: friReset, at: t(16, 10)), t(16, 10)),
            (reading(20, resets: friReset, at: t(16, 11)), t(16, 11)),
        ])
        XCTAssertEqual(dayOf(history, 16)?.usedPoints ?? -1, 0.2, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 16)?.sawWeeklyReset, false)
    }

    func testOlderNumbersNeverChangeAnything() {
        let history = replay([
            (reading(40, resets: friReset, at: t(16, 12)), t(16, 13)),
            (reading(10, resets: friReset, at: t(16, 9)), t(16, 13)),
        ])
        XCTAssertEqual(dayOf(history, 16)?.lastWeekly, 40)
        XCTAssertEqual(history.accounts[key]?.lastWeekly, 40)
    }

    func testScheduledResetMidDayCountsTheNewValueFromZero() {
        let nextWeek = t(27, 9)
        let history = replay([
            (reading(70, resets: t(19, 9), at: t(19, 7)), t(19, 7)),
            (reading(80, resets: t(19, 9), at: t(19, 8, 30)), t(19, 8, 30)),
            (reading(5, resets: nextWeek, at: t(19, 9, 30)), t(19, 9, 30)),
            (reading(9, resets: nextWeek, at: t(19, 14)), t(19, 14)),
        ])
        let thursday = dayOf(history, 19)
        // 10 before the reset, 5 after it started from 0, 4 more.
        XCTAssertEqual(thursday?.usedPoints ?? -1, 19, accuracy: 0.001)
        XCTAssertEqual(thursday?.sawWeeklyReset, true)
        XCTAssertEqual(thursday?.firstWeekly, 70)
        XCTAssertEqual(thursday?.lastWeekly, 9)
    }

    func testEarlyResetWithANewResetTimeCountsTheNewValue() {
        // Due Fri 09:00, reset on Tue: usage falls from 60 to 3 and the new window ends a week later.
        let history = replay([
            (reading(60, resets: friReset, at: t(17, 9)), t(17, 9)),
            (reading(3, resets: t(24, 12), at: t(17, 13)), t(17, 13)),
        ])
        XCTAssertEqual(dayOf(history, 17)?.usedPoints ?? -1, 3, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 17)?.sawWeeklyReset, true)
    }

    func testABigFallWithTheSameResetTimeIsARestart() {
        // 40 points under the last reading: the window began again even though the reset time did not move.
        let history = replay([
            (reading(60, resets: friReset, at: t(17, 9)), t(17, 9)),
            (reading(20, resets: friReset, at: t(17, 13)), t(17, 13)),
        ])
        XCTAssertEqual(dayOf(history, 17)?.usedPoints ?? -1, 20, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 17)?.sawWeeklyReset, true)
    }

    func testASmallFallWithTheSameResetTimeIsOlderNumbersAndIgnored() {
        // Two sessions: the one that redrew at 10:00 shows the 59% of its own last reply, after another saw 60%.
        let history = replay([
            (reading(60, resets: friReset, at: t(17, 9)), t(17, 9)),
            (reading(59, resets: friReset, at: t(17, 10)), t(17, 10)),
            (reading(62, resets: friReset, at: t(17, 11)), t(17, 11)),
        ])
        let tuesday = dayOf(history, 17)
        XCTAssertEqual(tuesday?.usedPoints ?? -1, 2, accuracy: 0.001, "60 -> 62; the 59 is no restart and adds nothing")
        XCTAssertEqual(tuesday?.sawWeeklyReset, false)
        XCTAssertEqual(history.accounts[key]?.lastWeekly, 62)

        // The ignored reading changes nothing at all.
        let dipped = replay([
            (reading(60, resets: friReset, at: t(17, 9)), t(17, 9)),
            (reading(52, resets: friReset, at: t(17, 10)), t(17, 10)),
        ])
        XCTAssertEqual(dipped.accounts[key]?.lastWeekly, 60, "8 points is under the 10-point restart line")
        XCTAssertEqual(dipped.accounts[key]?.lastObservedAt, t(17, 9))
    }

    func testAFallToUnderTwoPercentWithTheSameResetTimeIsARestart() {
        let history = replay([
            (reading(8, resets: friReset, at: t(17, 9)), t(17, 9)),
            (reading(1, resets: friReset, at: t(17, 10)), t(17, 10)),
        ])
        XCTAssertEqual(dayOf(history, 17)?.usedPoints ?? -1, 1, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 17)?.sawWeeklyReset, true)
    }

    func testAResetTimeThatMovesBackIsOlderDataAndIgnored() {
        let history = replay([
            (reading(30, resets: t(24, 9), at: t(17, 9)), t(17, 9)),
            (reading(35, resets: t(20, 9), at: t(17, 10)), t(17, 10)),
        ])
        XCTAssertEqual(history.accounts[key]?.lastWeekly, 30)
    }

    func testSmallResetTimeJitterIsNotARestart() {
        let history = replay([
            (reading(30, resets: t(24, 9), at: t(17, 9)), t(17, 9)),
            (reading(34, resets: t(24, 9, 2), at: t(17, 10)), t(17, 10)),
        ])
        XCTAssertEqual(dayOf(history, 17)?.usedPoints ?? -1, 4, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 17)?.sawWeeklyReset, false)
    }

    func testReadingsWithoutAWeeklyWindowAreIgnored() {
        let five = LimitWindow(usedPercent: 50, resetsAt: t(17, 14))
        let sample = UsageSample(accounts: [UsageSampleAccount(key: key, provider: .claude, fiveHour: five,
                                                              weekly: nil, observedAt: t(17, 9))])
        let history = UsageHistoryRules.record(history: UsageHistory(), sample: sample, now: t(17, 9), calendar: utc)
        XCTAssertTrue(history.isEmpty)
    }

    func testAWindowThatHadAlreadyEndedIsIgnored() {
        // Stamped Fri 12:00 but its window ended Fri 09:00: a re-rendered status line.
        let history = replay([(reading(55, resets: t(20, 9), at: t(20, 12)), t(20, 12))])
        XCTAssertTrue(history.isEmpty)
    }

    func testAClockFarAheadIsIgnored() {
        let history = replay([(reading(55, resets: t(24, 9), at: t(17, 20)), t(17, 9))])
        XCTAssertTrue(history.isEmpty)
    }

    func testAPartOfFolderCountsOnceWithItsAccount() {
        // ~/.claude-work counted as part of the account of ~/.claude (Config.linkedFolders): both are one key.
        let accounts = [Account(id: "main", label: "Main", colorIndex: 0, claudeDir: "/a/.claude", codexHome: nil,
                                isDefault: true)]
        let map = ClaudeFolderLinks.targets(linked: ["/a/.claude-work": "main"], accounts: accounts)
        func keyOf(_ folder: String) -> String {
            UsageHistoryRules.accountKey(provider: .claude, folder: folder, shared: map)
        }
        XCTAssertEqual(keyOf("/a/.claude"), keyOf("/a/.claude-work"))
        XCTAssertNotEqual(keyOf("/a/.claude"), keyOf("/b/x"))
        func both(_ percent: Double, _ at: Date) -> UsageSample {
            UsageSample(accounts: [
                UsageSampleAccount(key: keyOf("/a/.claude"), provider: .claude, fiveHour: nil,
                                   weekly: weekly(percent, resets: friReset), observedAt: at),
                UsageSampleAccount(key: keyOf("/a/.claude-work"), provider: .claude, fiveHour: nil,
                                   weekly: weekly(percent, resets: friReset), observedAt: at.addingTimeInterval(-30)),
            ])
        }
        let history = replay([(both(10, t(16, 9)), t(16, 9)), (both(15, t(16, 12)), t(16, 12))])
        XCTAssertEqual(history.accounts.count, 1)
        XCTAssertEqual(dayOf(history, 16, account: "claude:/a/.claude")?.usedPoints ?? -1, 5, accuracy: 0.001)
    }

    func testTwoAccountsWithTheSameEmailKeepTwoHistories() {
        // Personal and Default both say me@x.com in their .claude.json (the guess Settings warns about). The keys come
        // from the accounts' folders and the person's links only, so each keeps its own days and numbers.
        let accounts = [
            Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/a/.claude", codexHome: nil,
                    isDefault: true),
            Account(id: "personal", label: "Personal", colorIndex: 1, claudeDir: "/a/.claude-personal",
                    codexHome: nil, isDefault: false)]
        let same = ClaudeIdentity(emailAddress: "me@x.com")
        XCTAssertEqual(AccountRules.sharedLoginGroups(accounts: accounts,
                                                      identities: ["default": same, "personal": same]).count, 1,
                       "the warning still sees one login")
        let map = ClaudeFolderLinks.targets(linked: [:], accounts: accounts)
        let defaultKey = UsageHistoryRules.accountKey(provider: .claude, folder: "/a/.claude", shared: map)
        let personalKey = UsageHistoryRules.accountKey(provider: .claude, folder: "/a/.claude-personal", shared: map)
        XCTAssertNotEqual(defaultKey, personalKey)
        func sample(_ defaultPercent: Double, _ personalPercent: Double, _ at: Date) -> UsageSample {
            UsageSample(accounts: [
                UsageSampleAccount(key: defaultKey, provider: .claude, fiveHour: nil,
                                   weekly: weekly(defaultPercent, resets: friReset), observedAt: at),
                UsageSampleAccount(key: personalKey, provider: .claude, fiveHour: nil,
                                   weekly: weekly(personalPercent, resets: friReset), observedAt: at),
            ])
        }
        let history = replay([(sample(10, 40, t(16, 9)), t(16, 9)), (sample(15, 41, t(16, 12)), t(16, 12))])
        XCTAssertEqual(history.accounts.count, 2)
        XCTAssertEqual(dayOf(history, 16, account: defaultKey)?.usedPoints ?? -1, 5, accuracy: 0.001)
        XCTAssertEqual(dayOf(history, 16, account: personalKey)?.usedPoints ?? -1, 1, accuracy: 0.001)
    }

    func testCodexAndClaudeKeysDifferEvenForOneFolderName() {
        XCTAssertEqual(UsageHistoryRules.accountKey(provider: .claude, folder: "/a/.claude"), "claude:/a/.claude")
        XCTAssertEqual(UsageHistoryRules.accountKey(provider: .codex, folder: "/a/.codex"), "codex:/a/.codex")
        XCTAssertNotEqual(UsageHistoryRules.accountKey(provider: .claude, folder: "/a"),
                          UsageHistoryRules.accountKey(provider: .codex, folder: "/a"))
    }

    func testThePartOfMapMapsOnlyClaudeFolders() {
        let shared = ["/a/.claude-work": "/a/.claude", "/a/.codex": "/elsewhere"]
        XCTAssertEqual(UsageHistoryRules.accountKey(provider: .claude, folder: "/a/.claude-work", shared: shared),
                       "claude:/a/.claude")
        XCTAssertEqual(UsageHistoryRules.accountKey(provider: .claude, folder: "/b", shared: shared), "claude:/b")
        XCTAssertEqual(UsageHistoryRules.accountKey(provider: .codex, folder: "/a/.codex", shared: shared),
                       "codex:/a/.codex", "a Codex home is never mapped")
    }

    func testFiveHourCrossingsOf90AreCountedOncePerCrossing() {
        func five(_ percent: Double) -> LimitWindow { LimitWindow(usedPercent: percent, resetsAt: t(17, 23)) }
        let history = replay([
            (reading(10, resets: friReset, at: t(17, 8), five: five(95)), t(17, 8)),    // first look: not counted
            (reading(11, resets: friReset, at: t(17, 9), five: five(40)), t(17, 9)),
            (reading(12, resets: friReset, at: t(17, 10), five: five(92)), t(17, 10)),  // crossing 1
            (reading(13, resets: friReset, at: t(17, 11), five: five(97)), t(17, 11)),  // still above
            (reading(14, resets: friReset, at: t(17, 12), five: five(5)), t(17, 12)),
            (reading(15, resets: friReset, at: t(17, 13), five: five(90)), t(17, 13)),  // crossing 2
        ])
        XCTAssertEqual(dayOf(history, 17)?.hit5hAt90, 2)
    }

    func testPruningKeeps35DaysTodayIncluded() {
        var account = AccountUsage(provider: .claude)
        for back in 30...40 {
            let date = utc.date(byAdding: .day, value: -back, to: t(17, 12)) ?? t(17, 12)
            account.days[UsageHistoryRules.dayKey(date, calendar: utc)] = day(5)
        }
        let kept = UsageHistoryRules.prune(UsageHistory(accounts: [key: account]), now: t(17, 12), calendar: utc)
        let keys = (kept.accounts[key]?.days.keys.sorted()) ?? []
        // 30 ... 34 days ago stay (35 days with today), 35 ... 40 go.
        XCTAssertEqual(keys.count, 5)
        let oldest = UsageHistoryRules.dayKey(utc.date(byAdding: .day, value: -34, to: t(17, 12)) ?? t(17, 12), calendar: utc)
        XCTAssertEqual(keys.first, oldest)
    }

    func testAnAccountWithNoDaysLeftIsRemovedAndRecordPrunes() {
        var account = AccountUsage(provider: .claude)
        account.days["2026-09-01"] = day(5)
        var history = UsageHistory(accounts: ["old": account])
        history = UsageHistoryRules.record(history: history, sample: reading(10, resets: t(24, 9), at: t(17, 9)),
                                           now: t(17, 9), calendar: utc)
        XCTAssertNil(history.accounts["old"])
        XCTAssertNotNil(history.accounts[key])
    }

    func testDailyPointsAreFourteenDaysOldestFirstTodayLast() {
        let history = replay([
            (reading(10, resets: friReset, at: t(16, 9)), t(16, 9)),
            (reading(18, resets: friReset, at: t(16, 15), five: LimitWindow(usedPercent: 20, resetsAt: t(16, 20))), t(16, 15)),
        ])
        let points = UsageHistoryRules.dailyPoints(history: history, accountKey: key, now: t(17, 10), calendar: utc)
        XCTAssertEqual(points.count, 14)
        XCTAssertEqual(points.last?.isToday, true)
        XCTAssertEqual(points.last?.hasReading, false)
        XCTAssertEqual(points[12].points, 8, accuracy: 0.001)
        XCTAssertEqual(points[12].hasReading, true)
        XCTAssertEqual(points[0].hasReading, false)
        XCTAssertEqual(UsageHistoryRules.accountKeys(history: history, now: t(17, 10), calendar: utc), [key])
        let later = utc.date(byAdding: .day, value: 20, to: t(17, 10)) ?? t(17, 10)
        XCTAssertEqual(UsageHistoryRules.accountKeys(history: history, now: later, calendar: utc), [])
    }

    func testTrackedSinceIsTheOldestDayWithAReading() {
        let history = replay([
            (reading(10, resets: friReset, at: t(16, 9)), t(16, 9)),
            (reading(18, resets: friReset, at: t(17, 9)), t(17, 9)),
        ])
        XCTAssertEqual(UsageHistoryRules.trackedSince(history: history, accountKey: key, calendar: utc), t(16, 0))
        XCTAssertNil(UsageHistoryRules.trackedSince(history: history, accountKey: "nope", calendar: utc))
    }

    func testSaveThrottle() {
        XCTAssertFalse(UsageHistoryRules.shouldSave(dirty: false, lastSavedAt: nil, now: t(17, 9)))
        XCTAssertTrue(UsageHistoryRules.shouldSave(dirty: true, lastSavedAt: nil, now: t(17, 9)))
        XCTAssertFalse(UsageHistoryRules.shouldSave(dirty: true, lastSavedAt: t(17, 9), now: t(17, 9, 0).addingTimeInterval(59)))
        XCTAssertTrue(UsageHistoryRules.shouldSave(dirty: true, lastSavedAt: t(17, 9), now: t(17, 9, 1)))
        XCTAssertTrue(UsageHistoryRules.shouldSave(dirty: true, lastSavedAt: t(17, 10), now: t(17, 9)))
    }

    func testDayKeysRoundTripAndABadKeyIsNoDay() {
        XCTAssertEqual(UsageHistoryRules.dayKey(t(17, 23, 59), calendar: utc), "2026-11-17")
        XCTAssertEqual(UsageHistoryRules.startOfDay(forKey: "2026-11-17", calendar: utc), t(17, 0))
        for bad in ["", "2026-11", "2026-xx-17", "17/11/2026"] {
            XCTAssertNil(UsageHistoryRules.startOfDay(forKey: bad, calendar: utc), bad)
        }
    }

    func testAFiveHourWindowThatHadEndedIsNotACrossing() {
        let ended = LimitWindow(usedPercent: 95, resetsAt: t(17, 7))
        let history = replay([
            (reading(10, resets: friReset, at: t(17, 8), five: LimitWindow(usedPercent: 40, resetsAt: t(17, 12))), t(17, 8)),
            (reading(11, resets: friReset, at: t(17, 9), five: ended), t(17, 9)),
        ])
        XCTAssertEqual(dayOf(history, 17)?.hit5hAt90, 0, "numbers of a window that already ended are old numbers")
        XCTAssertEqual(history.accounts[key]?.lastFiveHour, 40)
    }
}

final class UsagePaceTests: XCTestCase {
    private let now = t(17, 15)   // Tue 15:00

    func testNoWindowGivesNoPace() {
        XCTAssertNil(UsageHistoryRules.pace(history: UsageHistory(), accountKey: key, now: now, calendar: utc))
        let ended = built(weekly: 80, resets: t(17, 9), days: ["2026-11-16": day(5)])
        XCTAssertNil(UsageHistoryRules.pace(history: ended, accountKey: key, now: now, calendar: utc))
        let noReset = built(weekly: 80, resets: nil, days: ["2026-11-16": day(5)])
        XCTAssertNil(UsageHistoryRules.pace(history: noReset, accountKey: key, now: now, calendar: utc))
    }

    func testUnknownBeforeAFullDayOfData() {
        let history = built(weekly: 12, resets: t(20, 9), days: ["2026-11-17": day(0)])
        let pace = UsageHistoryRules.pace(history: history, accountKey: key, now: now, calendar: utc)
        XCTAssertEqual(pace?.verdict, .unknown)
        XCTAssertEqual(pace?.usedPercent, 12)
        XCTAssertNil(pace?.recentPerDay)
    }

    func testPlentyWhenUnderHalfAndNotRunningOut() {
        let history = built(weekly: 30, resets: t(20, 9), days: ["2026-11-15": day(4), "2026-11-16": day(6), "2026-11-17": day(1)])
        let pace = UsageHistoryRules.pace(history: history, accountKey: key, now: now, calendar: utc)
        XCTAssertEqual(pace?.verdict, .plenty)
        XCTAssertEqual(pace?.recentPerDay ?? -1, 5, accuracy: 0.001)
    }

    func testOnPaceWhenHalfOrMoreButNotRunningOut() {
        let history = built(weekly: 58, resets: t(20, 9), days: ["2026-11-15": day(10), "2026-11-16": day(10)])
        let pace = UsageHistoryRules.pace(history: history, accountKey: key, now: now, calendar: utc)
        XCTAssertEqual(pace?.verdict, .onPace)
        // 42 points left over 2.75 days.
        XCTAssertEqual(pace?.daysLeft ?? -1, 2.75, accuracy: 0.001)
        XCTAssertEqual(pace?.evenPacePerDay ?? -1, 42 / 2.75, accuracy: 0.001)
    }

    func testAheadWhenTheRecentRateRunsOutBeforeTheReset() {
        // 30 points left at 30 a day from Tue 15:00: out Wed 15:00, reset Fri 09:00.
        let history = built(weekly: 70, resets: t(20, 9), days: ["2026-11-14": day(30), "2026-11-15": day(30), "2026-11-16": day(30)])
        let pace = UsageHistoryRules.pace(history: history, accountKey: key, now: now, calendar: utc)
        XCTAssertEqual(pace?.verdict, .ahead(runsOutAt: t(18, 15)))
    }

    func testTheRateAveragesOnlyTheLastThreeFullDaysWithReadings() {
        let history = built(weekly: 40, resets: t(23, 9), days: [
            "2026-11-12": day(90),   // older than the last three full days
            "2026-11-13": day(3), "2026-11-15": day(6), "2026-11-16": day(9),
            "2026-11-17": day(50),   // today: not a full day
        ])
        let pace = UsageHistoryRules.pace(history: history, accountKey: key, now: now, calendar: utc)
        XCTAssertEqual(pace?.recentPerDay ?? -1, 6, accuracy: 0.001)
    }

    func testTodayAloneCanWarnButNeverReassures() {
        let busy = built(weekly: 80, resets: t(20, 9), days: ["2026-11-17": day(40)])
        // 40 points today and 20 left: out in half a day at least.
        XCTAssertEqual(UsageHistoryRules.pace(history: busy, accountKey: key, now: now, calendar: utc)?.verdict,
                       .ahead(runsOutAt: t(18, 3)))
        let calm = built(weekly: 80, resets: t(20, 9), days: ["2026-11-17": day(1)])
        XCTAssertEqual(UsageHistoryRules.pace(history: calm, accountKey: key, now: now, calendar: utc)?.verdict, .unknown)
    }

    func testAnEmptyWeekIsAheadOfNothing() {
        let history = built(weekly: 100, resets: t(20, 9), days: ["2026-11-16": day(50)])
        XCTAssertEqual(UsageHistoryRules.pace(history: history, accountKey: key, now: now, calendar: utc)?.verdict,
                       .ahead(runsOutAt: now))
    }
}

final class UsageHistoryTextTests: XCTestCase {
    private let now = t(17, 15)   // Tue 15:00

    private func headline(weekly used: Double, days: [String: UsageDay], resets: Date? = t(20, 9)) -> String {
        let history = built(weekly: used, resets: resets, days: days)
        return UsageHistoryText.headline(history: history, accountKey: key, now: now, calendar: utc)
    }

    func testOnPace() {
        XCTAssertEqual(headline(weekly: 58, days: ["2026-11-15": day(10), "2026-11-16": day(10)]),
                       "58% of week used \u{00B7} on pace")
    }

    func testPlenty() {
        XCTAssertEqual(headline(weekly: 12, days: ["2026-11-15": day(3), "2026-11-16": day(3)]),
                       "12% of week used \u{00B7} plenty left")
    }

    func testRunOutNamesTheDayAndTheHour() {
        // 29 points left at 14.5 a day from Tue 15:00: Thu 15:00, before the reset on Mon 23 Nov.
        XCTAssertEqual(headline(weekly: 71, days: ["2026-11-15": day(14.5), "2026-11-16": day(14.5)], resets: t(23, 9)),
                       "71% of week used \u{00B7} at this pace you run out Thu around 3 pm")
        // 29 points left at 29 a day from Tue 15:00: Wed 15:00 exactly.
        XCTAssertEqual(headline(weekly: 71, days: ["2026-11-15": day(29), "2026-11-16": day(29)]),
                       "71% of week used \u{00B7} at this pace you run out Wed around 3 pm")
    }

    func testRunOutTodayAndRoundingToTheNearestHour() {
        let phrase = UsageHistoryText.runOutPhrase(t(17, 18, 40), now: now, calendar: utc)
        XCTAssertEqual(phrase, "today around 7 pm")
        XCTAssertEqual(UsageHistoryText.runOutPhrase(t(18, 0, 10), now: now, calendar: utc), "Wed around 12 am")
        XCTAssertEqual(UsageHistoryText.runOutPhrase(t(18, 11, 45), now: now, calendar: utc), "Wed around 12 pm")
    }

    func testNotEnoughData() {
        XCTAssertEqual(headline(weekly: 12, days: ["2026-11-17": day(0)]), "Tracking since today")
        let history = built(weekly: 12, resets: t(20, 9), days: ["2026-11-16": day(0), "2026-11-17": day(0)])
        var older = history
        older.accounts[key]?.days["2026-11-16"] = nil
        older.accounts[key]?.days["2026-11-15"] = UsageDay(firstWeekly: 1, lastWeekly: 1, usedPoints: 0, sawReading: false)
        // Only today has a reading; yesterday has a record without one.
        XCTAssertEqual(UsageHistoryText.headline(history: older, accountKey: key, now: now, calendar: utc),
                       "Tracking since today")
    }

    func testTrackingSinceNamesTheWeekday() {
        let pace = UsageHistoryRules.pace(history: built(weekly: 12, resets: t(20, 9), days: [:]), accountKey: key,
                                          now: now, calendar: utc)
        XCTAssertEqual(UsageHistoryText.headline(pace: pace, trackedSince: t(14, 0), now: now, calendar: utc),
                       "Tracking since Sat")
        XCTAssertEqual(UsageHistoryText.headline(pace: pace, trackedSince: t(16, 0), now: now, calendar: utc),
                       "Tracking since Mon")
    }

    func testNoWindowYetOrWindowEnded() {
        XCTAssertEqual(UsageHistoryText.headline(pace: nil, trackedSince: nil, now: now, calendar: utc),
                       "Daily usage starts today")
        XCTAssertEqual(UsageHistoryText.headline(pace: nil, trackedSince: t(14, 0), now: now, calendar: utc),
                       "Weekly limit reset \u{00B7} waiting for new numbers")
    }

    func testNumbersWithoutAResetTimeSayOnlyTheShareUsed() {
        // No reset time (a Codex log line without one) means no pace, but the window did not reset.
        XCTAssertEqual(headline(weekly: 37, days: ["2026-11-16": day(5)], resets: nil), "37% of week used")
    }

    func testLimitReached() {
        XCTAssertEqual(headline(weekly: 100, days: ["2026-11-16": day(50)]),
                       "Weekly limit reached \u{00B7} resets Fri around 9 am")
    }

    func testChartSummaryAndInitials() {
        let days = [
            UsageDayPoint(day: t(15, 0), points: 18.4, isToday: false, hasReading: true, hit5hLimit: true, isWeeklyResetDay: false),
            UsageDayPoint(day: t(16, 0), points: 0, isToday: false, hasReading: false, hit5hLimit: false, isWeeklyResetDay: false),
            UsageDayPoint(day: t(17, 0), points: 12, isToday: true, hasReading: true, hit5hLimit: false, isWeeklyResetDay: true),
        ]
        XCTAssertEqual(UsageHistoryText.chartSummary(days, calendar: utc),
                       "Last 3 days: Sunday 18 percent, 5-hour limit reached, Monday no reading, today 12 percent, weekly limit reset")
        XCTAssertEqual(UsageHistoryText.weekdayInitial(t(16, 0), calendar: utc), "M")
        XCTAssertEqual(UsageHistoryText.weekdayInitial(t(19, 0), calendar: utc), "T")
        XCTAssertEqual(UsageHistoryText.shortWeekday(t(21, 0), calendar: utc), "Sat")
        XCTAssertEqual(UsageHistoryText.emptyNote, "Daily usage starts today. Keel keeps 14 days on this Mac.")
    }
}

final class UsageHistoryStoreTests: XCTestCase {
    private func makeStore() -> (UsageHistoryStore, Paths, String) {
        let home = NSTemporaryDirectory() + "keel-usage-\(UUID().uuidString)"
        let paths = Paths(home: home)
        return (UsageHistoryStore(paths: paths), paths, home)
    }

    func testRoundTripKeepsEverything() {
        let (store, paths, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        var history = UsageHistory()
        history = UsageHistoryRules.record(history: history, sample: reading(10, resets: t(20, 9), at: t(17, 9),
                                                                              five: LimitWindow(usedPercent: 50, resetsAt: t(17, 14))),
                                           now: t(17, 9), calendar: utc)
        history = UsageHistoryRules.record(history: history, sample: reading(25, resets: t(20, 9), at: t(17, 12)),
                                           now: t(17, 12), calendar: utc)
        store.save(history)
        XCTAssertEqual(store.load(), history)
        let attributes = try? FileManager.default.attributesOfItem(atPath: paths.usageHistoryFile)
        XCTAssertEqual((attributes?[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertTrue(paths.usageHistoryFile.hasSuffix("/Library/Application Support/Keel/usage-history.json"))
    }

    func testMissingOrDamagedFileGivesAnEmptyHistory() {
        let (store, paths, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        XCTAssertTrue(store.load().isEmpty)
        try? paths.ensureSupportDirs()
        try? Data("not json".utf8).write(to: URL(fileURLWithPath: paths.usageHistoryFile))
        XCTAssertTrue(store.load().isEmpty)
    }

    func testABadAccountOrDayIsDroppedAndTheRestKept() {
        let json = """
        {"version":1,"accounts":{
          "good":{"provider":"claude","weekly":40,"resets":1700000000,"seen":1699990000,
                  "days":{"2026-11-16":{"first":1,"last":5,"used":4,"hit":1,"saw":true},
                          "2026-11-17":{"first":"x"},
                          "bad-key":{"first":1,"last":2,"used":1}}},
          "broken":{"provider":"somethingelse"},
          "alsoBroken":5
        }}
        """
        let history = UsageHistoryStore.decode(Data(json.utf8))
        XCTAssertEqual(Set(history.accounts.keys), ["good"])
        XCTAssertEqual(history.accounts["good"]?.days.count, 1)
        XCTAssertEqual(history.accounts["good"]?.days["2026-11-16"]?.usedPoints, 4)
        XCTAssertEqual(history.accounts["good"]?.days["2026-11-16"]?.hit5hAt90, 1)
        XCTAssertEqual(history.accounts["good"]?.lastWeekly, 40)
    }

    func testANewerFormatIsNotReadAndNothingPersonalIsSaved() {
        XCTAssertTrue(UsageHistoryStore.decode(Data(#"{"version":99,"accounts":{"a":{"provider":"claude","days":{}}}}"#.utf8)).isEmpty)
        let history = UsageHistoryRules.record(history: UsageHistory(), sample: reading(10, resets: t(20, 9), at: t(17, 9)),
                                               now: t(17, 9), calendar: utc)
        let text = String(data: UsageHistoryStore.encode(history) ?? Data(), encoding: .utf8) ?? ""
        for word in ["email", "label", "name", "token", "prompt"] { XCTAssertFalse(text.contains(word), word) }
    }
}
