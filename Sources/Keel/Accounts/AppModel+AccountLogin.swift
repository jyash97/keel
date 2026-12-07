// AppModel+AccountLogin.swift
// Layer: Features. What Keel checks beyond the email in `.claude.json`, so the Accounts screen does not promise
// separate sign-ins where there are none:
//
//   - the real Claude login of each account: `claude auth status --json` with the account's own environment
//     (ClaudeLoginChecker; `loggedIn`, `authMethod` and, in memory only, the email), when its row in Settings is
//     opened and on the timer in AppModel+AccountDetails (`scheduleClaudeLoginChecks`: only from 2.1.317, at most every
//     30 minutes), never for an account with a Claude session running, only where `.claude.json` already exists;
//   - `claude --version`, once per launch (older than 2.1.88: one quiet line in Settings > Accounts);
//   - the environment scan (AccountEnvironmentScanner): credential variables in the shell files and launchd, an
//     apiKeyHelper in an account's settings.json, and the user's own CLAUDE_CONFIG_DIR set to the default folder
//     (the shell hook's confirm card warns about it and offers "Turn on and keep it");
//   - the Claude folders signed in to one account, handed to the work queue so a limit pause holds all of them.
//
// Processes run on `accountCheckQueue` (the queue of `codex login status`), never on the main thread and never on
// `accountQueue`, so a slow `claude` or `launchctl` cannot delay a switch. Results come back on the main thread.
// Nothing here unsets a variable, edits a file of the user's or keeps a token or the value of a credential variable.
// The email Claude Code names stays in memory (`claudeAuthStates`) and is never saved or logged.
import Foundation
import KeelCore

extension AppModel {

    // MARK: - The real Claude login

