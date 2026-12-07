// WorktreeActionsTests.swift
// The destructive "clean up stale worktrees" actions, run for real: real git repos and worktrees in a temp
// folder, and the real Trash (FileManager.trashItem). A test that needs the Trash skips when it is not
// available. Each skip rule is checked on its own: the worktree must stay on disk, with git's record.
// Moved folders end up in the user's Trash, where `trashItem` puts them; they are small and named wt-*.
// The delete-for-good path (`removeWorktrees(mode: .deleteNow)`: rename, drop the record, `rm -rf`) needs no Trash
// and is tested in WorktreeDeleteNowTests and DeletingFoldersTests below.
import XCTest
@testable import KeelCore

final class WorktreeActionsTests: XCTestCase {
    private var fx: GitFixture!
    private let actions = WorktreeActions()

    override func setUpWithError() throws {
        fx = try GitFixture()
    }

    override func tearDown() {
        fx?.cleanUp()
    }

    private func requireTrash() throws {
        try XCTSkipIf(TrashProbe.failure != nil, "The Trash is not available here: \(TrashProbe.failure ?? "")")
    }

    // MARK: - The happy path

    func testStaleMergedWorktreeGoesToTheTrashAndItsRecordAndBranchAreRemoved() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-merged")
        let other = fx.addWorktree(repo, name: "wt-other")
        let wt = fx.scanned(path, repo: repo, branch: "wt-merged")

        let outcome = actions.trashWorktrees([wt], deleteMergedBranches: true)

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.trashedPaths, [path])
        XCTAssertEqual(outcome.branchesDeleted, 1)
        XCTAssertFalse(fx.exists(path), "the folder is in the Trash")
        XCTAssertFalse(fx.listedPaths(repo).contains(path), "git's record of exactly that folder is gone")
        XCTAssertFalse(fx.branchExists(repo, "wt-merged"), "a merged branch is deleted with git branch -d")
        XCTAssertTrue(fx.listedPaths(repo).contains(other), "a worktree that was not listed is untouched")
        XCTAssertTrue(fx.exists(other))
        XCTAssertTrue(fx.branchExists(repo, "main"))
    }

    func testByDefaultEveryBranchStaysAndOnlyTheFolderGoes() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-merged")
        let wt = fx.scanned(path, repo: repo, branch: "wt-merged")

        let outcome = actions.trashWorktrees([wt])   // "Delete merged PR branches" not ticked

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.branchesDeleted, 0)
        XCTAssertFalse(fx.exists(path), "the folder is in the Trash")
        XCTAssertFalse(fx.listedPaths(repo).contains(path), "git's record of that folder is gone")
        XCTAssertTrue(fx.branchExists(repo, "wt-merged"), "the branch stays unless the box is ticked")
    }

    func testTheDefaultBranchSurvivesWhenAWorktreeSitsOnIt() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        // The main checkout moves off `main`, so a linked worktree can have it checked out.
        XCTAssertTrue(fx.git(repo, ["checkout", "-q", "-b", "dev"]).ok)
        let path = fx.root.appendingPathComponent("wt-main").path
        XCTAssertTrue(fx.git(repo, ["worktree", "add", "-q", path, "main"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "main")   // on `main`, so it counts as merged

        let outcome = actions.trashWorktrees([wt], deleteMergedBranches: true)

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.branchesDeleted, 0)
        XCTAssertFalse(fx.exists(path))
        XCTAssertTrue(fx.branchExists(repo, "main"), "the default branch is never deleted")
    }

    // MARK: - Re-checks right before deleting

    func testWorktreeWithUncommittedChangesIsSkipped() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-dirty")
        let wt = fx.scanned(path, repo: repo, branch: "wt-dirty")   // the scan saw it clean
        try fx.write("new\n", to: path + "/new.txt")

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-dirty: changed since the scan"])
        XCTAssertEqual(outcome.branchesDeleted, 0)
        XCTAssertTrue(fx.exists(path + "/new.txt"))
        XCTAssertTrue(fx.listedPaths(repo).contains(path))
        XCTAssertTrue(fx.branchExists(repo, "wt-dirty"))
    }

    func testAnEditedTrackedFileIsAlsoChangedSinceTheScan() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-edited")
        let wt = fx.scanned(path, repo: repo, branch: "wt-edited")
        try fx.write("edited\n", to: path + "/a.txt")

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.skipped, ["wt-edited: changed since the scan"])
        XCTAssertTrue(fx.exists(path))
    }

    func testWorktreeWhoseHeadMovedSinceTheScanIsSkipped() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-moved")
        let wt = fx.scanned(path, repo: repo, branch: "wt-moved")   // HEAD as the scan saw it
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "new work"]).ok)
        XCTAssertNotEqual(fx.head(path), wt.head)

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-moved: changed since the scan"])
        XCTAssertTrue(fx.exists(path))
        XCTAssertTrue(fx.listedPaths(repo).contains(path))
    }

    func testCommitsThatExistOnlyInTheWorktreeAreNeverTrashed() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-ahead")
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "only here"]).ok)
        // Scanned after the commit, but not merged anywhere: no remote has these commits.
        let wt = fx.scanned(path, repo: repo, branch: "wt-ahead", merged: false)

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-ahead: changed since the scan"])
        XCTAssertTrue(fx.exists(path))
        XCTAssertTrue(fx.branchExists(repo, "wt-ahead"))
    }

    // MARK: - Nesting

    func testWorktreeWithAnotherWorktreeInsideIsSkipped() throws {
        let repo = try fx.makeRepo()
        let outer = fx.addWorktree(repo, name: "wt-outer")
        let inner = outer + "/inner"
        XCTAssertTrue(fx.git(repo, ["worktree", "add", "-q", "-b", "inner", inner]).ok)
        // Without this the inner folder would show up as untracked and the "changed" rule would fire first.
        try fx.exclude(repo, "inner/")
        let wt = fx.scanned(outer, repo: repo, branch: "wt-outer")

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-outer: another worktree or repo is inside it"])
        XCTAssertTrue(fx.exists(outer))
        XCTAssertTrue(fx.exists(inner), "the inner worktree would have gone to the Trash with it")
        XCTAssertTrue(fx.listedPaths(repo).contains(inner))
    }

    func testAPathFromTheScanInsideTheWorktreeAlsoStopsIt() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-holder")
        let wt = fx.scanned(path, repo: repo, branch: "wt-holder")

        let outcome = actions.trashWorktrees([wt], knownPaths: [path + "/vendor/some-repo"])

        XCTAssertEqual(outcome.skipped, ["wt-holder: another worktree or repo is inside it"])
        XCTAssertTrue(fx.exists(path))
    }

    func testAKnownPathNextToTheWorktreeDoesNotStopIt() throws {
        try requireTrash()
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-solo")
        let wt = fx.scanned(path, repo: repo, branch: "wt-solo")

        // "wt-solo-2" starts with the same letters but is not inside "wt-solo".
        let outcome = actions.trashWorktrees([wt], knownPaths: [path + "-2", repo])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.trashed, 1)
    }

    // MARK: - Locked since the scan

    func testTheLiveListNamesEveryPathAndOnlyTheLockedOnes() {
        // Real `git worktree list --porcelain` output (git 2.43): a main checkout, a detached worktree, a deleted
        // one (prunable), a locked one, one locked with a reason, and folder names with spaces.
        let text = """
        worktree /r/repo
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/main

        worktree /r/wt detached
        HEAD 1111111111111111111111111111111111111111
        detached

        worktree /r/wt gone
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/gone
        prunable gitdir file points to non-existent location

        worktree /r/wt locked
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/lk
        locked

        worktree /r/wt locked with reason
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/lkr
        locked on usb drive

        """
        let live = WorktreeNesting.parseLiveList(text)
        XCTAssertEqual(live.paths, ["/r/repo", "/r/wt detached", "/r/wt gone", "/r/wt locked",
                                    "/r/wt locked with reason"])
        XCTAssertEqual(live.lockedPaths, ["/r/wt locked", "/r/wt locked with reason"])
    }

    func testAWorktreeLockedSinceTheScanIsNeverTrashed() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-locked")
        let wt = fx.scanned(path, repo: repo, branch: "wt-locked")   // the scan saw it unlocked
        XCTAssertTrue(fx.git(repo, ["worktree", "lock", path]).ok)

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-locked: " + WorktreeNesting.lockedSinceScanReason])
        XCTAssertTrue(fx.exists(path + "/a.txt"))
        XCTAssertTrue(fx.listedPaths(repo).contains(path))
        XCTAssertTrue(fx.branchExists(repo, "wt-locked"))
    }

    // MARK: - Never act on anything else

    func testTheMainCheckoutIsNeverTrashed() throws {
        let repo = try fx.makeRepo()
        let wt = fx.scanned(repo, repo: repo, branch: "main")

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["repo: protected"])
        XCTAssertTrue(fx.exists(repo + "/a.txt"))
    }

    func testAWorktreeThatIsNotStaleOrIsProtectedIsLeftAlone() throws {
        let repo = try fx.makeRepo()
        let fresh = fx.addWorktree(repo, name: "wt-fresh")
        let guarded = fx.addWorktree(repo, name: "wt-guarded")
        let notStale = fx.scanned(fresh, repo: repo, branch: "wt-fresh", stale: false)
        let protected = fx.scanned(guarded, repo: repo, branch: "wt-guarded", protection: "1 commit not pushed")

        let outcome = actions.trashWorktrees([notStale, protected])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-fresh: protected", "wt-guarded: protected"])
        XCTAssertTrue(fx.exists(fresh))
        XCTAssertTrue(fx.exists(guarded))
    }

    func testAWorktreeWithAProcessInsideIsSkipped() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-busy")
        let wt = fx.scanned(path, repo: repo, branch: "wt-busy")
        try startProcess(inside: path)

        let outcome = actions.trashWorktrees([wt])

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["wt-busy: open in a terminal or editor"])
        XCTAssertTrue(fx.exists(path))
    }
}

