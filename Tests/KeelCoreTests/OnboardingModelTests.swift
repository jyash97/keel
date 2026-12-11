// OnboardingModelTests.swift
// The first-launch setup as pure rules: the screens and their words, the five goals (offered, ticked
// at first by memory size, their counts and labels), what each goal changes (the consent screen), the Codex
// trust note, the words of each result, the settling boat, and the flow state. No UI here.
import XCTest
@testable import KeelCore

final class OnboardingModelTests: XCTestCase {
    private typealias M = OnboardingModel
    private typealias G = OnboardingGoals

    private let gib: UInt64 = 1_073_741_824
    private let both = OnboardingFound(claudeAccounts: ["Work", "Personal"], codex: true, agentsRunning: 2)
    private let claudeOnly = OnboardingFound(claudeAccounts: ["Default"], codex: false, agentsRunning: 0)
    private let nothing = OnboardingFound()

    // MARK: - The screens

    func testFourScreensWithTheEyebrowOneOfFour() {
        XCTAssertEqual(M.screenCount, 4)
        XCTAssertEqual(M.screenCount, M.order().count)
        XCTAssertEqual(M.eyebrow(.goals), "1 of 4")
        XCTAssertEqual(M.eyebrow(.backup), "2 of 4")
        XCTAssertEqual(M.eyebrow(.changes), "3 of 4")
        XCTAssertEqual(M.eyebrow(.done), "4 of 4")
        XCTAssertEqual(M.number(.goals), 1)
        XCTAssertEqual(M.number(.done), 3)
    }

    func testTheFixedWords() {
        XCTAssertEqual(M.skipWord, "Skip for now")
        XCTAssertEqual(M.goalsTitle, "What do you want Keel to do?")
        XCTAssertEqual(M.goalsSubtitle, "Pick what helps. You can change any of it later.")
        XCTAssertEqual(M.folderPromptTitle, "macOS may ask about your folders")
        XCTAssertTrue(M.folderPromptLine.contains("Don\u{2019}t Allow is fine"))
        XCTAssertEqual(M.changesTitle, "Here\u{2019}s what changes")
        XCTAssertEqual(M.doneTitle, "You\u{2019}re set.")
        XCTAssertEqual(M.openKeelWord, "Open Keel")
        XCTAssertEqual(M.turnOnWord, "Turn on")
        XCTAssertEqual(M.freeLine, "Keel is free and needs no sign-up.")
        XCTAssertEqual(M.tabHints,
                       "Now: limits and sessions \u{00B7} Memory: what uses RAM \u{00B7} Cleanup: old worktrees \u{00B7} Skills: what agents can use")
    }

    func testNothingTheOldTourSaidThatWasUntrueIsLeft() {
        let all = [M.goalsTitle, M.goalsSubtitle, M.changesTitle, M.changesSubtitle, M.doneTitle, M.doneSubtitleSomething,
                   M.doneSubtitleNothing, M.freeLine, M.openAtLoginCaption, M.tabHints,
                   M.folderPromptTitle, M.folderPromptLine]
        for text in all {
            XCTAssertFalse(text.lowercased().contains("every feature"), text)
            XCTAssertFalse(text.contains("!"), text)
        }
    }

    func testTheLastScreenNeverSaysNothingChangedAfterAnAccountChange() {
        XCTAssertEqual(M.doneSubtitle(goalsShown: true, accountsChanged: false), M.doneSubtitleSomething)
        XCTAssertEqual(M.doneSubtitle(goalsShown: true, accountsChanged: true), M.doneSubtitleSomething)
        XCTAssertEqual(M.doneSubtitle(goalsShown: false, accountsChanged: false), M.doneSubtitleNothing)
        XCTAssertEqual(M.doneSubtitle(goalsShown: false, accountsChanged: true), M.doneSubtitleAccountsOnly)
        XCTAssertFalse(M.doneSubtitleAccountsOnly.contains("!"))
    }

