// GlobalSkillsService.swift
// Layer: KeelCore / Library (service: the only file work of Global skills).
// What it does, and only this:
//   - reads ~/.agents/skills (real folders and links, broken links included), the real path of each
//     skill folder the Library scan found, and when each repo last changed;
//   - hands those facts to the pure rules (SkillInventoryRules, GlobalSkillPlan) and runs the plan they
//     return: it makes and removes SYMBOLIC LINKS, nothing else. It never moves, copies, edits or
//     deletes a skill folder or file;
//   - keeps the ledger (skill-links.json) in step with the links it made.
// `run` checks every action again just before it acts (a name, a place, what is on the disk), so a plan
// that went stale between "Make global" and the click can never overwrite anything.
// No network. Git runs read-only (Shell.git, with the safe config) only to tell whose skill it is when the
// Make all card opens. Call everything from the Library queue, which is the only writer of the ledger. Only
// `summary()` (read-only) may run on another queue.
import Foundation

/// What the Add account card needs: is syncing on, and how many skills are global.
public struct GlobalSkillsSummary: Equatable {
    public var syncOn: Bool
    public var globalCount: Int

    public init(syncOn: Bool, globalCount: Int) {
        self.syncOn = syncOn
        self.globalCount = globalCount
    }
}

/// What one refresh found (and did, when syncing is on).
public struct GlobalSkillsState: Equatable {
    public var inventory: SkillInventory
    public var syncOn: Bool
    /// How many links the ledger lists.
    public var linkCount: Int
    /// What the automatic sync linked into Claude accounts on this refresh; nil when it did nothing.
    public var autoSync: GlobalSkillOutcome?
    /// Broken global links of Keel's whose skill was found again: skill name -> the folder to link to
    /// ("Find it"). Only names that have such a folder are in it.
    public var moved: [String: String]
    /// How many Keel accounts have a Claude folder on the disk (what "not linked into Claude yet" counts against).
    public var accountCount: Int

    public init(inventory: SkillInventory, syncOn: Bool, linkCount: Int, autoSync: GlobalSkillOutcome? = nil,
                moved: [String: String] = [:], accountCount: Int = 0) {
        self.inventory = inventory
        self.syncOn = syncOn
        self.linkCount = linkCount
        self.autoSync = autoSync
        self.moved = moved
        self.accountCount = accountCount
    }

    public static let empty = GlobalSkillsState(inventory: SkillInventory.empty, syncOn: false, linkCount: 0)
}

public final class GlobalSkillsService {
    private let paths: Paths
    private let store: SkillLedgerStore
    private let hasher = LibraryHasher()
    private let fm = FileManager.default

    public init(paths: Paths = .standard) {
        self.paths = paths
        self.store = SkillLedgerStore(paths: paths)
    }

    // MARK: - The disk, read only