// MARK: - node_modules

/// Real repos and linked worktrees (GitFixture), because `trashNodeModules` runs the same identity check as
/// removal (`WorktreeIdentity`): a folder that git does not confirm as a worktree of its repo keeps its node_modules.
final class WorktreeNodeModulesTests: XCTestCase {
    private var fx: GitFixture!
    private let actions = WorktreeActions()

    override func setUpWithError() throws {
        try XCTSkipIf(TrashProbe.failure != nil, "The Trash is not available here: \(TrashProbe.failure ?? "")")
        fx = try GitFixture()
    }

    override func tearDown() {
        fx?.cleanUp()
    }

    private func put(_ relative: String, in root: String, text: String = "x") throws {
        try fx.write(text, to: root + "/" + relative)
    }

    private func exists(_ path: String) -> Bool {
        fx.exists(path)
    }

    /// A real linked worktree of a new repo, as the scan would have listed it.
    private func linkedWorktree(_ name: String, stale: Bool = true, protection: String? = nil,
                                nodeModulesBytes: UInt64? = nil) throws -> (repo: String, wt: Worktree) {
        let repo = try fx.makeRepo(named: "repo-" + name)
        let path = fx.addWorktree(repo, name: name)
        return (repo, fx.scanned(path, repo: repo, branch: name, stale: stale, protection: protection,
                                 nodeModulesBytes: nodeModulesBytes))
    }

