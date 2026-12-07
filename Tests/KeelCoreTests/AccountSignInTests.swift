// AccountSignInTests.swift
// Tests for signing an account in: which Claude account each folder is really on (the answer of `claude auth status`
// over the email in .claude.json), who it shares a login with, the lines of the new-account card, the words that say
// where to sign in and which browser account signs in, and the Add card's sentence when a folder or Codex is missing.
import XCTest
@testable import KeelCore

final class AccountSignInTests: XCTestCase {

    private func account(_ id: String, isDefault: Bool = false) -> Account {
        Account(id: id, label: id.capitalized, colorIndex: 0,
                claudeDir: isDefault ? "/Users/y/.claude" : "/Users/y/.claude-" + id, codexHome: nil, isDefault: isDefault)
    }

    // MARK: - Which Claude account a folder is on

    func testClaudeCodesAnswerWinsOverAStaleFile() {
        let files = ["default": ClaudeIdentity(emailAddress: "me@work.com", organizationName: "Acme"),
                     "work": ClaudeIdentity(emailAddress: "me@work.com", organizationName: "Acme"),
                     "home": ClaudeIdentity(emailAddress: "me@home.com")]
        let answers = ["work": ClaudeAuthStatus(loggedIn: true, authMethod: "claude.ai", email: "w@acme.com"),
                       "home": ClaudeAuthStatus(loggedIn: false, authMethod: "none")]
        let merged = AccountRules.loginIdentities(fileIdentities: files, authStatuses: answers)
        // Signed in again as someone else: the new email, and the old organisation is dropped with the old email.
        XCTAssertEqual(merged["work"], ClaudeIdentity(emailAddress: "w@acme.com"))
        // Signed out: nothing to group, whatever the file still says.
        XCTAssertNil(merged["home"])
        // Not asked: the file stands.
        XCTAssertEqual(merged["default"], files["default"])
        // So the stale "same account" warning goes away.
        let list = [account("default", isDefault: true), account("work"), account("home")]
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: list, identities: merged).isEmpty)
        XCTAssertEqual(AccountRules.sharedLoginGroups(accounts: list, identities: files).count, 1)
    }

    func testTheSameEmailKeepsTheNamesFromTheFile() {
        let files = ["work": ClaudeIdentity(emailAddress: "W@Acme.com", displayName: "W", organizationName: "Acme")]
        let answers = ["work": ClaudeAuthStatus(loggedIn: true, authMethod: "claude.ai", email: "w@acme.com")]
        let merged = AccountRules.loginIdentities(fileIdentities: files, authStatuses: answers)
        XCTAssertEqual(merged["work"]?.organizationName, "Acme")
        XCTAssertEqual(merged["work"]?.emailAddress, "w@acme.com")
        // An answer without an email (an API key in use) leaves the file alone.
        let keyed = ["work": ClaudeAuthStatus(loggedIn: true, authMethod: "api_key")]
        XCTAssertEqual(AccountRules.loginIdentities(fileIdentities: files, authStatuses: keyed), files)
    }

    func testWhoAnAccountSharesItsLoginWith() {
        let main = account("default", isDefault: true)
        let work = account("work")
        let lab = account("lab")
        let groups = [[work, main, lab]]
        XCTAssertEqual(AccountRules.sharesLogin(accountId: "work", groups: groups)?.id, "default")
        XCTAssertEqual(AccountRules.sharesLogin(accountId: "default", groups: groups)?.id, "work")
        XCTAssertNil(AccountRules.sharesLogin(accountId: "other", groups: groups))
        XCTAssertNil(AccountRules.sharesLogin(accountId: "work", groups: []))
    }

    // MARK: - The new-account card

    func testClaudesLineFollowsTheRealState() {
        XCTAssertEqual(AccountText.claudeSignInStep(login: .notSignedIn, email: nil, sameAccountAs: nil),
                       SignInStep(state: .todo, text: "Claude: not signed in yet"))
        XCTAssertEqual(AccountText.claudeSignInStep(login: .signedIn, email: "w@acme.com", sameAccountAs: nil),
                       SignInStep(state: .done, text: "Claude: signed in as w@acme.com"))
        XCTAssertEqual(AccountText.claudeSignInStep(login: .signedIn, email: nil, sameAccountAs: nil).text, "Claude: signed in")
        // Not asked yet: the email the sign-in wrote to .claude.json stands in; without one, nothing is done yet.
        XCTAssertEqual(AccountText.claudeSignInStep(login: .unknown, email: "w@acme.com", sameAccountAs: nil).state, .done)
        XCTAssertEqual(AccountText.claudeSignInStep(login: .unknown, email: nil, sameAccountAs: nil).state, .todo)
        // The same account as Default: the fix starts in the browser.
        let same = AccountText.claudeSignInStep(login: .signedIn, email: "me@work.com", sameAccountAs: "Default")
        XCTAssertEqual(same.state, .problem)
        XCTAssertEqual(same.text, "Claude: same account as Default. Sign out of claude.ai in your browser, then Sign in again.")
        XCTAssertEqual(AccountText.claudeSignInStep(login: .apiKey, email: nil, sameAccountAs: nil).state, .problem)
    }

    func testCodexsLineAndTheTitle() {
        XCTAssertNil(AccountText.codexSignInStep(.noFolder))
        XCTAssertEqual(AccountText.codexSignInStep(.signedIn)?.state, .done)
        XCTAssertEqual(AccountText.codexSignInStep(.notSignedIn)?.text, "Codex: not signed in yet")
        XCTAssertEqual(AccountText.codexSignInStep(.checking)?.state, .checking)
        XCTAssertEqual(AccountText.newAccountTitle(label: "Work", claudeDone: false), "Next: sign in to Work")
        XCTAssertEqual(AccountText.newAccountTitle(label: "Work", claudeDone: true), "Work is ready")
    }

    func testTheWordsNeverSendAnyoneToTheirOwnTerminal() {
        let hint = AccountText.signInHint(label: "Work")
        XCTAssertTrue(hint.hasPrefix("Open terminal (or Sign in) opens a terminal set to Work"))
        XCTAssertTrue(hint.contains("A terminal you opened yourself may run as another account"))
        XCTAssertFalse(hint.contains("/login"))
        XCTAssertTrue(AccountText.claudeBrowserNote.contains("Your browser decides which Claude account signs in"))
        XCTAssertTrue(AccountText.claudeBrowserNote.contains("private window"))
        XCTAssertTrue(AccountText.codexBrowserNote.contains("ChatGPT account your browser uses"))
        XCTAssertTrue(AccountText.consoleSignInNote.contains("shared by every account"))
        XCTAssertTrue(AccountText.updateClaudeFirst(label: "Work").hasPrefix("Update Claude Code first."))
    }

    func testCredentialVariablesAreNamedNeverShown() {
        let overrides = [CredentialOverride(name: "ANTHROPIC_API_KEY", source: "~/.zshrc"),
                         CredentialOverride(name: "CLAUDE_CODE_OAUTH_TOKEN", source: "launchctl"),
                         CredentialOverride(name: "apiKeyHelper", source: "~/.claude-lab/settings.json", accountId: "lab"),
                         CredentialOverride(name: "apiKeyHelper", source: "~/.claude-work/settings.json", accountId: "work")]
        let lines = AccountText.signInOverrideLines(overrides, accountId: "work", label: "Work")
        XCTAssertEqual(lines, [
            "ANTHROPIC_API_KEY is set in ~/.zshrc. When Claude Code asks whether to use it, choose No to use Work's own sign-in.",
            "CLAUDE_CODE_OAUTH_TOKEN is set in launchctl, so new sessions use that token, not this sign-in.",
            "~/.claude-work/settings.json has an apiKeyHelper, so Work uses the key it gives, not this sign-in."
        ])
        XCTAssertTrue(AccountText.signInOverrideLines([], accountId: "work", label: "Work").isEmpty)
    }

    func testATerminalKeelCouldNotOpenIsNeverSilent() {
        XCTAssertEqual(AccountText.terminalOpenFailedTitle(app: "Terminal"), "Keel could not open Terminal")
        let body = AccountText.terminalOpenFailedBody(app: "Terminal", signIn: true)
        XCTAssertTrue(body.hasPrefix("Allow Keel to control Terminal under System Settings > Privacy & Security > Automation"))
        XCTAssertTrue(body.contains("Copy sign-in command"))
        XCTAssertFalse(AccountText.terminalOpenFailedBody(app: "iTerm2", signIn: false).contains("Copy sign-in command"))
    }

    // MARK: - The Add card

    func testTheAddSentenceSaysWhatReallyHappens() {
        XCTAssertEqual(AccountText.addCardSentence(existingClaudePath: nil, codex: true), AccountText.addSentence)
        XCTAssertEqual(AccountText.addCardSentence(existingClaudePath: nil, codex: false),
                       "Keel will make a new account for Claude Code, with its own sign-in. Your current account does not change.")
        // A folder that is already there is not "new": it keeps whatever sign-in and history it has.
        XCTAssertEqual(AccountText.addCardSentence(existingClaudePath: "~/.claude-work", codex: true),
                       "~/.claude-work is already on this Mac, so Keel adds it as it is, with its own sign-in and history. Nothing in it changes.")
        XCTAssertFalse(AccountText.addSentence.contains("empty"))
    }

    func testWithoutCodexTheCardNamesOneFolder() {
        XCTAssertEqual(AccountText.addFolders(claudePath: "~/.claude-work", claudeCreated: true, codexPath: nil,
                                              codexCreated: false),
                       "~/.claude-work (new, empty)")
        let steps = AccountText.addSteps(folders: "F", history: "H", switchingSummary: "S", folderCount: 1)
        XCTAssertEqual(steps.first, "Keel sets up one folder: F. Only you can open the new ones. Your current account is not changed.")
        XCTAssertFalse(steps.joined().contains("/login"))
    }
}
