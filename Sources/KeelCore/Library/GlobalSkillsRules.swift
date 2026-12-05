// GlobalSkillsRules.swift
// Layer: KeelCore / Library (pure rules). No files, no processes, no clock.
// The rules every Global skills link must pass (where a link may be made, what it may point at, which
// names are safe), the worktree rule (a link goes to the repo's main checkout, never to a linked
// worktree), and what a run did (`GlobalSkillOutcome`). The words the feature shows are in
// GlobalSkillsText.swift.
//
// The never-copied names of Add account (`AccountCopyPlan.isNeverCopied`) are reused on purpose: a
// skill folder called `auth.json` or `projects`, or a target whose part below its repo or account
// folder holds such a name, is never linked.
import Foundation

// MARK: - The result of a run

/// One link Keel made into a Claude account.
public struct SkillClaudeLink: Equatable {
    /// The account's label ("Work").
    public var account: String
    public var name: String

    public init(account: String, name: String) {
        self.account = account
        self.name = name
    }
}

/// What a run of a plan did. Built by `GlobalSkillsService.run`, worded by `GlobalSkillReport`.
public struct GlobalSkillOutcome: Equatable {
    /// Skill names that got a link in ~/.agents/skills.
    public var madeGlobal: [String]
    /// Links made into Claude accounts.
    public var claudeLinks: [SkillClaudeLink]
    /// Skill names whose global link was removed.
    public var removedGlobal: [String]
    /// How many links in Claude accounts were removed.
    public var removedClaude: Int
    /// Why something was left alone ("two different 'deploy' skills"), one entry per skipped thing.
    public var skipped: [String]
    /// "name: what went wrong" for a link that could not be made or removed.
    public var failed: [String]
    /// Links that were already in place, so nothing was needed.
    public var satisfied: Int
    /// Global links Keel removed whose target was already gone (a broken link). A name that is also in
    /// `madeGlobal` was repaired ("Find it"), not made.
    public var removedBroken: [String]

    public init(madeGlobal: [String] = [], claudeLinks: [SkillClaudeLink] = [], removedGlobal: [String] = [],
                removedClaude: Int = 0, skipped: [String] = [], failed: [String] = [], satisfied: Int = 0,
                removedBroken: [String] = []) {
        self.madeGlobal = madeGlobal
        self.claudeLinks = claudeLinks
        self.removedGlobal = removedGlobal
        self.removedClaude = removedClaude
        self.skipped = skipped
        self.failed = failed
        self.satisfied = satisfied
        self.removedBroken = removedBroken
    }

    /// True when a link was made or removed.
    public var changedAnything: Bool {
        !madeGlobal.isEmpty || !claudeLinks.isEmpty || !removedGlobal.isEmpty || removedClaude > 0
            || !removedBroken.isEmpty
    }
}

// MARK: - Link rules

public enum SkillLinkRules {

    /// Names Claude Code keeps for itself in a skills folder: `synced` (claude.ai sync folder),
    /// `anthropic-skills` (reserved namespace), and the sync's `manifest.json` file.
    public static let reservedNames: Set<String> = ["synced", "anthropic-skills", "manifest.json"]

    public static func normalize(_ path: String) -> String {
        ProfileDiscovery.normalize(path)
    }

    /// `~/.agents/skills`
    public static func globalDir(home: String) -> String {
        normalize(home) + "/.agents/skills"
    }

    /// `<claudeDir>/skills`
    public static func claudeSkillsDir(claudeDir: String) -> String {
        normalize(claudeDir) + "/skills"
    }

    public static func globalLinkPath(home: String, name: String) -> String {
        globalDir(home: home) + "/" + name
    }

    public static func claudeLinkPath(claudeDir: String, name: String) -> String {
        claudeSkillsDir(claudeDir: claudeDir) + "/" + name
    }

    // MARK: Names

    /// True for a folder name Keel will link: not empty, not hidden, one path part, no control
    /// characters, not a name Claude Code keeps for itself, and not one of the never-copied names.
    public static func isSafeName(_ name: String) -> Bool {
        if name.isEmpty || name.count > 200 { return false }
        if name.hasPrefix(".") || name.contains("/") { return false }
        if name.unicodeScalars.contains(where: { $0.value < 32 }) { return false }
        if reservedNames.contains(name.lowercased()) { return false }
        if name.lowercased().hasPrefix("anthropic-skills:") { return false }
        if AccountCopyPlan.isNeverCopied(name) { return false }
        return true
    }

    /// nil when the name is fine, else a short reason (it reads inside "Skipped 1 (...)").
    public static func nameProblem(_ name: String) -> String? {
        isSafeName(name) ? nil : "'\(name)' is not a name Keel links"
    }

    // MARK: Places

