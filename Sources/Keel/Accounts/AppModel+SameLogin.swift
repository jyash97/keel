// AppModel+SameLogin.swift
// Layer: Features (accounts). Two accounts signed in to the same Claude login (SameLoginRules): the groups to warn
// about, "Sign in again" behind a confirm card, and "Keep both" (Config.keptSameLogins). The Now tab's line, the menu
// bar tooltip and Settings > Accounts all read `sameLoginWarnings`, so they always agree.
// Main thread only.
import Foundation
import KeelCore

extension AppModel {

    /// The identities Keel trusts (the `.claude.json` email corrected by `claude auth status`) and the same-login groups
    /// to warn about now: all but those the person keeps on purpose.
    var sameLoginWarnings: (groups: [[Account]], identities: [String: ClaudeIdentity]) {
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        let all = SameLoginRules.groups(accounts: config.accounts, identities: identities)
        return (SameLoginRules.visible(all, kept: config.keptSameLogins), identities)
    }

    /// "Sign in again" from the Now tab or Settings: a confirm card first (what happens, that nothing is deleted, and
    /// that the browser decides the login), then a terminal opened as that account runs the sign-in.
    func confirmSignInAgain(accountId: String) {
        guard let account = config.accounts.first(where: { $0.id == accountId }) else { return }
        let label = AccountText.displayName(account)
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        let folder = BackupRules.displayPath(account.claudeDir, home: paths.home)
        _ = requestConfirm(ConfirmRequest(
            title: SameLoginRules.confirmTitle(label: label),
            message: SameLoginRules.confirmMessage(label: label, folder: folder),
            details: SameLoginRules.confirmDetails(label: label, sharedEmail: identities[accountId]?.emailAddress),
            confirmLabel: SameLoginRules.confirmLabel,
            onConfirm: { [weak self] in self?.openTerminal(forAccount: accountId, purpose: .claudeSignInAgain) }))
    }

    /// Who is signed in to `account`'s folder and which accounts share that login, for the line a terminal prints.
    func terminalLoginNote(for account: Account) -> TerminalLoginNote {
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        let shared = SameLoginRules.groups(accounts: config.accounts, identities: identities)
            .first(where: { group in group.contains(where: { $0.id == account.id }) })?
            .filter { $0.id != account.id }.map { AccountText.displayName($0) } ?? []
        return TerminalLoginNote(email: identities[account.id]?.emailAddress, sharedWith: shared)
    }

    /// "Copy command for another terminal": the same line "Open terminal as" types, on the clipboard, for Warp, Ghostty
    /// and any terminal Keel cannot open. Pasted into a new tab, that tab uses the account and says so.
    func copyTerminalCommand(forAccount id: String) {
        guard let account = config.accounts.first(where: { $0.id == id }) else { return }
        let shell = currentShell()
        guard shell != .other else {
            showToast(AccountText.cannotOpenTerminalForShell(signIn: false), isError: true)
            return
        }
        let line = TerminalCommandRules.setupCommand(account: account, home: paths.home, shell: shell, extra: nil,
                                                     keepDefaultConfigDir: config.defaultConfigDirToKeep,
                                                     login: terminalLoginNote(for: account),
                                                     tabTitles: config.accountInTabTitles,
                                                     checkScript: installedTerminalCheckScript())
        platform.copyToClipboard(line)
        showToast("Copied. Paste it into a new tab in Warp, Ghostty or any terminal: that tab then uses "
                  + AccountText.displayName(account) + ".")
    }

    /// The path of the script a new terminal runs to say which account it uses (TerminalCheckScript), written first
    /// when missing or out of date; nil when it cannot be written (the typed line then carries the checks itself).
    func installedTerminalCheckScript() -> String? {
        do {
            try TerminalCheckScript.install(binDir: paths.binDir)
            return paths.binDir + "/" + TerminalCheckScript.name
        } catch {
            return nil
        }
    }

    /// "Keep both" (closing the Now tab's line): this group stays on one login on purpose. Saves the folders' key only.
    func keepSameLogin(key: String) {
        updateConfig { config in
            if !config.keptSameLogins.contains(key) { config.keptSameLogins.append(key) }
        }
    }

    /// "Warn me again" in Settings.
    func warnSameLoginAgain(key: String) {
        updateConfig { config in config.keptSameLogins.removeAll { $0 == key } }
    }
}
