// AppModel+AddAccount.swift
// Layer: Features. Adding an account: the Add account card (what happens, how switching works, an
// opt-in one-time "Copy from <current account>"), creating the folders after the confirm, and the
// "Name your current setup" card for a folder Keel found. Folders are only ever CREATED, never deleted.
import Foundation
import KeelCore

/// What Keel read about a folder under "Found on this Mac" while its naming card is open: the Claude
/// login (used for the name chips, never saved or shown) and the Codex folder that would pair with it.
/// `codexState` is no longer filled in (the card does not show Codex any more). Memory only.
struct FoundSetupInfo: Equatable {
    var dir: String
    var identity: ClaudeIdentity?
    /// The Codex folder that would pair with it and exists, or nil.
    var codexHome: String?
    /// Not filled in since the naming card became one sentence; kept so the memberwise values stay as they were.
    var codexState: CodexLoginState?

    init(dir: String, identity: ClaudeIdentity?, codexHome: String?, codexState: CodexLoginState? = nil) {
        self.dir = dir
        self.identity = identity
        self.codexHome = codexHome
        self.codexState = codexState
    }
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
        guard let proposal = AccountRules.proposal(name: clean, home: paths.home, accounts: config.accounts,
                                                   exists: { discovery.folderExists($0) }) else {
            return false
        }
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
                                         settingsKeys: settingsKeys, globalSkills: skills)
            }
        }
        return true
    }

    private func showAddAccountCard(proposal: AccountProposal, source: Account?, counts: [AccountCopyRow: Int],
                                    settingsKeys: [String], globalSkills: GlobalSkillsSummary) {
        let rows = AccountCopyPlan.visibleRows(counts: counts)
        // The card's one checkbox ticks and unticks the usual rows together (commands, instructions). The
        // settings row is never part of it and starts off (`isOnByDefault`): settings.json can hold keys and
        // hooks, so it is copied only when ticked on its own under Details.
        let choices = rows.map { (row: AccountCopyRow) -> AddAccountCopyChoice in
            AddAccountCopyChoice(row: row, count: counts[row] ?? 0, isOn: row.isOnByDefault)
        }
        addAccountDraft = AddAccountDraft(proposal: proposal, sourceId: source?.id,
                                          sourceLabel: source?.label ?? "", choices: choices, isBusy: false,
                                          settingsKeys: settingsKeys, globalSkills: globalSkills)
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
        let request = AccountCopyRequest(
            source: AccountCopyFolders(claudeDir: source.claudeDir,
                                       codexHome: source.codexHome ?? paths.defaultCodexDir),
            destination: AccountCopyFolders(claudeDir: draft.proposal.claudeDir, codexHome: draft.proposal.codexHome),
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

    /// Creates the two folders and, only after they exist, runs the copy (all on accountQueue).
    private func createAccount(_ proposal: AccountProposal, copy: AccountCopyRequest?) {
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
        let account = Account(id: proposal.id, label: proposal.label,
                              colorIndex: AccountRules.nextColorIndex(accounts: config.accounts),
                              claudeDir: proposal.claudeDir, codexHome: proposal.codexHome, isDefault: false)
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
    @discardableResult
    private func addFoundProfile(dir: String, label: String) -> Bool {
        guard let profile = profiles.first(where: { $0.dir == dir }) else { return false }
        if config.accounts.contains(where: { $0.claudeDir == dir }) { return false }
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
        }
        refreshAccountDetails(full: true, forceCodex: true)
        let message = AccountText.addedToKeel(label: added.label)
        showToast(message)
        // Like Add account: the global skills sync may link are linked into the folder just added.
        linkGlobalSkills(intoNewAccount: added) { [weak self] extra in
            if !extra.isEmpty { self?.showToast(message + " " + extra) }
        }
        return true
    }

    // MARK: - Naming a setup Keel found

    /// True when Keel, not the user, chose this account's name and the user has not decided it yet.
    func accountNeedsNaming(_ id: String) -> Bool {
        guard let account = config.accounts.first(where: { $0.id == id }) else { return false }
        return AccountRules.needsNaming(account: account, confirmed: config.confirmedAccountNames)
    }

    /// The accounts that still need a name, default account first, then the list order.
    var accountsNeedingName: [Account] {
        AccountRules.accountsNeedingName(accounts: config.accounts, confirmed: config.confirmedAccountNames)
    }

    /// Records that the user has decided this account's name (Save name or Keep) so the card never
    /// comes back. Only the id is saved. Closes the card in Settings when it was open for this account.
    func confirmAccountName(_ id: String) {
        namingLater.remove(id)
        if namingOpenId == id { namingOpenId = nil }
        updateConfig { c in
            if !c.confirmedAccountNames.contains(id) { c.confirmedAccountNames.append(id) }
        }
    }

    /// "Save name" on the card. It goes through `renameAccount`, so the cleaning, the 24-character cut,
    /// the duplicate check and the rewrite of the active-account files (KEEL_ACCOUNT) all apply. A name
    /// that is refused leaves the card open (renameAccount says why in a toast). Only the label
    /// changes: the id and the folders stay as they are.
    func saveAccountName(_ id: String, name: String) {
        guard config.accounts.contains(where: { $0.id == id }) else { return }
        if AccountRules.cleanLabel(name).isEmpty { return }
        guard renameAccount(id, to: name) else { return }
        confirmAccountName(id)
        let saved = config.accounts.first(where: { $0.id == id })?.label ?? AccountRules.cleanLabel(name)
        showToast(AccountText.savedSetupName(name: saved))
    }

    /// `Keep "Default"` on the card: the name stays and the card never comes back.
    func keepAccountName(_ id: String) {
        confirmAccountName(id)
    }

    /// "Later": hides the card until the next launch (memory only).
    func postponeAccountName(_ id: String) {
        namingLater.insert(id)
        if namingOpenId == id { namingOpenId = nil }
    }

    /// Settings > "Name it": opens the card under that account.
    func openAccountNaming(_ id: String) {
        guard accountNeedsNaming(id) else { return }
        namingFound = nil
        namingOpenId = id
    }

    /// Settings > Found on this Mac > "Add": reads what the folder holds (its Claude email for the name
    /// chips, its Codex folder; on accountQueue) and opens the naming card. The account is added only when
    /// the user saves.
    func requestNameFoundProfile(dir: String) {
        guard profiles.contains(where: { $0.dir == dir }),
              !config.accounts.contains(where: { $0.claudeDir == dir }) else { return }
        let reader = identityReader
        let discovery = accountDiscovery
        let home = paths.home
        accountQueue.async { [weak self] in
            let identity = reader.identity(forClaudeDir: dir, isDefault: dir == home + "/.claude", force: true)
            var codexHome: String? = nil
            if let paired = AccountRules.pairedCodexHome(forClaudeDir: dir, home: home,
                                                         folderExists: { discovery.folderExists($0) }),
               discovery.folderExists(paired) {
                codexHome = paired
            }
            let info = FoundSetupInfo(dir: dir, identity: identity, codexHome: codexHome)
            DispatchQueue.main.async { self?.showFoundNaming(info) }
        }
    }

    private func showFoundNaming(_ info: FoundSetupInfo) {
        // The folder may have become an account (or gone) while it was being read.
        guard profiles.contains(where: { $0.dir == info.dir }),
              !config.accounts.contains(where: { $0.claudeDir == info.dir }) else { return }
        namingOpenId = nil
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