    func testOnlyTheOutermostNodeModulesFoldersAreMoved() throws {
        let (_, worktree) = try linkedWorktree("wt", nodeModulesBytes: 5_000)
        let wt = worktree.path
        try put("node_modules/pkg/index.js", in: wt)
        try put("node_modules/pkg/node_modules/inner/deep.js", in: wt)
        try put("packages/app/node_modules/dep/index.js", in: wt)
        try put("src/index.js", in: wt)
        try put("docs/node_modules", in: wt)   // a FILE with that name: not a folder, never touched

        let outcome = actions.trashNodeModules(in: [worktree])

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.movedPaths, [wt])
        XCTAssertEqual(outcome.moved, 2, "wt/node_modules and wt/packages/app/node_modules; the one inside the first goes along with it")
        XCTAssertEqual(outcome.bytes, 5_000, "the scan's size is counted once per worktree")
        XCTAssertFalse(exists(wt + "/node_modules"))
        XCTAssertFalse(exists(wt + "/packages/app/node_modules"))
        XCTAssertTrue(exists(wt + "/packages/app"), "only node_modules moved, not its parent")
        XCTAssertTrue(exists(wt + "/src/index.js"))
        XCTAssertTrue(exists(wt + "/docs/node_modules"))
        XCTAssertTrue(exists(wt + "/a.txt"), "the worktree itself stays")
    }

    func testNothingIsMovedFromAWorktreeThatIsNotStaleOrIsProtected() throws {
        let fresh = try linkedWorktree("fresh", stale: false).wt
        let guarded = try linkedWorktree("guarded", protection: "locked").wt
        try put("node_modules/a.js", in: fresh.path)
        try put("node_modules/a.js", in: guarded.path)

        let outcome = actions.trashNodeModules(in: [fresh, guarded])

        XCTAssertEqual(outcome.moved, 0)
        XCTAssertEqual(outcome.bytes, 0)
        XCTAssertTrue(exists(fresh.path + "/node_modules/a.js"))
        XCTAssertTrue(exists(guarded.path + "/node_modules/a.js"))
    }

    func testTheMainCheckoutKeepsItsNodeModules() throws {
        let repo = try fx.makeRepo()
        try put("node_modules/a.js", in: repo)

        let outcome = actions.trashNodeModules(in: [fx.scanned(repo, repo: repo, branch: "main")])

        XCTAssertEqual(outcome.moved, 0)
        XCTAssertTrue(exists(repo + "/node_modules/a.js"))
    }

    func testAWorktreeWithoutNodeModulesMovesNothing() throws {
        let (_, worktree) = try linkedWorktree("clean", nodeModulesBytes: 1_000)
        try put("src/index.js", in: worktree.path)

        let outcome = actions.trashNodeModules(in: [worktree])

        XCTAssertEqual(outcome.moved, 0)
        XCTAssertEqual(outcome.bytes, 0, "no bytes are claimed when nothing moved")
    }

    func testAFolderThatIsNotConfirmedAsAWorktreeKeepsItsNodeModules() throws {
        // A plain folder (no git at all) named as a worktree of a real repo.
        let repo = try fx.makeRepo()
        let plain = fx.root.appendingPathComponent("plain").path
        try put("node_modules/a.js", in: plain)
        // A record of the repo pointing at another project (a stale or crafted gitdir).
        _ = fx.addWorktree(repo, name: "wt-record")
        let victim = try fx.makeRepo(named: "victim")
        try put("node_modules/a.js", in: victim)
        try fx.write(victim + "/.git\n", to: repo + "/.git/worktrees/wt-record/gitdir")

        let outcome = actions.trashNodeModules(in: [
            Worktree(path: plain, repoPath: repo, repoName: "repo", branch: "plain", head: "abc123",
                     isMerged: true, isDirty: false, isLocked: false, isPrunable: false, inUse: false,
                     localOnlyCommits: 0, lastActivity: nil, protectionReason: nil, isStale: true,
                     staleReason: nil, nodeModulesBytes: 1_000),
            fx.scanned(victim, repo: repo, branch: nil, nodeModulesBytes: 1_000)
        ])

        XCTAssertEqual(outcome.moved, 0)
        XCTAssertEqual(outcome.skipped, ["plain: " + WorktreeIdentity.notConfirmedReason,
                                         "victim: " + WorktreeIdentity.notConfirmedReason])
        XCTAssertTrue(exists(plain + "/node_modules/a.js"))
        XCTAssertTrue(exists(victim + "/node_modules/a.js"))
    }

    func testALinkIsNeverFollowedOrMoved() throws {
        let (_, worktree) = try linkedWorktree("wt-links")
        let wt = worktree.path
        let elsewhere = fx.root.appendingPathComponent("elsewhere").path
        try put("node_modules/keep.js", in: elsewhere)
        try put("lib/keep.js", in: elsewhere)
        let fm = FileManager.default
        // node_modules itself a link, and a link to a folder that holds a node_modules.
        try fm.createSymbolicLink(atPath: wt + "/node_modules", withDestinationPath: elsewhere + "/node_modules")
        try fm.createSymbolicLink(atPath: wt + "/vendor", withDestinationPath: elsewhere)

        let outcome = actions.trashNodeModules(in: [worktree])

        XCTAssertEqual(outcome.moved, 0)
        XCTAssertTrue(exists(elsewhere + "/node_modules/keep.js"))
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: wt + "/node_modules"), "the link stays")
        // The check right before a move refuses both, and anything that is not below the worktree.
        XCTAssertNil(WorktreeActions.ownNodeModulesPath("node_modules", in: wt))
        XCTAssertNil(WorktreeActions.ownNodeModulesPath("vendor/node_modules", in: wt))
        XCTAssertNil(WorktreeActions.ownNodeModulesPath("../elsewhere/node_modules", in: wt))
        XCTAssertNil(WorktreeActions.ownNodeModulesPath("lib", in: elsewhere), "only folders named node_modules")
        try put("real/node_modules/a.js", in: wt)
        XCTAssertEqual(WorktreeActions.ownNodeModulesPath("real/node_modules", in: wt), wt + "/real/node_modules")
    }
}

// MARK: - Delete for good (a choice; the Trash is the default)

final class WorktreeDeleteNowTests: XCTestCase {
    private var fx: GitFixture!
    private let actions = WorktreeActions()

    override func setUpWithError() throws {
        fx = try GitFixture()
    }

    override func tearDown() {
        fx?.cleanUp()
    }

