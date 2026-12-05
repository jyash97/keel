// ProtectedWorktreeRemoverTests.swift
// Removing worktrees that hold unsaved work, run for real: real git repos in a temp folder, the real
// `git stash`, and the real Trash. The promise under test: the work is saved first (a stash for uncommitted
// files, a `keel-rescue/...` branch for a detached HEAD, an unlock for a locked worktree), the folder goes to
// the Trash, the branch is never deleted, and any failed or doubtful step skips that worktree untouched.
// A test that needs the Trash skips when it is not available. Moved folders end up in the user's Trash.
import XCTest
@testable import KeelCore

final class ProtectedWorktreeRemoverTests: XCTestCase {
    private var fx: GitFixture!
    private let remover = ProtectedWorktreeRemover()
    private let now = Date(timeIntervalSince1970: 1_700_000_000)   // 2023-11-14T22:13:20Z

    override func setUpWithError() throws {
        fx = try GitFixture()
    }

    override func tearDown() {
        fx?.cleanUp()
    }

    private func requireTrash() throws {
        try XCTSkipIf(TrashProbe.failure != nil, "The Trash is not available here: \(TrashProbe.failure ?? "")")
    }

    /// The plan the Workspace tab would have shown for one worktree (it must be selectable).
    private func plan(_ wt: Worktree) throws -> ProtectedRemovalItem {
        let items = ProtectedRemovalPlan.plan(for: [wt], now: now)
        return try XCTUnwrap(items.first, "the worktree should be selectable")
    }

    // MARK: - Uncommitted work is stashed, then the folder goes to the Trash

