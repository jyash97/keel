// BurnRulesTests.swift
// "Using tokens fast": every branch of BurnRules (amber, red, each condition that keeps a session calm, the hold and
// its release, a new 5-hour window, accounts without rate limits for Claude and Codex) and BurnText. Fixed times,
// UTC calendar.
import XCTest
@testable import KeelCore

final class BurnRulesTests: XCTestCase {
    /// Wed 18 Nov 2026, 14:00 UTC.
    private let t0 = Date(timeIntervalSince1970: 1_795_010_400)
    /// 17:10 UTC: the 5-hour window resets.
    private let resets = Date(timeIntervalSince1970: 1_795_021_800)
    private let key = "claude:/u/.claude"

    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    private func input(_ percent: Double?, observed m: Double, _ sessions: [(String, Double)],
                       provider: LimitProvider = .claude, resetsAt: Date? = nil, readAt: Double? = nil) -> BurnAccountInput {
        BurnAccountInput(key: key, provider: provider,
                         fiveHour: percent.map { LimitWindow(usedPercent: $0, resetsAt: resetsAt ?? resets) },
                         observedAt: at(m),
                         sessions: sessions.map { BurnSessionReading(key: $0.0, weight: $0.1, amount: $0.1, at: at(readAt ?? m)) })
    }

    @discardableResult
    private func run(_ book: inout BurnBook, _ input: BurnAccountInput, now m: Double,
                     settings: BurnSettings = BurnSettings()) -> BurnRules.Observation {
        let o = BurnRules.observe(book: book, inputs: [input], settings: settings, now: at(m))
        book = o.book
        return o
    }

    /// Three readings 5 minutes apart: 40 -> 44 -> 48 % (48 points an hour). api adds 2.0, web 0.4.
    private func amber(_ book: inout BurnBook) -> BurnRules.Observation {
        run(&book, input(40, observed: 0, [("api", 0), ("web", 0)]), now: 0)
        run(&book, input(44, observed: 5, [("api", 1), ("web", 0.2)]), now: 5)
        return run(&book, input(48, observed: 10, [("api", 2), ("web", 0.4)]), now: 10)
    }

    // MARK: - Limit mode

