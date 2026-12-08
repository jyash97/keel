// AppModel+AccountDetails.swift
// Layer: Features. Changing and removing accounts (name, colour, Codex pairing, terminal), counting an account as
// part of another one (one Claude login is one account), Connect / Disconnect of the Claude hooks per account (its
// own folder and the folders that are part of it), the editor restart card, and reading what each account is logged
// in to (the email from `.claude.json`, `codex login status` on its own queue). ~/.claude's account is named from that
// login while Keel chose its name (`AccountRules.loginRename`).
import Foundation
import KeelCore

extension AppModel {

    // MARK: - Changing accounts

    /// Renames an account (Settings; saved when the field loses focus). Returns false and says why
    /// when the name is empty or another account already has it, so the field can go back.
    @discardableResult
    func renameAccount(_ id: String, to label: String) -> Bool {
        guard let account = config.accounts.first(where: { $0.id == id }) else { return false }
        let clean = AccountRules.cleanLabel(label)
        if clean.isEmpty { return false }
        if clean == account.label { return true }
        if AccountRules.labelIsTaken(clean, accounts: config.accounts, exceptId: id) {
            showToast(AccountText.nameTaken(name: clean))
            return false
        }
        updateConfig { c in
            guard let index = c.accounts.firstIndex(where: { $0.id == id }) else { return }
            c.accounts[index].label = clean
            // The Now tab and the menu bar read the profile names; keep them the same.
            c.profileLabels[c.accounts[index].claudeDir] = clean
            // A name the user typed is a name the user chose: Keel never asks about it.
            if !c.confirmedAccountNames.contains(id) { c.confirmedAccountNames.append(id) }
        }
        updateMenuBar(now: Date())
        if config.activeAccount?.id == id { reapplyActiveAccount() }   // KEEL_ACCOUNT carries the name
        return true
    }

    func setAccountColor(_ id: String, index: Int) {
        let color = min(max(index, 0), 2)
        updateConfig { c in
            guard let position = c.accounts.firstIndex(where: { $0.id == id }) else { return }
            c.accounts[position].colorIndex = color
            c.profileColors[c.accounts[position].claudeDir] = color
        }
        // The menu bar badge is filled with the account's colour: redraw it now, as the pill and the rows are.
        updateMenuBar(now: Date())
    }

    /// Chooses the Codex folder that goes with an account (nil = no pairing: CODEX_HOME is cleared, so Codex uses ~/.codex).
    func setAccountCodexHome(_ id: String, path: String?) {
        if let path = path, !path.hasPrefix("/") { return }
        updateConfig { c in
            guard let index = c.accounts.firstIndex(where: { $0.id == id }) else { return }
            c.accounts[index].codexHome = path
        }
        if config.activeAccount?.id == id { reapplyActiveAccount() }
        refreshSoon()
        refreshAccountDetails(full: false, forceCodex: true)
    }

    func setTerminalChoice(_ choice: TerminalChoice) {
        updateConfig { $0.terminalChoice = choice }
    }

    // MARK: - Remove an account

    /// Settings > Remove: removes the account from Keel's list only, after a confirm card.
    func requestRemoveAccount(_ id: String) {
        guard let account = config.accounts.first(where: { $0.id == id }) else { return }
        let name = AccountText.displayName(account)
        // ~/.claude is Claude Code's own folder: its account always stays in Keel's list.
        if account.isDefault {
            showToast(AccountText.defaultStays(label: name))
            return
        }
        if config.accounts.count <= 1 {
            showToast(AccountText.keepAtLeastOne(label: name))
            return
        }
        requestConfirm(ConfirmRequest(
            title: AccountText.removeTitle(label: name),
            message: AccountText.removeMessage,
            details: ConfirmCard.folded(removeAccountDetails(account)),
            confirmLabel: AccountText.removeConfirm,
            onConfirm: { [weak self] in self?.removeAccount(id) }))
    }

