// WorktreeRecords.swift
// Layer: KeelCore / Workspace / services.
// Removes git's record of ONE worktree whose folder is already gone. Keel never runs the repo-wide
// `git worktree prune`: it would also drop the records of worktrees the user never confirmed (a
// worktree on a drive that is not plugged in looks exactly like a deleted folder to git).
// Blocking: run on a background queue.
import Foundation

/// What "Prune N records" really did.
public struct PruneOutcome: Equatable {
    /// How many records were removed.
    public var removed: Int
    /// One human-readable reason per record that was left alone.
    public var skipped: [String]
    /// Branches created to keep the commits of detached worktrees whose record was removed.
    public var rescueBranches: [String]
    /// Paths of the records that were removed (so the screen can drop exactly those rows).
    public var removedPaths: [String]

    public init(removed: Int, skipped: [String], rescueBranches: [String] = [], removedPaths: [String] = []) {
        self.removed = removed
        self.skipped = skipped
        self.rescueBranches = rescueBranches
        self.removedPaths = removedPaths
    }
}

public enum WorktreeRecords {
    /// The reason shown for a worktree whose folder is on a drive that is not connected.
    public static let driveNotConnectedText = "drive not connected"

    /// True when something is at `path`, including a symlink that points nowhere. A folder that
    /// exists is never touched: `git worktree remove` would delete an existing clean folder.
    public static func folderExists(_ path: String) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: path) { return true }
        return (try? fm.destinationOfSymbolicLink(atPath: path)) != nil
    }

    /// True when `path` is under /Volumes/<name> and that volume is not mounted: the worktree is
    /// not deleted, its drive is just unplugged.
    public static func driveNotConnected(_ path: String,
                                         volumeExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Bool {
        let parts = path.split(separator: "/").map { String($0) }
        guard parts.count >= 2, parts[0] == "Volumes" else { return false }
        return !volumeExists("/Volumes/" + parts[1])
    }

    /// Removes the record of this one worktree (`git worktree remove <path>`, never `--force`).
    /// Returns false, and changes nothing, when the folder still exists or git refuses (a locked
    /// record, an old git that cannot remove a missing folder's record).
    public static func remove(_ wt: Worktree) -> Bool {
        guard !folderExists(wt.path) else { return false }
        return Shell.git(wt.repoPath, ["worktree", "remove", wt.path]).ok
    }

    /// True when the worktree's last commit is already part of the repo's default branch (so a
    /// detached worktree has nothing to lose). False when unknown.
    public static func isInDefaultBranch(_ wt: Worktree) -> Bool {
        guard let ref = wt.defaultBranch, !wt.head.isEmpty else { return false }
        return Shell.git(wt.repoPath, ["merge-base", "--is-ancestor", wt.head, ref]).exitCode == 0
    }

    /// `git branch <name> <commit>` in the main repo. If the name is taken, tries "<name>-2" once.
    /// Returns the name that was created, or nil when git refused both.
    public static func createRescueBranch(repo: String, name: String, commit: String) -> String? {
        guard !commit.isEmpty else { return nil }
        for attempt in 1...2 {
            let candidate = ProtectedRemovalPlan.rescueBranchName(name, attempt: attempt)
            if Shell.git(repo, ["branch", candidate, commit]).ok { return candidate }
        }
        return nil
    }

    /// Removes exactly the given records, one by one. Each one is skipped, with a reason, when its
    /// drive is not connected, it is locked, or its folder exists again. A detached worktree whose
    /// last commit is not in the default branch first gets a `keel-rescue/...` branch.
    public static func prune(_ records: [Worktree], now: Date) -> PruneOutcome {
        var removed = 0
        var skipped: [String] = []
        var rescueBranches: [String] = []
        var removedPaths: [String] = []
        for wt in records {
            let label = "\(wt.repoName) / \(wt.folderName)"
            if !wt.isPrunable {
                skipped.append("\(label): its folder still exists")
                continue
            }
            if driveNotConnected(wt.path) {
                skipped.append("\(label): \(driveNotConnectedText)")
                continue
            }
            if wt.isLocked {
                skipped.append("\(label): locked")
                continue
            }
            if folderExists(wt.path) {
                skipped.append("\(label): its folder is back")
                continue
            }
            var madeBranch: String?
            if wt.branch == nil && !isInDefaultBranch(wt) {
                let planned = ProtectedRemovalPlan.rescueBranchName(for: wt, now: now)
                guard let created = createRescueBranch(repo: wt.repoPath, name: planned, commit: wt.head) else {
                    skipped.append("\(label): could not save its commits to a branch")
                    continue
                }
                madeBranch = created
            }
            if remove(wt) {
                removed += 1
                removedPaths.append(wt.path)
                if let branch = madeBranch { rescueBranches.append(branch) }
            } else {
                let note = madeBranch.map { "; its commits are on branch \($0)" } ?? ""
                skipped.append("\(label): git kept the record\(note)")
            }
        }
        return PruneOutcome(removed: removed, skipped: skipped, rescueBranches: rescueBranches, removedPaths: removedPaths)
    }
}
