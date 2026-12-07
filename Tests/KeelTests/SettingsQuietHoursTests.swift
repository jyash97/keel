// SettingsQuietHoursTests.swift
// Settings > Agents > Quiet hours: From and Until step one hour at a time round the clock and never land on each other
// (equal hours would mean "never quiet"). Pure: `SettingsViewModel.nextHour`.
import XCTest
@testable import Keel

final class SettingsQuietHoursTests: XCTestCase {

    func testStepsWrapRoundTheClock() {
        XCTAssertEqual(SettingsViewModel.nextHour(23, 1, avoiding: 8), 0)
        XCTAssertEqual(SettingsViewModel.nextHour(0, -1, avoiding: 8), 23)
        XCTAssertEqual(SettingsViewModel.nextHour(22, 1, avoiding: 8), 23)
    }

    func testStepsSkipTheOtherEnd() {
        XCTAssertEqual(SettingsViewModel.nextHour(7, 1, avoiding: 8), 9)
        XCTAssertEqual(SettingsViewModel.nextHour(9, -1, avoiding: 8), 7)
        XCTAssertEqual(SettingsViewModel.nextHour(23, 1, avoiding: 0), 1)
    }
}