    /// Hidden folders next to the worktree that match Keel's pattern.
    private func hiddenSiblings() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: fx.root.path)) ?? []
        return names.filter { DeletingFolders.isLeftoverName($0) }
    }

    func testTheFolderIsRenamedAtOnceAndDeletedAfterwards() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-merged")
        let other = fx.addWorktree(repo, name: "wt-other")
        let wt = fx.scanned(path, repo: repo, branch: "wt-merged")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow, deleteMergedBranches: true)

        XCTAssertEqual(outcome.skipped, [])
        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.trashedPaths, [path])
        XCTAssertEqual(outcome.branchesDeleted, 1)
        XCTAssertFalse(fx.exists(path), "the worktree is gone from its place straight away")
        XCTAssertEqual(outcome.pendingDeletions.count, 1)
        let pending = try XCTUnwrap(outcome.pendingDeletions.first)
        XCTAssertEqual(pending.parent, fx.root.path)
        XCTAssertNotNil((pending.path as NSString).lastPathComponent.range(
            of: "^\\.wt-merged\\.keel-deleting-[0-9a-f]{8}$", options: .regularExpression))
        XCTAssertTrue(fx.exists(pending.path + "/a.txt"), "the renamed folder is still there until it is deleted")
        XCTAssertFalse(fx.listedPaths(repo).contains(path), "git's record is removed")
        XCTAssertFalse(fx.branchExists(repo, "wt-merged"), "a merged branch is deleted with git branch -d")
        XCTAssertTrue(fx.branchExists(repo, "main"))
        XCTAssertTrue(fx.exists(other), "a worktree that was not listed is untouched")
        XCTAssertTrue(fx.listedPaths(repo).contains(other))

        XCTAssertEqual(actions.finishDeleting(outcome), 1)
        XCTAssertFalse(fx.exists(pending.path), "rm -rf removed the renamed folder")
        XCTAssertEqual(hiddenSiblings(), [])
    }

    func testFilesGitIgnoresAreDeletedToo() throws {
        let repo = try fx.makeRepo()
        try fx.exclude(repo, ".env")
        try fx.exclude(repo, "build/")
        let path = fx.addWorktree(repo, name: "wt-ignored")
        try fx.write("SECRET=1\n", to: path + "/.env")
        try fx.write("x\n", to: path + "/build/out.js")
        let wt = fx.scanned(path, repo: repo, branch: "wt-ignored")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)
        XCTAssertEqual(outcome.trashed, 1, "ignored files do not count as changes")
        actions.finishDeleting(outcome)

        XCTAssertFalse(fx.exists(path))
        XCTAssertEqual(hiddenSiblings(), [])
    }

    func testTheDefaultBranchSurvivesWhenAWorktreeSitsOnIt() throws {
        let repo = try fx.makeRepo()
        XCTAssertTrue(fx.git(repo, ["checkout", "-q", "-b", "dev"]).ok)
        let path = fx.root.appendingPathComponent("wt-main").path
        XCTAssertTrue(fx.git(repo, ["worktree", "add", "-q", path, "main"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "main")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow, deleteMergedBranches: true)
        actions.finishDeleting(outcome)

        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.branchesDeleted, 0)
        XCTAssertFalse(fx.exists(path))
        XCTAssertTrue(fx.branchExists(repo, "main"), "the default branch is never deleted")
    }

    func testAnUnmergedBranchIsKept() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-unmerged")
        // Not merged into main, but nothing is unique to the worktree: the commit is on a remote ref.
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "feature"]).ok)
        XCTAssertTrue(fx.git(repo, ["update-ref", "refs/remotes/origin/wt-unmerged", fx.head(path)]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "wt-unmerged", merged: false)

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow, deleteMergedBranches: true)
        actions.finishDeleting(outcome)

        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.branchesDeleted, 0, "branchToDelete only names merged branches")
        XCTAssertTrue(fx.branchExists(repo, "wt-unmerged"))
        XCTAssertFalse(fx.exists(path))
    }

    // MARK: Skipped: the folder is not touched

    private func assertUntouched(_ path: String, repo: String, branch: String, _ outcome: TrashOutcome,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(outcome.trashed, 0, file: file, line: line)
        XCTAssertEqual(outcome.pendingDeletions, [], file: file, line: line)
        XCTAssertTrue(fx.exists(path + "/a.txt"), "the folder stays where it is", file: file, line: line)
        XCTAssertTrue(fx.listedPaths(repo).contains(path), "git keeps the record", file: file, line: line)
        XCTAssertTrue(fx.branchExists(repo, branch), file: file, line: line)
        XCTAssertEqual(hiddenSiblings(), [], "nothing was renamed", file: file, line: line)
    }

    func testDirtyWorktreeIsSkippedAndLeftAlone() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-dirty")
        let wt = fx.scanned(path, repo: repo, branch: "wt-dirty")
        try fx.write("new\n", to: path + "/new.txt")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-dirty: changed since the scan"])
        assertUntouched(path, repo: repo, branch: "wt-dirty", outcome)
        XCTAssertTrue(fx.exists(path + "/new.txt"))
    }

    func testANewFileIsSeenEvenWhenGitIsSetToHideUntrackedFiles() throws {
        // `status.showUntrackedFiles=no` (some people set it) must not make a worktree with new files look clean.
        let repo = try fx.makeRepo()
        XCTAssertTrue(fx.git(repo, ["config", "status.showUntrackedFiles", "no"]).ok)
        let path = fx.addWorktree(repo, name: "wt-hidden-new")
        let wt = fx.scanned(path, repo: repo, branch: "wt-hidden-new")
        try fx.write("agent's work\n", to: path + "/feature.swift")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-hidden-new: changed since the scan"])
        assertUntouched(path, repo: repo, branch: "wt-hidden-new", outcome)
        XCTAssertTrue(fx.exists(path + "/feature.swift"))
    }

    func testMovedHeadIsSkippedAndLeftAlone() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-moved")
        let wt = fx.scanned(path, repo: repo, branch: "wt-moved")
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "new work"]).ok)

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-moved: changed since the scan"])
        assertUntouched(path, repo: repo, branch: "wt-moved", outcome)
    }

    func testCommitsOnlyHereAreSkippedAndLeftAlone() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-ahead")
        XCTAssertTrue(fx.git(path, ["commit", "--allow-empty", "-q", "-m", "only here"]).ok)
        let wt = fx.scanned(path, repo: repo, branch: "wt-ahead", merged: false)

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-ahead: changed since the scan"])
        assertUntouched(path, repo: repo, branch: "wt-ahead", outcome)
    }

    func testNestedWorktreeIsSkippedAndLeftAlone() throws {
        let repo = try fx.makeRepo()
        let outer = fx.addWorktree(repo, name: "wt-outer")
        let inner = outer + "/inner"
        XCTAssertTrue(fx.git(repo, ["worktree", "add", "-q", "-b", "inner", inner]).ok)
        try fx.exclude(repo, "inner/")
        let wt = fx.scanned(outer, repo: repo, branch: "wt-outer")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-outer: another worktree or repo is inside it"])
        assertUntouched(outer, repo: repo, branch: "wt-outer", outcome)
        XCTAssertTrue(fx.exists(inner))
    }

    func testProtectedAndNotStaleAreSkippedAndLeftAlone() throws {
        let repo = try fx.makeRepo()
        let fresh = fx.addWorktree(repo, name: "wt-fresh")
        let guarded = fx.addWorktree(repo, name: "wt-guarded")
        let notStale = fx.scanned(fresh, repo: repo, branch: "wt-fresh", stale: false)
        let protected = fx.scanned(guarded, repo: repo, branch: "wt-guarded", protection: "locked")

        let outcome = actions.removeWorktrees([notStale, protected], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-fresh: protected", "wt-guarded: protected"])
        assertUntouched(fresh, repo: repo, branch: "wt-fresh", outcome)
        XCTAssertTrue(fx.exists(guarded + "/a.txt"))
    }

    func testTheMainCheckoutIsNeverRemoved() throws {
        let repo = try fx.makeRepo()
        let wt = fx.scanned(repo, repo: repo, branch: "main")

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["repo: protected"])
        XCTAssertEqual(outcome.pendingDeletions, [])
        XCTAssertTrue(fx.exists(repo + "/a.txt"))
        XCTAssertEqual(hiddenSiblings(), [])
    }

    func testAWorktreeLockedSinceTheScanIsSkippedAndLeftAlone() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-locked")
        let wt = fx.scanned(path, repo: repo, branch: "wt-locked")   // the scan saw it unlocked
        XCTAssertTrue(fx.git(repo, ["worktree", "lock", "--reason", "on a USB drive", path]).ok)

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-locked: " + WorktreeNesting.lockedSinceScanReason])
        XCTAssertEqual(outcome.keptRecordPaths, [])
        assertUntouched(path, repo: repo, branch: "wt-locked", outcome)
    }

    func testAProcessInsideStopsItAndLeavesTheFolder() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-busy")
        let wt = fx.scanned(path, repo: repo, branch: "wt-busy")
        try startProcess(inside: path)

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.skipped, ["wt-busy: open in a terminal or editor"])
        assertUntouched(path, repo: repo, branch: "wt-busy", outcome)
    }

    func testALinkInPlaceOfTheFolderIsNotRenamed() throws {
        let real = fx.root.appendingPathComponent("real").path
        try fx.write("x\n", to: real + "/a.txt")
        let link = fx.root.appendingPathComponent("wt-link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: real)

        guard case .failure(let problem) = actions.hideForDeletion(link) else {
            return XCTFail("a symbolic link must not be renamed for deletion")
        }
        XCTAssertEqual(problem.reason, "it is a link, not a folder")
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: link))
        XCTAssertTrue(fx.exists(real + "/a.txt"))
    }

    // MARK: The Trash setting still works

    func testTrashModeKeepsTheOlderBehaviour() throws {
        try XCTSkipIf(TrashProbe.failure != nil, "The Trash is not available here: \(TrashProbe.failure ?? "")")
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-trash")
        let wt = fx.scanned(path, repo: repo, branch: "wt-trash")

        let outcome = actions.removeWorktrees([wt], mode: .trash, deleteMergedBranches: true)

        XCTAssertEqual(outcome.trashed, 1)
        XCTAssertEqual(outcome.pendingDeletions, [], "nothing is left to delete: the folder is in the Trash")
        XCTAssertFalse(fx.exists(path))
        XCTAssertFalse(fx.listedPaths(repo).contains(path))
        XCTAssertFalse(fx.branchExists(repo, "wt-trash"), "ticked: the merged branch goes with git branch -d")
        XCTAssertEqual(hiddenSiblings(), [])
    }
}

