// ResetDetectorTests.swift
// Tests for silent usage-limit reset detection: the rule (ResetDetector), the state around it
// (ResetTracker, ResetHistory), the words (ResetNotice, ResetText) and the saved copy (LimitResetStore).
// Pure values and a throw-away UserDefaults suite; nothing here touches real files or settings.
import XCTest
@testable import KeelCore

final class ResetDetectorTests: XCTestCase {

    // MARK: - A fall: restart or older numbers

    func testAFallIsARestartOnlyWhenItIsLargeEndsNearZeroOrTheResetTimeMoved() {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        // Another session's older numbers: one point lower, same window.
        XCTAssertFalse(ResetDetector.fallIsRestart(from: 61, previousResetsAt: due, to: 60, currentResetsAt: due))
        XCTAssertFalse(ResetDetector.fallIsRestart(from: 100, previousResetsAt: due, to: 90.5,
                                                   currentResetsAt: due.addingTimeInterval(240)), "jitter is no move")
        XCTAssertFalse(ResetDetector.fallIsRestart(from: 61, previousResetsAt: nil, to: 55, currentResetsAt: due))
        // Ten points or more, under 2%, or a reset time that moved more than 5 minutes.
        XCTAssertTrue(ResetDetector.fallIsRestart(from: 61, previousResetsAt: due, to: 51, currentResetsAt: due))
        XCTAssertTrue(ResetDetector.fallIsRestart(from: 5, previousResetsAt: due, to: 1.5, currentResetsAt: due))
        XCTAssertTrue(ResetDetector.fallIsRestart(from: 61, previousResetsAt: due, to: 60,
                                                  currentResetsAt: due.addingTimeInterval(5 * 3_600)))
    }

    func testAResetTimeMovedMoreThanTheMarginIsAnotherWindow() {
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(ResetDetector.resetMoved(from: due, to: due.addingTimeInterval(ResetDetector.margin)))
        XCTAssertTrue(ResetDetector.resetMoved(from: due, to: due.addingTimeInterval(ResetDetector.margin + 1)))
        XCTAssertTrue(ResetDetector.resetMoved(from: due, to: due.addingTimeInterval(-ResetDetector.margin - 1)))
        XCTAssertFalse(ResetDetector.resetMoved(from: nil, to: due), "a missing reset time counts as not moved")
        XCTAssertFalse(ResetDetector.resetMoved(from: due, to: nil))
    }

