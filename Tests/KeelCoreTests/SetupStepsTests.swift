// SetupStepsTests.swift
// The setup remembers its steps one by one (`Config.setupStepsSeen`, SetupSteps.swift): the fixed ids, which steps a
// run after an update shows (an update from Keel 1.0.0, a file where the old folders review was closed, a fresh
// install), what Continue, Skip, "Skip for now" and Later mark, ids a newer Keel wrote, the order, Back and next in a
// run of only some steps, Esc on each step, the eyebrow "New in Keel · 1 of 2" and the words. No UI and no files here.
import XCTest
@testable import KeelCore

final class SetupStepsTests: XCTestCase {
    private typealias M = OnboardingModel
    private typealias S = SetupSteps

    private let everything = SetupSteps.applying(facts: SetupStepFacts(hasFoldersToChoose: true))
    private let noFolders = SetupSteps.applying(facts: SetupStepFacts(hasFoldersToChoose: false))

    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    // MARK: - The ids

    func testEveryStepHasAFixedIdAndAPlaceInTheSetup() {
        XCTAssertEqual(M.Screen.allCases.map { $0.id },
                       ["goals", "changes", "done", "folders", "backup", "terminals", "statusline", "tabtitles"])
        XCTAssertEqual(M.setupOrder.map { $0.id },
                       ["goals", "folders", "terminals", "tabtitles", "backup", "statusline", "changes", "done"])
        XCTAssertEqual(Set(M.setupOrder), Set(M.Screen.allCases), "a new step needs its place in the order")
        XCTAssertEqual(M.setupOrder.count, M.Screen.allCases.count, "each step once")
        for step in M.Screen.allCases { XCTAssertEqual(M.Screen(id: step.id), step) }
        XCTAssertNil(M.Screen(id: "codex-hooks"), "an id from a newer Keel is not a step here")
        XCTAssertEqual(M.Screen.allCases.map { M.number($0) }, [1, 2, 3, 4, 5, 6, 7, 8], "the analytics numbers do not move")
    }

    // MARK: - Which steps a run after an update shows

