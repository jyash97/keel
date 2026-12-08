// AccountMigrationTests.swift
// Tests for the pure account rules: names and ids, the first-run migration from Claude profiles
// (including the Codex pairing), what Add account proposes, which account a session belongs to,
// the environment an account stands for, and the same-email (shared login) warning.
import XCTest
@testable import KeelCore

final class AccountMigrationTests: XCTestCase {
    private let home = "/Users/y"

    private func profile(_ dir: String, _ label: String, color: Int = 0, connected: Bool = false) -> ClaudeProfile {
        ClaudeProfile(dir: dir, label: label, colorIndex: color, isConnected: connected, isDefault: dir == "/Users/y/.claude")
    }

    private func account(_ id: String, _ label: String, dir: String? = nil, codex: String? = nil,
                         isDefault: Bool = false, color: Int = 0) -> Account {
        Account(id: id, label: label, colorIndex: color, claudeDir: dir ?? "/Users/y/.claude-\(id)",
                codexHome: codex, isDefault: isDefault)
    }

    // MARK: - Names

    func testSlugs() {
        XCTAssertEqual(AccountRules.slug(from: "Client X"), "client-x")
        XCTAssertEqual(AccountRules.slug(from: "  Work  "), "work")
        XCTAssertEqual(AccountRules.slug(from: "Café Bar"), "cafe-bar")
        XCTAssertEqual(AccountRules.slug(from: "a/b\\c..d"), "a-b-c-d")
        XCTAssertEqual(AccountRules.slug(from: "!!!"), "account")
        XCTAssertEqual(AccountRules.slug(from: ""), "account")
        XCTAssertEqual(AccountRules.slug(from: "../../etc"), "etc")
        XCTAssertLessThanOrEqual(AccountRules.slug(from: String(repeating: "abc ", count: 30)).count, 32)
        XCTAssertFalse(AccountRules.slug(from: String(repeating: "abc ", count: 30)).hasSuffix("-"))
    }

    func testCleanLabel() {
        XCTAssertEqual(AccountRules.cleanLabel("  Client   X \n"), "Client X")
        XCTAssertEqual(AccountRules.cleanLabel("A\tB\u{0007}C"), "A B C")
        XCTAssertEqual(AccountRules.cleanLabel(String(repeating: "x", count: 40)).count, 24)
        XCTAssertEqual(AccountRules.cleanLabel("   "), "")
    }

    func testCleanLabelKeepsEmojiSequencesAndStripsDirectionalOverrides() {
        // A zero-width joiner is a format character (Cf) that holds an emoji sequence together.
        let technologist = "\u{1F469}\u{200D}\u{1F4BB} Work"
        XCTAssertEqual(AccountRules.cleanLabel(technologist), technologist)
        XCTAssertEqual(AccountRules.cleanLabel("\u{1F3F4}\u{E0067}\u{E0062}\u{E007F} Home"),
                       "\u{1F3F4}\u{E0067}\u{E0062}\u{E007F} Home")
        // Bidirectional overrides and isolates could make a label read backwards: they become spaces.
        XCTAssertEqual(AccountRules.cleanLabel("a\u{202E}b"), "a b")
        XCTAssertEqual(AccountRules.cleanLabel("a\u{2066}b\u{2069}c"), "a b c")
        // Control characters and line breaks still go.
        XCTAssertEqual(AccountRules.cleanLabel("a\u{0000}b\u{2028}c\u{0085}d"), "a b c d")
        XCTAssertEqual(AccountRules.cleanText("x\u{202A}y\u{202D}z", limit: 10), "x y z")
    }

    func testUniqueIdAndLabelIsTaken() {
        XCTAssertEqual(AccountRules.uniqueId("work", existing: []), "work")
        XCTAssertEqual(AccountRules.uniqueId("work", existing: ["work"]), "work-2")
        XCTAssertEqual(AccountRules.uniqueId("work", existing: ["work", "work-2"]), "work-3")
        let list = [account("work", "Work"), account("home", "Home")]
        XCTAssertTrue(AccountRules.labelIsTaken("work ", accounts: list))
        XCTAssertFalse(AccountRules.labelIsTaken("Work", accounts: list, exceptId: "work"))
        XCTAssertFalse(AccountRules.labelIsTaken("Client", accounts: list))
    }

    // MARK: - Migration

