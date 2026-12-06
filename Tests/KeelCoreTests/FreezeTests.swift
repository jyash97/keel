// FreezeTests.swift
// Tests for "Also freeze running commands": which processes are chosen (descendants of working sessions only,
// never the agent, MCP servers, Keel's scripts, other users' processes, apps, system programs or a process
// without a start time), the timing (only at Critical, 90 s cap, 30 s rest, continue after 10 s below
// Critical), the record file and the launch-time recovery (only identities that still match), the watchdog
// line, the Config switch, and one real test that freezes and continues a `sleep` child.
import XCTest
@testable import KeelCore

// MARK: - Selection

final class FreezeRulesTests: XCTestCase {
    private let me: UInt32 = 501
    private let keel: Int32 = 999

    private func proc(_ pid: Int32, _ ppid: Int32, start: UInt64? = 100, uid: UInt32 = 501, name: String = "cmd",
                      path: String = "/usr/bin/cmd", kind: ProcKind = .other, keelScript: Bool = false,
                      zombie: Bool = false, stopped: Bool = false) -> FreezeProc {
        FreezeProc(pid: pid, ppid: ppid, startSec: start, uid: uid, name: name, path: path, kind: kind,
                   isKeelScript: keelScript, isZombie: zombie, isStopped: stopped)
    }

    private let session = ProcKey(pid: 10, startSec: 5)

    private func agent(_ pid: Int32 = 10, kind: ProcKind = .claudeCode) -> FreezeProc {
        proc(pid, 1, start: 5, name: "claude", path: "/Users/me/.local/bin/claude", kind: kind)
    }

    private func chosen(_ procs: [FreezeProc], sessions: [ProcKey]? = nil, frozen: Set<ProcKey> = []) -> [Int32] {
        FreezeRules.select(procs: procs, sessions: sessions ?? [session], myUid: me, ownPid: keel,
                           alreadyFrozen: frozen).map { $0.pid }
    }

    func testChoosesChildrenAndGrandchildrenButNothingElse() {
        let procs = [agent(), proc(11, 10), proc(12, 11), proc(13, 12), proc(20, 1), proc(21, 20)]
        XCTAssertEqual(Set(chosen(procs)), [11, 12, 13])
    }

    func testNeverTheAgentItself() {
        let procs = [agent(), proc(11, 10)]
        XCTAssertFalse(chosen(procs).contains(10))
    }

    func testAnAgentBelowTheSessionIsSkippedButItsCommandsAreFrozen() {
        // An npm-installed Codex: node wrapper (the session) -> native codex -> the commands.
        let procs = [agent(kind: .codex), proc(11, 10, name: "codex", kind: .codex), proc(12, 11), proc(13, 12)]
        XCTAssertEqual(Set(chosen(procs)), [12, 13])
    }

    func testMcpServersAndEverythingBelowThemAreLeftAlone() {
        let procs = [agent(), proc(11, 10, name: "node", kind: .mcp), proc(12, 11, name: "node"),
                     proc(13, 12), proc(14, 10)]
        XCTAssertEqual(chosen(procs), [14])
    }

    func testKeelScriptsAndWhatTheyStartedAreLeftAlone() {
        // keel-guard.sh waits with `sleep 2`: neither the script nor the sleep may be frozen.
        let procs = [agent(), proc(11, 10, name: "sh", path: "/bin/sh", keelScript: true),
                     proc(12, 11, name: "sleep", path: "/bin/sleep"), proc(13, 10, name: "make", path: "/usr/bin/make")]
        XCTAssertEqual(chosen(procs), [13])
    }

    func testOtherUsersProcessesAndTheirChildrenAreLeftAlone() {
        let procs = [agent(), proc(11, 10, uid: 0, name: "sudo"), proc(12, 11), proc(13, 10)]
        XCTAssertEqual(chosen(procs), [13])
    }

