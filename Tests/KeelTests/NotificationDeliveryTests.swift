// NotificationDeliveryTests.swift
// Tests for the pure parts of notification delivery (App/Notifier.swift and Store/Presentation.swift): the fresh
// identifier per event and the id Keel reads back from it, which delivered banners an event takes away, how
// strongly each kind of notification may interrupt, and the words of the status row and the test in
// Settings > Alerts and prompts. No notification centre is touched.
import XCTest
import UserNotifications
@testable import Keel

final class NotificationIdsTests: XCTestCase {

    func testFreshIdentifierReadsBackAsTheId() {
        let identifier = NotificationIds.fresh("needs:123:456", serial: 1_700_000_000_000)
        XCTAssertEqual(identifier, "needs:123:456#e1700000000000")
        XCTAssertEqual(NotificationIds.base(of: identifier), "needs:123:456")
    }

    func testTwoEventsOfOneSessionGetDifferentIdentifiers() {
        let first = NotificationIds.fresh("needs:1:2", serial: 10)
        let second = NotificationIds.fresh("needs:1:2", serial: 11)
        XCTAssertNotEqual(first, second, "macOS must see a new identifier, or it may swap the banner in silently")
        XCTAssertEqual(NotificationIds.base(of: first), NotificationIds.base(of: second))
    }

    func testIdsWithoutTheSuffixAreLeftAlone() {
        // Banners from a build before fresh identifiers, and every id as Keel makes it.
        for id in ["needs:1:2", "pressure-critical", "idle", "ask:abc-123", "update:1.2.3", "limitpause:claude:/x"] {
            XCTAssertEqual(NotificationIds.base(of: id), id)
        }
    }

    func testOnlyATrailingDigitSerialIsStripped() {
        // A folder name may hold "#e"; only "#e" followed by digits to the end is Keel's suffix.
        let folderId = "limitreset:claude:/Users/me/#e1:123"
        XCTAssertEqual(NotificationIds.base(of: folderId), folderId)
        XCTAssertEqual(NotificationIds.base(of: NotificationIds.fresh(folderId, serial: 9)), folderId)
        XCTAssertEqual(NotificationIds.base(of: "x#e"), "x#e", "no digits: not a suffix")
        XCTAssertEqual(NotificationIds.base(of: "x#e12a"), "x#e12a")
    }

    func testKindNeverCarriesThePidFolderOrRequestId() {
        XCTAssertEqual(NotificationIds.kind(of: "needs:123:456#e9"), "needs")
        XCTAssertEqual(NotificationIds.kind(of: "limitreset:claude:/Users/me/work:170"), "limitreset")
        XCTAssertEqual(NotificationIds.kind(of: "ask:0f3a"), "ask")
        XCTAssertEqual(NotificationIds.kind(of: "pressure-critical#e3"), "pressure-critical")
    }

    func testStaleKeepsTheLatestAndOtherIds() {
        let delivered = ["needs:1:2", "needs:1:2#e5", "needs:1:2#e7", "needs:1:23#e6", "finished:1:2#e4"]
        XCTAssertEqual(NotificationIds.stale(of: "needs:1:2", in: delivered, keeping: "needs:1:2#e7"),
                       ["needs:1:2", "needs:1:2#e5"])
    }

    func testStaleWithNothingToKeepTakesEveryBannerOfTheId() {
        // remove(id:): a permission request answered elsewhere leaves nothing behind.
        let delivered = ["ask:a#e1", "ask:a#e2", "ask:ab#e3"]
        XCTAssertEqual(NotificationIds.stale(of: "ask:a", in: delivered, keeping: nil), ["ask:a#e1", "ask:a#e2"])
    }
}

final class NotificationUrgencyTests: XCTestCase {