    func testTheStatsSwitchIsOnTheLastScreenOnly() {
        XCTAssertTrue(M.showsStatsSwitch(screen: .done, hasAnalytics: true))
        XCTAssertFalse(M.showsStatsSwitch(screen: .done, hasAnalytics: false))
        XCTAssertFalse(M.showsStatsSwitch(screen: .goals, hasAnalytics: true))
        XCTAssertFalse(M.showsStatsSwitch(screen: .changes, hasAnalytics: true))
    }

    func testTheConsentScreenIsSkippedWhenNothingEditsAFile() {
        XCTAssertTrue(M.skipsChangesScreen(editsFiles: false))
        XCTAssertFalse(M.skipsChangesScreen(editsFiles: true))
    }

    // MARK: - The boat settles once

    func testTheBoatStartsLowSettlesAndStaysStill() {
        XCTAssertEqual(M.boatSettle(at: 0).dy, 2.6, accuracy: 1e-9)
        XCTAssertEqual(M.boatSettle(at: 0).degrees, 0, accuracy: 1e-9)
        XCTAssertEqual(M.boatSettle(at: M.boatSettleSeconds).dy, 0)
        XCTAssertEqual(M.boatSettle(at: M.boatSettleSeconds).degrees, 0)
        XCTAssertEqual(M.boatSettle(at: 100).dy, 0)
        XCTAssertEqual(M.boatSettle(at: -5).dy, 2.6, accuracy: 1e-9, "a time before the start is the start")
    }

    func testTheBoatSwingShrinksAndNeverLoops() {
        var biggest = 10.0
        var t = 0.0
        while t < M.boatSettleSeconds {
            let move = M.boatSettle(at: t)
            XCTAssertLessThanOrEqual(abs(move.dy), 2.6 + 1e-9)
            XCTAssertLessThanOrEqual(abs(move.degrees), 1.2 + 1e-9)
            let envelope = (1 - t / M.boatSettleSeconds) * (1 - t / M.boatSettleSeconds)
            XCTAssertLessThanOrEqual(abs(move.dy), 2.6 * envelope + 1e-9)
            biggest = min(biggest, 2.6 * envelope)
            t += 0.05
        }
        XCTAssertLessThan(biggest, 0.1)
        for later in [3.0, 3.5, 10, 1000] { XCTAssertEqual(M.boatSettle(at: later).degrees, 0) }
    }

    // MARK: - The goals

    func testGoalTitlesAndCaptionsAreTheSpecsWords() {
        XCTAssertEqual(OnboardingGoal.allCases, [.limits, .needsYou, .memory, .disk, .awake])
        XCTAssertEqual(OnboardingGoal.limits.title, "Don\u{2019}t run out of usage")
        XCTAssertEqual(OnboardingGoal.limits.caption(),
                       "See your limits in the menu bar. Agents pause at 90% so work isn\u{2019}t cut off.")
        XCTAssertEqual(OnboardingGoal.needsYou.title, "Know when an agent needs me")
        XCTAssertEqual(OnboardingGoal.needsYou.caption(),
                       "A notification when an agent waits or asks a question, with a jump to it.")
        XCTAssertEqual(OnboardingGoal.memory.title, "Keep my Mac fast")
        XCTAssertEqual(OnboardingGoal.memory.caption(), "Pause agents when memory is very tight.")
        XCTAssertEqual(OnboardingGoal.disk.title, "Free up disk space")
        XCTAssertEqual(OnboardingGoal.disk.caption(),
                       "Find old copies of projects agents made. Nothing is removed without you.")
        XCTAssertEqual(OnboardingGoal.awake.title, "Keep the Mac awake on long runs")
        XCTAssertEqual(OnboardingGoal.awake.caption(), "Only while an agent works. Stops at 25% battery.")
        XCTAssertEqual(OnboardingGoal.awake.caption(batteryFloor: 40), "Only while an agent works. Stops at 40% battery.")
    }

