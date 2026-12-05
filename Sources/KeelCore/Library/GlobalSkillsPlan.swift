// GlobalSkillsPlan.swift
// Layer: KeelCore / Library (pure rules). No files, no processes, no clock: what is on the disk is
// asked through the `state` closure, like `AccountCopyPlan.make` asks `exists`.
// `GlobalSkillPlan.make` turns what the user asked for into the exact list of actions, and refuses
// everything unsafe by leaving it out with a reason:
//   - it never overwrites a real file, a real folder, or a link it did not make;
//   - it never creates a link outside `~/.agents/skills` or `<claudeDir>/skills` of an account it knows;
//   - it never points at `/`, `~` or a folder above it, at `~/.agents`, at a loop, at a link of its own,
//     at something already in `~/.agents/skills`, or at a place inside a linked worktree;
//   - it never uses a never-copied name (the same list Add account used);
//   - it removes only links that are in the ledger and still point where the ledger says;
//   - sync (`syncAccounts`) links only entries the user already approved and that have no critical finding;
//     "Link into Claude" is the user's own yes for any other entry.
// GlobalSkillsService.run does the file work, and checks each action again just before it acts.
import Foundation

/// One step of a plan.
public enum GlobalSkillAction: Equatable {
    /// Make `~/.agents/skills/<name>` a link to `target` (where the skill lives).
    case linkGlobal(name: String, target: String)
    /// Make `<claudeDir>/skills/<name>` of one account a link to `~/.agents/skills/<name>`.
    case linkIntoClaude(account: SkillAccountRef, name: String)
    /// Remove a link. Only links of the ledger.
    case removeLink(path: String)
    /// Nothing is done, and this is why ("two different 'deploy' skills").
    case skip(reason: String)
}

/// What the user asked for.
public enum GlobalSkillIntent: Equatable {
    /// Make these skills global and link them into every Claude account. A skill with a critical
    /// finding is made global only when its name is in `allowBlocked`.
    case makeGlobal(names: [String], allowBlocked: Set<String>)
    /// For a name with two versions: make this one global.
    case useSource(name: String, sourcePath: String, allowBlocked: Bool)
    /// Link every skill that is global now into every Claude account that lacks it.
    case syncAccounts
    /// Remove the global link of a skill, and each Claude link Keel made for it. The skill stays.
    case removeGlobal(name: String)
    /// Point a broken global link of Keel's at the same skill somewhere else ("Find it").
    case relink(name: String, target: String)
    /// "Link into Claude": link these global entries into every Keel account that lacks them. The user asked
    /// for it, so an entry Keel did not make is linked too; one with a critical finding only when
    /// `allowCritical` (the confirm said so).
    case linkIntoAccounts(names: [String], allowCritical: Bool)
    /// "Unlink from Claude": remove only the Claude links Keel made for a name whose global entry is not
    /// Keel's (the entry itself stays).
    case unlinkFromAccounts(name: String)
}

/// What the plan is made from.
public struct GlobalSkillPlanContext {
    public var home: String
    public var inventory: SkillInventory
    public var ledger: SkillLedger
    /// The Claude account folders Keel knows.
    public var accounts: [SkillAccountRef]
    public var worktrees: [SkillWorktreeRef]
    /// The Codex homes Keel knows (only used to tell where a never-copied name would be).
    public var codexHomes: [String]

    public init(home: String, inventory: SkillInventory, ledger: SkillLedger, accounts: [SkillAccountRef],
                worktrees: [SkillWorktreeRef] = [], codexHomes: [String] = []) {
        self.home = home
        self.inventory = inventory
        self.ledger = ledger
        self.accounts = accounts
        self.worktrees = worktrees
        self.codexHomes = codexHomes
    }
}

public struct GlobalSkillPlan: Equatable {
    public var actions: [GlobalSkillAction]
    /// Links that were already in place, so no action is needed.
    public var satisfied: Int

    public init(actions: [GlobalSkillAction] = [], satisfied: Int = 0) {
        self.actions = actions
        self.satisfied = satisfied
    }

    /// True when at least one action changes something (a link made or removed).
    public var hasChanges: Bool {
        actions.contains { action in
            if case .skip = action { return false }
            return true
        }
    }

    /// The reasons of the skipped steps, in order (one entry per skipped step).
    public var skipReasons: [String] {
        actions.compactMap { action -> String? in
            if case .skip(let reason) = action { return reason }
            return nil
        }
    }

