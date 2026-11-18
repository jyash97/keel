// MemoryPauseRulesTests.swift
// Tests for "Pause agents when memory is tight": the setting and its config decoding, the enter / lift
// timing (hysteresis), Resume now, the 30 minute cap, off, the words, and the memory guard file (name,
// text, renewal, and the GuardFiles service in a throw-away folder).
import XCTest
@testable import KeelCore

final class MemoryPauseRulesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Run {
        var state = MemoryPauseState()
        var started: [TimeInterval] = []
        var ended: [(TimeInterval, MemoryPauseEnd)] = []
    }

    /// Feeds (seconds from t0, pressure) readings through the rule.
    private func run(_ readings: [(TimeInterval, Pressure)], setting: MemoryPauseSetting = .gettingTight,
                     from start: MemoryPauseState = MemoryPauseState()) -> Run {
        var result = Run()
        result.state = start
        for (offset, pressure) in readings {
            let outcome = MemoryPauseRules.step(state: result.state, setting: setting, pressure: pressure,
                                                now: t0.addingTimeInterval(offset))
            result.state = outcome.state
            if outcome.started { result.started.append(offset) }
            if let end = outcome.ended { result.ended.append((offset, end)) }
        }
        return result
    }

    // MARK: - The setting

    func testThresholds() {
        XCTAssertNil(MemoryPauseSetting.off.threshold)
        XCTAssertEqual(MemoryPauseSetting.veryTight.threshold, .critical)
        XCTAssertEqual(MemoryPauseSetting.gettingTight.threshold, .warning)
    }

    func testConfigDefaultIsOffAndAnOldFileGetsOff() throws {
        XCTAssertEqual(Config().pauseOnMemory, .off)
        XCTAssertEqual(try decode("{}").pauseOnMemory, .off)
        XCTAssertEqual(try decode(#"{"staleDays": 9}"#).pauseOnMemory, .off)
    }

    func testConfigWrongTypeOrUnknownValueIsOffAndKeepsTheOtherSettings() throws {
        let wrongType = try decode(#"{"pauseOnMemory": 3, "staleDays": 9}"#)
        XCTAssertEqual(wrongType.pauseOnMemory, .off)
        XCTAssertEqual(wrongType.staleDays, 9)
        XCTAssertEqual(try decode(#"{"pauseOnMemory": "always"}"#).pauseOnMemory, .off)
        XCTAssertEqual(try decode(#"{"pauseOnMemory": null}"#).pauseOnMemory, .off)
    }

    func testConfigReadsTheChoicesAndRoundTrips() throws {
        XCTAssertEqual(try decode(#"{"pauseOnMemory": "veryTight"}"#).pauseOnMemory, .veryTight)
        XCTAssertEqual(try decode(#"{"pauseOnMemory": "gettingTight"}"#).pauseOnMemory, .gettingTight)
        let config = Config(pauseOnMemory: .gettingTight)
        let back = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(config))
        XCTAssertEqual(back.pauseOnMemory, .gettingTight)
        XCTAssertEqual(back, config)
    }

    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    // MARK: - Entering

    func testItPausesAfterTenSecondsAtOrAboveTheLevel() {
        let r = run([(0, .normal), (5, .warning), (10, .warning), (14, .warning), (15, .warning)])
        XCTAssertEqual(r.started, [15])
        XCTAssertTrue(r.state.isPaused)
    }

    func testAFlickerShorterThanTenSecondsDoesNotPause() {
        let r = run([(0, .warning), (6, .warning), (8, .normal), (14, .warning), (18, .warning), (22, .normal)])
        XCTAssertEqual(r.started, [])
        XCTAssertFalse(r.state.isPaused)
    }

    func testVeryTightIgnoresElevated() {
        let r = run([(0, .warning), (20, .warning), (40, .warning)], setting: .veryTight)
        XCTAssertEqual(r.started, [])
        let c = run([(0, .critical), (10, .critical)], setting: .veryTight)
        XCTAssertEqual(c.started, [10])
    }

    func testGettingTightPausesAtCriticalToo() {
        XCTAssertEqual(run([(0, .critical), (10, .critical)]).started, [10])
    }

    func testItStartsOnlyOnce() {
        let r = run([(0, .warning), (10, .warning), (12, .warning), (20, .critical), (60, .critical)])
        XCTAssertEqual(r.started, [10])
    }

    // MARK: - Lifting

    func testItLiftsAfterThirtySecondsBelowTheLevel() {
        let r = run([(0, .warning), (10, .warning), (20, .normal), (49, .normal), (50, .normal)])
        XCTAssertEqual(r.started, [10])
        XCTAssertEqual(r.ended.map { $0.0 }, [50])
        XCTAssertEqual(r.ended.map { $0.1 }, [.recovered])
        XCTAssertFalse(r.state.isPaused)
    }

    func testAShortRecoveryDoesNotLift() {
        let r = run([(0, .warning), (10, .warning), (20, .normal), (35, .normal), (40, .warning), (45, .normal),
                     (70, .normal)])
        XCTAssertEqual(r.ended.count, 0)
        XCTAssertTrue(r.state.isPaused)
    }

    func testVeryTightLiftsWhenItDropsToElevatedForLongEnough() {
        let r = run([(0, .critical), (10, .critical), (20, .warning), (50, .warning)], setting: .veryTight)
        XCTAssertEqual(r.ended.map { $0.1 }, [.recovered])
    }

    func testAfterRecoveringItCanPauseAgain() {
        let r = run([(0, .warning), (10, .warning), (20, .normal), (50, .normal), (60, .warning), (70, .warning)])
        XCTAssertEqual(r.started, [10, 70])
    }

    // MARK: - Resume now

    func testManualResumeLiftsAtOnceAndHoldsOffUntilMemoryWasFineForThirtySeconds() {
        var r = run([(0, .warning), (10, .warning)])
        XCTAssertTrue(r.state.isPaused)
        let outcome = MemoryPauseRules.manualResume(state: r.state, now: t0.addingTimeInterval(12))
        XCTAssertEqual(outcome.ended, .manual)
        XCTAssertFalse(outcome.state.isPaused)
        XCTAssertTrue(outcome.state.suppressed)
        // Pressure stays high: no new pause, however long.
        r = run([(14, .warning), (30, .warning), (200, .critical)], from: outcome.state)
        XCTAssertEqual(r.started, [])
        XCTAssertFalse(r.state.isPaused)
        // Fine for 30 s once: allowed again, and then the usual 10 s of pressure pauses.
        r = run([(210, .normal), (240, .normal), (250, .warning), (260, .warning)], from: r.state)
        XCTAssertEqual(r.started, [260])
    }

    func testManualResumeAfterAShortCalmIsStillSuppressed() {
        var r = run([(0, .warning), (10, .warning)])
        r.state = MemoryPauseRules.manualResume(state: r.state, now: t0.addingTimeInterval(11)).state
        r = run([(12, .normal), (30, .normal), (31, .warning), (45, .warning)], from: r.state)
        XCTAssertEqual(r.started, [], "calm for only 18 s")
    }

    func testManualResumeWithNothingPausedDoesNothing() {
        let outcome = MemoryPauseRules.manualResume(state: MemoryPauseState(), now: t0)
        XCTAssertNil(outcome.ended)
        XCTAssertFalse(outcome.state.suppressed)
    }

    // MARK: - The 30 minute cap

    func testItNeverHoldsLongerThanThirtyMinutes() {
        let r = run([(0, .critical), (10, .critical), (1000, .critical), (1809, .critical), (1810, .critical)])
        XCTAssertEqual(r.started, [10])
        XCTAssertEqual(r.ended.map { $0.0 }, [1810])
        XCTAssertEqual(r.ended.map { $0.1 }, [.cap])
        XCTAssertFalse(r.state.isPaused)
    }

    func testAfterTheCapItDoesNotPauseAgainUntilMemoryDroppedOnce() {
        var r = run([(0, .critical), (10, .critical), (1810, .critical), (1900, .critical), (2500, .critical)])
        XCTAssertEqual(r.started, [10])
        // It drops below the level for 30 s once: allowed again.
        r = run([(2600, .normal), (2630, .normal), (2640, .critical), (2650, .critical)], from: r.state)
        XCTAssertEqual(r.started, [2650])
    }

    func testHeldSeconds() {
        let r = run([(0, .warning), (10, .warning)])
        XCTAssertEqual(MemoryPauseRules.heldSeconds(state: r.state, now: t0.addingTimeInterval(100)), 90)
        XCTAssertEqual(MemoryPauseRules.heldSeconds(state: MemoryPauseState(), now: t0), 0)
    }

    // MARK: - Off

    func testOffNeverPauses() {
        let r = run([(0, .critical), (30, .critical), (300, .critical)], setting: .off)
        XCTAssertEqual(r.started, [])
        XCTAssertEqual(r.state, MemoryPauseState())
    }

    func testTurningItOffEndsAPause() {
        var r = run([(0, .warning), (10, .warning)])
        r = run([(20, .warning)], setting: .off, from: r.state)
        XCTAssertEqual(r.ended.map { $0.1 }, [.settingOff])
        XCTAssertEqual(r.state, MemoryPauseState())
    }

    // MARK: - The words

    func testTextSaysWhatIsHappening() {
        XCTAssertEqual(MemoryPauseText.title, "Agents paused")
        XCTAssertEqual(MemoryPauseText.detail(MemoryPauseStatus(isCritical: true)),
                       "Memory is very tight. They carry on by themselves when memory frees up.")
        XCTAssertEqual(MemoryPauseText.detail(MemoryPauseStatus(isCritical: false)),
                       "Memory is getting tight. They carry on by themselves when memory frees up.")
        XCTAssertEqual(MemoryPauseText.notificationTitle, "Agents paused")
        XCTAssertNil(MemoryPauseText.held(count: 0))
        XCTAssertEqual(MemoryPauseText.held(count: 1), "1 working session is on hold.")
        XCTAssertEqual(MemoryPauseText.held(count: 3), "3 working sessions are on hold.")
        XCTAssertEqual(MemoryPauseText.notificationBody(MemoryPauseStatus(isCritical: true)),
                       "Memory is very tight. They'll carry on when memory frees up.")
        XCTAssertEqual(MemoryPauseText.choiceTitle(.veryTight), "When very tight")
        XCTAssertEqual(MemoryPauseText.choiceTitle(.gettingTight), "As soon as it gets tight")
    }

    func testTheReasonSurvivesTheGuardFileSanitiser() {
        for critical in [true, false] {
            let reason = MemoryPauseText.reason(MemoryPauseStatus(isCritical: critical))
            XCTAssertEqual(GuardFileRules.sanitizedReason(reason), reason)
        }
    }
}

// MARK: - The memory guard file

final class MemoryGuardFileTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-memory-guard-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func read(_ name: String) -> String? {
        fm.contents(atPath: paths.guardDir + "/" + name).map { String(decoding: $0, as: UTF8.self) }
    }

    func testTheMemoryFileHasTheSameTwoLinesAsOtherGuardFiles() {
        let expiry = GuardFileRules.memoryExpiry(now: now)
        XCTAssertEqual(expiry.timeIntervalSince(now), 120)
        let text = GuardFileRules.fileText(expiry: expiry, reason: "Keel is holding agents while memory is very tight.")
        XCTAssertEqual(text, "1800000120\nKeel is holding agents while memory is very tight.\n")
        XCTAssertEqual(GuardFileRules.memoryFileName, "memory")
    }

    func testTheMemoryFileNameCannotBeAPauseTarget() {
        // Pause files all have a prefix (claude-, codex-, session-); the memory file has none.
        XCTAssertFalse(["claude-", "codex-", "session-"].contains { GuardFileRules.memoryFileName.hasPrefix($0) })
        XCTAssertNotEqual(GuardFileRules.fileName(for: .conversation(.claude, "memory")), "memory")
    }

    func testRenewalHappensOnlyWhenLessThanNinetySecondsRemain() {
        let existing = (expiry: now.addingTimeInterval(120), reason: "x")
        XCTAssertFalse(GuardFileRules.memoryNeedsWrite(existing: existing, desiredReason: "x", now: now.addingTimeInterval(20)))
        XCTAssertTrue(GuardFileRules.memoryNeedsWrite(existing: existing, desiredReason: "x", now: now.addingTimeInterval(31)))
        XCTAssertTrue(GuardFileRules.memoryNeedsWrite(existing: existing, desiredReason: "y", now: now))
        XCTAssertTrue(GuardFileRules.memoryNeedsWrite(existing: nil, desiredReason: "x", now: now))
    }

    func testSyncMemoryWritesRenewsAndRemovesTheFile() {
        let files = GuardFiles(paths: paths)
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now)
        XCTAssertEqual(files.currentNames(), ["memory"])
        XCTAssertEqual(read("memory"), "1800000120\nKeel is holding agents while memory is very tight.\n")
        // Mode 0600.
        let mode = (try? fm.attributesOfItem(atPath: paths.guardDir + "/memory"))?[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)
        // A tick later nothing needs writing; 40 s later the expiry is moved.
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now.addingTimeInterval(15))
        XCTAssertEqual(read("memory")?.hasPrefix("1800000120\n"), true)
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now.addingTimeInterval(40))
        XCTAssertEqual(read("memory")?.hasPrefix("1800000160\n"), true)
        files.syncMemory(reason: nil, now: now.addingTimeInterval(41))
        XCTAssertEqual(files.currentNames(), [])
    }

    func testPauseSyncNeverTouchesTheMemoryFile() {
        let files = GuardFiles(paths: paths)
        files.syncMemory(reason: "Keel is holding agents while memory is getting tight.", now: now)
        files.sync([], now: now)
        XCTAssertEqual(files.currentNames(), ["memory"])
        let pause = LimitPause(target: .claudeProfile("/Users/me/.claude"), provider: .claude, kind: .weekly,
                               value: 93, threshold: 90, resetsAt: nil, tripped: [], title: "Claude",
                               detail: "Weekly at 93%", reason: "Weekly limit.", notifyKey: "k")
        files.sync([pause], now: now)
        XCTAssertEqual(files.currentNames().sorted(), ["claude-_sUsers_sme_s.claude", "memory"])
        files.sync([], now: now)
        XCTAssertEqual(files.currentNames(), ["memory"])
    }

    func testAMemoryFileThatCannotBeWrittenIsTriedAgainAtTheNextTick() throws {
        // A full or read-only disk, simulated with a plain file where the guard folder should be: every write fails.
        try paths.ensureSupportDirs()
        XCTAssertTrue(fm.createFile(atPath: paths.guardDir, contents: Data("x".utf8)))
        let files = GuardFiles(paths: paths)
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now)     // no crash, no throw
        // Lifting a hold that was never written touches nothing (there is nothing of ours to delete).
        files.syncMemory(reason: nil, now: now.addingTimeInterval(5))
        // Held again; still failing.
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now.addingTimeInterval(10))
        // The disk recovers: the very next tick writes the file, with a fresh expiry.
        try fm.removeItem(atPath: paths.guardDir)
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now.addingTimeInterval(15))
        XCTAssertEqual(read("memory"), "1800000135\nKeel is holding agents while memory is very tight.\n")
        // No hidden temp file is left behind.
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: paths.guardDir), ["memory"])
    }

    func testRemoveAllAndRemoveEverythingTakeTheMemoryFileToo() {
        let files = GuardFiles(paths: paths)
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now)
        files.removeAll()
        XCTAssertEqual(files.currentNames(), [])
        // Written again after removeAll (the service forgot the old write).
        files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: now.addingTimeInterval(1))
        XCTAssertEqual(files.currentNames(), ["memory"])
        files.removeEverything()
        XCTAssertFalse(fm.fileExists(atPath: paths.guardDir))
    }
}
