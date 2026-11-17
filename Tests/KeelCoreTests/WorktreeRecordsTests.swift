// WorktreeRecordsTests.swift
// Removing git's record of a deleted worktree folder: exactly the records the user confirmed,
// never the repo-wide `git worktree prune`. The git tests build throwaway repos in a temp folder.
import XCTest
@testable import KeelCore

final class WorktreeRecordsRuleTests: XCTestCase {
    private func gone(path: String, locked: Bool = false, branch: String? = "feature") -> Worktree {
        Worktree(path: path, repoPath: "/nonexistent/repo", repoName: "repo", branch: branch, head: "abc123",
                 isMerged: false, isDirty: false, isLocked: locked, isPrunable: true, inUse: false,
                 localOnlyCommits: 0, lastActivity: nil, protectionReason: nil, isStale: false,
                 staleReason: nil)
    }

    func testPathUnderAnUnmountedVolumeIsDriveNotConnected() {
        XCTAssertTrue(WorktreeRecords.driveNotConnected("/Volumes/Backup/code/wt", volumeExists: { _ in false }))
    }

    func testPathUnderAMountedVolumeIsFine() {
        XCTAssertFalse(WorktreeRecords.driveNotConnected("/Volumes/Backup/code/wt", volumeExists: { _ in true }))
    }

    func testPathsOutsideVolumesAreNeverDriveNotConnected() {
        XCTAssertFalse(WorktreeRecords.driveNotConnected("/Users/me/code/wt", volumeExists: { _ in false }))
        XCTAssertFalse(WorktreeRecords.driveNotConnected("/Volumes", volumeExists: { _ in false }))
    }

    func testPruneLeavesAUnpluggedDriveAlone() {
        let wt = gone(path: "/Volumes/tend-test-missing-drive/code/wt")
        let outcome = WorktreeRecords.prune([wt], now: Date())
        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped.count, 1)
        XCTAssertTrue(outcome.skipped[0].contains("drive not connected"))
    }

    func testPruneLeavesALockedRecordAlone() {
        let wt = gone(path: "/tmp/tend-test-no-such-folder/wt", locked: true)
        let outcome = WorktreeRecords.prune([wt], now: Date())
        XCTAssertEqual(outcome.removed, 0)
        XCTAssertTrue(outcome.skipped[0].contains("locked"))
    }

    func testPruneIgnoresAWorktreeThatIsNotMarkedGone() {
        var wt = gone(path: "/tmp/tend-test-no-such-folder/wt")
        wt.isPrunable = false
        let outcome = WorktreeRecords.prune([wt], now: Date())
        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped.count, 1)
    }

    func testAnExistingFolderIsNeverRemoved() {
        // /tmp exists: a record whose folder is there must not be touched.
        let wt = gone(path: NSTemporaryDirectory())
        XCTAssertTrue(WorktreeRecords.folderExists(wt.path))
        XCTAssertFalse(WorktreeRecords.remove(wt))
        let outcome = WorktreeRecords.prune([wt], now: Date())
        XCTAssertEqual(outcome.removed, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: wt.path))
    }

    func testPruneOutcomeDefaultsToNoRescueBranches() {
        XCTAssertEqual(PruneOutcome(removed: 1, skipped: []).rescueBranches, [])
    }
}

