// ProtectedRemovalPlan.swift
// Layer: KeelCore / Workspace / rules (pure).
// Protected worktrees (uncommitted changes, unpushed commits, locked) can be removed only if the
// user explicitly ticks them, and only after Keel made the work recoverable:
//   - uncommitted / untracked files: `git stash push --include-untracked` (stash lives in the repo)
//   - unpushed commits: the BRANCH IS NEVER DELETED, so the commits stay in the repo
//   - detached HEAD (no branch at all): a new branch `keel-rescue/<folder>-<date>` is created at the
//     last commit first. Without it nothing would point at the commits once git forgets the
//     worktree (`git worktree prune` deletes its HEAD), and git would eventually collect them.
//   - locked: `git worktree unlock` first
// A worktree with a running process inside is never removable, and neither is one that defines its
// own git filters or has checked-out submodules (Keel does not run git status / stash there, and
// `git stash` would not save work inside a submodule).
// This file decides which worktrees are removable, which steps apply and what the texts say.
import Foundation

public enum RescueStep: Equatable {
    case unlock
    /// Create a branch with this name at the worktree's last commit (detached HEAD only).
    case keepHead(branch: String)
    case stash(message: String)
}

public struct ProtectedRemovalItem: Equatable {
    public var worktree: Worktree
    /// In order: keep HEAD (detached only), unlock, then stash. (The remover runs them in that order.)
    public var steps: [RescueStep]
    /// What is at stake, e.g. ["3 uncommitted files", "1 commit not pushed", "locked"].
    public var risks: [String]

    public var hasStash: Bool { steps.contains { if case .stash = $0 { return true } else { return false } } }

    /// The rescue branch this item will get, when it has one.
    public var rescueBranch: String? {
        for case .keepHead(let name) in steps { return name }
        return nil
    }
}

public enum ProtectedRemovalPlan {
    /// nil when the worktree can be selected; otherwise the reason it cannot ("In use by node").
    public static func blockedReason(_ wt: Worktree) -> String? {
        if wt.protectionReason == nil && !wt.inUse { return "Not protected" }
        if wt.isPrunable { return "Folder already deleted" }
        if wt.inUse { return "In use by \(wt.inUseBy ?? "a running process")" }
        if wt.path == wt.repoPath { return "Main checkout of the repo" }
        // Keel did not run git status here, so it cannot tell what is at stake, and stashing would
        // run the repo's own filter programs.
        if wt.repoHasOwnFilters { return "Repo runs its own git filters; remove it yourself" }
        // `git stash` ignores submodules and Keel never runs git inside one, so uncommitted work in
        // a submodule would not be saved.
        if wt.hasSubmodules { return "Has submodules; remove it yourself" }
        return nil
    }

    /// Protected (not merely in-use) worktrees the user may tick.
    public static func isSelectable(_ wt: Worktree) -> Bool {
        wt.protectionReason != nil && blockedReason(wt) == nil
    }

    /// True when this worktree has no branch and its commits are not all in the default branch:
    /// it gets a rescue branch so the commits stay reachable.
    public static func needsRescueBranch(_ wt: Worktree) -> Bool {
        wt.branch == nil && !wt.isMerged
    }

    /// - steps: the planned steps; a rescue branch among them is named in the risk list.
    public static func risks(for wt: Worktree, steps: [RescueStep] = []) -> [String] {
        var list: [String] = []
        if wt.isDirty {
            list.append(wt.dirtyFileCount > 0
                ? (wt.dirtyFileCount == 1 ? "1 uncommitted file" : "\(wt.dirtyFileCount) uncommitted files")
                : "uncommitted changes")
        }
        if !wt.isMerged && wt.localOnlyCommits > 0 {
            list.append(wt.localOnlyCommits == 1 ? "1 commit not pushed" : "\(wt.localOnlyCommits) commits not pushed")
        }
        if wt.isLocked { list.append("locked") }
        // "could not inspect": we do not know, so treat it as the worst case and stash.
        if list.isEmpty, let reason = wt.protectionReason { list.append(reason) }
        for case .keepHead(let name) in steps { list.append("detached HEAD · saved as branch \(name)") }
        return list
    }

    public static func steps(for wt: Worktree, now: Date) -> [RescueStep] {
        var steps: [RescueStep] = []
        if needsRescueBranch(wt) { steps.append(.keepHead(branch: rescueBranchName(for: wt, now: now))) }
        if wt.isLocked { steps.append(.unlock) }
        // Stash whenever there is anything uncommitted, and also when git could not tell us.
        if wt.isDirty || StaleRules.isCouldNotInspect(wt.protectionReason) {
            steps.append(.stash(message: stashMessage(for: wt, now: now)))
        }
        return steps
    }

