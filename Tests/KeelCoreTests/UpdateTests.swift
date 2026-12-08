// UpdateTests.swift
// Tests for the update notice: version comparing, reading the version file (an http address is
// refused), when to ask again, the stored values, and the fetch with a fake network.
import XCTest
@testable import KeelCore

/// A fake network: records every request and answers with what the test says.
final class FakeTransport: HTTPTransport {
    var answer: Result<HTTPResponse, Error>
    private(set) var requests: [URLRequest] = []

    init(status: Int, body: String = "", contentType: String? = nil) {
        answer = .success(HTTPResponse(status: status, body: Data(body.utf8), contentType: contentType))
    }

    init(error: Error) {
        answer = .failure(error)
    }

    func perform(_ request: URLRequest) -> Result<HTTPResponse, Error> {
        requests.append(request)
        return answer
    }
}

final class SemanticVersionTests: XCTestCase {
    private func v(_ text: String) -> SemanticVersion {
        guard let version = SemanticVersion(text) else { fatalError("not a version: " + text) }
        return version
    }

    func testParsing() {
        XCTAssertEqual(v("0.8.1"), SemanticVersion(major: 0, minor: 8, patch: 1))
        XCTAssertEqual(v("v1.2"), SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertEqual(v(" 3 "), SemanticVersion(major: 3, minor: 0, patch: 0))
        XCTAssertEqual(v("1.0.0-beta.1").prerelease, "beta.1")
        XCTAssertEqual(v("1.0.0+build5"), SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertEqual(v("10.20.30").description, "10.20.30")
    }

    func testNotVersions() {
        for text in ["", "abc", "1.2.3.4", "1..2", "1.x", "-1.0", "1.0.0-", "1.0-be ta", "v", ".5"] {
            XCTAssertNil(SemanticVersion(text), text)
        }
    }

    func testOrdering() {
        XCTAssertTrue(v("0.8.1") > v("0.8.0"))
        XCTAssertTrue(v("0.10.0") > v("0.9.9"))
        XCTAssertTrue(v("1.0.0") > v("0.99.99"))
        XCTAssertFalse(v("0.8.0") > v("0.8.0"))
        XCTAssertEqual(v("0.8"), v("0.8.0"))
        XCTAssertTrue(v("13.0") < v("13.1"))
        XCTAssertTrue(v("14.0.1") > v("14"))
    }

    func testTwoSpellingsOfOnePrereleaseAreEqual() {
        // Leading zeros of a number identifier do not matter, so == and < agree.
        XCTAssertEqual(v("1.0.0-rc.01"), v("1.0.0-rc.1"))
        XCTAssertFalse(v("1.0.0-rc.01") < v("1.0.0-rc.1"))
        XCTAssertFalse(v("1.0.0-rc.1") < v("1.0.0-rc.01"))
        XCTAssertEqual(v("1.0.0-rc.0").prerelease, "rc.0")
        XCTAssertEqual(v("1.0.0-rc.000").prerelease, "rc.0")
        // An empty identifier is not a version.
        XCTAssertNil(SemanticVersion("1.0.0-rc..1"))
        XCTAssertNil(SemanticVersion("1.0.0-.rc"))
        XCTAssertNil(SemanticVersion("1.0.0-rc."))
    }

    func testPrereleaseIsOlderThanTheRelease() {
        XCTAssertTrue(v("1.0.0-beta") < v("1.0.0"))
        XCTAssertTrue(v("1.0.0-beta.2") < v("1.0.0-beta.10"))
        XCTAssertTrue(v("1.0.0-alpha") < v("1.0.0-beta"))
        XCTAssertTrue(v("1.0.0-1") < v("1.0.0-alpha"))
        XCTAssertTrue(v("1.0.0-beta") < v("1.0.0-beta.1"))
        XCTAssertTrue(v("1.0.0-rc.1") < v("1.0.1"))
    }
}

final class UpdateRulesTests: XCTestCase {
    private let macOS13 = SemanticVersion(major: 13, minor: 0, patch: 0)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func data(_ text: String) -> Data { Data(text.utf8) }

    func testParseTheFullFile() {
        let info = UpdateRules.parse(data(#"{"version":"0.8.1","url":"https://tend.example/Keel-0.8.1.dmg","notes":"Fixes the panel","minimumMacOS":"13.0","more":1}"#))
        XCTAssertEqual(info?.version, "0.8.1")
        XCTAssertEqual(info?.url.absoluteString, "https://tend.example/Keel-0.8.1.dmg")
        XCTAssertEqual(info?.notes, "Fixes the panel")
        XCTAssertEqual(info?.minimumMacOS, "13.0")
    }

    func testOnlyVersionAndUrlAreRequired() {
        let info = UpdateRules.parse(data(#"{"version":"v0.9.0","url":"https://tend.example/d"}"#))
        XCTAssertEqual(info?.version, "0.9.0")
        XCTAssertNil(info?.notes)
        XCTAssertNil(info?.minimumMacOS)
    }

    func testRefusesAnHttpAddress() {
        XCTAssertNil(UpdateRules.parse(data(#"{"version":"0.9.0","url":"http://tend.example/Keel.dmg"}"#)))
        XCTAssertNil(UpdateRules.parse(data(#"{"version":"0.9.0","url":"ftp://tend.example/Keel.dmg"}"#)))
        XCTAssertNil(UpdateRules.parse(data(#"{"version":"0.9.0","url":"javascript:alert(1)"}"#)))
    }

    func testRefusesMissingOrBadFields() {
        XCTAssertNil(UpdateRules.parse(data(#"{"url":"https://tend.example/d"}"#)))
        XCTAssertNil(UpdateRules.parse(data(#"{"version":"0.9.0"}"#)))
        XCTAssertNil(UpdateRules.parse(data(#"{"version":"soon","url":"https://tend.example/d"}"#)))
        XCTAssertNil(UpdateRules.parse(data(#"{"version":9,"url":"https://tend.example/d"}"#)))
        XCTAssertNil(UpdateRules.parse(data("<html>")))
        XCTAssertNil(UpdateRules.parse(Data()))
    }

    func testNotesAreOneShortLine() {
        let long = String(repeating: "x", count: 400)
        let info = UpdateRules.parse(data("{\"version\":\"1.0\",\"url\":\"https://t.example/d\",\"notes\":\"\\n  First line\\nSecond\"}"))
        XCTAssertEqual(info?.notes, "First line")
        let cut = UpdateRules.parse(data("{\"version\":\"1.0\",\"url\":\"https://t.example/d\",\"notes\":\"\(long)\"}"))
        XCTAssertEqual(cut?.notes?.count, 160)
        let blank = UpdateRules.parse(data(#"{"version":"1.0","url":"https://t.example/d","notes":"   "}"#))
        XCTAssertNil(blank?.notes)
    }

    func testBadMinimumMacOSIsIgnored() {
        let info = UpdateRules.parse(data(#"{"version":"1.0","url":"https://t.example/d","minimumMacOS":"latest"}"#))
        XCTAssertNotNil(info)
        XCTAssertNil(info?.minimumMacOS)
    }

    func testBigFileIsNotRead() {
        let filler = String(repeating: "a", count: UpdateRules.maxBytes)
        XCTAssertNil(UpdateRules.parse(data("{\"version\":\"1.0\",\"url\":\"https://t.example/d\",\"notes\":\"\(filler)\"}")))
    }

    // MARK: - Newer?

    private func info(_ version: String, minimum: String? = nil) -> UpdateInfo {
        UpdateInfo(version: version, url: URL(string: "https://t.example/d") ?? URL(fileURLWithPath: "/"), notes: nil, minimumMacOS: minimum)
    }

    func testNewerThanTheRunningVersion() {
        XCTAssertTrue(UpdateRules.isNewer(info("0.8.1"), than: "0.8.0", macOS: macOS13))
        XCTAssertFalse(UpdateRules.isNewer(info("0.8.0"), than: "0.8.0", macOS: macOS13))
        XCTAssertFalse(UpdateRules.isNewer(info("0.7.9"), than: "0.8.0", macOS: macOS13))
        XCTAssertTrue(UpdateRules.isNewer(info("0.10.0"), than: "0.9.0", macOS: macOS13))
    }

    func testAnUnreadableRunningVersionNeverShowsANotice() {
        XCTAssertFalse(UpdateRules.isNewer(info("9.0.0"), than: "dev", macOS: macOS13))
    }

    func testMinimumMacOSIsRespected() {
        XCTAssertFalse(UpdateRules.isNewer(info("0.9.0", minimum: "14.0"), than: "0.8.0", macOS: macOS13))
        XCTAssertTrue(UpdateRules.isNewer(info("0.9.0", minimum: "13.0"), than: "0.8.0", macOS: macOS13))
        XCTAssertTrue(UpdateRules.isNewer(info("0.9.0", minimum: "13.0"), than: "0.8.0", macOS: SemanticVersion(major: 14, minor: 2, patch: 1)))
    }

    func testVisibleDropsAnOldRememberedUpdate() {
        let stored = info("0.8.1")
        XCTAssertEqual(UpdateRules.visible(stored, current: "0.8.0", macOS: macOS13), stored)
        XCTAssertNil(UpdateRules.visible(stored, current: "0.8.1", macOS: macOS13))
        XCTAssertNil(UpdateRules.visible(nil, current: "0.8.0", macOS: macOS13))
    }

    // MARK: - When to ask

    func testCheckSchedule() {
        XCTAssertFalse(UpdateRules.shouldCheck(enabled: false, hasURL: true, lastCheck: nil, now: now))
        XCTAssertFalse(UpdateRules.shouldCheck(enabled: true, hasURL: false, lastCheck: nil, now: now))
        XCTAssertTrue(UpdateRules.shouldCheck(enabled: true, hasURL: true, lastCheck: nil, now: now))
        XCTAssertFalse(UpdateRules.shouldCheck(enabled: true, hasURL: true, lastCheck: now.addingTimeInterval(-23 * 3600), now: now))
        XCTAssertTrue(UpdateRules.shouldCheck(enabled: true, hasURL: true, lastCheck: now.addingTimeInterval(-24 * 3600), now: now))
        // A last check "in the future" (the clock moved) does not block checks for ever.
        XCTAssertTrue(UpdateRules.shouldCheck(enabled: true, hasURL: true, lastCheck: now.addingTimeInterval(5 * 86_400), now: now))
        XCTAssertFalse(UpdateRules.shouldCheck(enabled: true, hasURL: true, lastCheck: now.addingTimeInterval(3600), now: now))
    }

    func testTheVersionIsStoredCleanly() {
        let plus = UpdateRules.parse(data(#"{"version":"v0.9+2","url":"https://tend.example/d"}"#))
        XCTAssertEqual(plus?.version, "0.9.0")
        XCTAssertEqual(UpdateText.headline(plus ?? info("0.0.0")), "Keel 0.9.0 is out")
        let pre = UpdateRules.parse(data(#"{"version":"1.0.0-rc.01+7","url":"https://tend.example/d"}"#))
        XCTAssertEqual(pre?.version, "1.0.0-rc.1")
    }

    func testTheSameVersionInAnotherSpellingIsNotAnnouncedAgain() {
        XCTAssertFalse(UpdateRules.shouldNotify(info("0.9.0"), notifiedVersion: "0.9"))
        XCTAssertFalse(UpdateRules.shouldNotify(info("0.8.1"), notifiedVersion: "0.8.1+2"))
        XCTAssertFalse(UpdateRules.shouldNotify(info("0.8.1"), notifiedVersion: "v0.8.1"))
        XCTAssertTrue(UpdateRules.shouldNotify(info("0.8.2"), notifiedVersion: "0.8.1+2"))
        // A remembered text that is not a version is compared as text.
        XCTAssertTrue(UpdateRules.shouldNotify(info("0.8.1"), notifiedVersion: "garbage"))
    }

    func testOneNotificationPerVersion() {
        XCTAssertTrue(UpdateRules.shouldNotify(info("0.8.1"), notifiedVersion: nil))
        XCTAssertFalse(UpdateRules.shouldNotify(info("0.8.1"), notifiedVersion: "0.8.1"))
        XCTAssertTrue(UpdateRules.shouldNotify(info("0.8.2"), notifiedVersion: "0.8.1"))
    }

    func testWords() {
        XCTAssertEqual(UpdateText.headline(info("0.8.1")), "Keel 0.8.1 is out")
        XCTAssertEqual(UpdateText.notice(info("0.8.1")).body, "Open Settings to download it.")
    }
}

final class UpdateStoreAndClientTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "tend.update.test." + UUID().uuidString
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testStoreRoundTrip() {
        let store = UpdateStore(defaults: defaults)
        XCTAssertNil(store.loadLastCheck())
        XCTAssertNil(store.loadAvailable())
        XCTAssertNil(store.loadNotifiedVersion())
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        store.saveLastCheck(date)
        XCTAssertEqual(store.loadLastCheck(), date)
        let info = UpdateInfo(version: "0.8.1", url: URL(string: "https://t.example/d") ?? URL(fileURLWithPath: "/"),
                              notes: "n", minimumMacOS: "13.0")
        store.saveAvailable(info)
        XCTAssertEqual(store.loadAvailable(), info)
        store.saveAvailable(nil)
        XCTAssertNil(store.loadAvailable())
        store.saveNotifiedVersion("0.8.1")
        XCTAssertEqual(store.loadNotifiedVersion(), "0.8.1")
    }

    func testStoreIgnoresDamagedValues() {
        defaults.set(Data("junk".utf8), forKey: UpdateStore.availableKey)
        defaults.set("yesterday", forKey: UpdateStore.lastCheckKey)
        let store = UpdateStore(defaults: defaults)
        XCTAssertNil(store.loadAvailable())
        XCTAssertNil(store.loadLastCheck())
    }

    func testFetchReadsTheFile() {
        let transport = FakeTransport(status: 200, body: #"{"version":"0.9.0","url":"https://t.example/Keel.dmg"}"#)
        let result = UpdateClient(transport: transport).fetch(URL(string: "https://t.example/version.json") ?? URL(fileURLWithPath: "/"))
        if case .info(let info) = result { XCTAssertEqual(info.version, "0.9.0") } else { XCTFail("expected info, got \(result)") }
        // A plain GET: no body and no headers added.
        XCTAssertEqual(transport.requests.first?.httpMethod, "GET")
        XCTAssertNil(transport.requests.first?.httpBody)
        XCTAssertTrue(transport.requests.first?.allHTTPHeaderFields?.isEmpty ?? true)
    }

    func testFetchOutcomes() {
        let url = URL(string: "https://t.example/version.json") ?? URL(fileURLWithPath: "/")
        XCTAssertEqual(UpdateClient(transport: FakeTransport(status: 200, body: "<html>")).fetch(url), .invalid)
        XCTAssertEqual(UpdateClient(transport: FakeTransport(status: 200, body: #"{"version":"1","url":"http://t.example/d"}"#)).fetch(url), .invalid)
        XCTAssertEqual(UpdateClient(transport: FakeTransport(status: 404)).fetch(url), .unreachable)
        XCTAssertEqual(UpdateClient(transport: FakeTransport(status: 500)).fetch(url), .unreachable)
        XCTAssertEqual(UpdateClient(transport: FakeTransport(error: URLError(.timedOut))).fetch(url), .unreachable)
    }

    // MARK: - Where Download may go

    func testDownloadMayOnlyOpenHttpsOnTheFileHostOrGitHub() {
        let file = URL(string: "https://raw.githubusercontent.com/o/keel/main/version.json")
        func allowed(_ text: String) -> Bool {
            guard let url = URL(string: text) else { return false }
            return UpdateRules.isAllowedDownload(url, updateURL: file)
        }
        XCTAssertTrue(allowed("https://github.com/o/keel/releases/latest"))
        XCTAssertTrue(allowed("https://GitHub.com/o/keel/releases/latest"))
        XCTAssertTrue(allowed("https://raw.githubusercontent.com/o/keel/main/Keel.dmg"))
        XCTAssertFalse(allowed("http://github.com/o/keel/releases/latest"), "not https")
        XCTAssertFalse(allowed("file:///Applications/Calculator.app"), "a local file")
        XCTAssertFalse(allowed("x-apple.systempreferences:com.apple.preference.security"), "an app's own scheme")
        XCTAssertFalse(allowed("https://evil.example/Keel.dmg"), "another site")
        XCTAssertFalse(allowed("https://github.com@evil.example/Keel.dmg"), "a user name that hides the host")
        XCTAssertFalse(allowed("https://user:pw@github.com/o/keel"), "a user name and password")
        XCTAssertFalse(allowed("https://github.com.evil.example/d"), "a look-alike host")
        // Without a version file address only the trusted hosts count.
        XCTAssertFalse(UpdateRules.isAllowedDownload(URL(string: "https://t.example/d") ?? URL(fileURLWithPath: "/"),
                                                     updateURL: nil))
    }

    func testFetchRefusesADownloadOnAnotherHost() {
        let url = URL(string: "https://t.example/version.json") ?? URL(fileURLWithPath: "/")
        let foreign = FakeTransport(status: 200, body: #"{"version":"9.0.0","url":"https://evil.example/Keel.dmg"}"#)
        XCTAssertEqual(UpdateClient(transport: foreign).fetch(url), .invalid)
        let release = FakeTransport(status: 200, body: #"{"version":"9.0.0","url":"https://github.com/o/keel/releases/latest"}"#)
        if case .info = UpdateClient(transport: release).fetch(url) {} else { XCTFail("a GitHub release page is allowed") }
    }

    // MARK: - Check now

    func testCheckNowSaysWhatItFound() {
        let info = UpdateInfo(version: "1.1.0", url: URL(string: "https://t.example/d") ?? URL(fileURLWithPath: "/"))
        XCTAssertEqual(UpdateCheckStatus.answer(.info(info), isNewer: true, current: "1.0.1"), .found(version: "1.1.0"))
        XCTAssertEqual(UpdateCheckStatus.answer(.info(info), isNewer: false, current: "1.1.0"), .upToDate(current: "1.1.0"))
        XCTAssertEqual(UpdateCheckStatus.answer(.unreachable, isNewer: false, current: "1.0.1"), .unreachable)
        XCTAssertEqual(UpdateCheckStatus.answer(.invalid, isNewer: false, current: "1.0.1"), .unreadable)

        XCTAssertNil(UpdateText.checkStatus(.idle))
        XCTAssertEqual(UpdateText.checkStatus(.upToDate(current: "1.0.1")), "You have the newest version, Keel 1.0.1.")
        XCTAssertEqual(UpdateText.checkStatus(.found(version: "1.1.0")), "Keel 1.1.0 is out. Download it at the top of Settings.")
        XCTAssertEqual(UpdateText.checkStatus(.unreachable),
                       "Couldn't reach the update file. Check your connection and try again.")
    }
}