    /// A link may only be made (or removed) directly inside `~/.agents/skills` or inside the `skills`
    /// folder of one of the given Claude account folders, with a safe name.
    public static func isAllowedLinkPath(_ linkPath: String, home: String, claudeDirs: [String]) -> Bool {
        guard AccountCopyPlan.isPlainFolder(linkPath) else { return false }
        let parent = (linkPath as NSString).deletingLastPathComponent
        let name = (linkPath as NSString).lastPathComponent
        guard isSafeName(name) else { return false }
        if parent == globalDir(home: home) { return true }
        for dir in claudeDirs where AccountCopyPlan.isPlainFolder(normalize(dir)) {
            if parent == claudeSkillsDir(claudeDir: dir) { return true }
        }
        return false
    }

    /// A link of the ledger may be removed when it sits directly inside `~/.agents/skills` or inside a
    /// folder called `skills` (the Claude account may have been removed from Keel since), and is a plain
    /// absolute path. The caller has already checked that the ledger lists it and that it still points
    /// where the ledger says.
    public static func isRemovableLedgerPath(_ path: String, home: String) -> Bool {
        guard AccountCopyPlan.isPlainFolder(path) else { return false }
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        if name.isEmpty || name.hasPrefix(".") { return false }
        if parent == globalDir(home: home) { return true }
        return (parent as NSString).lastPathComponent == "skills" && AccountCopyPlan.isPlainFolder(parent)
    }

    /// The reason a link in `~/.agents/skills` may not point at `target`, or nil when it may.
    /// - roots: the repo and account folders Keel knows; the part of `target` below one of them must not
    ///   hold a never-copied name (`~/projects/dotfiles/...` is fine: only what is below the root counts).
    /// Refused: a path that is not plain and absolute, `/`, `~` or a folder above it, `~/.agents`
    /// itself, a loop (the link inside its target or the target inside the link), something already in
    /// `~/.agents/skills`, a link Keel made (or anything below one), a place inside a linked worktree,
    /// and a never-copied name.
    public static func targetProblem(target: String, linkPath: String, name: String, home: String,
                                     ledger: SkillLedger, worktrees: [SkillWorktreeRef],
                                     roots: [String]) -> String? {
        let place = "'\(name)'"
        guard AccountCopyPlan.isPlainFolder(target) else {
            return "\(place) points at a path that is not a plain absolute folder"
        }
        let homeDir = normalize(home)
        if target == "/" || target == homeDir || homeDir.hasPrefix(target + "/") {
            return "\(place) would link your home folder or a folder above it"
        }
        let globalFolder = globalDir(home: home)
        if target == globalFolder || target == (globalFolder as NSString).deletingLastPathComponent {
            return "\(place) would link ~/.agents itself"
        }
        if target == linkPath || AccountCopyPlan.isInside(target, folder: linkPath)
            || AccountCopyPlan.isInside(linkPath, folder: target) {
            return "\(place) would link a folder into itself"
        }
        if AccountCopyPlan.isInside(target, folder: globalFolder) {
            return "\(place) is already inside ~/.agents/skills"
        }
        for link in ledger.links where target == link.path || AccountCopyPlan.isInside(target, folder: link.path) {
            return "\(place) is a link Keel made"
        }
        if mainCheckout(of: target, worktrees: worktrees) != nil {
            return "\(place) is inside a linked worktree, which can be pruned"
        }
        if AccountCopyPlan.isNeverCopied((target as NSString).lastPathComponent) {
            return "\(place) is a never-copied name"
        }
        for root in roots.map({ normalize($0) }) where AccountCopyPlan.isInside(target, folder: root) {
            let relative = String(target.dropFirst(root.count + 1))
            if AccountCopyPlan.containsNeverCopied(path: relative) {
                return "\(place) is in a never-copied place"
            }
        }
        return nil
    }

    /// The reason a link in a Claude account may not be made, or nil. Its target is always the entry
    /// in `~/.agents/skills`, so only the name and the place are checked.
    public static func claudeLinkProblem(account: SkillAccountRef, name: String, home: String) -> String? {
        if let problem = nameProblem(name) { return problem }
        let path = claudeLinkPath(claudeDir: account.claudeDir, name: name)
        if !isAllowedLinkPath(path, home: home, claudeDirs: [account.claudeDir]) {
            return "'\(name)' cannot be linked into \(account.label): its folder is not a plain absolute path"
        }
        return nil
    }

    // MARK: Worktrees

    /// When `path` is inside a LINKED worktree, the same place in the repo's main checkout (and that
    /// repo); nil when it is not in a worktree. The longest matching worktree wins. A worktree that
    /// is the repo itself is ignored.
    public static func mainCheckout(of path: String, worktrees: [SkillWorktreeRef]) -> (path: String, repoPath: String)? {
        var best: (base: String, repo: String)? = nil
        for worktree in worktrees {
            let base = normalize(worktree.path)
            let repo = normalize(worktree.repoPath)
            if base.isEmpty || repo.isEmpty || base == repo { continue }
            guard path == base || AccountCopyPlan.isInside(path, folder: base) else { continue }
            if let current = best, current.base.count >= base.count { continue }
            best = (base: base, repo: repo)
        }
        guard let found = best else { return nil }
        return (path: found.repo + String(path.dropFirst(found.base.count)), repoPath: found.repo)
    }
}
