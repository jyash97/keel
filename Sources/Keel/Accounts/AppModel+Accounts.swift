// AppModel+Accounts.swift
// Layer: Features. The shared part of the Accounts feature (read Accounts/README.md first).
// An ACCOUNT is "a Claude folder plus the Codex folder that goes with it, a name and a colour".
// This file holds the small lookups and the start-up; the rest of the "store" side is split by topic:
//
//   - AppModel+AccountSwitching.swift: writing the active account to disk, switching, the Dock
//     setting, "Open terminal as ...", the dropdown;
//   - AppModel+AddAccount.swift: the Add account card, creating accounts, naming a setup Keel found;
//   - AppModel+ShellHook.swift: the shell hook (Connect / Disconnect, "Or add this line yourself");
//   - AppModel+AccountDetails.swift: rename, recolour, re-pair, remove, Claude hooks per account, the
//     editor restart, and what each account is logged in to;
//   - AppModel+AccountLogin.swift: `claude auth status` and `claude --version`, the scan for variables that make
//     every account use one sign-in, "keep my CLAUDE_CONFIG_DIR", and the shared-login groups for the pauses;
//   - AppModel+FolderRoles.swift: which account a Claude folder belongs to (its own or "part of"), and whether
//     there is more than one account (no account UI until there is).
//
// Start-up: on the first launch, make ~/.claude's account (AccountRules.migrate; other folders wait under
// Other Claude folders); on every launch, put ~/.claude's account back if an older Keel let it be removed
// (AccountRules.ensuringDefault), write the active-account files again and repeat the `launchctl` calls (they do not
// survive a reboot).
//
// The stored state is declared in AppModel.swift (an extension cannot add stored properties).
// Files, `launchctl` and the terminal are touched on `accountQueue`; `codex login status` runs on
// its own `accountCheckQueue`, so a slow `codex` never delays a switch. Results come back with
// DispatchQueue.main.async, like every other service. Keel never reads a token, the Keychain or
// the contents of auth.json.
//
// For a React/TypeScript reader: think of the methods here as the thunks and reducers of an
// `accounts` slice; the dumb view models in AccountsViewModel.swift are its selectors.
import Foundation
import KeelCore

extension AppModel {

    // MARK: - Small lookups

    /// The accounts, in the order of the list in Settings.
    var accounts: [Account] { config.accounts }

    /// The account new terminals use (nil only before the first launch has built the list).
    var activeAccount: Account? { config.activeAccount }