    /// The lines of the Remove card (Settings, and the setup's folders step when an account is set to Ignore): what
    /// stays, and the account Keel switches to when it is the active one.
    func removeAccountDetails(_ account: Account) -> [String] {
        var switchesTo: String? = nil
        if config.activeAccount?.id == account.id {
            let rest = config.accounts.filter { $0.id != account.id }
            switchesTo = AccountRules.active(accounts: rest, activeId: nil).map { AccountText.displayName($0) }
        }
        return AccountText.removeDetails(label: AccountText.displayName(account),
                                         claudePath: accountDisplayPath(account.claudeDir),
                                         codexPath: account.codexHome.map { accountDisplayPath($0) },
                                         switchesTo: switchesTo,
                                         limitsOn: claudeProfile(for: account).isConnected,
                                         partsCount: max(claudeFolders(of: account).count - 1, 0))
    }

    // MARK: - One login, one account

    /// "Count Personal as part of Default" (the shared-login warning in Settings): a confirm card first. (The setup's
    /// folders step does the same through `confirmOnboardingAccountChanges`.) Only Keel's list changes: the account
    /// leaves the list and its folder counts as part of the account that keeps the login (`AccountRules.partOfSuggestions`). Its folder, sign-in
    /// and settings are not touched. ~/.claude's account is never counted as part of another.
    func requestCountAsPartOf(accountId: String) {
        guard let merge = partOfSuggestions().first(where: { $0.account.id == accountId }) else { return }
        let name = AccountText.displayName(merge.account)
        let into = AccountText.displayName(merge.into)
        let switches = config.activeAccount?.id == accountId
        requestConfirm(ConfirmRequest(
            title: AccountText.countAsPartOfTitle(label: name, into: into),
            message: AccountText.countAsPartOfMessage(label: name, into: into),
            details: AccountText.countAsPartOfDetails(label: name, into: into,
                                                      claudePath: accountDisplayPath(merge.account.claudeDir),
                                                      switches: switches),
            confirmLabel: AccountText.countAsPartOfConfirm,
            onConfirm: { [weak self] in self?.removeAccount(accountId, partOf: merge.into.id) }))
    }

    /// Takes an account out of Keel's list (no folder or sign-in is touched). Only after a confirm card: Settings'
    /// Remove and "Count ... as part of ...", or the setup's folders step (`confirmOnboardingAccountChanges`).
    /// - partOf: the account its folder now counts as ("Count ... as part of ..."); nil for Remove.
    func removeAccount(_ id: String, partOf intoId: String? = nil) {
        guard let account = config.accounts.first(where: { $0.id == id }), config.accounts.count > 1,
              !account.isDefault else { return }
        let into = intoId.flatMap { target in config.accounts.first { $0.id == target && $0.id != id } }
        if intoId != nil && into == nil { return }
        let wasActive = config.activeAccount?.id == id
        if into == nil { track(.accountRemoved) }
        updateConfig { c in
            c.accounts.removeAll { $0.id == id }
            c.confirmedAccountNames.removeAll { $0 == id }
            if let target = into {
                // Counted as part of another account: the folders that were part of it go with it.
                c.linkedFolders = c.linkedFolders.mapValues { $0 == id ? target.id : $0 }
            } else {
                // Removed: the folders that were part of it are no one's now. Their links go, so they are "not chosen"
                // again (and an account added later with the same id does not take them over unasked).
                c.linkedFolders = c.linkedFolders.filter { $0.value != id }
            }
            if let target = into {
                let lists = FolderRoles.applying(.partOf, dir: account.claudeDir, accountId: target.id,
                                                 linked: c.linkedFolders, ignored: c.ignoredFolders)
                c.linkedFolders = lists.linked
                c.ignoredFolders = lists.ignored
            }
            if wasActive {
                c.activeAccountId = into?.id ?? AccountRules.active(accounts: c.accounts, activeId: nil)?.id
            }
        }
        accountIdentities.removeValue(forKey: id)
        codexStates.removeValue(forKey: id)
        claudeAuthStates.removeValue(forKey: id)
        claudeLoginFiles.removeValue(forKey: id)
        lastClaudeAuthCheck.removeValue(forKey: id)
        if newAccountId == id { newAccountId = nil }
        updateMenuBar(now: Date())
        if wasActive, let next = config.activeAccount {
            // A restart card from an earlier switch names an account that is gone now.
            editorsToRestart = []
            refreshSoon()
            // Like a switch: when the files cannot be written, the removed account's files are written back, so new
            // terminals keep one known account, and the message says which (it replaces the toast below). With the
            // shell hook off new terminals never read the files: Settings shows the problem and the toast stays.
            applyAccountToDisk(next, restoring: account) { [weak self] result in
                guard let self = self else { return }
                if let problem = result.problem { self.settingsError = problem }
                guard result.filesError != nil else { return }
                self.trackError(.config, .writeFailed)
                guard self.shellHookFollows else { return }
                let sentence = result.restored
                    ? AccountText.switchFailedRestored(target: AccountText.displayName(next),
                                                       previous: AccountText.displayName(account))
                    : AccountText.switchFailedUnwritten(target: AccountText.displayName(next))
                self.showToast(sentence, isError: true)
            }
        }
        let name = AccountText.displayName(account)
        if let target = into {
            showToast(AccountText.countedAsPartOf(label: name, into: AccountText.displayName(target)))
        } else if wasActive, let next = config.activeAccount {
            showToast(AccountText.removed(label: name, nowUsing: AccountText.displayName(next)))
        } else {
            showToast(AccountText.removed(label: name, nowUsing: nil))
        }
        markProfilesDirty()
    }