    func testGoalIdsAreFixedSnakeCaseTokens() {
        XCTAssertEqual(OnboardingGoal.allCases.map { $0.id }, ["limits", "needs_you", "memory", "disk", "awake"])
        for goal in OnboardingGoal.allCases {
            XCTAssertLessThanOrEqual(goal.id.count + ":failed".count, 24, "an analytics token must stay short")
        }
    }

    func testOnlyMemoryDiskAndAwakeAreOfferedWhenNoAgentIsFound() {
        XCTAssertEqual(G.offered(found: nothing), [.memory, .disk, .awake])
        XCTAssertEqual(G.offered(found: claudeOnly), OnboardingGoal.allCases)
        XCTAssertEqual(G.offered(found: OnboardingFound(codex: true)), OnboardingGoal.allCases, "Codex alone is enough")
    }

    func testTheDefaultsFollowTheMemoryOfTheMac() {
        XCTAssertEqual(G.defaultSelection(found: both, physicalMemoryBytes: 8 * gib), [.limits, .needsYou, .memory])
        XCTAssertEqual(G.defaultSelection(found: both, physicalMemoryBytes: 16 * gib), [.limits, .needsYou, .memory],
                       "16 GB counts as low")
        XCTAssertEqual(G.defaultSelection(found: both, physicalMemoryBytes: 16 * gib + 1), [.limits, .needsYou])
        XCTAssertEqual(G.defaultSelection(found: both, physicalMemoryBytes: 36 * gib), [.limits, .needsYou])
    }

    func testTheDefaultsNeverTickDiskOrAwake() {
        for memory in [4 * gib, 16 * gib, 64 * gib] {
            let picked = G.defaultSelection(found: both, physicalMemoryBytes: memory)
            XCTAssertFalse(picked.contains(.disk))
            XCTAssertFalse(picked.contains(.awake))
        }
    }

    func testTheDefaultsLeaveOutGoalsThatAreNotOffered() {
        XCTAssertEqual(G.defaultSelection(found: nothing, physicalMemoryBytes: 8 * gib), [.memory])
        XCTAssertEqual(G.defaultSelection(found: nothing, physicalMemoryBytes: 32 * gib), [])
    }

    func testThePrimaryButtonCountsTheTicks() {
        XCTAssertEqual(G.primaryTitle(count: 0), "Skip setup")
        XCTAssertEqual(G.primaryTitle(count: 1), "Set up 1 thing")
        XCTAssertEqual(G.primaryTitle(count: 2), "Set up 2 things")
        XCTAssertEqual(G.primaryTitle(count: 5), "Set up 5 things")
        XCTAssertEqual(G.primaryTitle(count: -1), "Skip setup")
    }

    // MARK: - What Keel found

    func testTheFoundLine() {
        XCTAssertEqual(G.foundLine(both), "Found Claude Code (Work, Personal) and Codex \u{00B7} 2 agents running")
        XCTAssertEqual(G.foundLine(claudeOnly), "Found Claude Code")
        XCTAssertEqual(G.foundLine(OnboardingFound(codex: true, agentsRunning: 1)), "Found Codex \u{00B7} 1 agent running")
        XCTAssertEqual(G.foundLine(OnboardingFound(claudeAccounts: ["Work"], codex: true)), "Found Claude Code and Codex")
        XCTAssertEqual(G.foundLine(nothing),
                       "Keel didn\u{2019}t find Claude Code or Codex yet. They\u{2019}ll show up when you start one.")
        XCTAssertEqual(G.foundLine(OnboardingFound(agentsRunning: 3)), G.notFoundLine,
                       "sessions of other agents alone are not a find")
    }

    func testNamesAreListedInPlainWords() {
        XCTAssertEqual(G.listNames([]), "")
        XCTAssertEqual(G.listNames(["Work"]), "Work")
        XCTAssertEqual(G.listNames(["Work", "Personal"]), "Work and Personal")
        XCTAssertEqual(G.listNames(["Work", "Personal", "Home"]), "Work, Personal and Home")
        XCTAssertEqual(G.listNames(["Work", " "]), "Work")
    }

    // MARK: - The plan: what each goal changes