    func testDirtyWorktreeIsStashedThenTrashedAndTheStashIsInGitStashList() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-dirty")
        try fx.write("changed\n", to: path + "/a.txt")      // a tracked file, edited
        try fx.write("brand new\n", to: path + "/new.txt")   // and an untracked one
        let wt = fx.scanned(path, repo: repo, branch: "wt-dirty", stale: false, dirty: true,
                            protection: "2 uncommitted files", sizeBytes: 4_096)
        let item = try plan(wt)
        guard case .stash(let message) = try XCTUnwrap(item.steps.first) else { return XCTFail("expected a stash step") }

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.stashed, 1)
        XCTAssertEqual(outcome.freedBytes, 4_096)
        XCTAssertEqual(outcome.rescueBranches, [])
        XCTAssertFalse(fx.exists(path), "the folder is in the Trash")
        XCTAssertFalse(fx.listedPaths(repo).contains(path), "git's record of that folder is gone")

        let stashes = fx.stashList(repo)
        XCTAssertEqual(stashes.count, 1)
        XCTAssertTrue(stashes[0].contains(message), "the stash carries the planned message: \(stashes[0])")
        XCTAssertTrue(fx.git(repo, ["stash", "show", "--name-only", "stash@{0}"]).stdout.contains("a.txt"),
                      "the edit to the tracked file is in the stash")
        XCTAssertTrue(fx.git(repo, ["ls-tree", "-r", "--name-only", "stash@{0}^3"]).stdout.contains("new.txt"),
                      "the untracked file is in the stash too")
        XCTAssertTrue(fx.branchExists(repo, "wt-dirty"), "the branch is never deleted")
    }

    func testACleanLookingWorktreeThatIsOnlyProtectedForUnpushedCommitsIsTrashedWithoutAStash() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-ahead")
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "only here"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "wt-ahead", merged: false, stale: false, localOnly: 1,
                            protection: "1 commit not pushed")
        let item = try plan(wt)
        XCTAssertTrue(item.steps.isEmpty)

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.stashed, 0)
        XCTAssertFalse(fx.exists(path))
        XCTAssertTrue(fx.stashList(repo).isEmpty)
        XCTAssertTrue(fx.branchExists(repo, "wt-ahead"), "the branch keeps the unpushed commit")
    }

    // MARK: - Detached HEAD

    func testDetachedWorktreeGetsARescueBranchAtItsLastCommit() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-detached", detached: true)
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "work only here"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: nil, merged: false, stale: false, localOnly: 1,
                            protection: "1 commit not pushed", sizeBytes: 100)
        let item = try plan(wt)
        let planned = try XCTUnwrap(item.rescueBranch, "a detached worktree with its own commit needs a rescue branch")
        XCTAssertTrue(planned.hasPrefix("keel-rescue/wt-detached-"))

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.stashed, 0)
        XCTAssertEqual(outcome.rescueBranches, [planned])
        XCTAssertEqual(fx.git(repo, ["rev-parse", "refs/heads/" + planned]).trimmed, wt.head,
                       "the rescue branch points at the worktree's last commit")
        XCTAssertFalse(fx.exists(path))
        XCTAssertFalse(fx.listedPaths(repo).contains(path))
    }

    func testDetachedAndDirtyWorktreeGetsBothARescueBranchAndAStash() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-both", detached: true)
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "work only here"]).ok)
        try fx.write("unsaved\n", to: path + "/notes.txt")
        let wt = fx.scanned(path, repo: repo, branch: nil, merged: false, stale: false, dirty: true, localOnly: 1,
                            protection: "1 uncommitted file")
        let item = try plan(wt)
        XCTAssertEqual(item.steps.count, 2)

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.stashed, 1)
        XCTAssertEqual(outcome.rescueBranches.count, 1)
        XCTAssertEqual(fx.stashList(repo).count, 1)
        if let branch = outcome.rescueBranches.first {
            XCTAssertEqual(fx.git(repo, ["rev-parse", "refs/heads/" + branch]).trimmed, wt.head)
        }
        XCTAssertFalse(fx.exists(path))
    }

    func testARescueBranchNameThatIsTakenGetsASuffix() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-twice", detached: true)
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "work only here"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: nil, merged: false, stale: false, localOnly: 1,
                            protection: "1 commit not pushed")
        let item = try plan(wt)
        let planned = try XCTUnwrap(item.rescueBranch)
        XCTAssertTrue(fx.git(repo, ["branch", planned, "main"]).ok)   // the name is already used

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.rescueBranches, [planned + "-2"])
        XCTAssertEqual(fx.git(repo, ["rev-parse", "refs/heads/" + planned + "-2"]).trimmed, wt.head)
        XCTAssertTrue(fx.branchExists(repo, planned), "the branch that was already there is not touched")
    }

    // MARK: - Locked

    func testLockedWorktreeIsUnlockedThenTrashedAndItsRecordIsGone() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-locked")
        XCTAssertTrue(fx.git(repo, ["worktree", "lock", path]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "wt-locked", stale: false, locked: true, protection: "locked")
        let item = try plan(wt)
        XCTAssertEqual(item.steps, [.unlock])

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.removed, 1)
        XCTAssertFalse(fx.exists(path))
        XCTAssertFalse(fx.listedPaths(repo).contains(path), "git removes a locked record only after the unlock")
        XCTAssertTrue(fx.branchExists(repo, "wt-locked"))
    }

    func testAWorktreeLockedSinceTheScanIsSkippedAndNothingIsStashed() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-newlock")
        try fx.write("unsaved\n", to: path + "/notes.txt")
        let wt = fx.scanned(path, repo: repo, branch: "wt-newlock", stale: false, dirty: true,
                            protection: "1 uncommitted file")
        let item = try plan(wt)
        XCTAssertFalse(item.steps.contains(.unlock), "the card did not say it would unlock")
        XCTAssertTrue(fx.git(repo, ["worktree", "lock", path]).ok)

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-newlock: " + WorktreeNesting.lockedSinceScanReason])
        XCTAssertTrue(fx.exists(path + "/notes.txt"))
        XCTAssertTrue(fx.stashList(repo).isEmpty)
        XCTAssertTrue(fx.listedPaths(repo).contains(path))
    }

    // MARK: - git keeps the record: reported, not dropped

    func testARecordGitWouldNotRemoveIsReported() throws {
        try requireTrash()
        // Folder permissions are what make git refuse here; they do not stop root.
        try XCTSkipIf(getuid() == 0, "file permissions do not apply to root")
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-kept")
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "only here"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "wt-kept", merged: false, stale: false, localOnly: 1,
                            protection: "1 commit not pushed")
        let item = try plan(wt)
        // git cannot delete its admin folder for this worktree, so `git worktree remove` fails after the Trash.
        let admin = repo + "/.git/worktrees"
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: admin)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: admin) }

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.removedPaths, [path])
        XCTAssertEqual(outcome.keptRecordPaths, [path], "the caller lists it as a deleted copy")
        XCTAssertFalse(fx.exists(path), "the folder is in the Trash")
        XCTAssertTrue(fx.branchExists(repo, "wt-kept"))
    }

    // MARK: - Re-checks: anything doubtful skips the worktree untouched

    func testWorktreeWhoseHeadMovedSinceTheScanIsSkippedAndNothingIsStashed() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-moved")
        try fx.write("unsaved\n", to: path + "/notes.txt")
        let wt = fx.scanned(path, repo: repo, branch: "wt-moved", stale: false, dirty: true,
                            protection: "1 uncommitted file")
        let item = try plan(wt)
        XCTAssertTrue(fx.git(path, ["add", "notes.txt"]).ok)
        XCTAssertTrue(fx.git(path, ["commit", "-q", "-m", "saved by someone"]).ok)   // HEAD moved

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-moved: changed since the scan"])
        XCTAssertTrue(fx.exists(path + "/notes.txt"))
        XCTAssertTrue(fx.stashList(repo).isEmpty)
        XCTAssertTrue(fx.listedPaths(repo).contains(path))
    }

    func testWorktreeThatIsNotProtectedIsNotRemovable() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-plain")
        let wt = fx.scanned(path, repo: repo, branch: "wt-plain", protection: nil)
        // The Workspace tab would never offer it; the remover refuses it all the same.
        let outcome = remover.remove([ProtectedRemovalItem(worktree: wt, steps: [], risks: [])])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-plain: not removable"])
        XCTAssertTrue(fx.exists(path))
    }

    func testTheMainCheckoutIsNotRemovable() throws {
        let repo = try fx.makeRepo()
        let wt = fx.scanned(repo, repo: repo, branch: "main", protection: "locked")

        let outcome = remover.remove([ProtectedRemovalItem(worktree: wt, steps: [], risks: [])])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped, ["repo: not removable"])
        XCTAssertTrue(fx.exists(repo + "/a.txt"))
    }

    func testWorktreeWithAnotherWorktreeInsideIsSkippedAndNothingIsStashed() throws {
        let repo = try fx.makeRepo()
        let outer = fx.addWorktree(repo, name: "wt-outer")
        let inner = outer + "/inner"
        XCTAssertTrue(fx.git(repo, ["worktree", "add", "-q", "-b", "inner", inner]).ok)
        try fx.exclude(repo, "inner/")
        try fx.write("unsaved\n", to: outer + "/notes.txt")
        let wt = fx.scanned(outer, repo: repo, branch: "wt-outer", stale: false, dirty: true,
                            protection: "1 uncommitted file")
        let item = try plan(wt)

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-outer: another worktree or repo is inside it"])
        XCTAssertTrue(fx.exists(inner), "the Trash would have taken the inner worktree along")
        XCTAssertTrue(fx.exists(outer + "/notes.txt"))
        XCTAssertTrue(fx.stashList(repo).isEmpty)
    }

    func testAPathFromTheScanInsideTheWorktreeAlsoStopsIt() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-holder")
        try fx.write("unsaved\n", to: path + "/notes.txt")
        let wt = fx.scanned(path, repo: repo, branch: "wt-holder", stale: false, dirty: true,
                            protection: "1 uncommitted file")
        let item = try plan(wt)

        let outcome = remover.remove([item], knownPaths: [path + "/vendor/some-repo"])

        XCTAssertEqual(outcome.skipped, ["wt-holder: another worktree or repo is inside it"])
        XCTAssertTrue(fx.stashList(repo).isEmpty)
        XCTAssertTrue(fx.exists(path + "/notes.txt"))
    }

    func testWorktreeWithAProcessInsideIsSkipped() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-busy")
        try fx.write("unsaved\n", to: path + "/notes.txt")
        let wt = fx.scanned(path, repo: repo, branch: "wt-busy", stale: false, dirty: true,
                            protection: "1 uncommitted file")
        let item = try plan(wt)
        try startProcess(inside: path)

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.skipped.count, 1)
        XCTAssertTrue(outcome.skipped.first?.hasPrefix("wt-busy: in use by ") ?? false,
                      "skipped: \(outcome.skipped)")
        XCTAssertTrue(fx.stashList(repo).isEmpty)
        XCTAssertTrue(fx.exists(path + "/notes.txt"))
    }

    func testOneSkippedWorktreeDoesNotStopTheOthers() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let moved = fx.addWorktree(repo, name: "wt-moved")
        let fine = fx.addWorktree(repo, name: "wt-fine")
        try fx.write("a\n", to: moved + "/notes.txt")
        try fx.write("b\n", to: fine + "/notes.txt")
        let movedItem = try plan(fx.scanned(moved, repo: repo, branch: "wt-moved", stale: false, dirty: true,
                                            protection: "1 uncommitted file"))
        let fineItem = try plan(fx.scanned(fine, repo: repo, branch: "wt-fine", stale: false, dirty: true,
                                           protection: "1 uncommitted file"))
        XCTAssertTrue(fx.git(moved, ["add", "notes.txt"]).ok)
        XCTAssertTrue(fx.git(moved, ["commit", "-q", "-m", "saved by someone"]).ok)

        let outcome = remover.remove([movedItem, fineItem])

        XCTAssertEqual(outcome.removed, 1)
        XCTAssertEqual(outcome.stashed, 1)
        XCTAssertEqual(outcome.skipped, ["wt-moved: changed since the scan"])
        XCTAssertTrue(fx.exists(moved))
        XCTAssertFalse(fx.exists(fine))
        XCTAssertEqual(fx.stashList(repo).count, 1)
    }
}
