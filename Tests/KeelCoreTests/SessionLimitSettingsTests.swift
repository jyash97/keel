// SessionLimitSettingsTests.swift
// Tests for the Session limits settings (defaults, tolerant decoding, Config round trip), the saved
// resume state, and the notification rules.
import XCTest
@testable import KeelCore

final class SessionLimitSettingsTests: XCTestCase {
    private func decode(_ json: String) throws -> SessionLimitSettings {
        try JSONDecoder().decode(SessionLimitSettings.self, from: Data(json.utf8))
    }

    func testDefaultsAreOffAndSafe() {
        let d = SessionLimitSettings()
        XCTAssertFalse(d.enabled)
        XCTAssertEqual(d.fiveHourPercent, 90)
        XCTAssertEqual(d.weeklyPercent, 90)
        XCTAssertEqual(d.claudeBudgetUSD, 0)
        XCTAssertEqual(d.codexBudgetTokens, 0)
        XCTAssertFalse(d.watchesAnything)
    }

    func testEmptyObjectGivesDefaults() throws {
        XCTAssertEqual(try decode("{}"), SessionLimitSettings())
    }

    func testWrongTypesFallBackToTheDefault() throws {
        let s = try decode(#"{"enabled":"yes","fiveHourPercent":"high","claudeBudgetUSD":5,"codexBudgetTokens":null}"#)
        XCTAssertFalse(s.enabled)
        XCTAssertEqual(s.fiveHourPercent, 90)
        XCTAssertEqual(s.claudeBudgetUSD, 5)
        XCTAssertEqual(s.codexBudgetTokens, 0)
    }

    func testNumbersSnapToTheNearestChoiceAndZeroStaysOff() throws {
        let s = try decode(#"{"enabled":true,"fiveHourPercent":88,"weeklyPercent":0,"claudeBudgetUSD":7,"codexBudgetTokens":3000000}"#)
        XCTAssertEqual(s.fiveHourPercent, 90)
        XCTAssertEqual(s.weeklyPercent, 0)
        XCTAssertEqual(s.claudeBudgetUSD, 5)
        XCTAssertEqual(s.codexBudgetTokens, 2_000_000)
        XCTAssertEqual(SessionLimitSettings.snap(-4, to: [1, 2]), 0)
        XCTAssertEqual(SessionLimitSettings.snap(1, to: SessionLimitSettings.percentChoices), 80)
    }

    func testWatchesAnythingNeedsTheSwitchAndATrigger() {
        XCTAssertTrue(SessionLimitSettings(enabled: true).watchesAnything)
        XCTAssertFalse(SessionLimitSettings(enabled: true, fiveHourPercent: 0, weeklyPercent: 0).watchesAnything)
        XCTAssertTrue(SessionLimitSettings(enabled: true, fiveHourPercent: 0, weeklyPercent: 0, claudeBudgetUSD: 5).watchesAnything)
        XCTAssertFalse(SessionLimitSettings(enabled: false, claudeBudgetUSD: 5).watchesAnything)
    }

    func testTheNearLimitPresetIsNinetyNinetyAndNoBudgets() {
        XCTAssertTrue(SessionLimitSettings().isNearLimitPreset)
        XCTAssertTrue(SessionLimitSettings(enabled: true).isNearLimitPreset)
        XCTAssertFalse(SessionLimitSettings(fiveHourPercent: 80).isNearLimitPreset)
        XCTAssertFalse(SessionLimitSettings(weeklyPercent: 0).isNearLimitPreset)
        XCTAssertFalse(SessionLimitSettings(claudeBudgetUSD: 5).isNearLimitPreset)
        XCTAssertFalse(SessionLimitSettings(codexBudgetTokens: 1_000_000).isNearLimitPreset)
    }

    func testApplyingThePresetKeepsTheSwitchAndClearsTheBudgets() {
        var custom = SessionLimitSettings(enabled: true, fiveHourPercent: 80, weeklyPercent: 0,
                                          claudeBudgetUSD: 20, codexBudgetTokens: 5_000_000)
        custom.applyNearLimitPreset()
        XCTAssertTrue(custom.enabled)
        XCTAssertTrue(custom.isNearLimitPreset)
        var off = SessionLimitSettings(enabled: false, fiveHourPercent: 95)
        off.applyNearLimitPreset()
        XCTAssertFalse(off.enabled)
        XCTAssertEqual(off.fiveHourPercent, 90)
    }

    func testRoundTrip() throws {
        let s = SessionLimitSettings(enabled: true, fiveHourPercent: 80, weeklyPercent: 95, claudeBudgetUSD: 20,
                                     codexBudgetTokens: 5_000_000)
        let back = try JSONDecoder().decode(SessionLimitSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testAnOlderConfigFileLoadsWithTheFeatureOff() throws {
        // A config.json written by v0.6.x has no "sessionLimits" key.
        let config = try JSONDecoder().decode(Config.self, from: Data(#"{"staleDays":14}"#.utf8))
        XCTAssertEqual(config.sessionLimits, SessionLimitSettings())
        XCTAssertFalse(config.sessionLimits.enabled)
    }

    func testAConfigWithABrokenSessionLimitsKeyStillLoads() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(#"{"sessionLimits":"nonsense"}"#.utf8))
        XCTAssertEqual(config.sessionLimits, SessionLimitSettings())
    }

    func testConfigRoundTripKeepsTheSettings() throws {
        var config = Config()
        config.sessionLimits = SessionLimitSettings(enabled: true, fiveHourPercent: 85, weeklyPercent: 0,
                                                    claudeBudgetUSD: 10, codexBudgetTokens: 1_000_000)
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(back.sessionLimits, config.sessionLimits)
    }
}

final class SessionLimitStoreTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "tend-test-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testResumesRoundTrip() {
        let store = SessionLimitStore(defaults: defaults)
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        var state = ResumeState()
        state.windows["claude:/Users/me/.claude|fiveHour"] = WindowResume(until: when.addingTimeInterval(3_600), at: when)
        state.windows["codex:/Users/me/.codex|weekly"] = WindowResume(until: nil, at: when)
        state.windows["codex:/Users/me/.codex-work|fiveHour"] = WindowResume(until: nil, at: when, threshold: 90)
        state.sessions["session:claude:abc"] = when
        store.saveResumes(state)
        XCTAssertEqual(store.loadResumes(), state)
    }

    func testSavingAnEmptyStateClearsTheKey() {
        let store = SessionLimitStore(defaults: defaults)
        store.saveResumes(ResumeState(windows: ["a|fiveHour": WindowResume(until: nil, at: Date())], sessions: [:]))
        store.saveResumes(.empty)
        XCTAssertNil(defaults.data(forKey: SessionLimitStore.resumesKey))
        XCTAssertEqual(store.loadResumes(), .empty)
    }

    func testGarbageLoadsAsEmpty() {
        defaults.set(Data("not json".utf8), forKey: SessionLimitStore.resumesKey)
        XCTAssertEqual(SessionLimitStore(defaults: defaults).loadResumes(), .empty)
        XCTAssertEqual(SessionLimitStore.decodeResumes(nil), .empty)
    }

    func testOneBadRecordIsDroppedAlone() {
        let json = #"{"windows":{"good|fiveHour":{"until":1000,"at":900},"bad|weekly":{"until":"soon"}},"sessions":{"s1":5,"s2":"x"}}"#
        let state = SessionLimitStore.decodeResumes(Data(json.utf8))
        XCTAssertEqual(Array(state.windows.keys), ["good|fiveHour"])
        XCTAssertEqual(Array(state.sessions.keys), ["s1"])
    }

    func testGuardedFoldersRoundTripAndJunkIsDropped() {
        let store = SessionLimitStore(defaults: defaults)
        store.saveGuarded(["claude:/Users/me/.claude", "codex:/Users/me/.codex"])
        XCTAssertEqual(store.loadGuarded(), ["claude:/Users/me/.claude", "codex:/Users/me/.codex"])
        defaults.set(["claude:/ok", 5, "nonsense", "codex:relative"] as [Any], forKey: SessionLimitStore.guardedKey)
        XCTAssertEqual(store.loadGuarded(), ["claude:/ok"])
        store.saveGuarded([])
        XCTAssertNil(defaults.array(forKey: SessionLimitStore.guardedKey))
        XCTAssertTrue(store.loadGuarded().isEmpty)
    }

    func testNotifiedRoundTripAndGarbage() {
        let store = SessionLimitStore(defaults: defaults)
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        store.saveNotified(["claude:/c|fiveHour|123": when])
        XCTAssertEqual(store.loadNotified(), ["claude:/c|fiveHour|123": when])
        defaults.set(["k": "text"], forKey: SessionLimitStore.notifiedKey)
        XCTAssertTrue(store.loadNotified().isEmpty)
    }
}

final class SessionLimitNoticesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func pause(_ key: String, _ target: PauseTarget = .claudeProfile("/c")) -> LimitPause {
        LimitPause(target: target, provider: target.provider, kind: .fiveHour, value: 95, threshold: 90,
                   resetsAt: nil, tripped: [], title: "Claude Code", detail: "5-hour limit 95%",
                   reason: "Keel paused Claude Code: the 5-hour limit is at 95%. Resume in Keel.", notifyKey: key)
    }

    func testOnlyNewKeysAreFresh() {
        let announced = ["a": now]
        let fresh = SessionLimitNotices.fresh([pause("a"), pause("b")], announced: announced)
        XCTAssertEqual(fresh.map { $0.notifyKey }, ["b"])
    }

    func testMarkingKeepsADayAndDropsOlder() {
        let old = now.addingTimeInterval(-90_000)
        let next = SessionLimitNotices.marking(["old": old, "recent": now.addingTimeInterval(-60)],
                                               pauses: [pause("new")], active: [pause("new")], now: now)
        XCTAssertNil(next["old"])
        XCTAssertNotNil(next["recent"])
        XCTAssertEqual(next["new"], now)
    }

    func testAKeyThatStillHoldsIsNeverForgotten() {
        // Announced 30 hours ago and still paused: another pause being announced must not drop it
        // (it would be announced again on the next tick).
        let thirtyHours = now.addingTimeInterval(-30 * 3600)
        let next = SessionLimitNotices.marking(["held": thirtyHours, "gone": thirtyHours], pauses: [pause("other")],
                                               active: [pause("held"), pause("other")], now: now)
        XCTAssertEqual(next["held"], thirtyHours)
        XCTAssertNil(next["gone"])
        XCTAssertTrue(SessionLimitNotices.fresh([pause("held")], announced: next).isEmpty)
    }

    func testTextAndId() {
        let p = pause("k", .codexHome("/Users/me/.codex"))
        XCTAssertEqual(SessionLimitNotices.notificationId(for: p), "limitpause:codex:/Users/me/.codex")
        XCTAssertEqual(SessionLimitNotices.body(for: p), p.reason)
        // Codex only obeys a hook the user trusted, so Keel does not claim it paused it.
        XCTAssertEqual(SessionLimitNotices.title(for: p), "Keel asked Codex to pause")
        XCTAssertEqual(SessionLimitNotices.title(for: pause("k")), "Claude Code paused by Keel")
        // Two or more accounts: the account is named as in every notification.
        XCTAssertEqual(SessionLimitNotices.title(for: pause("k"), accountLabel: "Work", accountCount: 2),
                       "Claude \u{00B7} Work paused by Keel")
        XCTAssertEqual(SessionLimitNotices.title(for: p, accountLabel: "Work", accountCount: 2),
                       "Keel asked Codex \u{00B7} Work to pause")
        XCTAssertEqual(SessionLimitNotices.title(for: pause("k"), accountLabel: "Work", accountCount: 1),
                       "Claude Code paused by Keel", "one account: no account name")
    }

    func testCodexFolders() {
        let accounts = [
            Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/h/.claude", codexHome: nil, isDefault: true),
            Account(id: "work", label: "Work", colorIndex: 1, claudeDir: "/h/.claude-work", codexHome: "/h/.codex-work/", isDefault: false),
            Account(id: "two", label: "Two", colorIndex: 2, claudeDir: "/h/.claude-two", codexHome: "/h/.codex-work", isDefault: false)
        ]
        XCTAssertEqual(GuardTargets.codexFolders(accounts: accounts, defaultHome: "/h/.codex", defaultExists: true),
                       ["/h/.codex", "/h/.codex-work"])
        XCTAssertEqual(GuardTargets.codexFolders(accounts: accounts, defaultHome: "/h/.codex", defaultExists: false),
                       ["/h/.codex-work"])
        XCTAssertEqual(GuardTargets.codexFolders(accounts: [], defaultHome: "/h/.codex", defaultExists: false), [])
        // "//" in a path is the same folder: one guard target, not two.
        let doubled = accounts + [Account(id: "three", label: "Three", colorIndex: 3, claudeDir: "/h/.claude-three",
                                          codexHome: "/h//.codex-work", isDefault: false)]
        XCTAssertEqual(GuardTargets.codexFolders(accounts: doubled, defaultHome: "/h/.codex", defaultExists: true),
                       ["/h/.codex", "/h/.codex-work"])
    }
}
