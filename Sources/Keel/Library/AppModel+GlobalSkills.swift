// AppModel+GlobalSkills.swift
// Layer: Features. State and intents for using skills everywhere ("Global skills" in the code; the "Use
// everywhere" switch of each row in "Your skills" on the Skills tab).
// The stored state lives in AppModel.swift (an extension cannot add stored properties). This file holds
// the logic:
//   - what a Library scan hands to the service (the accounts, the worktrees, the Codex names)
//   - Use everywhere on (makeSkillGlobal) / off (removeSkillFromGlobal) / Use this one / Find it / Link into
//     Claude / Unlink from Claude / Keep every account up to date (the old names are in the function names)
//   - the "Use your skills everywhere" card (a draft: every skill, the user's own ticked, the rest unticked with a
//     plain reason; the technical link line is kept per row for its tooltip)
//   - linking the global skills into a new account right after Add account made it
// Every action plans first (on libraryQueue), then shows ONE confirm card that lists every link it will make
// or remove; Confirm runs exactly that plan, after a snapshot backup (Settings/BackupsActions.swift). Turning
// "Keep every account up to date" on backs up first too, and so does every refresh that may link skills on its
// own (`refresh(snapshot:input:)`). A skill is never moved, copied, edited or deleted. Keel makes and
// removes symbolic links, and every link is written to the ledger (skill-links.json). All file work runs on
// libraryQueue, the one writer of the ledger; results come back with DispatchQueue.main.async. No network.
// Read Sources/Keel/Library/README.md ("Global skills") first.
import Foundation
import KeelCore

/// What the service needs from the app, collected on the main thread before the work moves to libraryQueue.
struct GlobalSkillsInput {
    var accounts: [SkillAccountRef]
    var worktrees: [SkillWorktreeRef]
    /// Codex folder key (".codex-work") -> the account's name, so a skill reads "Codex (Work)".
    var codexLabels: [String: String]
    var codexHomes: [String]
}

extension GlobalSkillsService {
    /// The snapshot backup taken before "Keep every account up to date" links skills into Claude folders on its own;
    /// it is given those folders. Set once at launch (Settings/BackupsActions.swift `prepareBackups`), read on
    /// libraryQueue. nil in tests and before launch: then no backup is taken.
    static var backupBeforeAutomaticLinks: ((_ claudeDirs: [String]) throws -> Void)?

    /// `refresh` with what the app collected in `AppModel.globalSkillsInput()`.
    /// When "Keep every account up to date" is on and there are skills it may link, a snapshot backup comes first
    /// (`backupBeforeAutomaticLinks`, which reuses the newest backup when nothing changed). When none could be made,
    /// this refresh links nothing on its own: the service only syncs into the accounts it is given, so it is given
    /// none, and the next refresh tries again. Settings > Backups says why.
    /// - skipBackup: the caller backed up just before (a Use everywhere change, the switch), or the person saw
    ///   "Couldn't back up first" and chose Go on.
    func refresh(snapshot: LibrarySnapshot, input: GlobalSkillsInput, skipBackup: Bool = false) -> GlobalSkillsState {
        var accounts = input.accounts
        if !skipBackup, !accounts.isEmpty, let backUp = GlobalSkillsService.backupBeforeAutomaticLinks {
            let summary = self.summary()
            if summary.syncOn && summary.globalCount > 0 {
                do {
                    try backUp(accounts.map { (account: SkillAccountRef) -> String in account.claudeDir })
                } catch {
                    NSLog("Keel: no backup before linking skills on their own, so nothing is linked this time")
                    accounts = []
                }
            }
        }
        var state = refresh(snapshot: snapshot, accounts: accounts, worktrees: input.worktrees,
                            codexLabels: input.codexLabels, codexHomes: input.codexHomes)
        if accounts.isEmpty && !input.accounts.isEmpty {
            // Still counted, so the rows do not read as if there were no accounts. Which accounts lack a skill is
            // known again after the next refresh.
            let fm = FileManager.default
            state.accountCount = input.accounts.filter { (account: SkillAccountRef) -> Bool in
                var isFolder: ObjCBool = false
                return fm.fileExists(atPath: account.claudeDir, isDirectory: &isFolder) && isFolder.boolValue
            }.count
        }
        return state
    }
}