    /// How many `linkGlobal` steps there are.
    public var globalLinkCount: Int {
        actions.filter { action in
            if case .linkGlobal = action { return true }
            return false
        }.count
    }

    /// The names that get a link in ~/.agents/skills, in plan order.
    public var globalNames: [String] {
        actions.compactMap { action -> String? in
            if case .linkGlobal(let name, _) = action { return name }
            return nil
        }
    }

    // MARK: - Finding a moved skill

    /// For a broken global link of Keel's ("Find it"): the place that holds the same skill now.
    /// 1. The same content: a source with the hash the ledger kept (kept current by the service, so an
    ///    edit made before the move does not hide it).
    /// 2. Else the same place in a repo of the same name: the old target ended in
    ///    `<repo>/.claude/skills/<name>` (or `.agents/skills`), so a project source whose repo folder has
    ///    that name and whose path ends the same way is the skill that moved (and was edited since).
    /// nil when there is none, or when the link is not one of Keel's.
    public static func replacement(for entry: GlobalSkillEntry, ledger: SkillLedger) -> SkillSource? {
        guard entry.status == GlobalSkillStatus.brokenLink,
              let recorded = ledger.globalLink(named: entry.name) else { return nil }
        if let hash = recorded.hash, !hash.isEmpty,
           let same = entry.sources.first(where: { (source: SkillSource) -> Bool in source.hash == hash }) {
            return same
        }
        let target = recorded.target
        var found: Range<String.Index>? = nil
        for marker in ["/.claude/skills/", "/.agents/skills/"] {
            guard let range = target.range(of: marker, options: String.CompareOptions.backwards) else { continue }
            if let current = found, current.lowerBound >= range.lowerBound { continue }
            found = range
        }
        guard let place = found else { return nil }
        let oldRepoName = LibraryPathRules.lastComponent(String(target[..<place.lowerBound]))
        let tail = String(target[place.lowerBound...])
        if oldRepoName.isEmpty || oldRepoName == "/" { return nil }
        return entry.sources.first { (source: SkillSource) -> Bool in
            source.kind == SkillSourceKind.project
                && LibraryPathRules.lastComponent(source.repoPath ?? "") == oldRepoName
                && source.path.hasSuffix(tail)
        }
    }

    // MARK: - Making the plan

    /// The actions for one request. Pure: the disk is asked through `state` (what a path holds,
    /// links not followed).
    /// `resolve` is the real path of a path with every link followed, or nil when there is none (also asked
    /// of the disk by the caller). It lets the plan see that a Claude folder already shows the skill.
    public static func make(intent: GlobalSkillIntent, context: GlobalSkillPlanContext,
                            state: @escaping (String) -> SkillPathState,
                            resolve: @escaping (String) -> String? = { _ in nil }) -> GlobalSkillPlan {
        var builder = PlanBuilder(context: context, state: state, resolve: resolve)
        switch intent {
        case .makeGlobal(let names, let allowBlocked):
            builder.makeGlobal(names: names, allowBlocked: allowBlocked)
        case .useSource(let name, let sourcePath, let allowBlocked):
            builder.useSource(name: name, sourcePath: sourcePath, allowBlocked: allowBlocked)
        case .syncAccounts:
            builder.syncAccounts()
        case .removeGlobal(let name):
            builder.removeGlobal(name: name)
        case .relink(let name, let target):
            builder.relink(name: name, target: target)
        case .linkIntoAccounts(let names, let allowCritical):
            builder.linkIntoAccounts(names: names, allowCritical: allowCritical)
        case .unlinkFromAccounts(let name):
            builder.unlinkFromAccounts(name: name)
        }
        return GlobalSkillPlan(actions: builder.actions, satisfied: builder.satisfied)
    }
}

// MARK: - The builder

private struct PlanBuilder {
    let context: GlobalSkillPlanContext
    let state: (String) -> SkillPathState
    let resolve: (String) -> String?
    var actions: [GlobalSkillAction] = []
    var satisfied = 0

    init(context: GlobalSkillPlanContext, state: @escaping (String) -> SkillPathState,
         resolve: @escaping (String) -> String?) {
        self.context = context
        self.state = state
        self.resolve = resolve
    }

    private var home: String { context.home }
    private var claudeDirs: [String] { context.accounts.map { $0.claudeDir } }

