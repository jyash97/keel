// AppPureHelpersTests.swift
// Tests for the small pure helpers of the app target: the plain words of the Memory tab (MemoryWords), the Now
// tab's text helpers (NowViewModel's static functions), tone thresholds, the confirm card's folded details and
// the AppleScript escaper. None of them needs an AppModel, a view or the disk.
import XCTest
import KeelCore
@testable import Keel

// MARK: - MemoryWords

final class MemoryWordsTests: XCTestCase {

    func testPlainKindMapsTheTechnicalLabels() {
        XCTAssertEqual(MemoryWords.plainKind(LeftoverClassifier.mcpServer), "Connected tool")
        XCTAssertEqual(MemoryWords.plainKind(LeftoverClassifier.headlessChrome), "Background Chrome")
        XCTAssertEqual(MemoryWords.plainKind(LeftoverClassifier.languageServer), "Code helper")
        XCTAssertEqual(MemoryWords.plainKind(LeftoverClassifier.buildDaemon), "Build helper")
        XCTAssertEqual(MemoryWords.plainKind(LeftoverClassifier.jestWorker), "Test runner")
        XCTAssertEqual(MemoryWords.plainKind(LeftoverClassifier.agentCLI), "Agent")
        XCTAssertEqual(MemoryWords.plainKind("Zombie"), "Finished process")
    }

    func testPlainKindLeavesUnknownLabelsAlone() {
        XCTAssertEqual(MemoryWords.plainKind("Something else"), "Something else")
        XCTAssertEqual(MemoryWords.plainKind(""), "")
    }

    func testProcessesAndConnectedToolsPlurals() {
        XCTAssertEqual(MemoryWords.processes(1), "1 process")
        XCTAssertEqual(MemoryWords.processes(0), "0 processes")
        XCTAssertEqual(MemoryWords.processes(3), "3 processes")
        XCTAssertEqual(MemoryWords.connectedTools(1), "1 connected tool")
        XCTAssertEqual(MemoryWords.connectedTools(2), "2 connected tools")
    }

    func testQuietFor() {
        XCTAssertEqual(MemoryWords.quietFor(seconds: -5), "quiet for 1 min", "never negative, never 0 min")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 0), "quiet for 1 min")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 2_700), "quiet for 45 min")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 3_599), "quiet for 59 min")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 3_600), "quiet for 1 h")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 86_399), "quiet for 23 h")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 86_400), "quiet for 1 day")
        XCTAssertEqual(MemoryWords.quietFor(seconds: 200_000), "quiet for 2 days")
    }

    func testMemoryViewModelOwnerNameAndSwatch() {
        XCTAssertEqual(MemoryViewModel.ownerName(OwnerSegment(name: "Leftovers", bytes: 1, kind: .leftovers)),
                       "Left running")
        XCTAssertEqual(MemoryViewModel.ownerName(OwnerSegment(name: "Chrome", bytes: 1, kind: .app(rank: 0))),
                       "Chrome")
        XCTAssertEqual(MemoryViewModel.swatch(.app(rank: 2)), .category(2))
        XCTAssertEqual(MemoryViewModel.swatch(.agents), .agents)
        XCTAssertEqual(MemoryViewModel.swatch(.leftovers), .leftovers)
        XCTAssertEqual(MemoryViewModel.swatch(.other), .other)
    }

    /// Line 2 of a "Left running by agents" row: the one most useful fact; the rest is behind Details.
    func testLeftoverSummaryLine() {
        XCTAssertEqual(MemoryViewModel.leftoverSummary(kind: "Dev server", port: 3000, idleSeconds: 5_760, zombieText: nil),
                       "Quiet for 1h 36m \u{00B7} port 3000")
        XCTAssertEqual(MemoryViewModel.leftoverSummary(kind: "Connected tool", port: nil, idleSeconds: 7_200, zombieText: nil),
                       "Quiet for 2h 0m \u{00B7} Connected tool")
        XCTAssertEqual(MemoryViewModel.leftoverSummary(kind: "Dev server", port: 5173, idleSeconds: 20, zombieText: nil),
                       "Dev server \u{00B7} port 5173", "not quiet for a minute yet: no quiet time")
        XCTAssertEqual(MemoryViewModel.leftoverSummary(kind: "Process", port: nil, idleSeconds: 0, zombieText: nil),
                       "Process")
        XCTAssertEqual(MemoryViewModel.leftoverSummary(kind: "Finished process", port: nil, idleSeconds: 9_000,
                                                       zombieText: "Already finished \u{00B7} waiting for zsh to clear it"),
                       "Already finished \u{00B7} waiting for zsh to clear it")
    }

    /// A "Left running by agents" group puts the folder first ("api") and the tool on the second line.
    func testOriginPartsPutTheFolderFirst() {
        let split = MemoryViewModel.originParts("Claude Code \u{00B7} api")
        XCTAssertEqual(split.title, "api")
        XCTAssertEqual(split.tool, "Claude Code")
        let plain = MemoryViewModel.originParts("Terminal")
        XCTAssertEqual(plain.title, "Terminal")
        XCTAssertNil(plain.tool)
        XCTAssertEqual(MemoryViewModel.originParts(OriginResolver.codexService).title, OriginResolver.codexService)
    }
}