    func testKeelItselfIsNeverFrozen() {
        let procs = [agent(), proc(keel, 10, name: "Keel"), proc(1000, keel), proc(13, 10)]
        XCTAssertEqual(chosen(procs), [13])
    }

    func testAProcessWithoutAStartTimeIsNotFrozenButItsChildrenAre() {
        let procs = [agent(), proc(11, 10, start: nil), proc(12, 11)]
        XCTAssertEqual(chosen(procs), [12])
    }

    func testZombiesStoppedProcessesAppsAndSystemProgramsAreSkipped() {
        let procs = [agent(),
                     proc(11, 10, zombie: true),
                     proc(12, 10, stopped: true),
                     proc(13, 10, path: "/Applications/Foo.app/Contents/MacOS/Foo"),
                     proc(14, 10, path: "/usr/libexec/something"),
                     proc(15, 10, path: "/System/Library/CoreServices/x"),
                     proc(16, 10, name: "make", path: "/usr/bin/make"),
                     proc(17, 10, name: "sh", path: "/bin/sh")]
        XCTAssertEqual(Set(chosen(procs)), [16, 17])
    }

    func testAnAppAndItsChildrenAreLeftAlone() {
        let procs = [agent(), proc(11, 10, path: "/Applications/Foo.app/Contents/MacOS/Foo"), proc(12, 11)]
        XCTAssertEqual(chosen(procs), [])
    }

    func testASessionWhosePidWasReusedIsSkipped() {
        let procs = [agent(), proc(11, 10)]
        XCTAssertEqual(chosen(procs, sessions: [ProcKey(pid: 10, startSec: 6)]), [])
        XCTAssertEqual(chosen(procs, sessions: [ProcKey(pid: 77, startSec: 5)]), [])
    }

    func testAlreadyFrozenAreNotChosenAgainButTheirChildrenAre() {
        let procs = [agent(), proc(11, 10, stopped: true), proc(12, 11)]
        XCTAssertEqual(chosen(procs, frozen: [ProcKey(pid: 11, startSec: 100)]), [12])
    }

    func testTwoSessionsAndAnOldestFirstOrder() {
        let second = ProcKey(pid: 30, startSec: 5)
        let procs = [agent(), agent(30), proc(31, 30, start: 50), proc(11, 10, start: 70), proc(12, 10, start: 60)]
        XCTAssertEqual(chosen(procs, sessions: [session, second]), [31, 12, 11])
    }

    func testTheSameProcessIsNotChosenTwice() {
        let procs = [agent(), proc(11, 10)]
        XCTAssertEqual(chosen(procs, sessions: [session, session]), [11])
    }

    func testDescendantPidsWalksTheWholeTree() {
        let parents: [Int32: Int32] = [11: 10, 12: 11, 13: 12, 20: 1, 21: 20]
        XCTAssertEqual(FreezeRules.descendantPids(of: [10], parentOf: parents), [11, 12, 13])
        XCTAssertEqual(FreezeRules.descendantPids(of: [10, 20], parentOf: parents), [11, 12, 13, 21])
        XCTAssertEqual(FreezeRules.descendantPids(of: [99], parentOf: parents), [])
    }

    func testKeelScriptsAreRecognisedByNameOrArguments() {
        XCTAssertTrue(FreezeRules.isKeelScript(name: "sh", args: ["/bin/sh", "/Users/me/Library/Application Support/Keel/bin/keel-guard.sh", "claude"]))
        XCTAssertTrue(FreezeRules.isKeelScript(name: "bash", args: ["bash", "-c", "~/x/keel-hook.sh PreToolUse"]))
        XCTAssertTrue(FreezeRules.isKeelScript(name: "sh", args: ["sh", "tend-statusline.sh"]))
        XCTAssertTrue(FreezeRules.isKeelScript(name: "keel-guard.sh", args: []))
        XCTAssertTrue(FreezeRules.isKeelScript(name: "sh", args: ["/bin/sh", "/Users/me/Library/Application Support/Keel/bin/keel-ask.sh", "claude", "PermissionRequest"]))
        XCTAssertFalse(FreezeRules.isKeelScript(name: "sh", args: ["sh", "-c", "npm test"]))
        XCTAssertTrue(FreezeRules.isShell(name: "zsh"))
        XCTAssertFalse(FreezeRules.isShell(name: "node"))
    }

