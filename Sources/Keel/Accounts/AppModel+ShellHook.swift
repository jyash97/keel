// AppModel+ShellHook.swift
// Layer: Features. The shell hook ("New terminals use the selected account"): Connect / Disconnect
// after a confirm card that lists exactly which files change, and the line the user can copy to add
// by hand. The files are written on `accountQueue`, ordered with every other account job, after a snapshot
// backup (`backUpFirst`, Settings/BackupsActions.swift).
// Before the Connect card, the environment is scanned once more: when the user's own file (or launchd) sets
// CLAUDE_CONFIG_DIR to the default folder, the card says that the default account would clear it (Claude Code
// treats that as another sign-in) and offers "Turn on and keep it" (`Config.defaultAccountKeepsConfigDir`).
import Foundation
import KeelCore

/// What Connect or Disconnect did: the files that changed, and which of them still have a `.keel-backup`
/// next to them (Disconnect only), so the toast says only what is true.
struct ShellHookOutcome {
    var changed: [String]
    var backups: [String]
}

extension AppModel {

    // MARK: - The shell hook ("New terminals follow the switch")

    /// Connect or Disconnect, after a confirm card that shows exactly what changes.
    func requestShellHookToggle() {
        settingsError = nil
        switch shellHookState {
        case .connected:
            requestDisconnectShellHook()
        case .notConnected:
            requestConnectShellHook()
        case .damaged(let path):
            settingsError = AccountError.damagedBlock(accountDisplayPath(path)).errorDescription
            track(.accountConnectFailed(.shell, code: .damaged))
            trackError(.connect, .damaged)
        }
    }

    private func requestConnectShellHook() {
        let shell = currentShell()
        if shell == .other {
            settingsError = AccountError.shellUnsupported.errorDescription
            track(.accountConnectFailed(.shell, code: .unsupported))
            trackError(.connect, .unsupported)
            return
        }
        let installer = shellHookInstaller
        // zsh with a custom ZDOTDIR does not read ~/.zshrc: Keel changes nothing and says what to do.
        if shell == .zsh, let source = installer.zdotdirSource() {
            settingsError = AccountError.customZdotdir(source).errorDescription
            track(.accountConnectFailed(.shell, code: .blocked))
            trackError(.connect, .blocked)
            return
        }
        // A fresh look at the user's own CLAUDE_CONFIG_DIR first (off the main thread), then the card.
        scanAccountEnvironment(force: true) { [weak self] report in
            // And at the user's own CODEX_HOME, which the default account keeps (AppModel+UserCodexHome.swift).
            self?.findUserCodexHomeToKeep(shell: shell) { codexKept in
                self?.showConnectShellHookCard(shell: shell, report: report, codexKept: codexKept)
            }
        }
    }

