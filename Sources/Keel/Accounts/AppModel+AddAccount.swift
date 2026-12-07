// AppModel+AddAccount.swift
// Layer: Features. Adding an account: the Add account card (what happens, how switching works, an
// opt-in one-time "Copy from <current account>"), creating the folders after the confirm, and the
// "Name this account" card for a folder Keel found, and the three choices for a found folder (Separate account,
// Same as Default, Ignore) that the setup's folders step and Settings > Found on this Mac share. Folders are only
// ever CREATED (by Add account), never deleted; a found folder is never created, moved or touched.
import Foundation
import KeelCore

/// What Keel read about a folder under "Found on this Mac" while its naming card is open: the Claude
/// login, used for the name chips and the "Last signed in as" line, never saved. Memory only.
struct FoundSetupInfo: Equatable {
    var dir: String
    var identity: ClaudeIdentity?
}

/// One checkbox of the "Copy from <account>" section of the Add account card.
struct AddAccountCopyChoice: Equatable {
    var row: AccountCopyRow
    /// How many things the current account holds for this row.
    var count: Int
    var isOn: Bool
}

/// The Add account card while it is open: what would be created, where the copy would come from and
/// which rows are ticked. Memory only.
struct AddAccountDraft: Equatable {
    var proposal: AccountProposal
    /// The account the copy comes from (the active one), nil when there is none.
    var sourceId: String?
    var sourceLabel: String
    /// Only rows that hold something.
    var choices: [AddAccountCopyChoice]
    /// True while the size of the copy is measured: the buttons wait.
    var isBusy: Bool
    /// Names (never values) of the settings.json entries a copy leaves out; empty when none or no source.
    var settingsKeys: [String] = []
    /// Whether global skills are linked into the new account, and how many there are (the card's skills line).
    var globalSkills: GlobalSkillsSummary? = nil
    /// The new account gets a Codex folder: Codex is on this Mac (`AccountRules.codexInUse`), or the proposed
    /// `~/.codex-<slug>` is already there. False: the card names only the Claude folder and nothing is made for Codex.
    var pairsCodex: Bool = true
}

/// Where a copy comes from, where it goes and which rows were chosen.
struct AccountCopyRequest {
    var source: AccountCopyFolders
    var destination: AccountCopyFolders
    var rows: Set<AccountCopyRow>
}

extension AppModel {

    // MARK: - Add an account

    /// Settings > Add account: checks the name, then (after looking at what the current account holds, on
    /// accountQueue) shows the Add account card: what happens, how switching works and the "Copy from"
    /// choices. Nothing is created until the card's confirm button. Returns true when the card is on its
    /// way (the form can clear its field).
    @discardableResult
    func requestAddAccount(name: String) -> Bool {
        settingsError = nil
        // One account is made at a time: a second Add waits until the first one has finished.
        if let adding = accountBeingAdded {
            showToast(AccountText.stillAdding(name: adding))
            return false
        }
        let clean = AccountRules.cleanLabel(name)
        if clean.isEmpty {
            showToast(AccountText.typeNameFirst)
            return false
        }
        if AccountRules.labelIsTaken(clean, accounts: config.accounts) {
            showToast(AccountText.nameTaken(name: clean))
            return false
        }
        let discovery = accountDiscovery
        let home = paths.home
        let accounts = config.accounts
        guard let named = AccountRules.proposal(name: clean, home: home, accounts: accounts,
                                                exists: { discovery.folderExists($0) }) else {
            return false
        }
        // The folder this name would use is already listed under "Found on this Mac": that folder's naming card opens
        // instead, so it is added the one way that keeps its choices (Separate account / Same as Default / Ignore).
        let wantedKey = ProfileDiscovery.matchKey(named.claudeDir)
        if let listed = AccountRules.unlisted(profiles: profiles, accounts: accounts)
            .first(where: { ProfileDiscovery.matchKey($0.dir) == wantedKey }) {
            requestNameFoundProfile(dir: listed.dir)
            return true
        }
        // Codex gets a folder only when it is on this Mac (the program, or a Codex folder already there).
        let codexFolders = [paths.defaultCodexDir] + accounts.compactMap { $0.codexHome }
        // The copy comes from the account that is active now. A Codex pairing of "none" means Codex runs
        // from ~/.codex, so that is where its skills and prompts really are.
        let source = config.activeAccount
        var folders: AccountCopyFolders? = nil
        if let account = source {
            folders = AccountCopyFolders(claudeDir: account.claudeDir,
                                         codexHome: account.codexHome ?? paths.defaultCodexDir)
        }
        let copier = AccountCopier(paths: paths)
        let skillsService = globalSkillsService
        let sourceFolders = folders
        accountQueue.async { [weak self] in
            let codexInUse = AccountRules.codexInUse(
                programFound: CLILocator.locate(program: "codex", home: home) != nil,
                codexFolders: codexFolders, exists: { discovery.folderExists($0) })
            guard let proposal = AccountRules.proposal(name: clean, home: home, accounts: accounts,
                                                       codexInUse: codexInUse,
                                                       exists: { discovery.folderExists($0) }) else { return }
            let pairsCodex = codexInUse || discovery.folderExists(proposal.codexHome)
            var counts: [AccountCopyRow: Int] = [:]
            var keys: [String] = []
            if let found = sourceFolders {
                counts = copier.availability(source: found)
                keys = copier.settingsKeyNames(claudeDir: found.claudeDir)
            }
            // Read only (no ledger write): is syncing on, and how many skills are global.
            let skills = skillsService.summary()
            let available = counts
            let settingsKeys = keys
            DispatchQueue.main.async {
                self?.showAddAccountCard(proposal: proposal, source: source, counts: available,
                                         settingsKeys: settingsKeys, globalSkills: skills, pairsCodex: pairsCodex)
            }
        }
        return true
    }

