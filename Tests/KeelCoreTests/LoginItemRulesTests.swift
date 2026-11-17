// LoginItemRulesTests.swift
// Unit tests for LoginItemRules (where the app runs, what to repair at launch, when the fallback is
// needed, the launch agent text), LoginAgentFile (on a temporary home) and the Config fields behind
// "Open at login".
import XCTest
@testable import KeelCore

final class LoginItemRulesTests: XCTestCase {
    private let home = "/Users/yash"
    private let translocatedPath = "/private/var/folders/ab/cd1234/T/AppTranslocation/6B1F2A3C-0000-4000-8000-ABCDEF012345/d/Keel.app"

    // MARK: - Location

    func testTranslocatedPathIsRecognised() {
        XCTAssertTrue(LoginItemRules.isTranslocated(path: translocatedPath))
        XCTAssertFalse(LoginItemRules.isTranslocated(path: "/Applications/Keel.app"))
        XCTAssertFalse(LoginItemRules.isTranslocated(path: "/Users/yash/Downloads/Keel.app"))
    }

    func testApplicationsFolders() {
        XCTAssertTrue(LoginItemRules.isInApplications(path: "/Applications/Keel.app", home: home))
        XCTAssertTrue(LoginItemRules.isInApplications(path: "/Applications/Utilities/Keel.app", home: home))
        XCTAssertTrue(LoginItemRules.isInApplications(path: "/Users/yash/Applications/Keel.app", home: home))
        XCTAssertFalse(LoginItemRules.isInApplications(path: "/Users/yash/Downloads/Keel.app", home: home))
        XCTAssertFalse(LoginItemRules.isInApplications(path: "/Users/other/Applications/Keel.app", home: home))
        // A folder that only starts with the same letters is not Applications.
        XCTAssertFalse(LoginItemRules.isInApplications(path: "/ApplicationsOld/Keel.app", home: home))
    }

    func testLocationValues() {
        XCTAssertEqual(LoginItemRules.location(bundlePath: "/Applications/Keel.app", home: home), .applications)
        XCTAssertEqual(LoginItemRules.location(bundlePath: "/Applications/Keel.app/", home: home), .applications)
        XCTAssertEqual(LoginItemRules.location(bundlePath: "/Users/yash/Applications/Keel.app", home: home), .applications)
        XCTAssertEqual(LoginItemRules.location(bundlePath: "/Users/yash/Downloads/Keel.app", home: home), .elsewhere)
        XCTAssertEqual(LoginItemRules.location(bundlePath: "/Users/yash/tend/build/Keel.app", home: home), .elsewhere)
        XCTAssertEqual(LoginItemRules.location(bundlePath: translocatedPath, home: home), .translocated)
        XCTAssertEqual(LoginItemRules.location(bundlePath: "/Users/yash/tend/.build/debug", home: home), .notAnApp)
    }

    func testTranslocatedWinsOverEverythingElse() {
        // Even a path that also sits under a user's Applications folder is not trusted when translocated.
        let path = "/Users/yash/Applications/AppTranslocation/X/d/Keel.app"
        XCTAssertEqual(LoginItemRules.location(bundlePath: path, home: home), .translocated)
    }

    func testWhoNeedsAMoveAndWhoMayRegister() {
        XCTAssertTrue(LoginItemRules.needsMove(.translocated))
        XCTAssertTrue(LoginItemRules.needsMove(.elsewhere))
        XCTAssertFalse(LoginItemRules.needsMove(.applications))
        XCTAssertFalse(LoginItemRules.needsMove(.notAnApp))
        XCTAssertTrue(LoginItemRules.canRegister(.applications))
        XCTAssertTrue(LoginItemRules.canRegister(.elsewhere))
        XCTAssertFalse(LoginItemRules.canRegister(.translocated))
        XCTAssertFalse(LoginItemRules.canRegister(.notAnApp))
    }

    func testNotesFollowTheLocation() {
        XCTAssertEqual(LoginItemText.placeNote(for: .translocated), LoginItemText.translocated)
        XCTAssertEqual(LoginItemText.placeNote(for: .elsewhere), LoginItemText.elsewhere)
        XCTAssertNil(LoginItemText.placeNote(for: .applications))
        XCTAssertNil(LoginItemText.placeNote(for: .notAnApp))
        XCTAssertTrue(LoginItemText.translocated.contains("temporary location"))
    }

    // MARK: - Fallback decision

    func testFallbackOnlyWhenTheSystemDidNotTakeTheItem() {
        XCTAssertTrue(LoginItemRules.needsFallback(after: .notFound, location: .applications))
        XCTAssertTrue(LoginItemRules.needsFallback(after: .notRegistered, location: .applications))
        XCTAssertTrue(LoginItemRules.needsFallback(after: .notRegistered, location: .elsewhere))
        XCTAssertFalse(LoginItemRules.needsFallback(after: .enabled, location: .applications))
        // Waiting for approval is the user's decision; the fallback must not go around it.
        XCTAssertFalse(LoginItemRules.needsFallback(after: .requiresApproval, location: .applications))
    }

