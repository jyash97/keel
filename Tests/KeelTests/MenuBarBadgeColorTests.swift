// MenuBarBadgeColorTests.swift
// Which menu bar badges take their account's colour (`MenuBarUsage.badgeColorIndex`): only a Claude badge with an
// account colour, only while two or more Claude badges are shown, only with the Settings switch on. Also the palette
// lookup (`MenuBarIcon.accountColor`) and the setting's default in config.json. Pure: no drawing.
import XCTest
import AppKit
import KeelCore
@testable import Keel

final class MenuBarBadgeColorTests: XCTestCase {

    func testTwoClaudeBadgesTakeTheirAccountColours() {
        XCTAssertEqual(MenuBarUsage.badgeColorIndex(style: .filled, colorIndex: 0, claudeBadgesShown: 2, enabled: true), 0)
        XCTAssertEqual(MenuBarUsage.badgeColorIndex(style: .filled, colorIndex: 2, claudeBadgesShown: 2, enabled: true), 2)
    }

    func testOneClaudeAccountStaysInk() {
        // One Claude badge (alone, or next to Codex): nothing to tell apart, so the menu bar looks as before.
        XCTAssertNil(MenuBarUsage.badgeColorIndex(style: .filled, colorIndex: 1, claudeBadgesShown: 1, enabled: true))
        XCTAssertNil(MenuBarUsage.badgeColorIndex(style: .filled, colorIndex: 1, claudeBadgesShown: 0, enabled: true))
    }

    func testCodexStaysInk() {
        XCTAssertNil(MenuBarUsage.badgeColorIndex(style: .outlined, colorIndex: 1, claudeBadgesShown: 2, enabled: true))
        XCTAssertNil(MenuBarUsage.badgeColorIndex(style: .outlined, colorIndex: nil, claudeBadgesShown: 2, enabled: true))
    }

    func testAClaudeBadgeWithoutAnAccountColourStaysInk() {
        XCTAssertNil(MenuBarUsage.badgeColorIndex(style: .filled, colorIndex: nil, claudeBadgesShown: 2, enabled: true))
    }

    func testTheSettingOffKeepsEveryBadgeInk() {
        XCTAssertNil(MenuBarUsage.badgeColorIndex(style: .filled, colorIndex: 0, claudeBadgesShown: 2, enabled: false))
    }

    func testTheColourDoesNotChangeTheTone() {
        // The number's amber and red come from the percent alone; the badge colour is a separate field.
        let usage = MenuBarUsage(badge: AgentBadge(letter: "W", style: .filled), percent: 92, tone: .crit, colorIndex: 0)
        XCTAssertEqual(usage.tone, .crit)
        XCTAssertNil(MenuBarUsage(badge: AgentBadge(letter: "W", style: .filled), percent: 10, tone: .neutral).colorIndex)
    }

    func testThePaletteHasThreeColoursForEachAppearance() {
        // Blue, purple, pink: the same three as Tk.profile (Settings > Accounts).
        XCTAssertEqual(MenuBarIcon.accountHexDark, [0x5B9DFF, 0xB48CFF, 0xFF7EB6])
        XCTAssertEqual(MenuBarIcon.accountHexLight, [0x2563D0, 0x7A4FD6, 0xB8336F])
        for index in 0..<3 {
            XCTAssertNotNil(MenuBarIcon.accountColor(index, isDark: true))
            XCTAssertNotNil(MenuBarIcon.accountColor(index, isDark: false))
        }
    }

    func testAnIndexOutsideThePaletteHasNoColour() {
        XCTAssertNil(MenuBarIcon.accountColor(3, isDark: true))
        XCTAssertNil(MenuBarIcon.accountColor(-1, isDark: false))
    }

    func testTheLightBlueIsTheTokenValue() throws {
        let blue = try XCTUnwrap(MenuBarIcon.accountColor(0, isDark: false))
        XCTAssertEqual(blue.redComponent, CGFloat(0x25) / 255, accuracy: 0.001)
        XCTAssertEqual(blue.greenComponent, CGFloat(0x63) / 255, accuracy: 0.001)
        XCTAssertEqual(blue.blueComponent, CGFloat(0xD0) / 255, accuracy: 0.001)
    }

    // MARK: - The setting in config.json

    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testTheSettingIsOnByDefaultAndForOlderFiles() throws {
        XCTAssertTrue(Config().colorAccountBadges)
        XCTAssertTrue(try decode("{}").colorAccountBadges)
    }

    func testAWrongTypedValueFallsBackOnItsOwn() throws {
        let config = try decode(#"{"colorAccountBadges": "no", "staleDays": 9}"#)
        XCTAssertTrue(config.colorAccountBadges)
        XCTAssertEqual(config.staleDays, 9)
    }

    func testOffSurvivesARoundTrip() throws {
        let off = Config(colorAccountBadges: false)
        let back = try decode(String(decoding: try JSONEncoder().encode(off), as: UTF8.self))
        XCTAssertFalse(back.colorAccountBadges)
        XCTAssertEqual(back, off)
    }
}