    func testFirstRunMakesOnlyTheDefaultAccountAndListsTheOtherFolders() {
        let profiles = [profile("/Users/y/.claude", "Default", color: 0),
                        profile("/Users/y/.claude-work", "Work", color: 1),
                        profile("/Users/y/.claude-client", "Client", color: 2)]
        let accounts = AccountRules.migrate(profiles: profiles, home: home, codexFolderExists: { _ in true })
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
        XCTAssertEqual(accounts[0].label, "Default")
        XCTAssertTrue(accounts[0].isDefault)
        XCTAssertEqual(accounts[0].claudeDir, "/Users/y/.claude")
        XCTAssertEqual(accounts[0].codexHome, "/Users/y/.codex")
        // The other folders wait under Found on this Mac.
        XCTAssertEqual(AccountRules.unlisted(profiles: profiles, accounts: accounts).map { $0.dir },
                       ["/Users/y/.claude-work", "/Users/y/.claude-client"])
    }

    func testFirstRunHasTheDefaultAccountEvenWithoutItsFolder() {
        let accounts = AccountRules.migrate(profiles: [profile("/Users/y/.claude-work", "Work", color: 1)], home: home,
                                            codexFolderExists: { _ in false })
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
        XCTAssertTrue(accounts[0].isDefault)
        let empty = AccountRules.migrate(profiles: [], home: home, codexFolderExists: { _ in false })
        XCTAssertEqual(empty.map { $0.id }, ["default"])
        XCTAssertEqual(empty[0].claudeDir, "/Users/y/.claude")
        XCTAssertEqual(empty[0].codexHome, "/Users/y/.codex")
    }

    func testFirstRunKeepsTheNameKeelAlreadyKnewForTheDefaultFolder() {
        let accounts = AccountRules.migrate(profiles: [profile("/Users/y/.claude/", "Main", color: 2),
                                                       profile("/Users/y/.claude-work", "Work")],
                                            home: home, codexFolderExists: { _ in false })
        XCTAssertEqual(accounts.count, 1)
        XCTAssertEqual(accounts[0].label, "Main")
    }

    func testFirstRunNeverMakesAnAccountForAFolderOutsideHome() {
        let accounts = AccountRules.migrate(profiles: [profile("/work/claude-x", "X")], home: home,
                                            codexFolderExists: { _ in true })
        XCTAssertNil(accounts.first { $0.claudeDir == "/work/claude-x" })
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
    }

    func testFoldersTendFoundButNoAccountUsesAreListed() {
        let accounts = [account("default", "Default", dir: "/Users/y/.claude", isDefault: true)]
        let profiles = [profile("/Users/y/.claude", "Default"), profile("/Users/y/.claude-new", "New")]
        XCTAssertEqual(AccountRules.unlisted(profiles: profiles, accounts: accounts).map { $0.dir }, ["/Users/y/.claude-new"])
    }