    private func showAddAccountCard(proposal: AccountProposal, source: Account?, counts: [AccountCopyRow: Int],
                                    settingsKeys: [String], globalSkills: GlobalSkillsSummary, pairsCodex: Bool) {
        let rows = AccountCopyPlan.visibleRows(counts: counts)
        // The card's one checkbox ticks and unticks the usual rows together (commands, instructions). The
        // settings row is never part of it and starts off (`isOnByDefault`): settings.json can hold keys and
        // hooks, so it is copied only when ticked on its own under Details.
        let choices = rows.map { (row: AccountCopyRow) -> AddAccountCopyChoice in
            AddAccountCopyChoice(row: row, count: counts[row] ?? 0, isOn: row.isOnByDefault)
        }
        addAccountDraft = AddAccountDraft(proposal: proposal, sourceId: source?.id,
                                          sourceLabel: source?.label ?? "", choices: choices, isBusy: false,
                                          settingsKeys: settingsKeys, globalSkills: globalSkills,
                                          pairsCodex: pairsCodex)
    }

    /// A checkbox of the "Copy from" section.
    func toggleAddAccountCopy(_ row: AccountCopyRow) {
        guard var draft = addAccountDraft, !draft.isBusy else { return }
        guard let index = draft.choices.firstIndex(where: { $0.row == row }) else { return }
        draft.choices[index].isOn.toggle()
        addAccountDraft = draft
    }

    /// The one checkbox of the Add account card: every row ticked, or none. From a mix it ticks them all.
    func toggleAddAccountCopyAll() {
        guard var draft = addAccountDraft, !draft.isBusy else { return }
        let usual = draft.choices.indices.filter { draft.choices[$0].row.isOnByDefault }
        guard !usual.isEmpty else { return }
        let turnOn = !usual.allSatisfy { draft.choices[$0].isOn }
        for index in usual { draft.choices[index].isOn = turnOn }
        addAccountDraft = draft
    }

    /// Cancel on the Add account card: nothing is created.
    func cancelAddAccount() {
        addAccountDraft = nil
    }

    /// The Add account card's confirm button. With nothing ticked the account is made at once. With
    /// something ticked, the size of the copy is measured first (accountQueue); over 200 MB a second card
    /// asks "Settings are 340 MB; copy anyway?" before anything is created.
    func confirmAddAccount() {
        guard let draft = addAccountDraft, !draft.isBusy else { return }
        let chosen = Set(draft.choices.filter { $0.isOn }.map { $0.row })
        guard !chosen.isEmpty, let source = config.accounts.first(where: { $0.id == draft.sourceId }) else {
            addAccountDraft = nil
            createAccount(draft.proposal, copy: nil)
            return
        }
        var busy = draft
        busy.isBusy = true
        addAccountDraft = busy
        // Without a Codex folder for the new account (no Codex on this Mac) nothing is copied for Codex.
        let codexDestination: String? = draft.pairsCodex ? draft.proposal.codexHome : nil
        let request = AccountCopyRequest(
            source: AccountCopyFolders(claudeDir: source.claudeDir,
                                       codexHome: source.codexHome ?? paths.defaultCodexDir),
            destination: AccountCopyFolders(claudeDir: draft.proposal.claudeDir, codexHome: codexDestination),
            rows: chosen)
        let proposal = draft.proposal
        let copier = AccountCopier(paths: paths)
        accountQueue.async { [weak self] in
            let plan = AccountCopyPlan.make(source: request.source, destination: request.destination,
                                            rows: request.rows,
                                            exists: { FileManager.default.fileExists(atPath: $0) })
            let sizes = copier.sizes(plan: plan)
            DispatchQueue.main.async {
                self?.afterCopySizing(proposal: proposal, request: request, sizes: sizes)
            }
        }
    }