    func testAmberWhenOneSessionDrivesAFastPace() throws {
        var book = BurnBook()
        let o = amber(&book)
        let flag = try XCTUnwrap(o.flags["api"])
        XCTAssertNil(o.flags["web"], "a sixth of the use")
        XCTAssertEqual(flag.level, .usingFast, "runs out in 65 minutes: amber, not red")
        XCTAssertEqual(flag.points ?? 0, 8 * 2 / 2.4, accuracy: 1e-9)
        XCTAssertEqual(flag.minutes, 10)
        XCTAssertEqual(flag.share ?? 0, 2 / 2.4, accuracy: 1e-9)
        XCTAssertEqual(flag.pointsPerHour ?? 0, 40, accuracy: 1e-9)
        XCTAssertEqual(flag.runsOutAt?.timeIntervalSince1970 ?? 0, at(75).timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(flag.resetsAt, resets)
        XCTAssertTrue(o.events.isEmpty, "amber never notifies")
        XCTAssertEqual(BurnText.rowLine(flag, now: at(10), calendar: utc), "Using your 5-hour limit fast \u{00B7} 7% in 10 min")
    }

    func testRedWithinTheHourNotifiesOncePerWindow() throws {
        var book = BurnBook()
        run(&book, input(60, observed: 0, [("api", 0)]), now: 0)
        run(&book, input(66, observed: 5, [("api", 0)]), now: 5)        // other use so far: nothing flagged yet
        let o = run(&book, input(72, observed: 10, [("api", 2)]), now: 10)
        let flag = try XCTUnwrap(o.flags["api"])
        XCTAssertEqual(flag.level, .runningOutSoon)
        XCTAssertEqual(o.events, [.runningOutSoon(flag)])
        XCTAssertEqual(BurnText.rowLine(flag, now: at(10), calendar: utc),
                       "At this pace the 5-hour limit runs out around 2:35 pm")
        XCTAssertEqual(BurnText.notice(flag, sessionLabel: "api", now: at(10), calendar: utc),
                       SpendNotice(title: "api is using your 5-hour limit fast",
                                   body: "12% in the last 10 min, 100% of your use. At this pace it runs out around 2:35 pm; resets 5:10 pm."))
        let again = run(&book, input(73, observed: 11, [("api", 2.2)]), now: 11)
        XCTAssertEqual(again.flags["api"]?.level, .runningOutSoon)
        XCTAssertTrue(again.events.isEmpty, "once per session and window")

        // The next 5-hour window: it may be announced again.
        let next = resets.addingTimeInterval(5 * 3_600)
        run(&book, input(60, observed: 300, [("api", 10)], resetsAt: next), now: 300)
        run(&book, input(66, observed: 305, [("api", 10)], resetsAt: next), now: 305)
        XCTAssertEqual(run(&book, input(72, observed: 310, [("api", 12)], resetsAt: next), now: 310).events.count, 1)
    }

    func testEachConditionKeepsASessionCalm() {
        // Three sessions sharing the use: none has 40%.
        var shared = BurnBook()
        run(&shared, input(40, observed: 0, [("a", 0), ("b", 0), ("c", 0)]), now: 0)
        run(&shared, input(44, observed: 5, [("a", 1), ("b", 1), ("c", 1)]), now: 5)
        XCTAssertTrue(run(&shared, input(48, observed: 10, [("a", 2), ("b", 2), ("c", 2)]), now: 10).flags.isEmpty)

        // The account rose less than 2 points.
        var small = BurnBook()
        run(&small, input(40, observed: 0, [("api", 0)]), now: 0)
        run(&small, input(40.5, observed: 5, [("api", 1)]), now: 5)
        XCTAssertTrue(run(&small, input(41.5, observed: 10, [("api", 2)]), now: 10).flags.isEmpty)

        // Two readings only 4 minutes apart.
        var close = BurnBook()
        run(&close, input(40, observed: 0, [("api", 0)]), now: 0)
        XCTAssertTrue(run(&close, input(60, observed: 4, [("api", 2)]), now: 4).flags.isEmpty)

        // The newest reading is more than 3 minutes old.
        var stale = BurnBook()
        run(&stale, input(40, observed: 0, [("api", 0)]), now: 0)
        run(&stale, input(50, observed: 5, [("api", 0)]), now: 5)
        XCTAssertTrue(run(&stale, input(60, observed: 10, [("api", 2)]), now: 14).flags.isEmpty)

        // At this pace the limit would only run out after the window resets.
        var late = BurnBook()
        let soon = at(60)
        run(&late, input(40, observed: 0, [("api", 0)], resetsAt: soon), now: 0)
        run(&late, input(44, observed: 5, [("api", 1)], resetsAt: soon), now: 5)
        XCTAssertTrue(run(&late, input(48, observed: 10, [("api", 2)], resetsAt: soon), now: 10).flags.isEmpty)

        // No session's weight rose: the rise is other use (claude.ai, another Mac).
        var other = BurnBook()
        run(&other, input(40, observed: 0, [("api", 3)]), now: 0)
        run(&other, input(50, observed: 5, [("api", 3)]), now: 5)
        XCTAssertTrue(run(&other, input(60, observed: 10, [("api", 3)]), now: 10).flags.isEmpty)
    }

    func testTheFlagHoldsUntilTenQuietMinutes() {
        var book = BurnBook()
        XCTAssertNotNil(amber(&book).flags["api"])
        // 27 points an hour, 83% of it api: under 30, over 20: held.
        XCTAssertEqual(run(&book, input(49, observed: 16, [("api", 2.2), ("web", 0.45)]), now: 16).flags["api"]?.level, .usingFast)
        // No new numbers: quiet from here.
        XCTAssertNotNil(run(&book, input(49, observed: 16, [("api", 2.2), ("web", 0.45)], readAt: 20), now: 20).flags["api"])
        XCTAssertNotNil(run(&book, input(49, observed: 16, [("api", 2.2), ("web", 0.45)], readAt: 29), now: 29).flags["api"])
        XCTAssertNil(run(&book, input(49, observed: 16, [("api", 2.2), ("web", 0.45)], readAt: 30), now: 30).flags["api"])
    }

    func testANewWindowOrAnEndedSessionStartsOver() {
        var book = BurnBook()
        XCTAssertNotNil(amber(&book).flags["api"])
        let moved = resets.addingTimeInterval(5 * 3_600)
        XCTAssertTrue(run(&book, input(2, observed: 11, [("api", 2.1), ("web", 0.4)], resetsAt: moved), now: 11).flags.isEmpty)

        var ended = BurnBook()
        XCTAssertNotNil(amber(&ended).flags["api"])
        run(&ended, input(49, observed: 11, [("web", 0.5)]), now: 11)
        XCTAssertNil(ended.accounts[key]?.samples["api"])
        XCTAssertNil(ended.accounts[key]?.holds["api"])
        XCTAssertTrue(BurnRules.observe(book: ended, inputs: [], settings: BurnSettings(), now: at(11 + 7 * 60))
                        .book.accounts.isEmpty, "forgotten after 6 hours")
    }

    func testAStaleDipInTheSameWindowIsIgnoredAndAFallToNearZeroStartsOver() throws {
        var book = BurnBook()
        XCTAssertNotNil(amber(&book).flags["api"])
        // Another session redraws with the 47% of its own last reply: older numbers, not a reset.
        let o = run(&book, input(47, observed: 11, [("api", 2.1), ("web", 0.4)]), now: 11)
        XCTAssertEqual(book.accounts[key]?.percents.map { $0.percent }, [40, 44, 48], "the dip is not kept")
        let flag = try XCTUnwrap(o.flags["api"])
        XCTAssertEqual(flag.level, .usingFast)
        XCTAssertEqual(flag.pointsPerHour ?? 0, 48 * 2.1 / 2.5, accuracy: 1e-9, "still measured, not merely held")

        // Under 2% with the same reset time: the window restarted.
        run(&book, input(1, observed: 12, [("api", 2.2), ("web", 0.4)]), now: 12)
        XCTAssertEqual(book.accounts[key]?.percents.map { $0.percent }, [1])
    }

    func testARedNoticeSentBeforeARelaunchIsNotSentAgain() throws {
        var book = BurnBook()
        run(&book, input(60, observed: 0, [("api", 0)]), now: 0)
        run(&book, input(66, observed: 5, [("api", 0)]), now: 5)
        let first = run(&book, input(72, observed: 10, [("api", 2)]), now: 10)
        XCTAssertEqual(first.events.count, 1)
        XCTAssertEqual(first.announced, ["api": resets], "what the app saves")

        // Relaunch: the book is gone, the saved marks are not.
        var fresh = BurnBook()
        let saved = first.announced
        func again(_ percent: Double, _ m: Double, _ weight: Double) -> BurnRules.Observation {
            let o = BurnRules.observe(book: fresh, inputs: [input(percent, observed: m, [("api", weight)])],
                                      settings: BurnSettings(), now: at(m), announced: saved)
            fresh = o.book
            return o
        }
        _ = again(73, 12, 2.2)
        _ = again(78, 17, 2.4)
        let later = again(84, 22, 3.4)
        XCTAssertEqual(later.flags["api"]?.level, .runningOutSoon)
        XCTAssertTrue(later.events.isEmpty, "announced before the relaunch")
        // Marks whose window ended are dropped.
        XCTAssertTrue(BurnRules.observe(book: BurnBook(), inputs: [], settings: BurnSettings(),
                                        now: resets.addingTimeInterval(60), announced: saved).announced.isEmpty)
    }

    func testIncreaseCountsRisesOnly() {
        let samples = [BurnSample(at: at(0), weight: 5, amount: 5), BurnSample(at: at(5), weight: 6, amount: 6),
                       BurnSample(at: at(7), weight: 1, amount: 1), BurnSample(at: at(9), weight: 2, amount: 2)]
        XCTAssertEqual(BurnRules.increase(samples, from: at(0), startedAt: nil) { $0.weight }, 2, "a reset is no negative use")
        let fresh = [BurnSample(at: at(6), weight: 0.5, amount: 0.5), BurnSample(at: at(9), weight: 1.5, amount: 1.5)]
        XCTAssertEqual(BurnRules.increase(fresh, from: at(0), startedAt: at(4)) { $0.weight }, 1.5, "started inside: from 0")
        XCTAssertEqual(BurnRules.increase(fresh, from: at(0), startedAt: nil) { $0.weight }, 1, "older: its first reading")
    }

    // MARK: - Without rate limits

    func testClaudeWithoutRateLimitsIsDollarsAnHour() throws {
        var book = BurnBook()
        run(&book, input(nil, observed: 0, [("api", 0), ("docs", 0)]), now: 0)
        run(&book, input(nil, observed: 5, [("api", 1), ("docs", 0.5)]), now: 5)
        let o = run(&book, input(nil, observed: 10, [("api", 3), ("docs", 1)]), now: 10)
        let flag = try XCTUnwrap(o.flags["api"])
        XCTAssertNil(o.flags["docs"], "$6 an hour")
        XCTAssertTrue(flag.withoutLimits)
        XCTAssertEqual(flag.level, .usingFast)
        XCTAssertEqual(flag.amountPerHour ?? 0, 18, accuracy: 1e-9)
        XCTAssertTrue(o.events.isEmpty)
        XCTAssertEqual(BurnText.rowLine(flag, now: at(10), calendar: utc), "Spending fast \u{00B7} about $18 an hour")

        // A higher line in Settings.
        var strict = BurnBook()
        let settings = BurnSettings(dollarsPerHour: 20, tokensPerHour: 1_000_000)
        run(&strict, input(nil, observed: 0, [("api", 0)]), now: 0, settings: settings)
        XCTAssertTrue(run(&strict, input(nil, observed: 10, [("api", 3)]), now: 10, settings: settings).flags.isEmpty)

        // The flag holds above two thirds of the line and clears after 10 quiet minutes.
        XCTAssertNotNil(run(&book, input(nil, observed: 14, [("api", 3), ("docs", 1)]), now: 14).flags["api"])
        XCTAssertNotNil(run(&book, input(nil, observed: 25, [("api", 3), ("docs", 1)]), now: 25).flags["api"])
        XCTAssertNil(run(&book, input(nil, observed: 35, [("api", 3), ("docs", 1)]), now: 35).flags["api"])
    }

    func testCodexWithoutRateLimitsIsTokensAnHour() throws {
        var book = BurnBook()
        run(&book, input(nil, observed: 0, [("t", 0)], provider: .codex), now: 0)
        run(&book, input(nil, observed: 5, [("t", 120_000)], provider: .codex), now: 5)
        let o = run(&book, input(nil, observed: 10, [("t", 240_000)], provider: .codex), now: 10)
        let flag = try XCTUnwrap(o.flags["t"])
        XCTAssertEqual(flag.amountPerHour ?? 0, 1_440_000, accuracy: 1e-6)
        XCTAssertEqual(BurnText.rowLine(flag, now: at(10), calendar: utc), "Using tokens fast \u{00B7} about 1.4M an hour")
    }

    // MARK: - Words

    func testWords() {
        let now = at(60)   // 15:00
        let flag = BurnFlag(accountKey: key, sessionKey: "api", provider: .claude, level: .runningOutSoon, points: 18,
                            minutes: 15, share: 0.7, pointsPerHour: 72,
                            runsOutAt: Date(timeIntervalSince1970: 1_795_016_320), resetsAt: resets)
        XCTAssertEqual(BurnText.rowLine(flag, now: now, calendar: utc), "At this pace the 5-hour limit runs out around 3:40 pm")
        var amberFlag = flag
        amberFlag.level = .usingFast
        XCTAssertEqual(BurnText.rowLine(amberFlag, now: now, calendar: utc), "Using your 5-hour limit fast \u{00B7} 18% in 15 min")
        XCTAssertEqual(BurnText.notice(flag, sessionLabel: "api", now: now, calendar: utc),
                       SpendNotice(title: "api is using your 5-hour limit fast",
                                   body: "18% in the last 15 min, 70% of your use. At this pace it runs out around 3:40 pm; resets 5:10 pm."))
        let held = BurnFlag(accountKey: key, sessionKey: "api", provider: .claude, level: .usingFast)
        XCTAssertEqual(BurnText.rowLine(held, now: now, calendar: utc), "Using your 5-hour limit fast")
        XCTAssertEqual(BurnText.tokens(1_440_000), "1.4M")
        XCTAssertEqual(BurnText.tokens(2_000_000), "2M")
        XCTAssertEqual(BurnText.tokens(850_400), "850K")
        XCTAssertEqual(BurnText.tokens(999_800), "1M")
        XCTAssertEqual(BurnText.tokens(900), "900")
    }

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
}
