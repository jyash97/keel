// StaleRules.swift
// Layer: KeelCore / Workspace / rules (pure).
// Decides which worktrees are protected (never offered for deletion) and which are stale.
import Foundation

public enum StaleRules {
    /// The protection text when git could not tell us whether the worktree is clean. Variants add
    /// a detail in brackets ("could not inspect (git timed out)"), so test with `isCouldNotInspect`.
    public static let couldNotInspect = "could not inspect"

    public static func isCouldNotInspect(_ reason: String?) -> Bool {
        reason?.hasPrefix(couldNotInspect) == true
    }

    /// Returns a reason when the worktree must never be deleted, nil when it is safe to consider.
    /// Protected = uncommitted changes, locked, or commits that exist nowhere else.
    /// - dirtyFiles: number of lines in `git status --porcelain` (0 = unknown).
    public static func protectionReason(dirty: Bool, locked: Bool, merged: Bool, localOnlyCommits: Int,
                                        dirtyFiles: Int = 0) -> String? {
        if dirty {
            if dirtyFiles <= 0 { return "uncommitted changes" }
            return dirtyFiles == 1 ? "1 uncommitted file" : "\(dirtyFiles) uncommitted files"
        }
        if locked { return "locked" }
        if !merged && localOnlyCommits > 0 {
            return localOnlyCommits == 1 ? "1 commit not pushed" : "\(localOnlyCommits) commits not pushed"
        }
        return nil
    }

    /// Stale = not protected, not open anywhere, folder still exists, and either
    /// merged and idle for a day, or idle for `staleDays`.
    public static func isStale(merged: Bool, isProtected: Bool, inUse: Bool, prunable: Bool,
                               idleDays: Int, staleDays: Int) -> Bool {
        if isProtected || inUse || prunable { return false }
        if merged && idleDays >= 1 { return true }
        return idleDays >= staleDays
    }

    /// Plain text for a stale row: "Merged and untouched for 9 days" or "Untouched for 12 days".
    public static func staleReason(merged: Bool, idleDays: Int) -> String {
        let days = idleDays == 1 ? "1 day" : "\(idleDays) days"
        return merged ? "Merged and untouched for \(days)" : "Untouched for \(days)"
    }

    /// Idle time in whole days; unknown activity counts as 0 so nothing is flagged by mistake.
    public static func idleDays(lastActivity: Date?, now: Date) -> Int {
        guard let last = lastActivity else { return 0 }
        return max(0, Int(now.timeIntervalSince(last) / 86_400))
    }
}

extension StaleRules {
    /// Branch names Keel never deletes, whatever git says about them being merged.
    static let neverDeleteBranches: Set<String> = ["main", "master", "develop", "development", "trunk"]

    /// "main" for "refs/heads/main" and for "refs/remotes/origin/main"; other text is returned as is.
    public static func shortBranchName(_ ref: String) -> String {
        if ref.hasPrefix("refs/heads/") { return String(ref.dropFirst("refs/heads/".count)) }
        if ref.hasPrefix("refs/remotes/") {
            // refs/remotes/<remote>/<branch...>: drop "refs/remotes/<remote>/".
            let rest = ref.dropFirst("refs/remotes/".count)
            if let slash = rest.firstIndex(of: "/") { return String(rest[rest.index(after: slash)...]) }
            return String(rest)
        }
        return ref
    }

    /// The branch Keel may delete with `git branch -d` after moving a worktree to the Trash, or nil.
    /// Only merged branches; never the repo's default branch, and never main / master / develop /
    /// development / trunk. A linked worktree can sit on `main` while the main checkout is on
    /// something else, and its branch would otherwise be deleted as "merged".
    public static func branchToDelete(branch: String?, isMerged: Bool, defaultRef: String?) -> String? {
        guard isMerged, let branch = branch, !branch.isEmpty else { return nil }
        let name = shortBranchName(branch)
        if neverDeleteBranches.contains(name) { return nil }
        if let ref = defaultRef, shortBranchName(ref) == name { return nil }
        return name
    }

    /// Number of changed files in `git status --porcelain` output (one non-empty line each).
    public static func countPorcelainLines(_ output: String) -> Int {
        output.split(whereSeparator: { $0 == "\n" }).filter { !$0.isEmpty }.count
    }

    /// "edited 3 d ago", "edited today", or nil when the activity date is unknown.
    public static func activityText(lastActivity: Date?, now: Date) -> String? {
        guard lastActivity != nil else { return nil }
        let days = idleDays(lastActivity: lastActivity, now: now)
        return days == 0 ? "edited today" : "edited \(days) d ago"
    }
}
