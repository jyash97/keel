// LidCheckRulesTests.swift
// The lid check: the verdict on a closed period, the causes, the recorder, the saved file and the words.
import XCTest
@testable import KeelCore

private let base = Date(timeIntervalSince1970: 1_700_000_000)

private func at(_ seconds: TimeInterval) -> Date { return base.addingTimeInterval(seconds) }

private func sample(_ t: TimeInterval, closed: Bool? = true, holding: Bool = false, cause: LidCheckCause? = nil,
                    relevant: Bool = true, agents: [String] = [], battery: Int? = nil) -> LidSample {
    return LidSample(at: at(t), lidClosed: closed, holding: holding, cause: cause, batteryPercent: battery,
                     relevant: relevant, agents: agents)
}

/// Readings every 15 seconds from `from` to `to` (both included), lid closed.
private func ticks(from: TimeInterval = 0, to: TimeInterval, holding: Bool = false, cause: LidCheckCause? = nil,
                   agents: [String] = []) -> [LidSample] {
    var out: [LidSample] = []
    var t = from
    while t <= to {
        out.append(sample(t, holding: holding, cause: cause, agents: agents))
        t += 15
    }
    return out
}

private func period(opened: TimeInterval, samples: [LidSample], events: [LidSleepEvent] = [],
                    keelGap: Bool = false, relevant: Bool = true) -> LidClosedPeriod {
    return LidClosedPeriod(closedAt: at(0), openedAt: at(opened), samples: samples + [sample(opened, closed: false, relevant: false)],
                           events: events, expectedInterval: 15, keelGap: keelGap, relevant: relevant)
}

final class LidCheckVerdictTests: XCTestCase {

    func testPassedWhenTheMacStayedAwakeAndAnAgentWorked() {
        let samples = ticks(to: 4320, holding: true, agents: ["Claude Code in orbit"])
        let result = LidCheckRules.evaluate(period(opened: 4335, samples: samples))
        XCTAssertEqual(result?.verdict, .passed)
        XCTAssertEqual(result?.modeWasActive, true)
        XCTAssertEqual(result?.agentsWorked, true)
        XCTAssertNil(result?.cause)
        XCTAssertEqual(result.map { LidCheckText.summary($0) },
                       "Lid closed 1 h 12 min. Your Mac stayed awake and Claude Code in orbit kept working.")
        XCTAssertNil(result.flatMap { LidCheckText.detail($0) })
    }

    func testPassedButIdleWhenNoAgentWorked() {
        let samples = ticks(to: 1185, holding: true)
        let result = LidCheckRules.evaluate(period(opened: 1200, samples: samples))
        XCTAssertEqual(result?.verdict, .passed)
        XCTAssertEqual(result?.agentsWorked, false)
        XCTAssertEqual(result.map { LidCheckText.summary($0) },
                       "Lid closed 20 min. Your Mac stayed awake; no agent was working.")
    }

    func testPassedWithoutLidModeStillCountsWhenNothingSlept() {
        // Clamshell mode (power, external display): the Mac stayed awake without lid-closed mode.
        let samples = ticks(to: 300, holding: false, cause: .settingOff, agents: ["Codex in api"])
        let result = LidCheckRules.evaluate(period(opened: 315, samples: samples))
        XCTAssertEqual(result?.verdict, .passed)
        XCTAssertEqual(result?.modeWasActive, false)
    }

    func testTwoAgentsAreNamedAndThreeAreCounted() {
        let two = ticks(to: 120, holding: true, agents: ["Claude Code in orbit", "Codex in api"])
        let twoResult = LidCheckRules.evaluate(period(opened: 135, samples: two))
        XCTAssertEqual(twoResult.map { LidCheckText.summary($0) },
                       "Lid closed 2 min. Your Mac stayed awake and Claude Code in orbit and Codex in api kept working.")
        let three = ticks(to: 120, holding: true, agents: ["A in a", "B in b", "C in c"])
        let threeResult = LidCheckRules.evaluate(period(opened: 135, samples: three))
        XCTAssertEqual(threeResult?.agentCount, 3)
        XCTAssertEqual(threeResult.map { LidCheckText.summary($0) },
                       "Lid closed 2 min. Your Mac stayed awake and 3 agents kept working.")
    }