    /// "Keel rescue: feature-x 2026-10-20T09:30:00Z"
    public static func stashMessage(for wt: Worktree, now: Date) -> String {
        let label = wt.branch ?? wt.folderName
        return "Keel rescue: \(label) \(isoDate(now))"
    }

    /// "keel-rescue/feature-x-20261020-0930": the branch that keeps a detached worktree's commits.
    /// Only letters, digits and . _ - / are used, so it is always a valid git branch name. The time
    /// is UTC, so the name does not depend on the user's time zone.
    public static func rescueBranchName(for wt: Worktree, now: Date) -> String {
        let allowed: Set<Character> = [".", "_", "-"]
        let cleaned = wt.folderName.map { ch -> Character in
            (ch.isASCII && (ch.isLetter || ch.isNumber)) || allowed.contains(ch) ? ch : "-"
        }
        var folder = String(cleaned)
        while folder.contains("..") { folder = folder.replacingOccurrences(of: "..", with: ".") }
        while let first = folder.first, first == "." || first == "-" { folder.removeFirst() }
        if folder.isEmpty { folder = "worktree" }
        return "keel-rescue/\(folder)-\(compactDate(now))"
    }

    /// The same name with "-2", "-3" ... when git says the branch already exists.
    public static func rescueBranchName(_ base: String, attempt: Int) -> String {
        attempt <= 1 ? base : "\(base)-\(attempt)"
    }

    public static func plan(for worktrees: [Worktree], now: Date) -> [ProtectedRemovalItem] {
        worktrees.filter { isSelectable($0) }.map { wt -> ProtectedRemovalItem in
            let planned = steps(for: wt, now: now)
            return ProtectedRemovalItem(worktree: wt, steps: planned, risks: risks(for: wt, steps: planned))
        }
    }

    // MARK: - Texts

    /// "dunder / feature-x · 3 uncommitted files · 1 commit not pushed"
    public static func confirmLine(_ item: ProtectedRemovalItem) -> String {
        let wt = item.worktree
        return ([wt.repoName + " / " + wt.folderName] + item.risks).joined(separator: " · ")
    }

    public static let confirmMessage = "They have work that is saved nowhere else. Keel saves it first, then moves the folders to the Trash. Branches are never deleted."

    /// Extra explanation lines, only for the kinds of risk present.
    public static func explanations(for items: [ProtectedRemovalItem]) -> [String] {
        var lines: [String] = []
        let stashed = items.filter { $0.hasStash }
        if !stashed.isEmpty {
            let repos = Array(Set(stashed.map { $0.worktree.repoName })).sorted().joined(separator: ", ")
            lines.append("Changes are saved to the repo's stash list (git stash list in \(repos)). If saving fails, that worktree is skipped.")
        }
        if items.contains(where: { $0.worktree.localOnlyCommits > 0 && !$0.worktree.isMerged && $0.worktree.branch != nil }) {
            lines.append("Unpushed commits stay in the repo: the branch is kept (no git branch -d or -D).")
        }
        if items.contains(where: { $0.rescueBranch != nil }) {
            lines.append("Detached worktrees get a branch at their last commit, so the commits stay.")
        }
        if items.contains(where: { $0.worktree.isLocked }) {
            lines.append("Locked worktrees are unlocked first (git worktree unlock). If that fails, they are skipped.")
        }
        return lines
    }

    /// "Removed 3 worktrees with unsaved work. 2 had changes saved to git stash. Empty the Trash to free 4.1 GB."
    /// - rescueBranches: names of the branches created for detached worktrees.
    public static func resultText(removed: Int, stashed: Int, skipped: Int, freedText: String,
                                  rescueBranches: [String] = []) -> String {
        var text = "Removed \(removed) \(removed == 1 ? "worktree" : "worktrees") with unsaved work."
        if stashed > 0 {
            text += " \(stashed) had changes saved to git stash."
        }
        if rescueBranches.count == 1 {
            text += " Its commits are kept on branch \(rescueBranches[0])."
        } else if rescueBranches.count > 1 {
            text += " Commits of \(rescueBranches.count) worktrees that had no branch are kept on keel-rescue/ branches."
        }
        if skipped > 0 {
            text += " \(skipped) skipped."
        }
        if removed > 0 { text += " Empty the Trash to free \(freedText)." }
        return text
    }

    /// The quiet line under "Remove N anyway" in the sticky bar: what that button does (always the Trash, whatever
    /// the main button's choice; unsaved work is saved first; no branch is deleted).
    public static let barSummary = "Saves unsaved work first \u{00B7} moves to the Trash \u{00B7} branches stay"

    /// "Remove 2 anyway · 3.1 GB": names the action, the count and the amount.
    public static func buttonLabel(count: Int, sizeText: String) -> String {
        "Remove \(count) anyway \u{00B7} \(sizeText)"
    }

    /// "20261020-0930" in UTC.
    private static func compactDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmm"
        return f.string(from: date)
    }

    private static func isoDate(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }
}