    private func afterCopySizing(proposal: AccountProposal, request: AccountCopyRequest,
                                 sizes: AccountCopySizes) {
        // The card was closed while the size was measured: nothing more happens.
        guard var draft = addAccountDraft else { return }
        draft.isBusy = false
        addAccountDraft = draft
        if let question = AccountCopyPlan.oversizeQuestion(rowBytes: sizes.rowBytes, incomplete: sizes.incomplete) {
            requestConfirm(ConfirmRequest(
                title: AccountText.copyLargeTitle,
                message: question,
                details: ConfirmCard.folded(AccountText.copyLargeDetails),
                confirmLabel: AccountText.copyLargeConfirm,
                onConfirm: { [weak self] in self?.startAddAccount(proposal, copy: request) }))
            return
        }
        startAddAccount(proposal, copy: request)
    }

    private func startAddAccount(_ proposal: AccountProposal, copy: AccountCopyRequest) {
        addAccountDraft = nil
        createAccount(proposal, copy: copy)
    }

    /// A snapshot backup first (Settings > Backups; when it fails, a card asks whether to go on), then the folders.
    private func createAccount(_ proposal: AccountProposal, copy: AccountCopyRequest?) {
        accountBeingAdded = proposal.label   // a second Add waits while the backup runs too
        backUpFirst(.beforeAddingAccount, doing: "add the account \(proposal.label)",
                    onFailure: { [weak self] in self?.accountBeingAdded = nil },
                    then: { [weak self] in self?.createAccountNow(proposal, copy: copy) })
    }

    /// Creates the two folders and, only after they exist, runs the copy (all on accountQueue).
    private func createAccountNow(_ proposal: AccountProposal, copy: AccountCopyRequest?) {
        let discovery = accountDiscovery
        let copier = AccountCopier(paths: paths)
        accountBeingAdded = proposal.label   // Settings says so and a second Add waits (main thread)
        accountQueue.async { [weak self] in
            var problem: String? = nil
            var copied: AccountCopyResult? = nil
            do {
                try discovery.createFolders(for: proposal)
            } catch {
                problem = error.localizedDescription
            }
            if problem == nil, let request = copy {
                let plan = AccountCopyPlan.make(source: request.source, destination: request.destination,
                                                rows: request.rows,
                                                exists: { FileManager.default.fileExists(atPath: $0) })
                copied = copier.run(plan: plan)
            }
            let failure = problem
            let result = copied
            DispatchQueue.main.async { self?.finishCreateAccount(proposal, problem: failure, copied: result) }
        }
    }

    private func finishCreateAccount(_ proposal: AccountProposal, problem: String?, copied: AccountCopyResult?) {
        accountBeingAdded = nil
        if let problem = problem {
            settingsError = problem
            trackError(.config, .writeFailed)
            return
        }
        track(.accountAdded)
        // Paired with its Codex folder only when that folder is there (none is made without Codex on this Mac).
        let discovery = accountDiscovery
        let codexHome = AccountRules.codexHomeAfterAdd(proposal, exists: { discovery.folderExists($0) })
        let account = Account(id: proposal.id, label: proposal.label,
                              colorIndex: AccountRules.nextColorIndex(accounts: config.accounts),
                              claudeDir: proposal.claudeDir, codexHome: codexHome, isDefault: false)
        updateConfig { c in
            guard !c.accounts.contains(where: { $0.id == account.id }) else { return }
            c.accounts.append(account)
            c.profileLabels[account.claudeDir] = account.label
            c.profileColors[account.claudeDir] = account.colorIndex
            // The user typed this name, so Keel never asks about it.
            if !c.confirmedAccountNames.contains(account.id) { c.confirmedAccountNames.append(account.id) }
        }
        newAccountId = account.id
        markProfilesDirty()
        refreshAccountDetails(full: true, forceCodex: true)
        let base: String
        if let result = copied {
            base = AccountCopyReport.sentence(label: account.label, result: result)
            // The toast goes away after a few seconds: keep what failed or was refused where Settings shows it.
            if !result.failedPaths.isEmpty || !result.refused.isEmpty { settingsError = base }
        } else {
            base = AccountText.addedNextSignIn(label: account.label)
        }
        // The toast shows at once. With "Keep every account up to date" on, the global skills sync may link are linked
        // into the new account (links only, on libraryQueue, the one writer of the ledger); the sentence about
        // them follows, with the first message kept in it.
        showToast(base)
        let first = base
        linkGlobalSkills(intoNewAccount: account) { [weak self] extra in
            if !extra.isEmpty { self?.showToast(first + " " + extra) }
        }
    }

