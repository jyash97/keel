// MenuBarAccessibilityTests.swift
// What VoiceOver says for the menu bar item (`MenuBarIcon.accessibilitySummary`): the tooltip lines, then the memory
// state in words, said once. The icon itself is a picture of numbers and a colour, so this is all a VoiceOver user
// hears. Pure: built from a `MenuBarState`, no status item and no drawing.
import XCTest
import KeelCore
@testable import Keel

final class MenuBarAccessibilityTests: XCTestCase {
    private let dot = " \u{00B7} "

    func testTheMemoryWordsFollowTheTooltipLines() {
        var state = MenuBarState()
        state.tooltip = "Account: Work\nClaude Code \u{00B7} Work: 5 h 41%, week 20%"
        XCTAssertEqual(MenuBarIcon.accessibilitySummary(for: state),
                       "Account: Work" + dot + "Claude Code \u{00B7} Work: 5 h 41%, week 20%" + dot + "Memory is fine")
    }

    func testEachPressureHasItsOwnWords() {
        var state = MenuBarState()
        state.pressure = .warning
        XCTAssertEqual(MenuBarIcon.accessibilitySummary(for: state), "Memory is getting tight")
        state.pressure = .critical
        XCTAssertEqual(MenuBarIcon.accessibilitySummary(for: state), "Memory is very tight")
    }

    func testTheTooltipsOwnMemoryLineIsNotSaidTwice() {
        // `updateMenuBar` puts the panel header's words first while memory is tight (or in Memory mode).
        var state = MenuBarState()
        state.pressure = .warning
        state.tooltip = "Memory is getting tight \u{00B7} 12.1 of 16 GB used\nClaude Code: 5 h 41%, week 20%"
        XCTAssertEqual(MenuBarIcon.accessibilitySummary(for: state),
                       "Memory is getting tight \u{00B7} 12.1 of 16 GB used" + dot + "Claude Code: 5 h 41%, week 20%")
    }

    func testEmptyLinesAreLeftOut() {
        var state = MenuBarState()
        state.tooltip = "\nKeel: no AI limits yet\n"
        XCTAssertEqual(MenuBarIcon.accessibilitySummary(for: state), "Keel: no AI limits yet" + dot + "Memory is fine")
    }
}
