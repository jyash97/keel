// SameLoginRulesTests.swift
// Two accounts on one Claude login (SameLoginRules): who is grouped, "Keep both", and the words.
import XCTest
@testable import KeelCore

final class SameLoginRulesTests: XCTestCase {

    private func account(_ id: String, _ label: String, dir: String, isDefault: Bool = false) -> Account {
        Account(id: id, label: label, colorIndex: 0, claudeDir: dir, codexHome: nil, isDefault: isDefault)
    }

    private lazy var work = account("work", "Work", dir: "/Users/y/.claude", isDefault: true)
    private lazy var personal = account("personal", "Personal", dir: "/Users/y/.claude-personal")
    private lazy var lab = account("lab", "Lab", dir: "/Users/y/.claude-lab")

    func testTheSameEmailInTwoFoldersIsOneLogin() {
        let ids = ["work": ClaudeIdentity(emailAddress: "Me@Work.com"),
                   "personal": ClaudeIdentity(emailAddress: "me@work.com")]
        let groups = SameLoginRules.groups(accounts: [work, personal], identities: ids)
        XCTAssertEqual(groups.map { $0.map { $0.id } }, [["work", "personal"]])
    }

    func testAPersonalPlanAndATeamSeatOnOneEmailAreTwoLogins() {
        let ids = ["work": ClaudeIdentity(emailAddress: "me@x.com", organizationName: "Acme"),
                   "personal": ClaudeIdentity(emailAddress: "me@x.com", organizationName: "me@x.com's Organization")]
        XCTAssertTrue(SameLoginRules.groups(accounts: [work, personal], identities: ids).isEmpty)
    }

    func testAnUnknownOrganisationRulesNothingOut() {
        let ids = ["work": ClaudeIdentity(emailAddress: "me@x.com", organizationName: "Acme"),
                   "personal": ClaudeIdentity(emailAddress: "me@x.com")]
        XCTAssertEqual(SameLoginRules.groups(accounts: [work, personal], identities: ids).count, 1)
    }

    func testOneFolderSpelledTwiceAndUnknownEmailsAreNotGrouped() {
        let twin = account("twin", "Twin", dir: "/Users/y/.claude/")
        let ids = ["work": ClaudeIdentity(emailAddress: "me@x.com"), "twin": ClaudeIdentity(emailAddress: "me@x.com"),
                   "lab": ClaudeIdentity(displayName: "Me")]
        XCTAssertTrue(SameLoginRules.groups(accounts: [work, twin, lab], identities: ids).isEmpty)
    }

    func testThreeAccountsWhereTwoMatch() {
        let ids = ["work": ClaudeIdentity(emailAddress: "me@x.com"), "personal": ClaudeIdentity(emailAddress: "me@home.com"),
                   "lab": ClaudeIdentity(emailAddress: "me@x.com")]
        XCTAssertEqual(SameLoginRules.groups(accounts: [work, personal, lab], identities: ids).map { $0.map { $0.id } },
                       [["work", "lab"]])
    }

    func testKeepBothHidesTheGroupUntilAFolderJoins() {
        let ids = ["work": ClaudeIdentity(emailAddress: "me@x.com"), "personal": ClaudeIdentity(emailAddress: "me@x.com"),
                   "lab": ClaudeIdentity(emailAddress: "me@x.com")]
        let two = SameLoginRules.groups(accounts: [work, personal], identities: ids)
        let key = SameLoginRules.key(two[0])
        XCTAssertFalse(key.contains("@"), "no email is saved")
        XCTAssertTrue(SameLoginRules.visible(two, kept: [key]).isEmpty)
        let three = SameLoginRules.groups(accounts: [work, personal, lab], identities: ids)
        XCTAssertEqual(SameLoginRules.visible(three, kept: [key]).count, 1, "a group that gains a folder warns again")
    }

    func testTheWordsNameTheLoginAndTheAccountToFix() {
        XCTAssertEqual(SameLoginRules.title(labels: ["Work", "Personal"]), "Work and Personal use the same Claude login")
        XCTAssertEqual(SameLoginRules.message(labels: ["Work", "Personal"], email: "me@x.com", fixLabel: "Personal"),
                       "Both are signed in as me@x.com. Sign Personal in again with its own account, or close this if you keep them on one login on purpose.")
        XCTAssertTrue(SameLoginRules.message(labels: ["Work", "Personal"], email: nil, fixLabel: nil)
            .hasSuffix("Update Claude Code in Settings › Accounts to sign one in again."))
        XCTAssertEqual(SameLoginRules.tooltipLine(labels: ["Work", "Personal"]), "Work and Personal: same Claude login")
        XCTAssertEqual(AccountRules.sharedLoginWarning(labels: ["Work", "Personal"], email: "me@x.com")
            .components(separatedBy: ". ").first, "Work and Personal are signed in to the same Claude account (me@x.com)")
        XCTAssertTrue(SameLoginRules.confirmDetails(label: "Personal", sharedEmail: "me@x.com")
            .contains { $0.contains("sign out of claude.ai") })
    }
}