    func testAnUpdateFrom100ShowsTheFoldersStepWhenItAppliesAndTheBackupStep() throws {
        // Keel 1.0.0's config.json: the setup was done, and there is no list of steps seen.
        let config = try decode(#"{"onboardingDone":true,"staleDays":9}"#)
        XCTAssertEqual(config.setupStepsSeen, ["goals", "changes", "done"])
        XCTAssertEqual(config.staleDays, 9)
        XCTAssertEqual(S.stepsToShow(seen: config.setupStepsSeen, applying: everything), [.folders, .backup])
        XCTAssertEqual(S.stepsToShow(seen: config.setupStepsSeen, applying: noFolders), [.backup],
                       "only ~/.claude: the folders step does not apply")
        XCTAssertEqual(S.newEyebrow(.folders, steps: [.folders, .backup]), "New in Keel \u{00B7} 1 of 2")
        XCTAssertEqual(S.newEyebrow(.backup, steps: [.folders, .backup]), "New in Keel \u{00B7} 2 of 2")
        XCTAssertEqual(S.newEyebrow(.backup, steps: [.backup]), "New in Keel \u{00B7} 1 of 1")
    }

    func testAFileWhereTheOldFoldersReviewWasClosedShowsOnlyTheBackupStep() throws {
        let config = try decode(#"{"onboardingDone":true,"foldersReviewed":true}"#)
        XCTAssertEqual(config.setupStepsSeen, ["goals", "changes", "done", "folders"])
        XCTAssertEqual(S.stepsToShow(seen: config.setupStepsSeen, applying: everything), [.backup])
        XCTAssertEqual(S.migratedSeen(onboardingDone: true, foldersReviewed: true), config.setupStepsSeen)
    }

    func testAFreshInstallShowsEveryStepThatApplies() throws {
        XCTAssertEqual(Config().setupStepsSeen, [])
        XCTAssertEqual(try decode("{}").setupStepsSeen, [], "never set up: nothing seen")
        XCTAssertEqual(try decode(#"{"onboardingDone":false,"foldersReviewed":true}"#).setupStepsSeen, [])
        XCTAssertEqual(S.stepsToShow(seen: [], applying: everything), [.goals, .folders, .backup, .changes, .done])
        XCTAssertEqual(S.stepsToShow(seen: [], applying: noFolders), [.goals, .backup, .changes, .done])
        // The first setup's eyebrows are the ones it always had.
        XCTAssertEqual(M.eyebrow(.backup, steps: S.stepsToShow(seen: [], applying: noFolders)), "2 of 4")
        XCTAssertEqual(M.eyebrow(.backup, steps: S.stepsToShow(seen: [], applying: everything)), "3 of 5")
    }

    func testNothingNewMeansNoSetup() {
        let all = M.setupOrder.map { $0.id }
        XCTAssertEqual(S.stepsToShow(seen: all, applying: everything), [])
        XCTAssertEqual(S.stepsToShow(seen: ["goals", "changes", "done", "backup"], applying: noFolders), [],
                       "the folders step that does not apply is not shown")
        XCTAssertEqual(S.stepsToShow(seen: ["goals", "changes", "done", "backup"], applying: everything), [.folders],
                       "it shows once it applies")
    }

    func testStepsToShowKeepTheOrderOfTheSetup() {
        XCTAssertEqual(S.stepsToShow(seen: [], applying: [.done, .backup, .folders]), [.folders, .backup, .done])
        // Screen 1 never comes without the consent screen and the last screen, which finish its work.
        XCTAssertEqual(S.stepsToShow(seen: ["folders", "backup", "changes", "done"], applying: everything),
                       [.goals, .changes, .done])
    }

    // MARK: - What each way out marks

    func testContinueAndSkipOnAStepMarkItAndLaterMarksNothing() {
        let run: [M.Screen] = [.folders, .backup]
        let before = ["goals", "changes", "done"]
        XCTAssertEqual(S.seen(after: .later, steps: run, seen: before), before, "Later: shown again next launch")
        XCTAssertEqual(S.seen(after: .passed(.folders, next: .backup), steps: run, seen: before),
                       ["goals", "changes", "done", "folders"], "Continue on the folders step")
        XCTAssertEqual(S.seen(after: .passed(.backup, next: nil), steps: run, seen: before),
                       ["goals", "changes", "done", "backup"], "Skip on the backup step, the last of the run")
        XCTAssertEqual(S.seen(after: .skipSetup, steps: run, seen: before),
                       ["goals", "changes", "done", "folders", "backup"], "Skip for now: the whole setup")
    }

    func testAScreenPassedOverCountsAsSeen() {
        // No ticked goal edits a file: the backup step goes on to the last screen, past the consent screen.
        let full: [M.Screen] = [.goals, .backup, .changes, .done]
        XCTAssertEqual(M.next(after: .backup, in: full, skipping: [.changes]), .done)
        XCTAssertEqual(S.seen(after: .passed(.backup, next: .done), steps: full, seen: ["goals"]),
                       ["goals", "backup", "changes"])
        XCTAssertEqual(S.seen(after: .passed(.done, next: nil), steps: full, seen: ["goals", "backup", "changes"]),
                       ["goals", "backup", "changes", "done"], "Open Keel")
    }

    func testUnknownIdsAreKeptAsTheyAre() throws {
        let config = try decode(#"{"onboardingDone":true,"setupStepsSeen":["goals","codex-hooks",7,"done",""]}"#)
        XCTAssertEqual(config.setupStepsSeen, ["goals", "codex-hooks", "done", ""], "only what is not text is dropped")
        XCTAssertEqual(S.marking([.backup, .goals], seen: config.setupStepsSeen),
                       ["goals", "codex-hooks", "done", "", "backup"])
        XCTAssertEqual(S.stepsToShow(seen: config.setupStepsSeen, applying: noFolders), [.backup],
                       "the consent screen is not a step of a run without screen 1 (nothing is ticked)")
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: data).setupStepsSeen, config.setupStepsSeen)
    }

    func testAListOfTheWrongTypeIsMadeAgainFromTheFile() throws {
        XCTAssertEqual(try decode(#"{"onboardingDone":true,"setupStepsSeen":"goals"}"#).setupStepsSeen,
                       ["goals", "changes", "done"])
        XCTAssertEqual(try decode(#"{"onboardingDone":true,"setupStepsSeen":[]}"#).setupStepsSeen, [],
                       "an empty list is a list: nothing seen")
    }

    // MARK: - A run of only some steps

    func testARunAfterAnUpdateStartsOnItsFirstStepAndSetsUpNoGoal() {
        let flow = OnboardingFlowState(run: .newSteps, steps: [.folders, .backup])
        XCTAssertEqual(flow.screen, .folders)
        XCTAssertTrue(flow.isNewSteps)
        XCTAssertFalse(flow.isReplay)
        XCTAssertTrue(flow.stepsSettled)
        let found = OnboardingFound(claudeAccounts: ["Work"], codex: true, agentsRunning: 1)
        XCTAssertEqual(flow.selection(found: found, physicalMemoryBytes: 8 * 1_073_741_824), [],
                       "screen 1 was not shown, so nothing is ticked")
        XCTAssertFalse(flow.openAtLoginOn(current: false), "a run after an update never turns Open at login on by itself")
        XCTAssertTrue(flow.openAtLoginOn(current: true))
        XCTAssertEqual(OnboardingFlowState(run: .newSteps, steps: [.backup]).screen, .backup)
        let first = OnboardingFlowState()
        XCTAssertEqual(first.run, .first)
        XCTAssertEqual(first.steps, M.setupOrder)
        XCTAssertFalse(first.stepsSettled)
        XCTAssertEqual(OnboardingFlowState(isReplay: true).run, .replay)
    }

    func testBackAndNextInARunOfSomeSteps() {
        let run: [M.Screen] = [.folders, .backup]
        XCTAssertNil(M.previous(before: .folders, in: run), "the first step of the run has no Back")
        XCTAssertEqual(M.previous(before: .backup, in: run), .folders)
        XCTAssertEqual(M.next(after: .folders, in: run), .backup)
        XCTAssertNil(M.next(after: .backup, in: run), "the run ends: All set.")
        let full = M.order(showsFolders: true)
        XCTAssertEqual(M.previous(before: .changes, in: full), .folders, "past the backup step")
        XCTAssertNil(M.previous(before: .done, in: full), "the last screen has no Back")
        XCTAssertNil(M.previous(before: .goals, in: full))
    }

    func testEscOnEachStep() {
        XCTAssertEqual(M.escape(.goals), .leave)
        XCTAssertEqual(M.escape(.folders), .back)
        XCTAssertEqual(M.escape(.changes), .back)
        XCTAssertEqual(M.escape(.backup), .skipStep)
        XCTAssertEqual(M.escape(.terminals), .skipStep)
        XCTAssertEqual(M.escape(.statusline), .skipStep)
        XCTAssertEqual(M.escape(.done), .screen)
    }

    // MARK: - Words

    func testTheWords() {
        XCTAssertEqual(S.laterWord, "Later")
        XCTAssertEqual(S.runAgainWord, "Run setup again")
        XCTAssertEqual(S.allSetLine(accountsChanged: false), "All set.")
        XCTAssertEqual(S.allSetLine(accountsChanged: true), "All set. Keel\u{2019}s account list is updated.")
        for text in [S.laterWord, S.runAgainWord, S.runAgainCaption, S.allSetLine(accountsChanged: true),
                     S.newEyebrow(position: 1, count: 2)] {
            XCTAssertFalse(text.contains("!"), text)
            XCTAssertFalse(text.lowercased().contains("simply"), text)
            XCTAssertFalse(text.lowercased().contains("just"), text)
            XCTAssertFalse(text.contains(" we "), text)
        }
    }
}