/// One line of the "Use your skills everywhere" card.
struct GlobalSkillsDraftRow: Identifiable, Equatable {
    /// The skill's folder name.
    var id: String
    var name: String
    /// "Project dunder", "Work · Claude", "2 versions".
    var sourceLabel: String
    /// The technical link line, "link to project dunder/.claude/skills/skill-1" (shown in a tooltip only).
    var detail: String
    /// The plain reason it is not ticked ("Changed by someone else", "Two different versions. ..."); "" for
    /// the skills that start ticked.
    var reason: String = ""
    var isOn: Bool
    /// False for a skill that cannot be ticked here (two versions: pick one in the list).
    var canTick: Bool
}

/// The "Use your skills everywhere" card while it is open. Memory only.
struct GlobalSkillsDraft: Equatable {
    /// Skills the user changed last (or keeps in their own agent folders); ticked.
    var rows: [GlobalSkillsDraftRow]
    /// Ready skills that are not the user's (someone else changed them last, or git could not say); unticked.
    var others: [GlobalSkillsDraftRow]
    /// Skills that are held back (two versions, a critical finding, a name Keel does not link); unticked,
    /// each with its reason.
    var held: [GlobalSkillsDraftRow]
    /// How many Claude accounts each skill is linked into.
    var accountCount: Int
}

extension AppModel {

    // MARK: - What the service is given

    func globalSkillsInput() -> GlobalSkillsInput {
        let home = paths.home
        var accounts = config.accounts.map { (account: Account) -> SkillAccountRef in
            SkillAccountRef(label: AccountText.displayName(account), claudeDir: account.claudeDir)
        }
        if accounts.isEmpty {
            accounts = [SkillAccountRef(label: AccountRules.fallbackDefaultName, claudeDir: paths.defaultClaudeDir)]
        }
        let refs = self.worktrees.worktrees.map { (worktree: Worktree) -> SkillWorktreeRef in
            SkillWorktreeRef(path: worktree.path, repoPath: worktree.repoPath)
        }
        var labels: [String: String] = [:]
        var homes: [String] = [paths.defaultCodexDir]
        for account in config.accounts {
            guard let codex = account.codexHome else { continue }
            labels[LibraryPathRules.profileKey(dir: codex, home: home)] = AccountText.displayName(account)
            if !homes.contains(codex) { homes.append(codex) }
        }
        return GlobalSkillsInput(accounts: accounts, worktrees: refs, codexLabels: labels, codexHomes: homes)
    }

    // MARK: - Reviewing and running a change