    func testWhichExclusionsTakeTheSubtreeWithThem() {
        XCTAssertEqual(FreezeRules.exclusion(of: proc(11, 10, kind: .mcp), myUid: me, ownPid: keel), .mcp)
        XCTAssertEqual(FreezeRules.exclusion(of: proc(11, 10, kind: .codexAppServer), myUid: me, ownPid: keel), .codexService)
        XCTAssertEqual(FreezeRules.exclusion(of: proc(11, 10, kind: .gemini), myUid: me, ownPid: keel), .agent)
        XCTAssertNil(FreezeRules.exclusion(of: proc(11, 10), myUid: me, ownPid: keel))
        XCTAssertTrue(FreezeExclusion.mcp.skipsSubtree)
        XCTAssertTrue(FreezeExclusion.keelScript.skipsSubtree)
        XCTAssertTrue(FreezeExclusion.notMine.skipsSubtree)
        XCTAssertTrue(FreezeExclusion.codexService.skipsSubtree)
        XCTAssertFalse(FreezeExclusion.agent.skipsSubtree)
        XCTAssertFalse(FreezeExclusion.zombie.skipsSubtree)
    }
}

// MARK: - Timing

final class FreezeScheduleTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Run {
        var state = FreezeState()
        var actions: [(TimeInterval, FreezeAction)] = []
    }

    /// (seconds, hold active, critical) readings, setting on unless said otherwise. Records every action
    /// except `.none` and `.keep`.
    private func run(_ readings: [(TimeInterval, Bool, Bool)], settingOn: Bool = true,
                     from start: FreezeState = FreezeState()) -> Run {
        var result = Run()
        result.state = start
        for (offset, hold, critical) in readings {
            let outcome = FreezeSchedule.step(state: result.state, settingOn: settingOn, holdActive: hold,
                                              critical: critical, now: t0.addingTimeInterval(offset))
            result.state = outcome.state
            if outcome.action != .none && outcome.action != .keep { result.actions.append((offset, outcome.action)) }
        }
        return result
    }

    private func actionTimes(_ run: Run) -> [TimeInterval] { run.actions.map { $0.0 } }

    func testBeginsOnlyWhileAHoldIsActiveAndThePressureIsCritical() {
        XCTAssertEqual(actionTimes(run([(0, true, true)])), [0])
        XCTAssertEqual(run([(0, true, false), (5, true, false)]).actions.count, 0, "Elevated is not enough")
        XCTAssertEqual(run([(0, false, true), (5, false, true)]).actions.count, 0, "no hold, no freeze")
        XCTAssertEqual(run([(0, true, true)], settingOn: false).actions.count, 0, "setting off")
    }

    func testTheHoldLevelDoesNotMatterOnlyThePolledPressure() {
        // The schedule never sees the level: a hold at "Getting tight" freezes once the pressure is Critical.
        let r = run([(0, true, false), (5, true, false), (10, true, true)])
        XCTAssertEqual(actionTimes(r), [10])
        XCTAssertEqual(r.actions.first?.1, .begin)
    }

    func testKeepsWhileFrozenAndCapsAtNinetySeconds() {
        var state = FreezeState()
        let begin = FreezeSchedule.step(state: state, settingOn: true, holdActive: true, critical: true, now: t0)
        XCTAssertEqual(begin.action, .begin)
        state = begin.state
        let at89 = FreezeSchedule.step(state: state, settingOn: true, holdActive: true, critical: true,
                                       now: t0.addingTimeInterval(89))
        XCTAssertEqual(at89.action, .keep)
        let at90 = FreezeSchedule.step(state: at89.state, settingOn: true, holdActive: true, critical: true,
                                       now: t0.addingTimeInterval(90))
        XCTAssertEqual(at90.action, .thaw(.cap))
        XCTAssertFalse(at90.state.isFrozen)
        XCTAssertEqual(at90.state.restingSince, t0.addingTimeInterval(90))
    }

    func testRestsThirtySecondsAfterTheCapThenFreezesAgain() {
        let r = run([(0, true, true), (45, true, true), (90, true, true),
                     (100, true, true), (119, true, true), (120, true, true), (125, true, true)])
        XCTAssertEqual(actionTimes(r), [0, 90, 120])
        XCTAssertEqual(r.actions.map { $0.1 }, [.begin, .thaw(.cap), .begin])
    }

    func testContinuesTenSecondsAfterThePressureLeftCritical() {
        let r = run([(0, true, true), (20, true, true), (21, true, false), (30, true, false), (31, true, false)])
        XCTAssertEqual(r.actions.map { $0.1 }, [.begin, .thaw(.recovered)])
        XCTAssertEqual(actionTimes(r), [0, 31], "21 + 10 s = 31")
    }

    func testAShortDipBelowCriticalResetsTheTenSeconds() {
        let r = run([(0, true, true), (20, true, false), (25, true, true), (26, true, false), (35, true, false),
                     (36, true, false)])
        XCTAssertEqual(r.actions.map { $0.1 }, [.begin, .thaw(.recovered)])
        XCTAssertEqual(actionTimes(r), [0, 36])
    }

    func testAfterRecoveringItMayFreezeAgainAtOnce() {
        let r = run([(0, true, true), (5, true, false), (15, true, false), (16, true, true)])
        XCTAssertEqual(r.actions.map { $0.1 }, [.begin, .thaw(.recovered), .begin])
    }

    func testTheHoldLiftingContinuesAtOnce() {
        let r = run([(0, true, true), (5, true, true), (10, false, true)])
        XCTAssertEqual(r.actions.map { $0.1 }, [.begin, .thaw(.recovered)])
        XCTAssertEqual(actionTimes(r), [0, 10])
    }

    func testTurningTheSettingOffContinuesAtOnce() {
        let begun = run([(0, true, true)])
        let off = FreezeSchedule.step(state: begun.state, settingOn: false, holdActive: true, critical: true,
                                      now: t0.addingTimeInterval(3))
        XCTAssertEqual(off.action, .thaw(.off))
        XCTAssertFalse(off.state.isFrozen)
        XCTAssertNil(off.state.restingSince)
    }

    func testResumeNowAndQuitContinueAtOnceAndDoNothingWhenNothingIsFrozen() {
        let begun = run([(0, true, true)])
        let manual = FreezeSchedule.manualThaw(state: begun.state, now: t0.addingTimeInterval(4))
        XCTAssertEqual(manual.action, .thaw(.manual))
        XCTAssertFalse(manual.state.isFrozen)
        let quit = FreezeSchedule.shutdown(state: begun.state, now: t0.addingTimeInterval(4))
        XCTAssertEqual(quit.action, .thaw(.quit))
        XCTAssertEqual(FreezeSchedule.manualThaw(state: FreezeState(), now: t0).action, .none)
        XCTAssertEqual(FreezeSchedule.shutdown(state: FreezeState(), now: t0).action, .none)
    }

    func testHowLongAStretchHasLasted() {
        let begun = run([(0, true, true)])
        XCTAssertEqual(FreezeSchedule.elapsedSeconds(state: begun.state, now: t0.addingTimeInterval(42.9)), 42)
        XCTAssertEqual(FreezeSchedule.elapsedSeconds(state: FreezeState(), now: t0), 0)
    }

    func testTheWatchdogEndsAtTheSameMomentForEveryBatchOfAStretch() {
        XCTAssertEqual(FreezeSchedule.watchdogDelay(secondsIntoStretch: 0), 100)
        XCTAssertEqual(FreezeSchedule.watchdogDelay(secondsIntoStretch: 60), 40)
        XCTAssertEqual(FreezeSchedule.watchdogDelay(secondsIntoStretch: 95), 10, "never less than 10 s")
        XCTAssertGreaterThan(Double(FreezeSchedule.watchdogSeconds), FreezeSchedule.maxFreezeSeconds)
    }

    func testTheConstantsAreTheDecidedOnes() {
        XCTAssertEqual(FreezeSchedule.maxFreezeSeconds, 90)
        XCTAssertEqual(FreezeSchedule.minRestSeconds, 30)
        XCTAssertEqual(FreezeSchedule.recoverSeconds, 10)
        XCTAssertEqual(FreezeSchedule.watchdogSeconds, 100)
    }
}