    /// The repo and account folders Keel knows: below them a never-copied name is refused.
    private var roots: [String] {
        var out: [String] = []
        for entry in context.inventory.entries {
            for source in entry.sources {
                if let repo = source.repoPath, !out.contains(repo) { out.append(repo) }
            }
        }
        out.append(contentsOf: claudeDirs)
        out.append(contentsOf: context.codexHomes)
        return out
    }

    private mutating func skip(_ reason: String) {
        actions.append(GlobalSkillAction.skip(reason: reason))
    }

    // MARK: Intents

    mutating func makeGlobal(names: [String], allowBlocked: Set<String>) {
        var seen = Set<String>()
        for name in names where seen.insert(name.lowercased()).inserted {
            guard let entry = context.inventory.entry(named: name) else {
                skip("'\(name)' was not found")
                continue
            }
            switch entry.status {
            case .global:
                satisfied += 1
                continue
            case .conflict:
                skip(GlobalSkillsText.conflictReason(name: name))
                continue
            case .brokenLink:
                skip("'\(name)' has a broken link in ~/.agents/skills; remove that link first")
                continue
            case .blocked:
                if !allowBlocked.contains(name) {
                    skip("'\(name)' has a critical finding")
                    continue
                }
            case .notGlobal:
                break
            }
            guard let source = entry.primary else {
                skip("'\(name)' has no folder to link")
                continue
            }
            if linkGlobal(name: name, source: source, replacing: false) {
                linkEveryAccount(name: name, expected: source.linkTarget)
            }
        }
    }

    mutating func useSource(name: String, sourcePath: String, allowBlocked: Bool) {
        guard let entry = context.inventory.entry(named: name) else {
            skip("'\(name)' was not found")
            return
        }
        switch entry.status {
        case .global, .brokenLink:
            skip("'\(name)' is already in ~/.agents/skills")
            return
        case .conflict, .notGlobal, .blocked:
            break
        }
        guard let source = entry.sources.first(where: { $0.path == sourcePath }) else {
            skip("that copy of '\(name)' was not found")
            return
        }
        if source.isBlocked && !allowBlocked {
            skip("'\(name)' has a critical finding")
            return
        }
        if linkGlobal(name: name, source: source, replacing: false) {
            linkEveryAccount(name: name, expected: source.linkTarget)
        }
    }

    /// Keep every account up to date (sync): links only entries the user already approved (see `isApprovedForSync`). An
    /// approved entry with a critical finding is skipped with a reason; an entry that is not approved is
    /// left out quietly (it shows "not linked into Claude yet", with a button, in the list).
    mutating func syncAccounts() {
        for entry in context.inventory.entries where entry.status == GlobalSkillStatus.global {
            guard let global = entry.global, !global.isBroken else { continue }
            guard context.ledger.isApprovedForSync(global) else { continue }
            if entry.hasCriticalFinding {
                skip("'\(entry.name)' has a critical finding, so it is not linked into more accounts")
                continue
            }
            linkEveryAccount(name: entry.name, expected: global.realPath)
        }
    }

    /// "Link into Claude": the named global entries into every account that lacks them.
    mutating func linkIntoAccounts(names: [String], allowCritical: Bool) {
        var seen = Set<String>()
        for name in names where seen.insert(name.lowercased()).inserted {
            guard let entry = context.inventory.entry(named: name), entry.status == GlobalSkillStatus.global,
                  let global = entry.global, !global.isBroken else {
                skip("'\(name)' is not in ~/.agents/skills")
                continue
            }
            if entry.hasCriticalFinding && !allowCritical {
                skip("'\(name)' has a critical finding")
                continue
            }
            linkEveryAccount(name: entry.name, expected: global.realPath)
        }
    }

    /// "Unlink from Claude": Keel's own Claude links for a name, each only while it still points where the
    /// ledger says. The global entry is not touched.
    mutating func unlinkFromAccounts(name: String) {
        let links = context.ledger.claudeLinks(named: name)
        if links.isEmpty {
            skip("'\(name)' has no links Keel made in Claude accounts")
            return
        }
        for link in links {
            if case .link(let target) = state(link.path), target == link.target {
                _ = removeLink(at: link.path, name: name)
            }
        }
    }

    mutating func removeGlobal(name: String) {
        guard let entry = context.inventory.entry(named: name), let global = entry.global else {
            skip("'\(name)' is not in ~/.agents/skills")
            return
        }
        // The Claude links point at the global entry; they go only when that entry goes.
        guard removeLink(at: global.path, name: name) else { return }
        for link in context.ledger.claudeLinks(named: name) {
            if case .link(let target) = state(link.path), target == link.target {
                _ = removeLink(at: link.path, name: name)
            }
        }
    }