// MARK: - Names, the guard, and leftovers

final class DeletingFoldersTests: XCTestCase {
    private var fx: GitFixture!

    override func setUpWithError() throws {
        fx = try GitFixture()
    }

    override func tearDown() {
        fx?.cleanUp()
    }

    // MARK: Names

    func testHiddenNameHasTheExactPattern() {
        XCTAssertEqual(DeletingFolders.hiddenName(for: "wt-a", token: "0123abcd"), ".wt-a.keel-deleting-0123abcd")
        let made = DeletingFolders.makeToken()
        XCTAssertEqual(made.count, 8)
        XCTAssertTrue(made.allSatisfy { "0123456789abcdef".contains($0) })
        XCTAssertTrue(DeletingFolders.isLeftoverName(DeletingFolders.hiddenName(for: "wt-a")))
        XCTAssertNotEqual(DeletingFolders.hiddenName(for: "wt-a"), DeletingFolders.hiddenName(for: "wt-a"))
    }

    func testALongNameIsCutSoTheHiddenNameFits() {
        let long = String(repeating: "\u{00E9}", count: 300)
        let name = DeletingFolders.hiddenName(for: long, token: "0123abcd")
        XCTAssertLessThanOrEqual(name.utf8.count, 255)
        XCTAssertTrue(DeletingFolders.isLeftoverName(name))
    }

    func testOnlyTheExactPatternIsALeftoverName() {
        XCTAssertTrue(DeletingFolders.isLeftoverName(".a.keel-deleting-0123abcd"))
        XCTAssertTrue(DeletingFolders.isLeftoverName("..a.keel-deleting-0123abcd"))
        XCTAssertTrue(DeletingFolders.isLeftoverName(".my.repo.keel-deleting-ffffffff"))
        XCTAssertFalse(DeletingFolders.isLeftoverName("a.keel-deleting-0123abcd"), "not hidden")
        XCTAssertFalse(DeletingFolders.isLeftoverName(".keel-deleting-0123abcd"), "no name before the marker")
        XCTAssertFalse(DeletingFolders.isLeftoverName(".a.keel-deleting-0123abc"), "7 digits")
        XCTAssertFalse(DeletingFolders.isLeftoverName(".a.keel-deleting-0123abcde"), "9 digits")
        XCTAssertFalse(DeletingFolders.isLeftoverName(".a.keel-deleting-0123ABCD"), "upper case")
        XCTAssertFalse(DeletingFolders.isLeftoverName(".a.keel-deleting-0123abcg"), "not hex")
        XCTAssertFalse(DeletingFolders.isLeftoverName(".a.keel-deleting-0123abcd.bak"))
        XCTAssertFalse(DeletingFolders.isLeftoverName(".a.keel-deleting-"))
        XCTAssertFalse(DeletingFolders.isLeftoverName(".git"))
        XCTAssertFalse(DeletingFolders.isLeftoverName(""))
        XCTAssertFalse(DeletingFolders.isLeftoverName("node_modules"))
    }

