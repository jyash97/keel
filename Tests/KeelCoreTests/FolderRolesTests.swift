// FolderRolesTests.swift
// One login, one account: the one rule for "who is this Claude folder" (FolderRoles), the "Count ... as part of ..."
// offers, ~/.claude named from its login and always in the list, and the config.json keys (`ignoredFolders`, and the old
// `foldersReviewed` read only to make `setupStepsSeen`). Pure: values in,
// values out; no disk, no clock.
import XCTest
@testable import KeelCore

final class FolderRolesTests: XCTestCase {

    private let home = "/Users/y"

    private func account(_ id: String, _ label: String, dir: String, isDefault: Bool = false) -> Account {
        Account(id: id, label: label, colorIndex: 0, claudeDir: dir, codexHome: nil, isDefault: isDefault)
    }

    private var main: Account { account("default", "Acme", dir: home + "/.claude", isDefault: true) }
    private var work: Account { account("work", "Work", dir: home + "/.claude-work") }

    // MARK: - The role of a folder

    func testEachFolderHasOneRoleAndTheAccountWinsOverALinkAndALinkOverIgnore() {
        let accounts = [main, work]
        let linked = [home + "/.claude-max": "default", home + "/.claude-work": "default", home + "/.claude-gone": "nobody"]
        let ignored = [home + "/.claude-backup/", home + "/.claude-max"]
        func role(_ dir: String) -> FolderRole {
            FolderRoles.role(of: dir, accounts: accounts, linked: linked, ignored: ignored,
                             defaultClaudeDir: home + "/.claude")
        }
        XCTAssertEqual(role(home + "/.claude"), .account(main))
        XCTAssertEqual(role(""), .account(main), "a session without CLAUDE_CONFIG_DIR runs in ~/.claude")
        XCTAssertEqual(role(home + "//.claude-work/"), .account(work), "an account's own folder wins over a link")
        XCTAssertEqual(role(home + "/.claude-max/"), .partOf(main), "a link wins over Ignore")
        XCTAssertEqual(role(home + "/.claude-backup"), .ignored)
        XCTAssertEqual(role(home + "/.claude-gone"), .unchosen, "a link to an account that is gone counts as nothing")
        XCTAssertEqual(role(home + "/.claude-new"), .unchosen)
        XCTAssertEqual(role(home + "/.claude-max").owner?.id, "default")
        XCTAssertNil(role(home + "/.claude-backup").owner)
        XCTAssertEqual(role(home + "/.claude-max").choice, .partOf)
        XCTAssertNil(role(home + "/.claude-new").choice)
    }

    func testAnAccountsFoldersAreItsOwnFirstThenItsPartsOnce() {
        let accounts = [main, work]
        let linked = [home + "/.claude-max/": "default", home + "/.claude-max": "default",
                      home + "/.claude-old": "default", home + "/.claude-work": "default", home + "/.claude-x": "work"]
        XCTAssertEqual(FolderRoles.folders(of: main, accounts: accounts, linked: linked),
                       [home + "/.claude", home + "/.claude-max", home + "/.claude-old"])
        XCTAssertEqual(FolderRoles.folders(of: work, accounts: accounts, linked: linked),
                       [home + "/.claude-work", home + "/.claude-x"])
    }

    /// The only grouping for usage, limits and pauses: each account with its parts. An account with no part is no
    /// group, and a link to another account's own folder never joins two accounts.
    func testFolderGroupsAreEachAccountWithItsPartsOnly() {
        let accounts = [main, work]
        XCTAssertTrue(FolderRoles.folderGroups(accounts: accounts, linked: [:]).isEmpty)
        let linked = [home + "/.claude-max": "default", home + "/.claude-work": "default"]
        XCTAssertEqual(FolderRoles.folderGroups(accounts: accounts, linked: linked),
                       [[home + "/.claude", home + "/.claude-max"]])
    }

    func testAChoiceMovesTheFolderBetweenTheTwoListsAndNeverKeepsItInBoth() {
        var lists = FolderRoles.applying(.ignore, dir: home + "/.claude-old/", accountId: "default",
                                         linked: [home + "/.claude-old": "default"], ignored: [])
        XCTAssertEqual(lists.linked, [:])
        XCTAssertEqual(lists.ignored, [home + "/.claude-old"])
        lists = FolderRoles.applying(.partOf, dir: home + "/.claude-old", accountId: "work",
                                     linked: lists.linked, ignored: lists.ignored)
        XCTAssertEqual(lists.linked, [home + "/.claude-old": "work"], "Part of can name any account")
        XCTAssertEqual(lists.ignored, [])
        lists = FolderRoles.applying(.separate, dir: home + "//.claude-old", accountId: "old",
                                     linked: lists.linked, ignored: [home + "/.claude-old"])
        XCTAssertEqual(lists.linked, [:])
        XCTAssertEqual(lists.ignored, [])
    }

    // MARK: - Count ... as part of ...

    func testTheAccountThatKeepsTheLoginIsNeverOffered() {
        let personal = account("personal", "Personal", dir: home + "/.claude-personal")
        let side = account("side", "Side", dir: home + "/.claude-side")
        let merges = AccountRules.partOfSuggestions(groups: [[personal, main], [work, side], [side]])
        XCTAssertEqual(merges, [AccountMerge(account: personal, into: main), AccountMerge(account: side, into: work)])
        XCTAssertEqual(AccountRules.partOfSuggestions(groups: []), [])
    }

    // MARK: - ~/.claude is always an account