    /// What a path holds right now. A link is not followed.
    public func state(of path: String) -> SkillPathState {
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return SkillPathState.missing }
        let type = attrs[.type] as? FileAttributeType
        if type == FileAttributeType.typeSymbolicLink {
            let target = try? fm.destinationOfSymbolicLink(atPath: path)
            return SkillPathState.link(target: target)
        }
        if type == FileAttributeType.typeDirectory { return SkillPathState.folder }
        return SkillPathState.file
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private func isFile(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: path, isDirectory: &isDir) && !isDir.boolValue
    }

    /// The entries of ~/.agents/skills: a folder (or a link to one) that holds a SKILL.md, and every link
    /// whose target is gone. `light` leaves out the hash and the description (a count is all that is needed).
    public func readGlobalFolder(light: Bool = false) -> [GlobalFolderEntry] {
        let dir = SkillLinkRules.globalDir(home: paths.home)
        let names = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted()
        var out: [GlobalFolderEntry] = []
        for name in names {
            if name.hasPrefix(".") { continue }
            let full = dir + "/" + name
            switch state(of: full) {
            case .missing, .file:
                continue
            case .folder:
                guard isFile(full + "/SKILL.md") else { continue }
                let real = GlobalSkillsService.realPath(full) ?? full
                out.append(folderEntry(name: name, path: full, isLink: false, target: nil, real: real, light: light))
            case .link(let target):
                if let real = GlobalSkillsService.realPath(full) {
                    guard isDirectory(real), isFile(real + "/SKILL.md") else { continue }
                    out.append(folderEntry(name: name, path: full, isLink: true, target: target, real: real, light: light))
                } else {
                    out.append(GlobalFolderEntry(name: name, path: full, isLink: true, linkTarget: target))
                }
            }
        }
        return out
    }

    private func folderEntry(name: String, path: String, isLink: Bool, target: String?, real: String,
                             light: Bool) -> GlobalFolderEntry {
        var hash: String? = nil
        var description: String? = nil
        var findings: [SecurityFinding] = []
        if !light {
            hash = hasher.hash(walk: LibraryFileWalker.walk(root: real)).hash
            if let text = readSkillHead(folder: real) {
                if let found = Frontmatter.parse(text).description { description = LibraryText.shorten(found) }
                // A folder the user put in ~/.agents/skills was never scanned by the Library: scan its SKILL.md
                // like any prompt file, so a critical line is shown and keeps sync from linking it further.
                findings = SecurityScanRules.scanText(text, file: "SKILL.md", itemId: "global:" + name,
                                                      kind: TextKind.prompt)
            }
        }
        return GlobalFolderEntry(name: name, path: path, isLink: isLink, linkTarget: target, realPath: real,
                                 hash: hash, description: description, findings: findings)
    }

    /// The first 64 KB of a skill's SKILL.md as text. nil when it cannot be opened, is not a regular file (a
    /// named pipe would block the Library queue for ever), or is a link that leads outside the skill folder:
    /// the same rule as the Library scan, so a link can never make Keel read a file elsewhere on the Mac.
    /// - folder: the skill folder's real path (from `realPath`).
    private func readSkillHead(folder: String) -> String? {
        // `readPlainFile` checks the type on the open file, so a pipe swapped in after `realpath` is never waited on.
        guard let real = GlobalSkillsService.realPath(folder + "/SKILL.md"), real.hasPrefix(folder + "/"),
              let data = LibraryFileWalker.readPlainFile(atPath: real, maxBytes: 65_536) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Real paths, links and repo dates of the skills the Library scan found.
    public func readFacts(items: [LibraryItem], worktrees: [SkillWorktreeRef]) -> SkillFacts {
        var facts = SkillFacts()
        var repos = Set<String>()
        let home = paths.home
        for item in items where item.kind == LibraryKind.skill {
            let isProject = item.source.hasPrefix("project:")
            if !isProject && item.source != "user" { continue }
            let original = SkillLinkRules.normalize(LibraryPathRules.expand(item.path, home: home))
            if isProject {
                let shown = String(item.source.dropFirst("project:".count))
                repos.insert(SkillLinkRules.normalize(LibraryPathRules.expand(shown, home: home)))
            }
            switch state(of: original) {
            case .link:
                facts.linkPaths.insert(original)
                if let real = GlobalSkillsService.realPath(original) { facts.realPaths[original] = real }
            case .folder:
                if let real = GlobalSkillsService.realPath(original) { facts.realPaths[original] = real }
            case .missing, .file:
                break
            }
        }
        for worktree in worktrees { repos.insert(SkillLinkRules.normalize(worktree.repoPath)) }
        for repo in repos {
            if let date = repoDate(repo) { facts.repoDates[repo] = date }
        }
        return facts
    }

    /// When a repo last changed: the date of `.git/logs/HEAD` (every commit, checkout and pull writes to
    /// it), else of `.git/HEAD`. nil when the repo has no `.git` folder.
    private func repoDate(_ repo: String) -> Date? {
        for file in [repo + "/.git/logs/HEAD", repo + "/.git/HEAD"] {
            if let attrs = try? fm.attributesOfItem(atPath: file), let date = attrs[.modificationDate] as? Date {
                return date
            }
        }
        return nil
    }

    // MARK: - The ledger

    /// Forgets the remembered file hashes (the panel closed). The next refresh reads the global skills again.
    public func dropCaches() {
        hasher.dropCache()
    }

    public func loadLedger() -> SkillLedger {
        prune(store.load())
    }

    /// The ledger without the links that are gone or that someone changed since: Keel no longer owns them.
    public func prune(_ ledger: SkillLedger) -> SkillLedger {
        var out = ledger
        out.links = ledger.links.filter { (link: SkillLink) -> Bool in
            if case .link(let target) = self.state(of: link.path) { return target == link.target }
            return false
        }
        return out
    }

    /// "Keep every account up to date" on or off. The choice is kept in the ledger file.
    @discardableResult
    public func setKeepInSync(_ on: Bool) -> SkillLedger {
        var ledger = prune(store.load())
        ledger.keepInSync = on
        store.save(ledger)
        return ledger
    }

    /// Cheap numbers for the Add account card (nothing is hashed, nothing is written). The count is what
    /// Add account would really link: only entries sync may link on its own.
    public func summary() -> GlobalSkillsSummary {
        let ledger = prune(store.load())
        let count = readGlobalFolder(light: true).filter { (entry: GlobalFolderEntry) -> Bool in
            !entry.isBroken && ledger.isApprovedForSync(entry)
        }.count
        return GlobalSkillsSummary(syncOn: ledger.syncIsOn, globalCount: count)
    }

    // MARK: - Inventory and plans

    public func buildInventory(snapshot: LibrarySnapshot, ledger: SkillLedger, worktrees: [SkillWorktreeRef],
                               codexLabels: [String: String]) -> SkillInventory {
        let global = readGlobalFolder()
        let facts = readFacts(items: snapshot.items, worktrees: worktrees)
        let manager = fm
        return SkillInventoryRules.build(items: snapshot.items, findings: snapshot.findings, home: paths.home,
                                         global: global, ledger: ledger, facts: facts, worktrees: worktrees,
                                         codexLabels: codexLabels,
                                         exists: { (path: String) -> Bool in manager.fileExists(atPath: path) })
    }

    /// The plan for one request, with the disk asked through `state(of:)`.
    public func plan(intent: GlobalSkillIntent, inventory: SkillInventory, ledger: SkillLedger,
                     accounts: [SkillAccountRef], worktrees: [SkillWorktreeRef],
                     codexHomes: [String]) -> GlobalSkillPlan {
        let context = GlobalSkillPlanContext(home: paths.home, inventory: inventory, ledger: ledger,
                                             accounts: accounts, worktrees: worktrees, codexHomes: codexHomes)
        return GlobalSkillPlan.make(intent: intent, context: context,
                                    state: { (path: String) -> SkillPathState in self.state(of: path) },
                                    resolve: { (path: String) -> String? in GlobalSkillsService.realPath(path) })
    }

    /// One Library refresh: reads everything, and when "Keep every account up to date" is on links the global skills
    /// into every Claude account that lacks them (then reads again so the screen shows the new links).
    public func refresh(snapshot: LibrarySnapshot, accounts: [SkillAccountRef], worktrees: [SkillWorktreeRef],
                        codexLabels: [String: String], codexHomes: [String], now: Date = Date()) -> GlobalSkillsState {
        hasher.beginScan()
        defer { hasher.finishScan() }
        let loaded = store.load()
        var ledger = prune(loaded)
        // Keel's own Claude links whose global entry is gone (not even a broken link is left in
        // ~/.agents/skills) point at nothing: remove them. `prune` has already checked that each one still
        // points where the ledger says, so this never touches a link the user changed.
        var cleaned = ledger
        for link in ledger.links where link.role == SkillLinkRole.claude {
            guard state(of: link.target) == SkillPathState.missing,
                  SkillLinkRules.isRemovableLedgerPath(link.path, home: paths.home) else { continue }
            if case .removed = unlinkIfStill(link.path, pointsTo: link.target) { cleaned.remove(path: link.path) }
        }
        ledger = cleaned
        if ledger != loaded { store.save(ledger) }
        var inventory = buildInventory(snapshot: snapshot, ledger: ledger, worktrees: worktrees, codexLabels: codexLabels)
        var auto: GlobalSkillOutcome? = nil
        if ledger.syncIsOn && inventory.globalCount > 0 && !accounts.isEmpty {
            let sync = plan(intent: GlobalSkillIntent.syncAccounts, inventory: inventory, ledger: ledger,
                            accounts: accounts, worktrees: worktrees, codexHomes: codexHomes)
            if sync.hasChanges {
                let result = run(plan: sync, ledger: ledger, now: now)
                ledger = result.ledger
                if result.outcome.changedAnything { auto = result.outcome }
                inventory = buildInventory(snapshot: snapshot, ledger: ledger, worktrees: worktrees,
                                           codexLabels: codexLabels)
            }
        }
        // Keep the hash of each global link current, so "Find it" still knows the skill after it was edited.
        var hashed = ledger
        for link in ledger.links where link.role == SkillLinkRole.global {
            guard let entry = inventory.entry(named: link.name), let global = entry.global, global.isLink,
                  global.linkTarget == link.target, let current = global.hash, current != link.hash else { continue }
            hashed.setHash(path: link.path, hash: current)
        }
        if hashed != ledger {
            store.save(hashed)
            ledger = hashed
        }
        inventory = markClaudePresence(inventory, accounts: accounts)
        var moved: [String: String] = [:]
        for entry in inventory.broken {
            if let source = GlobalSkillPlan.replacement(for: entry, ledger: ledger) {
                moved[entry.name] = source.linkTarget
            }
        }
        let present = accounts.filter { (account: SkillAccountRef) -> Bool in
            isDirectory(SkillLinkRules.normalize(account.claudeDir))
        }.count
        return GlobalSkillsState(inventory: inventory, syncOn: ledger.syncIsOn, linkCount: ledger.links.count,
                                 autoSync: auto, moved: moved, accountCount: present)
    }

    /// Fills `missingIn` of every global entry: the Keel accounts (whose Claude folder exists) where nothing is at
    /// `<claudeDir>/skills/<name>` yet, so "Link into Claude" can add it. An account that has its own folder or
    /// link of that name keeps it (Keel never replaces it), so it is not listed: a "Needs a fix" there could
    /// never be fixed. Its other version shows in the row's Details ("also in Work · Claude (a different version)").
    private func markClaudePresence(_ inventory: SkillInventory, accounts: [SkillAccountRef]) -> SkillInventory {
        var out = inventory
        for index in out.entries.indices where out.entries[index].status == GlobalSkillStatus.global {
            guard let real = out.entries[index].global?.realPath else { continue }
            var missing: [String] = []
            for account in accounts where isDirectory(SkillLinkRules.normalize(account.claudeDir)) {
                let path = SkillLinkRules.claudeLinkPath(claudeDir: account.claudeDir, name: out.entries[index].name)
                if GlobalSkillsService.realPath(path) == real { continue }
                if state(of: path) == SkillPathState.missing { missing.append(account.label) }
            }
            out.entries[index].missingIn = missing
        }
        return out
    }

    /// Links the global skills sync may link into one new account (Add account), when "Keep every account up to date"
    /// is on: entries Keel made or that were linked into Claude once, and not a name in `heldNames`.
    /// - heldNames: lowercased names with a critical finding (or held back), from the app's current state.
    /// nil when syncing is off or nothing was linked (or failed): there is then nothing to tell the user.
    public func linkGlobalSkills(into account: SkillAccountRef, heldNames: Set<String>,
                                 now: Date = Date()) -> GlobalSkillOutcome? {
        let ledger = prune(store.load())
        guard ledger.syncIsOn else { return nil }
        let entries = readGlobalFolder(light: true).filter { (entry: GlobalFolderEntry) -> Bool in
            !entry.isBroken && ledger.isApprovedForSync(entry) && !heldNames.contains(entry.name.lowercased())
        }
        if entries.isEmpty { return nil }
        let wrapped = entries.map { (entry: GlobalFolderEntry) -> GlobalSkillEntry in
            GlobalSkillEntry(name: entry.name, description: nil, status: GlobalSkillStatus.global, sources: [],
                             global: entry)
        }
        let sync = plan(intent: GlobalSkillIntent.syncAccounts, inventory: SkillInventory(entries: wrapped),
                        ledger: ledger, accounts: [account], worktrees: [], codexHomes: [])
        guard sync.hasChanges else { return nil }
        let outcome = run(plan: sync, ledger: ledger, now: now).outcome
        if !outcome.changedAnything && outcome.failed.isEmpty { return nil }
        return outcome
    }

    // MARK: - Whose is a skill

    /// Whose each skill is (the Make all card's ticks), keyed by `source.path`. Git runs read-only with the
    /// safe config (Shell.git), no network, 5 seconds each: the user's email (the scope is kept, so a repo's
    /// own `.git/config` cannot claim to be the user) once per repo, and the author of the newest commit that
    /// touched the skill folder. Call it from the Library queue when the card opens, never on a scan.
    public func owners(of sources: [SkillSource]) -> [String: SkillOwner] {
        var out: [String: SkillOwner] = [:]
        var scopeByRepo: [String: String] = [:]   // "" = git could not say
        // One slow repo must not hold the Library queue for minutes: after 20 s the rest are "unknown".
        let deadline = Date().addingTimeInterval(20)
        for source in sources {
            guard source.kind == SkillSourceKind.project else {
                out[source.path] = SkillOwnerRules.owner(kind: source.kind, scopeLine: nil, author: nil)
                continue
            }
            guard let repo = source.repoPath, source.path.hasPrefix(repo + "/"), Date() < deadline else {
                out[source.path] = SkillOwner.unknown
                continue
            }
            var scope = scopeByRepo[repo]
            if scope == nil {
                let result = Shell.git(repo, ["config", "--show-scope", "--get", "user.email"], timeout: 5)
                scope = result.ok ? result.stdout : ""
                scopeByRepo[repo] = scope
            }
            let line: String? = (scope ?? "").isEmpty ? nil : scope
            let relative = String(source.path.dropFirst(repo.count + 1))
            let log = Shell.git(repo, ["--literal-pathspecs", "log", "-1", "--format=%ae", "--", relative], timeout: 5)
            let author: String? = log.ok ? log.stdout : nil
            out[source.path] = SkillOwnerRules.owner(kind: source.kind, scopeLine: line, author: author)
        }
        return out
    }

    // MARK: - Running a plan

    /// Does what the plan says, each step checked again against the disk, then saves the ledger.
    public func run(plan: GlobalSkillPlan, ledger start: SkillLedger? = nil,
                    now: Date = Date()) -> (outcome: GlobalSkillOutcome, ledger: SkillLedger) {
        var ledger = start ?? prune(store.load())
        var outcome = GlobalSkillOutcome()
        outcome.satisfied = plan.satisfied
        var changed = false
        // Names whose link in ~/.agents/skills could not be made in this run (skipped or failed, for example a
        // real folder appeared since the plan was made): the Claude links that point at that entry wait too.
        var heldBack = Set<String>()
        for action in plan.actions {
            switch action {
            case .skip(let reason):
                outcome.skipped.append(reason)
            case .removeLink(let path):
                if removeLedgerLink(path: path, ledger: &ledger, outcome: &outcome) { changed = true }
            case .linkGlobal(let name, let target):
                let skippedBefore = outcome.skipped.count
                let failedBefore = outcome.failed.count
                if makeGlobalLink(name: name, target: target, ledger: &ledger, outcome: &outcome, now: now) {
                    changed = true
                } else if outcome.skipped.count > skippedBefore || outcome.failed.count > failedBefore {
                    heldBack.insert(name.lowercased())
                }
            case .linkIntoClaude(let account, let name):
                if heldBack.contains(name.lowercased()) { continue }
                if makeClaudeLink(account: account, name: name, ledger: &ledger, outcome: &outcome, now: now) {
                    changed = true
                }
            }
        }
        if changed && !store.save(ledger) {
            outcome.failed.append("the list of links Keel made could not be saved")
        }
        return (outcome: outcome, ledger: ledger)
    }

    /// What `unlinkIfStill` did.
    private enum UnlinkResult {
        case removed
        /// Not a link to the recorded target any more (the user changed or replaced it): left as it is.
        case changed
        case failed(String)
    }

    /// Removes the link at `path` only when it is, right now, still a link to `target`: `lstat` and `readlink` again
    /// immediately before `unlink`, so a link the user changed after Keel last looked (the ledger was pruned, the
    /// plan was made) is never removed. `unlink` removes the link itself, never what it points at.
    private func unlinkIfStill(_ path: String, pointsTo target: String) -> UnlinkResult {
        guard case .link(let current) = state(of: path), current == target else { return .changed }
        if unlink(path) == 0 { return .removed }
        return .failed(String(cString: strerror(errno)))
    }

    /// Removes one link of the ledger, when it still points where the ledger says. True when the ledger changed.
    private func removeLedgerLink(path: String, ledger: inout SkillLedger, outcome: inout GlobalSkillOutcome) -> Bool {
        guard let recorded = ledger.link(at: path) else {
            outcome.skipped.append("a link that Keel did not make was left as it is")
            return false
        }
        let name = recorded.name
        switch state(of: path) {
        case .missing:
            ledger.remove(path: path)
            return true
        case .file, .folder:
            outcome.skipped.append("'\(name)' is a real folder now, so Keel leaves it")
            return false
        case .link(let current):
            guard current == recorded.target, SkillLinkRules.isRemovableLedgerPath(path, home: paths.home) else {
                outcome.skipped.append("'\(name)' was changed after Keel linked it, so it is left as it is")
                return false
            }
            let wasBroken = GlobalSkillsService.realPath(path) == nil
            switch unlinkIfStill(path, pointsTo: recorded.target) {
            case .removed:
                break
            case .changed:
                outcome.skipped.append("'\(name)' was changed after Keel linked it, so it is left as it is")
                return false
            case .failed(let reason):
                outcome.failed.append(name + ": " + reason)
                return false
            }
            ledger.remove(path: path)
            if recorded.role == SkillLinkRole.global {
                if wasBroken {
                    outcome.removedBroken.append(name)
                } else {
                    outcome.removedGlobal.append(name)
                }
            } else {
                outcome.removedClaude += 1
            }
            return true
        }
    }

    /// `~/.agents/skills/<name>` -> `target`. True when a link was made.
    private func makeGlobalLink(name: String, target: String, ledger: inout SkillLedger,
                                outcome: inout GlobalSkillOutcome, now: Date) -> Bool {
        let home = paths.home
        if let problem = SkillLinkRules.nameProblem(name) {
            outcome.skipped.append(problem)
            return false
        }
        let linkPath = SkillLinkRules.globalLinkPath(home: home, name: name)
        guard SkillLinkRules.isAllowedLinkPath(linkPath, home: home, claudeDirs: []),
              AccountCopyPlan.isPlainFolder(target), target != "/", target != SkillLinkRules.normalize(home) else {
            outcome.skipped.append("'\(name)' would be linked outside ~/.agents/skills")
            return false
        }
        guard isDirectory(target), isFile(target + "/SKILL.md") else {
            outcome.failed.append(name + ": the skill folder is not there any more")
            return false
        }
        switch state(of: linkPath) {
        case .missing:
            break
        case .file, .folder:
            outcome.skipped.append("'\(name)' already exists in ~/.agents/skills and is not a link Keel made")
            return false
        case .link(let current):
            if current == target && ledger.link(at: linkPath) != nil {
                outcome.satisfied += 1
            } else {
                outcome.skipped.append("'\(name)' is already a link in ~/.agents/skills")
            }
            return false
        }
        do {
            try fm.createDirectory(atPath: SkillLinkRules.globalDir(home: home), withIntermediateDirectories: true,
                                   attributes: nil)
            try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: target)
        } catch {
            outcome.failed.append(name + ": " + error.localizedDescription)
            return false
        }
        let hash = hasher.hash(walk: LibraryFileWalker.walk(root: target)).hash
        ledger.add(SkillLink(path: linkPath, target: target, name: name, role: SkillLinkRole.global,
                             created: now, hash: hash))
        outcome.madeGlobal.append(name)
        return true
    }

    /// `<claudeDir>/skills/<name>` -> `~/.agents/skills/<name>`. True when a link was made. An account
    /// whose folder does not exist is left alone (Keel never creates an account folder here).
    private func makeClaudeLink(account: SkillAccountRef, name: String, ledger: inout SkillLedger,
                                outcome: inout GlobalSkillOutcome, now: Date) -> Bool {
        let home = paths.home
        if let problem = SkillLinkRules.claudeLinkProblem(account: account, name: name, home: home) {
            outcome.skipped.append(problem)
            return false
        }
        let claudeDir = SkillLinkRules.normalize(account.claudeDir)
        guard isDirectory(claudeDir) else { return false }
        let globalFolder = SkillLinkRules.globalDir(home: home)
        let globalPath = SkillLinkRules.globalLinkPath(home: home, name: name)
        guard fm.fileExists(atPath: globalPath) else {
            outcome.failed.append(name + ": it is not in ~/.agents/skills")
            return false
        }
        let skillsDir = SkillLinkRules.claudeSkillsDir(claudeDir: claudeDir)
        switch state(of: skillsDir) {
        case .missing:
            do {
                try fm.createDirectory(atPath: skillsDir, withIntermediateDirectories: false, attributes: nil)
            } catch {
                outcome.failed.append(account.label + ": " + error.localizedDescription)
                return false
            }
        case .file:
            outcome.skipped.append("\(account.label) has a file where its skills folder should be")
            return false
        case .folder, .link:
            break
        }
        // A skills folder that is really ~/.agents/skills (a link the user made) must not get links of its own.
        if let realSkills = GlobalSkillsService.realPath(skillsDir) {
            let realGlobal = GlobalSkillsService.realPath(globalFolder) ?? globalFolder
            if realSkills == realGlobal || AccountCopyPlan.isInside(realSkills, folder: realGlobal) {
                outcome.skipped.append("\(account.label) already reads ~/.agents/skills as its skills folder")
                return false
            }
        }
        let linkPath = SkillLinkRules.claudeLinkPath(claudeDir: claudeDir, name: name)
        // The account already shows this skill (it lives there, or a link of its own leads to the same
        // folder): that is satisfied, not skipped.
        if let actual = GlobalSkillsService.realPath(linkPath), actual == GlobalSkillsService.realPath(globalPath) {
            outcome.satisfied += 1
            return false
        }
        switch state(of: linkPath) {
        case .missing:
            break
        case .file, .folder:
            outcome.skipped.append("'\(name)' is already a real folder in \(account.label), so it is left as it is")
            return false
        case .link(let current):
            if current == globalPath {
                outcome.satisfied += 1
            } else {
                outcome.skipped.append("'\(name)' in \(account.label) is a link of your own, so it is left as it is")
            }
            return false
        }
        do {
            try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: globalPath)
        } catch {
            outcome.failed.append(name + ": " + error.localizedDescription)
            return false
        }
        ledger.add(SkillLink(path: linkPath, target: globalPath, name: name, role: SkillLinkRole.claude,
                             created: now, hash: nil))
        outcome.claudeLinks.append(SkillClaudeLink(account: account.label, name: name))
        return true
    }
}
