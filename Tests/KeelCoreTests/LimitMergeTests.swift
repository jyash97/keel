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

    // MARK: - shownClaudeReadings

    private let home = "/Users/me"

    private func reading(_ dir: String, five: Double, resets: Date, at seconds: TimeInterval) -> ProfileLimits {
        ProfileLimits(profileDir: dir, fiveHour: window(five, resets), weekly: nil,
                      asOf: reset.addingTimeInterval(seconds))
    }

    func testASameAsFoldersNewerNumbersAreItsAccountsNumbers() {
        // ~/.claude was last used days ago (its window has long reset); the work goes on in the linked folder.
        let old = reading(home + "/.claude", five: 80, resets: reset.addingTimeInterval(-3 * 86_400), at: -4 * 86_400)
        let fresh = reading(home + "/.claude-max", five: 42, resets: reset.addingTimeInterval(3_600), at: 0)
        let shown = LimitMerge.shownClaudeReadings([old, fresh], linked: [home + "/.claude-max": home + "/.claude"],
                                                   accountDirs: [home + "/.claude"], runningDirs: [])
        XCTAssertEqual(shown.count, 1, "one login, one reading")
        XCTAssertEqual(shown.first?.profileDir, home + "/.claude", "named as the account")
        XCTAssertEqual(shown.first?.fiveHour?.usedPercent, 42)
        XCTAssertEqual(shown.first?.asOf, fresh.asOf)
    }

    func testInOneWindowTheHigherPercentOfTheTwoFoldersCounts() {
        let own = reading(home + "/.claude", five: 30, resets: reset, at: 0)
        let linkedOlder = reading(home + "/.claude-max", five: 55, resets: reset.addingTimeInterval(60), at: -120)
        let shown = LimitMerge.shownClaudeReadings([own, linkedOlder],
                                                   linked: [home + "/.claude-max": home + "/.claude"],
                                                   accountDirs: [home + "/.claude"], runningDirs: [])
        XCTAssertEqual(shown.first?.fiveHour?.usedPercent, 55)
        XCTAssertEqual(shown.first?.profileDir, home + "/.claude")
    }

    func testALinkedFolderStandsInWhileItsAccountHasNoReading() {
        let linkedOnly = reading(home + "/.claude-max", five: 12, resets: reset, at: 0)
        let shown = LimitMerge.shownClaudeReadings([linkedOnly], linked: [home + "/.claude-max": home + "/.claude"],
                                                   accountDirs: [home + "/.claude"], runningDirs: [])
        XCTAssertEqual(shown, [linkedOnly])
    }

    func testAFolderNoAccountUsesShowsOnlyWhileASessionRunsInIt() {
        let mine = reading(home + "/.claude", five: 10, resets: reset, at: 0)
        let removed = reading(home + "/.claude-old/", five: 70, resets: reset, at: -86_400 * 5)
        let accounts = [home + "/.claude"]
        XCTAssertEqual(LimitMerge.shownClaudeReadings([mine, removed], linked: [:], accountDirs: accounts,
                                                      runningDirs: []).map { $0.profileDir },
                       [home + "/.claude"])
        XCTAssertEqual(LimitMerge.shownClaudeReadings([mine, removed], linked: [:], accountDirs: accounts,
                                                      runningDirs: [home + "/.claude-old"]).count, 2)
    }

    func testWithNoAccountYetEveryReadingIsShown() {
        let a = reading(home + "/.claude", five: 10, resets: reset, at: 0)
        let b = reading(home + "/.claude-work", five: 20, resets: reset, at: 0)
        XCTAssertEqual(LimitMerge.shownClaudeReadings([a, b], linked: [:], accountDirs: [], runningDirs: []), [a, b])
    }
}