    /// Asks `claude auth status` for the accounts that are due (`ClaudeLoginRules.isDue`). One round at a time.
    /// - accountId: ask for this account now, whatever the interval (its row was just opened).
    /// Never for an account with a Claude session running (that session may be refreshing the same sign-in), and,
    /// before Claude Code 2.1.317 (`ClaudeLoginRules.timedChecksAllowed`), only for `accountId`: those versions could
    /// exit before a slow token refresh was saved, which signed the folder out.
    func refreshClaudeLogins(forcing accountId: String? = nil, now: Date = Date()) {
        if claudeAuthBusy {
            // A row opened during a round: it is due again, so the next round asks for it instead of dropping it.
            if let id = accountId { lastClaudeAuthCheck[id] = nil }
            return
        }
        let home = paths.home
        let keep = config.defaultConfigDirToKeep
        let timed = ClaudeLoginRules.timedChecksAllowed(versionOutput: claudeVersionOutput)
        let running = sessions.filter { $0.kind == .claudeCode }.map { $0.configDir }
        let busy = ClaudeLoginRules.busyAccountIds(claudeSessionDirs: running, accounts: config.accounts,
                                                   defaultClaudeDir: paths.defaultClaudeDir)
        var due: [(id: String, env: AccountEnvironment)] = []
        for account in config.accounts where !busy.contains(account.id) {
            let force = account.id == accountId
            if !force && !timed { continue }
            guard ClaudeLoginRules.isDue(lastAsked: lastClaudeAuthCheck[account.id], now: now, force: force) else { continue }
            due.append((account.id, AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keep)))
        }
        let readVersion = !claudeVersionRead
        if due.isEmpty && !readVersion { return }
        for item in due { lastClaudeAuthCheck[item.id] = now }
        claudeVersionRead = true
        claudeAuthBusy = true
        let checker = claudeLogin
        accountCheckQueue.async { [weak self] in
            var answers: [String: ClaudeAuthStatus] = [:]
            var asked = Set<String>()
            for item in due {
                // Only where `.claude.json` exists: `claude auth status` would create one in an empty folder.
                guard checker.mayAsk(environment: item.env) else { continue }
                asked.insert(item.id)
                if let status = checker.status(environment: item.env) { answers[item.id] = status }
            }
            let version = readVersion ? checker.versionOutput() : nil
            let found = answers
            let askedIds = asked
            DispatchQueue.main.async {
                self?.applyClaudeLogins(found, asked: askedIds, version: version, readVersion: readVersion)
            }
        }
    }

    private func applyClaudeLogins(_ answers: [String: ClaudeAuthStatus], asked: Set<String>, version: String?,
                                   readVersion: Bool) {
        claudeAuthBusy = false
        let ids = Set(config.accounts.map { $0.id })
        var merged = claudeAuthStates.filter { ids.contains($0.key) }
        for id in asked where ids.contains(id) {
            // An answer that was not understood (or a timeout) is "can't tell": the old answer goes, quietly.
            if let answer = answers[id] { merged[id] = answer } else { merged.removeValue(forKey: id) }
        }
        if merged != claudeAuthStates {
            claudeAuthStates = merged
            // A folder signed out or in to another account changes which folders share one login.
            pushSharedClaudeGroups()
        }
        if readVersion && version != claudeVersionOutput { claudeVersionOutput = version }
    }

    /// The row's state from the last answer (unknown when Claude Code was not asked or did not say).
    func claudeLoginState(for accountId: String) -> ClaudeLoginState {
        ClaudeAuthStatusParser.state(claudeAuthStates[accountId])
    }

    /// True when the account's Claude sign-in works as far as Keel can tell: Claude Code says so when it was asked,
    /// otherwise the email in `.claude.json` stands in.
    func claudeSignedIn(_ accountId: String) -> Bool {
        switch claudeLoginState(for: accountId) {
        case .signedIn, .apiKey, .token: return true
        case .notSignedIn: return false
        case .unknown: return accountIdentities[accountId] != nil
        }
    }

    // MARK: - The environment scan

    /// Looks for credential variables, apiKeyHelper and the user's own CLAUDE_CONFIG_DIR. At most once a minute
    /// unless `force` (Settings opened, or right before the shell hook's confirm card).
    /// - completion: runs on the main thread with the report, after it was applied.
    func scanAccountEnvironment(force: Bool = false, completion: ((AccountEnvironmentReport) -> Void)? = nil) {
        let now = Date()
        if !force && now.timeIntervalSince(lastEnvironmentScan) < 60 {
            completion?(accountEnvironment)
            return
        }
        lastEnvironmentScan = now
        let scanner = environmentScanner
        let shell = currentShell()
        let list = config.accounts
        let keelSetsConfigDir = config.appsFollowSwitch
        accountCheckQueue.async { [weak self] in
            let report = scanner.scan(shell: shell, accounts: list, keelSetsConfigDir: keelSetsConfigDir)
            DispatchQueue.main.async {
                self?.applyEnvironmentReport(report)
                completion?(report)
            }
        }
    }

    private func applyEnvironmentReport(_ report: AccountEnvironmentReport) {
        if report != accountEnvironment { accountEnvironment = report }
        // The user's line changed spelling ("~/.claude" to "$HOME/.claude/") while "keep it" is on: keep the new
        // text, exactly, so the default account goes on matching what their own terminals set.
        if config.defaultAccountKeepsConfigDir, let found = report.defaultConfigDir,
           found.value != config.defaultAccountConfigDir {
            updateConfig { $0.defaultAccountConfigDir = found.value }
            reapplyActiveAccount()
        }
    }

    // MARK: - Keep the user's CLAUDE_CONFIG_DIR for the default account

    /// Settings > Advanced, or the shell hook card's "Turn on and keep it". On: the default account exports
    /// `value` (the text the user's file or launchd gives the variable) instead of unsetting it. Off: unset again.
    func setDefaultAccountKeepsConfigDir(_ on: Bool, value: String? = nil) {
        let text = value ?? accountEnvironment.defaultConfigDir?.value ?? config.defaultAccountConfigDir
        if on && (text ?? "").isEmpty { return }
        updateConfig { c in
            c.defaultAccountKeepsConfigDir = on
            if on { c.defaultAccountConfigDir = text }
        }
        // Every place that writes the default account follows: the two files and launchd, and the next login check.
        // Only the default account is asked now (the others did not change).
        reapplyActiveAccount()
        if let id = config.accounts.first(where: { $0.isDefault })?.id {
            lastClaudeAuthCheck[id] = nil
            refreshClaudeLogins(forcing: id)
        }
    }

    // MARK: - Folders signed in to one account

    /// Hands the shared-login groups (as Claude folders) to the work queue, where the limit pauses are decided.
    func pushSharedClaudeGroups() {
        // `.claude.json` names who signed in last; `claude auth status` (when it answered) corrects it.
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        var groups = AccountRules.sharedLoginGroups(accounts: config.accounts, identities: identities)
            .map { group in group.map { ProfileDiscovery.normalize($0.claudeDir) } }
        // A "Same as <account>" folder (Config.linkedFolders) is on that account's login: a pause holds both folders.
        for (folder, target) in linkedFolderTargets() {
            if let index = groups.firstIndex(where: { $0.contains(target) }) {
                if !groups[index].contains(folder) { groups[index].append(folder) }
            } else {
                groups.append([target, folder])
            }
        }
        let shared = groups
        workQueue.async { [weak self] in
            self?.workSharedClaudeGroups = shared
        }
    }
}
