// BuildConfigTests.swift
// Tests for the addresses Keel reads from Info.plist: the version file and the two support links. Only
// https addresses with a host are used, and an empty or missing address hides its button.
import XCTest
@testable import KeelCore

final class BuildConfigTests: XCTestCase {
    func testReadsThePublicValues() {
        let config = BuildConfig.from(info: [
            "KEEL_UPDATE_URL": "https://example.com/version.json",
            "KEEL_SPONSOR_URL": " https://github.com/sponsors/jyash97 ",
            "KEEL_COFFEE_URL": "https://buymeacoffee.com/jyash97"
        ])
        XCTAssertEqual(config.updateURL?.absoluteString, "https://example.com/version.json")
        XCTAssertEqual(config.sponsorURL?.absoluteString, "https://github.com/sponsors/jyash97")
        XCTAssertEqual(config.coffeeURL?.absoluteString, "https://buymeacoffee.com/jyash97")
        XCTAssertTrue(config.hasSupportLinks)
    }

    func testAbsentOrEmptyAddressesHideTheirButtons() {
        let cases: [[String: Any]?] = [nil, [:],
                                       ["KEEL_UPDATE_URL": "", "KEEL_SPONSOR_URL": "", "KEEL_COFFEE_URL": ""],
                                       ["KEEL_SPONSOR_URL": "   ", "KEEL_COFFEE_URL": 5]]
        for info in cases {
            let config = BuildConfig.from(info: info)
            XCTAssertNil(config.updateURL)
            XCTAssertNil(config.sponsorURL)
            XCTAssertNil(config.coffeeURL)
            XCTAssertFalse(config.hasSupportLinks)
        }
    }

    func testOnlyHttpsAddressesAreUsed() {
        let config = BuildConfig.from(info: ["KEEL_SPONSOR_URL": "http://github.com/sponsors/x",
                                             "KEEL_COFFEE_URL": "javascript:alert(1)",
                                             "KEEL_UPDATE_URL": "file:///etc/passwd"])
        XCTAssertNil(config.sponsorURL)
        XCTAssertNil(config.coffeeURL)
        XCTAssertNil(config.updateURL)
        XCTAssertFalse(config.hasSupportLinks)
        XCTAssertNil(BuildConfig.httpsURL("https://"))
        XCTAssertNil(BuildConfig.httpsURL("keel://open"))
        XCTAssertNil(BuildConfig.httpsURL(nil))
        XCTAssertNotNil(BuildConfig.httpsURL("HTTPS://example.com/a"))
    }

    func testEachButtonDependsOnItsOwnAddress() {
        let onlySponsor = BuildConfig.from(info: ["KEEL_SPONSOR_URL": "https://github.com/sponsors/x",
                                                  "KEEL_COFFEE_URL": "http://insecure.example"])
        XCTAssertNotNil(onlySponsor.sponsorURL)
        XCTAssertNil(onlySponsor.coffeeURL)
        XCTAssertTrue(onlySponsor.hasSupportLinks)
        let onlyCoffee = BuildConfig.from(info: ["KEEL_COFFEE_URL": "https://buymeacoffee.com/x"])
        XCTAssertNil(onlyCoffee.sponsorURL)
        XCTAssertNotNil(onlyCoffee.coffeeURL)
        XCTAssertTrue(onlyCoffee.hasSupportLinks)
    }

    func testTheOldUpdateAddressNameIsStillReadAndTheNewOneWins() {
        let old = BuildConfig.from(info: ["TEND_UPDATE_URL": "https://example.com/old.json"])
        XCTAssertEqual(old.updateURL?.absoluteString, "https://example.com/old.json")
        let both = BuildConfig.from(info: ["TEND_UPDATE_URL": "https://example.com/old.json",
                                           "KEEL_UPDATE_URL": "https://example.com/new.json"])
        XCTAssertEqual(both.updateURL?.absoluteString, "https://example.com/new.json")
    }

    func testTheSupportWords() {
        XCTAssertEqual(SupportText.line, "Keel is free. If it saves you time, you can support it.")
        XCTAssertEqual(SupportText.sponsorTitle, "GitHub Sponsors")
        XCTAssertEqual(SupportText.coffeeTitle, "Buy Me a Coffee")
        XCTAssertEqual(SupportText.starTitle, "Star on GitHub")
        XCTAssertEqual(SupportText.sponsorShortTitle, "Sponsor")
        XCTAssertFalse(SupportText.starLine.contains("!"))
    }

    // MARK: - Star on GitHub (KEEL_REPO_URL)

    func testTheRepositoryDefaultsToKeelsOwnAndCanBeChanged() {
        XCTAssertEqual(BuildConfig.from(info: nil).repoURL?.absoluteString, "https://github.com/jyash97/keel")
        XCTAssertEqual(BuildConfig.from(info: ["KEEL_REPO_URL": ""]).repoURL?.absoluteString,
                       "https://github.com/jyash97/keel")
        XCTAssertEqual(BuildConfig.from(info: ["KEEL_REPO_URL": "https://github.com/someone/keel"]).repoURL?.absoluteString,
                       "https://github.com/someone/keel")
        // Not https: no button rather than another address.
        XCTAssertNil(BuildConfig.from(info: ["KEEL_REPO_URL": "http://github.com/someone/keel"]).repoURL)
        // The star is not a support link: Settings > Support Keel still depends on the two pages only.
        XCTAssertFalse(BuildConfig.from(info: nil).hasSupportLinks)
        XCTAssertEqual(BuildConfig.from(info: nil), BuildConfig())
    }

