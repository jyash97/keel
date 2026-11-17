// RetiredLicenseCleanupTests.swift
// The one-time removal of what the trial and the license key left on a Mac, run against a throw-away home
// folder and a throw-away UserDefaults suite. Nothing here touches your real files or preferences.
import XCTest
@testable import KeelCore

final class RetiredLicenseCleanupTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var suiteName = ""
    private var defaults = UserDefaults.standard
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-license-cleanup-" + UUID().uuidString
        try? fm.createDirectory(atPath: paths.supportDir, withIntermediateDirectories: true)
        suiteName = "keel-license-cleanup-test-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func write(_ text: String, named name: String) {
        fm.createFile(atPath: paths.supportDir + "/" + name, contents: Data(text.utf8))
    }

    private func exists(_ name: String) -> Bool {
        fm.fileExists(atPath: paths.supportDir + "/" + name)
    }

    func testRemovesTheOldDefaultsAndFilesAndKeepsEverythingElse() {
        defaults.set(1_700_000_000.0, forKey: "licenseTrialStart.v1")
        defaults.set(["license-trial-ending"], forKey: "licenseNoticesSent.v1")
        defaults.set("0.9.0", forKey: UpdateStore.notifiedKey)
        write("{\"key\":\"abc\"}", named: "license.json")
        write("not json", named: "license.json.bad")
        write("{\"staleDays\": 7}", named: "config.json")

        RetiredLicenseCleanup.run(paths: paths, defaults: defaults)

        XCTAssertNil(defaults.object(forKey: "licenseTrialStart.v1"))
        XCTAssertNil(defaults.object(forKey: "licenseNoticesSent.v1"))
        XCTAssertEqual(defaults.string(forKey: UpdateStore.notifiedKey), "0.9.0", "other saved values stay")
        XCTAssertFalse(exists("license.json"))
        XCTAssertFalse(exists("license.json.bad"))
        XCTAssertTrue(exists("config.json"), "the settings file is never touched")
        XCTAssertTrue(defaults.bool(forKey: RetiredLicenseCleanup.doneKey))
    }

    func testItRunsOnlyOnce() {
        RetiredLicenseCleanup.run(paths: paths, defaults: defaults)
        // Something that appears after the first pass is left alone.
        defaults.set(5.0, forKey: "licenseTrialStart.v1")
        write("{}", named: "license.json")
        RetiredLicenseCleanup.run(paths: paths, defaults: defaults)
        XCTAssertEqual(defaults.double(forKey: "licenseTrialStart.v1"), 5.0)
        XCTAssertTrue(exists("license.json"))
    }

    func testNothingToRemoveIsFine() {
        try? fm.removeItem(atPath: paths.supportDir)
        RetiredLicenseCleanup.run(paths: paths, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: RetiredLicenseCleanup.doneKey))
    }

    func testTheOldKeysAreNotCarriedOverFromTheTendApp() {
        let copied = MigrationRules.defaultsToCopy(
            legacyDomain: ["licenseTrialStart.v1": 1.0, "licenseNoticesSent.v1": ["x"], UpdateStore.lastCheckKey: 2.0],
            existingKeys: [])
        XCTAssertEqual(copied, [UpdateStore.lastCheckKey])
    }
}
