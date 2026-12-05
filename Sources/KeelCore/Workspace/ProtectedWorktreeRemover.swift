// ProtectedWorktreeRemover.swift
// Layer: KeelCore / Workspace / services.
// Removes worktrees that were "protected" (uncommitted work, unpushed commits, locked) after the
// user explicitly ticked them and confirmed. The rescue steps decided by ProtectedRemovalPlan run
// first; anything that fails SKIPS that worktree. These folders may hold files git ignores (a `.env`), so
// they are never deleted permanently: the folder goes to the Trash, and the branch is NEVER deleted (so unpushed commits stay in the repo). A
// detached worktree has no branch, so it gets a `keel-rescue/...` branch at its last commit first.
// Blocking: run on a background queue.
import Foundation

public struct ProtectedRemovalOutcome: Equatable {
    public var removed: Int
    public var stashed: Int
    public var skipped: [String]
    public var freedBytes: UInt64
    /// Branches created to keep the commits of detached worktrees that were removed.
    public var rescueBranches: [String]
    /// Paths of the worktrees that were moved to the Trash (so the screen can drop exactly those rows).
    public var removedPaths: [String]
    /// Of `removedPaths`: those whose git record could not be removed (git refused). The folder is in the Trash,
    /// so the scan would list them as "deleted copies still listed by git" (as `TrashOutcome.keptRecordPaths`).
    public var keptRecordPaths: [String]

    public init(removed: Int, stashed: Int, skipped: [String], freedBytes: UInt64, rescueBranches: [String] = [],
                removedPaths: [String] = [], keptRecordPaths: [String] = []) {
        self.removed = removed
        self.stashed = stashed
        self.skipped = skipped
        self.freedBytes = freedBytes
        self.rescueBranches = rescueBranches
        self.removedPaths = removedPaths
        self.keptRecordPaths = keptRecordPaths
    }
}

public final class ProtectedWorktreeRemover {
    public init() {}