// MARK: - The freezer, the record and the watchdog

final class ProcessFreezerTests: XCTestCase {
    private var folder = ""
    private var recordPath: String { folder + "/frozen-commands.json" }

    override func setUpWithError() throws {
        folder = NSTemporaryDirectory() + "keel-freeze-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: folder)
    }

    /// A fake process table and signal log.
    private final class Fake {
        var starts: [Int32: UInt64] = [:]
        var sent: [(pid: Int32, signal: Int32)] = []
        var failing = Set<Int32>()
        var watchdogs: [(pids: [Int32], seconds: Int)] = []
        /// False: the watchdog cannot be started (a process could not be spawned).
        var watchdogStarts = true
        /// The record file as it was when the first signal went out.
        var recordAtFirstSignal: Bool?
        var recordPath = ""

        func signal(_ pid: Int32, _ sig: Int32) -> Int32 {
            if recordAtFirstSignal == nil { recordAtFirstSignal = FileManager.default.fileExists(atPath: recordPath) }
            sent.append((pid, sig))
            return failing.contains(pid) ? -1 : 0
        }
    }

    private func makeFreezer(_ fake: Fake, path: String? = nil, ownPid: Int32 = 999) -> ProcessFreezer {
        let used = path ?? recordPath
        fake.recordPath = used
        return ProcessFreezer(recordPath: used, ownPid: ownPid,
                              signal: { fake.signal($0, $1) },
                              startTime: { fake.starts[$0] },
                              watchdog: { pids, seconds in
                                  fake.watchdogs.append((pids, seconds))
                                  return fake.watchdogStarts
                              })
    }