    mutating func relink(name: String, target: String) {
        guard let entry = context.inventory.entry(named: name), let global = entry.global else {
            skip("'\(name)' is not in ~/.agents/skills")
            return
        }
        guard removeLink(at: global.path, name: name) else { return }
        let source = SkillSource(kind: SkillSourceKind.project, label: "", path: target, linkTarget: target, hash: "")
        _ = linkGlobal(name: name, source: source, replacing: true)
    }

    // MARK: Steps

    /// Adds `linkGlobal` when every rule passes. `replacing`: the old link is being removed in the same
    /// plan, so its place counts as free. True when the link is, or will be, there.
    private mutating func linkGlobal(name: String, source: SkillSource, replacing: Bool) -> Bool {
        if let problem = SkillLinkRules.nameProblem(name) {
            skip(problem)
            return false
        }
        let linkPath = SkillLinkRules.globalLinkPath(home: home, name: name)
        guard SkillLinkRules.isAllowedLinkPath(linkPath, home: home, claudeDirs: claudeDirs) else {
            skip("'\(name)' would be linked outside ~/.agents/skills")
            return false
        }
        if let problem = SkillLinkRules.targetProblem(target: source.linkTarget, linkPath: linkPath, name: name,
                                                      home: home, ledger: context.ledger,
                                                      worktrees: context.worktrees, roots: roots) {
            skip(problem)
            return false
        }
        if !replacing {
            switch state(linkPath) {
            case .missing:
                break
            case .file, .folder:
                skip("'\(name)' already exists in ~/.agents/skills and is not a link Keel made")
                return false
            case .link(let current):
                if current == source.linkTarget && context.ledger.link(at: linkPath) != nil {
                    satisfied += 1
                    return true
                }
                skip("'\(name)' is already a link in ~/.agents/skills")
                return false
            }
        }
        actions.append(GlobalSkillAction.linkGlobal(name: name, target: source.linkTarget))
        return true
    }

    /// `expected`: the real folder the global entry stands for. An account that already reaches that folder
    /// (the skill lives in it, or its link leads there) is satisfied, not skipped.
    private mutating func linkEveryAccount(name: String, expected: String?) {
        for account in context.accounts { linkClaude(account: account, name: name, expected: expected) }
    }

    private mutating func linkClaude(account: SkillAccountRef, name: String, expected: String?) {
        if let problem = SkillLinkRules.claudeLinkProblem(account: account, name: name, home: home) {
            skip(problem)
            return
        }
        let linkPath = SkillLinkRules.claudeLinkPath(claudeDir: account.claudeDir, name: name)
        let globalPath = SkillLinkRules.globalLinkPath(home: home, name: name)
        if let wanted = expected, let actual = resolve(linkPath), actual == (resolve(wanted) ?? wanted) {
            satisfied += 1
            return
        }
        switch state(linkPath) {
        case .missing:
            actions.append(GlobalSkillAction.linkIntoClaude(account: account, name: name))
        case .file, .folder:
            skip("'\(name)' is already a real folder in \(account.label), so it is left as it is")
        case .link(let current):
            if current == globalPath {
                satisfied += 1
            } else {
                skip("'\(name)' in \(account.label) is a link of your own, so it is left as it is")
            }
        }
    }

    /// Adds `removeLink` for a link of the ledger that still points where the ledger says. A link that
    /// is gone needs nothing. True when the link is removed in this plan or is already gone.
    private mutating func removeLink(at path: String, name: String) -> Bool {
        guard let recorded = context.ledger.link(at: path) else {
            skip("'\(name)' is in ~/.agents/skills but Keel did not make it, so it stays; remove it yourself if you want it gone")
            return false
        }
        guard SkillLinkRules.isRemovableLedgerPath(path, home: home) else {
            skip("'\(name)' is not in a place Keel removes links from")
            return false
        }
        switch state(path) {
        case .missing:
            return true
        case .file, .folder:
            skip("'\(name)' is a real folder now, so Keel leaves it")
            return false
        case .link(let current):
            if current == recorded.target {
                actions.append(GlobalSkillAction.removeLink(path: path))
                return true
            }
            skip("'\(name)' was changed after Keel linked it, so it is left as it is")
            return false
        }
    }
}