    private func facts(found: OnboardingFound? = nil, unconnected: [String]? = nil, limitsOn: Bool = false,
                       memoryOn: Bool = false, awakeOn: Bool = false) -> OnboardingFacts {
        let f = found ?? both
        return OnboardingFacts(found: f, unconnectedClaude: unconnected ?? f.claudeAccounts, limitsOn: limitsOn,
                               memoryPauseOn: memoryOn, awakeOn: awakeOn)
    }

    func testTheDefaultGoalsListEveryChangeInPlainWords() {
        let plan = G.plan(goals: [.limits, .needsYou], facts: facts())
        XCTAssertEqual(plan.goals, [.limits, .needsYou])
        XCTAssertEqual(plan.changes.map { $0.text }, [
            "Adds a status line and hooks to Claude Code for Work and Personal (a backup is kept)",
            "Pauses agents at 90% of a limit",
            "Asks macOS to allow notifications"
        ])
        XCTAssertEqual(plan.connects, ["Work", "Personal"])
        XCTAssertTrue(plan.installsGuard)
        XCTAssertTrue(plan.editsFiles)
    }

    func testEachGoalsOwnChanges() {
        let memory = G.plan(goals: [.memory], facts: facts())
        XCTAssertEqual(memory.changes.map { $0.text }, [
            "Adds a status line and hooks to Claude Code for Work and Personal (a backup is kept)",
            "Pauses agents when memory is very tight, and alerts you only then"
        ])
        XCTAssertTrue(memory.installsGuard)

        let disk = G.plan(goals: [.disk], facts: facts())
        XCTAssertEqual(disk.changes.map { $0.text }, ["Looks for old copies of projects agents made, in the background"])
        XCTAssertFalse(disk.editsFiles)
        XCTAssertFalse(disk.installsGuard)

        let awake = G.plan(goals: [.awake], facts: facts())
        XCTAssertEqual(awake.changes.map { $0.text }, ["Keeps the Mac awake only while an agent works, and stops at 25% battery"])
        XCTAssertFalse(awake.editsFiles)

        let needs = G.plan(goals: [.needsYou], facts: facts(unconnected: []))
        XCTAssertEqual(needs.changes.map { $0.text }, ["Asks macOS to allow notifications"])
        XCTAssertFalse(needs.editsFiles, "nothing to edit when Claude Code is already connected")
    }

    func testOnlyTheUnconnectedFoldersAreNamedAndASingleFolderHasNoName() {
        let some = G.plan(goals: [.limits], facts: facts(unconnected: ["Personal"]))
        XCTAssertEqual(some.changes.first?.text, "Adds a status line and hooks to Claude Code for Personal (a backup is kept)")
        let single = G.plan(goals: [.limits], facts: facts(found: claudeOnly))
        XCTAssertEqual(single.changes.first?.text, "Adds a status line and hooks to Claude Code (a backup is kept)")
    }

    func testAGoalThatIsAlreadyOnChangesNothing() {
        let plan = G.plan(goals: [.limits, .memory, .awake], facts: facts(unconnected: [], limitsOn: true, memoryOn: true, awakeOn: true))
        XCTAssertEqual(plan.changes, [])
        XCTAssertFalse(plan.editsFiles)
        XCTAssertFalse(plan.installsGuard)
        XCTAssertEqual(plan.goals, [.limits, .memory, .awake], "they still count as chosen, so each gets a result")
    }

    func testWithNoAgentFoundNoFileIsEdited() {
        let plan = G.plan(goals: [.memory, .disk, .awake], facts: facts(found: nothing))
        XCTAssertFalse(plan.editsFiles, "the memory pause then only sets Keel's own setting")
        XCTAssertFalse(plan.installsGuard)
        XCTAssertEqual(plan.changes.count, 3)
    }

    func testGoalsThatAreNotOfferedAreIgnored() {
        let plan = G.plan(goals: [.limits, .needsYou, .disk], facts: facts(found: nothing))
        XCTAssertEqual(plan.goals, [.disk])
        XCTAssertEqual(plan.changes.map { $0.goals }, [[.disk]])
    }

