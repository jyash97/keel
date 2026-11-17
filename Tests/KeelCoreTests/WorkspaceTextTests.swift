// WorkspaceTextTests.swift
// Unit tests for the plain words of the Cleanup tab (WorkspaceText).
import XCTest
@testable import KeelCore

final class WorkspaceTextTests: XCTestCase {
    private func worktree(dirty: Bool = false, unpushed: Int = 0, merged: Bool = false, locked: Bool = false,
                          inUse: Bool = false, protection: String? = nil) -> Worktree {
        Worktree(path: "/code/app-wt/feature-x", repoPath: "/code/app", repoName: "app", branch: "feature-x",
                 head: "abc", isMerged: merged, isDirty: dirty, isLocked: locked, isPrunable: false, inUse: inUse,
                 localOnlyCommits: unpushed, lastActivity: nil, protectionReason: protection,
                 isStale: false, staleReason: nil)
    }

    func testBigSuffixNamesTheCountAndTheSelection() {
        XCTAssertEqual(WorkspaceText.bigSuffix(selected: 6, total: 6), " in 6 old worktrees")
        XCTAssertEqual(WorkspaceText.bigSuffix(selected: 1, total: 1), " in 1 old worktree")
        XCTAssertEqual(WorkspaceText.bigSuffix(selected: 4, total: 6), " in 4 of 6 old worktrees")
    }

    func testKeptReasonsAreSentences() {
        XCTAssertEqual(WorkspaceText.keptReason(worktree(dirty: true, protection: "3 uncommitted files")),
                       "Has changes you haven't saved \u{2014} kept")
        XCTAssertEqual(WorkspaceText.keptReason(worktree(unpushed: 2, protection: "2 commits not pushed")),
                       "Has 2 commits you haven't pushed \u{2014} kept")
        XCTAssertEqual(WorkspaceText.keptReason(worktree(unpushed: 1, protection: "1 commit not pushed")),
                       "Has 1 commit you haven't pushed \u{2014} kept")
        XCTAssertEqual(WorkspaceText.keptReason(worktree(dirty: true, unpushed: 2, locked: true, protection: "x")),
                       "Has changes you haven't saved, 2 commits you haven't pushed and a lock on it \u{2014} kept")
        XCTAssertEqual(WorkspaceText.keptReason(worktree(locked: true, protection: "locked")),
                       "Locked in git \u{2014} kept")
        XCTAssertEqual(WorkspaceText.keptReason(worktree(protection: "could not inspect (git timed out)")),
                       "Keel could not check it \u{2014} kept")
        XCTAssertEqual(WorkspaceText.keptReason(worktree(inUse: true)),
                       "Open in a terminal or editor \u{2014} kept")
    }

    func testAMergedWorktreeDoesNotCountItsCommitsAsUnpushed() {
        XCTAssertEqual(WorkspaceText.keptReason(worktree(unpushed: 3, merged: true, locked: true, protection: "locked")),
                       "Locked in git \u{2014} kept")
    }

    func testKeptTitle() {
        XCTAssertEqual(WorkspaceText.keptTitle(withWork: 3, inUseOnly: 0), "Kept safe: 3 \u{2014} they have unsaved work")
        XCTAssertEqual(WorkspaceText.keptTitle(withWork: 1, inUseOnly: 0), "Kept safe: 1 \u{2014} it has unsaved work")
        XCTAssertEqual(WorkspaceText.keptTitle(withWork: 0, inUseOnly: 2), "Kept safe: 2 \u{2014} they are open right now")
        XCTAssertEqual(WorkspaceText.keptTitle(withWork: 2, inUseOnly: 1),
                       "Kept safe: 3 \u{2014} unsaved work, or open right now")
    }
}