    /// - codexKept: the user's own CODEX_HOME the default account will keep when the hook is turned on (nil: none).
    private func showConnectShellHookCard(shell: ShellKind, report: AccountEnvironmentReport,
                                          codexKept: UserCodexHomeSetting? = nil) {
        let installer = shellHookInstaller
        let targets = installer.targets(for: shell)
        var details: [String] = []
        switch shell {
        case .fish:
            let file = targets.first.map { accountDisplayPath($0) } ?? AccountText.aFile
            details.append(AccountText.hookCreatesFishFile(file: file))
        case .zsh, .bash, .other:
            let fm = FileManager.default
            let existing = targets.filter { fm.fileExists(atPath: $0) }
            let missing = targets.filter { !fm.fileExists(atPath: $0) }
            if !existing.isEmpty {
                details.append(AccountText.hookAddsBlock(to: existing.map { accountDisplayPath($0) }))
                let backups = existing.map { accountDisplayPath(ShellHookInstaller.backupPath(forFile: $0)) }
                details.append(AccountText.hookSavesBackups(backups))
            }
            if !missing.isEmpty {
                details.append(AccountText.hookCreatesFiles(missing.map { accountDisplayPath($0) }))
            }
            if shell == .bash {
                details.append(AccountText.hookBashFirstFile)
            }
        }
        details.append(AccountText.hookLineItRuns(ShellHookRules.displayLine(for: shell)))
        for entry in installer.userExports(for: shell) {
            details.append(AccountText.hookUserExport(path: entry.path, names: entry.names, shellIsFish: shell == .fish))
        }
        if let kept = codexKept { details.append(userCodexHomeDetail(kept)) }
        details.append(AccountText.hookDisconnectNote(shellIsFish: shell == .fish))
        var message = AccountText.connectHookMessage
        var alternateLabel: String? = nil
        var onAlternate: (() -> Void)? = nil
        // The user's own CLAUDE_CONFIG_DIR names the default folder and the default account would clear it.
        if let own = report.defaultConfigDir, !config.defaultAccountKeepsConfigDir,
           let defaultAccount = config.accounts.first(where: { $0.isDefault }) {
            let shown = accountDisplayPath(own.value)
            message = AccountText.defaultConfigDirWarning(source: own.source, value: shown, defaultName: AccountText.displayName(defaultAccount))
            details.append(AccountText.keepConfigDirDetail(value: shown, defaultName: AccountText.displayName(defaultAccount)))
            alternateLabel = AccountText.keepConfigDirButton
            let value = own.value
            onAlternate = { [weak self] in
                // The files are rewritten for the kept value first (accountQueue), then the hook is added.
                self?.setDefaultAccountKeepsConfigDir(true, value: value)
                self?.keepUserCodexHome(codexKept)
                self?.connectShellHook(shell)
            }
        }
        // The user's own CLAUDE_CONFIG_DIR names ANOTHER folder (~/.claude-personal): with the hook on, new terminals
        // use the active account's folder instead, and that folder's CLAUDE.md, skills and sign-in would look lost.
        // Say so in the card's message, not only under Details. (fish: the user's line wins, the Details line says so.)
        if report.defaultConfigDir == nil, shell != .fish,
           let own = installer.userExports(for: shell).first(where: { $0.names.contains("CLAUDE_CONFIG_DIR") }),
           let active = config.activeAccount {
            message = AccountText.ownConfigDirWarning(path: own.path, activeName: AccountText.displayName(active))
        }
        requestConfirm(ConfirmRequest(
            title: AccountText.connectHookTitle,
            message: message,
            details: ConfirmCard.folded([AccountText.connectHookLead(shellName: shell.displayName)] + details),
            confirmLabel: AccountText.turnOn,
            onConfirm: { [weak self] in
                // Before the hook: the default account's files already export the kept CODEX_HOME when it goes on.
                self?.keepUserCodexHome(codexKept)
                self?.connectShellHook(shell)
            },
            shownEvent: .accountConnectShown(.shell),
            alternateLabel: alternateLabel,
            onAlternate: onAlternate))
    }

    private func requestDisconnectShellHook() {
        // The card lists the files that will really be edited or deleted. Looking at them happens on
        // accountQueue (ordered with Connect and Disconnect); the card is shown from the main thread.
        let installer = shellHookInstaller
        accountQueue.async { [weak self] in
            let plan = installer.disconnectPlan()
            // A block from before v0.9.0 has the older markers: say so, or the card names lines that are not there.
            let old = installer.usesOldNames()
            let markers = AccountText.hookMarkers(begin: ShellHookRules.beginMarker, end: ShellHookRules.endMarker,
                                                  legacyBegin: ShellHookRules.legacyBeginMarker, hasOldBlock: old)
            let lines = plan.map { (step: ShellHookDisconnectStep) -> String in
                let shown = installer.displayPath(step.path)
                return AccountText.disconnectStep(path: shown, deletes: step.deletes, isKeelFile: step.isKeelFile)
            }
            guard let model = self else { return }
            DispatchQueue.main.async {
                model.requestConfirm(ConfirmRequest(
                    title: AccountText.disconnectHookTitle,
                    message: AccountText.disconnectHookMessage,
                    details: ConfirmCard.folded([AccountText.disconnectHookLead(markers: markers)] + lines),
                    confirmLabel: AccountText.turnOff,
                    onConfirm: { [weak model] in model?.disconnectShellHook() }))
            }
        }
    }