    func testAClosureUnder30SecondsIsIgnored() {
        let result = LidCheckRules.evaluate(period(opened: 20, samples: ticks(to: 15, holding: true)))
        XCTAssertNil(result)
        XCTAssertNotNil(LidCheckRules.evaluate(period(opened: 30, samples: ticks(to: 15, holding: true))))
    }

    func testNothingWorthCheckingGivesNoResult() {
        let result = LidCheckRules.evaluate(period(opened: 600, samples: ticks(to: 585), relevant: false))
        XCTAssertNil(result)
    }

    func testSleepRightAfterTheLidClosedFails() {
        let samples = [sample(0, cause: .settingOff, agents: ["Claude Code in orbit"], battery: 80)]
        let events = [LidSleepEvent(at: at(0), kind: .willSleep), LidSleepEvent(at: at(2280), kind: .didWake)]
        let result = LidCheckRules.evaluate(period(opened: 2280, samples: samples, events: events))
        XCTAssertEqual(result?.verdict, .failed)
        XCTAssertEqual(result?.cause, .settingOff)
        XCTAssertEqual(result?.sleepGaps, [LidSleepGap(start: at(0), end: at(2280), confirmed: true)])
        let start = LidModeRules.clockText(at(0))
        let end = LidModeRules.clockText(at(2280))
        XCTAssertEqual(result.map { LidCheckText.summary($0) },
                       "Your Mac slept as soon as the lid closed (\(start) to \(end)).")
        XCTAssertEqual(result.flatMap { LidCheckText.detail($0) },
                       "Lid-closed mode was off. Turn on \u{201C}Keep running with the lid closed\u{201D} in Settings.")
        XCTAssertEqual(result.map { LidCheckText.offersSettings($0) }, true)
    }

    func testSleepTwoMinutesAfterTheLidClosedNamesTheGap() {
        var samples = ticks(to: 105, holding: true, agents: ["Codex in api"])
        samples.append(sample(120, holding: false, cause: .timeLimit, agents: ["Codex in api"]))
        let events = [LidSleepEvent(at: at(120), kind: .willSleep), LidSleepEvent(at: at(600), kind: .didWake)]
        let result = LidCheckRules.evaluate(period(opened: 600, samples: samples, events: events))
        XCTAssertEqual(result?.verdict, .failed)
        XCTAssertEqual(result?.cause, .timeLimit)
        let start = LidModeRules.clockText(at(120))
        let end = LidModeRules.clockText(at(600))
        XCTAssertEqual(result.map { LidCheckText.summary($0) },
                       "Your Mac slept 2 min after the lid closed (\(start) to \(end)).")
    }

    func testAWillSleepWithoutAWakeRunsUntilTheLidOpens() {
        let samples = [sample(0, cause: .awakeOff, agents: ["Codex in api"])]
        let events = [LidSleepEvent(at: at(5), kind: .willSleep)]
        let result = LidCheckRules.evaluate(period(opened: 300, samples: samples, events: events))
        XCTAssertEqual(result?.verdict, .failed)
        XCTAssertEqual(result?.sleepGaps, [LidSleepGap(start: at(5), end: at(300), confirmed: true)])
    }

    func testTwoSleepsAreCounted() {
        let samples = [sample(0, cause: .noAgentWork), sample(400, cause: .noAgentWork)]
        let events = [LidSleepEvent(at: at(10), kind: .willSleep), LidSleepEvent(at: at(100), kind: .didWake),
                      LidSleepEvent(at: at(500), kind: .willSleep), LidSleepEvent(at: at(900), kind: .didWake)]
        let result = LidCheckRules.evaluate(period(opened: 900, samples: samples, events: events))
        XCTAssertEqual(result?.sleepGaps.count, 2)
        XCTAssertEqual(result.map { LidCheckText.summary($0) },
                       "Your Mac slept 2 times while the lid was closed, first at \(LidModeRules.clockText(at(10))).")
    }

