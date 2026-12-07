// AppModel+UserCodexHome.swift
// Layer: Features. The default account keeps the user's own CODEX_HOME (KeelCore/Accounts/UserCodexHome.swift):
// a line such as `export CODEX_HOME=~/.config/codex` in their shell file would otherwise be undone by Keel's line,
// which clears CODEX_HOME for the default account. Looked at on the very first launch (AppModel+Accounts.swift,
// `startAccounts`) and before the shell hook's confirm card (AppModel+ShellHook.swift); the card says so, and the
// pairing is made when the person turns the hook on. Nothing in the user's files changes: only which Codex folder the
// default account stands for, as Settings > Accounts can also change it.
import Foundation
import KeelCore

extension AppModel {

    /// Looks for the user's own CODEX_HOME off the main thread (shell files and `launchctl getenv`), then calls
    /// `completion` on the main thread with what the default account would keep: the setting found, or nil when the
    /// default account needs no change (`UserCodexHomeRules.pairingDefault`).
    func findUserCodexHomeToKeep(shell: ShellKind, completion: @escaping (UserCodexHomeSetting?) -> Void) {
        let scanner = UserCodexHomeScanner(paths: paths)
        let keelSetsEnvironment = config.appsFollowSwitch
        accountCheckQueue.async { [weak self] in
            let found = scanner.find(shell: shell, keelSetsEnvironment: keelSetsEnvironment)
            DispatchQueue.main.async {
                guard let self = self else { return }
                completion(self.pairedAccountsKeeping(found) == nil ? nil : found)
            }
        }
    }

    /// The account list with the default account paired with `found`, or nil when nothing would change. Main thread.
    private func pairedAccountsKeeping(_ found: UserCodexHomeSetting?) -> [Account]? {
        UserCodexHomeRules.pairingDefault(accounts: config.accounts, userCodexHome: found?.value,
                                          defaultCodexHome: paths.defaultCodexDir,
                                          folderExists: { self.folderExists($0) })
    }

    /// Pairs the default account with the user's own CODEX_HOME when that is still the right thing to do (the same
    /// checks as `findUserCodexHomeToKeep`, looked at again now). Main thread. The active-account files, launchd and
    /// the guards follow through `setAccountCodexHome`.
    func keepUserCodexHome(_ found: UserCodexHomeSetting?) {
        guard let paired = pairedAccountsKeeping(found),
              let account = paired.first(where: { $0.isDefault }) else { return }
        setAccountCodexHome(account.id, path: account.codexHome)
    }

    /// The confirm card's line for `found` ("~/.zshrc sets CODEX_HOME to ~/.config/codex. Default keeps ...").
    func userCodexHomeDetail(_ found: UserCodexHomeSetting) -> String {
        let name = mainAccount.map { AccountText.displayName($0) } ?? AccountRules.fallbackDefaultName
        return UserCodexHomeRules.keptDetail(source: found.source, value: accountDisplayPath(found.value),
                                             defaultName: name)
    }
}