    // MARK: - Claude hooks per account (Connect / Disconnect of settings.json)

    /// The Claude profiles of an account: its own folder first, then the folders that are part of it (each one Keel has
    /// listed; a part that is gone from disk is left out).
    func claudeProfiles(of account: Account) -> [ClaudeProfile] {
        let parts = claudeFolders(of: account).dropFirst().compactMap { (dir: String) -> ClaudeProfile? in
            let key = ProfileDiscovery.matchKey(dir)
            return profiles.first { ProfileDiscovery.matchKey($0.dir) == key }
        }
        return [claudeProfile(for: account)] + parts
    }

    /// "Show limits and status" is on for an account: for its own folder and every folder that is part of it (a part
    /// without Keel's status line sends no limits and no "needs you").
    func limitsOn(for account: Account) -> Bool {
        claudeProfiles(of: account).allSatisfy { $0.isConnected }
    }

    /// The old per-profile Connect / Disconnect, now reached from an account's row. A confirm card first, as before;
    /// the work itself is `connectProfile` / `disconnectProfile`. One login is one account, so the switch covers the
    /// folders that are part of the account too: on connects every folder that is not on yet, off disconnects them all,
    /// and the card lists each settings.json.
    func requestToggleClaudeConnection(accountId: String) {
        guard let account = config.accounts.first(where: { $0.id == accountId }) else { return }
        let all = claudeProfiles(of: account)
        guard all.count > 1 else {
            requestToggleClaudeConnection(profile: claudeProfile(for: account))
            return
        }
        let name = AccountText.displayName(account)
        if all.allSatisfy({ $0.isConnected }) {
            let files = all.map { accountDisplayPath($0.dir) + "/settings.json" }.joined(separator: ", ")
            requestConfirm(ConfirmRequest(
                title: AccountText.disconnectClaudeTitle(label: name),
                message: AccountText.disconnectClaudeMessage(label: name),
                details: ConfirmCard.folded(AccountText.disconnectClaudeDetails(file: files)),
                confirmLabel: AccountText.turnOff,
                onConfirm: { [weak self] in
                    for profile in all { self?.disconnectProfile(profile) }
                }))
        } else {
            let todo = all.filter { !$0.isConnected }
            let files = todo.map { accountDisplayPath($0.dir) + "/settings.json" }.joined(separator: ", ")
            requestConfirm(ConfirmRequest(
                title: AccountText.connectClaudeTitle(label: name),
                message: AccountText.connectClaudeMessage(label: name),
                details: ConfirmCard.folded(AccountText.connectClaudeDetails(file: files)),
                confirmLabel: AccountText.turnOn,
                onConfirm: { [weak self] in
                    // One toast, for the first folder; the others are the same account.
                    for (index, profile) in todo.enumerated() { self?.connectProfile(profile, toast: index == 0) }
                },
                shownEvent: .accountConnectShown(.claude)))
        }
    }

