// LimitMergeTests.swift
// Tests for LimitMerge: one account seen by several sessions, each with its own last numbers.
// Fixed dates and pure values; nothing here touches files, the clock or the network.
import XCTest
@testable import KeelCore

final class LimitMergeTests: XCTestCase {

    private let reset = Date(timeIntervalSince1970: 1_800_000_000)
    private let margin = ResetDetector.margin

    private func window(_ percent: Double, _ resetsAt: Date?) -> LimitWindow {
        LimitWindow(usedPercent: percent, resetsAt: resetsAt)
    }

    // MARK: - window(base:others:)

    func testNoBaseGivesNoWindowEvenWhenOthersHaveOne() {
        XCTAssertNil(LimitMerge.window(base: nil, others: [window(40, reset)]))
    }

    func testABaseWithoutAResetTimeIsKeptAsItIs() {
        let base = window(12, nil)
        XCTAssertEqual(LimitMerge.window(base: base, others: [window(80, reset)]), base)
    }

    func testABaseAloneIsKept() {
        XCTAssertEqual(LimitMerge.window(base: window(30, reset), others: []), window(30, reset))
    }

    func testOlderNumbersFromAnotherSessionDoNotLowerTheWindow() {
        let newest = window(30, reset)
        let other = window(55, reset.addingTimeInterval(60))
        let merged = LimitMerge.window(base: newest, others: [other])
        XCTAssertEqual(merged?.usedPercent, 55, "usage only goes up inside one window")
        XCTAssertEqual(merged?.resetsAt, reset, "the reset time stays the newest reading's")
    }

    func testAReadingJustOutsideTheMarginIsADifferentWindowAndIsIgnored() {
        let base = window(10, reset)
        let apart = window(90, reset.addingTimeInterval(-margin - 1))
        XCTAssertEqual(LimitMerge.window(base: base, others: [apart]), base)
    }

    func testANewerWindowSeenByAnotherSessionWins() {
        let nextReset = reset.addingTimeInterval(5 * 3_600)
        let merged = LimitMerge.window(base: window(95, reset), others: [window(3, nextReset)])
        XCTAssertEqual(merged, window(3, nextReset))
    }

    func testOthersWithoutAResetTimeOrWithANonFinitePercentAreIgnored() {
        let merged = LimitMerge.window(base: window(20, reset),
                                       others: [window(99, nil), window(.nan, reset), window(.infinity, reset)])
        XCTAssertEqual(merged, window(20, reset))
    }

    // MARK: - sameWindow

    func testSameWindowNeedsBothResetTimes() {
        XCTAssertFalse(LimitMerge.sameWindow(nil, window(1, reset)))
        XCTAssertFalse(LimitMerge.sameWindow(window(1, reset), window(1, nil)))
    }

    func testSameWindowIsTrueWithinTheMarginAndFalseBeyondIt() {
        XCTAssertTrue(LimitMerge.sameWindow(window(1, reset), window(2, reset.addingTimeInterval(margin))))
        XCTAssertFalse(LimitMerge.sameWindow(window(1, reset), window(2, reset.addingTimeInterval(margin + 1))))
    }
}