    private func key(_ pid: Int32, _ start: UInt64) -> ProcKey { ProcKey(pid: pid, startSec: start) }

    func testFreezeWritesTheRecordFirstThenTheWatchdogThenStops() {
        let fake = Fake()
        fake.starts = [20: 200, 21: 210]
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.freeze([key(20, 200), key(21, 210)]), 2)
        XCTAssertEqual(fake.recordAtFirstSignal, true, "the record is on disk before the first SIGSTOP")
        XCTAssertEqual(fake.sent.map { $0.pid }, [20, 21])
        XCTAssertTrue(fake.sent.allSatisfy { $0.signal == SIGSTOP })
        XCTAssertEqual(fake.watchdogs.count, 1)
        XCTAssertEqual(fake.watchdogs.first?.pids, [20, 21])
        XCTAssertEqual(fake.watchdogs.first?.seconds, 100)
        XCTAssertEqual(freezer.frozenCount, 2)
        XCTAssertEqual(FreezeRecordFile(path: recordPath).load(),
                       [FrozenProcess(pid: 20, startSec: 200), FrozenProcess(pid: 21, startSec: 210)])
    }

    func testAProcessWhoseStartTimeChangedOrIsGoneIsNotFrozen() {
        let fake = Fake()
        fake.starts = [20: 999, 22: 220]            // 20 is another process now; 21 is gone
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.freeze([key(20, 200), key(21, 210), key(22, 220)]), 1)
        XCTAssertEqual(fake.sent.map { $0.pid }, [22])
        XCTAssertEqual(freezer.frozenKeys, [key(22, 220)])
    }

    func testNeverKeelItselfOrPidOneAndNeverTwice() {
        let fake = Fake()
        fake.starts = [999: 1, 1: 1, 0: 1, 30: 300]
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.freeze([key(999, 1), key(1, 1), key(0, 1), key(30, 300), key(30, 300)]), 1)
        XCTAssertEqual(freezer.freeze([key(30, 300)]), 0, "already frozen")
        XCTAssertEqual(fake.sent.count, 1)
    }

    func testALaterBatchGetsAShorterWatchdog() {
        let fake = Fake()
        fake.starts = [20: 200, 21: 210]
        let freezer = makeFreezer(fake)
        freezer.freeze([key(20, 200)])
        freezer.freeze([key(21, 210)], secondsIntoStretch: 60)
        XCTAssertEqual(fake.watchdogs.map { $0.seconds }, [100, 40])
        XCTAssertEqual(freezer.frozenCount, 2)
    }

    func testASignalThatFailsLeavesNoRecordOfThatProcess() {
        let fake = Fake()
        fake.starts = [20: 200, 21: 210]
        fake.failing = [20]
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.freeze([key(20, 200), key(21, 210)]), 1)
        XCTAssertEqual(freezer.frozenKeys, [key(21, 210)])
        XCTAssertEqual(FreezeRecordFile(path: recordPath).load(), [FrozenProcess(pid: 21, startSec: 210)])
    }

    func testWithoutARecordNothingIsFrozen() {
        let fake = Fake()
        fake.starts = [20: 200]
        // A folder that cannot be made: /dev/null is not a directory.
        let freezer = makeFreezer(fake, path: "/dev/null/keel/frozen-commands.json")
        XCTAssertEqual(freezer.freeze([key(20, 200)]), 0)
        XCTAssertTrue(fake.sent.isEmpty)
        XCTAssertTrue(fake.watchdogs.isEmpty)
        XCTAssertEqual(freezer.frozenCount, 0)
    }

    func testWithoutAWatchdogNothingIsFrozenAndTheRecordIsPutBack() {
        // Very tight memory: the detached `sleep; kill -CONT` could not be spawned. A SIGSTOP without the net that
        // outlives Keel is not allowed, and the record must not list processes that were never stopped.
        let fake = Fake()
        fake.starts = [20: 200, 21: 210]
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.freeze([key(20, 200)]), 1)
        fake.watchdogStarts = false
        XCTAssertEqual(freezer.freeze([key(21, 210)]), 0)
        XCTAssertEqual(fake.sent.map { $0.pid }, [20], "no SIGSTOP for the batch without a watchdog")
        XCTAssertEqual(freezer.frozenKeys, [key(20, 200)])
        XCTAssertEqual(FreezeRecordFile(path: recordPath).load(), [FrozenProcess(pid: 20, startSec: 200)])
    }

    func testWithoutAWatchdogTheFirstBatchLeavesNoRecord() {
        let fake = Fake()
        fake.starts = [20: 200]
        fake.watchdogStarts = false
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.freeze([key(20, 200)]), 0)
        XCTAssertTrue(fake.sent.isEmpty)
        XCTAssertEqual(freezer.frozenCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordPath))
    }

    func testThawContinuesOnlyProcessesThatAreStillTheSameOne() {
        let fake = Fake()
        fake.starts = [20: 200, 21: 210, 22: 220]
        let freezer = makeFreezer(fake)
        freezer.freeze([key(20, 200), key(21, 210), key(22, 220)])
        fake.sent = []
        fake.starts[21] = 5555          // the pid was reused by another program
        fake.starts[22] = nil           // exited
        XCTAssertEqual(freezer.thawAll(), 1)
        XCTAssertEqual(fake.sent.map { $0.pid }, [20])
        XCTAssertEqual(fake.sent.first?.signal, SIGCONT)
        XCTAssertEqual(freezer.frozenCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordPath), "the record goes when all are continued")
    }

    func testThawWithNothingFrozenSendsNothing() {
        let fake = Fake()
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.thawAll(), 0)
        XCTAssertTrue(fake.sent.isEmpty)
    }

    func testLaunchContinuesRecordedProcessesThatStillMatchAndDeletesTheRecord() {
        // A Keel that crashed left this record behind.
        let record = FreezeRecordFile(path: recordPath)
        XCTAssertTrue(record.save([FrozenProcess(pid: 40, startSec: 400), FrozenProcess(pid: 41, startSec: 410),
                                   FrozenProcess(pid: 42, startSec: 420)]))
        let fake = Fake()
        fake.starts = [40: 400, 41: 9999]        // 41 was reused; 42 is gone
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.thawLeftovers(), 1)
        XCTAssertEqual(fake.sent.map { $0.pid }, [40])
        XCTAssertEqual(fake.sent.first?.signal, SIGCONT)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordPath))
        XCTAssertEqual(freezer.thawLeftovers(), 0, "nothing left the second time")
    }

    func testLaunchWithoutARecordDoesNothing() {
        let fake = Fake()
        let freezer = makeFreezer(fake)
        XCTAssertEqual(freezer.thawLeftovers(), 0)
        XCTAssertTrue(fake.sent.isEmpty)
    }

    func testTheRecordRoundTripsAndABrokenOneIsEmpty() {
        let list = [FrozenProcess(pid: 7, startSec: 70), FrozenProcess(pid: 8, startSec: 80)]
        let data = FreezeRecordFile.encode(list)
        XCTAssertNotNil(data)
        XCTAssertEqual(FreezeRecordFile.decode(data ?? Data()), list)
        XCTAssertEqual(FreezeRecordFile.decode(Data("not json".utf8)), [])
        XCTAssertEqual(FreezeRecordFile.decode(Data()), [])
        let withBad = Data(#"{"version":1,"processes":[{"pid":1,"startSec":5},{"pid":-4,"startSec":5},{"pid":9,"startSec":6}]}"#.utf8)
        XCTAssertEqual(FreezeRecordFile.decode(withBad), [FrozenProcess(pid: 9, startSec: 6)])
    }

    func testTheRecordHoldsIdentitiesOnlyAndIsOwnerOnly() throws {
        let record = FreezeRecordFile(path: recordPath)
        XCTAssertTrue(record.save([FrozenProcess(pid: 7, startSec: 70)]))
        let text = String(decoding: FileManager.default.contents(atPath: recordPath) ?? Data(), as: UTF8.self)
        XCTAssertEqual(text, #"{"processes":[{"pid":7,"startSec":70}],"version":1}"#)
        let mode = try FileManager.default.attributesOfItem(atPath: recordPath)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)
        XCTAssertTrue(record.save([]), "an empty list deletes the file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordPath))
    }

    func testTheWatchdogLineHoldsOnlyIntegers() {
        XCTAssertEqual(FreezeWatchdog.script(pids: [123, 456], seconds: 100), "sleep 100; kill -CONT 123 456 2>/dev/null")
        XCTAssertEqual(FreezeWatchdog.script(pids: [1, 0, -5, 77], seconds: 100), "sleep 100; kill -CONT 77 2>/dev/null")
        XCTAssertNil(FreezeWatchdog.script(pids: [1, 0, -5], seconds: 100))
        XCTAssertNil(FreezeWatchdog.script(pids: [], seconds: 100))
        XCTAssertEqual(FreezeWatchdog.script(pids: [9], seconds: 1), "sleep 5; kill -CONT 9 2>/dev/null")
        XCTAssertEqual(FreezeWatchdog.script(pids: [9], seconds: 99999), "sleep 600; kill -CONT 9 2>/dev/null")
    }

    // MARK: - A real process

    /// Freezes and continues a real `sleep` child through the real signal and start-time functions, and
    /// looks at its state with `ps` (T means stopped).
    func testFreezesAndContinuesARealSleepChild() throws {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/bin/ps"), "ps is not available")
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/bin/sleep"), "sleep is not available")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        let pid = child.processIdentifier
        defer {
            kill(pid, SIGCONT)
            kill(pid, SIGKILL)
            child.waitUntilExit()
        }
        guard let start = ProcessFreezer.liveStartTime(pid) else {
            throw XCTSkip("the start time of the child could not be read here")
        }
        func state() -> String {
            Shell.run(executable: "/bin/ps", args: ["-o", "stat=", "-p", String(pid)], timeout: 5).trimmed
        }
        // Polls until the state shows, for up to 20 s: a signal is delivered at once, but a busy CI runner can be
        // slow to run `ps`.
        func waitFor(stopped: Bool) -> Bool {
            let deadline = Date().addingTimeInterval(20)
            repeat {
                if state().contains("T") == stopped { return true }
                Thread.sleep(forTimeInterval: 0.05)
            } while Date() < deadline
            return false
        }

        var watchdogPids: [Int32] = []
        let freezer = ProcessFreezer(recordPath: recordPath, watchdog: { pids, _ in
            watchdogPids += pids
            return true
        })
        XCTAssertFalse(state().contains("T"))
        XCTAssertEqual(freezer.freeze([ProcKey(pid: pid, startSec: start)]), 1)
        XCTAssertTrue(waitFor(stopped: true), "ps should show T, got \(state())")
        XCTAssertEqual(watchdogPids, [pid])
        XCTAssertEqual(FreezeRecordFile(path: recordPath).load(), [FrozenProcess(pid: pid, startSec: start)])

        XCTAssertEqual(freezer.thawAll(), 1)
        XCTAssertTrue(waitFor(stopped: false), "ps should no longer show T, got \(state())")
        XCTAssertFalse(FileManager.default.fileExists(atPath: recordPath))
    }
}

// MARK: - The setting and the words

final class FreezeSettingTests: XCTestCase {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testOffByDefaultAndAnOldFileGetsOff() throws {
        XCTAssertFalse(Config().freezeCommandsOnMemory)
        XCTAssertFalse(try decode("{}").freezeCommandsOnMemory)
        XCTAssertFalse(try decode(#"{"pauseOnMemory": "veryTight", "staleDays": 9}"#).freezeCommandsOnMemory)
    }

    func testAWrongTypeFallsBackAndKeepsTheOtherSettings() throws {
        let wrong = try decode(#"{"freezeCommandsOnMemory": "yes", "pauseOnMemory": "veryTight", "staleDays": 9}"#)
        XCTAssertFalse(wrong.freezeCommandsOnMemory)
        XCTAssertEqual(wrong.pauseOnMemory, .veryTight)
        XCTAssertEqual(wrong.staleDays, 9)
        XCTAssertFalse(try decode(#"{"freezeCommandsOnMemory": null}"#).freezeCommandsOnMemory)
        XCTAssertFalse(try decode(#"{"freezeCommandsOnMemory": 3}"#).freezeCommandsOnMemory)
    }

    func testReadsTheValueAndRoundTrips() throws {
        XCTAssertTrue(try decode(#"{"freezeCommandsOnMemory": true}"#).freezeCommandsOnMemory)
        let config = Config(pauseOnMemory: .veryTight, freezeCommandsOnMemory: true)
        let back = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(config))
        XCTAssertTrue(back.freezeCommandsOnMemory)
        XCTAssertEqual(back, config)
    }

    func testTheWords() {
        XCTAssertNil(MemoryPauseText.frozen(count: 0))
        XCTAssertEqual(MemoryPauseText.frozen(count: 1), "1 command frozen.")
        XCTAssertEqual(MemoryPauseText.frozen(count: 3), "3 commands frozen.")
        XCTAssertEqual(MemoryPauseText.freezeTitle, "Also freeze running commands")
        XCTAssertFalse(MemoryPauseText.freezeCaption.contains("\n"))
    }
}