    func testAHoleBetweenReadingsWithoutLidModeHoldingIsASleep() {
        var samples = ticks(to: 30, cause: .awakeOff, agents: ["Codex in api"])
        samples.append(sample(630, cause: .awakeOff, agents: ["Codex in api"]))
        let result = LidCheckRules.evaluate(period(opened: 645, samples: samples))
        XCTAssertEqual(result?.verdict, .failed)
        XCTAssertEqual(result?.cause, .awakeOff)
        XCTAssertEqual(result?.sleepGaps, [LidSleepGap(start: at(30), end: at(630), confirmed: false)])
    }

    func testAHoleWhileLidModeWasHoldingIsInconclusive() {
        var samples = ticks(to: 30, holding: true)
        samples.append(sample(630, holding: true))
        let result = LidCheckRules.evaluate(period(opened: 645, samples: samples))
        XCTAssertEqual(result?.verdict, .inconclusive)
        XCTAssertEqual(result?.doubt, .checksPaused)
    }

    func testAShortHoleIsNotASleep() {
        // 40 seconds between two readings is under the 45 second floor.
        let samples = [sample(0, holding: true), sample(40, holding: true), sample(55, holding: true)]
        let result = LidCheckRules.evaluate(period(opened: 70, samples: samples))
        XCTAssertEqual(result?.verdict, .passed)
    }

    func testTheHoleRuleScalesWithTheExpectedInterval() {
        XCTAssertEqual(LidCheckRules.gapThreshold(expectedInterval: 15), 45)
        XCTAssertEqual(LidCheckRules.gapThreshold(expectedInterval: 30), 90)
        XCTAssertEqual(LidCheckRules.gapThreshold(expectedInterval: 2), 45)
    }

    func testKeelNotRunningForPartOfItIsInconclusive() {
        let result = LidCheckRules.evaluate(period(opened: 3600, samples: ticks(from: 3000, to: 3585, holding: true),
                                                   keelGap: true))
        XCTAssertEqual(result?.verdict, .inconclusive)
        XCTAssertEqual(result?.doubt, .keelNotRunning)
        XCTAssertEqual(result.map { LidCheckText.summary($0) },
                       "Keel wasn't running for part of this lid-closed period, so it can't tell if your Mac stayed awake.")
    }

    func testARestoredPeriodOlderThanADayIsDropped() {
        let old = LidClosedPeriod(closedAt: at(0), openedAt: at(3 * 86_400), samples: [sample(3 * 86_400, closed: false)],
                                  events: [], expectedInterval: 15, keelGap: true, relevant: true)
        XCTAssertNil(LidCheckRules.evaluate(old))
    }

    func testNoReadingsWhileClosedIsInconclusive() {
        let result = LidCheckRules.evaluate(period(opened: 600, samples: []))
        XCTAssertEqual(result?.verdict, .inconclusive)
        XCTAssertEqual(result?.doubt, .noReadings)
    }

    func testLidModeRunningButTheMacSleptNamesThatCause() {
        let samples = ticks(to: 60, holding: true, agents: ["Codex in api"])
        let events = [LidSleepEvent(at: at(70), kind: .willSleep), LidSleepEvent(at: at(500), kind: .didWake)]
        let result = LidCheckRules.evaluate(period(opened: 500, samples: samples, events: events))
        XCTAssertEqual(result?.verdict, .failed)
        XCTAssertEqual(result?.cause, .ranButSlept)
    }
}

final class LidCheckCauseTests: XCTestCase {

    private let hold = SleepGuardStatus(sleepDisabled: true, watchdogAlive: true)

    func testHoldingWhileActiveAndPmsetAgrees() {
        XCTAssertNil(LidCheckRules.notHoldingCause(phase: .active, engage: .engage, note: nil, guardStatus: hold))
        XCTAssertNil(LidCheckRules.notHoldingCause(phase: .active, engage: .engage, note: nil, guardStatus: nil))
    }

    func testActiveButPmsetSaysSleepIsOnOrTheWatchdogIsGone() {
        let off = SleepGuardStatus(sleepDisabled: false, watchdogAlive: true)
        let noDog = SleepGuardStatus(sleepDisabled: true, watchdogAlive: false)
        XCTAssertEqual(LidCheckRules.notHoldingCause(phase: .active, engage: .engage, note: nil, guardStatus: off), .ranButSlept)
        XCTAssertEqual(LidCheckRules.notHoldingCause(phase: .active, engage: .engage, note: nil, guardStatus: noDog), .ranButSlept)
    }

