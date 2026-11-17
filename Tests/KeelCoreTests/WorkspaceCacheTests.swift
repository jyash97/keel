// WorkspaceCacheTests.swift
// The remembered workspace scan: round trip, and tolerance for files written by other versions.
import XCTest
@testable import KeelCore

final class WorkspaceCacheTests: XCTestCase {
    private func tempHome() -> String {
        let dir = NSTemporaryDirectory() + "tend-cache-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir
    }

    func testRoundTripKeepsSizesAndFlags() {
        let store = WorkspaceCacheStore(paths: Paths(home: tempHome()))
        XCTAssertNil(store.load())
        let wt = Worktree(path: "/r/wt-a", repoPath: "/r", repoName: "r", branch: "feat", head: "abc",
                          isMerged: true, isDirty: false, isLocked: false, isPrunable: false, inUse: false,
                          localOnlyCommits: 0, lastActivity: Date(timeIntervalSince1970: 1_000),
                          protectionReason: nil, isStale: true, staleReason: "merged",
                          sizeBytes: 1_234, nodeModulesBytes: 1_000, defaultBranch: "main")
        let report = WorktreeReport(worktrees: [wt], repoCount: 1, scannedAt: Date(timeIntervalSince1970: 2_000))
        store.save(report)
        XCTAssertEqual(store.load(), report)
    }

    func testRepoPathsAreRememberedWithTheScan() {
        let store = WorkspaceCacheStore(paths: Paths(home: tempHome()))
        // A repo with only its main checkout has no worktree rows, but the repo list still names it.
        let report = WorktreeReport(worktrees: [], repoCount: 2, repoPaths: ["/r/a", "/r/b"],
                                    scannedAt: Date(timeIntervalSince1970: 2_000))
        store.save(report)
        XCTAssertEqual(store.load()?.repoPaths, ["/r/a", "/r/b"])
        XCTAssertEqual(store.load(), report)
    }

    func testACacheWrittenBeforeRepoPathsStillLoads() throws {
        let json = #"{"worktrees":[],"repoCount":3,"scannedAt":1000,"futureField":true}"#
        let report = try JSONDecoder().decode(WorktreeReport.self, from: Data(json.utf8))
        XCTAssertEqual(report.repoCount, 3)
        XCTAssertTrue(report.repoPaths.isEmpty)
        XCTAssertTrue(report.worktrees.isEmpty)
        XCTAssertTrue(WorktreeReport.empty.repoPaths.isEmpty)
    }

    func testOldOrNewFieldsStillDecode() throws {
        // Missing fields (an older Keel) and unknown fields (a newer Keel) both load.
        let json = #"{"path":"/r/wt","repoPath":"/r","head":"abc","isStale":true,"futureField":42}"#
        let wt = try JSONDecoder().decode(Worktree.self, from: Data(json.utf8))
        XCTAssertEqual(wt.path, "/r/wt")
        XCTAssertEqual(wt.repoName, "r")
        XCTAssertTrue(wt.isStale)
        XCTAssertFalse(wt.isMerged)
        XCTAssertNil(wt.sizeBytes)
    }
}

final class WorkspaceSafetyTests: XCTestCase {
    func testAnOlderCacheAssumesTheCautiousGitFlags() throws {
        // A cache written before these flags existed must not make a protected worktree removable.
        let json = #"{"path":"/r/wt","repoPath":"/r","head":"abc"}"#
        let wt = try JSONDecoder().decode(Worktree.self, from: Data(json.utf8))
        XCTAssertTrue(wt.repoHasOwnFilters)
        XCTAssertTrue(wt.hasSubmodules)
    }

    func testAWorktreeThatHoldsAnotherIsNotMoved() {
        let known = ["/r/wt-a", "/r/wt-a/.claude/worktrees/b", "/r/wt-ab"]
        XCTAssertTrue(WorktreeNesting.containsOther("/r/wt-a", known: known))
        XCTAssertFalse(WorktreeNesting.containsOther("/r/wt-ab", known: known), "a sibling with a longer name is not inside")
        XCTAssertFalse(WorktreeNesting.containsOther("/r/wt-a/.claude/worktrees/b", known: known))
    }

    func testPorcelainKeepsATrailingSpaceInAFolderName() {
        let text = "worktree /r\nHEAD aaa\nbranch refs/heads/main\n\nworktree /r/feature \r\nHEAD bbb\r\ndetached\r\n"
        let result = WorktreePorcelainParser.parse(text)
        XCTAssertEqual(result.first?.path, "/r/feature ")
        XCTAssertEqual(result.first?.head, "bbb")
    }
}