    /// `knownPaths`: every worktree and repo path from the scan (see `WorktreeNesting`).
    public func remove(_ items: [ProtectedRemovalItem], knownPaths: [String] = []) -> ProtectedRemovalOutcome {
        var removed: [Worktree] = []
        var stashed = 0
        var skipped: [String] = []
        var rescueBranches: [String] = []
        let owners = ProcessScanner.userCwdOwners()

        for item in items {
            let wt = item.worktree
            let label = wt.folderName
            // Defensive: the UI only offers selectable worktrees, but never act on anything else.
            guard ProtectedRemovalPlan.isSelectable(wt) else { skipped.append("\(label): not removable"); continue }

            // Re-check right before acting: nothing running inside, same commit as at scan time.
            if let owner = owners.first(where: { $0.path == wt.path || $0.path.hasPrefix(wt.path + "/") }) {
                skipped.append("\(label): in use by \(owner.name)")
                continue
            }
            // The folder must itself say it is a linked worktree of this repo: a stale or crafted gitdir
            // record must never make Keel stash and trash some other repo (see WorktreeIdentity).
            if !WorktreeIdentity.verify(wt) {
                skipped.append("\(label): \(WorktreeIdentity.notConfirmedReason)")
                continue
            }
            let head = Shell.git(wt.path, ["rev-parse", "HEAD"])
            if !head.ok || head.trimmed != wt.head {
                skipped.append("\(label): changed since the scan")
                continue
            }
            // What git lists now. A lock the card did not list (added since the scan) means "leave it": skip.
            guard let live = WorktreeNesting.liveList(repo: wt.repoPath) else {
                skipped.append("\(label): \(WorktreeNesting.listFailedReason)")
                continue
            }
            if live.lockedPaths.contains(wt.path) && !item.steps.contains(.unlock) {
                skipped.append("\(label): \(WorktreeNesting.lockedSinceScanReason)")
                continue
            }
            // Nothing else may live inside: the Trash would take it along.
            if WorktreeNesting.containsOther(wt.path, known: knownPaths + live.paths) {
                skipped.append("\(label): another worktree or repo is inside it")
                continue
            }

            // Step 0 (detached HEAD only): give the last commit a branch BEFORE anything else changes.
            // Without a ref, removing git's record would delete the worktree's HEAD and the commits
            // would be unreachable. If this fails, nothing has changed yet: skip.
            var madeRescueBranch: String?
            if let planned = item.rescueBranch {
                guard let created = WorktreeRecords.createRescueBranch(repo: wt.repoPath, name: planned, commit: wt.head) else {
                    skipped.append("\(label): could not save its commits to a branch")
                    continue
                }
                madeRescueBranch = created
            }
            // If this worktree is skipped later, its commits are still safe on that branch: say so.
            let branchNote = madeRescueBranch.map { "; its commits are also on branch \($0)" } ?? ""

            // Step 1: unlock. If it fails, skip (nothing changed yet).
            var didUnlock = false
            if item.steps.contains(.unlock) {
                guard Shell.git(wt.repoPath, ["worktree", "unlock", wt.path]).ok else {
                    skipped.append("\(label): could not unlock\(branchNote)")
                    continue
                }
                didUnlock = true
            }

            // Step 2: save uncommitted work (`git stash` ignores submodules, so status ignores them too;
            // a worktree with submodules is never selectable). Done whenever the tree is dirty NOW (it may have
            // changed since the scan), using the planned message when there is one.
            let status = Shell.git(wt.path, GitFilterRules.statusArguments, timeout: 120)
            var didStash = false
            if !status.ok {
                relock(wt, if: didUnlock)
                skipped.append("\(label): could not read git status\(branchNote)")
                continue
            }
            if !status.stdout.isEmpty {
                var message = ProtectedRemovalPlan.stashMessage(for: wt, now: Date())
                for case .stash(let planned) in item.steps { message = planned }
                // A big tree can take minutes to stash; a kill halfway would leave an index.lock behind.
                let stash = Shell.git(wt.path, ["stash", "push", "--include-untracked", "-m", message], timeout: 300)
                let after = Shell.git(wt.path, GitFilterRules.statusArguments, timeout: 120)
                guard stash.ok, after.ok, after.stdout.isEmpty else {
                    relock(wt, if: didUnlock)
                    skipped.append("\(label): could not save changes to git stash\(branchNote)")
                    continue
                }
                didStash = true
            }

            // Step 3: Trash the folder (recoverable). The branch stays.
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: wt.path), resultingItemURL: nil)
                removed.append(wt)
                if didStash { stashed += 1 }
                if let branch = madeRescueBranch { rescueBranches.append(branch) }
            } catch {
                // The folder stays; put the lock back (any stashed changes stay in `git stash list`).
                relock(wt, if: didUnlock)
                let note = didStash ? " (its changes are in git stash list)" : ""
                skipped.append("\(label): \(error.localizedDescription)\(note)\(branchNote)")
            }
        }

        // Remove the record of each folder that was moved, and nothing else (no repo-wide prune). If git
        // refuses, the record stays and the caller lists it as a deleted copy.
        var keptRecords: [String] = []
        for wt in removed {
            if !WorktreeRecords.remove(wt) { keptRecords.append(wt.path) }
        }
        let freed = removed.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        return ProtectedRemovalOutcome(removed: removed.count, stashed: stashed, skipped: skipped,
                                       freedBytes: freed, rescueBranches: rescueBranches,
                                       removedPaths: removed.map { $0.path }, keptRecordPaths: keptRecords)
    }

    /// Puts the lock back when we unlocked a worktree but then decided to skip it.
    private func relock(_ wt: Worktree, if didUnlock: Bool) {
        if didUnlock { _ = Shell.git(wt.repoPath, ["worktree", "lock", wt.path]) }
    }
}