    func testRightAwayIsTimeSensitiveWithSound() {
        // Decision 5 (2026-12-07): only what needs the person now. A pause at a limit and sleep left off joined;
        // a stuck subagent and a fast session moved to Later.
        for id in ["needs:12:345", "needs:12:345#e99", "ask:0f3a", "test:17", "pressure-critical",
                   "pressure-critical#e4", "limitpause:a", "limitpause:claude:/x#e2", "lid-leftover"] {
            XCTAssertEqual(NotificationUrgency.forId(id), .timeSensitive, id)
            XCTAssertTrue(NotificationUrgency.forId(id).playsSound, id)
        }
    }

    func testLaterIsSilent() {
        for id in ["finished:12:345", "pressure-warning", "idle", "leak:12", "limitreset:claude:/x:1",
                   "update:1.2.3", "awake-paused", "awake-slept", "lid-check", "lid-offer", "account-switch",
                   "memory-pause", "credits:claude:/Users/me/.claude:1700000000", "stuck:12:345:ab12",
                   "stuck:12:345:ab12#e3", "burn:12:345", "burn:12:345#e2", "later-summary"] {
            XCTAssertEqual(NotificationUrgency.forId(id), .active, id)
            XCTAssertFalse(NotificationUrgency.forId(id).playsSound, id)
        }
    }

    func testTheLevelsMacOSSees() {
        XCTAssertEqual(NotificationUrgency.timeSensitive.interruptionLevel, UNNotificationInterruptionLevel.timeSensitive)
        XCTAssertEqual(NotificationUrgency.active.interruptionLevel, UNNotificationInterruptionLevel.active)
        XCTAssertGreaterThan(NotificationUrgency.timeSensitive.relevanceScore, NotificationUrgency.active.relevanceScore)
        XCTAssertTrue(NotificationUrgency.timeSensitive.playsSound)
        XCTAssertFalse(NotificationUrgency.active.playsSound)
    }
}

final class NotificationStatusTests: XCTestCase {

    func testStatusFromMacOSSettings() {
        XCTAssertEqual(Notifier.status(authorization: .notDetermined, alertStyle: UNAlertStyle.none), .notAsked)
        XCTAssertEqual(Notifier.status(authorization: .denied, alertStyle: .banner), .off)
        XCTAssertEqual(Notifier.status(authorization: .authorized, alertStyle: .banner), .on)
        XCTAssertEqual(Notifier.status(authorization: .authorized, alertStyle: .alert), .on)
        XCTAssertEqual(Notifier.status(authorization: .authorized, alertStyle: UNAlertStyle.none), .bannersOff)
        XCTAssertEqual(Notifier.status(authorization: .provisional, alertStyle: .banner), .bannersOff)
    }

    func testStatusRowWords() {
        XCTAssertEqual(NotificationStatus.on.title, "Notifications are on")
        XCTAssertNil(NotificationStatus.on.caption)
        XCTAssertNil(NotificationStatus.on.action)

        XCTAssertEqual(NotificationStatus.off.title, "Notifications are off for Keel")
        XCTAssertEqual(NotificationStatus.off.action, .openSystemSettings)
        XCTAssertEqual(NotificationStatus.off.action?.title, "Open System Settings")

        XCTAssertEqual(NotificationStatus.bannersOff.action, .openSystemSettings)
        XCTAssertNotNil(NotificationStatus.bannersOff.caption)

        XCTAssertEqual(NotificationStatus.notAsked.title, "Notifications: not asked yet")
        XCTAssertEqual(NotificationStatus.notAsked.action, .allow)
        XCTAssertEqual(NotificationStatus.notAsked.action?.title, "Allow")

        XCTAssertNil(NotificationStatus.unavailable.action, "nothing to do from a bare executable")
        XCTAssertNotNil(NotificationStatus.unavailable.caption)
    }

    func testTestResultLines() {
        XCTAssertEqual(NotificationTestResult.sent.line,
                       "Sent. If you didn't see it, check Focus or Notification settings.")
        XCTAssertTrue(NotificationTestResult.off.line.contains("off for Keel"))
        XCTAssertTrue(NotificationTestResult.unavailable.line.contains("Keel.app"))
        XCTAssertEqual(NotificationTestResult.failed("Notifications are not allowed for this application").line,
                       "Not sent. macOS said: Notifications are not allowed for this application")
    }
}