    func testNoFallbackWhenTranslocatedOrNotAnApp() {
        XCTAssertFalse(LoginItemRules.needsFallback(after: .notFound, location: .translocated))
        XCTAssertFalse(LoginItemRules.needsFallback(after: .notRegistered, location: .notAnApp))
    }

    // MARK: - Self-heal at launch

    private func heal(intent: Bool, _ status: LoginItemSystemStatus, stored: String?,
                      current: String = "/Applications/Keel.app",
                      location: LoginItemLocation = .applications,
                      storedStamp: String? = nil, currentStamp: String? = nil) -> LoginItemHeal {
        LoginItemRules.selfHeal(intent: intent, status: status, storedPath: stored, currentPath: current, location: location,
                                storedStamp: storedStamp, currentStamp: currentStamp)
    }

    func testRegistersAgainWhenTheSystemLostIt() {
        XCTAssertEqual(heal(intent: true, .notRegistered, stored: "/Applications/Keel.app"), .register)
        XCTAssertEqual(heal(intent: true, .notFound, stored: nil), .register)
    }

    func testDoesNothingWithoutIntentWhenNothingIsRegistered() {
        XCTAssertEqual(heal(intent: false, .notRegistered, stored: nil), .nothing)
        XCTAssertEqual(heal(intent: false, .notFound, stored: "/Applications/Keel.app"), .nothing)
    }

    func testEnabledAtTheSamePathIsLeftAlone() {
        XCTAssertEqual(heal(intent: true, .enabled, stored: "/Applications/Keel.app"), .nothing)
    }

    func testEnabledAtAnotherPathIsRepointed() {
        XCTAssertEqual(heal(intent: true, .enabled, stored: "/Users/yash/Downloads/Keel.app"), .reregister)
        XCTAssertEqual(heal(intent: true, .enabled, stored: nil), .reregister)
    }

    func testEnabledByTheOlderVersionWithNoRecordIsRepointedOnce() {
        XCTAssertEqual(heal(intent: false, .enabled, stored: nil), .reregister)
        // Once a path is stored, an "enabled" that the user did not ask for in Keel is left alone.
        XCTAssertEqual(heal(intent: false, .enabled, stored: "/Applications/Keel.app"), .nothing)
    }

    func testWaitingForApprovalIsNeverOverridden() {
        XCTAssertEqual(heal(intent: true, .requiresApproval, stored: "/Applications/Keel.app"), .nothing)
        XCTAssertEqual(heal(intent: true, .requiresApproval, stored: nil), .nothing)
    }

    func testTranslocatedAndBareExecutableAreNeverTouched() {
        XCTAssertEqual(heal(intent: true, .notRegistered, stored: nil, current: translocatedPath, location: .translocated), .nothing)
        XCTAssertEqual(heal(intent: true, .enabled, stored: "/Applications/Keel.app", current: translocatedPath, location: .translocated), .nothing)
        XCTAssertEqual(heal(intent: true, .notFound, stored: nil, current: "/x/.build/debug", location: .notAnApp), .nothing)
    }

    // MARK: - Build stamp (a rebuilt or replaced app at the same path)

    private let app = "/Applications/Keel.app"

    func testBuildStampNamesVersionSecondsAndSize() {
        let date = Date(timeIntervalSince1970: 1_790_000_000.75)
        XCTAssertEqual(LoginItemRules.buildStamp(version: "1", modified: date, size: 4096), "1|1790000000|4096")
        XCTAssertEqual(LoginItemRules.buildStamp(version: nil, modified: date, size: 4096), "-|1790000000|4096")
        XCTAssertNil(LoginItemRules.buildStamp(version: "1", modified: nil, size: 4096))
        XCTAssertNil(LoginItemRules.buildStamp(version: "1", modified: date, size: nil))
    }