    func testChangesFollowTheFixedOrderWhateverWasTickedFirst() {
        let plan = G.plan(goals: [.awake, .disk, .memory, .needsYou, .limits], facts: facts())
        XCTAssertEqual(plan.goals, [.limits, .needsYou, .memory, .disk, .awake])
        XCTAssertEqual(plan.changes.last?.goals, [.awake])
        XCTAssertEqual(plan.changes.first?.goals, [.limits, .needsYou, .memory])
    }

    func testTheAwakeBulletNamesTheRealBatteryFloor() {
        var f = facts()
        f.batteryFloor = 40
        let plan = G.plan(goals: [.awake], facts: f)
        XCTAssertEqual(plan.changes.first?.text, "Keeps the Mac awake only while an agent works, and stops at 40% battery")
    }

    // MARK: - The Codex note

    func testTheCodexNoteAppearsOnlyWithCodexAndAPauseGoal() {
        let note = "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel."
        XCTAssertEqual(G.codexTrustNote(codexFound: true, goals: [.limits]), note)
        XCTAssertEqual(G.codexTrustNote(codexFound: true, goals: [.memory, .disk]), note)
        XCTAssertNil(G.codexTrustNote(codexFound: true, goals: [.needsYou, .disk, .awake]))
        XCTAssertNil(G.codexTrustNote(codexFound: false, goals: [.limits, .memory]))
        XCTAssertNil(G.codexTrustNote(codexFound: true, goals: []))
        XCTAssertEqual(G.plan(goals: [.limits], facts: facts()).codexTrustNote, note)
        XCTAssertNil(G.plan(goals: [.limits], facts: facts(found: claudeOnly)).codexTrustNote)
    }

    // MARK: - The words of each result

    func testResultWords() {
        let both = G.ResultContext(claudeAccounts: ["Work", "Personal"], codex: true)
        XCTAssertEqual(G.successText(.limits, both),
                       "Limits on for Work and Personal \u{00B7} numbers appear after Claude\u{2019}s next reply")
        XCTAssertEqual(G.successText(.limits, G.ResultContext(claudeAccounts: ["Default"])),
                       "Limits on for Claude Code \u{00B7} numbers appear after Claude\u{2019}s next reply")
        XCTAssertEqual(G.successText(.limits, G.ResultContext(claudeAccounts: [], codex: true)),
                       "Pausing Codex at 90% of a limit")
        XCTAssertEqual(G.successText(.limits, G.ResultContext(claudeAccounts: ["Work"], alreadyOn: true)),
                       "Limits were already on for Claude Code \u{00B7} numbers appear after Claude\u{2019}s next reply")
        XCTAssertEqual(G.successText(.needsYou, both), "Notifications on \u{00B7} Keel tells you when an agent waits or asks")
        XCTAssertEqual(G.successText(.memory, both), "Agents pause when memory is very tight")
        XCTAssertEqual(G.successText(.disk, both), "Looking for old copies in the background \u{00B7} see the Cleanup tab")
        XCTAssertEqual(G.successText(.disk, G.ResultContext(scanHadFolders: false)),
                       "No project folders found yet \u{00B7} add one on the Cleanup tab")
        XCTAssertEqual(G.successText(.awake, both), "Agent Awake is on \u{00B7} stops at 25% battery")
    }

    func testAFailureNamesTheCauseAndOffersTryAgain() {
        let result = G.failure(.limits, subject: "Work\u{2019}s settings", cause: "The file is read-only.")
        XCTAssertFalse(result.ok)
        XCTAssertTrue(result.canRetry)
        XCTAssertEqual(result.text, "Couldn\u{2019}t change Work\u{2019}s settings: The file is read-only.")
        XCTAssertEqual(G.failure(.memory, cause: "").text, "Couldn\u{2019}t finish.")
        XCTAssertEqual(G.failure(.memory, cause: "Disk full.").text, "Couldn\u{2019}t finish: Disk full.")
    }