    /// The same for a folder under "Found on this Mac" that no account uses (a connected profile
    /// whose account was removed can be disconnected without adding it back first).
    func requestToggleClaudeConnection(profileDir: String) {
        guard let profile = profiles.first(where: { $0.dir == profileDir }) else { return }
        requestToggleClaudeConnection(profile: profile)
    }

    func requestToggleClaudeConnection(profile: ClaudeProfile) {
        let file = accountDisplayPath(profile.dir) + "/settings.json"
        let name = folderDisplayName(profile.dir)
        if profile.isConnected {
            requestConfirm(ConfirmRequest(
                title: AccountText.disconnectClaudeTitle(label: name),
                message: AccountText.disconnectClaudeMessage(label: name),
                details: ConfirmCard.folded(AccountText.disconnectClaudeDetails(file: file)),
                confirmLabel: AccountText.turnOff,
                onConfirm: { [weak self] in self?.disconnectProfile(profile) }))
        } else {
            requestConfirm(ConfirmRequest(
                title: AccountText.connectClaudeTitle(label: name),
                message: AccountText.connectClaudeMessage(label: name),
                details: ConfirmCard.folded(AccountText.connectClaudeDetails(file: file)),
                confirmLabel: AccountText.turnOn,
                onConfirm: { [weak self] in self?.connectProfile(profile) },
                shownEvent: .accountConnectShown(.claude)))
        }
    }

    /// The "Turn on" button next to a hint about Show limits and status (Now tab, Settings > Limits): the same
    /// confirm card as the switch in the account's row. With a folder, only that folder: one Keel has not listed yet
    /// (an account's folder in its first moments) is turned on as it is, never another folder in its place; a folder
    /// that belongs to no account is left alone. Without a folder it takes the current account's, or else the first
    /// Claude folder that is not on yet. Does nothing when everything is already on.
    func requestTurnOnLimitsAndStatus(profileDir: String? = nil) {
        if let dir = profileDir {
            let key = ProfileDiscovery.matchKey(dir)
            if let profile = profiles.first(where: { ProfileDiscovery.matchKey($0.dir) == key }) {
                if !profile.isConnected { requestToggleClaudeConnection(profile: profile) }
            } else if let owner = owningAccount(ofClaudeFolder: dir) {
                let folder = ProfileDiscovery.normalize(dir)
                requestToggleClaudeConnection(profile: ClaudeProfile(
                    dir: folder, label: folderDisplayName(folder), colorIndex: owner.colorIndex, isConnected: false,
                    isDefault: key == ProfileDiscovery.matchKey(paths.defaultClaudeDir)))
            }
            return
        }
        if let account = config.activeAccount, !limitsOn(for: account) {
            requestToggleClaudeConnection(accountId: account.id)
            return
        }
        // Only a folder that belongs to an account: an ignored folder, or one nobody chose for, is left alone.
        if let profile = profiles.first(where: { !$0.isConnected && owningAccount(ofClaudeFolder: $0.dir) != nil }) {
            requestToggleClaudeConnection(profile: profile)
        }
    }

    // MARK: - Editors that keep their account until restarted

    /// "Restart Cursor": asks first, then quits it gracefully and opens it again. Quitting the editor ends the agent
    /// sessions running inside it (its terminals and its Claude Code or Codex extension), so the card names them and
    /// is drawn as destructive then: Return does not confirm it, Esc and Cancel keep the editor running.
    func requestRestartEditor(_ editor: EditorApp) {
        let name = config.activeAccount.map { AccountText.displayName($0) } ?? AccountText.theActiveAccount
        let inside = sessions.filter { $0.kind.isAgent && AccountText.runsInside(editor: editor, host: $0.host) }
        let names = inside.map { AccountText.editorSessionName(agent: $0.kind.label, folder: $0.cwd) }
        requestConfirm(ConfirmRequest(
            title: AccountText.restartEditorTitle(name: editor.name),
            message: AccountText.restartEditorMessage(name: editor.name, account: name, sessions: names),
            details: ConfirmCard.folded(AccountText.restartEditorDetails),
            confirmLabel: AccountText.restartEditorConfirm(name: editor.name),
            onConfirm: { [weak self] in self?.restartEditor(editor) },
            isDestructive: !names.isEmpty, cancelIsDefault: !names.isEmpty))
    }

