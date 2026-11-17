// OnboardingModelTests.swift
// The first-launch introduction as pure functions of time: the easing, each step's motion, the words with
// the person's real numbers, and the playback value (advance, jump, next, reduce motion). No UI here.
import XCTest
@testable import KeelCore

final class OnboardingModelTests: XCTestCase {
    private typealias M = OnboardingModel

    // MARK: - The easing

    func testEaseStartsAtZeroEndsAtOneAndNeverGoesBackOrOvershoots() {
        XCTAssertEqual(M.ease(0), 0)
        XCTAssertEqual(M.ease(1), 1)
        XCTAssertEqual(M.ease(-3), 0)
        XCTAssertEqual(M.ease(7), 1)
        var last = 0.0
        for i in 0...200 {
            let value = M.ease(Double(i) / 200)
            XCTAssertGreaterThanOrEqual(value, last - 1e-9, "monotonic at \(i)")
            XCTAssertLessThanOrEqual(value, 1 + 1e-9, "no overshoot at \(i)")
            last = value
        }
    }

    func testEaseIsQuickAtTheStart() {
        // cubic-bezier(.2, .8, .2, 1): well over half done a quarter of the way in.
        XCTAssertGreaterThan(M.ease(0.25), 0.55)
        XCTAssertLessThan(M.ease(0.5), 1)
    }