    /// Plans on libraryQueue, then shows one confirm card listing every link the plan makes or removes (a
    /// critical finding comes first and makes the card red). Confirm runs exactly that plan: `run` checks each
    /// step against the disk again. One change at a time, and none while a scan runs.
    private func reviewGlobalSkillsIntent(_ intent: GlobalSkillIntent, title: String, confirmLabel: String,
                                          usePath: String? = nil, extraLines: [String] = [],
                                          onConfirmed: (() -> Void)? = nil) {
        guard hasGlobalSkills, !isChangingGlobalSkills else { return }
        if isScanningLibrary {
            showToast("The Library scan is still running. Try again in a moment.")
            return
        }
        isChangingGlobalSkills = true
        let service = globalSkillsService
        let input = globalSkillsInput()
        let inventory = globalSkills.inventory
        let home = paths.home
        libraryQueue.async { [weak self] in
            let ledger = service.loadLedger()
            let plan = service.plan(intent: intent, inventory: inventory, ledger: ledger, accounts: input.accounts,
                                    worktrees: input.worktrees, codexHomes: input.codexHomes)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isChangingGlobalSkills = false
                // The panel closed while planning: no card for later, drop the Library state now.
                guard self.panelOpen else { self.releaseLibraryMemory(); return }
                if !plan.hasChanges {
                    let outcome = GlobalSkillOutcome(skipped: plan.skipReasons, satisfied: plan.satisfied)
                    self.showToast(GlobalSkillReport.sentence(outcome))
                    return
                }
                let critical = GlobalSkillsText.criticalLines(plan: plan, inventory: inventory, usePath: usePath)
                let lines = critical + extraLines + GlobalSkillsText.previewLines(plan: plan, home: home)
                self.requestConfirm(ConfirmRequest(
                    title: title,
                    message: GlobalSkillsText.confirmMessage(plan: plan),
                    details: lines,
                    confirmLabel: confirmLabel,
                    onConfirm: { [weak self] in
                        onConfirmed?()
                        // A snapshot backup of the skills folders first (when it fails, a card asks whether to go on).
                        self?.backUpFirst(.beforeUseEverywhere, doing: "change which skills are used everywhere",
                                          then: { self?.runGlobalSkillsPlan(plan) })
                    },
                    isDestructive: !critical.isEmpty))
            }
        }
    }

    /// Runs the plan the confirm card listed (no planning here) and re-reads, on libraryQueue; publishes on
    /// main with one toast. The Library snapshot is taken now, not when the card opened.
    private func runGlobalSkillsPlan(_ plan: GlobalSkillPlan) {
        guard !isChangingGlobalSkills else { return }
        isChangingGlobalSkills = true
        let service = globalSkillsService
        let input = globalSkillsInput()
        let snapshot = librarySnapshot
        libraryQueue.async { [weak self] in
            let result = service.run(plan: plan)
            // Backed up before the card's plan ran (or the person chose Go on): no second snapshot for what the
            // refresh may link on its own right after.
            let state = service.refresh(snapshot: snapshot, input: input, skipBackup: true)
            DispatchQueue.main.async { self?.finishGlobalSkillsChange(state: state, outcome: result.outcome) }
        }
    }

    private func finishGlobalSkillsChange(state: GlobalSkillsState, outcome: GlobalSkillOutcome) {
        globalSkills = state
        hasGlobalSkills = true
        isChangingGlobalSkills = false
        trackGlobalSkillsLinked(outcome)
        defer { releaseLibraryMemoryIfPanelClosed() }
        var text = GlobalSkillReport.sentence(outcome)
        // The refresh after a change may link something sync already had the user's yes for: say so.
        if let auto = state.autoSync {
            trackGlobalSkillsLinked(auto)
            text += " " + GlobalSkillReport.sentence(auto)
        }
        showToast(text)
    }

    // MARK: - One skill

    /// Use everywhere turned on (was "Make global"). A skill with a critical finding is made global only after the
    /// red confirm.
    func makeSkillGlobal(name: String) {
        guard let entry = globalSkills.inventory.entry(named: name) else { return }
        let allowed: Set<String> = entry.status == GlobalSkillStatus.blocked ? [name] : []
        reviewGlobalSkillsIntent(GlobalSkillIntent.makeGlobal(names: [name], allowBlocked: allowed),
                                 title: "Use \(name) everywhere?", confirmLabel: "Use everywhere")
    }

    /// "Use this one" on one version of a skill that exists in two different versions.
    func useSkillSource(name: String, path: String) {
        guard let entry = globalSkills.inventory.entry(named: name),
              let source = entry.sources.first(where: { (item: SkillSource) -> Bool in item.path == path }) else { return }
        reviewGlobalSkillsIntent(
            GlobalSkillIntent.useSource(name: name, sourcePath: path, allowBlocked: source.isBlocked),
            title: "Use this version of \(name) everywhere?", confirmLabel: "Use this one", usePath: path,
            extraLines: GlobalSkillsText.shadowLines(entry: entry, chosenPath: path))
    }

    /// Use everywhere turned off (was "Remove from global"; also "Remove link" on a broken one): the global link and
    /// each Claude link Keel made for the skill. The skill itself stays where it is.
    func removeSkillFromGlobal(name: String) {
        guard let entry = globalSkills.inventory.entry(named: name) else { return }
        let broken = entry.status == GlobalSkillStatus.brokenLink
        let title = broken ? "Clean up the broken \(name)?" : "Stop using \(name) everywhere?"
        reviewGlobalSkillsIntent(GlobalSkillIntent.removeGlobal(name: name), title: title,
                                 confirmLabel: broken ? "Clean up" : "Turn off")
    }

    /// "Find it": point a broken link at the folder that holds the same skill now. The card shows the new target.
    func findMovedSkill(name: String) {
        guard let target = globalSkills.moved[name] else { return }
        reviewGlobalSkillsIntent(GlobalSkillIntent.relink(name: name, target: target),
                                 title: "Fix \(name)?", confirmLabel: "Fix")
    }

    /// "Link into Claude": a global skill Keel did not link yet, into every Claude account in Keel.
    func linkSkillIntoClaude(name: String) {
        guard let entry = globalSkills.inventory.entry(named: name) else { return }
        reviewGlobalSkillsIntent(
            GlobalSkillIntent.linkIntoAccounts(names: [name], allowCritical: entry.hasCriticalFinding),
            title: "Add \(name) to your Claude accounts?", confirmLabel: "Add")
    }

    /// "Unlink from Claude": only the Claude links Keel made for a skill whose global entry is not Keel's.
    func unlinkSkillFromClaude(name: String) {
        reviewGlobalSkillsIntent(GlobalSkillIntent.unlinkFromAccounts(name: name),
                                 title: "Remove \(name) from your Claude accounts?", confirmLabel: "Remove")
    }

    /// Usage stats: global_skills_synced, with how many links were made (a range). Nothing when none were.
    func trackGlobalSkillsLinked(_ outcome: GlobalSkillOutcome) {
        let linked = outcome.madeGlobal.count + outcome.claudeLinks.count
        if linked > 0 { track(.globalSkillsSynced(linked: linked)) }
    }

    // MARK: - Keep every account up to date

    /// The switch (was "Keep them in sync"). On: the global skills Keel made, or that you linked into Claude once,
    /// are linked into every Claude account that lacks them, now and after each scan (so also into an account added
    /// later); anything else waits for "Link into Claude". It never turns Use everywhere on for another skill.
    /// Off: nothing new is linked; links already made stay. No confirm: it only links what you approved.
    /// On makes links at once, so a snapshot backup comes first (when it fails, the card asks whether to go on;
    /// Cancel leaves the switch off). Off changes only Keel's own ledger: no backup.
    func setKeepGlobalSkillsInSync(_ on: Bool) {
        guard hasGlobalSkills, !isChangingGlobalSkills, !isScanningLibrary else { return }
        guard on else {
            applyKeepGlobalSkillsInSync(false)
            return
        }
        // Busy while the backup runs, so the switch cannot be pressed twice.
        isChangingGlobalSkills = true
        backUpFirst(.beforeUseEverywhere, doing: "keep every account up to date",
                    onFailure: { [weak self] in self?.isChangingGlobalSkills = false },
                    then: { [weak self] in
                        self?.isChangingGlobalSkills = false
                        self?.applyKeepGlobalSkillsInSync(true)
                    })
    }

    /// The switch's change itself, on libraryQueue (after the backup when turning on).
    private func applyKeepGlobalSkillsInSync(_ on: Bool) {
        guard hasGlobalSkills, !isChangingGlobalSkills, !isScanningLibrary else { return }
        isChangingGlobalSkills = true
        let service = globalSkillsService
        let input = globalSkillsInput()
        let snapshot = librarySnapshot
        libraryQueue.async { [weak self] in
            service.setKeepInSync(on)
            // On: backed up just before, or the person chose Go on. Off: nothing is linked.
            let state = service.refresh(snapshot: snapshot, input: input, skipBackup: true)
            DispatchQueue.main.async { self?.finishSyncChange(state: state, on: on) }
        }
    }

    private func finishSyncChange(state: GlobalSkillsState, on: Bool) {
        globalSkills = state
        hasGlobalSkills = true
        isChangingGlobalSkills = false
        defer { releaseLibraryMemoryIfPanelClosed() }
        if !on {
            showToast("Turned off. Skills you already use everywhere stay that way; nothing new is added to your Claude accounts on its own.")
        } else if let auto = state.autoSync {
            trackGlobalSkillsLinked(auto)
            showToast(GlobalSkillReport.sentence(auto))
        } else if state.inventory.globalCount == 0 {
            showToast("Turned on. Skills you use everywhere are added to every Claude account in Keel.")
        } else {
            showToast("Turned on. Every Claude account in Keel is up to date.")
        }
    }

    // MARK: - Make all skills global

    /// "Use all mine everywhere…": works out whose each ready skill is (read-only git, libraryQueue), then
    /// opens the card. The user's own skills start ticked; the rest are listed unticked with a plain reason.
    func requestMakeAllSkillsGlobal() {
        guard hasGlobalSkills, !isChangingGlobalSkills, !isScanningLibrary else { return }
        isChangingGlobalSkills = true
        let inventory = globalSkills.inventory
        let sources = inventory.readyToMake.compactMap { (entry: GlobalSkillEntry) -> SkillSource? in entry.primary }
        let service = globalSkillsService
        let home = paths.home
        let accountCount = max(1, config.accounts.count)
        libraryQueue.async { [weak self] in
            let owners = service.owners(of: sources)
            DispatchQueue.main.async {
                self?.openMakeAllCard(inventory: inventory, owners: owners, home: home, accountCount: accountCount)
            }
        }
    }

    private func openMakeAllCard(inventory: SkillInventory, owners: [String: SkillOwner], home: String,
                                 accountCount: Int) {
        isChangingGlobalSkills = false
        // The panel closed while the owners were read: no card for later, drop the Library state now.
        guard panelOpen else { releaseLibraryMemory(); return }
        var rows: [GlobalSkillsDraftRow] = []
        var others: [GlobalSkillsDraftRow] = []
        var held: [GlobalSkillsDraftRow] = []
        for entry in inventory.readyToMake {
            guard let source = entry.primary else { continue }
            let line = GlobalSkillsText.linkLine(for: source, home: home)
            if SkillLinkRules.nameProblem(entry.name) != nil {
                held.append(GlobalSkillsDraftRow(id: entry.name, name: entry.name, sourceLabel: source.label,
                                                 detail: line, reason: "Keel cannot turn on Use everywhere for this name",
                                                 isOn: false, canTick: false))
                continue
            }
            let owner: SkillOwner = owners[source.path] ?? SkillOwner.unknown
            if let reason = GlobalSkillsText.ownerReason(owner) {
                others.append(GlobalSkillsDraftRow(id: entry.name, name: entry.name, sourceLabel: source.label,
                                                   detail: line, reason: reason, isOn: false, canTick: true))
            } else {
                rows.append(GlobalSkillsDraftRow(id: entry.name, name: entry.name, sourceLabel: source.label,
                                                 detail: line, isOn: true, canTick: true))
            }
        }
        for entry in inventory.conflicts {
            held.append(GlobalSkillsDraftRow(id: entry.name, name: entry.name,
                                             sourceLabel: "\(entry.sources.count) versions",
                                             detail: GlobalSkillsText.conflictReason(name: entry.name),
                                             reason: "Choose one version in the list first",
                                             isOn: false, canTick: false))
        }
        for entry in inventory.blocked {
            let reason = entry.primary?.blockedReasons.first ?? "a critical finding"
            held.append(GlobalSkillsDraftRow(id: entry.name, name: entry.name,
                                             sourceLabel: entry.primary?.label ?? "",
                                             detail: reason, reason: "Critical finding: " + reason,
                                             isOn: false, canTick: true))
        }
        if rows.isEmpty && others.isEmpty && held.isEmpty { return }
        globalSkillsDraft = GlobalSkillsDraft(rows: rows, others: others, held: held, accountCount: accountCount)
        track(.globalSkillsCardShown)
    }

    /// A checkbox on the card.
    func toggleGlobalSkillsDraft(name: String) {
        guard var draft = globalSkillsDraft else { return }
        if let index = draft.rows.firstIndex(where: { $0.id == name }) {
            if draft.rows[index].canTick { draft.rows[index].isOn.toggle() }
        } else if let index = draft.others.firstIndex(where: { $0.id == name }) {
            if draft.others[index].canTick { draft.others[index].isOn.toggle() }
        } else if let index = draft.held.firstIndex(where: { $0.id == name }) {
            if draft.held[index].canTick { draft.held[index].isOn.toggle() }
        }
        globalSkillsDraft = draft
    }

    func cancelGlobalSkillsDraft() {
        globalSkillsDraft = nil
    }

    /// The card's button ("Use N skills everywhere…"): works out the plan, then shows the one confirm card (a
    /// one-sentence message, every link in its list). The checklist card steps aside while the confirm is up
    /// (see LibraryViewModel.globalSkillsCard) and returns, with the same ticks, if the person cancels; it
    /// closes only when the user confirms. Every held skill goes into the request too, so the review can say
    /// what is skipped and why; only a ticked one with a critical finding is allowed through (and then the
    /// confirm is red).
    func confirmGlobalSkillsDraft() {
        guard let draft = globalSkillsDraft, !isChangingGlobalSkills, !isScanningLibrary else { return }
        var names: [String] = []
        var ticked = 0
        for row in draft.rows where row.isOn {
            names.append(row.name)
            ticked += 1
        }
        for row in draft.others where row.isOn {
            names.append(row.name)
            ticked += 1
        }
        var allowed = Set<String>()
        for row in draft.held {
            names.append(row.name)
            if row.isOn && row.canTick {
                allowed.insert(row.name)
                ticked += 1
            }
        }
        if ticked == 0 { return }
        let noun = ticked == 1 ? "skill" : "skills"
        reviewGlobalSkillsIntent(GlobalSkillIntent.makeGlobal(names: names, allowBlocked: allowed),
                                 title: "Use \(ticked) \(noun) everywhere?", confirmLabel: "Use everywhere",
                                 onConfirmed: { [weak self] in self?.globalSkillsDraft = nil })
    }

    // MARK: - Add account

    /// Right after Add account made the folders (or a found folder was added): with "Keep every account up to date"
    /// on, link the global skills sync may link into the new account. `done` gets the sentence to add to the
    /// toast ("" when nothing was linked).
    func linkGlobalSkills(intoNewAccount account: Account, done: @escaping (String) -> Void) {
        let service = globalSkillsService
        let ref = SkillAccountRef(label: AccountText.displayName(account), claudeDir: account.claudeDir)
        // Names with a critical finding (or held back) are never linked on their own.
        func heldNames(_ inventory: SkillInventory) -> Set<String> {
            Set(inventory.entries.filter { (entry: GlobalSkillEntry) -> Bool in
                entry.hasCriticalFinding || entry.status == GlobalSkillStatus.blocked
            }.map { (entry: GlobalSkillEntry) -> String in entry.name.lowercased() })
        }
        // The Library state is dropped when the panel closes. Then the findings come from the saved scan
        // (on disk), so Add account links the same skills it always did. Without a saved scan the findings
        // are unknown, so nothing is linked on its own: the next scan (or opening Library) links what sync
        // may link, with its findings checked.
        if !hasGlobalSkills && globalSkills.inventory.entries.isEmpty {
            let cache = libraryCache
            let input = globalSkillsInput()
            libraryQueue.async {
                var text = ""
                if let saved = cache.load() {
                    let inventory = service.buildInventory(snapshot: saved, ledger: service.loadLedger(),
                                                           worktrees: input.worktrees, codexLabels: input.codexLabels)
                    if !inventory.entries.isEmpty,
                       let outcome = service.linkGlobalSkills(into: ref, heldNames: heldNames(inventory)) {
                        text = GlobalSkillReport.sentence(outcome)
                    }
                }
                let sentence = text
                DispatchQueue.main.async { done(sentence) }
            }
            return
        }
        let held = heldNames(globalSkills.inventory)
        if globalSkills.inventory.entries.isEmpty {
            done("")
            return
        }
        libraryQueue.async {
            var text = ""
            if let outcome = service.linkGlobalSkills(into: ref, heldNames: held) {
                text = GlobalSkillReport.sentence(outcome)
            }
            let sentence = text
            // The Library numbers ("linked into N accounts") catch up at the next scan.
            DispatchQueue.main.async { done(sentence) }
        }
    }
}