    // MARK: The guard

    func testTheGuardAcceptsOnlyAKeelFolderInItsParent() {
        let good = "/Users/me/code/.wt-a.keel-deleting-0123abcd"
        XCTAssertNil(DeletingFolders.refusal(forDeleting: good, expectedParent: "/Users/me/code", home: "/Users/me"))
    }

    func testTheGuardRefusesBadPaths() {
        let home = "/Users/me"
        let parent = "/Users/me/code"
        func refused(_ path: String, parent: String = parent) -> Bool {
            DeletingFolders.refusal(forDeleting: path, expectedParent: parent, home: home) != nil
        }
        XCTAssertTrue(refused("/"))
        XCTAssertTrue(refused(""))
        XCTAssertTrue(refused(home))
        XCTAssertTrue(refused(home + "/"))
        XCTAssertTrue(refused("code/.wt-a.keel-deleting-0123abcd"), "relative")
        XCTAssertTrue(refused("/Users/me/code/wt-a"), "an ordinary folder")
        XCTAssertTrue(refused("/Users/me/code/.wt-a"), "hidden but not Keel's")
        XCTAssertTrue(refused("/Users/me/code/.wt-a.keel-deleting-0123abc"), "short token")
        XCTAssertTrue(refused("/Users/me/code/.wt-a.keel-deleting-0123abcd/"), "trailing slash")
        XCTAssertTrue(refused("/Users/me/code/../.wt-a.keel-deleting-0123abcd"), "..")
        XCTAssertTrue(refused("/Users/me/code/./.wt-a.keel-deleting-0123abcd"), ".")
        XCTAssertTrue(refused("/Users/me/code//.wt-a.keel-deleting-0123abcd"), "double slash")
        XCTAssertTrue(refused("/Users/me/code/.wt-a.keel-deleting-0123abcd", parent: "/Users/me/other"),
                      "the parent is not the one it was renamed in")
        XCTAssertTrue(refused("/Users/me/code/.wt-a.keel-deleting-0123abcd", parent: ""))
        XCTAssertTrue(refused("/Users/me/code/sub/.wt-a.keel-deleting-0123abcd"), "deeper than its parent")
    }

    func testDeleteRefusesAndTouchesNothingWhenTheGuardSaysNo() throws {
        let keep = fx.root.appendingPathComponent("keepme").path
        try fx.write("x\n", to: keep + "/a.txt")
        XCTAssertFalse(DeletingFolders.delete(keep, expectedParent: fx.root.path, home: "/nonexistent-home"))
        XCTAssertTrue(fx.exists(keep + "/a.txt"), "an ordinary name is never deleted")

        let hidden = fx.root.appendingPathComponent(".keep.keel-deleting-0123abcd").path
        try fx.write("x\n", to: hidden + "/a.txt")
        XCTAssertFalse(DeletingFolders.delete(hidden, expectedParent: fx.root.path + "/elsewhere", home: "/nonexistent-home"))
        XCTAssertTrue(fx.exists(hidden + "/a.txt"), "a different parent is refused")

        XCTAssertFalse(DeletingFolders.delete(fx.root.path, expectedParent: (fx.root.path as NSString).deletingLastPathComponent,
                                              home: fx.root.path), "the home folder is refused")
        XCTAssertTrue(fx.exists(fx.root.path))
    }

    func testDeleteRefusesALinkAndKeepsItsTarget() throws {
        let real = fx.root.appendingPathComponent("real").path
        try fx.write("x\n", to: real + "/a.txt")
        let link = fx.root.appendingPathComponent(".real.keel-deleting-0123abcd").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: real)

