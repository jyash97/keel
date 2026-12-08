// NewAccountSignIn.swift
// Layer: Features. Signing an account in, around the terminal Keel opens for it (`openTerminal(forAccount:)` in
// AppModel+AccountSwitching): the new-account card's model, built from what Keel already knows (`claude auth status`,
// the email in `.claude.json`, `codex login status`, the shared-login groups); "Copy sign-in command" for any terminal
// app; "Update Claude Code" while the version keeps one sign-in for every folder; and what Keel says when macOS did not
// let it open the terminal. Nothing here signs anything in or reads a credential: the sign-in always happens in a
// terminal whose CLAUDE_CONFIG_DIR / CODEX_HOME is the account's (TerminalCommandRules).
import Foundation
import KeelCore

extension AppModel {

    // MARK: - The new-account card

    /// The card after Add account for `account`: one line for Claude (and Codex when the account has a Codex folder of
    /// its own), the button that is left, and the notes that matter before signing in.
    func newAccountSteps(for account: Account) -> NewAccountStepsModel {
        let accounts = config.accounts
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        let groups = AccountRules.sharedLoginGroups(accounts: accounts, identities: identities)
        let other = AccountRules.sharesLogin(accountId: account.id, groups: groups)
        let claude = AccountText.claudeSignInStep(login: claudeLoginState(for: account.id),
                                                  email: identities[account.id]?.emailAddress,
                                                  sameAccountAs: other.map { AccountText.displayName($0) })
        var steps = [NewAccountStepModel(id: "claude", state: claude.state, text: claude.text)]

        // Codex only for a folder of its own: an account on another account's Codex folder shares that sign-in.
        var codexLeft = false
        let ownCodex = AccountRules.codexSharedWith(account, accounts: accounts, home: paths.home) == nil
        if ownCodex, let codex = AccountText.codexSignInStep(codexStatusForCard(account)) {
            steps.append(NewAccountStepModel(id: "codex", state: codex.state, text: codex.text))
            codexLeft = codex.state != .done
        }

        let claudeLeft = claude.state != .done
        var action: NewAccountStepsModel.ClaudeAction? = nil
        var updateNote: String? = nil
        if claudeLeft && ClaudeLoginRules.needsUpdate(versionOutput: claudeVersionOutput) {
            // This version keeps one sign-in for every folder: signing in here would sign the others out.
            action = .update
            updateNote = AccountText.updateClaudeFirst(label: AccountText.displayName(account))
        } else if let group = groups.first(where: { $0.contains { $0.id == account.id } }), other != nil {
            let targets = AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: claudeVersionOutput)
            if targets.contains(where: { $0.id == account.id }) { action = .signInAgain }
        } else if claude.state == .todo {
            action = .signIn
        }

        var notes: [String] = []
        if claudeLeft || codexLeft { notes.append(AccountText.signInCardNote) }
        if claudeLeft {
            notes.append(AccountText.claudeBrowserNote)
            notes.append(AccountText.consoleSignInNote)
        }
        if codexLeft { notes.append(AccountText.codexBrowserNote) }
        notes += AccountText.signInOverrideLines(accountEnvironment.overrides, accountId: account.id,
                                                 label: AccountText.displayName(account))

        return NewAccountStepsModel(accountId: account.id,
                                    title: AccountText.newAccountTitle(label: AccountText.displayName(account), claudeDone: !claudeLeft),
                                    steps: steps,
                                    claudeAction: action,
                                    updateNote: updateNote,
                                    offersCodexSignIn: codexLeft,
                                    notes: notes,
                                    hooksConnected: claudeProfile(for: account).isConnected)
    }

    /// What `codex login status` said about the account's own Codex folder (as the row's status line reads it).
    private func codexStatusForCard(_ account: Account) -> AccountText.CodexStatus {
        if account.codexHome == nil { return .noFolder }
        switch codexStates[account.id] {
        case .some(.loggedIn): return .signedIn
        case .some(.notLoggedIn): return .notSignedIn
        case .some(.unknown): return .unknown
        case .none: return .checking
        }
    }

    // MARK: - Copy sign-in command

    /// "Copy sign-in command": a one-liner that signs this account's folder in from ANY terminal app, because the
    /// folder is set on the command itself (TerminalCommandRules.copyableClaudeLogin / copyableCodexLogin). The way
    /// for Ghostty, Warp or kitty, and for a Mac where Keel may not control Terminal.
    func copySignInCommand(forAccount id: String, codex: Bool = false) {
        guard let account = config.accounts.first(where: { $0.id == id }) else { return }
        let shell = currentShell()
        let command: String
        if codex {
            command = TerminalCommandRules.copyableCodexLogin(account: account, home: paths.home, shell: shell)
        } else {
            command = TerminalCommandRules.copyableClaudeLogin(
                account: account, home: paths.home, shell: shell, keepDefaultConfigDir: config.defaultConfigDirToKeep,
                authLogin: ClaudeLoginRules.prefersAuthLogin(versionOutput: claudeVersionOutput))
            // The sign-in happens somewhere else now: ask Claude Code again at the next refresh.
            lastClaudeAuthCheck[account.id] = nil
        }
        platform.copyToClipboard(command)
        showToast(AccountText.signInCommandCopied(label: AccountText.displayName(account)))
    }

    // MARK: - Update Claude Code

    /// "Update Claude Code" (the new-account card, while the version keeps one sign-in for every folder): a new terminal
    /// runs `claude update`. It updates the program, not an account, so no folder variable is set. The version is read
    /// again at the next refresh.
    func openClaudeUpdate() {
        let hosts = sessions.compactMap { $0.host }
        let app = TerminalCommandRules.resolveApp(choice: config.terminalChoice, hosts: hosts,
                                                  iterm2Installed: platform.isITerm2Installed())
        let launch = TerminalLaunch(app: app, command: "claude update", title: AccountText.updateClaudeTitle)
        platform.closePanel()   // first, so nothing of Keel's holds the keyboard when the new window comes forward
        platform.openTerminal(launch, completion: { [weak self] ok in
            if !ok { self?.terminalOpenFailed(launch, signIn: false) }
        })
        claudeVersionRead = false
    }

    // MARK: - A terminal Keel could not open

    /// macOS did not let Keel open the terminal (the Automation prompt was refused or never answered, or the app
    /// failed). The panel has closed by then, so a notification says how to allow it and, for a sign-in, where "Copy
    /// sign-in command" is; Settings keeps the same words until the next action. App names only, never a folder.
    func terminalOpenFailed(_ launch: TerminalLaunch, signIn: Bool) {
        let app = launch.app.displayName
        let title = AccountText.terminalOpenFailedTitle(app: app)
        let body = AccountText.terminalOpenFailedBody(app: app, signIn: signIn)
        settingsError = title + ". " + body
        if panelOpen {
            showToast(title + ". " + body, isError: true)
        } else {
            platform.notify(id: "terminal-open-failed", title: title, body: body, cooldown: 0)
        }
    }
}
