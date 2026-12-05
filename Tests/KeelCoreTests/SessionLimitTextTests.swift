// SessionLimitTextTests.swift
// The plain words of a pause row ("Claude · Work" over "5-hour at 91%, back at 2:00 pm") and the 12-hour
// times they use. The time zone is fixed so the tests do not depend on the machine.
import XCTest
@testable import KeelCore

final class SessionLimitTextTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    /// Tue 14 Nov 2023, 12:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_699_963_200)

    func testARowTitleLeadsWithTheShortToolName() {
        XCTAssertEqual(SessionLimitText.rowTitle(.claude, label: "Work"), "Claude \u{00B7} Work")
        XCTAssertEqual(SessionLimitText.rowTitle(.claude, label: ""), "Claude")
        XCTAssertEqual(SessionLimitText.rowTitle(.codex, label: ""), "Codex")
    }

    func testTodayReadsBackAtWithAnAmPmTime() {
        let at = Date(timeIntervalSince1970: 1_699_970_400)   // 14:00 UTC the same day
        XCTAssertEqual(SessionLimitText.windowDetail(kind: .fiveHour, usedPercent: 91, resetsAt: at, now: now, timeZone: utc),
                       "5-hour at 91%, back at 2:00 pm")
    }

    func testAnotherDayNamesTheDay() {
        let at = Date(timeIntervalSince1970: 1_700_038_800)   // Wed 15 Nov, 09:00 UTC
        XCTAssertEqual(SessionLimitText.windowDetail(kind: .weekly, usedPercent: 93, resetsAt: at, now: now, timeZone: utc),
                       "Weekly at 93%, back Wed 9:00 am")
    }

    func testBackIsTheResetLineOfAPausedMeter() {
        let today = Date(timeIntervalSince1970: 1_699_970_400)   // 14:00 UTC the same day
        let later = Date(timeIntervalSince1970: 1_700_038_800)   // Wed 15 Nov, 09:00 UTC
        XCTAssertEqual(SessionLimitText.back(today, now: now, timeZone: utc), "back at 2:00 pm")
        XCTAssertEqual(SessionLimitText.back(later, now: now, timeZone: utc), "back Wed 9:00 am")
    }

    func testTokenAmountsReadLikeTheBurnLine() {
        XCTAssertEqual(SessionLimitText.tokens(2_100_000), "2.1M")
        XCTAssertEqual(SessionLimitText.tokens(2_000_000), "2M")
        XCTAssertEqual(SessionLimitText.tokens(850_400), "850K")
        XCTAssertEqual(SessionLimitText.tokens(999_600), "1M", "never \"1000K\"")
        XCTAssertEqual(SessionLimitText.tokens(640), "640")
        XCTAssertEqual(SessionLimitText.tokens(-5), "0")
        XCTAssertEqual(SessionLimitText.tokens(.nan), "0")
    }

    func testNoResetTimeLeavesTheBackPartOut() {
        XCTAssertEqual(SessionLimitText.windowDetail(kind: .fiveHour, usedPercent: 91, resetsAt: nil, now: now, timeZone: utc),
                       "5-hour at 91%")
    }

    func testOldNumbersSayAsOf() {
        let seen = now.addingTimeInterval(-2 * 3600)   // 10:00 UTC
        let text = SessionLimitText.windowDetail(kind: .fiveHour, usedPercent: 91, resetsAt: nil, now: now,
                                                 asOf: seen, timeZone: utc)
        XCTAssertEqual(text, "5-hour at 91%, as of 10:00 am")
    }

    func testBudgetLinesAreUnchanged() {
        XCTAssertEqual(SessionLimitText.budgetDetail(provider: .claude, amount: 5.2, budget: 5), "$5.20 of $5 budget")
    }

    // MARK: - Kept formatters

    func testAKeptFormatterIsReusedAndFollowsItsTimeZoneAndAmPm() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)   // Tue 14 Nov 2023, 22:13:20 UTC
        let tokyo = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let lower = FixedDateFormatters.formatter(pattern: "EEE h:mm a", timeZone: utc, lowercaseAmPm: true)
        XCTAssertTrue(lower === FixedDateFormatters.formatter(pattern: "EEE h:mm a", timeZone: utc, lowercaseAmPm: true),
                      "the same pattern and time zone reuse one formatter")
        XCTAssertEqual(lower.string(from: date), "Tue 10:13 pm")
        XCTAssertEqual(FixedDateFormatters.formatter(pattern: "EEE h:mm a", timeZone: utc).string(from: date),
                       "Tue 10:13 PM")
        XCTAssertEqual(FixedDateFormatters.formatter(pattern: "EEE h:mm a", timeZone: tokyo, lowercaseAmPm: true)
                        .string(from: date), "Wed 7:13 am", "another time zone gets its own formatter")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        XCTAssertEqual(FixedDateFormatters.formatter(pattern: "d MMM", timeZone: tokyo, calendar: calendar)
                        .string(from: date), "15 Nov")
        XCTAssertLessThanOrEqual(FixedDateFormatters.count, FixedDateFormatters.maxEntries)
    }

    func testPauseTimesAreTheSameOnEveryCall() {
        let later = now.addingTimeInterval(2 * 3600)
        let first = SessionLimitText.back(later, now: now, timeZone: utc)
        XCTAssertEqual(SessionLimitText.back(later, now: now, timeZone: utc), first)
        XCTAssertEqual(first, "back at 2:00 pm")
    }
}
