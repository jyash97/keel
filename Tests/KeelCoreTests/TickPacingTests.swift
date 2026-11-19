// TickPacingTests.swift
// The tick's rules for very tight memory (TickPacing) and the one-pending-tick flag (PendingFlag).
import XCTest
@testable import KeelCore

final class TickPacingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testOnlyCriticalCountsAsVeryTight() {
        XCTAssertFalse(TickPacing.isVeryTight(.normal))
        XCTAssertFalse(TickPacing.isVeryTight(.warning))
        XCTAssertTrue(TickPacing.isVeryTight(.critical))
    }

    func testKeelsDiskUseIsMeasuredOnceAMinuteAndNeverWhileVeryTight() {
        XCTAssertTrue(TickPacing.selfStorageDue(last: .distantPast, now: now, pressure: .normal))
        XCTAssertFalse(TickPacing.selfStorageDue(last: now.addingTimeInterval(-30), now: now, pressure: .normal))
        XCTAssertTrue(TickPacing.selfStorageDue(last: now.addingTimeInterval(-60), now: now, pressure: .warning))
        XCTAssertFalse(TickPacing.selfStorageDue(last: .distantPast, now: now, pressure: .critical),
                       "a folder walk waits while memory is very tight")
    }

    func testProfilesAreLookedAtLessOftenWhileVeryTightButAtOnceWhenSomethingChanged() {
        let twentyAgo = now.addingTimeInterval(-20)
        XCTAssertTrue(TickPacing.profilesDue(last: twentyAgo, now: now, dirty: false, pressure: .normal))
        XCTAssertTrue(TickPacing.profilesDue(last: twentyAgo, now: now, dirty: false, pressure: .warning))
        XCTAssertFalse(TickPacing.profilesDue(last: twentyAgo, now: now, dirty: false, pressure: .critical))
        XCTAssertTrue(TickPacing.profilesDue(last: now.addingTimeInterval(-60), now: now, dirty: false, pressure: .critical))
        XCTAssertTrue(TickPacing.profilesDue(last: now, now: now, dirty: true, pressure: .critical))
        XCTAssertFalse(TickPacing.profilesDue(last: now.addingTimeInterval(-5), now: now, dirty: false, pressure: .normal))
    }

    func testDockerIsReadLessOftenWhileVeryTight() {
        XCTAssertEqual(TickPacing.dockerInterval(normal: 30, pressure: .normal), 30)
        XCTAssertEqual(TickPacing.dockerInterval(normal: 30, pressure: .warning), 30)
        XCTAssertEqual(TickPacing.dockerInterval(normal: 30, pressure: .critical), 120)
        XCTAssertEqual(TickPacing.dockerInterval(normal: 300, pressure: .critical), 300, "never more often than normal")
    }

    func testATimerFireRightAfterASlowTickIsSkipped() {
        XCTAssertTrue(TickPacing.timerFireShouldRun(lastTickEnded: nil, now: 10), "the first tick always runs")
        // A slow tick ended at 100; the timer's merged fire arrives at once: skipped.
        XCTAssertFalse(TickPacing.timerFireShouldRun(lastTickEnded: 100, now: 100.2))
        // The next regular fire runs.
        XCTAssertTrue(TickPacing.timerFireShouldRun(lastTickEnded: 100, now: 102))
        XCTAssertTrue(TickPacing.timerFireShouldRun(lastTickEnded: 100, now: 101))
        // A clock that went backwards never stalls the ticks.
        XCTAssertTrue(TickPacing.timerFireShouldRun(lastTickEnded: 100, now: 50))
    }

    func testOnlyOneExtraTickIsQueuedUntilItRuns() {
        let flag = PendingFlag()
        XCTAssertTrue(flag.claim(), "the first ask queues a tick")
        XCTAssertFalse(flag.claim(), "a burst of asks while it waits queues nothing more")
        XCTAssertFalse(flag.claim())
        XCTAssertTrue(flag.isPending)
        flag.clear()   // the queued tick starts
        XCTAssertFalse(flag.isPending)
        XCTAssertTrue(flag.claim(), "an ask during that tick queues one more")
    }

    func testThePendingFlagIsSafeFromManyThreads() {
        let flag = PendingFlag()
        let lock = NSLock()
        var granted = 0
        DispatchQueue.concurrentPerform(iterations: 1_000) { _ in
            if flag.claim() {
                lock.lock()
                granted += 1
                lock.unlock()
            }
        }
        XCTAssertEqual(granted, 1)
    }

    // MARK: - The rhythm and the leeway

    func testTheLeewayIsNeverZeroAndWiderWhileThePanelIsClosed() {
        XCTAssertEqual(TickPacing.leewayMillis(forInterval: TickPacing.openInterval), 500)
        XCTAssertEqual(TickPacing.leewayMillis(forInterval: TickPacing.pressureInterval), 2_000)
        XCTAssertEqual(TickPacing.leewayMillis(forInterval: TickPacing.closedInterval), 2_000)
        for interval in [TickPacing.openInterval, TickPacing.pressureInterval, TickPacing.closedInterval] {
            XCTAssertGreaterThan(TickPacing.leewayMillis(forInterval: interval), 0,
                                 "a zero leeway stops macOS from batching Keel's wake-ups")
        }
    }

    func testTheSlowestTickStillFitsTheCpuSampleWindowTheSessionRulesAssume() {
        let longest = TickPacing.closedInterval + Double(TickPacing.closedLeewayMillis) / 1000
        XCTAssertLessThanOrEqual(longest, SessionAssembler.cpuSampleWindow,
                                 "a CPU sample must never reach back further than SessionAssembler.cpuSampleWindow")
        XCTAssertLessThan(TickPacing.openInterval, TickPacing.pressureInterval)
        XCTAssertLessThan(TickPacing.pressureInterval, TickPacing.closedInterval)
    }
}