    /// A snapshot backup first (Settings/BackupsActions.swift): the shell files are only fingerprinted there (size
    /// and SHA-256, never their text, which often holds keys), next to the Claude and Codex settings as they are.
    /// The edit itself stays an exact block with its own `.keel-backup`. When no backup can be made, the card asks
    /// whether to go on; Cancel changes nothing.
    private func connectShellHook(_ shell: ShellKind) {
        let files = shellHookInstaller.targets(for: shell).map { accountDisplayPath($0) }
        let place = files.isEmpty ? "the shell hook" : "the shell hook in " + files.joined(separator: ", ")
        backUpFirst(.beforeConnecting(folder: place), doing: "turn on the shell hook", then: { [weak self] in
            self?.connectShellHookNow(shell)
        })
    }

    private func connectShellHookNow(_ shell: ShellKind) {
        let installer = shellHookInstaller
        accountQueue.async { [weak self] in
            var problem: String? = nil
            var changed: [String] = []
            do {
                changed = try installer.connect(shell: shell)
            } catch {
                problem = error.localizedDescription
            }
            let state = installer.state()
            let follows = installer.follows(shell: shell)
            let outcome = ShellHookOutcome(changed: changed, backups: [])
            let failure = problem
            DispatchQueue.main.async {
                self?.finishShellHook(state: state, follows: follows, problem: failure, connecting: true, outcome: outcome)
            }
        }
    }

    /// A snapshot backup first, as for Connect.
    private func disconnectShellHook() {
        backUpFirst(.beforeDisconnecting(folder: "the shell hook"), doing: "turn off the shell hook", then: { [weak self] in
            self?.disconnectShellHookNow()
        })
    }

    private func disconnectShellHookNow() {
        let installer = shellHookInstaller
        let shell = currentShell()
        accountQueue.async { [weak self] in
            var problem: String? = nil
            var changed: [String] = []
            do {
                changed = try installer.disconnect()
            } catch {
                problem = error.localizedDescription
            }
            let state = installer.state()
            let follows = installer.follows(shell: shell)
            // Which backups are still there, so the message says only what is true.
            let backups = changed.filter { installer.backupExists(forFile: $0) }
            let outcome = ShellHookOutcome(changed: changed, backups: backups)
            let failure = problem
            DispatchQueue.main.async {
                self?.finishShellHook(state: state, follows: follows, problem: failure, connecting: false, outcome: outcome)
            }
        }
    }

    /// Settings > "Or add this line yourself": puts the exact line on the clipboard.
    func copyShellHookLine() {
        platform.copyToClipboard(ShellHookRules.displayLine(for: currentShell()))
        showToast(AccountText.copied)
    }

    private func finishShellHook(state: ShellHookState, follows: Bool, problem: String?, connecting: Bool,
                                 outcome: ShellHookOutcome) {
        shellHookState = state
        shellHookFollows = follows
        if let problem = problem {
            settingsError = problem
            if connecting { track(.accountConnectFailed(.shell, code: .writeFailed)) }
            trackError(.connect, .writeFailed)
            return
        }
        track(connecting ? .accountConnected(.shell) : .accountDisconnected(.shell))
        if connecting {
            reapplyActiveAccount()   // make sure the file the hook reads is there
            let name = config.activeAccount.map { AccountText.displayName($0) } ?? AccountText.theActiveAccount
            showToast(AccountText.hookConnected(name: name, changedAnything: !outcome.changed.isEmpty))
            return
        }
        if outcome.changed.isEmpty {
            showToast(AccountText.hookNothingToRemove)
            return
        }
        showToast(AccountText.hookDisconnected(backups: outcome.backups.count))
    }
}
