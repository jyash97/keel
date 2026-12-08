// AppModel+SignInState.swift
// Layer: Features. Whether Keel KNOWS an account has no Claude or Codex login, for the "not signed in" lines on the
// Now tab's cards, in the account dropdown and in the menu bar tooltip (words: KeelCore SignInText.swift, rules:
// SignInRules there). Built only from what Keel already has: the last `claude auth status` answer (AppModel+AccountLogin,
// on its own schedule; nothing here asks it again), whether a `.claude.json` exists for the account (read with the
// emails in AppModel+AccountDetails), `claude --version`, the environment scan, and `codex login status`. Unknown is
// "signed in" as far as these lines go: Keel never guesses "not signed in".
import Foundation
import KeelCore

extension AppModel {

    /// True when Keel knows the account's Claude folder has no login (SignInRules.claudeSignedOut).
    func claudeSignedOut(_ account: Account) -> Bool {
        // The last answer counts only while nothing changed since it was asked: a Keel sign-in terminal and a new email
        // in `.claude.json` clear the account's "last asked" (AppModel+AccountDetails, AccountSwitching).
        let current = lastClaudeAuthCheck[account.id] != nil
        let key: Bool? = accountEnvironmentScanned
            ? SignInRules.keyInUse(accountEnvironment.overrides, accountId: account.id) : nil
        return SignInRules.claudeSignedOut(answer: claudeAuthStates[account.id], answerIsCurrent: current,
                                           loginFileExists: claudeLoginFiles[account.id],
                                           versionOutput: claudeVersionOutput, keyInUse: key)
    }

    /// True when the account's own Codex folder is known to have no sign-in (`codex login status` said so). An account
    /// that uses another account's Codex folder shares that sign-in: never its line.
    func codexSignedOut(_ account: Account) -> Bool {
        guard account.codexHome != nil else { return false }
        let shared = AccountRules.codexSharedWith(account, accounts: config.accounts, home: paths.home) != nil
        return SignInRules.codexSignedOut(codexStates[account.id], hasOwnFolder: !shared)
    }

    /// "Sign in" on any of those lines: a terminal opens as the account and starts the sign-in there (the same path as
    /// Settings, with its guards: Claude Code too old for a sign-in per folder, a shell Keel cannot write for).
    func startSignIn(forAccount id: String, codex: Bool) {
        openTerminal(forAccount: id, purpose: codex ? .codexLogin : .claudeSignIn)
    }

    /// The menu bar tooltip's line while the account in use has no Claude login; nil otherwise.
    var signInTooltipLine: String? {
        guard let active = config.activeAccount, claudeSignedOut(active) else { return nil }
        return SignInText.menuBarLine(account: showsAccountUI ? AccountText.displayName(active) : nil)
    }
}