    private func restartEditor(_ editor: EditorApp) {
        platform.restartEditor(editor) { [weak self] ok in
            guard let self = self else { return }
            if ok {
                self.editorsToRestart.removeAll { $0.bundleId == editor.bundleId }
                self.showToast(AccountText.editorReopened(name: editor.name))
            } else {
                self.showToast(AccountText.editorDidNotQuit(name: editor.name), isError: true)
            }
        }
    }

    func dismissEditorRestart() {
        editorsToRestart = []
    }

    // MARK: - ~/.claude named from its login

    /// Names ~/.claude's account from its login (the organisation, else "Personal") while Keel chose its name: it was
    /// never renamed by the person and is still "Default", "Personal" or "Claude" (`AccountRules.loginRename`). The word
    /// "Default" never shows. Keel's own files follow (KEEL_ACCOUNT carries the name); no folder of the person's changes.
    func nameMainAccountFromLogin() {
        guard let main = mainAccount else { return }
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        guard let name = AccountRules.loginRename(for: main, identity: identities[main.id], accounts: config.accounts,
                                                  confirmed: config.confirmedAccountNames) else { return }
        updateConfig { c in
            guard let index = c.accounts.firstIndex(where: { $0.id == main.id }) else { return }
            c.accounts[index].label = name
            // The Now tab and the menu bar read the profile names; keep them the same (not marked as confirmed: the
            // person did not choose it, so a later login can still name it).
            c.profileLabels[c.accounts[index].claudeDir] = name
        }
        updateMenuBar(now: Date())
        if config.activeAccount?.id == main.id { reapplyActiveAccount() }
    }

    // MARK: - What each account is logged in to

    /// Reads the Claude email of every account (a stat each, cached) and, at most once a minute (15 s
    /// while Settings is open), asks Codex whether each Codex folder is logged in. The email, the
    /// shell hook and the Codex folders are read on `accountQueue` (one refresh at a time, ordered
    /// with Connect and Disconnect); `codex login status` runs on `accountCheckQueue`, so a slow
    /// `codex` can never hold up a switch.
    /// - full: also look at the shell hook and the Codex folders on disk (when the panel opens).
    /// - forceCodex: run `codex login status` now (after a pairing change or a new account).
    func refreshAccountDetails(full: Bool = false, forceCodex: Bool = false) {
        let list = config.accounts
        if list.isEmpty { return }
        let now = Date()
        refreshCodexStates(for: list, now: now, force: forceCodex)
        // `claude --version` once per launch, then `claude auth status` on its schedule (see below).
        scheduleClaudeLoginChecks(now: now)
        // Credential variables, apiKeyHelper and the user's own CLAUDE_CONFIG_DIR: when Settings opens, and once
        // before that, so the "not signed in" lines know whether a key stands in for a sign-in (SignInRules).
        if full || !accountEnvironmentScanned { scanAccountEnvironment() }
        if accountRefreshBusy { return }
        if !full && !forceCodex && now.timeIntervalSince(lastAccountRefresh) < 5 { return }
        lastAccountRefresh = now
        accountRefreshBusy = true

        let reader = identityReader
        let installer = shellHookInstaller
        let discovery = accountDiscovery
        let shell = currentShell()
        let home = paths.home
        let keep = config.defaultConfigDirToKeep
        accountQueue.async { [weak self] in
            var identities: [String: ClaudeIdentity] = [:]
            var loginFiles: [String: Bool] = [:]
            for account in list {
                // `full` (the panel or Settings was just opened) reads a changed file at once; the
                // periodic look while the panel is open reads one at most once a minute.
                if let found = reader.identity(forClaudeDir: account.claudeDir, isDefault: account.isDefault,
                                               force: full) {
                    identities[account.id] = found
                }
                // Whether Claude Code was ever run there: a stat of each `.claude.json` it may read, nothing opened.
                let files = SignInRules.loginFiles(for: account, home: home, keepDefaultConfigDir: keep)
                loginFiles[account.id] = files.contains { FileManager.default.fileExists(atPath: $0) }
            }
            var hook: ShellHookState? = nil
            var follows: Bool? = nil
            var codexFolders: [String]? = nil
            if full {
                hook = installer.state()
                follows = installer.follows(shell: shell)
                codexFolders = discovery.codexFolders()
            }
            let foundIdentities = identities
            let foundLoginFiles = loginFiles
            let foundHook = hook
            let foundFollows = follows
            let foundFolders = codexFolders
            DispatchQueue.main.async {
                self?.applyAccountDetails(identities: foundIdentities, loginFiles: foundLoginFiles, hook: foundHook,
                                          follows: foundFollows, codexFolders: foundFolders)
            }
        }
    }

