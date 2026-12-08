// AccountsViewModel.swift
// Layer: Features (view model for everything Accounts draws).
// Thin on purpose, like LibraryViewModel: it reads the accounts state from AppModel, turns it into
// the display models in AccountRows.swift (all the wording is decided here, so the views stay dumb)
// and forwards taps to the AppModel intents in AppModel+Accounts.swift.
//
// Three places use it: the header pill and its dropdown (PanelView), the "restart your editor" card
// (PanelView) and Settings > Accounts (and the account parts of Settings > Advanced). The Now tab reads the
// account colours through NowViewModel.
//
// One account: no pill, no dropdown, no "Current", no colour dots, no terminals switch (`AppModel.showsAccountUI`).
// Every name is `AccountText.displayName`, so ~/.claude never shows as "Default".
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

    /// The pill next to "Keel". nil while there is one account (nothing to switch to) and until the accounts have been
    /// built (the first moments of a launch).
    var pill: AccountPillModel? {
        guard app.showsAccountUI, let active = app.activeAccount else { return nil }
        return AccountPillModel(label: AccountText.displayName(active), colorIndex: active.colorIndex)
    }

    var dropdownOpen: Bool { app.accountsDropdownOpen && app.showsAccountUI }

    var dropdownRows: [AccountRowModel] {
        let activeId = app.activeAccount?.id
        return app.accounts.map { (account: Account) -> AccountRowModel in
            let label = AccountText.displayName(account)
            // A sign-in Keel KNOWS is missing gets its own warn line with Sign in (never a guess: AppModel+SignInState);
            // the quiet line then leaves those words out, so nothing is said twice or two ways.
            let claudeOut = app.claudeSignedOut(account)
            let codexOut = app.codexSignedOut(account)
            var signIns: [AccountRowSignInModel] = []
            if claudeOut {
                signIns.append(AccountRowSignInModel(id: "claude", text: SignInText.claudeRow,
                                                     help: SignInText.rowHelp(label: label, codex: false), codex: false))
            }
            if codexOut {
                signIns.append(AccountRowSignInModel(id: "codex", text: SignInText.codexRow,
                                                     help: SignInText.rowHelp(label: label, codex: true), codex: true))
            }
            let line = SignInText.statusWithoutSignIn(statusLine(for: account), claude: claudeOut, codex: codexOut)
            return AccountRowModel(id: account.id, label: label, colorIndex: account.colorIndex,
                                   isCurrent: account.id == activeId, statusLine: line,
                                   isDefault: account.isDefault, signIns: signIns)
        }
    }

    func toggleDropdown() { app.toggleAccountsDropdown() }
    func closeDropdown() { app.accountsDropdownOpen = false }
    func switchTo(_ id: String) { app.switchAccount(to: id, source: .header) }
    func openTerminal(_ id: String) { app.openTerminal(forAccount: id) }
    /// The setup line on the clipboard, for a terminal Keel cannot open (Warp, Ghostty and others).
    func copyTerminalCommand(_ id: String) { app.copyTerminalCommand(forAccount: id) }
    /// A row's "Claude not signed in" / "Codex not signed in" line: the list closes and a terminal opens as that account
    /// and starts the sign-in (the same path as Settings, with its guards).
    func signIn(_ id: String, codex: Bool) {
        app.accountsDropdownOpen = false
        app.startSignIn(forAccount: id, codex: codex)
    }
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
        return EditorRestartModel(text: AccountText.editorsKeepAccount(names: editors.map { $0.name },
                                                                      terminalsFollow: app.shellHookFollows),
                                  editors: buttons)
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
        // While this Claude Code keeps one sign-in for every folder, a sign-in here would sign the others out: the
        // row offers no Sign in (the version note says to update).
        let needsUpdate = ClaudeLoginRules.needsUpdate(versionOutput: app.claudeVersionOutput)
        let several = app.showsAccountUI
        // `.claude.json` names who signed in last; `claude auth status` (when it answered) corrects it.
        let identities = AccountRules.loginIdentities(fileIdentities: app.accountIdentities,
                                                      authStatuses: app.claudeAuthStates)
        let rows = accounts.map { (account: Account) -> AccountSettingsRowModel in
            let codex = codexSignIn(for: account)
            let login = app.claudeLoginState(for: account.id)
            // An account that shares another one's Codex folder shares its sign-in: no button of its own.
            let sharesCodex = AccountRules.codexSharedWith(account, accounts: accounts, home: app.paths.home) != nil
            return AccountSettingsRowModel(
                id: account.id, label: AccountText.displayName(account), colorIndex: account.colorIndex,
                isCurrent: several && account.id == activeId,
                statusLine: statusLine(for: account),
                isExpanded: expandedId == account.id,
                signedInLine: signedInLine(for: account, identities: identities),
                // Only when Keel knows (never a guess): an API key account or one not checked yet says nothing.
                claudeNeedsSignIn: app.claudeSignedIn(account.id) == false,
                hooksConnected: app.limitsOn(for: account),
                showsCodexSignIn: !sharesCodex && (codex == .notSignedIn || codex == .unknown),
                // ~/.claude's account is never removed from the list.
                canRemove: accounts.count > 1 && !account.isDefault,
                claudeLoginLine: claudeLoginLine(login, account: account, overrides: overrides),
                offersClaudeSignIn: login == .notSignedIn && !needsUpdate,
                showsAccountChoice: several,
                isAlwaysKept: account.isDefault)
        }

        // Settings > Advanced: each account's Codex folder.
        let codexFolders = codexFolderModels(accounts: accounts, folders: folders)

        let found = foundModels(accounts: accounts, identities: identities)
        var foundTitle: String? = nil
        if !found.isEmpty {
            let undecided = found.filter { app.folderRole($0.id) == .unchosen }.count
            foundTitle = AccountText.foundTitle(undecided: undecided, total: found.count)
        }
        // The list stays open while one of its naming cards is up.
        let foundExpanded = foundOpen || found.contains { $0.nameCard != nil }

        var card: NewAccountStepsModel? = nil
        if let newId = app.newAccountId, let account = accounts.first(where: { $0.id == newId }) {
            card = app.newAccountSteps(for: account)
        }

        let allGroups = AccountRules.sharedLoginGroups(accounts: accounts, identities: identities)
        let groups = SameLoginRules.visible(allGroups, kept: app.config.keptSameLogins)
        let keptKeys = Set(app.config.keptSameLogins)
        let kept = allGroups.filter { keptKeys.contains(SameLoginRules.key($0)) }.map {
            KeptSameLoginModel(id: SameLoginRules.key($0),
                               text: SameLoginRules.keptLine(labels: $0.map { AccountText.displayName($0) }))
        }
        let warnings = groups.map { (group: [Account]) -> SharedLoginWarningModel in
            let fixes = AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: app.claudeVersionOutput).map {
                SharedLoginFixModel(id: $0.id, title: AccountText.signInAgain(label: AccountText.displayName($0)))
            }
            // One login, one account: the first answer offered is to count them as one (a confirm card first).
            let merges = AccountRules.partOfSuggestions(groups: [group]).map {
                SharedLoginFixModel(id: $0.account.id,
                                    title: AccountText.countAsPartOfButton(label: AccountText.displayName($0.account),
                                                                           into: AccountText.displayName($0.into)))
            }
            let labels = group.map { AccountText.displayName($0) }
            let email = SameLoginRules.email(of: group, identities: identities)
            return SharedLoginWarningModel(id: group.map { $0.id }.joined(separator: "|"),
                                           text: AccountRules.sharedLoginWarning(labels: labels, email: email),
                                           fixes: fixes, merges: merges, keepKey: SameLoginRules.key(group))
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
        if needsUpdate { versionNote = AccountText.claudeVersionNote }

        let hook = hookModel
        // Adding the second account names both: while there is one, the Add form asks for the current account's name
        // too, and says what a second account is for.
        var currentName: String? = nil
        var addCaption: String? = nil
        if !several, let only = accounts.first {
            let name = AccountText.displayName(only)
            currentName = name
            addCaption = AccountText.addCaption(currentName: name, email: identities[only.id]?.emailAddress)
        }

        return AccountsSettingsModel(rows: rows, foundTitle: foundTitle, foundExpanded: foundExpanded, found: found,
                                     newAccount: card, sharedLoginWarnings: warnings, keptSameLogins: kept,
                                     overrideNote: overrideNote(overrides, accounts: accounts),
                                     versionNote: versionNote,
                                     keepConfigDir: keepConfigDirModel(accounts: accounts),
                                     hook: hook, appsFollowSwitch: app.config.appsFollowSwitch,
                                     appsFollowCaption: appsCaption, terminalChoices: terminalChoices,
                                     codexFolders: codexFolders, addingCaption: addingCaption,
                                     showsTerminalsSwitch: several || hook.isOn || hook.note != nil,
                                     currentName: currentName, addCaption: addCaption)
    }

    /// Settings > Advanced: each account's Codex folder, with "None" and every folder Keel knows as choices.
    private func codexFolderModels(accounts: [Account], folders: [String]) -> [AccountCodexFolderModel] {
        accounts.map { (account: Account) -> AccountCodexFolderModel in
            var choices = [CodexChoiceModel(id: "", title: AccountText.codexChoiceNone,
                                            isSelected: account.codexHome == nil)]
            for path in folders {
                let others = accounts.filter { $0.id != account.id && $0.codexHome == path }.map { AccountText.displayName($0) }
                let title = AccountText.codexChoiceTitle(path: app.accountDisplayPath(path), alsoUsedBy: others)
                choices.append(CodexChoiceModel(id: path, title: title, isSelected: account.codexHome == path))
            }
            let path = account.codexHome.map { app.accountDisplayPath($0) } ?? AccountText.codexNotPaired
            return AccountCodexFolderModel(id: account.id, label: AccountText.displayName(account), path: path,
                                           choices: choices)
        }
    }

    /// Other Claude folders: the folders that are not an account's own (part of one, ignored, or not chosen yet).
    /// `identities` are the accounts' logins (`AccountRules.loginIdentities`), for the "same Claude account as Work" line.
    private func foundModels(accounts: [Account], identities: [String: ClaudeIdentity]) -> [FoundProfileModel] {
        AccountRules.unlisted(profiles: app.profiles, accounts: accounts).map { (profile: ClaudeProfile) -> FoundProfileModel in
            var item = FoundProfileModel(id: profile.dir, label: profile.label,
                                         path: app.accountDisplayPath(profile.dir),
                                         hooksConnected: profile.isConnected,
                                         nameCard: naming.foundCard(forDir: profile.dir))
            // Only while its naming card is open: that is when Keel has read the folder's email (for the chips).
            if item.nameCard != nil, let info = app.namingFound, info.dir == profile.dir,
               let email = info.identity?.emailAddress {
                item.lastSignedInAs = "Last signed in as \(email)"
                if let same = AccountsViewModel.accountWithSameLogin(email: email, accounts: accounts,
                                                                     identities: identities) {
                    let name = AccountText.displayName(same)
                    item.sameLoginWarning = "This folder was last signed in as the same Claude account as \(name)."
                        + " Adding it gives that login two names. One login is one account: count it as part of \(name)."
                    // Any account, not only ~/.claude's: the folder counts as the account that has its login.
                    item.partOfTitle = OnboardingFolders.choiceTitle(.partOf, defaultLabel: name)
                    item.partOfAccountId = same.id
                }
            }
            return item
        }
    }

    /// The one calm note about variables (or an apiKeyHelper) that make accounts use one sign-in. The first finding
    /// is the sentence; the others are named after it. Never the value.
    private func overrideNote(_ overrides: [CredentialOverride], accounts: [Account]) -> String? {
        guard let first = overrides.first else { return nil }
        let label = first.accountId.flatMap { id in accounts.first(where: { $0.id == id }).map { AccountText.displayName($0) } }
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
        let defaultName = AccountText.displayName(defaultAccount)
        let isOn = app.config.defaultAccountKeepsConfigDir
        let value = (isOn ? app.config.defaultAccountConfigDir : nil) ?? app.accountEnvironment.defaultConfigDir?.value
        guard let text = value, isOn || app.accountEnvironment.defaultConfigDir != nil else { return nil }
        let shown = app.accountDisplayPath(text)
        return KeepConfigDirModel(
            title: "\(defaultName) keeps your CLAUDE_CONFIG_DIR",
            caption: "On: \(defaultName) sets CLAUDE_CONFIG_DIR to \(shown), exactly as your own setting does. Off: it clears the variable, which Claude Code treats as a separate sign-in.",
            isOn: isOn)
    }

    /// The open row's line from `claude auth status`: "Signed in", "Not signed in", "Uses an API key (...)".
    private func claudeLoginLine(_ state: ClaudeLoginState, account: Account, overrides: [CredentialOverride]) -> String? {
        let status = app.claudeAuthStates[account.id]
        // Bedrock, Vertex or Foundry: signed in, but not with a Claude login.
        if ClaudeAuthStatusParser.usesCloudProvider(status) { return AccountText.claudeLoginCloudProvider }
        switch state {
        case .signedIn: return AccountText.claudeLoginSignedIn
        case .notSignedIn: return AccountText.claudeLoginNotSignedIn
        case .token: return AccountText.claudeLoginToken
        case .unknown: return nil
        case .apiKey:
            // Name what gives the key when the scan found it: this account's apiKeyHelper first, then a variable.
            if ClaudeAuthStatusParser.usesApiKeyHelper(status)
                || overrides.contains(where: { $0.name == "apiKeyHelper" && $0.accountId == account.id }) {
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
        // Without Codex on this Mac the account gets no Codex folder, so the card names only the Claude one.
        let folders = AccountText.addFolders(claudePath: app.accountDisplayPath(proposal.claudeDir),
                                             claudeCreated: proposal.createClaudeDir,
                                             codexPath: draft.pairsCodex ? app.accountDisplayPath(proposal.codexHome) : nil,
                                             codexCreated: proposal.createCodexHome)
        let switching = switchingHelp
        let steps = AccountText.addSteps(folders: folders,
                                         history: AccountText.addHistoryNote(sourceLabel: draft.sourceLabel),
                                         switchingSummary: switching.summary,
                                         folderCount: draft.pairsCodex ? 2 : 1)
        // A Claude folder that is already there is added as it is (its sign-in and history stay): never "new".
        let existingClaude: String? = proposal.createClaudeDir ? nil : app.accountDisplayPath(proposal.claudeDir)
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
            sentence: AccountText.addCardSentence(existingClaudePath: existingClaude, codex: draft.pairsCodex),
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

    /// - currentName: the current account's name from the same card (only while there is one account).
    func saveFoundName(_ dir: String, name: String, currentName: String? = nil) {
        naming.saveFound(dir: dir, name: name, currentName: currentName)
    }
    func cancelFoundNaming() { naming.cancelFound() }
    /// "Part of Work" above the naming card (the folder was last signed in as Work's Claude login): the card closes and
    /// the folder counts as that account. The folder is not touched.
    func useFoundAsPartOf(_ dir: String, accountId: String) {
        naming.cancelFound()
        app.applyClaudeFolderChoice(dir: dir, choice: .partOf, into: accountId)
    }

    /// "Count Personal as part of Default" under the shared-login warning: a confirm card first.
    func countAsPartOf(_ id: String) { app.requestCountAsPartOf(accountId: id) }

    /// The account Keel lists that is signed in to the Claude account `email` names (case and spaces do not matter):
    /// the default account first, then list order. nil without an email or without a match. `identities` are the
    /// accounts' logins (`AccountRules.loginIdentities`).
    static func accountWithSameLogin(email: String?, accounts: [Account],
                                     identities: [String: ClaudeIdentity]) -> Account? {
        let wanted = (email ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty else { return nil }
        let matches = accounts.filter { (account: Account) -> Bool in
            guard let theirs = identities[account.id]?.emailAddress else { return false }
            return theirs.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == wanted
        }
        return matches.first(where: { $0.isDefault }) ?? matches.first
    }

    // MARK: - Words

    /// "Claude signed in · Codex signed in", "Claude not signed in". The Codex part is left out for an
    /// account with no Codex folder of its own (it uses the shared ~/.codex; Advanced shows that).
    /// When Keel's status line does not run for the account's Claude folder (Now/AppModel+StatusLineCheck.swift), the
    /// line ends with "Limits not arriving" instead of "Limits on" or "Limits off"; the Now card says why.
    private func statusLine(for account: Account) -> String {
        let owner = AccountRules.codexSharedWith(account, accounts: app.accounts, home: app.paths.home)
        let problem = app.statusLineProblem(forClaudeDir: account.claudeDir)
        var line = AccountText.statusLine(claudeSignedIn: app.claudeSignedIn(account.id),
                                          codex: codexSignIn(for: account),
                                          limitsOn: problem == nil ? app.limitsOn(for: account) : nil,
                                          codexSharedWith: owner.map { AccountText.displayName($0) })
        // The Claude part may be left out (Keel can't tell yet), so the line may be empty here.
        if problem != nil { line += (line.isEmpty ? "" : " \u{00B7} ") + StatusLineText.shortState }
        return line
    }

    /// "Signed in as me@work.com \u{00B7} Acme" for the open row, nil when Keel found no Claude login. From the corrected
    /// logins (`AccountRules.loginIdentities`): the email in `.claude.json` outlives a logout, so a folder Claude Code
    /// says is signed out shows no "Signed in as" above its "Not signed in".
    private func signedInLine(for account: Account, identities: [String: ClaudeIdentity]) -> String? {
        guard let identity = identities[account.id] else { return nil }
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
    /// Claude Code keeps one sign-in for every folder (older than 2.1.88): no sign-in is started from Settings.
    var claudeNeedsUpdate: Bool { ClaudeLoginRules.needsUpdate(versionOutput: app.claudeVersionOutput) }
    /// "Sign in again in <account>" under the shared-login warning.
    /// "Keep both": these accounts share one login on purpose; the warning goes everywhere.
    func keepSameLogin(_ key: String) { app.keepSameLogin(key: key) }
    /// "Warn me again" on a kept group.
    func warnSameLoginAgain(_ key: String) { app.warnSameLoginAgain(key: key) }

    /// "Sign in again in <account>": a confirm card first (AppModel+SameLogin).
    func signInAgain(_ id: String) { app.confirmSignInAgain(accountId: id) }
    /// "Copy sign-in command": a one-liner that signs this account in from any terminal app.
    func copySignInCommand(_ id: String, codex: Bool) { app.copySignInCommand(forAccount: id, codex: codex) }
    /// "Update Claude Code" on the new-account card: a terminal runs `claude update`.
    func updateClaudeCode() { app.openClaudeUpdate() }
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
    /// "Sign in to Claude": a terminal opens as this account and starts the sign-in there, only when its
    /// CLAUDE_CONFIG_DIR really is the account's (TerminalCommandRules.claudeLoginCommand).
    func signInToClaude(_ id: String) { app.openTerminal(forAccount: id, purpose: .claudeSignIn) }
    func loginToCodex(_ id: String) { app.openTerminal(forAccount: id, purpose: .codexLogin) }
    /// "Show limits and status": the old Connect / Disconnect of the Claude hooks (a confirm card first).
    func toggleClaudeHooks(_ id: String) { app.requestToggleClaudeConnection(accountId: id) }
    /// The same for a folder under "Found on this Mac".
    func toggleFoundHooks(_ dir: String) { app.requestToggleClaudeConnection(profileDir: dir) }
    func remove(_ id: String) { app.requestRemoveAccount(id) }
    /// "Add" on a found folder: opens its naming card; the account is added when the name is saved.
    func addFound(_ dir: String) { naming.requestFound(dir: dir) }

    // MARK: - Found on this Mac: the three choices

    /// The account a "Part of" segment names for a folder: the account it is part of now, else ~/.claude's account.
    private func partOfTarget(_ dir: String) -> Account? {
        if case .partOf(let owner) = app.folderRole(dir) { return owner }
        return app.mainAccount
    }

    /// Separate account, Part of <account>, Ignore, with the folder's current one selected; none while nobody chose
    /// (the setup's folders step offers the same three).
    func foundChoices(_ dir: String) -> [ChoiceModel] {
        let current = app.claudeFolderChoice(dir: dir)
        let target = partOfTarget(dir).map { AccountText.displayName($0) } ?? AccountRules.fallbackDefaultName
        return ClaudeFolderChoice.allCases.map { choice in
            ChoiceModel(id: choice.rawValue, title: OnboardingFolders.choiceTitle(choice, defaultLabel: target),
                        isSelected: choice == current)
        }
    }

    /// What the folder's current choice means, in one line ("Not chosen yet" while nobody chose).
    func foundChoiceCaption(_ dir: String, label: String) -> String {
        guard let current = app.claudeFolderChoice(dir: dir) else { return OnboardingFolders.notChosenCaption }
        let target = partOfTarget(dir).map { AccountText.displayName($0) } ?? AccountRules.fallbackDefaultName
        return OnboardingFolders.choiceCaption(current, label: label, defaultLabel: target, inSettings: true)
    }

    /// A segment of a found folder. "Separate account" opens the naming card (the account is added when the name is
    /// saved, as Add did); "Part of" and "Ignore" change Keel's list at once (the folder is not touched).
    func chooseFound(_ dir: String, choiceId: String) {
        guard let choice = ClaudeFolderChoice(rawValue: choiceId) else { return }
        switch choice {
        case .separate: naming.requestFound(dir: dir)
        case .partOf: app.applyClaudeFolderChoice(dir: dir, choice: .partOf, into: partOfTarget(dir)?.id)
        case .ignore: app.applyClaudeFolderChoice(dir: dir, choice: .ignore)
        }
    }

    /// The line the Default account's open row shows where other rows have Remove (it can't be removed). nil for
    /// every other account.
    func removeNote(for id: String) -> String? {
        app.accounts.first(where: { $0.id == id })?.isDefault == true ? AccountText.defaultFolderNote : nil
    }
    /// True when the confirm card is up, so the form can clear its field.
    /// - currentName: the current account's name from the form's second field (only while there is one account).
    func add(name: String, currentName: String? = nil) -> Bool {
        app.requestAddAccount(name: name, currentName: currentName)
    }
    func dismissNewAccount() { app.dismissNewAccount() }
    func toggleHook() { app.requestShellHookToggle() }
    func copyHookLine() { app.copyShellHookLine() }
    func setAppsFollowSwitch(_ on: Bool) { app.setAppsFollowSwitch(on) }
    /// Advanced: "Show the account in terminal tab titles" (AppModel+TabTitles; the words are TabTitleText).
    var accountInTabTitles: Bool { app.config.accountInTabTitles }
    func setAccountInTabTitles(_ on: Bool) { app.setAccountInTabTitles(on) }

    func chooseTerminal(_ id: String) {
        if let choice = TerminalChoice(rawValue: id) { app.setTerminalChoice(choice) }
    }
}