    func testAnUpgraderWhoRemovedDefaultGetsItBackFirstWithoutAClash() {
        let other = account("default", "Personal", dir: home + "/.claude-personal")
        let fixed = AccountRules.ensuringDefault(accounts: [other], home: home, codexFolderExists: { _ in false })
        XCTAssertEqual(fixed?.count, 2)
        XCTAssertEqual(fixed?.first?.claudeDir, home + "/.claude")
        XCTAssertEqual(fixed?.first?.isDefault, true)
        XCTAssertEqual(fixed?.first?.id, "default-2", "the id is unique")
        XCTAssertEqual(fixed?.last?.id, "default")
    }

    func testAnAccountOnClaudesOwnFolderIsMarkedAndNothingChangesWhenAllIsWell() {
        let unmarked = account("main", "Main", dir: home + "/.claude/")
        XCTAssertEqual(AccountRules.ensuringDefault(accounts: [work, unmarked], home: home,
                                                    codexFolderExists: { _ in false })?.map { $0.isDefault },
                       [false, true])
        XCTAssertNil(AccountRules.ensuringDefault(accounts: [main, work], home: home, codexFolderExists: { _ in false }))
        XCTAssertNil(AccountRules.ensuringDefault(accounts: [], home: home, codexFolderExists: { _ in false }),
                     "the first launch builds the list itself")
    }

    // MARK: - ~/.claude named from its login

    func testTheLoginNameIsTheOrganisationNeverAPersonalOne() {
        XCTAssertEqual(AccountRules.loginName(identity: ClaudeIdentity(emailAddress: "me@acme.com",
                                                                       organizationName: "Acme Robotics")),
                       "Acme Robotics")
        XCTAssertEqual(AccountRules.loginName(identity: ClaudeIdentity(emailAddress: "me@acme.com",
                                                                       organizationName: "me@acme.com's Organization")),
                       "Acme", "Claude names a personal organisation after its owner: the email's domain stands in")
        XCTAssertNil(AccountRules.loginName(identity: ClaudeIdentity(emailAddress: "me@gmail.com",
                                                                     organizationName: "Yash\u{2019}s Organization")))
        XCTAssertNil(AccountRules.loginName(identity: ClaudeIdentity(emailAddress: "me@gmail.com")))
        XCTAssertNil(AccountRules.loginName(identity: nil))
    }

    func testKeelNamesClaudesFolderOnlyWhileItChoseTheName() {
        let old = account("default", "Default", dir: home + "/.claude", isDefault: true)
        let acme = ClaudeIdentity(emailAddress: "me@acme.com")
        XCTAssertEqual(AccountRules.loginRename(for: old, identity: acme, accounts: [old], confirmed: []), "Acme")
        XCTAssertEqual(AccountRules.loginRename(for: old, identity: nil, accounts: [old], confirmed: []), "Personal")
        var personal = old
        personal.label = "Personal"
        XCTAssertEqual(AccountRules.loginRename(for: personal, identity: acme, accounts: [personal], confirmed: []), "Acme",
                       "a login that appears later names it")
        XCTAssertNil(AccountRules.loginRename(for: personal, identity: nil, accounts: [personal], confirmed: []))
        XCTAssertNil(AccountRules.loginRename(for: personal, identity: acme, accounts: [personal], confirmed: ["default"]),
                     "a name the person chose is theirs")
        var mine = old
        mine.label = "Home"
        XCTAssertNil(AccountRules.loginRename(for: mine, identity: acme, accounts: [mine], confirmed: []))
        XCTAssertNil(AccountRules.loginRename(for: work, identity: acme, accounts: [work], confirmed: []),
                     "only ~/.claude's account")
    }

    func testTheLoginNameNeverGivesAnotherAccountATwin() {
        let old = account("default", "Default", dir: home + "/.claude", isDefault: true)
        let personal = account("personal", "Personal", dir: home + "/.claude-personal")
        XCTAssertEqual(AccountRules.loginRename(for: old, identity: nil, accounts: [old, personal], confirmed: []),
                       "Claude")
        let claude = account("c", "Claude", dir: home + "/.claude-c")
        XCTAssertEqual(AccountRules.loginRename(for: old, identity: nil, accounts: [old, personal, claude], confirmed: []),
                       "Personal 2")
    }

    // MARK: - config.json

    func testIgnoredFoldersAndTheOldReviewMarkDecodeTolerantly() throws {
        let json = #"{"onboardingDone":true,"ignoredFolders":["/Users/y/.claude-old/", 7, "", "/Users/y//.claude-old", "/Users/y/.claude-bak"],"foldersReviewed":true}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        XCTAssertEqual(config.ignoredFolders, ["/Users/y/.claude-old", "/Users/y/.claude-bak"])
        XCTAssertEqual(config.setupStepsSeen, ["goals", "changes", "done", "folders"],
                       "the old review closed: the folders step counts as seen")
        let old = try JSONDecoder().decode(Config.self,
                                           from: Data(#"{"onboardingDone":true,"ignoredFolders":"nope","foldersReviewed":"x"}"#.utf8))
        XCTAssertEqual(old.ignoredFolders, [])
        XCTAssertEqual(old.setupStepsSeen, ["goals", "changes", "done"], "a mark Keel cannot read: the folders step is new")
        // The list is written back; the old mark is not (it is read only to make the list).
        let data = try JSONEncoder().encode(config)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("foldersReviewed"))
        let again = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(again.ignoredFolders, config.ignoredFolders)
        XCTAssertEqual(again.setupStepsSeen, config.setupStepsSeen)
    }
}