// MARK: - NowViewModel text helpers

final class NowTextHelpersTests: XCTestCase {

    func testIdleWordUnderAMinuteOrUnknownIsJustIdle() {
        XCTAssertEqual(NowViewModel.idleWord(seconds: nil), "Idle")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 0), "Idle")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 59), "Idle")
    }

    func testIdleWordMinutesHoursAndDays() {
        XCTAssertEqual(NowViewModel.idleWord(seconds: 60), "Idle for 1 min")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 12 * 60 + 30), "Idle for 12 min")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 3_600), "Idle for 1 h")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 2 * 3_600 + 5 * 60), "Idle for 2 h 5 min")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 86_400), "Idle for 1 day")
        XCTAssertEqual(NowViewModel.idleWord(seconds: 3 * 86_400 + 7_200), "Idle for 3 days")
    }

    func testShortNameKeepsUpTo32Characters() {
        let exactly32 = String(repeating: "a", count: 32)
        XCTAssertEqual(NowViewModel.shortName(exactly32), exactly32)
        XCTAssertEqual(NowViewModel.shortName("dunder"), "dunder")
    }

    func testShortNameCutsLongerOnesWithAnEllipsis() {
        let long = String(repeating: "b", count: 40)
        let cut = NowViewModel.shortName(long)
        XCTAssertEqual(cut.count, 32)
        XCTAssertEqual(cut, String(repeating: "b", count: 31) + "\u{2026}")
    }

    func testShortenAtWordCutsOnAWordBoundary() {
        XCTAssertEqual(NowViewModel.shortenAtWord("alpha beta gamma delta", limit: 12), "alpha beta\u{2026}")
    }

    func testShortenAtWordLeavesShortTextAlone() {
        XCTAssertEqual(NowViewModel.shortenAtWord("alpha beta", limit: 10), "alpha beta")
        XCTAssertEqual(NowViewModel.shortenAtWord("", limit: 5), "")
    }

    func testShortenAtWordCutsMidWordWhenThereIsNoGoodSpace() {
        XCTAssertEqual(NowViewModel.shortenAtWord("abcdefghijklmnop", limit: 5), "abcde\u{2026}")
        // The only space is in the first half: cutting there would throw away most of the text.
        XCTAssertEqual(NowViewModel.shortenAtWord("ab cdefghijkl", limit: 8), "ab cdefg\u{2026}")
    }
}

// MARK: - Tone, confirm details and escaping

final class PresentationHelpersTests: XCTestCase {

    func testToneForPercentThresholds() {
        XCTAssertEqual(Tone.forPercent(0), .neutral)
        XCTAssertEqual(Tone.forPercent(69.9), .neutral)
        XCTAssertEqual(Tone.forPercent(70), .warn)
        XCTAssertEqual(Tone.forPercent(89.9), .warn)
        XCTAssertEqual(Tone.forPercent(90), .crit)
        XCTAssertEqual(Tone.forPercent(140), .crit)
    }

    func testFoldedAddsTheMarkerOnlyWhenThereAreLines() {
        XCTAssertEqual(ConfirmCard.folded([]), [])
        XCTAssertEqual(ConfirmCard.folded(["a", "b"]), [ConfirmCard.foldMarker, "a", "b"])
    }

    func testListDetailsStaysOpenForAShortList() {
        let lines = (1...ConfirmRequest.openListLimit).map { "line \($0)" }
        XCTAssertEqual(ConfirmRequest.listDetails(lines), lines)
        XCTAssertEqual(ConfirmRequest.listDetails(lines, extra: ["extra"]), lines + ["extra"],
                       "the technical lines come last, inside the same open list")
    }