    func testTheBlocksOfLidModeRulesBecomeCauses() {
        func cause(_ block: LidModeBlock) -> LidCheckCause? {
            return LidCheckRules.notHoldingCause(phase: .waiting, engage: .blocked(block), note: nil, guardStatus: nil)
        }
        XCTAssertEqual(cause(.settingOff), .settingOff)
        XCTAssertEqual(cause(.awakeOff), .awakeOff)
        XCTAssertEqual(cause(.hot), .hot)
        XCTAssertEqual(cause(.lowBattery(18)), .lowBattery)
        XCTAssertEqual(cause(.lowBattery(nil)), .lowBattery)
        XCTAssertEqual(cause(.noAgentWork), .noAgentWork)
    }

    func testThePhasesThatAreNotRunning() {
        XCTAssertEqual(LidCheckRules.notHoldingCause(phase: .off, engage: .blocked(.settingOff), note: nil, guardStatus: nil), .settingOff)
        XCTAssertEqual(LidCheckRules.notHoldingCause(phase: .asking, engage: .engage, note: nil, guardStatus: nil), .askingPassword)
        XCTAssertEqual(LidCheckRules.notHoldingCause(phase: .waiting, engage: .engage, note: nil, guardStatus: nil), .notStarted)
        XCTAssertEqual(LidCheckRules.notHoldingCause(phase: .restoring, engage: .engage, note: nil, guardStatus: nil), .runEnded)
    }

    func testTheRealStopSentencesWinOverTheBlock() {
        func cause(_ note: String?) -> LidCheckCause? {
            return LidCheckRules.notHoldingCause(phase: .waiting, engage: .blocked(.noAgentWork), note: note, guardStatus: nil)
        }
        XCTAssertEqual(cause(LidModeRules.stopNote(.timeLimit)), .timeLimit)
        XCTAssertEqual(cause(LidModeRules.stopNote(.hot)), .hot)
        XCTAssertEqual(cause(LidModeRules.stopNote(.lowBattery)), .lowBattery)
        XCTAssertEqual(cause(LidModeRules.cancelledNote), .passwordCancelled)
        XCTAssertEqual(cause(LidModeRules.cancelledTwiceNote), .passwordCancelled)
        XCTAssertEqual(cause(LidModeRules.failedNote), .notStarted)
        XCTAssertEqual(cause(LidModeRules.endedNote), .runEnded)
        XCTAssertEqual(cause("something else"), .noAgentWork)
    }

    func testWhatIsWorthChecking() {
        XCTAssertTrue(LidCheckRules.isRelevant(phase: .active, agentWorking: false, awakeOn: false, settingOn: true))
        XCTAssertTrue(LidCheckRules.isRelevant(phase: .asking, agentWorking: false, awakeOn: true, settingOn: true))
        XCTAssertTrue(LidCheckRules.isRelevant(phase: .waiting, agentWorking: true, awakeOn: true, settingOn: false))
        XCTAssertTrue(LidCheckRules.isRelevant(phase: .waiting, agentWorking: true, awakeOn: false, settingOn: true))
        XCTAssertFalse(LidCheckRules.isRelevant(phase: .waiting, agentWorking: false, awakeOn: true, settingOn: true))
        XCTAssertFalse(LidCheckRules.isRelevant(phase: .off, agentWorking: true, awakeOn: false, settingOn: false))
    }

    func testTheLidIsReadOnATickOnlyWhenAReadingCanMatter() {
        func reads(_ phase: LidModePhase, awake: Bool = false, setting: Bool = false, open: Bool = false,
                   restored: Bool = false) -> Bool {
            LidCheckRules.readsLidOnTick(phase: phase, awakeOn: awake, settingOn: setting, periodOpen: open,
                                         restoredPending: restored)
        }
        // Nothing on, nothing open: no reading (and no reading could ever be relevant).
        XCTAssertFalse(reads(.off))
        for agentWorking in [false, true] {
            XCTAssertFalse(LidCheckRules.isRelevant(phase: .off, agentWorking: agentWorking, awakeOn: false, settingOn: false))
        }
        XCTAssertTrue(reads(.off, awake: true))
        XCTAssertTrue(reads(.off, setting: true))
        XCTAssertTrue(reads(.waiting))
        XCTAssertTrue(reads(.asking))
        XCTAssertTrue(reads(.active))
        XCTAssertTrue(reads(.restoring))
        XCTAssertTrue(reads(.off, open: true), "an open period must see the lid open again")
        XCTAssertTrue(reads(.off, restored: true), "the marker of the last launch is settled by the first reading")
    }