    func testProgressAndLinear() {
        XCTAssertEqual(M.progress(0.2, start: 0.5, duration: 1), 0)
        XCTAssertEqual(M.progress(2, start: 0.5, duration: 1), 1)
        XCTAssertEqual(M.linear(1.0, start: 0.5, duration: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(M.progress(1, start: 1, duration: 0), 1, "a zero duration is a step, not a division")
        XCTAssertEqual(M.linear(0.5, start: 1, duration: 0), 0)
    }

    // MARK: - A step in and out

    func testAStepFadesInAndOutExceptTheLastOneWhichStays() {
        XCTAssertEqual(M.sceneOpacity(0, isLast: false), 0)
        XCTAssertEqual(M.sceneOpacity(1.5, isLast: false), 1, accuracy: 1e-9)
        XCTAssertEqual(M.sceneOpacity(M.stepSeconds, isLast: false), 0, accuracy: 1e-9)
        XCTAssertEqual(M.sceneOpacity(M.stepSeconds, isLast: true), 1, accuracy: 1e-9, "the last step does not leave")
        XCTAssertEqual(M.sceneOpacity(M.settled, isLast: false), 1)
        XCTAssertEqual(M.sceneOffset(0, isLast: false), M.risePoints, accuracy: 1e-9)
        XCTAssertEqual(M.sceneOffset(1.5, isLast: false), 0, accuracy: 1e-9)
        XCTAssertEqual(M.sceneOffset(M.settled, isLast: true), 0)
        XCTAssertEqual(M.sceneOffset(M.stepSeconds, isLast: false), -M.exitPoints, accuracy: 1e-9)
    }

    func testRevealRisesFiveToZero() {
        XCTAssertEqual(M.revealOffset(0), 5)
        XCTAssertEqual(M.revealOffset(1), 0)
        XCTAssertEqual(M.reveal(0, at: 1), 0)
        XCTAssertEqual(M.reveal(10, at: 1), 1)
    }

    // MARK: - Shape of the tour

    func testTheTourIsSixStepsOfFiveSecondsAboutThirtyInAll() {
        XCTAssertEqual(M.stepCount, 6)
        XCTAssertEqual(M.stepSeconds, 5.0)
        XCTAssertEqual(M.totalSeconds, 30.0, accuracy: 1e-9)
        XCTAssertFalse(M.isLast(step: 4))
        XCTAssertTrue(M.isLast(step: 5))
        XCTAssertTrue(M.isLast(step: 99))
    }

    func testEveryPieceHasArrivedBeforeItsStepStartsToLeave() {
        let leaves = M.stepSeconds - M.exitSeconds
        let arrivals: [(String, TimeInterval)] = [
            ("sentence of step 1", M.Mark.bodyAt + M.enterSeconds),
            ("last chip", M.Chips.arrivesAt(index: M.Chips.words.count - 1) + M.enterSeconds),
            ("outline fade", M.Mark.strokeFadeStart + M.Mark.strokeFadeDuration),
            ("waterline", M.Mark.waterlineStart + M.Mark.waterlineDuration),
            ("meter fill", M.Meter.fillStart + M.Meter.fillDuration),
            ("pause marker", M.Meter.markerAt + M.enterSeconds),
            ("session row", M.Needs.rowAt + M.enterSeconds),
            ("needs you", M.Needs.switchAt + M.Needs.switchSeconds),
            ("last example row", M.stopTime(row: M.exampleRows.count - 1) + M.tickSeconds),
            ("last more row", 0.3 + 0.25 * Double(M.moreRows.count - 1) + M.enterSeconds)
        ]
        for (name, end) in arrivals {
            XCTAssertLessThan(end, leaves, "\(name) must be in before the step fades out")
        }
        XCTAssertLessThan(M.readyBarReveal(0), 0.01, "the last step's bar arrives, it is not there at once")
        XCTAssertEqual(M.readyBarReveal(M.settled), 1)
    }

    // MARK: - Step 1

    func testTheMarkDrawsThenFillsThenDropsItsOutline() {
        XCTAssertEqual(M.Mark.stroke(0), 0)
        XCTAssertGreaterThan(M.Mark.stroke(0.8), 0.3)
        XCTAssertEqual(M.Mark.stroke(M.Mark.strokeStart + M.Mark.strokeDuration), 1, accuracy: 1e-9)
        XCTAssertEqual(M.Mark.fill(1.0), 0)
        XCTAssertEqual(M.Mark.fill(M.settled), 1)
        XCTAssertEqual(M.Mark.strokeOpacity(1.0), 1)
        XCTAssertEqual(M.Mark.strokeOpacity(M.settled), 0, "only the fill remains")
        XCTAssertEqual(M.Mark.waterline(M.settled), 1)
        XCTAssertLessThan(M.Mark.titleAt, M.Mark.bodyAt)
        XCTAssertLessThan(M.Mark.fillStart, M.Mark.strokeFadeStart, "the fill starts before the outline goes")
    }

    func testSixChipsNameWhatIsComingAndArriveOneByOne() {
        XCTAssertEqual(M.Chips.words, ["Limits", "Alerts", "Cleanup", "Awake", "Accounts", "Skills"])
        XCTAssertGreaterThanOrEqual(M.Chips.firstAt, M.Mark.bodyAt, "the chips come after the sentence")
        XCTAssertEqual(M.Chips.reveal(0, index: 0), 0)
        XCTAssertEqual(M.Chips.reveal(M.settled, index: 5), 1)
        XCTAssertEqual(M.Chips.arrivesAt(index: 3), M.Chips.firstAt + 0.3, accuracy: 1e-9)
        XCTAssertGreaterThan(M.Chips.reveal(M.Chips.firstAt + 0.3, index: 0), M.Chips.reveal(M.Chips.firstAt + 0.3, index: 5),
                             "an earlier chip is further along")
    }

    // MARK: - Step 2

    func testThePauseLineUsesTheRealSettingWhenItIsUsable() {
        XCTAssertEqual(M.limit(from: 80), 80)
        XCTAssertEqual(M.limit(from: 100), 100)
        XCTAssertEqual(M.limit(from: 0), 90)
        XCTAssertEqual(M.limit(from: -5), 90)
        XCTAssertEqual(M.limit(from: 250), 90)
        XCTAssertEqual(M.lineLabel(limit: 70), "pause at 70%")
        XCTAssertEqual(M.lineLabel(limit: 0), "pause at 90%")
        XCTAssertEqual(M.copy(step: 1, limit: 75).body, "See Claude and Codex usage in the menu bar. Keel can pause agents at 75%, not 100%.")
        XCTAssertTrue(M.copy(step: 1, limit: 0).body.contains("at 90%"))
        XCTAssertEqual(M.copy(step: 1, limit: 100).body, "See Claude and Codex usage in the menu bar. Keel can pause agents just before 100%.")
    }

    func testTheBarShowsTheRealFiveHourNumberOrAClearlyLabelledSample() {
        let real = M.limitReading(provider: "Codex", percent: 41.6)
        XCTAssertFalse(real.isSample)
        XCTAssertEqual(real.title, "Codex \u{00B7} 5-hour limit")
        XCTAssertEqual(real.percentText, "42%")
        XCTAssertEqual(real.label, "Your usage now")
        XCTAssertEqual(M.limitReading(provider: "Claude", percent: 250).percent, 100, "clamped")
        XCTAssertEqual(M.limitReading(provider: "Claude", percent: -3).percent, 0)
        XCTAssertEqual(M.limitReading(provider: "Claude", percent: 0).percentText, "0%", "a reset window is a real 0%")

        for sample in [M.limitReading(provider: nil, percent: nil),
                       M.limitReading(provider: "Claude", percent: nil),
                       M.limitReading(provider: nil, percent: 50),
                       M.limitReading(provider: "", percent: 50),
                       M.limitReading(provider: "Claude", percent: Double.nan),
                       M.limitReading(provider: "Claude", percent: Double.infinity)] {
            XCTAssertTrue(sample.isSample)
            XCTAssertEqual(sample.percent, M.sampleLimitPercent)
            XCTAssertEqual(sample.label, M.exampleLabel)
            XCTAssertEqual(sample.title, "Claude \u{00B7} 5-hour limit")
        }
        XCTAssertLessThan(M.sampleLimitPercent, Double(M.defaultLimit), "the sample sits below the pause line")
    }

    func testTheBarFillsUpToTheNumberAndStaysThere() {
        XCTAssertEqual(M.Meter.fill(0, percent: 62), 0)
        XCTAssertEqual(M.Meter.fill(M.settled, percent: 62), 62, accuracy: 1e-9)
        XCTAssertEqual(M.Meter.fill(M.settled, percent: 140), 100, accuracy: 1e-9, "never past the end of the bar")
        var last = 0.0
        for i in 0...60 {
            let value = M.Meter.fill(Double(i) * 0.05, percent: 80)
            XCTAssertGreaterThanOrEqual(value, last - 1e-9)
            last = value
        }
        XCTAssertEqual(M.Meter.marker(0), 0)
        XCTAssertEqual(M.Meter.marker(M.settled), 1)
        XCTAssertEqual(M.Meter.number(M.settled), 1)
        XCTAssertLessThan(M.Meter.fillStart, M.Meter.markerAt)
    }

    // MARK: - Step 3

    func testTheExampleSessionTurnsFromWorkingToNeedsYouWithJump() {
        XCTAssertEqual(M.Needs.name, "api")
        XCTAssertEqual(M.Needs.needsWord, "Needs you")
        XCTAssertEqual(M.Needs.jumpWord, "Jump")
        XCTAssertEqual(M.Needs.row(0), 0)
        XCTAssertEqual(M.Needs.row(M.settled), 1)
        XCTAssertEqual(M.Needs.needs(0), 0)
        XCTAssertEqual(M.Needs.needs(M.Needs.switchAt - 0.01), 0)
        XCTAssertEqual(M.Needs.needs(M.settled), 1, "Reduce motion shows the finished state")
        XCTAssertLessThan(M.Needs.rowAt, M.Needs.switchAt)
        XCTAssertTrue(M.Needs.accessibilityText.contains("Needs you"), "the colour is never the only signal")
    }

    // MARK: - Step 4

    func testTheExampleRowsFreeTwelvePointEightGigabytes() {
        XCTAssertEqual(M.exampleRows.map { $0.name }, ["next-server", "vite", "Codex helper"])
        XCTAssertEqual(M.freedTexts, ["0 GB", "3.2 GB", "6.3 GB", "12.8 GB"])
        XCTAssertEqual(M.freedText(stopped: -1), "0 GB")
        XCTAssertEqual(M.freedText(stopped: 99), "12.8 GB")
        XCTAssertEqual(M.exampleLabel, "Example")
    }

    func testRowsStopOneAfterAnotherWithTheSpecGap() {
        XCTAssertEqual(M.stopGap, 0.35)
        XCTAssertEqual(M.stopTime(row: 0), M.firstStopAt)
        XCTAssertEqual(M.stopTime(row: 2), M.firstStopAt + 0.7, accuracy: 1e-9)
        XCTAssertEqual(M.stoppedCount(0), 0)
        XCTAssertEqual(M.stoppedCount(M.firstStopAt), 1)
        XCTAssertEqual(M.stoppedCount(M.firstStopAt + 0.36), 2)
        XCTAssertEqual(M.stoppedCount(M.settled), 3)
        XCTAssertEqual(M.rowStopped(0, row: 0), 0)
        XCTAssertEqual(M.rowStopped(M.settled, row: 2), 1)
    }

    func testExactlyOneTotalIsFullyShownWhenTheRowsHaveSettled() {
        for t in [0.0, 0.5, 0.8, 1.1, 1.5, 2.1, M.settled] {
            let total = (0..<M.freedTexts.count).map { M.freedOpacity(t, index: $0) }.reduce(0, +)
            XCTAssertEqual(total, 1, accuracy: 0.0001, "the numbers cross-fade, they never add up to more or less (t = \(t))")
        }
        XCTAssertEqual(M.freedOpacity(M.settled, index: 3), 1)
        XCTAssertEqual(M.freedOpacity(M.settled, index: 0), 0)
    }

    // MARK: - Step 5

    func testTheFewMoreThingsAreThreeOneLineRowsEachWithASymbol() {
        XCTAssertEqual(M.moreRows.count, 3)
        XCTAssertEqual(M.moreRows.map { $0.text }, [
            "Agent Awake keeps your Mac awake while agents work",
            "Switch between Claude and Codex accounts",
            "Use the same skills in Claude Code and Codex"
        ])
        XCTAssertEqual(Set(M.moreRows.map { $0.symbol }).count, 3, "three different symbols")
        XCTAssertTrue(M.moreRows.allSatisfy { !$0.symbol.isEmpty })
        XCTAssertEqual(M.copy(step: 4, limit: 90).body, "", "the rows are the content, there is no sentence")
        XCTAssertEqual(M.moreReveal(M.settled, index: 2), 1)
        XCTAssertLessThan(M.moreReveal(0.5, index: 2), M.moreReveal(0.5, index: 0))
    }

    // MARK: - Step 6 and the words

    func testTheSentenceUnderYouAreSetSaysKeelIsFree() {
        XCTAssertEqual(M.readyLine, "Keel is free. Every feature is on, with no account.")
    }

    func testTheSixStepsHaveTheirOwnWords() {
        let copies = (0..<M.stepCount).map { M.copy(step: $0, limit: 90) }
        XCTAssertEqual(copies.map { $0.eyebrow }, ["01 / 06", "02 / 06", "03 / 06", "04 / 06", "05 / 06", "06 / 06"])
        XCTAssertEqual(copies.map { $0.title }, [
            "Meet Keel.",
            "Your limits, always in view.",
            "Know when an agent needs you.",
            "Clean up after agents.",
            "And a few more things.",
            "You're set."
        ])
        XCTAssertEqual(Set(copies.map { $0.title }).count, 6)
        XCTAssertEqual(copies[0].body, "It lives in your menu bar and keeps your Mac calm while Claude Code and Codex work.")
        XCTAssertEqual(copies[2].body, "Get a nudge when an agent is waiting, and jump straight to its terminal.")
        XCTAssertEqual(copies[3].body, "Stop leftover processes and old worktrees in one click. You always see the list first.")
        XCTAssertEqual(copies[5].body, M.readyLine)
        XCTAssertEqual(M.copy(step: 99, limit: 90), copies[5], "out of range stays on the last step")
        XCTAssertEqual(M.copy(step: -4, limit: 90), copies[0])
    }

    func testEveryStepIsShortCalmAndPlain() {
        func words(_ text: String) -> Int { text.split(whereSeparator: { $0 == " " }).count }
        for limit in [0, 70, 90, 100] {
            for step in 0..<M.stepCount {
                let copy = M.copy(step: step, limit: limit)
                XCTAssertLessThanOrEqual(words(copy.title), 6, "title of step \(step + 1)")
                XCTAssertLessThanOrEqual(words(copy.body), 18, "sentence of step \(step + 1) at limit \(limit)")
                XCTAssertFalse((copy.title + copy.body).contains("!"), "no exclamation marks")
                XCTAssertFalse(copy.title.isEmpty)
            }
        }
        let jargon = ["hook", "daemon", "process tree", "rollout", "pid"]
        for step in 0..<M.stepCount {
            let text = (M.copy(step: step, limit: 90).title + " " + M.copy(step: step, limit: 90).body).lowercased()
            for word in jargon { XCTAssertFalse(text.contains(word), "\"\(word)\" in step \(step + 1)") }
            // "worktree" is allowed in step 4 only.
            if step != 3 { XCTAssertFalse(text.contains("worktree"), "worktree outside step 4 (step \(step + 1))") }
        }
        for row in M.moreRows { XCTAssertFalse(row.text.contains("!")) }
    }

    func testTheConnectRowOffersTurnOnShowsAQuietLineWhenOnAndHidesWithoutAProfile() {
        XCTAssertEqual(M.connectRow(found: true, connected: false, account: "Work"), .offer)
        XCTAssertEqual(M.connectRow(found: true, connected: true, account: "Work"), .connected(account: "Work"))
        XCTAssertEqual(M.connectRow(found: false, connected: false, account: ""), .hidden)
        XCTAssertEqual(M.connectRow(found: false, connected: true, account: "Work"), .connected(account: "Work"),
                       "connected wins, whatever else is true")
        XCTAssertEqual(M.connectTitle, "Show limits and status")
        XCTAssertEqual(M.connectWord, "Turn on")
        XCTAssertEqual(M.connectedLine(account: "Work"), "Limits are on for Work")
        XCTAssertEqual(M.connectedLine(account: "  "), "Limits are on")
        XCTAssertFalse(M.connectTitle.contains("!"))
    }

    func testTheStatsSwitchIsOnTheLastStepOnlyAndOnlyInABuildWithStats() {
        for step in 0..<(M.stepCount - 1) {
            XCTAssertFalse(M.showsStatsSwitch(step: step, hasAnalytics: true), "step \(step + 1) has no switch")
        }
        XCTAssertTrue(M.showsStatsSwitch(step: M.stepCount - 1, hasAnalytics: true))
        XCTAssertFalse(M.showsStatsSwitch(step: M.stepCount - 1, hasAnalytics: false), "a build without a key has none")
        XCTAssertTrue(M.showsStatsSwitch(step: 99, hasAnalytics: true))
    }

    // MARK: - The progress bar

    func testSegmentsAreFullBeforeEmptyAfterAndFillLinearlyNow() {
        XCTAssertEqual(M.segmentFill(segment: 0, step: 2, stepTime: 0), 1)
        XCTAssertEqual(M.segmentFill(segment: 3, step: 2, stepTime: 0), 0)
        XCTAssertEqual(M.segmentFill(segment: 2, step: 2, stepTime: 0), 0)
        XCTAssertEqual(M.segmentFill(segment: 2, step: 2, stepTime: M.stepSeconds / 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(M.segmentFill(segment: 2, step: 2, stepTime: M.settled), 1)
    }

    // MARK: - Playback

    func testPlaybackAdvancesByItselfOneStepEveryFiveSeconds() {
        let start = OnboardingPlayback(step: 0, stepStart: 100, reduceMotion: false)
        XCTAssertEqual(start.advanced(to: 100).step, 0)
        XCTAssertEqual(start.advanced(to: 104.9).step, 0)
        XCTAssertEqual(start.advanced(to: 105).step, 1)
        XCTAssertEqual(start.advanced(to: 115).step, 3)
        XCTAssertEqual(start.advanced(to: 130).step, 5, "30 s in, the last step")
        XCTAssertEqual(start.advanced(to: 160).step, 5, "and it stays")
        let second = start.advanced(to: 106.5)
        XCTAssertEqual(second.step, 1)
        XCTAssertEqual(second.stepStart, 105, accuracy: 1e-9)
        XCTAssertEqual(second.stepTime(at: 106.5), 1.5, accuracy: 1e-9)
    }

    func testAPausedPlaybackResumesWhereItStopped() {
        let start = OnboardingPlayback(step: 0, stepStart: 100, reduceMotion: false)
        // Stood still for 20 s (pointer over the panel) after 3 s into the first step: still 3 s into it.
        let resumed = start.delayed(by: 20)
        XCTAssertEqual(resumed.step, 0)
        XCTAssertEqual(resumed.advanced(to: 123).step, 0)
        XCTAssertEqual(resumed.stepTime(at: 123), 3, accuracy: 1e-9)
        XCTAssertEqual(resumed.advanced(to: 125).step, 1, "the next step comes 5 s after the wait ended")
        XCTAssertEqual(start.delayed(by: -4), start, "a negative wait changes nothing")
    }

    func testTheLastStepStaysForever() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        let last = start.advanced(to: 1_000_000)
        XCTAssertEqual(last.step, M.stepCount - 1)
        XCTAssertTrue(last.isLast)
        XCTAssertEqual(last.advanced(to: 2_000_000), last)
    }

    func testAdvancingIsTheSameWhetherDoneInOneGoOrInSmallSteps() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        var stepped = start
        var now = 0.0
        while now < 14 {
            now += 0.016
            stepped = stepped.advanced(to: now)
        }
        let direct = start.advanced(to: now)
        XCTAssertEqual(stepped.step, direct.step)
        XCTAssertEqual(stepped.stepStart, direct.stepStart, accuracy: 1e-9)
    }

    func testBackGoesToTheStepBeforeAndStopsAtTheFirst() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        XCTAssertEqual(start.previous(at: 1).step, 0)
        let third = start.jumped(to: 2, at: 10)
        let back = third.previous(at: 12)
        XCTAssertEqual(back.step, 1)
        XCTAssertEqual(back.stepTime(at: 12), 0, accuracy: 1e-9, "the earlier step starts again from its beginning")
        XCTAssertEqual(M.backWord, "Back")
    }

    func testAPauseHoldsAStepOnceItHasArrivedButNeverMidExit() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        XCTAssertEqual(start.holdAllowance(at: 0), M.holdSeconds, accuracy: 1e-9)
        XCTAssertEqual(start.holdAllowance(at: 1), M.holdSeconds - 1, accuracy: 1e-9)
        // 0.1 s before the step ends it is already leaving: the next step may arrive first.
        XCTAssertEqual(start.holdAllowance(at: M.stepSeconds - 0.1), 0.1 + M.holdSeconds, accuracy: 1e-9)
        XCTAssertGreaterThan(M.holdSeconds, M.enterSeconds, "a step has arrived by the time it is held")
        XCTAssertLessThan(M.holdSeconds, M.stepSeconds - M.exitSeconds, "and it has not started to leave")
        XCTAssertEqual(start.jumped(to: 5, at: 0).holdAllowance(at: 3), .infinity, "the last step never leaves")
        XCTAssertEqual(OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: true).holdAllowance(at: 3), .infinity)
    }

    func testAClickOnASegmentStartsThatStepNow() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        let jumped = start.jumped(to: 2, at: 50)
        XCTAssertEqual(jumped.step, 2)
        XCTAssertEqual(jumped.stepStart, 50)
        XCTAssertEqual(jumped.stepTime(at: 51), 1, accuracy: 1e-9)
        XCTAssertEqual(start.jumped(to: 9, at: 1).step, 5, "out of range clamps")
        XCTAssertEqual(start.jumped(to: -9, at: 1).step, 0)
        XCTAssertEqual(jumped.advanced(to: 55.1).step, 3, "and it goes on by itself from there")
        XCTAssertEqual(jumped.advanced(to: 75).step, 5)
    }

    func testReduceMotionNeverMovesByItselfAndShowsEachStepWhole() {
        let still = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: true)
        XCTAssertEqual(still.advanced(to: 1000).step, 0)
        XCTAssertEqual(still.stepTime(at: 0), M.settled)
        XCTAssertEqual(still.segmentFill(0, at: 0), 1, "the current segment is simply full")
        XCTAssertEqual(still.segmentFill(1, at: 0), 0)
        let next = still.next(at: 5)
        XCTAssertEqual(next.step, 1)
        XCTAssertTrue(next.reduceMotion)
        XCTAssertEqual(next.advanced(to: 99).step, 1)
    }

    func testNextGoesToTheFollowingStepFromWhereTheClockIs() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        XCTAssertEqual(start.next(at: 1).step, 1)
        XCTAssertEqual(start.next(at: 5.5).step, 2, "the clock was already in step 1")
    }

    func testTheProgressBarOfAFrame() {
        let start = OnboardingPlayback(step: 0, stepStart: 0, reduceMotion: false)
        XCTAssertEqual(start.segmentFill(0, at: 2.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(start.segmentFill(1, at: 2.5), 0)
        XCTAssertEqual(start.segmentFill(0, at: 6), 1)
        XCTAssertEqual(start.segmentFill(1, at: 6), 1.0 / 5.0, accuracy: 1e-9)
        XCTAssertEqual(start.segmentFill(5, at: 4), 0)
        XCTAssertEqual(start.segmentFill(4, at: 100), 1, "earlier segments are full on the last step")
        XCTAssertEqual(start.segmentFill(5, at: 100), 1, "and the last one is full once it has settled")
    }

    func testTheWordsOnTheButtons() {
        XCTAssertEqual(M.skipWord, "Skip")
        XCTAssertEqual(M.startWord, "Start")
        XCTAssertEqual(M.nextWord, "Next")
        XCTAssertEqual(M.stepCount, 6)
        XCTAssertEqual(M.stepSeconds, 5.0)
    }
}

final class OnboardingConfigTests: XCTestCase {
    private func decode(_ json: String) -> Config {
        (try? JSONDecoder().decode(Config.self, from: Data(json.utf8))) ?? Config()
    }

    func testAFileFromBeforeV090HasNotDoneTheIntroduction() {
        XCTAssertFalse(decode("{\"staleDays\": 21}").onboardingDone)
        XCTAssertFalse(decode("{}").onboardingDone)
        XCTAssertFalse(Config().onboardingDone)
    }

    func testTheFlagIsKeptAndABadValueFallsBackToFalse() {
        XCTAssertTrue(decode("{\"onboardingDone\": true}").onboardingDone)
        XCTAssertFalse(decode("{\"onboardingDone\": \"yes\"}").onboardingDone)
        XCTAssertEqual(decode("{\"onboardingDone\": \"yes\", \"staleDays\": 21}").staleDays, 21, "one bad value does not cost the others")
    }

    func testTheFlagRoundTrips() throws {
        var config = Config()
        config.onboardingDone = true
        let data = try JSONEncoder().encode(config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertTrue(back.onboardingDone)
    }
}