    func testSameBuildAtTheSamePathIsLeftAlone() {
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, storedStamp: "1|10|5", currentStamp: "1|10|5"), .nothing)
    }

    func testNewBuildAtTheSamePathRegistersOnceMore() {
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, storedStamp: "1|10|5", currentStamp: "1|20|5"), .reregister)
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, storedStamp: "1|10|5", currentStamp: "1|10|6"), .reregister)
        // A path stored before stamps existed: one repair, then the stamp is stored.
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, storedStamp: nil, currentStamp: "1|10|5"), .reregister)
    }

    func testUnknownCurrentBuildNeverCausesARepair() {
        // The executable could not be read: no stamp to compare, so no repair (and no repeat at every launch).
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, storedStamp: "1|10|5", currentStamp: nil), .nothing)
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, storedStamp: nil, currentStamp: nil), .nothing)
    }

    func testStampDoesNotOverrideTheOtherRules() {
        // No wish, approval pending, translocated: a new build changes nothing.
        XCTAssertEqual(heal(intent: false, .enabled, stored: app, storedStamp: "a", currentStamp: "b"), .nothing)
        XCTAssertEqual(heal(intent: true, .requiresApproval, stored: app, storedStamp: "a", currentStamp: "b"), .nothing)
        XCTAssertEqual(heal(intent: true, .enabled, stored: app, current: translocatedPath, location: .translocated,
                            storedStamp: "a", currentStamp: "b"), .nothing)
        // Lost record: a plain register, whatever the stamp.
        XCTAssertEqual(heal(intent: true, .notRegistered, stored: app, storedStamp: "a", currentStamp: "b"), .register)
    }

    // MARK: - The launch agent file

    func testAgentPlistHasTheFourKeys() throws {
        let data = try LoginItemRules.agentPlistData(bundlePath: "/Applications/Keel.app")
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let plist = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual(plist["Label"] as? String, "app.keel.mac.login")
        XCTAssertEqual(plist["ProgramArguments"] as? [String], ["/usr/bin/open", "-a", "/Applications/Keel.app"])
        XCTAssertEqual(plist["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(plist["LimitLoadToSessionType"] as? String, "Aqua")
        XCTAssertEqual(plist.count, 4)
    }

    func testAgentPlistKeepsSpacesAndSpecialCharactersInThePath() throws {
        let path = "/Users/yash/My Apps/Keel & Co.app"
        let data = try LoginItemRules.agentPlistData(bundlePath: path)
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let plist = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual((plist["ProgramArguments"] as? [String])?.last, path)
    }

    private func temporaryHome() throws -> String {
        let dir = NSTemporaryDirectory() + "keel-login-test-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: dir) }
        return dir
    }

    func testAgentFileIsNamedAfterTheLabelInLaunchAgents() {
        let paths = Paths(home: "/Users/yash")
        XCTAssertEqual(paths.loginAgentFile, "/Users/yash/Library/LaunchAgents/app.keel.mac.login.plist")
    }

    func testInstallWritesTheFileAndCreatesTheFolder() throws {
        let home = try temporaryHome()
        let file = LoginAgentFile(paths: Paths(home: home))
        XCTAssertFalse(file.isInstalled)
        try file.install(bundlePath: "/Applications/Keel.app")
        XCTAssertTrue(file.isInstalled)
        let data = try XCTUnwrap(FileManager.default.contents(atPath: file.path))
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let plist = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual(plist["Label"] as? String, LoginItemRules.agentLabel)
    }

    func testInstallAgainReplacesThePath() throws {
        let home = try temporaryHome()
        let file = LoginAgentFile(paths: Paths(home: home))
        try file.install(bundlePath: "/Users/yash/Downloads/Keel.app")
        try file.install(bundlePath: "/Applications/Keel.app")
        let data = try XCTUnwrap(FileManager.default.contents(atPath: file.path))
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let plist = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual((plist["ProgramArguments"] as? [String])?.last, "/Applications/Keel.app")
    }

    func testRemoveDeletesTheFileAndIsQuietWhenItIsGone() throws {
        let home = try temporaryHome()
        let file = LoginAgentFile(paths: Paths(home: home))
        try file.install(bundlePath: "/Applications/Keel.app")
        try file.remove()
        XCTAssertFalse(file.isInstalled)
        XCTAssertNoThrow(try file.remove())
    }

    // MARK: - Config

    func testConfigDefaultsForOpenAtLogin() {
        let config = Config()
        XCTAssertFalse(config.openAtLogin)
        XCTAssertNil(config.loginItemPath)
    }

    func testOlderConfigFileGetsTheDefaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        XCTAssertFalse(config.openAtLogin)
        XCTAssertNil(config.loginItemPath)
    }

    func testWrongTypedValuesFallBack() throws {
        let json = #"{"openAtLogin":"yes","loginItemPath":42}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        XCTAssertFalse(config.openAtLogin)
        XCTAssertNil(config.loginItemPath)
    }

    func testOlderAndWrongTypedStampFallsBackToNil() throws {
        XCTAssertNil(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).loginItemStamp)
        XCTAssertNil(try JSONDecoder().decode(Config.self, from: Data(#"{"loginItemStamp":7}"#.utf8)).loginItemStamp)
    }

    func testOpenAtLoginRoundTrips() throws {
        let original = Config(openAtLogin: true, loginItemPath: "/Applications/Keel.app", loginItemStamp: "1|10|5")
        let data = try JSONEncoder().encode(original)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(back, original)
        XCTAssertTrue(back.openAtLogin)
        XCTAssertEqual(back.loginItemPath, "/Applications/Keel.app")
        XCTAssertEqual(back.loginItemStamp, "1|10|5")
    }
}