    func testListDetailsFoldsALongListAndItsExtraLines() {
        let lines = (1...(ConfirmRequest.openListLimit + 1)).map { "line \($0)" }
        XCTAssertEqual(ConfirmRequest.listDetails(lines, extra: ["extra"]),
                       [ConfirmCard.foldMarker] + lines + ["extra"])
    }

    func testAChoiceIsQuietUnlessMarkedAsDanger() {
        let plain = ChoiceModel(id: "a", title: "Dark", isSelected: true)
        XCTAssertFalse(plain.isDestructive, "other call sites stay as they were")
        XCTAssertNil(plain.spoken)
        let request = ConfirmRequest(title: "t", message: "m", details: [], confirmLabel: "OK", onConfirm: {})
        XCTAssertFalse(request.isPermanent)
    }

    func testDeleteForGoodIsTheDangerChoiceAndSaysPermanent() {
        let trash = WorkspaceViewModel.removalChoices(selected: .trash)
        XCTAssertEqual(trash.map { $0.title }, ["Move to Trash", "Delete for good"], "the safe default first")
        XCTAssertEqual(trash.map { $0.isSelected }, [true, false])
        XCTAssertEqual(trash.map { $0.isDestructive }, [false, true], "red words even before it is chosen")
        XCTAssertNil(trash[0].spoken)
        XCTAssertEqual(trash[1].spoken, "Delete for good, permanent")
        XCTAssertEqual(WorkspaceViewModel.removalChoices(selected: .deleteNow).map { $0.isSelected }, [false, true])
    }

    func testTheLineUnderTheCleanupButtonSaysWhatItDoes() {
        XCTAssertEqual(WorkspaceViewModel.removalSummary(forGood: false, deleteBranches: false),
                       "Moves to the Trash \u{00B7} branches stay")
        XCTAssertEqual(WorkspaceViewModel.removalSummary(forGood: true, deleteBranches: true),
                       "Deletes for good \u{00B7} merged branches deleted")
    }

    func testAppleScriptEscape() {
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("plain"), "plain")
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("say \"hi\""), "say \\\"hi\\\"")
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("a\\b"), "a\\\\b")
        // Backslashes first: the one added for a quote must not be doubled again.
        XCTAssertEqual(TerminalLauncher.appleScriptEscape("\\\""), "\\\\\\\"")
    }
}

final class NotifierNameTests: XCTestCase {
    func testOldNotificationIdsAreAnsweredAsTheCurrentOnes() {
        XCTAssertEqual(Notifier.currentName("TEND_REVIEW_IDLE"), Notifier.reviewIdleAction)
        XCTAssertEqual(Notifier.currentName("TEND_LEFTOVERS"), Notifier.leftoversCategory)
        XCTAssertEqual(Notifier.currentName("KEEL_SLEPT"), "KEEL_SLEPT")
        XCTAssertEqual(Notifier.currentName("com.apple.UNNotificationDefaultActionIdentifier"),
                       "com.apple.UNNotificationDefaultActionIdentifier")
    }
}

// MARK: - MiniBar (render cost)

final class MiniBarAnimationTests: XCTestCase {

    func testTheGlideIsKeyedOnTheDrawnLengthInHalfPoints() {
        // 40 pt bar: 0.5 -> 20 pt -> 40 half points.
        XCTAssertEqual(MiniBar.animationStep(fraction: 0.5, width: 40), 40)
        // A size that moved by a few bytes (far less than a pixel) does not start a 250 ms glide.
        XCTAssertEqual(MiniBar.animationStep(fraction: 0.5, width: 40),
                       MiniBar.animationStep(fraction: 0.5004, width: 40))
        // A visible change does.
        XCTAssertNotEqual(MiniBar.animationStep(fraction: 0.5, width: 40),
                          MiniBar.animationStep(fraction: 0.52, width: 40))
    }

    func testOutOfRangeAndBrokenFractionsAreClamped() {
        XCTAssertEqual(MiniBar.animationStep(fraction: -1, width: 56), 0)
        XCTAssertEqual(MiniBar.animationStep(fraction: 3, width: 56), 112)
        XCTAssertEqual(MiniBar.animationStep(fraction: .nan, width: 56), 0)
        XCTAssertEqual(MiniBar.animationStep(fraction: .infinity, width: 56), 0)
    }
}
