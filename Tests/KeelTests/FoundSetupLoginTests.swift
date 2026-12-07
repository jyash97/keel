// FoundSetupLoginTests.swift
// The rule behind the warning above the naming card of a Claude folder found on this Mac: which listed account is
// signed in to the same Claude account as the folder's last sign-in (AccountsViewModel.accountWithSameLogin). Pure:
// accounts and emails in, an account out. No AppModel, view or disk.
import XCTest
import KeelCore
@testable import Keel

final class FoundSetupLoginTests: XCTestCase {

    private let defaultAccount = Account(id: "default", label: "Default", colorIndex: 0,
                                         claudeDir: "/Users/y/.claude", codexHome: nil, isDefault: true)
    private let work = Account(id: "work", label: "Work", colorIndex: 1,
                               claudeDir: "/Users/y/.claude-work", codexHome: nil, isDefault: false)

    func testMatchesTheAccountWithTheSameEmailIgnoringCaseAndSpaces() {
        let identities = ["work": ClaudeIdentity(emailAddress: "W@Acme.com")]
        let found = AccountsViewModel.accountWithSameLogin(email: " w@acme.com ", accounts: [defaultAccount, work],
                                                           identities: identities)
        XCTAssertEqual(found?.id, "work")
    }

    func testDefaultComesFirstWhenTwoAccountsShareTheEmail() {
        let identities = ["work": ClaudeIdentity(emailAddress: "me@x.com"),
                          "default": ClaudeIdentity(emailAddress: "me@x.com")]
        let found = AccountsViewModel.accountWithSameLogin(email: "me@x.com", accounts: [work, defaultAccount],
                                                           identities: identities)
        XCTAssertEqual(found?.id, "default")
    }

    func testNoEmailOrNoMatchIsNil() {
        let identities = ["default": ClaudeIdentity(emailAddress: "me@x.com"), "work": ClaudeIdentity(displayName: "Y")]
        XCTAssertNil(AccountsViewModel.accountWithSameLogin(email: nil, accounts: [defaultAccount, work],
                                                            identities: identities))
        XCTAssertNil(AccountsViewModel.accountWithSameLogin(email: "  ", accounts: [defaultAccount, work],
                                                            identities: identities))
        XCTAssertNil(AccountsViewModel.accountWithSameLogin(email: "other@x.com", accounts: [defaultAccount, work],
                                                            identities: identities))
    }

    func testASignedOutAccountDoesNotCount() {
        // `claude auth status` said Default is signed out: loginIdentities drops its stale `.claude.json` email.
        let file = ["default": ClaudeIdentity(emailAddress: "me@x.com")]
        let identities = AccountRules.loginIdentities(
            fileIdentities: file, authStatuses: ["default": ClaudeAuthStatus(loggedIn: false, authMethod: "none")])
        XCTAssertNil(AccountsViewModel.accountWithSameLogin(email: "me@x.com", accounts: [defaultAccount, work],
                                                            identities: identities))
    }
}