    /// "~/.claude-work" for "/Users/y/.claude-work": a path the way the screen shows it.
    func accountDisplayPath(_ path: String) -> String {
        let home = paths.home
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + String(path.dropFirst(home.count)) }
        return path
    }

    /// The user's login shell: $SHELL, else the one macOS has on record.
    func currentShell() -> ShellKind {
        ShellKind.detect(shellPath: ShellKind.loginShellPath(environment: ProcessInfo.processInfo.environment))
    }

    /// The account a running session belongs to (Claude Code by its config folder, the account's own or one that is
    /// part of it; Codex by its CODEX_HOME); nil for anything else or when no account has that folder.
    func account(for session: AgentSession) -> Account? {
        switch session.kind {
        case .claudeCode:
            return owningAccount(ofClaudeFolder: session.configDir ?? "")
        case .codex:
            return AccountRules.account(forCodexHome: session.codexHome, accounts: config.accounts,
                                        defaultCodexHome: paths.defaultCodexDir)
        case .gemini, .opencode, .mcp, .codexAppServer, .other:
            return nil
        }
    }

    /// The Claude profile (Connect / Disconnect lives there) of an account. A profile Keel has not
    /// listed yet (a folder that was just made) is described from the account itself.
    func claudeProfile(for account: Account) -> ClaudeProfile {
        let key = ProfileDiscovery.matchKey(account.claudeDir)
        if let found = profiles.first(where: { ProfileDiscovery.matchKey($0.dir) == key }) { return found }
        return ClaudeProfile(dir: account.claudeDir, label: account.label, colorIndex: account.colorIndex,
                             isConnected: false, isDefault: account.isDefault)
    }

    // MARK: - Start

    /// Called once from `start()`. Builds the accounts on the very first launch with accounts, then
    /// writes the active-account files and looks at the shell hook and the Codex folders.
    func startAccounts() {
        seedConfirmedNamesIfNeeded()   // before the dispatch, so no naming card flashes at launch
        startTabTitles()               // the tab title list first, so the files below follow the setting
        let snapshot = config
        let discovery = profileDiscovery
        let integration = claude
        let folders = accountDiscovery
        let installer = shellHookInstaller
        let shell = currentShell()
        let needsMigration = snapshot.accounts.isEmpty
        let codexHomeScanner = UserCodexHomeScanner(paths: paths)
        let defaultCodex = paths.defaultCodexDir
        accountQueue.async { [weak self] in
            var migrated: [Account] = []
            if needsMigration {
                let found = discovery.discover(extraDirs: [], config: snapshot) {
                    integration.isConnected(profileDir: $0)
                }
                migrated = folders.migrate(profiles: found)
                // The user's own CODEX_HOME (`export CODEX_HOME=...`) stays the default account's Codex folder, so
                // Keel's line never clears it (AppModel+UserCodexHome.swift).
                let own = codexHomeScanner.find(shell: shell, keelSetsEnvironment: snapshot.appsFollowSwitch)
                migrated = UserCodexHomeRules.pairingDefault(accounts: migrated, userCodexHome: own?.value,
                                                             defaultCodexHome: defaultCodex,
                                                             folderExists: { folders.folderExists($0) }) ?? migrated
            }
            let codexFolders = folders.codexFolders()
            let hook = installer.state()
            let follows = installer.follows(shell: shell)
            let builtAccounts = migrated
            DispatchQueue.main.async {
                self?.finishAccountStart(migrated: builtAccounts, codexFolders: codexFolders, hook: hook, follows: follows)
            }
        }
    }

    private func finishAccountStart(migrated: [Account], codexFolders: [String], hook: ShellHookState,
                                    follows: Bool) {
        discoveredCodexHomes = codexFolders
        shellHookState = hook
        shellHookFollows = follows
        if !shellHookChecked { shellHookChecked = true }
        if config.accounts.isEmpty && !migrated.isEmpty {
            let firstId = migrated.first(where: { $0.isDefault })?.id ?? migrated[0].id
            // The profile names and colours the user chose in 0.3.0 stay exactly as they were: the
            // account list copies them (cut to the label limit), and the Now tab and the menu bar
            // read the account first, so nothing is written back over the longer profile label.
            updateConfig { c in
                c.accounts = migrated
                c.activeAccountId = firstId
            }
            seedConfirmedNamesIfNeeded()
        } else {
            // ~/.claude is always an account. Keel 1.0.0 and older let it be removed: put it back (first in the list),
            // or mark the account that already uses ~/.claude as it. No folder is touched.
            let discovery = accountDiscovery
            if let fixed = AccountRules.ensuringDefault(accounts: config.accounts, home: paths.home,
                                                        codexFolderExists: { discovery.folderExists($0) }) {
                updateConfig { $0.accounts = fixed }
            }
            if let active = config.activeAccount, config.activeAccountId != active.id {
                // The saved id names an account that is gone: settle on the one that is really active.
                updateConfig { $0.activeAccountId = active.id }
            }
        }
        reapplyActiveAccount()
        refreshAccountDetails(full: true, forceCodex: true)
        updateMenuBar(now: Date())
    }

    /// One time, on the first 0.5.3 launch with accounts: a non-default account whose Claude folder has a
    /// saved profile name was named by the user (0.3 names, and the Add and rename paths of 0.5.x), so it
    /// counts as named and the naming card does not ask about it. The default account is never seeded.
    private func seedConfirmedNamesIfNeeded() {
        if config.confirmedNamesSeeded || config.accounts.isEmpty { return }
        let seeded = AccountRules.seededConfirmedNames(accounts: config.accounts,
                                                       profileLabels: config.profileLabels,
                                                       confirmed: config.confirmedAccountNames)
        updateConfig { c in
            c.confirmedAccountNames = seeded
            c.confirmedNamesSeeded = true
        }
    }
}