    // MARK: - Usage stats (KEEL_POSTHOG_KEY, KEEL_POSTHOG_HOST)

    func testNoKeyMeansNoUsageStatsAtAll() {
        let cases: [[String: Any]?] = [nil, [:], ["KEEL_POSTHOG_KEY": ""], ["KEEL_POSTHOG_KEY": "   "],
                                       ["KEEL_POSTHOG_HOST": "https://eu.i.posthog.com"]]
        for info in cases {
            let config = BuildConfig.from(info: info)
            XCTAssertNil(config.analyticsKey)
            XCTAssertNil(config.analyticsHost)
            XCTAssertFalse(config.hasAnalytics)
        }
    }

    func testAKeyAloneUsesTheDefaultHost() {
        let config = BuildConfig.from(info: ["KEEL_POSTHOG_KEY": " phc_abc123 "])
        XCTAssertEqual(config.analyticsKey, "phc_abc123")
        XCTAssertEqual(config.analyticsHost?.absoluteString, "https://us.i.posthog.com")
        XCTAssertEqual(BuildConfig.defaultAnalyticsHost, "https://us.i.posthog.com")
        XCTAssertTrue(config.hasAnalytics)
        let emptyHost = BuildConfig.from(info: ["KEEL_POSTHOG_KEY": "phc_abc123", "KEEL_POSTHOG_HOST": "  "])
        XCTAssertEqual(emptyHost.analyticsHost?.absoluteString, "https://us.i.posthog.com")
        XCTAssertTrue(emptyHost.hasAnalytics)
    }

    func testAnExplicitHttpsHostIsUsed() {
        let config = BuildConfig.from(info: ["KEEL_POSTHOG_KEY": "phc_abc123",
                                             "KEEL_POSTHOG_HOST": "https://eu.i.posthog.com"])
        XCTAssertEqual(config.analyticsHost?.absoluteString, "https://eu.i.posthog.com")
        XCTAssertTrue(config.hasAnalytics)
    }

    func testAHostThatIsNotHttpsTurnsUsageStatsOffInsteadOfFallingBack() {
        for host in ["http://eu.i.posthog.com", "ftp://example.com", "javascript:alert(1)", "https://", "not a url"] {
            let config = BuildConfig.from(info: ["KEEL_POSTHOG_KEY": "phc_abc123", "KEEL_POSTHOG_HOST": host])
            XCTAssertFalse(config.hasAnalytics, host)
            XCTAssertNil(config.analyticsKey, host)
            XCTAssertNil(config.analyticsHost, host)
        }
    }

    func testAKeyWithSpacesInItIsRejected() {
        XCTAssertFalse(BuildConfig.from(info: ["KEEL_POSTHOG_KEY": "phc abc"]).hasAnalytics)
    }

    func testAKeyThatIsNotATextIsIgnored() {
        XCTAssertFalse(BuildConfig.from(info: ["KEEL_POSTHOG_KEY": 12345]).hasAnalytics)
    }

    func testTheUsageStatsKeysDoNotChangeTheOtherAddresses() {
        let config = BuildConfig.from(info: ["KEEL_POSTHOG_KEY": "phc_abc123",
                                             "KEEL_UPDATE_URL": "https://example.com/version.json"])
        XCTAssertEqual(config.updateURL?.absoluteString, "https://example.com/version.json")
        XCTAssertNil(config.sponsorURL)
    }

    // MARK: - App version

    func testTheAppVersionIsTheBundlesWhenItHasOne() {
        let info: [String: Any] = ["CFBundleShortVersionString": "1.2.3"]
        XCTAssertEqual(BuildConfig.appVersion(info: info), "1.2.3")
        XCTAssertEqual(BuildConfig.bundleVersion(info: info), "1.2.3")
    }

    func testADevBuildFallsBackToTheBuiltInVersion() {
        let cases: [[String: Any]?] = [nil, [:], ["CFBundleShortVersionString": ""], ["CFBundleShortVersionString": 3]]
        for info in cases {
            XCTAssertEqual(BuildConfig.appVersion(info: info), BuildConfig.fallbackVersion)
            XCTAssertNil(BuildConfig.bundleVersion(info: info))
        }
    }

    func testTheBuiltInVersionIsTheVersionFile() throws {
        // scripts/bump-version.sh keeps the two in step; this fails if one is edited by hand.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let path = root.appendingPathComponent("VERSION")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: path.path), "no VERSION file next to the sources")
        let file = try String(contentsOf: path, encoding: .utf8)
        XCTAssertEqual(file.trimmingCharacters(in: .whitespacesAndNewlines), BuildConfig.fallbackVersion)
    }
}