final class WorktreeRecordsGitTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/git"), "git is not installed")
        let base = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tend-records-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        root = base.resolvingSymlinksInPath()
    }

    override func tearDown() {
        if let folder = root { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: - Helpers

    @discardableResult
    private func git(_ dir: String, _ args: [String]) -> ShellResult {
        let identity = ["-c", "user.name=Keel Test", "-c", "user.email=test@example.com",
                        "-c", "commit.gpgsign=false"]
        return Shell.git(dir, identity + args)
    }

    private func makeRepo() throws -> String {
        let repo = root.appendingPathComponent("repo").path
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        XCTAssertTrue(git(repo, ["init", "-q"]).ok)
        XCTAssertTrue(git(repo, ["symbolic-ref", "HEAD", "refs/heads/main"]).ok)
        XCTAssertTrue(git(repo, ["commit", "--allow-empty", "-q", "-m", "first"]).ok)
        return repo
    }

    private func addWorktree(_ repo: String, name: String, detached: Bool = false) -> String {
        let path = root.appendingPathComponent(name).path
        let args = detached ? ["worktree", "add", "-q", "--detach", path]
                            : ["worktree", "add", "-q", "-b", name, path]
        XCTAssertTrue(git(repo, args).ok)
        return path
    }

    private func listed(_ repo: String) -> [Worktree] {
        let out = git(repo, ["worktree", "list", "--porcelain"])
        return WorktreePorcelainParser.parse(out.stdout).map { raw -> Worktree in
            Worktree(path: raw.path, repoPath: repo, repoName: "repo", branch: raw.branch, head: raw.head,
                     isMerged: false, isDirty: false, isLocked: raw.isLocked, isPrunable: raw.isPrunable,
                     inUse: false, localOnlyCommits: 0, lastActivity: nil, protectionReason: nil,
                     isStale: false, staleReason: nil, defaultBranch: "refs/heads/main")
        }
    }

    private func find(_ list: [Worktree], name: String) -> Worktree? {
        list.first { $0.folderName == name }
    }

    // MARK: - Tests

    func testRemovingOneRecordLeavesTheOtherDeletedFolderAlone() throws {
        let repo = try makeRepo()
        let a = addWorktree(repo, name: "wt-a")
        let b = addWorktree(repo, name: "wt-b")
        try FileManager.default.removeItem(atPath: a)
        try FileManager.default.removeItem(atPath: b)

        let before = listed(repo)
        XCTAssertEqual(before.filter { $0.isPrunable }.count, 2)
        guard let recordA = find(before, name: "wt-a") else { return XCTFail("wt-a not listed") }

        XCTAssertTrue(WorktreeRecords.remove(recordA))

        let after = listed(repo)
        XCTAssertNil(find(after, name: "wt-a"))
        XCTAssertNotNil(find(after, name: "wt-b"))   // the record the user did not confirm survives
    }

    func testARecordWhoseFolderExistsIsNotRemoved() throws {
        let repo = try makeRepo()
        let a = addWorktree(repo, name: "wt-a")
        guard let record = find(listed(repo), name: "wt-a") else { return XCTFail("wt-a not listed") }

        XCTAssertFalse(WorktreeRecords.remove(record))
        XCTAssertTrue(FileManager.default.fileExists(atPath: a))
        XCTAssertNotNil(find(listed(repo), name: "wt-a"))
    }

    func testPruneRemovesOnlyTheListedRecords() throws {
        let repo = try makeRepo()
        let a = addWorktree(repo, name: "wt-a")
        let b = addWorktree(repo, name: "wt-b")
        try FileManager.default.removeItem(atPath: a)
        try FileManager.default.removeItem(atPath: b)
        guard let recordA = find(listed(repo), name: "wt-a") else { return XCTFail("wt-a not listed") }

        let outcome = WorktreeRecords.prune([recordA], now: Date())

        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.skipped, [])
        let after = listed(repo)
        XCTAssertNil(find(after, name: "wt-a"))
        XCTAssertNotNil(find(after, name: "wt-b"))
    }

    func testPruneKeepsTheCommitsOfADetachedWorktree() throws {
        let repo = try makeRepo()
        let d = addWorktree(repo, name: "wt-d", detached: true)
        XCTAssertTrue(git(d, ["commit", "--allow-empty", "-q", "-m", "work only here"]).ok)
        try FileManager.default.removeItem(atPath: d)
        guard let record = find(listed(repo), name: "wt-d") else { return XCTFail("wt-d not listed") }
        XCTAssertNil(record.branch)
        XCTAssertTrue(record.isPrunable)

        let outcome = WorktreeRecords.prune([record], now: Date())

        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.rescueBranches.count, 1)
        guard let branch = outcome.rescueBranches.first else { return }
        XCTAssertTrue(branch.hasPrefix("keel-rescue/"))
        XCTAssertEqual(git(repo, ["rev-parse", branch]).trimmed, record.head)
        XCTAssertNil(find(listed(repo), name: "wt-d"))
    }

    func testPruneNeedsNoRescueBranchWhenTheCommitIsInTheDefaultBranch() throws {
        let repo = try makeRepo()
        let d = addWorktree(repo, name: "wt-d", detached: true)   // same commit as main
        try FileManager.default.removeItem(atPath: d)
        guard let record = find(listed(repo), name: "wt-d") else { return XCTFail("wt-d not listed") }

        let outcome = WorktreeRecords.prune([record], now: Date())

        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.rescueBranches, [])
    }

    func testPruneLeavesALockedRecordInPlace() throws {
        let repo = try makeRepo()
        let a = addWorktree(repo, name: "wt-a")
        XCTAssertTrue(git(repo, ["worktree", "lock", a]).ok)
        try FileManager.default.removeItem(atPath: a)
        guard var record = find(listed(repo), name: "wt-a") else { return XCTFail("wt-a not listed") }
        record.isPrunable = true   // as the confirm card would have it, were it offered

        let outcome = WorktreeRecords.prune([record], now: Date())

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertNotNil(find(listed(repo), name: "wt-a"))
    }
}