        XCTAssertFalse(DeletingFolders.delete(link, expectedParent: fx.root.path, home: "/nonexistent-home"))
        XCTAssertTrue(fx.exists(real + "/a.txt"))
    }

    func testDeleteRemovesAFolderTreeAndAMissingFolderCountsAsDone() throws {
        let hidden = fx.root.appendingPathComponent(".wt.keel-deleting-0123abcd").path
        try fx.write("x\n", to: hidden + "/deep/er/a.txt")
        try fx.write("y\n", to: hidden + "/.env")

        XCTAssertTrue(DeletingFolders.delete(hidden, expectedParent: fx.root.path, home: "/nonexistent-home"))
        XCTAssertFalse(fx.exists(hidden))
        XCTAssertTrue(DeletingFolders.delete(hidden, expectedParent: fx.root.path, home: "/nonexistent-home"),
                      "already gone is fine")
    }

    // MARK: Leftovers

    private func makeLeftoverLookalikes() throws {
        for name in [".a.keel-deleting-0123abcd",       // Keel's: swept
                     ".b.keel-deleting-ffffffff",       // Keel's: swept
                     ".c.keel-deleting-0123abcg",       // not hex
                     "d.keel-deleting-0123abcd",        // not hidden
                     ".keel-deleting-0123abcd",         // no name
                     ".e.keel-deleting-0123abc",        // short
                     "ordinary"] {
            try fx.write("x\n", to: fx.root.appendingPathComponent(name).path + "/a.txt")
        }
        // A file with the exact pattern is not a folder: left alone.
        try fx.write("x\n", to: fx.root.appendingPathComponent(".f.keel-deleting-0123abcd").path)
    }

    func testLeftoversListsOnlyExactPatternFolders() throws {
        try makeLeftoverLookalikes()

        let found = DeletingFolders.leftovers(in: fx.root.path)

        XCTAssertEqual(found.map { ($0.path as NSString).lastPathComponent }.sorted(),
                       [".a.keel-deleting-0123abcd", ".b.keel-deleting-ffffffff"])
        XCTAssertTrue(found.allSatisfy { $0.parent == fx.root.path })
    }

    func testDiscoveryNeverListsLeftoversAsReposAndReportsThem() throws {
        let repo = try fx.makeRepo()
        // A half-deleted worktree still has a .git; it must not be taken for a repo.
        let hidden = fx.root.appendingPathComponent(".wt.keel-deleting-0123abcd").path
        try FileManager.default.createDirectory(atPath: hidden + "/.git", withIntermediateDirectories: true)
        // A look-alike with a real repo inside is not Keel's and is not searched either (hidden).
        let lookalike = fx.root.appendingPathComponent(".wt.keel-deleting-0123abcz").path
        try FileManager.default.createDirectory(atPath: lookalike + "/.git", withIntermediateDirectories: true)

        let result = RepoDiscovery.discover(roots: [fx.root.path])

        XCTAssertEqual(result.repos, [repo])
        XCTAssertEqual(result.leftovers.map { $0.path }, [hidden])
        XCTAssertEqual(RepoDiscovery.findRepos(roots: [fx.root.path]), [repo])
    }

    func testBackgroundDeleteRemovesExactPatternFoldersOnly() throws {
        try makeLeftoverLookalikes()
        let done = expectation(description: "deleted")

        DeletingFolders.deleteInBackground(DeletingFolders.leftovers(in: fx.root.path), home: "/nonexistent-home") {
            done.fulfill()
        }
        wait(for: [done], timeout: 20)

        XCTAssertFalse(fx.exists(fx.root.appendingPathComponent(".a.keel-deleting-0123abcd").path))
        XCTAssertFalse(fx.exists(fx.root.appendingPathComponent(".b.keel-deleting-ffffffff").path))
        for kept in [".c.keel-deleting-0123abcg", "d.keel-deleting-0123abcd", ".keel-deleting-0123abcd",
                     ".e.keel-deleting-0123abc", "ordinary"] {
            XCTAssertTrue(fx.exists(fx.root.appendingPathComponent(kept).path + "/a.txt"), "\(kept) must stay")
        }
        XCTAssertTrue(fx.exists(fx.root.appendingPathComponent(".f.keel-deleting-0123abcd").path), "a file is left alone")
    }

    func testAScanSweepsLeftoversNextToItsWorktreesAndNeverListsThem() throws {
        let repo = try fx.makeRepo()
        let live = fx.addWorktree(repo, name: "wt-live")
        let leftover = fx.root.appendingPathComponent(".wt-gone.keel-deleting-0123abcd").path
        try fx.write("x\n", to: leftover + "/a.txt")

        let report = WorktreeService().scan(roots: [fx.root.path], staleDays: 7, now: Date())

        XCTAssertEqual(report.worktrees.map { $0.path }, [live])
        // The sweep runs on its own queue: poll for it (up to 20 s on a busy runner).
        var gone = false
        for _ in 0..<200 where !gone {
            gone = !fx.exists(leftover)
            if !gone { Thread.sleep(forTimeInterval: 0.1) }
        }
        XCTAssertTrue(gone, "the interrupted delete is finished by the next scan")
        XCTAssertTrue(fx.exists(live + "/a.txt"), "a real worktree is never swept")
    }
}

// MARK: - The setting

final class WorktreeRemovalSettingTests: XCTestCase {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testNewInstallsAndOlderConfigsWithoutTheKeyMoveToTheTrash() throws {
        XCTAssertEqual(try decode("{}").worktreeRemoval, .trash)
        XCTAssertEqual(try decode("{\"staleDays\": 9}").worktreeRemoval, .trash)
        XCTAssertEqual(Config().worktreeRemoval, .trash)
        XCTAssertFalse(Config().worktreeRemovalChosen)
    }

    func testAnOldSavedDeleteWithoutTheChosenMarkMeansTheTrash() throws {
        // Every file written before the mark held "delete" (the old default was saved with the rest), so it is
        // not a choice the person made.
        let old = try decode("{\"worktreeRemoval\": \"delete\"}")
        XCTAssertEqual(old.worktreeRemoval, .trash)
        XCTAssertFalse(old.worktreeRemovalChosen)
        XCTAssertEqual(try decode("{\"worktreeRemoval\": \"delete\", \"worktreeRemovalChosen\": false}").worktreeRemoval, .trash)
    }

    func testDeletingMergedBranchesIsOffUnlessTicked() throws {
        XCTAssertFalse(Config().deleteMergedBranches)
        XCTAssertFalse(try decode("{}").deleteMergedBranches)
        XCTAssertFalse(try decode("{\"deleteMergedBranches\": \"yes\"}").deleteMergedBranches)
        XCTAssertTrue(try decode("{\"deleteMergedBranches\": true}").deleteMergedBranches)
        let saved = try JSONEncoder().encode(Config(deleteMergedBranches: true))
        XCTAssertTrue(try JSONDecoder().decode(Config.self, from: saved).deleteMergedBranches)
    }

    func testAChosenModeIsKept() throws {
        XCTAssertEqual(try decode("{\"worktreeRemoval\": \"delete\", \"worktreeRemovalChosen\": true}").worktreeRemoval, .deleteNow)
        XCTAssertEqual(try decode("{\"worktreeRemoval\": \"trash\", \"worktreeRemovalChosen\": true}").worktreeRemoval, .trash)
        XCTAssertEqual(try decode("{\"worktreeRemoval\": \"trash\"}").worktreeRemoval, .trash)
    }

    func testBadValuesMeanTheTrash() throws {
        XCTAssertEqual(try decode("{\"worktreeRemoval\": \"rm -rf /\", \"worktreeRemovalChosen\": true}").worktreeRemoval, .trash)
        XCTAssertEqual(try decode("{\"worktreeRemoval\": 3, \"worktreeRemovalChosen\": true}").worktreeRemoval, .trash)
        XCTAssertEqual(try decode("{\"worktreeRemoval\": \"delete\", \"worktreeRemovalChosen\": \"yes\"}").worktreeRemoval, .trash)
    }

