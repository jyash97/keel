// AppMoveRulesTests.swift
// "Move Keel to Applications?" (owner's decision 7): when it is offered, copy or plain move, where to, what is in the
// way, and the words. Pure: paths are strings, nothing on disk.
import XCTest
@testable import KeelCore

final class AppMoveRulesTests: XCTestCase {
    private let home = "/Users/ana"

    func testOfferedFromADiskImageATemporaryCopyOrDownloadsOnly() {
        XCTAssertTrue(AppMoveRules.shouldOffer(location: .diskImage, bundlePath: "/Volumes/Keel/Keel.app",
                                               originalPath: nil, home: home))
        XCTAssertTrue(AppMoveRules.shouldOffer(location: .translocated,
                                               bundlePath: "/private/var/folders/x/AppTranslocation/1/d/Keel.app",
                                               originalPath: nil, home: home))
        XCTAssertTrue(AppMoveRules.shouldOffer(location: .elsewhere, bundlePath: home + "/Downloads/Keel.app",
                                               originalPath: home + "/Downloads/Keel.app", home: home))
        // A build folder is never asked at launch; Applications and `swift run` never.
        XCTAssertFalse(AppMoveRules.shouldOffer(location: .elsewhere, bundlePath: home + "/code/Keel/build/Keel.app",
                                                originalPath: nil, home: home))
        XCTAssertFalse(AppMoveRules.shouldOffer(location: .applications, bundlePath: "/Applications/Keel.app",
                                                originalPath: nil, home: home))
        XCTAssertFalse(AppMoveRules.shouldOffer(location: .notAnApp, bundlePath: "/tmp/keel", originalPath: nil, home: home))
        // Settings keeps the button wherever Keel is not in Applications.
        XCTAssertTrue(AppMoveRules.canOffer(location: .elsewhere))
        XCTAssertFalse(AppMoveRules.canOffer(location: .applications))
    }

    func testDownloadsIsAFolderMatchNotAPrefixMatch() {
        XCTAssertTrue(AppMoveRules.isInDownloads(home + "/Downloads/Keel.app", home: home))
        XCTAssertTrue(AppMoveRules.isInDownloads(home + "/Downloads/sub/Keel.app/", home: home))
        XCTAssertFalse(AppMoveRules.isInDownloads(home + "/Downloads-old/Keel.app", home: home))
        XCTAssertFalse(AppMoveRules.isInDownloads("/Downloads/Keel.app", home: ""))
    }

    func testFromDownloadsItIsAPlainMoveOfTheOriginal() {
        let plan = AppMoveRules.plan(runningPath: "/private/var/folders/x/AppTranslocation/1/d/Keel.app",
                                     originalPath: home + "/Downloads/Keel.app", home: home, sourceIsReadOnly: false,
                                     applicationsWritable: true, userApplicationsWritable: false)
        XCTAssertEqual(plan, AppMovePlan(source: home + "/Downloads/Keel.app", folder: "/Applications",
                                         destination: "/Applications/Keel.app", method: .move, place: .downloads))
    }

    func testATranslocatedCopyWithoutItsOriginalIsCopiedNeverMoved() {
        let running = "/private/var/folders/x/AppTranslocation/1/d/Keel.app"
        let plan = AppMoveRules.plan(runningPath: running, originalPath: nil, home: home, sourceIsReadOnly: true,
                                     applicationsWritable: true, userApplicationsWritable: false)
        XCTAssertEqual(plan?.method, .copy)
        XCTAssertEqual(plan?.source, running)
    }

    func testFromADiskImageItIsACopy() {
        let plan = AppMoveRules.plan(runningPath: "/Volumes/Keel/Keel.app", originalPath: "/Volumes/Keel/Keel.app",
                                     home: home, sourceIsReadOnly: true, applicationsWritable: true,
                                     userApplicationsWritable: true)
        XCTAssertEqual(plan?.method, .copy)
        XCTAssertEqual(plan?.place, .diskImage)
        XCTAssertEqual(plan?.destination, "/Applications/Keel.app")
    }