    /// The "next steps" card under Add account is closed.
    func dismissNewAccount() {
        newAccountId = nil
    }

    /// A Claude folder Keel found that no account uses yet, added as an account with the name the user
    /// chose on the naming card (the list only; the folder is not touched). Its id is marked confirmed.
    /// - announce: the "Added ... to Keel." toast (off in the setup, whose last screen is the summary).
    @discardableResult
    private func addFoundProfile(dir: String, label: String, announce: Bool = true) -> Bool {
        // Matched as paths ("~/.claude-work/" is "~/.claude-work"), never as text.
        let key = ProfileDiscovery.matchKey(dir)
        guard let profile = profiles.first(where: { ProfileDiscovery.matchKey($0.dir) == key }) else { return false }
        if config.accounts.contains(where: { ProfileDiscovery.matchKey($0.claudeDir) == key }) { return false }
        let discovery = accountDiscovery
        let used = Set(config.accounts.map { $0.id })
        var account = AccountRules.makeAccount(from: profile, home: paths.home, usedIds: used,
                                               codexFolderExists: { discovery.folderExists($0) })
        account.label = label
        let added = account
        updateConfig { c in
            c.accounts.append(added)
            c.profileLabels[added.claudeDir] = added.label
            c.profileColors[added.claudeDir] = added.colorIndex
            if !c.confirmedAccountNames.contains(added.id) { c.confirmedAccountNames.append(added.id) }
            // An account owns the folder now: a "Same as" link it had goes.
            c.linkedFolders = ClaudeFolderLinks.applying(.separate, dir: added.claudeDir, accountId: added.id,
                                                         to: c.linkedFolders)
        }
        refreshAccountDetails(full: true, forceCodex: true)
        let message = AccountText.addedToKeel(label: added.label)
        if announce { showToast(message) }
        // Like Add account: the global skills sync may link are linked into the folder just added, after a snapshot
        // backup (when that fails, a card asks whether to go on).
        backUpFirst(.beforeAddingAccount, doing: "link your skills into \(added.label)", then: { [weak self] in
            self?.linkGlobalSkills(intoNewAccount: added) { [weak self] extra in
                if announce && !extra.isEmpty { self?.showToast(message + " " + extra) }
            }
        })
        return true
    }

    // MARK: - The three choices for a found folder

    /// The Default account (~/.claude), the one a "Same as" folder counts as.
    var linkTargetAccount: Account? { config.accounts.first { $0.isDefault } }

    /// Each "Same as" folder -> the Claude folder of the account it counts as (`ClaudeFolderLinks.targets`). The Now
    /// tab and the menu bar fold such a folder into that account.
    func linkedFolderTargets() -> [String: String] {
        ClaudeFolderLinks.targets(linked: config.linkedFolders, accounts: config.accounts)
    }

    /// What a found folder is now: an account (Separate), linked (Same as) or neither (Ignore).
    func claudeFolderChoice(dir: String) -> ClaudeFolderChoice {
        ClaudeFolderLinks.currentChoice(dir: dir, accounts: config.accounts, linked: config.linkedFolders)
    }