    func testTheChoiceSurvivesSavingAndLoading() throws {
        let deleting = try JSONEncoder().encode(Config(worktreeRemoval: .deleteNow))
        let loaded = try JSONDecoder().decode(Config.self, from: deleting)
        XCTAssertEqual(loaded.worktreeRemoval, .deleteNow)
        XCTAssertTrue(loaded.worktreeRemovalChosen)
        let trash = try JSONEncoder().encode(Config(worktreeRemoval: .trash, worktreeRemovalChosen: true))
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: trash).worktreeRemoval, .trash)
    }
}

// MARK: - The folder must confirm it is a worktree of this repo

/// `git worktree list` trusts `.git/worktrees/<name>/gitdir` without checking that the folder points back.
/// A stale or crafted record that names another repo (or a subfolder of the main checkout) must never make
/// Keel stash, trash or delete that folder.
final class WorktreeIdentityTests: XCTestCase {
    private var fx: GitFixture!
    private let actions = WorktreeActions()
    private let remover = ProtectedWorktreeRemover()

    override func setUpWithError() throws {
        fx = try GitFixture()
    }

    override func tearDown() {
        fx?.cleanUp()
    }

    /// Points the record of worktree `name` of `repo` at `target` (what a crafted or stale gitdir does).
    private func pointRecord(of repo: String, name: String, at target: String) throws {
        try fx.write(target + "/.git\n", to: repo + "/.git/worktrees/" + name + "/gitdir")
    }

    // MARK: Pure

    func testTheAnswerOfALinkedWorktreeOfThisRepoIsAccepted() {
        let answer = "/w/wt\n/r/.git/worktrees/wt\n/r/.git\n"
        XCTAssertTrue(WorktreeIdentity.isLinkedWorktree(path: "/w/wt", folderAnswer: answer, repoCommonDir: "/r/.git",
                                                        resolve: { $0 }))
    }

    func testEveryOtherAnswerIsRefused() {
        let ok: (String, String, String) -> Bool = { path, answer, common in
            WorktreeIdentity.isLinkedWorktree(path: path, folderAnswer: answer, repoCommonDir: common, resolve: { $0 })
        }
        XCTAssertFalse(ok("/r", "/r\n/r/.git\n/r/.git\n", "/r/.git"), "the main checkout")
        XCTAssertFalse(ok("/r/sub", "/r\n/r/.git\n/r/.git\n", "/r/.git"), "a subfolder of the main checkout")
        XCTAssertFalse(ok("/other", "/other\n/other/.git\n/other/.git\n", "/r/.git"), "another repo")
        XCTAssertFalse(ok("/x/wt", "/x/wt\n/x/.git/worktrees/wt\n/x/.git\n", "/r/.git"), "a worktree of another repo")
        XCTAssertFalse(ok("/w/wt/deep", "/w/wt\n/r/.git/worktrees/wt\n/r/.git\n", "/r/.git"), "a folder inside a worktree")
        XCTAssertFalse(ok("/w/wt", "/w/wt\n/r/.git/worktrees/a/b\n/r/.git\n", "/r/.git"), "not one level under worktrees/")
        XCTAssertFalse(ok("/w/wt", "--path-format=absolute\n/w/wt\n/r/.git/worktrees/wt\n/r/.git\n", "/r/.git"),
                       "an old git that echoes the unknown option")
        XCTAssertFalse(ok("/w/wt", "", "/r/.git"), "no answer")
        XCTAssertFalse(ok("/w/wt", "w/wt\nr/.git/worktrees/wt\nr/.git\n", "/r/.git"), "relative paths")
    }

    // MARK: Real git

    func testARealLinkedWorktreeIsConfirmed() throws {
        let repo = try fx.makeRepo()
        let path = fx.addWorktree(repo, name: "wt-real")
        XCTAssertTrue(WorktreeIdentity.verify(fx.scanned(path, repo: repo, branch: "wt-real")))
        XCTAssertFalse(WorktreeIdentity.verify(fx.scanned(repo, repo: repo, branch: "main")), "the main checkout")
    }

    func testARecordPointingAtAnotherRepoNeverDeletesIt() throws {
        let repo = try fx.makeRepo()
        _ = fx.addWorktree(repo, name: "wt-record")
        let victim = try fx.makeRepo(named: "victim")
        try fx.write("secret\n", to: victim + "/.env")             // a file git ignores: lost for good by rm -rf
        try fx.write(".env\n", to: victim + "/.git/info/exclude")    // so the other repo looks clean
        try pointRecord(of: repo, name: "wt-record", at: victim)
        XCTAssertTrue(fx.listedPaths(repo).contains(victim), "git lists the other repo as a worktree")
        let wt = fx.scanned(victim, repo: repo, branch: nil)

        let outcome = actions.removeWorktrees([wt], mode: .deleteNow)

        XCTAssertEqual(outcome.trashed, 0)
        XCTAssertEqual(outcome.skipped, ["victim: " + WorktreeIdentity.notConfirmedReason])
        XCTAssertTrue(fx.exists(victim + "/a.txt"))
        XCTAssertTrue(fx.exists(victim + "/.env"))
    }

    func testTheProtectedRemoverNeverStashesOrTrashesAnotherRepo() throws {
        let repo = try fx.makeRepo()
        _ = fx.addWorktree(repo, name: "wt-record")
        let victim = try fx.makeRepo(named: "victim")
        try fx.write("work in progress\n", to: victim + "/a.txt")
        try pointRecord(of: repo, name: "wt-record", at: victim)
        let wt = fx.scanned(victim, repo: repo, branch: "wt-record", stale: false, dirty: true,
                            protection: "1 uncommitted file")
        let item = try XCTUnwrap(ProtectedRemovalPlan.plan(for: [wt], now: Date()).first)

        let outcome = remover.remove([item])

        XCTAssertEqual(outcome.removed, 0)
        XCTAssertEqual(outcome.stashed, 0)
        XCTAssertEqual(outcome.skipped, ["victim: " + WorktreeIdentity.notConfirmedReason])
        XCTAssertEqual(try String(contentsOfFile: victim + "/a.txt", encoding: .utf8), "work in progress\n")
        XCTAssertEqual(fx.stashList(victim).count, 0)
    }
}