    func testAWindowIsLiveUntilItsResetOrForItsOwnLengthWithoutOne() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(LimitWindowKind.fiveHour.length, 5 * 3_600)
        XCTAssertEqual(LimitWindowKind.weekly.length, 7 * 86_400)
        let ahead = LimitWindow(usedPercent: 91, resetsAt: now.addingTimeInterval(60))
        let ended = LimitWindow(usedPercent: 91, resetsAt: now)
        XCTAssertTrue(ahead.isLive(kind: .fiveHour, observedAt: now.addingTimeInterval(-86_400), now: now),
                      "a reset time ahead wins over the age of the numbers")
        XCTAssertFalse(ended.isLive(kind: .weekly, observedAt: now, now: now))
        let open = LimitWindow(usedPercent: 91, resetsAt: nil)
        XCTAssertTrue(open.isLive(kind: .fiveHour, observedAt: nil, now: now))
        XCTAssertTrue(open.isLive(kind: .fiveHour, observedAt: now.addingTimeInterval(-4 * 3_600), now: now))
        XCTAssertFalse(open.isLive(kind: .fiveHour, observedAt: now.addingTimeInterval(-5 * 3_600), now: now))
        XCTAssertTrue(open.isLive(kind: .weekly, observedAt: now.addingTimeInterval(-5 * 3_600), now: now))
    }

    // MARK: - Helpers

    private let utc = TimeZone(identifier: "UTC")!

    /// A moment in October 2026, UTC (Oct 20 is a Tuesday, Oct 22 a Thursday).
    private func day(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let parts = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    private func snapshot(used: Double, resets: Date?, observed: Date, minutes: Double? = 10080,
                          plan: String? = "plus", limit: String? = "codex", key: String = "/h/.codex",
                          provider: LimitProvider = .codex, login: String? = nil) -> LimitSnapshot {
        LimitSnapshot(provider: provider, accountKey: key, accountLabel: "", usedPercent: used,
                      resetsAt: resets, observedAt: observed, windowMinutes: minutes,
                      planType: plan, limitId: limit, loginTag: login)
    }

    private func reading(weekUsed: Double, weekResets: Date?, observed: Date, fiveUsed: Double? = nil,
                         fiveResets: Date? = nil, limit: String? = "codex", plan: String? = "plus",
                         label: String = "", key: String = "/h/.codex", login: String? = nil,
                         weekMinutes: Double? = 10080, fiveMinutes: Double? = 300) -> LimitReading {
        LimitReading(provider: .codex, accountKey: key, accountLabel: label, observedAt: observed,
                     planType: plan, limitId: limit,
                     fiveHour: fiveUsed.map { LimitWindow(usedPercent: $0, resetsAt: fiveResets) },
                     fiveMinutes: fiveUsed == nil ? nil : fiveMinutes,
                     weekly: LimitWindow(usedPercent: weekUsed, resetsAt: weekResets), weekMinutes: weekMinutes,
                     loginTag: login)
    }

    private func event(window: LimitWindowKind = .weekly, kind: LimitResetKind = .early, until: Date,
                       key: String = "/h/.codex", label: String = "", from: Double = 72, to: Double = 0,
                       since: Date? = nil, due: Date? = nil) -> LimitResetEvent {
        LimitResetEvent(kind: kind, provider: .codex, accountKey: key, accountLabel: label, window: window,
                        previousPercent: from, currentPercent: to,
                        wasDueAt: due ?? until.addingTimeInterval(3 * 86_400), newResetsAt: nil,
                        since: since ?? until.addingTimeInterval(-3_600), until: until)
    }

    // MARK: - The rule: early resets

    func testEarlyWeeklyResetCarriesTheNumbersAndTheTimeRange() {
        let previous = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 5))
        let current = snapshot(used: 0, resets: day(29, 16, 40), observed: day(20, 16, 40))

        let found = ResetDetector.check(previous: previous, current: current, windowKind: .weekly)

        XCTAssertEqual(found?.kind, .early)
        XCTAssertEqual(found?.provider, .codex)
        XCTAssertEqual(found?.accountKey, "/h/.codex")
        XCTAssertEqual(found?.window, .weekly)
        XCTAssertEqual(found?.previousPercent, 72)
        XCTAssertEqual(found?.currentPercent, 0)
        XCTAssertEqual(found?.wasDueAt, day(22, 9, 0))
        XCTAssertEqual(found?.newResetsAt, day(29, 16, 40))
        XCTAssertEqual(found?.since, day(20, 13, 5))
        XCTAssertEqual(found?.until, day(20, 16, 40))
    }

    func testNormalProgressionAndSmallDropsAreNotResets() {
        let due = day(22, 9, 0)
        let before = snapshot(used: 40, resets: due, observed: day(20, 13, 0))
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 45, resets: due, observed: day(20, 14, 0)),
                                         windowKind: .weekly))
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 35, resets: nil, observed: day(20, 14, 0)),
                                         windowKind: .weekly))
    }

    func testADropOfExactlyTenPointsCountsAndNineDoesNot() {
        let due = day(22, 9, 0)
        let before = snapshot(used: 50, resets: due, observed: day(20, 13, 0))
        let ten = snapshot(used: 40, resets: day(29, 9, 0), observed: day(20, 14, 0))
        let nine = snapshot(used: 41, resets: day(29, 9, 0), observed: day(20, 14, 0))
        XCTAssertEqual(ResetDetector.check(previous: before, current: ten, windowKind: .weekly)?.kind, .early)
        XCTAssertNil(ResetDetector.check(previous: before, current: nine, windowKind: .weekly))
    }

    func testAPreviousReadingBelowTenPercentIsNeverAReset() {
        let before = snapshot(used: 9, resets: day(22, 9, 0), observed: day(20, 13, 0))
        let now = snapshot(used: 0, resets: day(29, 9, 0), observed: day(20, 14, 0))
        XCTAssertNil(ResetDetector.check(previous: before, current: now, windowKind: .weekly))
    }

    func testADropWithoutARestartedWindowIsNotAReset() {
        // 60 -> 45 with the same reset time and well above 2%: a lower number, not a new window.
        let due = day(22, 9, 0)
        let before = snapshot(used: 60, resets: due, observed: day(20, 13, 0))
        let lower = snapshot(used: 45, resets: due, observed: day(20, 14, 0))
        XCTAssertNil(ResetDetector.check(previous: before, current: lower, windowKind: .weekly))
        // A reset time that moved by under 5 minutes is the same window.
        let nudged = snapshot(used: 45, resets: due.addingTimeInterval(4 * 60), observed: day(20, 14, 0))
        XCTAssertNil(ResetDetector.check(previous: before, current: nudged, windowKind: .weekly))
    }

    func testAnyOneSignOfARestartIsEnough() {
        let due = day(22, 9, 0)
        let before = snapshot(used: 60, resets: due, observed: day(20, 13, 0))
        // Usage at or under 2% with the same reset time.
        XCTAssertEqual(ResetDetector.check(previous: before, current: snapshot(used: 2, resets: due, observed: day(20, 14, 0)),
                                           windowKind: .weekly)?.kind, .early)
        // A tenth of the earlier usage counts (60 to 6), a little more does not (60 to 7).
        XCTAssertEqual(ResetDetector.check(previous: before, current: snapshot(used: 6, resets: due, observed: day(20, 14, 0)),
                                           windowKind: .weekly)?.kind, .early)
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 7, resets: due, observed: day(20, 14, 0)),
                                         windowKind: .weekly))
        // No reset time any more.
        XCTAssertEqual(ResetDetector.check(previous: before, current: snapshot(used: 30, resets: nil, observed: day(20, 14, 0)),
                                           windowKind: .weekly)?.kind, .early)
        // A reset time more than 5 minutes later.
        XCTAssertEqual(ResetDetector.check(previous: before,
                                           current: snapshot(used: 30, resets: due.addingTimeInterval(6 * 60), observed: day(20, 14, 0)),
                                           windowKind: .weekly)?.kind, .early)
    }

    func testAWindowThatIsAboutToEndIsNotEarly() {
        // Seen 3 minutes before it was due: not early, and not yet at the due time either.
        let due = day(22, 9, 0)
        let before = snapshot(used: 80, resets: due, observed: day(22, 8, 0))
        let close = snapshot(used: 0, resets: day(29, 9, 0), observed: day(22, 8, 57))
        XCTAssertNil(ResetDetector.check(previous: before, current: close, windowKind: .weekly))
        // 6 minutes before: early.
        let earlier = snapshot(used: 0, resets: day(29, 9, 0), observed: day(22, 8, 54))
        XCTAssertEqual(ResetDetector.check(previous: before, current: earlier, windowKind: .weekly)?.kind, .early)
    }

    func testAWindowWithoutAResetTimeCannotBeEarly() {
        let before = snapshot(used: 80, resets: nil, observed: day(20, 13, 0))
        let now = snapshot(used: 0, resets: nil, observed: day(20, 14, 0))
        XCTAssertNil(ResetDetector.check(previous: before, current: now, windowKind: .weekly))
    }

    // MARK: - The rule: scheduled resets

    func testAResetSeenAfterTheDueTimeIsScheduledNotEarly() {
        let due = day(22, 9, 0)
        let before = snapshot(used: 80, resets: due, observed: day(21, 20, 0))
        let after = snapshot(used: 3, resets: day(29, 9, 0), observed: day(22, 10, 30))

        let found = ResetDetector.check(previous: before, current: after, windowKind: .weekly)

        XCTAssertEqual(found?.kind, .scheduled)
        XCTAssertEqual(found?.wasDueAt, due)
        XCTAssertEqual(found?.since, day(21, 20, 0))
        XCTAssertEqual(found?.until, day(22, 10, 30))
        // Exactly at the due time counts as on schedule; a small drop does not count at all.
        let exact = snapshot(used: 3, resets: day(29, 9, 0), observed: due)
        XCTAssertEqual(ResetDetector.check(previous: before, current: exact, windowKind: .weekly)?.kind, .scheduled)
        let small = snapshot(used: 75, resets: day(29, 9, 0), observed: day(22, 10, 30))
        XCTAssertNil(ResetDetector.check(previous: before, current: small, windowKind: .weekly))
    }

    // MARK: - The rule: guards

    func testOlderOrEqualDataIsNeverCompared() {
        let before = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 0))
        let older = snapshot(used: 0, resets: day(29, 9, 0), observed: day(20, 12, 0))
        let same = snapshot(used: 0, resets: day(29, 9, 0), observed: day(20, 13, 0))
        XCTAssertNil(ResetDetector.check(previous: before, current: older, windowKind: .weekly))
        XCTAssertNil(ResetDetector.check(previous: before, current: same, windowKind: .weekly))
    }

    func testAKnownDifferenceInIdentityIsNeverAReset() {
        let before = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 0))
        let observed = day(20, 14, 0)
        let next = day(29, 9, 0)
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, plan: "pro"),
                                         windowKind: .weekly))
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, limit: "codex_other"),
                                         windowKind: .weekly))
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, minutes: 300),
                                         windowKind: .weekly))
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, key: "/h/.codex-work"),
                                         windowKind: .weekly))
        XCTAssertNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, provider: .claude),
                                         windowKind: .weekly))
        // A side that says nothing still compares: only a field both sides have can differ.
        XCTAssertNotNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, plan: nil),
                                            windowKind: .weekly))
        XCTAssertNotNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, limit: nil),
                                            windowKind: .weekly))
        XCTAssertNotNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed, minutes: nil),
                                            windowKind: .weekly))
        // Another login in the same folder is not a reset; no login on one side still compares.
        let signedA = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 0), login: "a")
        XCTAssertNil(ResetDetector.check(previous: signedA, current: snapshot(used: 0, resets: next, observed: observed, login: "b"),
                                         windowKind: .weekly))
        XCTAssertNotNil(ResetDetector.check(previous: signedA, current: snapshot(used: 0, resets: next, observed: observed, login: "a"),
                                            windowKind: .weekly))
        XCTAssertNotNil(ResetDetector.check(previous: signedA, current: snapshot(used: 0, resets: next, observed: observed),
                                            windowKind: .weekly))
        // Control: the same numbers with the same identity are a reset.
        XCTAssertNotNil(ResetDetector.check(previous: before, current: snapshot(used: 0, resets: next, observed: observed),
                                            windowKind: .weekly))
    }

    func testSnapshotsThatSayNothingAboutPlanOrLimitCompareNormally() {
        let before = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 0), minutes: nil, plan: nil, limit: nil)
        let now = snapshot(used: 0, resets: day(29, 9, 0), observed: day(20, 14, 0), minutes: nil, plan: nil, limit: nil)
        XCTAssertEqual(ResetDetector.check(previous: before, current: now, windowKind: .weekly)?.kind, .early)
    }

    // MARK: - The tracker

    func testTrackerFindsTheResetOnTheSecondLookAndKeepsTheNewSnapshot() {
        var tracker = ResetTracker()
        let first = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 13, 5)),
                                    now: day(20, 13, 6))
        XCTAssertTrue(first.events.isEmpty)
        XCTAssertTrue(first.numbersChanged)
        XCTAssertEqual(tracker.snapshots.count, 1)

        let second = tracker.observe(reading(weekUsed: 0, weekResets: day(29, 16, 40), observed: day(20, 16, 40)),
                                     now: day(20, 16, 41))

        XCTAssertEqual(second.events.count, 1)
        XCTAssertEqual(second.events.first?.window, .weekly)
        XCTAssertEqual(tracker.history.count, 1)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 0)
    }

    func testTrackerFindsBothWindowsInOneLook() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 13, 5),
                                    fiveUsed: 55, fiveResets: day(20, 17, 0)), now: day(20, 13, 6))
        let result = tracker.observe(reading(weekUsed: 0, weekResets: day(29, 16, 40), observed: day(20, 14, 40),
                                             fiveUsed: 0, fiveResets: day(20, 19, 40)), now: day(20, 14, 41))
        XCTAssertEqual(result.events.map { $0.window }, [.fiveHour, .weekly])
    }

    func testOlderDataNeverReplacesTheSnapshotSoAFlappingFileCannotRepeatAReset() {
        var tracker = ResetTracker()
        let old = reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 13, 5))
        let fresh = reading(weekUsed: 0, weekResets: day(29, 16, 40), observed: day(20, 16, 40))
        _ = tracker.observe(old, now: day(20, 13, 6))
        XCTAssertEqual(tracker.observe(fresh, now: day(20, 16, 41)).events.count, 1)

        // The log fallback flaps back to the older file, then to the newer one again.
        XCTAssertTrue(tracker.observe(old, now: day(20, 16, 42)).events.isEmpty)
        XCTAssertTrue(tracker.observe(fresh, now: day(20, 16, 43)).events.isEmpty)
        XCTAssertEqual(tracker.history.count, 1)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 0)
    }

    func testTheSameResetWithin30MinutesIsRecordedOnce() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 13, 5)), now: day(20, 13, 6))
        XCTAssertEqual(tracker.observe(reading(weekUsed: 0, weekResets: day(29, 9, 0), observed: day(20, 16, 0)),
                                       now: day(20, 16, 1)).events.count, 1)
        // Usage climbs, then falls again 15 minutes after the first event: the same account and window.
        _ = tracker.observe(reading(weekUsed: 80, weekResets: day(29, 9, 0), observed: day(20, 16, 5)), now: day(20, 16, 6))
        let again = tracker.observe(reading(weekUsed: 4, weekResets: day(30, 9, 0), observed: day(20, 16, 15)),
                                    now: day(20, 16, 16))
        XCTAssertTrue(again.events.isEmpty)
        XCTAssertEqual(tracker.history.count, 1)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 4)
        // An hour later it counts again.
        _ = tracker.observe(reading(weekUsed: 90, weekResets: day(30, 9, 0), observed: day(20, 17, 0)), now: day(20, 17, 1))
        let later = tracker.observe(reading(weekUsed: 1, weekResets: day(31, 9, 0), observed: day(20, 17, 30)),
                                    now: day(20, 17, 31))
        XCTAssertEqual(later.events.count, 1)
        XCTAssertEqual(tracker.history.count, 2)
    }

    func testOnlyTheDefaultCodexBucketIsTracked() {
        // Codex writes the numbers of whichever bucket the last turn used. Only the default bucket
        // ("codex") is watched: the other one gives no event and no snapshot, and never hides the reset
        // of the main one.
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 70, weekResets: day(22, 9, 0), observed: day(20, 13, 0), limit: "codex"),
                            now: day(20, 13, 1))
        let other = tracker.observe(reading(weekUsed: 3, weekResets: day(25, 9, 0), observed: day(20, 14, 0), limit: "codex_other"),
                                    now: day(20, 14, 1))
        XCTAssertTrue(other.events.isEmpty)
        XCTAssertFalse(other.numbersChanged)
        XCTAssertEqual(tracker.snapshots.count, 1)
        let main = tracker.observe(reading(weekUsed: 1, weekResets: day(29, 9, 0), observed: day(20, 15, 0), limit: "codex"),
                                   now: day(20, 15, 1))
        XCTAssertEqual(main.events.count, 1)
        XCTAssertEqual(tracker.snapshots.count, 1)
    }

    func testAnotherPlanInTheSameFolderReplacesTheSnapshotWithoutAnEvent() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 70, weekResets: day(22, 9, 0), observed: day(20, 13, 0), plan: "plus"),
                            now: day(20, 13, 1))
        let switched = tracker.observe(reading(weekUsed: 2, weekResets: day(29, 9, 0), observed: day(20, 14, 0), plan: "pro"),
                                       now: day(20, 14, 1))
        XCTAssertTrue(switched.events.isEmpty)
        XCTAssertTrue(switched.numbersChanged)
        XCTAssertEqual(tracker.snapshots.values.first?.planType, "pro")
    }

    func testAWindowTheAccountDidNotReportKeepsItsSnapshot() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 13, 0),
                                    fiveUsed: 50, fiveResets: day(20, 17, 0)), now: day(20, 13, 1))
        _ = tracker.observe(reading(weekUsed: 73, weekResets: day(22, 9, 0), observed: day(20, 14, 0)), now: day(20, 14, 1))
        XCTAssertEqual(tracker.snapshots.count, 2)
    }

    func testOnlyAMovedSeenTimeIsTouchedNotChanged() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 40, weekResets: day(22, 9, 0), observed: day(20, 13, 0)), now: day(20, 13, 1))
        let same = tracker.observe(reading(weekUsed: 40, weekResets: day(22, 9, 0), observed: day(20, 13, 10)),
                                   now: day(20, 13, 11))
        XCTAssertFalse(same.numbersChanged)
        XCTAssertTrue(same.touched)
        let equalTime = tracker.observe(reading(weekUsed: 40, weekResets: day(22, 9, 0), observed: day(20, 13, 10)),
                                        now: day(20, 13, 12))
        XCTAssertFalse(equalTime.numbersChanged)
        XCTAssertFalse(equalTime.touched)
        let moved = tracker.observe(reading(weekUsed: 41, weekResets: day(22, 9, 0), observed: day(20, 13, 20)),
                                    now: day(20, 13, 21))
        XCTAssertTrue(moved.numbersChanged)
    }

    func testSnapshotsNobodyHasSeenForAMonthAreForgotten() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 40, weekResets: day(22, 9, 0), observed: day(20, 13, 0), key: "/h/.codex-old"),
                            now: day(20, 13, 1))
        XCTAssertEqual(tracker.snapshots.count, 1)
        let later = day(20, 13, 0).addingTimeInterval(31 * 86_400)
        _ = tracker.observe(reading(weekUsed: 5, weekResets: later.addingTimeInterval(3 * 86_400), observed: later,
                                    key: "/h/.codex"), now: later)
        XCTAssertEqual(tracker.snapshots.count, 1)
        XCTAssertEqual(tracker.snapshots.values.first?.accountKey, "/h/.codex")
    }

    // MARK: - History

    func testHistoryIsTrimmedToTwentyNewestFirst() {
        var history: [LimitResetEvent] = []
        for index in 0..<25 {
            let until = day(1, 0, 0).addingTimeInterval(TimeInterval(index) * 86_400)
            history = ResetHistory.adding([event(until: until)], to: history)
        }
        XCTAssertEqual(history.count, 20)
        XCTAssertEqual(history.first?.until, day(1, 0, 0).addingTimeInterval(24 * 86_400))
        XCTAssertEqual(history.last?.until, day(1, 0, 0).addingTimeInterval(5 * 86_400))
    }

    func testHistoryDropsADuplicateWithin30MinutesOnly() {
        let first = event(until: day(20, 16, 0))
        let near = event(until: day(20, 16, 20))
        let far = event(until: day(20, 16, 40))
        let otherWindow = event(window: .fiveHour, until: day(20, 16, 10))
        let otherAccount = event(until: day(20, 16, 10), key: "/h/.codex-work")
        XCTAssertTrue(ResetHistory.isDuplicate(near, in: [first]))
        XCTAssertFalse(ResetHistory.isDuplicate(far, in: [first]))
        XCTAssertFalse(ResetHistory.isDuplicate(otherWindow, in: [first]))
        XCTAssertFalse(ResetHistory.isDuplicate(otherAccount, in: [first]))
        XCTAssertEqual(ResetHistory.adding([near, far], to: [first]).count, 2)
    }

    // MARK: - Notification text

    func testEarlyWeeklyNoticeReadsLikeTheSpec() {
        let early = event(until: day(20, 16, 40), from: 72, to: 0, since: day(20, 13, 5), due: day(22, 9, 0))
        let notices = ResetNotice.make(from: [early], includeScheduled: false, timeZone: utc)
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notices.first?.title, "Codex limits were reset early")
        XCTAssertEqual(notices.first?.body,
                       "Weekly: 72% \u{2192} 0%. It was due Thu 9:00 am. Still 72% at 1:05 pm, 0% by 4:40 pm.")
        XCTAssertEqual(notices.first?.id,
                       "limitreset:codex:/h/.codex:\(Int(day(20, 16, 40).timeIntervalSince1970))")
    }

    func testBothWindowsShareOneNoticeAndASecondAccountIsNamed() {
        let five = event(window: .fiveHour, until: day(20, 16, 40), label: "Work", from: 61, to: 0,
                         since: day(20, 13, 5), due: day(20, 18, 0))
        let week = event(window: .weekly, until: day(20, 16, 40), label: "Work", from: 72, to: 0,
                         since: day(20, 13, 5), due: day(22, 9, 0))
        let notices = ResetNotice.make(from: [five, week], includeScheduled: false, timeZone: utc)
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notices.first?.title, "Codex \u{00B7} Work limits were reset early")
        let lines = (notices.first?.body ?? "").components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("5-hour: 61% \u{2192} 0%. It was due Tue 6:00 pm."))
        XCTAssertTrue(lines[1].hasPrefix("Weekly: 72% \u{2192} 0%."))
    }

    func testScheduledResetsAreOnlyAnnouncedWhenAsked() {
        let scheduled = event(kind: .scheduled, until: day(22, 10, 30), from: 80, to: 3,
                              since: day(21, 20, 0), due: day(22, 9, 0))
        XCTAssertTrue(ResetNotice.make(from: [scheduled], includeScheduled: false, timeZone: utc).isEmpty)
        let asked = ResetNotice.make(from: [scheduled], includeScheduled: true, timeZone: utc)
        XCTAssertEqual(asked.first?.title, "Codex limits reset on schedule")
        XCTAssertEqual(asked.first?.body, "Weekly: 80% \u{2192} 3%. It reset as scheduled (due Thu 9:00 am).")
        // With an early reset of another account, the early one is announced and the scheduled one is not.
        let early = event(until: day(20, 16, 40), key: "/h/.codex-work")
        XCTAssertEqual(ResetNotice.make(from: [scheduled, early], includeScheduled: false, timeZone: utc).count, 1)
    }

    func testARangeAcrossMidnightNamesBothDays() {
        let early = event(until: day(20, 8, 5), from: 72, to: 0, since: day(19, 23, 10), due: day(22, 9, 0))
        let body = ResetNotice.make(from: [early], includeScheduled: false, timeZone: utc).first?.body
        XCTAssertEqual(body, "Weekly: 72% \u{2192} 0%. It was due Thu 9:00 am. Still 72% at Mon 11:10 pm, 0% by Tue 8:05 am.")
    }

    func testHistoryLineAndRowNote() {
        let early = event(until: day(20, 16, 40), from: 72, to: 0)
        XCTAssertEqual(ResetText.historyLine(early, timeZone: utc), "Codex \u{00B7} Weekly \u{00B7} reset early \u{00B7} Oct 20 4:40 pm \u{00B7} 72% \u{2192} 0%")
        let work = event(window: .fiveHour, kind: .scheduled, until: day(20, 16, 40), label: "Work", from: 90, to: 4)
        XCTAssertEqual(ResetText.historyLine(work, timeZone: utc),
                       "Codex \u{00B7} Work \u{00B7} 5-hour \u{00B7} reset on schedule \u{00B7} Oct 20 4:40 pm \u{00B7} 90% \u{2192} 4%")
        XCTAssertEqual(ResetText.noteLine(early, now: day(20, 18, 0), timeZone: utc), "Reset early \u{00B7} today 4:40 pm")
        XCTAssertEqual(ResetText.noteLine(early, now: day(21, 9, 0), timeZone: utc), "Reset early \u{00B7} yesterday 4:40 pm")
    }

    func testTheRowNoteIsForEarlyResetsOfThatAccountInTheLastDay() {
        let early = event(until: day(20, 16, 40))
        let scheduled = event(kind: .scheduled, until: day(20, 17, 40))
        let other = event(until: day(20, 18, 0), key: "/h/.codex-work")
        let events = [other, scheduled, early]
        let now = day(20, 20, 0)
        XCTAssertEqual(ResetText.latestEarly(in: events, provider: .codex, accountKey: "/h/.codex", now: now)?.until,
                       day(20, 16, 40))
        XCTAssertNil(ResetText.latestEarly(in: events, provider: .claude, accountKey: "/h/.codex", now: now))
        XCTAssertNil(ResetText.latestEarly(in: events, provider: .codex, accountKey: "/h/.codex",
                                           now: day(21, 16, 41)))
        XCTAssertNotNil(ResetText.latestEarly(in: events, provider: .codex, accountKey: "/h/.codex",
                                              now: day(21, 16, 39)))
    }

    // MARK: - Saved copy

    func testSnapshotsAndHistoryRoundTrip() {
        let suite = "tend-test-" + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { return XCTFail("no defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LimitResetStore(defaults: defaults)
        XCTAssertTrue(store.loadSnapshots().isEmpty)
        XCTAssertTrue(store.loadHistory().isEmpty)

        let one = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 5), login: "ab12cd34ef56")
        let two = snapshot(used: 3, resets: nil, observed: day(20, 13, 5), minutes: nil, plan: nil, limit: nil, key: "/h/.claude", provider: .claude)
        store.saveSnapshots(["a": one, "b": two])
        store.saveHistory([event(until: day(20, 16, 40))])

        XCTAssertEqual(store.loadSnapshots(), ["a": one, "b": two])
        XCTAssertEqual(store.loadHistory(), [event(until: day(20, 16, 40))])
    }

    func testDecodingToleratesJunk() throws {
        let good = snapshot(used: 72, resets: day(22, 9, 0), observed: day(20, 13, 5))
        let goodData = try JSONEncoder().encode(good)
        let goodJSON = String(decoding: goodData, as: UTF8.self)
        let text = "{\"ok\": \(goodJSON), \"number\": 5, \"empty\": {}, \"badProvider\": {\"provider\": \"x\", \"key\": \"k\", \"used\": 1, \"observed\": 5}, \"noTime\": {\"provider\": \"codex\", \"key\": \"k\", \"used\": 1}}"
        let decoded = LimitResetStore.decodeSnapshots(Data(text.utf8))
        XCTAssertEqual(Array(decoded.keys), ["ok"])
        XCTAssertEqual(decoded["ok"], good)

        XCTAssertTrue(LimitResetStore.decodeSnapshots(Data("not json".utf8)).isEmpty)
        XCTAssertTrue(LimitResetStore.decodeSnapshots(Data("[1, 2]".utf8)).isEmpty)
        XCTAssertTrue(LimitResetStore.decodeSnapshots(nil).isEmpty)

        let goodEvent = event(until: day(20, 16, 40))
        let eventData = try JSONEncoder().encode(goodEvent)
        let eventJSON = String(decoding: eventData, as: UTF8.self)
        let list = "[\(eventJSON), 5, {}, {\"kind\": \"early\"}]"
        XCTAssertEqual(LimitResetStore.decodeHistory(Data(list.utf8)), [goodEvent])
        XCTAssertTrue(LimitResetStore.decodeHistory(Data("{}".utf8)).isEmpty)
        XCTAssertTrue(LimitResetStore.decodeHistory(nil).isEmpty)
    }

    func testTheSavedHistoryIsTrimmedWhenRead() throws {
        var events: [LimitResetEvent] = []
        for index in 0..<30 {
            events.append(event(until: day(1, 0, 0).addingTimeInterval(TimeInterval(index) * 86_400)))
        }
        let data = try JSONEncoder().encode(events)
        XCTAssertEqual(LimitResetStore.decodeHistory(data).count, 20)
    }

    // MARK: - Settings

    func testTheTwoSwitchesHaveTheDefaultsTheSpecGives() throws {
        XCTAssertTrue(Config().notifyLimitReset)
        XCTAssertFalse(Config().notifyScheduledReset)
        let old = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        XCTAssertTrue(old.notifyLimitReset)
        XCTAssertFalse(old.notifyScheduledReset)
        let wrong = try JSONDecoder().decode(Config.self, from: Data("{\"notifyLimitReset\": \"no\", \"notifyScheduledReset\": 7}".utf8))
        XCTAssertTrue(wrong.notifyLimitReset)
        XCTAssertFalse(wrong.notifyScheduledReset)
        let original = Config(notifyLimitReset: false, notifyScheduledReset: true)
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(original))
        XCTAssertFalse(back.notifyLimitReset)
        XCTAssertTrue(back.notifyScheduledReset)
    }

    // MARK: - What the second review added

    /// A weekly-only Claude event for the "same server window" tests.
    private func claudeEvent(key: String, due: Date, next: Date?, until: Date) -> LimitResetEvent {
        LimitResetEvent(kind: .early, provider: .claude, accountKey: key, accountLabel: "", window: .weekly,
                        previousPercent: 72, currentPercent: 0, wasDueAt: due, newResetsAt: next,
                        since: until.addingTimeInterval(-3_600), until: until)
    }

    func testAMissingPlanOrWindowLengthKeepsTheLastKnownOne() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 13, 0), plan: "plus"),
                            now: day(20, 13, 1))
        // A header snapshot: no plan_type, no window length.
        let second = tracker.observe(reading(weekUsed: 0, weekResets: day(29, 9, 0), observed: day(20, 16, 0),
                                             plan: nil, weekMinutes: nil), now: day(20, 16, 1))
        XCTAssertEqual(second.events.count, 1)
        XCTAssertEqual(tracker.snapshots.values.first?.planType, "plus")
        XCTAssertEqual(tracker.snapshots.values.first?.windowMinutes, 10080)
    }

    func testStaleNumbersWithAFreshTimeNeverRepeatAReset() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 12, 0)), now: day(20, 12, 1))
        let reset = tracker.observe(reading(weekUsed: 0, weekResets: day(27, 9, 0), observed: day(20, 13, 0)),
                                    now: day(20, 13, 1))
        XCTAssertEqual(reset.events.count, 1)
        // The old numbers come back with a fresh time stamp: the reset time went back, so they are older.
        let stale = tracker.observe(reading(weekUsed: 72, weekResets: day(22, 9, 0), observed: day(20, 15, 0)),
                                    now: day(20, 15, 1))
        XCTAssertTrue(stale.events.isEmpty)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 0)
        let live = tracker.observe(reading(weekUsed: 1, weekResets: day(27, 9, 0), observed: day(20, 15, 10)),
                                   now: day(20, 15, 11))
        XCTAssertTrue(live.events.isEmpty)
        XCTAssertEqual(tracker.history.count, 1)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 1)
    }

    func testAReadingWhoseWindowHadAlreadyEndedIsSkipped() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 40, weekResets: day(22, 9, 0), observed: day(20, 12, 0)), now: day(20, 12, 1))
        // Stamped on Oct 27, but its own window ended on Oct 22: leftover numbers.
        let stale = tracker.observe(reading(weekUsed: 90, weekResets: day(22, 9, 0), observed: day(27, 8, 0)),
                                    now: day(27, 8, 1))
        XCTAssertTrue(stale.events.isEmpty)
        XCTAssertFalse(stale.numbersChanged)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 40)
        // A live reading whose window began at the due time (start Oct 22 10:00) is a scheduled reset.
        let live = tracker.observe(reading(weekUsed: 21, weekResets: day(29, 10, 0), observed: day(27, 10, 0)),
                                   now: day(27, 10, 1))
        XCTAssertEqual(live.events.count, 1)
        XCTAssertEqual(live.events.first?.kind, .scheduled)
        XCTAssertEqual(tracker.history.filter { $0.kind == .early }.count, 0)
    }

    func testALowNumberWithTheSameResetTimeNeedsASecondLook() {
        let due = day(22, 9, 0)
        // Confirm path: a second, higher reading that is still a drop proves the numbers are live.
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 60, weekResets: due, observed: day(20, 13, 0)), now: day(20, 13, 1))
        let held = tracker.observe(reading(weekUsed: 2, weekResets: due, observed: day(20, 14, 0)), now: day(20, 14, 1))
        XCTAssertTrue(held.events.isEmpty)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 60)
        let same = tracker.observe(reading(weekUsed: 2, weekResets: due, observed: day(20, 14, 30)), now: day(20, 14, 31))
        XCTAssertTrue(same.events.isEmpty)
        let confirmed = tracker.observe(reading(weekUsed: 3, weekResets: due, observed: day(20, 15, 0)), now: day(20, 15, 1))
        XCTAssertEqual(confirmed.events.count, 1)
        XCTAssertEqual(confirmed.events.first?.kind, .early)
        XCTAssertEqual(confirmed.events.first?.until, day(20, 14, 0))
        XCTAssertEqual(confirmed.events.first?.currentPercent, 2)
        XCTAssertEqual(tracker.snapshots.values.first?.usedPercent, 3)

        // Cancel path: the next fresh reading shows the real high number, so the held event is dropped.
        var other = ResetTracker()
        _ = other.observe(reading(weekUsed: 60, weekResets: due, observed: day(20, 13, 0)), now: day(20, 13, 1))
        let pending = other.observe(reading(weekUsed: 1, weekResets: due, observed: day(20, 14, 0)), now: day(20, 14, 1))
        XCTAssertTrue(pending.events.isEmpty)
        let back = other.observe(reading(weekUsed: 61, weekResets: due, observed: day(20, 14, 5)), now: day(20, 14, 6))
        XCTAssertTrue(back.events.isEmpty)
        XCTAssertEqual(other.snapshots.values.first?.usedPercent, 61)
        let later = other.observe(reading(weekUsed: 62, weekResets: due, observed: day(20, 14, 10)), now: day(20, 14, 11))
        XCTAssertTrue(later.events.isEmpty)
        XCTAssertTrue(other.history.isEmpty)
    }

    func testAnotherLoginStartsAgainWithoutAnEvent() {
        var tracker = ResetTracker()
        _ = tracker.observe(reading(weekUsed: 70, weekResets: day(22, 9, 0), observed: day(20, 13, 0), login: "a"),
                            now: day(20, 13, 1))
        let switched = tracker.observe(reading(weekUsed: 5, weekResets: day(27, 9, 0), observed: day(20, 14, 0), login: "b"),
                                       now: day(20, 14, 1))
        XCTAssertTrue(switched.events.isEmpty)
        XCTAssertTrue(switched.numbersChanged)
        XCTAssertEqual(tracker.snapshots.values.first?.loginTag, "b")

        // A reading without a tag keeps the last known one.
        let unsigned = tracker.observe(reading(weekUsed: 80, weekResets: day(27, 9, 0), observed: day(20, 15, 0)),
                                       now: day(20, 15, 1))
        XCTAssertTrue(unsigned.events.isEmpty)
        XCTAssertEqual(tracker.snapshots.values.first?.loginTag, "b")

        // So the comparison runs, and a real drop is found.
        let drop = tracker.observe(reading(weekUsed: 0, weekResets: day(31, 9, 0), observed: day(20, 16, 0)),
                                   now: day(20, 16, 1))
        XCTAssertEqual(drop.events.count, 1)
        XCTAssertEqual(drop.events.first?.kind, .early)
        XCTAssertEqual(drop.events.first?.previousPercent, 80)
    }

    func testAResetSeenAfterTheDueTimeIsEarlyWhenTheNewWindowBeganBefore() {
        let before = snapshot(used: 72, resets: day(22, 9, 0), observed: day(19, 12, 0))
        // Seen Oct 23 10:00 with a window that ends Oct 28 10:00: it began Oct 21 10:00, before it was due.
        let after = snapshot(used: 5, resets: day(28, 10, 0), observed: day(23, 10, 0))
        let found = ResetDetector.check(previous: before, current: after, windowKind: .weekly)
        XCTAssertEqual(found?.kind, .early)
        XCTAssertEqual(found?.until, day(23, 10, 0))
        if let found = found {
            XCTAssertTrue(ResetText.noticeLine(found, timeZone: utc).contains("but a new window started before then"))
        } else {
            XCTFail("expected an early event")
        }
        // Control: a window that began at the first use after the due time is on schedule.
        let later = snapshot(used: 5, resets: day(30, 10, 0), observed: day(23, 10, 0))
        XCTAssertEqual(ResetDetector.check(previous: before, current: later, windowKind: .weekly)?.kind, .scheduled)
        // Control: a start within an hour before the due time is rounding, not an early reset.
        let rounded = snapshot(used: 5, resets: day(29, 8, 30), observed: day(23, 10, 0))
        XCTAssertEqual(ResetDetector.check(previous: before, current: rounded, windowKind: .weekly)?.kind, .scheduled)
    }

    func testAClockThatRanAheadDoesNotBlindTheTracker() {
        let now = day(20, 12, 0)
        let ahead = snapshot(used: 72, resets: day(25, 9, 0), observed: now.addingTimeInterval(2 * 86_400))
        let key = ResetTracker.key(provider: .codex, accountKey: "/h/.codex", window: .weekly, limitId: "codex")
        var tracker = ResetTracker(snapshots: [key: ahead])

        // A normal reading replaces it, with no event.
        let normal = tracker.observe(reading(weekUsed: 5, weekResets: day(25, 9, 0), observed: now), now: now)
        XCTAssertTrue(normal.events.isEmpty)
        XCTAssertTrue(normal.numbersChanged)
        XCTAssertEqual(tracker.snapshots[key]?.usedPercent, 5)
        XCTAssertEqual(tracker.snapshots[key]?.observedAt, now)

        // A reading stamped two hours ahead of the clock is skipped.
        let future = tracker.observe(reading(weekUsed: 50, weekResets: day(25, 9, 0), observed: now.addingTimeInterval(2 * 3_600)),
                                     now: now)
        XCTAssertTrue(future.events.isEmpty)
        XCTAssertFalse(future.numbersChanged)
        XCTAssertFalse(future.touched)
        XCTAssertEqual(tracker.snapshots[key]?.usedPercent, 5)
    }

    func testAMonthOldReadingIsNotSavedAgainAndAgain() {
        var tracker = ResetTracker()
        let observed = day(1, 0, 0)
        let now = observed.addingTimeInterval(31 * 86_400)
        let old = reading(weekUsed: 40, weekResets: observed.addingTimeInterval(3 * 86_400), observed: observed)
        let first = tracker.observe(old, now: now)
        let second = tracker.observe(old, now: now)
        XCTAssertFalse(first.numbersChanged)
        XCTAssertFalse(second.numbersChanged)
        XCTAssertTrue(tracker.snapshots.isEmpty)
    }

    func testScheduledResetsCannotPushEarlyOnesOut() {
        var events: [LimitResetEvent] = []
        for index in 0..<3 {
            events.append(event(kind: .early, until: day(2 + index, 0, 0)))
        }
        // Newer than the early ones and more than 30 minutes apart, so none is a duplicate.
        for index in 0..<25 {
            events.append(event(kind: .scheduled, until: day(15, 0, 0).addingTimeInterval(TimeInterval(index) * 3_600)))
        }
        let kept = ResetHistory.adding(events, to: [])
        let early = kept.filter { $0.kind == .early }
        let scheduled = kept.filter { $0.kind == .scheduled }
        XCTAssertEqual(early.count, 3)
        XCTAssertEqual(scheduled.count, 5)
        XCTAssertEqual(scheduled.first?.until, day(15, 0, 0).addingTimeInterval(24 * 3_600))
        XCTAssertEqual(scheduled.last?.until, day(15, 0, 0).addingTimeInterval(20 * 3_600))
    }

    func testTheSameServerWindowFromTwoFoldersIsAnnouncedOnce() {
        let due = day(22, 9, 0)
        let next = day(29, 10, 0)
        let a = claudeEvent(key: "/h/.claude", due: due, next: next, until: day(20, 16, 40))
        let b = claudeEvent(key: "/h/.claude-work", due: due, next: next, until: day(20, 16, 42))
        XCTAssertTrue(ResetNotice.make(from: [b], includeScheduled: false, alreadyNoticed: [a], timeZone: utc).isEmpty)
        XCTAssertEqual(ResetNotice.make(from: [a, b], includeScheduled: false, timeZone: utc).count, 1)

        // No new reset time on one side, or due times 10 minutes apart: not provably the same window.
        let noNext = claudeEvent(key: "/h/.claude-work", due: due, next: nil, until: day(20, 16, 42))
        XCTAssertEqual(ResetNotice.make(from: [noNext], includeScheduled: false, alreadyNoticed: [a], timeZone: utc).count, 1)
        let otherDue = claudeEvent(key: "/h/.claude-work", due: due.addingTimeInterval(10 * 60), next: next,
                                   until: day(20, 16, 42))
        XCTAssertEqual(ResetNotice.make(from: [otherDue], includeScheduled: false, alreadyNoticed: [a], timeZone: utc).count, 1)
    }

    func testNoticeIdsAreUniquePerLook() {
        let first = ResetNotice.make(from: [event(until: day(20, 16, 40))], includeScheduled: false, timeZone: utc)
        let second = ResetNotice.make(from: [event(until: day(21, 16, 40))], includeScheduled: false, timeZone: utc)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.count, 1)
        XCTAssertNotEqual(first.first?.id, second.first?.id)
        XCTAssertTrue(first.first?.id.hasPrefix("limitreset:codex:/h/.codex:") ?? false)
        XCTAssertTrue(second.first?.id.hasPrefix("limitreset:codex:/h/.codex:") ?? false)
    }

    func testLongRangesNameTheDate() {
        let early = event(until: day(21, 7, 0), from: 72, to: 0, since: day(14, 8, 0), due: day(24, 9, 0))
        let body = ResetNotice.make(from: [early], includeScheduled: false, timeZone: utc).first?.body
        XCTAssertEqual(body, "Weekly: 72% \u{2192} 0%. It was due Sat 9:00 am. Still 72% at Oct 14 8:00 am, 0% by Oct 21 7:00 am.")
    }

    func testLoginTagIsAShortHashNeverTheEmail() {
        let tag = LimitLogin.tag(email: " Me@Work.com ")
        XCTAssertEqual(tag, LimitLogin.tag(email: "me@work.com"))
        XCTAssertEqual(tag?.count, 12)
        XCTAssertFalse((tag ?? "").contains("work"))
        XCTAssertNil(LimitLogin.tag(email: ""))
        XCTAssertNil(LimitLogin.tag(email: "  "))

        func limits(five: LimitWindow?, week: LimitWindow?) -> ProfileLimits {
            ProfileLimits(profileDir: "/h/.claude", fiveHour: five, weekly: week, asOf: day(20, 13, 0))
        }
        let base = limits(five: LimitWindow(usedPercent: 30, resetsAt: day(20, 17, 0)),
                          week: LimitWindow(usedPercent: 50, resetsAt: day(22, 9, 0)))
        XCTAssertTrue(LimitLogin.needsCheck(previous: nil, current: base))
        XCTAssertFalse(LimitLogin.needsCheck(previous: base, current: base))
        // Usage that only climbs, with the same reset time, needs no look.
        let climbing = limits(five: LimitWindow(usedPercent: 35, resetsAt: day(20, 17, 0)),
                              week: LimitWindow(usedPercent: 52, resetsAt: day(22, 9, 0)))
        XCTAssertFalse(LimitLogin.needsCheck(previous: base, current: climbing))
        // A reset time that moved by 6 minutes does, by 4 minutes does not.
        let moved6 = limits(five: LimitWindow(usedPercent: 30, resetsAt: day(20, 17, 6)),
                            week: LimitWindow(usedPercent: 50, resetsAt: day(22, 9, 0)))
        let moved4 = limits(five: LimitWindow(usedPercent: 30, resetsAt: day(20, 17, 4)),
                            week: LimitWindow(usedPercent: 50, resetsAt: day(22, 9, 0)))
        XCTAssertTrue(LimitLogin.needsCheck(previous: base, current: moved6))
        XCTAssertFalse(LimitLogin.needsCheck(previous: base, current: moved4))
        // Usage that fell does, and so does a window that appeared.
        let fell = limits(five: LimitWindow(usedPercent: 30, resetsAt: day(20, 17, 0)),
                          week: LimitWindow(usedPercent: 10, resetsAt: day(22, 9, 0)))
        XCTAssertTrue(LimitLogin.needsCheck(previous: base, current: fell))
        let weeklyOnly = limits(five: nil, week: LimitWindow(usedPercent: 50, resetsAt: day(22, 9, 0)))
        XCTAssertTrue(LimitLogin.needsCheck(previous: weeklyOnly, current: base))
    }
}
