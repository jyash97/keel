// AppModel+AccountSwitching.swift
// Layer: Features. Switching the active account: writing the active-account files (and launchd),
// the one calm toast, "Apps opened from the Dock follow the switch", "Open terminal as ..." and the
// dropdown. If the files cannot be written, the previous account's files are put back and the pill
// goes back too. Files and `launchctl` are touched on `accountQueue`.
// Before CODEX_HOME is written or exported (the files, launchctl, "Open terminal"), a Codex folder that is gone
// is made again, empty and 0700 (AccountDiscovery.recreateMissingCodexFolder), and the user is told once to sign
// in to Codex. With "keep my CLAUDE_CONFIG_DIR" on, every one of those paths gets the user's text for the default
// account (`Config.defaultConfigDirToKeep`).
import Foundation
import KeelCore

/// What writing the active account to disk did. `filesError` is set when the two active-account files
/// could not be written; `restored` then says whether the previous account's files were put back.
/// `launchctlError` is set when only the update of the apps opened from the Dock failed.
struct AccountDiskResult {
    var filesError: String?
    var launchctlError: String?
    var restored: Bool
    /// The user's own shell lines that run after Keel's line and set a folder variable for this account
    /// (ShellHookInstaller.userLinesThatWin): new terminals keep the user's value. Keel never edits them.
    var userLinesWin: [ShellHookUserExport] = []
    /// The account's own Claude folder (not ~/.claude) is gone: Claude Code starts with an empty one.
    var claudeFolderGone = false

    init(filesError: String? = nil, launchctlError: String? = nil, restored: Bool = false) {
        self.filesError = filesError
        self.launchctlError = launchctlError
        self.restored = restored
    }

    /// The first problem, for callers that only show one sentence.
    var problem: String? { filesError ?? launchctlError }
}

extension AppModel {

    // MARK: - Writing the active account to disk