    func testEveryCauseHasAReasonAndAFix() {
        let all: [LidCheckCause] = [.settingOff, .awakeOff, .noAgentWork, .lowBattery, .hot, .askingPassword,
                                    .passwordCancelled, .timeLimit, .notStarted, .runEnded, .ranButSlept]
        for cause in all {
            XCTAssertFalse(LidCheckText.reason(cause).isEmpty)
            XCTAssertFalse(LidCheckText.fix(cause).isEmpty)
            XCTAssertFalse((LidCheckText.reason(cause) + LidCheckText.fix(cause)).contains("!"))
        }
        XCTAssertEqual(LidCheckText.reason(.lowBattery, batteryPercent: 18), "The battery was at 18%, so Keel let the Mac sleep.")
        XCTAssertFalse(LidCheckText.fixIsInSettings(.awakeOff))
        XCTAssertTrue(LidCheckText.fixIsInSettings(.timeLimit))
    }
}

final class LidCheckRecorderTests: XCTestCase {

    func testAClosedThenOpenedLidGivesOneResultAndSetsAndClearsTheMarker() {
        var recorder = LidCheckRecorder()
        let first = recorder.observe(sample(0, holding: true, agents: ["Codex in api"]), expectedInterval: 15)
        XCTAssertEqual(first.pending, .set(at(0)))
        XCTAssertNil(first.result)
        XCTAssertTrue(recorder.inProgress)
        for t in [15.0, 30.0, 45.0] {
            let step = recorder.observe(sample(t, holding: true, agents: ["Codex in api"]), expectedInterval: 15)
            XCTAssertEqual(step.pending, .none)
            XCTAssertNil(step.result)
        }
        let end = recorder.observe(sample(60, closed: false, relevant: false), expectedInterval: 15)
        XCTAssertEqual(end.pending, .clear)
        XCTAssertEqual(end.result?.verdict, .passed)
        XCTAssertFalse(recorder.inProgress)
    }

    func testARestoredMarkerAwaitsItsFirstReading() {
        var recorder = LidCheckRecorder(restoredClosedAt: at(0))
        XCTAssertTrue(recorder.awaitsRestoredReading)
        _ = recorder.observe(sample(60, closed: nil), expectedInterval: 15)
        XCTAssertFalse(recorder.awaitsRestoredReading)
        XCTAssertFalse(LidCheckRecorder().awaitsRestoredReading)
    }

    func testAnIdleLidWritesNoMarkerAndGivesNoResult() {
        var recorder = LidCheckRecorder()
        let first = recorder.observe(sample(0, relevant: false), expectedInterval: 15)
        XCTAssertEqual(first.pending, .none)
        let end = recorder.observe(sample(120, closed: false, relevant: false), expectedInterval: 15)
        XCTAssertEqual(end.pending, .none)
        XCTAssertNil(end.result)
    }

    func testTheMarkerIsWrittenWhenAnIdleClosureBecomesWorthChecking() {
        var recorder = LidCheckRecorder()
        _ = recorder.observe(sample(0, relevant: false), expectedInterval: 15)
        let step = recorder.observe(sample(15, relevant: true), expectedInterval: 15)
        XCTAssertEqual(step.pending, .set(at(0)))
    }

    func testASleepNotedThroughTheRecorderFailsTheCheck() {
        var recorder = LidCheckRecorder()
        // The reading at willSleep starts the period, then the notification is noted, as the app does.
        _ = recorder.observe(sample(0, cause: .settingOff, agents: ["Codex in api"]), expectedInterval: 15)
        recorder.note(LidSleepEvent(at: at(0), kind: .willSleep))
        recorder.note(LidSleepEvent(at: at(1800), kind: .didWake))
        let end = recorder.observe(sample(1800, closed: false, relevant: false), expectedInterval: 15)
        XCTAssertEqual(end.result?.verdict, .failed)
        XCTAssertEqual(end.result?.cause, .settingOff)
    }