    /// Applies one choice for a Claude folder Keel found (the setup's folders step, or Settings > Found on this Mac).
    /// Only Keel's own list changes: "Separate account" adds the folder as an account (the same path as the naming
    /// card's Save, `addFoundProfile`), "Same as Default" links it to the Default account in `Config.linkedFolders`,
    /// "Ignore" removes such a link. No folder is created, moved or touched. ~/.claude and a folder that already is an
    /// account have no choice here (an account is undone with Remove, behind its confirm card). Returns false when
    /// nothing was done.
    /// - label: the name for a separate account; nil = the folder's name in the list. A name another account has gets
    ///   "2", "3" ... (`AccountRules.uniqueLabel`), so the setup never stops on a clash.
    /// - announce: a toast says what happened (Settings); the setup shows its own summary instead.
    @discardableResult
    func applyClaudeFolderChoice(dir: String, choice: ClaudeFolderChoice, label: String? = nil,
                                 announce: Bool = true) -> Bool {
        guard let main = linkTargetAccount else { return false }
        let key = ProfileDiscovery.matchKey(dir)
        if key == ProfileDiscovery.matchKey(main.claudeDir) || key == ProfileDiscovery.matchKey(paths.defaultClaudeDir) {
            return false
        }
        if config.accounts.contains(where: { ProfileDiscovery.matchKey($0.claudeDir) == key }) { return false }
        let found = profiles.first { ProfileDiscovery.matchKey($0.dir) == key }
        let name = found?.label ?? ProfileDiscovery.defaultLabel(forDir: dir, home: paths.home)
        switch choice {
        case .separate:
            guard let profile = found else { return false }
            let wanted = AccountRules.cleanLabel(label ?? profile.label)
            let base = wanted.isEmpty ? AccountRules.automaticLabel(claudeDir: profile.dir, isDefault: false) : wanted
            return addFoundProfile(dir: profile.dir, label: AccountRules.uniqueLabel(base, accounts: config.accounts),
                                   announce: announce)
        case .sameAsDefault, .ignore:
            let next = ClaudeFolderLinks.applying(choice, dir: dir, accountId: main.id, to: config.linkedFolders)
            if next != config.linkedFolders {
                updateConfig { $0.linkedFolders = next }
                // A pause near a limit holds every folder of one login, and the menu bar shows one badge for it.
                pushSharedClaudeGroups()
                updateMenuBar(now: Date())
            }
            if announce, let text = OnboardingFolders.choiceToast(choice, label: name, defaultLabel: main.label) {
                showToast(text)
            }
            return true
        }
    }

    // MARK: - Naming a setup Keel found

    /// Settings > Found on this Mac > "Add": reads the folder's Claude email for the name chips (on
    /// accountQueue) and opens the naming card. The account is added only when the user saves.
    func requestNameFoundProfile(dir: String) {
        let key = ProfileDiscovery.matchKey(dir)
        guard let profile = profiles.first(where: { ProfileDiscovery.matchKey($0.dir) == key }),
              !config.accounts.contains(where: { ProfileDiscovery.matchKey($0.claudeDir) == key }) else { return }
        // The card is keyed by the folder as the list has it (SetupNaming.foundCard).
        let folder = profile.dir
        let isDefault = key == ProfileDiscovery.matchKey(paths.defaultClaudeDir)
        let reader = identityReader
        accountQueue.async { [weak self] in
            // The email is for the name chips and the "Last signed in as" line: memory only, never logged.
            let identity = reader.identity(forClaudeDir: folder, isDefault: isDefault, force: true)
            let info = FoundSetupInfo(dir: folder, identity: identity)
            DispatchQueue.main.async { self?.showFoundNaming(info) }
        }
    }

    private func showFoundNaming(_ info: FoundSetupInfo) {
        // The folder may have become an account (or gone) while it was being read.
        let key = ProfileDiscovery.matchKey(info.dir)
        guard profiles.contains(where: { ProfileDiscovery.matchKey($0.dir) == key }),
              !config.accounts.contains(where: { ProfileDiscovery.matchKey($0.claudeDir) == key }) else { return }
        namingFound = info
    }

    /// "Save name" on the card of a found folder: adds the account with that name and marks it confirmed.
    func saveFoundName(dir: String, name: String) {
        let clean = AccountRules.cleanLabel(name)
        if clean.isEmpty { return }
        if AccountRules.labelIsTaken(clean, accounts: config.accounts) {
            showToast(AccountText.nameTaken(name: clean))
            return
        }
        if addFoundProfile(dir: dir, label: clean) {
            namingFound = nil
        }
    }

    /// "Cancel" on the card of a found folder: nothing is added.
    func cancelFoundNaming() {
        namingFound = nil
    }
}
