// SettingsTextTests.swift
// The computed words of Settings (decision 6): the honest line under "An agent needs you" (never "Keel tells you"
// when it can't), the watch line of Usage limits, the held line of quiet hours and the list joiner; and the
// "Something grows fast" switch in config.json.
import XCTest
@testable import KeelCore

final class SettingsTextTests: XCTestCase {

    func testNeedsYouSaysRightAwayOnlyWhenItIsTrue() {
        XCTAssertEqual(SettingsText.needsYouCaption(reach: .banners, unwatched: [], showsNames: false),
                       "Right away, with a sound: a question, a permission prompt, or a session that stops for you.")
        XCTAssertEqual(SettingsText.needsYouCaption(reach: nil, unwatched: [], showsNames: true),
                       "Right away, with a sound: a question, a permission prompt, or a session that stops for you.")
    }

    func testNeedsYouNamesTheGap() {
        XCTAssertTrue(SettingsText.needsYouCaption(reach: .off, unwatched: [], showsNames: false).hasPrefix("Notifications are off"))
        XCTAssertTrue(SettingsText.needsYouCaption(reach: .notAsked, unwatched: ["Work"], showsNames: true).hasPrefix("macOS hasn't been asked"))
        XCTAssertEqual(SettingsText.needsYouCaption(reach: .banners, unwatched: ["Work", "Personal"], showsNames: true),
                       "Keel can't see when Claude Code in Work and Personal needs you: Show limits and status is off there.")
        // One account: no account name.
        XCTAssertEqual(SettingsText.needsYouCaption(reach: .banners, unwatched: ["Acme"], showsNames: false),
                       "Keel can't see when Claude Code needs you: Show limits and status is off.")
        for reach in [NoticeReach.off, .noBanners, .notAsked, .unavailable] {
            XCTAssertFalse(SettingsText.needsYouCaption(reach: reach, unwatched: [], showsNames: false).contains("Right away"))
        }
    }

    func testWatchLine() {
        XCTAssertEqual(SettingsText.watchLine(claudeNames: [], codexOn: false, showsNames: true), "Not watching anything yet")
        XCTAssertEqual(SettingsText.watchLine(claudeNames: ["Work", "Personal"], codexOn: true, showsNames: true),
                       "Watching Work, Personal and Codex")
        XCTAssertEqual(SettingsText.watchLine(claudeNames: ["Acme"], codexOn: true, showsNames: false),
                       "Watching Claude Code and Codex")
        XCTAssertEqual(SettingsText.watchLine(claudeNames: [], codexOn: true, showsNames: false), "Watching Codex")
    }

    func testPauseWordsMatchTheNowTab() {
        XCTAssertEqual(SettingsText.pauseOff, "Don\u{2019}t pause")
        XCTAssertEqual(SettingsText.pauseAt90, "At 90%")
        XCTAssertTrue(SettingsText.pauseCaption(off: false, different: false).hasPrefix("At 90% of the 5-hour or weekly limit"))
        XCTAssertFalse(SettingsText.pauseCaption(off: false, different: false).contains("reach a limit"))
    }

    func testHeldLine() {
        XCTAssertNil(SettingsText.heldLine(count: 0, until: 8))
        XCTAssertEqual(SettingsText.heldLine(count: 1, until: 8), "1 notification waits until 8 am.")
        XCTAssertEqual(SettingsText.heldLine(count: 3, until: nil), "3 notifications wait for the next summary.")
    }

    func testList() {
        XCTAssertEqual(SettingsText.list([]), "")
        XCTAssertEqual(SettingsText.list(["A"]), "A")
        XCTAssertEqual(SettingsText.list(["A", "B"]), "A and B")
        XCTAssertEqual(SettingsText.list(["A", "B", "C"]), "A, B and C")
    }

    // MARK: - "Something grows fast" (Config.notifyLeak, ux-4 F1)

    func testSomethingGrowsFastIsOnUnlessTurnedOffAndDecodesTolerantly() throws {
        XCTAssertTrue(Config().notifyLeak, "on by default, as before the switch existed")
        let old = try JSONDecoder().decode(Config.self, from: Data(#"{"leakThresholdGB":3}"#.utf8))
        XCTAssertTrue(old.notifyLeak, "an older file without the key keeps the notification")
        XCTAssertEqual(old.leakThresholdGB, 3)
        let odd = try JSONDecoder().decode(Config.self, from: Data(#"{"notifyLeak":"no","staleDays":9}"#.utf8))
        XCTAssertTrue(odd.notifyLeak, "a wrong type falls back to on")
        XCTAssertEqual(odd.staleDays, 9, "and never makes the rest of the file unreadable")
        var off = Config()
        off.notifyLeak = false
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(off))
        XCTAssertFalse(back.notifyLeak, "Off is written back")
    }
}
