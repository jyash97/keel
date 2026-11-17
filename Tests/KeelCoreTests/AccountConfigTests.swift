// AccountConfigTests.swift
// Tests for how accounts are saved in config.json: an old file without accounts still loads, a broken
// entry is dropped without costing the others, odd values fall back, and a round trip keeps everything.
import XCTest
@testable import KeelCore

final class AccountConfigTests: XCTestCase {

    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testAnOldConfigWithoutAccountsLoadsWithDefaults() throws {
        let config = try decode(#"{"staleDays": 9, "appearance": "dark"}"#)
        XCTAssertEqual(config.staleDays, 9)
        XCTAssertEqual(config.accounts, [])
        XCTAssertNil(config.activeAccountId)
        XCTAssertFalse(config.appsFollowSwitch)
        XCTAssertEqual(config.terminalChoice, .automatic)
        XCTAssertNil(config.activeAccount)
    }

    func testAnEmptyObjectLoads() throws {
        let config = try decode("{}")
        XCTAssertEqual(config, Config())
    }

    func testConfirmedNamesSeededDefaultsToFalseAndSurvivesARoundTrip() throws {
        XCTAssertFalse(Config().confirmedNamesSeeded)
        XCTAssertFalse(try decode("{}").confirmedNamesSeeded)
        // A wrong type means "not seeded yet", and never costs the other settings.
        let wrongType = try decode(#"{"confirmedNamesSeeded": "yes", "staleDays": 9}"#)
        XCTAssertFalse(wrongType.confirmedNamesSeeded)
        XCTAssertEqual(wrongType.staleDays, 9)
        let seeded = Config(confirmedAccountNames: ["work"], confirmedNamesSeeded: true)
        let back = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(seeded))
        XCTAssertTrue(back.confirmedNamesSeeded)
        XCTAssertEqual(back, seeded)
    }

    func testAccountsRoundTrip() throws {
        let work = Account(id: "work", label: "Work", colorIndex: 1, claudeDir: "/Users/y/.claude-work",
                           codexHome: "/Users/y/.codex-work", isDefault: false)
        let home = Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/Users/y/.claude",
                           codexHome: nil, isDefault: true)
        let config = Config(accounts: [home, work], activeAccountId: "work", appsFollowSwitch: true, terminalChoice: .iterm2)
        let data = try JSONEncoder().encode(config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(back, config)
        XCTAssertEqual(back.activeAccount?.id, "work")
    }

    func testABrokenEntryIsDroppedAndTheOthersStay() throws {
        let config = try decode(#"""
        {"accounts": [
          {"id": "work", "label": "Work", "colorIndex": 1, "claudeDir": "/Users/y/.claude-work", "isDefault": false},
          {"label": "No id", "claudeDir": "/Users/y/.claude-x"},
          {"id": "relative", "label": "Relative", "claudeDir": "relative/dir"},
          {"id": 7, "claudeDir": "/Users/y/.claude-7"},
          "not an object",
          {"id": "home", "label": "Home", "claudeDir": "/Users/y/.claude", "isDefault": true}
        ]}
        """#)
        XCTAssertEqual(config.accounts.map { $0.id }, ["work", "home"])
    }

    func testRepeatedIdsKeepTheFirst() throws {
        let config = try decode(#"""
        {"accounts": [
          {"id": "work", "label": "First", "claudeDir": "/Users/y/.claude-work"},
          {"id": "work", "label": "Second", "claudeDir": "/Users/y/.claude-other"}
        ]}
        """#)
        XCTAssertEqual(config.accounts.count, 1)
        XCTAssertEqual(config.accounts[0].label, "First")
    }

    func testOddValuesFallBack() throws {
        let config = try decode(#"""
        {"accounts": [
          {"id": "a", "claudeDir": "/Users/y/.claude-a/", "colorIndex": 99, "codexHome": "relative", "label": "   "},
          {"id": "b", "label": "B", "claudeDir": "/Users/y/.claude-b", "colorIndex": -4, "codexHome": "/Users/y/.codex-b/"}
        ]}
        """#)
        XCTAssertEqual(config.accounts[0].label, "a")
        XCTAssertEqual(config.accounts[0].colorIndex, 2)
        XCTAssertEqual(config.accounts[0].claudeDir, "/Users/y/.claude-a")
        XCTAssertNil(config.accounts[0].codexHome)
        XCTAssertFalse(config.accounts[0].isDefault)
        XCTAssertEqual(config.accounts[1].colorIndex, 0)
        XCTAssertEqual(config.accounts[1].codexHome, "/Users/y/.codex-b")
    }

    func testWrongTypesMeanDefaults() throws {
        let config = try decode(#"{"accounts": "nope", "activeAccountId": 5, "appsFollowSwitch": "yes", "terminalChoice": "kitty"}"#)
        XCTAssertEqual(config.accounts, [])
        XCTAssertNil(config.activeAccountId)
        XCTAssertFalse(config.appsFollowSwitch)
        XCTAssertEqual(config.terminalChoice, .automatic)
    }

    func testTheActiveAccountFallsBack() {
        let work = Account(id: "work", label: "Work", colorIndex: 1, claudeDir: "/Users/y/.claude-work", codexHome: nil, isDefault: false)
        let home = Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/Users/y/.claude", codexHome: nil, isDefault: true)
        XCTAssertEqual(Config(accounts: [work, home], activeAccountId: "work").activeAccount?.id, "work")
        XCTAssertEqual(Config(accounts: [work, home], activeAccountId: "gone").activeAccount?.id, "default")
        XCTAssertEqual(Config(accounts: [work, home]).activeAccount?.id, "default")
        XCTAssertNil(Config().activeAccount)
    }

    func testAccountColourIsClampedByTheInitializer() {
        XCTAssertEqual(Account(id: "a", label: "A", colorIndex: 9, claudeDir: "/x", codexHome: nil, isDefault: false).colorIndex, 2)
        XCTAssertEqual(Account(id: "a", label: "A", colorIndex: -1, claudeDir: "/x", codexHome: nil, isDefault: false).colorIndex, 0)
    }

    // MARK: - A wrong type in one field never costs the rest of the file

    func testAWrongTypedSettingFallsBackOnItsOwn() throws {
        let json = #"{"staleDays": "soon", "leakThresholdGB": [1], "awakeBatteryFloor": {}, "idleMinutes": "x", "scanRoots": 5, "profileLabels": [1], "profileColors": "red", "notifyFinished": true, "appearance": "dark"}"#
        let config = try decode(json)
        XCTAssertEqual(config.staleDays, Config().staleDays)
        XCTAssertEqual(config.leakThresholdGB, Config().leakThresholdGB)
        XCTAssertEqual(config.awakeBatteryFloor, Config().awakeBatteryFloor)
        XCTAssertEqual(config.idleMinutes, Config().idleMinutes)
        XCTAssertNil(config.scanRoots)
        XCTAssertEqual(config.profileLabels, [:])
        XCTAssertEqual(config.profileColors, [:])
        XCTAssertTrue(config.notifyFinished)          // the fields that were fine are kept
        XCTAssertEqual(config.appearance, .dark)
    }

    func testTheAccountsSurviveAWrongTypedSetting() throws {
        let json = #"{"staleDays": "soon", "accounts": [{"id": "work", "label": "Work", "colorIndex": 1, "claudeDir": "/Users/y/.claude-work", "isDefault": false}], "activeAccountId": "work"}"#
        let config = try decode(json)
        XCTAssertEqual(config.accounts.count, 1)
        XCTAssertEqual(config.activeAccountId, "work")
    }
}

final class ConfigStoreRecoveryTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-config-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try? paths.ensureSupportDirs()
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    func testAMissingFileIsNotAProblem() {
        let store = ConfigStore(paths: paths)
        XCTAssertEqual(store.load(), Config())
        XCTAssertNil(store.loadProblem)
    }

    func testAnEmptyFileIsNotAProblem() {
        fm.createFile(atPath: paths.configFile, contents: Data("  \n".utf8))
        let store = ConfigStore(paths: paths)
        XCTAssertEqual(store.load(), Config())
        XCTAssertNil(store.loadProblem)
        XCTAssertFalse(fm.fileExists(atPath: paths.configFile + ".bad"))
    }

    func testAnUnreadableFileIsKeptAsideAndReported() throws {
        let broken = #"{"staleDays": 9, "accounts": [ oops"#
        fm.createFile(atPath: paths.configFile, contents: Data(broken.utf8))
        let store = ConfigStore(paths: paths)

        XCTAssertEqual(store.load(), Config())

        XCTAssertNotNil(store.loadProblem)
        XCTAssertTrue(store.loadProblem?.contains("config.json.bad") == true)
        XCTAssertEqual(try String(contentsOfFile: paths.configFile + ".bad", encoding: .utf8), broken)
        let mode = ((try? fm.attributesOfItem(atPath: paths.configFile + ".bad"))?[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o600)
    }

    func testLoadingTheSameBrokenFileTwiceKeepsOneCopy() {
        fm.createFile(atPath: paths.configFile, contents: Data("{ nope".utf8))
        let store = ConfigStore(paths: paths)
        _ = store.load()
        _ = store.load()
        XCTAssertTrue(fm.fileExists(atPath: paths.configFile + ".bad"))
        XCTAssertFalse(fm.fileExists(atPath: paths.configFile + ".bad2"))
    }

    func testADifferentBrokenFileNeverOverwritesAnOlderCopy() throws {
        fm.createFile(atPath: paths.configFile, contents: Data("{ first".utf8))
        let store = ConfigStore(paths: paths)
        _ = store.load()
        fm.createFile(atPath: paths.configFile, contents: Data("{ second".utf8))
        _ = store.load()

        XCTAssertEqual(try String(contentsOfFile: paths.configFile + ".bad", encoding: .utf8), "{ first")
        XCTAssertEqual(try String(contentsOfFile: paths.configFile + ".bad2", encoding: .utf8), "{ second")
    }

    func testAGoodFileLeavesNoProblem() {
        let store = ConfigStore(paths: paths)
        store.save(Config(staleDays: 11))
        XCTAssertEqual(store.load().staleDays, 11)
        XCTAssertNil(store.loadProblem)
    }
}