    func testNotesWithoutAPeriodAreIgnored() {
        var recorder = LidCheckRecorder()
        recorder.note(LidSleepEvent(at: at(0), kind: .willSleep))
        XCTAssertFalse(recorder.inProgress)
        let step = recorder.observe(sample(10, closed: false), expectedInterval: 15)
        XCTAssertNil(step.result)
    }

    func testAnUnreadableLidChangesNothing() {
        var recorder = LidCheckRecorder()
        _ = recorder.observe(sample(0, closed: nil), expectedInterval: 15)
        XCTAssertFalse(recorder.inProgress)
        _ = recorder.observe(sample(15, holding: true), expectedInterval: 15)
        _ = recorder.observe(sample(30, closed: nil, holding: true), expectedInterval: 15)
        XCTAssertTrue(recorder.inProgress)
    }

    func testAMarkerFromAKeelThatQuitGivesAnInconclusiveResultAtTheNextOpenLid() {
        var recorder = LidCheckRecorder(restoredClosedAt: at(0))
        let step = recorder.observe(sample(3600, closed: false), expectedInterval: 15)
        XCTAssertEqual(step.pending, .clear)
        XCTAssertEqual(step.result?.verdict, .inconclusive)
        XCTAssertEqual(step.result?.doubt, .keelNotRunning)
    }

    func testAMarkerFromAKeelThatQuitWithTheLidStillClosedGoesOn() {
        var recorder = LidCheckRecorder(restoredClosedAt: at(0))
        let first = recorder.observe(sample(600), expectedInterval: 15)
        XCTAssertNil(first.result)
        XCTAssertTrue(recorder.inProgress)
        let end = recorder.observe(sample(900, closed: false), expectedInterval: 15)
        XCTAssertEqual(end.result?.verdict, .inconclusive)
        XCTAssertEqual(end.pending, .clear)
    }

    func testALongClosedLidStaysCompact() {
        // Two days with the lid closed, a reading every 5 s (the rhythm under memory pressure): it used to keep
        // all 34 560 readings. Identical readings are folded to about one per gap threshold (45 s).
        var recorder = LidCheckRecorder()
        var t: TimeInterval = 0
        while t <= 2 * 86_400 {
            _ = recorder.observe(sample(t, holding: true, agents: ["Codex in api"]), expectedInterval: 15)
            t += 5
        }
        XCTAssertLessThan(recorder.sampleCount, 4_000)
        XCTAssertGreaterThan(recorder.sampleCount, 3_000, "no more than one reading per 45 s is folded away")
        let end = recorder.observe(sample(t, closed: false, relevant: false), expectedInterval: 15)
        XCTAssertEqual(end.result?.verdict, .passed)
    }

    func testFoldingReadingsNeverChangesTheVerdict() {
        // Readings every 5 s with a battery change, a 10-minute hole (the Mac slept) and a change of agents. The
        // recorder's verdict must be exactly the one computed from every reading.
        var all: [LidSample] = []
        var t: TimeInterval = 0
        while t <= 600 {
            all.append(sample(t, cause: .settingOff, agents: ["Codex in api"], battery: t < 300 ? 80 : 79))
            t += 5
        }
        t = 1_200
        while t <= 1_800 {
            all.append(sample(t, cause: .settingOff, agents: ["Codex in api", "Claude Code in web"], battery: 78))
            t += 5
        }
        all.append(sample(1_805, closed: false, relevant: false))

        var recorder = LidCheckRecorder()
        var last = LidCheckRecorder.Step()
        for reading in all { last = recorder.observe(reading, expectedInterval: 15) }

        let everything = LidClosedPeriod(closedAt: at(0), openedAt: at(1_805), samples: all, events: [],
                                         expectedInterval: 15, keelGap: false, relevant: true)
        let expected = LidCheckRules.evaluate(everything)
        XCTAssertEqual(expected?.verdict, .failed)
        XCTAssertEqual(expected?.batteryPercent, 79)
        XCTAssertEqual(last.result, expected)
    }

