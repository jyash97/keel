// WorktreeTests.swift
// Unit tests for the pure worktree logic: porcelain parsing and stale / protected rules.
import XCTest
@testable import KeelCore

final class WorktreePorcelainParserTests: XCTestCase {
    private let sample = """
    worktree /Users/me/code/app
    HEAD aaaa111
    branch refs/heads/main

    worktree /Users/me/code/app-feature
    HEAD bbbb222
    branch refs/heads/feature/x

    worktree /Users/me/code/app-detached
    HEAD cccc333
    detached

    worktree /Users/me/code/app-locked
    HEAD dddd444
    branch refs/heads/locked-one
    locked busy building

    worktree /Users/me/code/app-gone
    HEAD eeee555
    branch refs/heads/gone
    prunable gitdir file points to non-existent location

    """

    func testSkipsMainWorktree() {
        let result = WorktreePorcelainParser.parse(sample)
        XCTAssertEqual(result.count, 4)
        XCTAssertFalse(result.contains { $0.path == "/Users/me/code/app" })
    }

    func testParsesBranchAndHead() {
        let result = WorktreePorcelainParser.parse(sample)
        XCTAssertEqual(result[0].path, "/Users/me/code/app-feature")
        XCTAssertEqual(result[0].head, "bbbb222")
        XCTAssertEqual(result[0].branch, "feature/x")
        XCTAssertFalse(result[0].isDetached)
    }

    func testParsesDetached() {
        let result = WorktreePorcelainParser.parse(sample)
        XCTAssertTrue(result[1].isDetached)
        XCTAssertNil(result[1].branch)
    }

    func testParsesLockedWithReason() {
        let result = WorktreePorcelainParser.parse(sample)
        XCTAssertTrue(result[2].isLocked)
        XCTAssertEqual(result[2].lockReason, "busy building")
    }

    func testParsesPrunable() {
        let result = WorktreePorcelainParser.parse(sample)
        XCTAssertTrue(result[3].isPrunable)
        XCTAssertEqual(result[3].pruneReason, "gitdir file points to non-existent location")
    }

    func testBareLockedHasNoReason() {
        let text = "worktree /a\nHEAD 1\nbranch refs/heads/main\n\nworktree /b\nHEAD 2\nbranch refs/heads/b\nlocked\n"
        let result = WorktreePorcelainParser.parse(text)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].isLocked)
        XCTAssertNil(result[0].lockReason)
    }

    func testEmptyInput() {
        XCTAssertEqual(WorktreePorcelainParser.parse("").count, 0)
    }
}

final class StaleRulesTests: XCTestCase {
    func testDirtyIsProtected() {
        XCTAssertEqual(StaleRules.protectionReason(dirty: true, locked: false, merged: true, localOnlyCommits: 0),
                       "uncommitted changes")
    }

    func testLockedIsProtected() {
        XCTAssertEqual(StaleRules.protectionReason(dirty: false, locked: true, merged: true, localOnlyCommits: 0),
                       "locked")
    }

    func testUnpushedCommitsAreProtectedWhenNotMerged() {
        XCTAssertEqual(StaleRules.protectionReason(dirty: false, locked: false, merged: false, localOnlyCommits: 3),
                       "3 commits not pushed")
        XCTAssertEqual(StaleRules.protectionReason(dirty: false, locked: false, merged: false, localOnlyCommits: 1),
                       "1 commit not pushed")
    }

    func testMergedWithLocalOnlyCommitsIsNotProtected() {
        XCTAssertNil(StaleRules.protectionReason(dirty: false, locked: false, merged: true, localOnlyCommits: 2))
    }

    func testCleanIsNotProtected() {
        XCTAssertNil(StaleRules.protectionReason(dirty: false, locked: false, merged: false, localOnlyCommits: 0))
    }

    func testMergedAndIdleOneDayIsStale() {
        XCTAssertTrue(StaleRules.isStale(merged: true, isProtected: false, inUse: false, prunable: false,
                                         idleDays: 1, staleDays: 7))
    }

    func testMergedButActiveToday() {
        XCTAssertFalse(StaleRules.isStale(merged: true, isProtected: false, inUse: false, prunable: false,
                                          idleDays: 0, staleDays: 7))
    }

    func testNotMergedNeedsStaleDays() {
        XCTAssertFalse(StaleRules.isStale(merged: false, isProtected: false, inUse: false, prunable: false,
                                          idleDays: 6, staleDays: 7))
        XCTAssertTrue(StaleRules.isStale(merged: false, isProtected: false, inUse: false, prunable: false,
                                         idleDays: 7, staleDays: 7))
    }

    func testProtectedInUseOrPrunableIsNeverStale() {
        XCTAssertFalse(StaleRules.isStale(merged: true, isProtected: true, inUse: false, prunable: false,
                                          idleDays: 30, staleDays: 7))
        XCTAssertFalse(StaleRules.isStale(merged: true, isProtected: false, inUse: true, prunable: false,
                                          idleDays: 30, staleDays: 7))
        XCTAssertFalse(StaleRules.isStale(merged: true, isProtected: false, inUse: false, prunable: true,
                                          idleDays: 30, staleDays: 7))
    }

    func testReasonText() {
        XCTAssertEqual(StaleRules.staleReason(merged: true, idleDays: 9), "Merged and untouched for 9 days")
        XCTAssertEqual(StaleRules.staleReason(merged: false, idleDays: 12), "Untouched for 12 days")
        XCTAssertEqual(StaleRules.staleReason(merged: true, idleDays: 1), "Merged and untouched for 1 day")
    }

    func testIdleDays() {
        let now = Date()
        XCTAssertEqual(StaleRules.idleDays(lastActivity: now.addingTimeInterval(-3 * 86_400 - 100), now: now), 3)
        XCTAssertEqual(StaleRules.idleDays(lastActivity: nil, now: now), 0)
    }
}
