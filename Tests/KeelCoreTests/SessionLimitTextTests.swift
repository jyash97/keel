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
}