    /// When Claude Code is asked about each login without anyone opening a row (the asking itself is
    /// `refreshClaudeLogins` in AppModel+AccountLogin; opening a row asks at once through `forcing:`):
    ///   - first `claude --version` alone, once per launch, so the rules below know the version;
    ///   - then only on Claude Code 2.1.317 or later (`ClaudeLoginRules.timedChecksAllowed`): older versions could
    ///     exit `claude auth status` before a slow token refresh was saved, which signed the folder out, so they are
    ///     asked only when a row is opened;
    ///   - an account is due when it was never asked in this run (or was reset: a Keel sign-in terminal, a new email in
    ///     `.claude.json`) or its last answer is 30 minutes old;
    ///   - an account with a Claude session running is held back (`ClaudeLoginRules.heldBack`): Keel does not refresh a
    ///     sign-in while a session of that account may be refreshing it too.
    private func scheduleClaudeLoginChecks(now: Date) {
        if !claudeVersionRead {
            readClaudeVersion()
            return
        }
        guard !claudeAuthBusy, ClaudeLoginRules.timedChecksAllowed(versionOutput: claudeVersionOutput) else { return }
        let running = sessions.filter { $0.kind == .claudeCode }.map { $0.configDir }
        let busy = ClaudeLoginRules.busyAccountIds(claudeSessionDirs: running, accounts: config.accounts,
                                                   defaultClaudeDir: paths.defaultClaudeDir)
        var anyDue = false
        for account in config.accounts {
            guard ClaudeLoginRules.isDue(lastAsked: lastClaudeAuthCheck[account.id], now: now, force: false) else { continue }
            if busy.contains(account.id) {
                lastClaudeAuthCheck[account.id] = ClaudeLoginRules.heldBack(now: now)
            } else {
                anyDue = true
            }
        }
        if anyDue { refreshClaudeLogins(now: now) }
    }

    /// `claude --version` on `accountCheckQueue`, once per launch (again after Update Claude Code).
    private func readClaudeVersion() {
        claudeVersionRead = true
        let checker = claudeLogin
        accountCheckQueue.async { [weak self] in
            let version = checker.versionOutput()
            DispatchQueue.main.async {
                guard let self = self else { return }
                if version != self.claudeVersionOutput { self.claudeVersionOutput = version }
            }
        }
    }