    func testAMarkerIsDroppedWhenTheFirstReadingCannotSeeTheLid() {
        var recorder = LidCheckRecorder(restoredClosedAt: at(0))
        let step = recorder.observe(sample(10, closed: nil), expectedInterval: 15)
        XCTAssertEqual(step.pending, .clear)
        XCTAssertNil(step.result)
    }
}

final class LidCheckStoreTests: XCTestCase {

    private func makeStore() -> (LidCheckStore, Paths, String) {
        let home = NSTemporaryDirectory() + "keel-lidcheck-" + UUID().uuidString
        let paths = Paths(home: home)
        return (LidCheckStore(paths: paths), paths, home)
    }

    private func write(_ text: String, to paths: Paths) throws {
        try paths.ensureSupportDirs()
        try text.write(toFile: paths.lidCheckFile, atomically: true, encoding: .utf8)
    }

    func testNothingSavedGivesAnEmptyAnswer() {
        let (store, _, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        XCTAssertEqual(store.load(), LidCheckSaved())
    }

    func testAResultSurvivesAReloadWithoutNames() {
        let (store, _, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        let result = LidCheckResult(verdict: .failed, closedAt: at(0), openedAt: at(2280),
                                    sleepGaps: [LidSleepGap(start: at(10), end: at(2280), confirmed: true)],
                                    modeWasActive: false, agentsWorked: true, agentCount: 1, cause: .awakeOff,
                                    batteryPercent: 61, doubt: nil, agentNames: ["Claude Code in orbit"])
        store.record(result)
        var expected = result
        expected.agentNames = []
        XCTAssertEqual(store.load().last, expected)
        XCTAssertNil(store.load().pending)
    }

    func testTheMarkerKeepsTheLastResultAndTheResultClearsTheMarker() {
        let (store, _, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        let result = LidCheckResult(verdict: .passed, closedAt: at(0), openedAt: at(600))
        store.record(result)
        store.setPending(at(900))
        XCTAssertEqual(store.load().last, result)
        XCTAssertEqual(store.load().pending, LidCheckPending(closedAt: at(900)))
        store.setPending(nil)
        XCTAssertNil(store.load().pending)
        XCTAssertEqual(store.load().last, result)
        store.setPending(at(1200))
        store.record(result)
        XCTAssertNil(store.load().pending)
    }

    func testTheSavedTextHoldsNoNamesOrSentences() throws {
        let (store, paths, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        store.record(LidCheckResult(verdict: .passed, closedAt: at(0), openedAt: at(600), agentsWorked: true,
                                    agentCount: 1, agentNames: ["Claude Code in orbit"]))
        let text = try String(contentsOfFile: paths.lidCheckFile, encoding: .utf8)
        XCTAssertFalse(text.contains("orbit"))
        XCTAssertFalse(text.contains("Your Mac"))
    }

    func testDecodingIsTolerant() throws {
        let (store, paths, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        try write("{\"version\":1,\"last\":{\"verdict\":\"weird\",\"closedAt\":10,\"openedAt\":200,\"cause\":\"nope\",\"future\":5}}",
                  to: paths)
        let saved = store.load()
        XCTAssertEqual(saved.last?.verdict, .inconclusive)
        XCTAssertNil(saved.last?.cause)
        XCTAssertEqual(saved.last?.sleepGaps, [])
        XCTAssertEqual(saved.last?.agentCount, 0)
    }

    func testAResultWithoutTimesIsDroppedButTheMarkerStays() throws {
        let (store, paths, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        try write("{\"version\":1,\"last\":{\"verdict\":\"passed\"},\"pending\":{\"closedAt\":50}}", to: paths)
        let saved = store.load()
        XCTAssertNil(saved.last)
        XCTAssertNotNil(saved.pending)
    }

    func testDamagedAndNewerFilesGiveAnEmptyAnswer() throws {
        let (store, paths, home) = makeStore()
        defer { try? FileManager.default.removeItem(atPath: home) }
        try write("not json at all", to: paths)
        XCTAssertEqual(store.load(), LidCheckSaved())
        try write("{\"version\":99,\"last\":{\"verdict\":\"passed\",\"closedAt\":1,\"openedAt\":100}}", to: paths)
        XCTAssertEqual(store.load(), LidCheckSaved())
    }
}

final class LidCheckTextTests: XCTestCase {

    func testDurations() {
        XCTAssertEqual(LidCheckText.duration(45), "45 s")
        XCTAssertEqual(LidCheckText.duration(60), "1 min")
        XCTAssertEqual(LidCheckText.duration(1200), "20 min")
        XCTAssertEqual(LidCheckText.duration(3600), "1 h")
        XCTAssertEqual(LidCheckText.duration(4337), "1 h 12 min")
    }

    func testAgentNames() {
        XCTAssertEqual(LidCheckText.agentName(tool: "Claude Code", folder: "orbit"), "Claude Code in orbit")
        XCTAssertEqual(LidCheckText.agentName(tool: "Codex", folder: "Codex"), "Codex")
    }

    func testAPassedResultReadFromTheFileSaysAnAgentWithoutAName() {
        let result = LidCheckResult(verdict: .passed, closedAt: at(0), openedAt: at(4337), agentsWorked: true, agentCount: 1)
        XCTAssertEqual(LidCheckText.summary(result), "Lid closed 1 h 12 min. Your Mac stayed awake and an agent kept working.")
    }

    func testTheInconclusiveSentences() {
        let paused = LidCheckResult(verdict: .inconclusive, closedAt: at(0), openedAt: at(600), doubt: .checksPaused)
        XCTAssertEqual(LidCheckText.summary(paused),
                       "Lid closed 10 min. Keel's checks were interrupted for a while, so it can't tell if your Mac stayed awake.")
        XCTAssertNil(LidCheckText.detail(paused))
        XCTAssertFalse(LidCheckText.offersSettings(paused))
    }

    func testTheSettingsLine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let passed = LidCheckResult(verdict: .passed, closedAt: at(0), openedAt: at(4337))
        let clock = LidModeRules.clockText(at(4337))
        XCTAssertEqual(LidCheckText.settingsLine(passed, now: at(4337 + 60), calendar: calendar),
                       "Last lid-closed run: passed today \(clock) \u{00B7} 1 h 12 min")
        XCTAssertEqual(LidCheckText.settingsLine(passed, now: at(4337 + 86_400), calendar: calendar),
                       "Last lid-closed run: passed yesterday \(clock) \u{00B7} 1 h 12 min")
        let failed = LidCheckResult(verdict: .failed, closedAt: at(0), openedAt: at(2280),
                                    sleepGaps: [LidSleepGap(start: at(10), end: at(2280), confirmed: true)],
                                    cause: .settingOff)
        let line = LidCheckText.settingsLine(failed, now: at(2300), calendar: calendar)
        XCTAssertTrue(line.hasPrefix("Last lid-closed run: failed today "))
        XCTAssertTrue(line.hasSuffix("Lid-closed mode was off."))
        XCTAssertTrue(line.contains("slept at \(LidModeRules.clockText(at(10)))"))
    }

    func testTheNotification() {
        let failed = LidCheckResult(verdict: .failed, closedAt: at(0), openedAt: at(2280),
                                    sleepGaps: [LidSleepGap(start: at(10), end: at(2280), confirmed: true)],
                                    cause: .awakeOff)
        XCTAssertEqual(LidCheckText.notificationTitle, "Your Mac slept with the lid closed")
        XCTAssertEqual(LidCheckText.notificationBody(failed),
                       "Your Mac slept at \(LidModeRules.clockText(at(10))). "
                       + "Agent Awake was off, and lid-closed mode only runs while it is on.")
    }

    func testTheWordsAndTheHint() {
        XCTAssertEqual(LidCheckText.word(.passed), "Passed")
        XCTAssertEqual(LidCheckText.word(.failed), "Didn't hold")
        XCTAssertEqual(LidCheckText.word(.inconclusive), "Couldn't tell")
        XCTAssertEqual(LidCheckText.hint, "To test it: start an agent, close the lid for a minute, then open it. Keel checks it.")
    }
}