    func testElsewhereIsACopyEvenWhenItCouldBeRenamed() {
        let plan = AppMoveRules.plan(runningPath: home + "/Desktop/Keel.app", originalPath: home + "/Desktop/Keel.app",
                                     home: home, sourceIsReadOnly: false, applicationsWritable: true,
                                     userApplicationsWritable: false)
        XCTAssertEqual(plan?.method, .copy)
        XCTAssertEqual(plan?.place, .elsewhere)
    }

    func testWithoutWriteAccessItUsesTheUserApplicationsFolderOrNothing() {
        let user = AppMoveRules.plan(runningPath: "/Volumes/Keel/Keel.app", originalPath: nil, home: home,
                                     sourceIsReadOnly: true, applicationsWritable: false, userApplicationsWritable: true)
        XCTAssertEqual(user?.destination, home + "/Applications/Keel.app")
        let none = AppMoveRules.plan(runningPath: "/Volumes/Keel/Keel.app", originalPath: nil, home: home,
                                     sourceIsReadOnly: true, applicationsWritable: false, userApplicationsWritable: false)
        XCTAssertNil(none)
        XCTAssertEqual(AppMoveRules.target(plan: none, existingIsThere: false, existingVersion: nil, runningVersion: "1.1.0"),
                       .noPermission)
    }

    func testWhatIsAlreadyInApplications() {
        let plan = AppMovePlan(source: "/Volumes/Keel/Keel.app", folder: "/Applications",
                               destination: "/Applications/Keel.app", method: .copy, place: .diskImage)
        XCTAssertEqual(AppMoveRules.target(plan: plan, existingIsThere: false, existingVersion: nil, runningVersion: "1.1.0"),
                       .free)
        XCTAssertEqual(AppMoveRules.target(plan: plan, existingIsThere: true, existingVersion: "1.0.0", runningVersion: "1.1.0"),
                       .existing(version: "1.0.0", newer: false))
        XCTAssertEqual(AppMoveRules.target(plan: plan, existingIsThere: true, existingVersion: "1.10.0", runningVersion: "1.9.2"),
                       .existing(version: "1.10.0", newer: true))
        XCTAssertEqual(AppMoveRules.target(plan: plan, existingIsThere: true, existingVersion: nil, runningVersion: "1.1.0"),
                       .existing(version: nil, newer: false))
    }

    func testBundleNameAndVersions() {
        XCTAssertEqual(AppMoveRules.bundleName(of: "/Volumes/Keel/Keel.app/"), "Keel.app")
        XCTAssertEqual(AppMoveRules.bundleName(of: "/tmp/keel"), "Keel.app")
        XCTAssertTrue(AppMoveRules.isNewer("1.10.0", than: "1.9.2"))
        XCTAssertFalse(AppMoveRules.isNewer("1.0.0", than: "1.0.0"))
    }

    func testTheWordsSayWhatHappensToWhichCopy() {
        XCTAssertEqual(AppMoveText.title, "Move Keel to Applications?")
        XCTAssertEqual(AppMoveText.moveButton, "Move")
        XCTAssertEqual(AppMoveText.notNow, "Not now")
        let move = AppMovePlan(source: home + "/Downloads/Keel.app", folder: "/Applications",
                               destination: "/Applications/Keel.app", method: .move, place: .downloads)
        XCTAssertEqual(AppMoveText.details(move, home: home).first,
                       "Keel moves ~/Downloads/Keel.app to /Applications. Nothing else in that folder changes.")
        let copy = AppMovePlan(source: "/Volumes/Keel/Keel.app", folder: "/Applications",
                               destination: "/Applications/Keel.app", method: .copy, place: .diskImage)
        XCTAssertEqual(AppMoveText.details(copy, home: home).first,
                       "Keel copies itself to /Applications. The copy you opened stays where it is; the disk image is not changed.")
        XCTAssertTrue(AppMoveText.replaceMessage(existing: "1.0.0", running: "1.1.0").contains("Trash"))
        XCTAssertEqual(AppMoveText.failedMessage("Permission denied"),
                       "Permission denied. The copy you opened is where it was. You can drag Keel to Applications in Finder.")
        XCTAssertEqual(AppMoveText.shown(home + "/Applications", home: home), "~/Applications")
    }
}