    /// The Claude login of every account, read once soon after launch even while the panel stays closed (the
    /// periodic refresh above runs only while it is open; `apply` asks every tick until it is done): ~/.claude's
    /// account is named from its login, and the shared-login warning and the setup's folders step need it
    /// (`accountIdentitiesLoaded`). No usage number waits for it. Only `.claude.json` (cached by size and date), no
    /// `codex` process. Read with one account too: that account's name comes from its login.
    func loadAccountIdentitiesIfNeeded() {
        if accountIdentitiesLoaded || accountRefreshBusy { return }
        let list = config.accounts
        if list.isEmpty { return }
        accountRefreshBusy = true
        let reader = identityReader
        let home = paths.home
        let keep = config.defaultConfigDirToKeep
        accountQueue.async { [weak self] in
            var identities: [String: ClaudeIdentity] = [:]
            var loginFiles: [String: Bool] = [:]
            for account in list {
                if let found = reader.identity(forClaudeDir: account.claudeDir, isDefault: account.isDefault) {
                    identities[account.id] = found
                }
                // The menu bar's "not signed in" line needs it before the panel first opens (a stat, nothing opened).
                let files = SignInRules.loginFiles(for: account, home: home, keepDefaultConfigDir: keep)
                loginFiles[account.id] = files.contains { FileManager.default.fileExists(atPath: $0) }
            }
            let foundIdentities = identities
            let foundLoginFiles = loginFiles
            DispatchQueue.main.async {
                self?.applyAccountDetails(identities: foundIdentities, loginFiles: foundLoginFiles, hook: nil,
                                          follows: nil, codexFolders: nil)
            }
        }
    }

    /// `codex login status` for every paired folder, on its own queue. Started when `force` is set or
    /// the interval has passed; one round at a time (a request that arrives meanwhile is kept for the
    /// next periodic refresh).
    private func refreshCodexStates(for list: [Account], now: Date, force: Bool) {
        if codexCheckBusy {
            if force { lastCodexCheck = Date.distantPast }
            return
        }
        let interval: TimeInterval = showingSettings ? 15 : 60
        if !force && now.timeIntervalSince(lastCodexCheck) < interval { return }
        lastCodexCheck = now
        codexCheckBusy = true
        let checker = codexLogin
        accountCheckQueue.async { [weak self] in
            var states: [String: CodexLoginState] = [:]
            for account in list {
                if let home = account.codexHome { states[account.id] = checker.check(codexHome: home) }
            }
            let finished = states
            DispatchQueue.main.async { self?.applyCodexStates(finished) }
        }
    }

    private func applyCodexStates(_ states: [String: CodexLoginState]) {
        codexCheckBusy = false
        let ids = Set(config.accounts.map { $0.id })
        var merged = codexStates.filter { ids.contains($0.key) }
        for (key, value) in states where ids.contains(key) { merged[key] = value }
        // An account with no Codex folder has no Codex state.
        for account in config.accounts where account.codexHome == nil { merged.removeValue(forKey: account.id) }
        if merged != codexStates { codexStates = merged }
    }

    private func applyAccountDetails(identities: [String: ClaudeIdentity], loginFiles: [String: Bool],
                                     hook: ShellHookState?, follows: Bool?, codexFolders: [String]?) {
        accountRefreshBusy = false
        let ids = Set(config.accounts.map { $0.id })
        let keptFiles = loginFiles.filter { ids.contains($0.key) }
        if keptFiles != claudeLoginFiles { claudeLoginFiles = keptFiles }
        let keptIdentities = identities.filter { ids.contains($0.key) }
        if keptIdentities != accountIdentities {
            // A login that changed (a new email, or one that appeared or went) is checked with Claude Code again soon.
            for id in ids where keptIdentities[id] != accountIdentities[id] { lastClaudeAuthCheck[id] = nil }
            accountIdentities = keptIdentities
        }
        accountIdentitiesLoaded = true
        // ~/.claude's account is named from its login while Keel chose its name. (The setup's folders step reads the
        // logins too, to tick "Part of" for accounts that seem to share one: it waits for this, see
        // `startNewSetupStepsIfDue`.)
        nameMainAccountFromLogin()
        if let hook = hook, hook != shellHookState { shellHookState = hook }
        if let follows = follows, follows != shellHookFollows { shellHookFollows = follows }
        if hook != nil && follows != nil && !shellHookChecked { shellHookChecked = true }
        if let folders = codexFolders, folders != discoveredCodexHomes { discoveredCodexHomes = folders }
    }
}