    func testDeniedNotificationsPointToSystemSettingsAndHaveNoRetry() {
        let result = G.notificationsOff()
        XCTAssertEqual(result.goal, .needsYou)
        XCTAssertFalse(result.ok)
        XCTAssertFalse(result.canRetry, "macOS does not ask twice, so Try again could not change the answer")
        XCTAssertTrue(result.text.contains("System Settings > Notifications"))
    }

    func testAnalyticsTokensAreTheIdAndOneWord() {
        XCTAssertEqual(G.success(.needsYou, G.ResultContext()).analyticsToken, "needs_you:ok")
        XCTAssertEqual(G.failure(.memory, cause: "x").analyticsToken, "memory:failed")
    }

    // MARK: - The flow state

    private let eight: UInt64 = 8 * 1_073_741_824

    func testANewFlowFollowsTheDefaultsUntilThePersonChangesThem() {
        var flow = OnboardingFlowState()
        XCTAssertEqual(flow.screen, .goals)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.limits, .needsYou, .memory])
        flow.toggle(.limits, found: both, physicalMemoryBytes: eight)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.needsYou, .memory])
        flow.toggle(.disk, found: both, physicalMemoryBytes: eight)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.needsYou, .memory, .disk])
        flow.toggle(.limits, found: both, physicalMemoryBytes: eight)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.limits, .needsYou, .memory, .disk])
    }

    func testTheSelectionFollowsWhatIsFoundEvenWhenItArrivesLate() {
        var flow = OnboardingFlowState()
        // Opened before Keel has looked: nothing found, memory ticked on a small Mac.
        XCTAssertEqual(flow.selection(found: nothing, physicalMemoryBytes: eight), [.memory])
        // Then the Claude folders are found: the two default goals appear ticked.
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.limits, .needsYou, .memory])
        // A goal the person unticked stays unticked.
        flow.toggle(.memory, found: nothing, physicalMemoryBytes: eight)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.limits, .needsYou])
    }

    func testAReplayTicksNothingAndShowsOpenAtLoginAsItIs() {
        var flow = OnboardingFlowState(isReplay: true)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [])
        flow.toggle(.disk, found: both, physicalMemoryBytes: eight)
        XCTAssertEqual(flow.selection(found: both, physicalMemoryBytes: eight), [.disk])
        XCTAssertFalse(flow.openAtLoginOn(current: false), "a replay never turns Open at login on by itself")
        XCTAssertTrue(flow.openAtLoginOn(current: true))
    }

    func testOpenAtLoginIsOnAtFirstOnANewInstallAndKeepsTheChoice() {
        var flow = OnboardingFlowState()
        XCTAssertTrue(flow.openAtLoginOn(current: false))
        flow.openAtLogin = false
        XCTAssertFalse(flow.openAtLoginOn(current: true))
    }

    func testMergingAnotherAttemptReplacesOnlyThatGoalAndKeepsTheOrder() {
        var flow = OnboardingFlowState()
        flow.merge([G.success(.limits, G.ResultContext()), G.failure(.memory, cause: "x"), G.success(.awake, G.ResultContext())])
        XCTAssertEqual(flow.results.map { $0.goal }, [.limits, .memory, .awake])
        flow.merge([G.success(.memory, G.ResultContext())])
        XCTAssertEqual(flow.results.map { $0.goal }, [.limits, .memory, .awake])
        XCTAssertEqual(flow.result(for: .memory)?.ok, true)
        XCTAssertEqual(flow.result(for: .limits)?.ok, true)
        XCTAssertNil(flow.result(for: .disk))
    }

    func testTheLastScreenShowsGoalsBeingSetUpAndThoseThatCameBack() {
        var flow = OnboardingFlowState()
        flow.applying = [.awake, .limits]
        XCTAssertEqual(flow.shownGoals, [.limits, .awake])
        flow.applying = []
        flow.merge([G.success(.limits, G.ResultContext())])
        XCTAssertEqual(flow.shownGoals, [.limits])
    }
}
