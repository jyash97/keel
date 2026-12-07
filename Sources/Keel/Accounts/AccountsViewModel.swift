// AccountsViewModel.swift
// Layer: Features (view model for everything Accounts draws).
// Thin on purpose, like LibraryViewModel: it reads the accounts state from AppModel, turns it into
// the display models in AccountRows.swift (all the wording is decided here, so the views stay dumb)
// and forwards taps to the AppModel intents in AppModel+Accounts.swift.
//
// Three places use it: the header pill and its dropdown (PanelView), the "restart your editor" card
// (PanelView) and Settings > Accounts (and the account parts of Settings > Advanced). The Now tab reads the
// account colours through NowViewModel.
import Foundation
import Combine
import KeelCore

final class AccountsViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?
    /// The user's shell, looked up once when the panel opens.
    private let shell: ShellKind
    /// The wording and the taps of the "Name this account" card of a folder found on this Mac.
    private let naming: SetupNaming

    /// The one account row that is open in Settings (only one at a time). Memory only: it starts closed
    /// each time the panel is made, and changing it tells SwiftUI to draw again.
    private var expandedId: String? = nil {
        willSet { objectWillChange.send() }
    }

    /// "Found on this Mac" is open. Memory only.
    private var foundOpen = false {
        willSet { objectWillChange.send() }
    }

    init(app: AppModel) {
        self.app = app
        self.shell = app.currentShell()
        self.naming = SetupNaming(app: app)
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Header pill and dropdown

    /// The pill next to "Keel". nil until the accounts have been built (the first moments of a launch).
    var pill: AccountPillModel? {
        guard let active = app.activeAccount else { return nil }
        return AccountPillModel(label: active.label, colorIndex: active.colorIndex)
    }

    var dropdownOpen: Bool { app.accountsDropdownOpen }

    var dropdownRows: [AccountRowModel] {
        let activeId = app.activeAccount?.id
        return app.accounts.map { (account: Account) -> AccountRowModel in
            AccountRowModel(id: account.id, label: account.label, colorIndex: account.colorIndex,
                            isCurrent: account.id == activeId, statusLine: statusLine(for: account),
                            isDefault: account.isDefault)
        }
    }

    func toggleDropdown() { app.toggleAccountsDropdown() }
    func closeDropdown() { app.accountsDropdownOpen = false }
    func switchTo(_ id: String) { app.switchAccount(to: id, source: .header) }
    func openTerminal(_ id: String) { app.openTerminal(forAccount: id) }
    func manageAccounts() { app.openAccountSettings() }
    /// The dropdown's Remove: the list closes, then the same confirm card as Settings > Remove (the list only).
    func removeFromDropdown(_ id: String) {
        app.accountsDropdownOpen = false
        app.requestRemoveAccount(id)
    }

    // MARK: - The editor restart card

    var editorRestart: EditorRestartModel? {
        let editors = app.editorsToRestart
        if editors.isEmpty { return nil }
        let buttons = editors.map { EditorButtonModel(id: $0.bundleId, name: $0.name) }
        return EditorRestartModel(text: AccountText.editorsKeepAccount(names: editors.map { $0.name }), editors: buttons)
    }

    func restartEditor(_ bundleId: String) {
        if let editor = app.editorsToRestart.first(where: { $0.bundleId == bundleId }) {
            app.requestRestartEditor(editor)
        }
    }

    func dismissEditorRestart() { app.dismissEditorRestart() }

    // MARK: - Settings > Accounts

    var settings: AccountsSettingsModel {
        let accounts = app.accounts
        let activeId = app.activeAccount?.id
        let seen = app.report.agents.filter { $0.kind == .codex }.compactMap { $0.codexHome }
        let folders = AccountRules.codexHomeChoices(discovered: app.discoveredCodexHomes, seen: seen,
                                                    accounts: accounts, home: app.paths.home)
        let overrides = app.accountEnvironment.overrides
        let rows = accounts.map { (account: Account) -> AccountSettingsRowModel in
            let codex = codexSignIn(for: account)
            let login = app.claudeLoginState(for: account.id)
            // An account that shares another one's Codex folder shares its sign-in: no button of its own.
            let sharesCodex = AccountRules.codexSharedWith(account, accounts: accounts, home: app.paths.home) != nil
            return AccountSettingsRowModel(
                id: account.id, label: account.label, colorIndex: account.colorIndex,
                isCurrent: account.id == activeId,
                statusLine: statusLine(for: account),
                isExpanded: expandedId == account.id,
                signedInLine: signedInLine(for: account),
                claudeNeedsSignIn: !app.claudeSignedIn(account.id),
                hooksConnected: app.claudeProfile(for: account).isConnected,
                showsCodexSignIn: !sharesCodex && (codex == .notSignedIn || codex == .unknown),
                // The Default account (~/.claude) is never removed from the list.
                canRemove: accounts.count > 1 && !account.isDefault,
                claudeLoginLine: claudeLoginLine(login, account: account, overrides: overrides),
                offersClaudeSignIn: login == .notSignedIn)
        }

        // Settings > Advanced: each account's Codex folder.
        let codexFolders = accounts.map { (account: Account) -> AccountCodexFolderModel in
            var choices = [CodexChoiceModel(id: "", title: AccountText.codexChoiceNone,
                                            isSelected: account.codexHome == nil)]
            for path in folders {
                let others = accounts.filter { $0.id != account.id && $0.codexHome == path }.map { $0.label }
                let title = AccountText.codexChoiceTitle(path: app.accountDisplayPath(path), alsoUsedBy: others)
                choices.append(CodexChoiceModel(id: path, title: title, isSelected: account.codexHome == path))
            }
            let path = account.codexHome.map { app.accountDisplayPath($0) } ?? AccountText.codexNotPaired
            return AccountCodexFolderModel(id: account.id, label: account.label, path: path, choices: choices)
        }

        let found = AccountRules.unlisted(profiles: app.profiles, accounts: accounts).map {
            FoundProfileModel(id: $0.dir, label: $0.label, hooksConnected: $0.isConnected,
                              nameCard: naming.foundCard(forDir: $0.dir))
        }
        var foundTitle: String? = nil
        if !found.isEmpty {
            foundTitle = AccountText.foundTitle(count: found.count)
        }
        // The list stays open while one of its naming cards is up.
        let foundExpanded = foundOpen || found.contains { $0.nameCard != nil }

        var card: NewAccountCardModel? = nil
        if let newId = app.newAccountId, let account = accounts.first(where: { $0.id == newId }) {
            card = NewAccountCardModel(accountId: newId, label: account.label, hasCodex: account.codexHome != nil,
                                       hooksConnected: app.claudeProfile(for: account).isConnected)
        }

        let groups = AccountRules.sharedLoginGroups(accounts: accounts, identities: app.accountIdentities)
        let warnings = groups.map { (group: [Account]) -> SharedLoginWarningModel in
            let fixes = AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: app.claudeVersionOutput).map {
                SharedLoginFixModel(id: $0.id, title: AccountText.signInAgain(label: $0.label))
            }
            return SharedLoginWarningModel(id: group.map { $0.id }.joined(separator: "|"),
                                           text: AccountRules.sharedLoginWarning(labels: group.map { $0.label }),
                                           fixes: fixes)
        }

        let current = app.config.terminalChoice
        let terminalChoices = [
            ChoiceModel(id: TerminalChoice.automatic.rawValue, title: "Automatic", isSelected: current == .automatic),
            ChoiceModel(id: TerminalChoice.terminal.rawValue, title: "Terminal", isSelected: current == .terminal),
            ChoiceModel(id: TerminalChoice.iterm2.rawValue, title: "iTerm2", isSelected: current == .iterm2)
        ]

        // Terminal and iTerm2 are apps too: without the hook they keep the account they started with.
        let appsCaption = AccountText.dockSwitchCaption(terminalsFollow: app.shellHookFollows)

        // Shown in the Add form while an account is being made (folders, then the copy).
        var addingCaption: String? = nil
        if let adding = app.accountBeingAdded { addingCaption = AccountText.adding(name: adding) }

        var versionNote: String? = nil
        if ClaudeLoginRules.needsUpdate(versionOutput: app.claudeVersionOutput) { versionNote = AccountText.claudeVersionNote }

        return AccountsSettingsModel(rows: rows, foundTitle: foundTitle, foundExpanded: foundExpanded, found: found,
                                     newAccount: card, sharedLoginWarnings: warnings,
                                     overrideNote: overrideNote(overrides, accounts: accounts),
                                     versionNote: versionNote,
                                     keepConfigDir: keepConfigDirModel(accounts: accounts),
                                     hook: hookModel, appsFollowSwitch: app.config.appsFollowSwitch,
                                     appsFollowCaption: appsCaption, terminalChoices: terminalChoices,
                                     codexFolders: codexFolders, addingCaption: addingCaption)
    }

    /// The one calm note about variables (or an apiKeyHelper) that make accounts use one sign-in. The first finding
    /// is the sentence; the others are named after it. Never the value.
    private func overrideNote(_ overrides: [CredentialOverride], accounts: [Account]) -> String? {
        guard let first = overrides.first else { return nil }
        let label = first.accountId.flatMap { id in accounts.first(where: { $0.id == id })?.label }
        let more = overrides.dropFirst().map { (item: CredentialOverride) -> String in
            item.name + " (" + item.source + ")"
        }
        return AccountText.credentialOverrideNote(name: first.name, source: first.source,
                                                  accountLabel: first.accountId == nil ? nil : (label ?? first.accountId),
                                                  more: Array(more))
    }

    /// Settings > Advanced: the switch for the default account's CLAUDE_CONFIG_DIR, while it is on or applies.
    private func keepConfigDirModel(accounts: [Account]) -> KeepConfigDirModel? {
        guard let defaultAccount = accounts.first(where: { $0.isDefault }) else { return nil }
        let isOn = app.config.defaultAccountKeepsConfigDir
        let value = (isOn ? app.config.defaultAccountConfigDir : nil) ?? app.accountEnvironment.defaultConfigDir?.value
        guard let text = value, isOn || app.accountEnvironment.defaultConfigDir != nil else { return nil }
        let shown = app.accountDisplayPath(text)
        return KeepConfigDirModel(
            title: "\(defaultAccount.label) keeps your CLAUDE_CONFIG_DIR",
            caption: "On: \(defaultAccount.label) sets CLAUDE_CONFIG_DIR to \(shown), exactly as your own setting does. Off: it clears the variable, which Claude Code treats as a separate sign-in.",
            isOn: isOn)
    }

    /// The open row's line from `claude auth status`: "Signed in", "Not signed in", "Uses an API key (...)".
    private func claudeLoginLine(_ state: ClaudeLoginState, account: Account, overrides: [CredentialOverride]) -> String? {
        switch state {
        case .signedIn: return AccountText.claudeLoginSignedIn
        case .notSignedIn: return AccountText.claudeLoginNotSignedIn
        case .token: return AccountText.claudeLoginToken
        case .unknown: return nil
        case .apiKey:
            // Name what gives the key when the scan found it: this account's apiKeyHelper first, then a variable.
            if overrides.contains(where: { $0.name == "apiKeyHelper" && $0.accountId == account.id }) {
                return AccountText.claudeLoginApiKey(source: "apiKeyHelper")
            }
            let keyNames = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN"]
            let variable = overrides.first(where: { $0.accountId == nil && keyNames.contains($0.name) })?.name
            return AccountText.claudeLoginApiKey(source: variable)
        }
    }

    private var hookModel: ShellHookModel {
        let files = app.shellHookInstaller.targets(for: shell).map { app.accountDisplayPath($0) }
        var word = AccountText.hookWordNotConnected
        var note: String? = nil
        var canToggle = true
        var isOn = false
        switch app.shellHookState {
        case .connected:
            isOn = true
            if app.shellHookFollows {
                word = AccountText.hookWordConnected
            } else {
                // Keel's block is in a file that the current shell does not read (another shell's file).
                word = AccountText.hookWordOtherShell
                note = AccountText.hookNoteOtherShell(shellName: shell == .other ? nil : shell.displayName)
            }
        case .notConnected:
            if app.shellHookFollows {
                // The user followed "Or add this line yourself": it works, and Keel did not write it.
                word = AccountText.hookWordByHand
                isOn = true
                note = AccountText.hookNoteByHand
                canToggle = false
            } else if shell == .other {
                note = AccountError.shellUnsupported.errorDescription
                canToggle = false
            }
        case .damaged(let path):
            word = AccountText.hookWordNeedsLook
            note = AccountError.damagedBlock(app.accountDisplayPath(path)).errorDescription
            canToggle = false
        }
        return ShellHookModel(isOn: isOn, statusWord: word, line: ShellHookRules.displayLine(for: shell),
                              files: files, note: note, canToggle: canToggle)
    }

    // MARK: - How switching works (one text, used in two places)

    /// How switching works, worded from the user's real settings: whether new terminals follow (the shell
    /// hook), and whether Apps opened from the Dock follow. The Add account card shows `summary` in its
    /// list and `detail` under "How switching works"; the account dropdown shows `summary` and has the
    /// detail as its help text.
    var switchingHelp: SwitchingHelpModel {
        let terminalsFollow = app.shellHookFollows
        let dockFollows = app.config.appsFollowSwitch
        let help = AccountText.switchingHelp(terminalsFollow: terminalsFollow, dockFollows: dockFollows)
        // "Turn on" only while the hook is not set up at all: with Keel's lines already in a file the shell does
        // not read, the same toggle would ask to turn it off (Settings > Accounts explains that case).
        return SwitchingHelpModel(summary: help.summary, detail: help.detail,
                                  offersTurnOn: !terminalsFollow && app.shellHookState == .notConnected)
    }

    // MARK: - The Add account card

    /// The card shown after a name was typed in Settings and before anything is created; nil when closed.
    /// The card says one sentence and has one checkbox; the exact lists are built here too and drawn
    /// behind its "Details".
    var addCard: AddAccountCardModel? {
        guard let draft = app.addAccountDraft else { return nil }
        let proposal = draft.proposal
        let folders = AccountText.addFolders(claudePath: app.accountDisplayPath(proposal.claudeDir),
                                             claudeCreated: proposal.createClaudeDir,
                                             codexPath: app.accountDisplayPath(proposal.codexHome),
                                             codexCreated: proposal.createCodexHome)
        let switching = switchingHelp
        let steps = AccountText.addSteps(folders: folders,
                                         history: AccountText.addHistoryNote(sourceLabel: draft.sourceLabel),
                                         switchingSummary: switching.summary)
        let rows = draft.choices.map { (choice: AddAccountCopyChoice) -> AddAccountCopyRowModel in
            var title = choice.row.title
            var note: String? = nil
            switch choice.row {
            case .skills, .commandsAndAgents:
                title = AccountText.copyRowTitle(title, count: choice.count)
            case .instructions:
                break
            case .settings:
                note = AccountText.copySettingsNote(keysLeftOut: draft.settingsKeys)
            }
            return AddAccountCopyRowModel(id: choice.row.rawValue, title: title, note: note, isOn: choice.isOn)
        }
        var skillsLine: String? = nil
        if let summary = draft.globalSkills {
            skillsLine = GlobalSkillsText.addAccountLine(syncOn: summary.syncOn, globalCount: summary.globalCount)
        }
        // The one checkbox speaks for the usual rows only (settings is ticked on its own under Details).
        let usual = draft.choices.filter { $0.row.isOnByDefault }
        let allOn = !usual.isEmpty && usual.allSatisfy { $0.isOn }
        let anyOn = usual.contains { $0.isOn }
        return AddAccountCardModel(
            title: AccountText.addTitle(label: proposal.label),
            sentence: AccountText.addSentence,
            copyLabel: usual.isEmpty ? nil : AccountText.copyAllLabel(source: draft.sourceLabel),
            copyAllOn: allOn,
            copyMixed: anyOn && !allOn,
            steps: steps,
            switching: switching,
            copyHeading: rows.isEmpty ? nil : AccountText.copyHeading(source: draft.sourceLabel),
            copyRows: rows,
            copyOnceNote: rows.isEmpty ? nil : AccountText.copyOnceNote,
            neverCopied: AccountText.neverCopied,
            neverCopiedDetail: AccountText.neverCopiedDetail,
            globalSkillsLine: skillsLine,
            confirmLabel: AccountText.addConfirm,
            isBusy: draft.isBusy)
    }

    /// One row's checkbox (inside Details), or the card's one checkbox (`allRowsId`): every row ticked, or none.
    func toggleAddCopy(_ id: String) {
        if id == AddAccountCardModel.allRowsId {
            app.toggleAddAccountCopyAll()
        } else if let row = AccountCopyRow(rawValue: id) {
            app.toggleAddAccountCopy(row)
        }
    }
    func confirmAddAccount() { app.confirmAddAccount() }
    func cancelAddAccount() { app.cancelAddAccount() }

    // MARK: - Naming a setup Keel found

    func saveFoundName(_ dir: String, name: String) { naming.saveFound(dir: dir, name: name) }
    func cancelFoundNaming() { naming.cancelFound() }

    // MARK: - Words

    /// "Claude signed in · Codex signed in", "Claude not signed in". The Codex part is left out for an
    /// account with no Codex folder of its own (it uses the shared ~/.codex; Advanced shows that).
    private func statusLine(for account: Account) -> String {
        let owner = AccountRules.codexSharedWith(account, accounts: app.accounts, home: app.paths.home)
        return AccountText.statusLine(claudeSignedIn: app.claudeSignedIn(account.id),
                                      codex: codexSignIn(for: account),
                                      limitsOn: app.claudeProfile(for: account).isConnected,
                                      codexSharedWith: owner?.label)
    }

    /// "Signed in as me@work.com \u{00B7} Acme" for the open row, nil when Keel found no Claude login.
    private func signedInLine(for account: Account) -> String? {
        guard let identity = app.accountIdentities[account.id] else { return nil }
        var parts: [String] = []
        if let email = identity.emailAddress {
            parts.append(email)
        } else if let name = identity.displayName {
            parts.append(name)
        }
        if let organization = identity.organizationName, !parts.contains(organization) {
            parts.append(organization)
        }
        if parts.isEmpty { return nil }
        return AccountText.signedInAs(parts)
    }

    private typealias CodexSignIn = AccountText.CodexStatus

    /// The Codex login of an account: the answer of `codex login status` for its own folder.
    private func codexSignIn(for account: Account) -> CodexSignIn {
        if account.codexHome == nil { return .noFolder }
        switch app.codexStates[account.id] {
        case .some(.loggedIn): return .signedIn
        case .some(.notLoggedIn): return .notSignedIn
        case .some(.unknown): return .unknown
        case .none: return .checking
        }
    }

    // MARK: - Settings intents

    /// Opens an account row in place (and closes the one that was open); a second tap closes it. Opening a row asks
    /// Claude Code about that account's login now (off the main thread).
    func toggleExpanded(_ id: String) {
        expandedId = expandedId == id ? nil : id
        if expandedId == id { app.refreshClaudeLogins(forcing: id) }
    }
    /// "Sign in again in <account>" under the shared-login warning.
    func signInAgain(_ id: String) { app.openTerminal(forAccount: id, signInAgain: true) }
    /// Advanced: keep (or stop keeping) the user's own CLAUDE_CONFIG_DIR for the default account.
    func setKeepConfigDir(_ on: Bool) { app.setDefaultAccountKeepsConfigDir(on) }
    /// Opens or closes "Found on this Mac".
    func toggleFound() { foundOpen.toggle() }

    @discardableResult
    func rename(_ id: String, to label: String) -> Bool { app.renameAccount(id, to: label) }
    func setColor(_ id: String, index: Int) { app.setAccountColor(id, index: index) }
    /// An empty path means "None".
    func chooseCodexHome(_ id: String, path: String) { app.setAccountCodexHome(id, path: path.isEmpty ? nil : path) }
    func makeActive(_ id: String) { app.switchAccount(to: id, source: .settings) }
    /// "Sign in to Claude": the terminal opens as this account and prints the folder it really uses; the card
    /// says to type claude, then /login.
    func signInToClaude(_ id: String) { app.openTerminal(forAccount: id, signInToClaude: true) }
    func loginToCodex(_ id: String) { app.openTerminal(forAccount: id, loginToCodex: true) }
    /// "Show limits and status": the old Connect / Disconnect of the Claude hooks (a confirm card first).
    func toggleClaudeHooks(_ id: String) { app.requestToggleClaudeConnection(accountId: id) }
    /// The same for a folder under "Found on this Mac".
    func toggleFoundHooks(_ dir: String) { app.requestToggleClaudeConnection(profileDir: dir) }
    func remove(_ id: String) { app.requestRemoveAccount(id) }
    /// "Add" on a found folder: opens its naming card; the account is added when the name is saved.
    func addFound(_ dir: String) { naming.requestFound(dir: dir) }
    /// True when the confirm card is up, so the form can clear its field.
    func add(name: String) -> Bool { app.requestAddAccount(name: name) }
    func dismissNewAccount() { app.dismissNewAccount() }
    func toggleHook() { app.requestShellHookToggle() }
    func copyHookLine() { app.copyShellHookLine() }
    func setAppsFollowSwitch(_ on: Bool) { app.setAppsFollowSwitch(on) }

    func chooseTerminal(_ id: String) {
        if let choice = TerminalChoice(rawValue: id) { app.setTerminalChoice(choice) }
    }
}