    func testAccountMigrationUsesTheDiskThroughAccountDiscovery() throws {
        let fm = FileManager.default
        let tmp = NSTemporaryDirectory() + "tend-mig-" + UUID().uuidString
        try fm.createDirectory(atPath: tmp + "/.codex-work", withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: tmp) }
        let profiles = [ClaudeProfile(dir: tmp + "/.claude", label: "Default", colorIndex: 0, isConnected: false, isDefault: true),
                        ClaudeProfile(dir: tmp + "/.claude-work", label: "Work", colorIndex: 1, isConnected: false, isDefault: false)]
        let accounts = AccountDiscovery(paths: Paths(home: tmp)).migrate(profiles: profiles)
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
        XCTAssertEqual(accounts.first?.codexHome, tmp + "/.codex")
    }

    // MARK: - Add account

    func testProposalNamesTheTwoFolders() {
        let proposal = AccountRules.proposal(name: "Client X", home: home, accounts: [], exists: { _ in false })
        XCTAssertEqual(proposal?.id, "client-x")
        XCTAssertEqual(proposal?.label, "Client X")
        XCTAssertEqual(proposal?.claudeDir, "/Users/y/.claude-client-x")
        XCTAssertEqual(proposal?.codexHome, "/Users/y/.codex-client-x")
        XCTAssertEqual(proposal?.createClaudeDir, true)
        XCTAssertEqual(proposal?.createCodexHome, true)
    }

    func testProposalUsesFoldersThatAlreadyExistAsTheyAre() {
        let existing: Set<String> = ["/Users/y/.codex-client-x"]
        let proposal = AccountRules.proposal(name: "Client X", home: home, accounts: [], exists: { existing.contains($0) })
        XCTAssertEqual(proposal?.createClaudeDir, true)
        XCTAssertEqual(proposal?.createCodexHome, false)
    }

    func testWithoutCodexNoCodexFolderIsMade() {
        // Codex is not on this Mac: the Claude folder is made, the Codex one is not (no Codex buttons later either).
        let proposal = AccountRules.proposal(name: "Work", home: home, accounts: [], codexInUse: false, exists: { _ in false })
        XCTAssertEqual(proposal?.createClaudeDir, true)
        XCTAssertEqual(proposal?.createCodexHome, false)
        XCTAssertEqual(proposal?.codexHome, "/Users/y/.codex-work")   // the name it would have, for later
        // After Add the account is paired only with a Codex folder that is there.
        if let made = proposal {
            XCTAssertNil(AccountRules.codexHomeAfterAdd(made, exists: { _ in false }))
            XCTAssertEqual(AccountRules.codexHomeAfterAdd(made, exists: { $0 == "/Users/y/.codex-work" }), "/Users/y/.codex-work")
        } else {
            XCTFail("no proposal")
        }
        // With Codex, nothing changed.
        XCTAssertEqual(AccountRules.proposal(name: "Work", home: home, accounts: [], exists: { _ in false })?.createCodexHome, true)
    }

    func testCodexIsInUseWhenTheProgramOrAFolderIsThere() {
        XCTAssertTrue(AccountRules.codexInUse(programFound: true, codexFolders: [], exists: { _ in false }))
        XCTAssertTrue(AccountRules.codexInUse(programFound: false, codexFolders: ["/Users/y/.codex"],
                                              exists: { $0 == "/Users/y/.codex" }))
        XCTAssertFalse(AccountRules.codexInUse(programFound: false, codexFolders: ["/Users/y/.codex"], exists: { _ in false }))
    }

    func testProposalAvoidsAnIdOrFolderAnAccountAlreadyHas() {
        let taken = [account("work", "Work")]
        XCTAssertEqual(AccountRules.proposal(name: "Work!", home: home, accounts: taken, exists: { _ in false })?.id, "work-2")
        // Another account already uses the folder .claude-team under a different id.
        let odd = [Account(id: "t", label: "T", colorIndex: 0, claudeDir: "/Users/y/.claude-team", codexHome: nil, isDefault: false)]
        XCTAssertEqual(AccountRules.proposal(name: "Team", home: home, accounts: odd, exists: { _ in false })?.id, "team-2")
    }

    func testProposalForAnEmptyNameIsNil() {
        XCTAssertNil(AccountRules.proposal(name: "  \n ", home: home, accounts: [], exists: { _ in false }))
    }

    func testNextColorFillsGapsFirst() {
        XCTAssertEqual(AccountRules.nextColorIndex(accounts: []), 0)
        XCTAssertEqual(AccountRules.nextColorIndex(accounts: [account("a", "A", color: 0)]), 1)
        XCTAssertEqual(AccountRules.nextColorIndex(accounts: [account("a", "A", color: 0), account("b", "B", color: 2)]), 1)
        let all = [account("a", "A", color: 0), account("b", "B", color: 1), account("c", "C", color: 2), account("d", "D", color: 0)]
        XCTAssertEqual(AccountRules.nextColorIndex(accounts: all), 1)
    }

    // MARK: - Active account and Codex choices

    func testActiveAccountFallsBackToDefaultThenFirst() {
        let list = [account("work", "Work"), account("default", "Default", dir: "/Users/y/.claude", isDefault: true)]
        XCTAssertEqual(AccountRules.active(accounts: list, activeId: "work")?.id, "work")
        XCTAssertEqual(AccountRules.active(accounts: list, activeId: "gone")?.id, "default")
        XCTAssertEqual(AccountRules.active(accounts: list, activeId: nil)?.id, "default")
        XCTAssertEqual(AccountRules.active(accounts: [account("work", "Work")], activeId: nil)?.id, "work")
        XCTAssertNil(AccountRules.active(accounts: [], activeId: "work"))
    }

    func testCodexChoicesAreSortedWithTheDefaultFirstAndHaveNoRepeats() {
        let list = [account("work", "Work", codex: "/Users/y/.codex-work/")]
        let choices = AccountRules.codexHomeChoices(discovered: ["/Users/y/.codex-zed", "/Users/y/.codex"],
                                                    seen: ["/Users/y/.codex-alpha"], accounts: list, home: home)
        XCTAssertEqual(choices, ["/Users/y/.codex", "/Users/y/.codex-alpha", "/Users/y/.codex-work", "/Users/y/.codex-zed"])
    }

    // MARK: - Which account does a session belong to?

    func testSessionsAreMatchedByFolder() {
        let list = [account("default", "Default", dir: "/Users/y/.claude", codex: "/Users/y/.codex", isDefault: true),
                    account("work", "Work", codex: "/Users/y/.codex-work")]
        XCTAssertEqual(AccountRules.account(forClaudeDir: nil, accounts: list, defaultClaudeDir: "/Users/y/.claude")?.id, "default")
        XCTAssertEqual(AccountRules.account(forClaudeDir: "", accounts: list, defaultClaudeDir: "/Users/y/.claude")?.id, "default")
        XCTAssertEqual(AccountRules.account(forClaudeDir: "/Users/y/.claude-work/", accounts: list, defaultClaudeDir: "/Users/y/.claude")?.id, "work")
        XCTAssertNil(AccountRules.account(forClaudeDir: "/elsewhere", accounts: list, defaultClaudeDir: "/Users/y/.claude"))
        XCTAssertEqual(AccountRules.account(forCodexHome: nil, accounts: list, defaultCodexHome: "/Users/y/.codex")?.id, "default")
        XCTAssertEqual(AccountRules.account(forCodexHome: "/Users/y/.codex-work", accounts: list, defaultCodexHome: "/Users/y/.codex")?.id, "work")
        XCTAssertNil(AccountRules.account(forCodexHome: "/nowhere", accounts: list, defaultCodexHome: "/Users/y/.codex"))
    }

    // MARK: - Environment

    func testEnvironmentOfAccounts() {
        let standard = AccountRules.environment(for: account("default", "Default", dir: "/Users/y/.claude", codex: "/Users/y/.codex", isDefault: true), home: home)
        XCTAssertNil(standard.claudeConfigDir)
        XCTAssertNil(standard.codexHome)
        XCTAssertEqual(standard.label, "Personal", "the name the UI shows (AccountText.displayName)")
        let work = AccountRules.environment(for: account("work", "Work", codex: "/Users/y/.codex-work"), home: home)
        XCTAssertEqual(work.claudeConfigDir, "/Users/y/.claude-work")
        XCTAssertEqual(work.codexHome, "/Users/y/.codex-work")
        let noCodex = AccountRules.environment(for: account("lab", "Lab"), home: home)
        XCTAssertNil(noCodex.codexHome)
    }

    func testEnvironmentLabelHasNoLineBreaks() {
        let odd = Account(id: "odd", label: "A\nB", colorIndex: 0, claudeDir: "/Users/y/.claude-odd", codexHome: nil, isDefault: false)
        XCTAssertEqual(AccountRules.environment(for: odd, home: home).label, "A B")
    }

    // MARK: - Shared login

    func testAccountsWithTheSameEmailAreGrouped() {
        let list = [account("work", "Work"), account("personal", "Personal"), account("lab", "Lab")]
        let identities = ["work": ClaudeIdentity(emailAddress: "Me@Example.com"),
                          "personal": ClaudeIdentity(emailAddress: "me@example.com "),
                          "lab": ClaudeIdentity(emailAddress: "other@example.com")]
        let groups = AccountRules.sharedLoginGroups(accounts: list, identities: identities)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].map { $0.id }, ["work", "personal"])
    }

    func testDifferentOrMissingEmailsAreNotGrouped() {
        let list = [account("work", "Work"), account("personal", "Personal")]
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: list, identities: [
            "work": ClaudeIdentity(emailAddress: "a@x.com"), "personal": ClaudeIdentity(emailAddress: "b@x.com")]).isEmpty)
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: list, identities: [
            "work": ClaudeIdentity(displayName: "Me"), "personal": ClaudeIdentity(displayName: "Me")]).isEmpty)
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: list, identities: [:]).isEmpty)
    }

    func testTwoAccountsOnTheSameFolderAreNotASharedLogin() {
        // A hand-edited config.json lists ~/.claude-work twice: one folder, one .claude.json, one login.
        let list = [account("work", "Work"), account("work-copy", "Work copy", dir: "/Users/y/.claude-work/")]
        let same = ["work": ClaudeIdentity(emailAddress: "me@work.com"),
                    "work-copy": ClaudeIdentity(emailAddress: "me@work.com")]
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: list, identities: same).isEmpty)
        // A third account in another folder with the same email is a shared login, named once per folder.
        let three = list + [account("personal", "Personal")]
        var identities = same
        identities["personal"] = ClaudeIdentity(emailAddress: "ME@work.com")
        let groups = AccountRules.sharedLoginGroups(accounts: three, identities: identities)
        XCTAssertEqual(groups.map { $0.map { $0.id } }, [["work", "personal"]])
        // Sessions in that folder belong to the first account that lists it.
        XCTAssertEqual(AccountRules.account(forClaudeDir: "/Users/y/.claude-work", accounts: list,
                                            defaultClaudeDir: "/Users/y/.claude")?.id, "work")
    }

    func testWorkInTheDefaultFolderAndAPersonalAccount() {
        // The user's setup: work stays in ~/.claude (no CLAUDE_CONFIG_DIR), personal is added next to it.
        let work = account("default", "Work", dir: "/Users/y/.claude", codex: "/Users/y/.codex", isDefault: true)
        let personal = AccountRules.proposal(name: "Personal", home: home, accounts: [work], exists: { _ in false })
        XCTAssertEqual(personal?.id, "personal")
        XCTAssertEqual(personal?.claudeDir, "/Users/y/.claude-personal")
        XCTAssertEqual(personal?.codexHome, "/Users/y/.codex-personal")
        let added = Account(id: "personal", label: "Personal", colorIndex: 1, claudeDir: "/Users/y/.claude-personal",
                            codexHome: "/Users/y/.codex-personal", isDefault: false)
        let list = [work, added]
        // A session with no CLAUDE_CONFIG_DIR (or one set to ~/.claude by hand) is Work; the personal folder is Personal.
        XCTAssertEqual(AccountRules.account(forClaudeDir: nil, accounts: list, defaultClaudeDir: "/Users/y/.claude")?.id, "default")
        XCTAssertEqual(AccountRules.account(forClaudeDir: "/Users/y/.claude/", accounts: list, defaultClaudeDir: "/Users/y/.claude")?.id, "default")
        XCTAssertEqual(AccountRules.account(forClaudeDir: "/Users/y/.claude-personal", accounts: list, defaultClaudeDir: "/Users/y/.claude")?.id, "personal")
        XCTAssertEqual(AccountRules.account(forCodexHome: nil, accounts: list, defaultCodexHome: "/Users/y/.codex")?.id, "default")
        XCTAssertEqual(AccountRules.account(forCodexHome: "/Users/y/.codex-personal/", accounts: list, defaultCodexHome: "/Users/y/.codex")?.id, "personal")
        // Different emails: no warning.
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: list, identities: [
            "default": ClaudeIdentity(emailAddress: "me@work.com"),
            "personal": ClaudeIdentity(emailAddress: "me@home.com")]).isEmpty)
    }

    func testProposalNeverReusesACodexFolderAnotherAccountHas() {
        // Lab was paired with ~/.codex-personal by hand: a new "Personal" must not sign in to that Codex.
        let lab = account("lab", "Lab", codex: "/Users/y/.codex-personal")
        let proposal = AccountRules.proposal(name: "Personal", home: home, accounts: [lab], exists: { _ in false })
        XCTAssertEqual(proposal?.id, "personal-2")
        XCTAssertEqual(proposal?.claudeDir, "/Users/y/.claude-personal-2")
        XCTAssertEqual(proposal?.codexHome, "/Users/y/.codex-personal-2")
    }

    func testTheWarningSaysWhatToDo() {
        let text = AccountRules.sharedLoginWarning(labels: ["Work", "Personal"])
        XCTAssertEqual(text, "Work and Personal are signed in to the same Claude account. If you use these folders with one login on purpose, count them as one account. If not, the browser was probably still signed in to that account: sign out of claude.ai in your browser, or use a private window, then press Sign in again. A variable set for every terminal can also cause it (listed below if Keel found one).")
        // It no longer blames Claude Code for keeping one login for all folders: each folder has its own.
        XCTAssertFalse(text.contains("versions"))
        // The browser decides the account (anthropics/claude-code#87922), so the fix starts there.
        XCTAssertTrue(text.contains("sign out of claude.ai in your browser"))
        // One login, one account: counting them as one comes first.
        XCTAssertTrue(text.contains("count them as one account"))
        XCTAssertTrue(AccountRules.sharedLoginWarning(labels: ["A", "B", "C"]).hasPrefix("A, B and C are signed in"))
    }
}