    /// Writes the two active-account files for `account` and, when the user turned the setting on,
    /// updates launchd. `completion` runs on the main thread with what happened.
    /// - previous: the account that was active before a switch. When the files cannot be written
    ///   (the first file may already name `account`), its files are written again on the same queue,
    ///   before any later write, so new terminals keep following the old account.
    func applyAccountToDisk(_ account: Account, restoring previous: Account? = nil,
                            completion: @escaping (AccountDiskResult) -> Void) {
        let writer = accountWriter
        let home = paths.home
        let useLaunchctl = config.appsFollowSwitch
        let keep = config.defaultConfigDirToKeep
        let discovery = accountDiscovery
        let installer = shellHookInstaller
        let shell = currentShell()
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keep)
        let codexHome = env.codexHome
        // Only an account's own folder: the default account clears the variable (or keeps the user's text), and
        // Claude Code makes ~/.claude on a fresh Mac anyway.
        let ownClaudeDir: String? = account.isDefault ? nil : env.claudeConfigDir
        accountQueue.async { [weak self] in
            var result = AccountDiskResult()
            let recreated = discovery.recreateMissingCodexFolder(codexHome)
            result.userLinesWin = installer.userLinesThatWin(shell: shell, env: env)
            if let dir = ownClaudeDir { result.claudeFolderGone = !FileManager.default.fileExists(atPath: dir) }
            do {
                try writer.write(account, keepDefaultConfigDir: keep)
            } catch {
                result.filesError = error.localizedDescription
            }
            if result.filesError != nil, let old = previous {
                do {
                    try writer.write(old, keepDefaultConfigDir: keep)
                    result.restored = true
                } catch {
                    result.restored = false
                }
            }
            if result.filesError == nil && useLaunchctl {
                let ok = LaunchctlEnv.run(LaunchctlEnv.commands(for: account, home: home, keepDefaultConfigDir: keep))
                if !ok {
                    result.launchctlError = AccountText.dockUpdateRefusedOnSwitch
                }
            }
            let finished = result
            DispatchQueue.main.async {
                if recreated { self?.tellCodexFolderRecreated() }
                completion(finished)
            }
        }
    }

    /// Writes the files for the account that is active now (start-up, a rename, a changed pairing,
    /// a new hook). A failure is shown in Settings.
    func reapplyActiveAccount() {
        guard let account = config.activeAccount else { return }
        applyAccountToDisk(account) { [weak self] result in
            if let problem = result.problem {
                self?.settingsError = problem
                self?.trackError(.config, .writeFailed)
            }
        }
    }

    // MARK: - Switching

    /// Makes `id` the active account. Instant: the screen changes first, the files follow a moment
    /// later, and the change is undone (with an honest message) if they cannot be written.
    func switchAccount(to id: String, source: AnalyticsAccountSource = .other) {
        guard let target = config.accounts.first(where: { $0.id == id }) else { return }
        accountsDropdownOpen = false
        if config.activeAccount?.id == target.id {
            showToast(AccountText.alreadyCurrent(label: target.label))
            return
        }
        settingsError = nil
        // A restart card from an earlier switch would be out of date now.
        editorsToRestart = []
        let previous = config.activeAccount
        let previousId = config.activeAccountId
        updateConfig { $0.activeAccountId = target.id }
        updateMenuBar(now: Date())
        refreshSoon()   // the Codex row reads the new account's Codex folder
        applyAccountToDisk(target, restoring: previous) { [weak self] result in
            guard let self = self else { return }
            if let filesError = result.filesError {
                self.failSwitch(to: target, previous: previous, previousId: previousId,
                                restored: result.restored, problem: filesError)
                self.trackError(.config, .writeFailed)
                return
            }
            var note: String? = nil
            if let dockProblem = result.launchctlError {
                self.settingsError = dockProblem
                note = AccountText.dockNotUpdated
            }
            self.track(.accountSwitched(source: source))
            self.finishSwitch(to: target, note: note, disk: result)
        }
    }

    /// The files could not be written: the pill goes back (unless a newer switch already moved it)
    /// and the message says which account new terminals use.
    private func failSwitch(to target: Account, previous: Account?, previousId: String?,
                            restored: Bool, problem: String) {
        if config.activeAccountId == target.id {
            updateConfig { $0.activeAccountId = previousId }
            updateMenuBar(now: Date())
            refreshSoon()
        }
        settingsError = problem
        let sentence: String
        if restored, let old = previous {
            sentence = AccountText.switchFailedRestored(target: target.label, previous: old.label,
                                                        terminalsFollow: shellHookFollows)
        } else {
            sentence = AccountText.switchFailedUnwritten(target: target.label, terminalsFollow: shellHookFollows)
        }
        showToast(sentence, isError: true)
        announceSwitchOutsidePanel(title: AccountText.switchFailedTitle(label: target.label), body: sentence)
    }

    private func finishSwitch(to account: Account, note: String?, disk: AccountDiskResult) {
        var text = AccountText.switched(label: account.label, terminalsFollow: shellHookFollows)
        // The user's own line runs after Keel's: say so instead of "New terminals use Work". Keel does not fight it.
        if shellHookFollows, let mine = disk.userLinesWin.first {
            text = AccountText.switchedButUserLineWins(label: account.label, path: mine.path, names: mine.names)
        }
        if disk.claudeFolderGone { text += " " + AccountText.claudeFolderGone(label: account.label) }
        // A running editor keeps the account it started with. A restart helps when the editor can
        // pick the new account up: Dock-launched apps see launchd's variables (the Dock setting), and
        // an editor started by macOS runs your login shell, which reads the hook (new terminals follow).
        let running = platform.runningEditors()
        let restartHelps = config.appsFollowSwitch || shellHookFollows
        if panelOpen {
            editorsToRestart = restartHelps ? running : []
            if !restartHelps && !running.isEmpty { text += " " + AccountText.runningEditorsKeep }
        } else {
            // The switch came from the menu bar: no card (nobody may open the panel for hours).
            editorsToRestart = []
            if !running.isEmpty {
                if restartHelps {
                    text += " " + AccountText.editorsKeepAccount(names: running.map { $0.name },
                                                                 terminalsFollow: shellHookFollows)
                } else {
                    text += " " + AccountText.runningEditorsKeep
                }
            }
        }
        if let note = note { text += " " + note }
        showToast(text)
        announceSwitchOutsidePanel(title: AccountText.switchedTitle(label: account.label), body: text)
    }

    /// A switch from the menu bar happens with the panel closed, so the toast would never be seen:
    /// say it with a notification. Account names (and at most the name of the user's shell file, like ~/.zshrc),
    /// never an account's folder or an email.
    private func announceSwitchOutsidePanel(title: String, body: String) {
        if panelOpen { return }
        platform.notify(id: "account-switch", title: title, body: body, cooldown: 0)
    }

    // MARK: - Apps opened from the Dock

    /// "Apps opened from the Dock follow the switch". On: what launchd had for the two variables (set outside
    /// Keel) is saved first, then launchd gets the active account's folders now (and at every launch of Keel).
    /// Off: the saved values go back and the rest is cleared (LaunchctlEnv.restoreCommands). The toast waits for
    /// the `launchctl` result and says so when launchd did not accept the change.
    func setAppsFollowSwitch(_ on: Bool) {
        let wasOn = config.appsFollowSwitch
        if on != wasOn { trackFeature(.appsFollowSwitch, on: on, source: .settings) }
        updateConfig { $0.appsFollowSwitch = on }
        let account = config.activeAccount
        let home = paths.home
        let keep = config.defaultConfigDirToKeep
        let discovery = accountDiscovery
        let snapshot = LaunchctlEnv.snapshotPath(supportDir: paths.supportDir)
        if !on { editorsToRestart = [] }
        accountQueue.async { [weak self] in
            var ok = true
            var recreated = false
            // The variables whose earlier value Keel saved (on) or put back (off): names only, for the toast.
            var earlier: [String] = []
            if on {
                if let account = account {
                    // While the setting was off, a value in launchd is not Keel's: keep it to put back later. A
                    // snapshot that is already there (a turn-off that failed) is never replaced. If it cannot be
                    // saved, launchd is not changed.
                    var saved = true
                    if !wasOn && LaunchctlEnv.loadSnapshot(at: snapshot) == nil {
                        let values = LaunchctlEnv.currentValues()
                        if !values.isEmpty {
                            do {
                                try LaunchctlEnv.saveSnapshot(values, to: snapshot)
                                earlier = LaunchctlEnv.names(in: values)
                            } catch {
                                saved = false
                            }
                        }
                    }
                    if saved {
                        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keep)
                        recreated = discovery.recreateMissingCodexFolder(env.codexHome)
                        ok = LaunchctlEnv.run(LaunchctlEnv.commands(for: account, home: home, keepDefaultConfigDir: keep))
                    } else {
                        ok = false
                    }
                }
            } else if wasOn {
                let values = LaunchctlEnv.loadSnapshot(at: snapshot) ?? [:]
                ok = LaunchctlEnv.run(LaunchctlEnv.restoreCommands(saved: values))
                if ok {
                    LaunchctlEnv.removeSnapshot(at: snapshot)
                    earlier = LaunchctlEnv.names(in: values)
                }
            }
            let accepted = ok
            let made = recreated
            let names = earlier
            DispatchQueue.main.async {
                if made { self?.tellCodexFolderRecreated() }
                self?.finishAppsFollowSwitch(on: on, accepted: accepted, name: account?.label, earlier: names)
            }
        }
    }

    private func finishAppsFollowSwitch(on: Bool, accepted: Bool, name: String?, earlier: [String]) {
        if !accepted {
            settingsError = AccountText.dockSettingRefused
            trackError(.config, .commandFailed)
            showToast(on ? AccountText.dockNotUpdated : AccountText.dockNotReset)
            return
        }
        if on {
            let who = name ?? AccountText.theActiveAccount
            var text = AccountText.dockNowFollows(who: who)
            if !earlier.isEmpty { text += " " + AccountText.dockSavedEarlierValues(names: earlier) }
            if !shellHookFollows { text += " " + AccountText.terminalAppsNote }
            showToast(text)
        } else if !earlier.isEmpty {
            showToast(AccountText.dockRestoredEarlierValues(names: earlier))
        } else {
            showToast(AccountText.dockNoLongerFollows)
        }
    }

    // MARK: - Open terminal as an account

    /// Opens a new Terminal or iTerm2 window with one account's folders set, without switching.
    /// - loginToCodex: runs `codex login` in it (the Codex login for this account), only when CODEX_HOME in
    ///   the new shell is really the account's folder (`TerminalCommandRules.codexLoginCommand`).
    /// - signInToClaude: says the browser decides which Claude account signs in, prints any credential variable that
    ///   would win over the sign-in (names only), and runs `claude auth login` (`claude` before 2.1.290), only when
    ///   CLAUDE_CONFIG_DIR in the new shell is the account's (`TerminalCommandRules.claudeLoginCommand`). While the
    ///   version keeps one sign-in for every folder (`ClaudeLoginRules.needsUpdate`) nothing opens: signing in would
    ///   replace the other accounts' sign-in, so the toast asks for an update first.
    /// - signInAgain: "Sign in again in <account>" (two folders report one Claude email): runs
    ///   `claude auth logout; claude auth login`, only when CLAUDE_CONFIG_DIR in the new shell is the account's
    ///   (`TerminalCommandRules.claudeReloginCommand`).
    /// When macOS does not let Keel open the window (a refused Automation prompt), `terminalOpenFailed` says how to allow
    /// it and, for a sign-in, points to Copy sign-in command: the panel has closed, so a silent failure looks broken.
    func openTerminal(forAccount id: String, loginToCodex: Bool = false, signInToClaude: Bool = false,
                      signInAgain: Bool = false) {
        guard let account = config.accounts.first(where: { $0.id == id }) else { return }
        if loginToCodex && account.codexHome == nil {
            showToast(AccountText.chooseCodexFolderFirst(label: account.label), isError: true)
            return
        }
        // The setup command is written for zsh, bash and fish. Another shell would get syntax it
        // cannot run, so say so instead (the same rule as Connect).
        let shell = currentShell()
        if shell == .other {
            showToast(AccountError.shellUnsupported.errorDescription ?? AccountText.cannotOpenTerminalForShell, isError: true)
            return
        }
        accountsDropdownOpen = false
        let hosts = sessions.compactMap { $0.host }
        let app = TerminalCommandRules.resolveApp(choice: config.terminalChoice, hosts: hosts,
                                                  iterm2Installed: platform.isITerm2Installed())
        let home = paths.home
        let keep = config.defaultConfigDirToKeep
        var extra: String? = nil
        if loginToCodex {
            extra = TerminalCommandRules.codexLoginCommand(account: account, home: home, shell: shell)
        } else if signInAgain {
            extra = TerminalCommandRules.claudeReloginCommand(account: account, home: home, shell: shell,
                                                              keepDefaultConfigDir: keep)
        } else if signInToClaude {
            if ClaudeLoginRules.needsUpdate(versionOutput: claudeVersionOutput) {
                showToast(AccountText.updateClaudeFirst(label: account.label), isError: true)
                return
            }
            extra = TerminalCommandRules.claudeLoginCommand(
                account: account, home: home, shell: shell, keepDefaultConfigDir: keep,
                authLogin: ClaudeLoginRules.prefersAuthLogin(versionOutput: claudeVersionOutput),
                notes: AccountText.signInOverrideLines(accountEnvironment.overrides, accountId: account.id,
                                                       label: account.label))
        }
        let command = TerminalCommandRules.setupCommand(account: account, home: home, shell: shell,
                                                        extra: extra, keepDefaultConfigDir: keep)
        let title = signInAgain ? AccountText.reloginTerminalTitle(label: account.label)
                                : AccountText.terminalTitle(label: account.label, codexLogin: loginToCodex)
        let launch = TerminalLaunch(app: app, command: command, title: title)
        // The Codex folder is looked at (and made again when it is gone) before the line exports it.
        let discovery = accountDiscovery
        let codexHome = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keep).codexHome
        let signIn = signInToClaude || signInAgain || loginToCodex
        track(.terminalOpened(app: app == .iterm2 ? .iterm2 : .terminal))
        accountQueue.async { [weak self] in
            let recreated = discovery.recreateMissingCodexFolder(codexHome)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.platform.openTerminal(launch, completion: { [weak self] ok in
                    if !ok { self?.terminalOpenFailed(launch, signIn: signIn) }
                })
                self.platform.closePanel()
                // The panel is closing, so a toast would not be seen: a notification says it.
                if recreated { self.tellCodexFolderRecreated(panelClosing: true) }
            }
        }
        if signInAgain || signInToClaude {
            // The sign-in happens in that window: ask Claude Code again the next time the details refresh.
            lastClaudeAuthCheck[account.id] = nil
        }
    }

    /// "Codex folder was missing; Keel made it again, sign in to Codex.": a toast while the panel is open, a
    /// notification when it is closed (a switch from the menu bar, or "Open terminal", which closes the panel).
    func tellCodexFolderRecreated(panelClosing: Bool = false) {
        if panelOpen && !panelClosing {
            showToast(AccountText.codexFolderRecreated)
        } else {
            platform.notify(id: "codex-folder-recreated", title: "Keel", body: AccountText.codexFolderRecreated, cooldown: 0)
        }
        refreshAccountDetails(full: false, forceCodex: true)
    }

    // MARK: - Dropdown

    func toggleAccountsDropdown() {
        accountsDropdownOpen.toggle()
    }

    /// Dropdown footer: "Manage accounts...".
    func openAccountSettings() {
        accountsDropdownOpen = false
        showingSettings = true
    }
}
