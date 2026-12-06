// AccountNamingTests.swift
// Tests for asking the user to name a setup Keel found: which accounts need a name, the order they are
// asked in, the name chips, the organisation taken from an email domain, unique labels and the new
// `confirmedAccountNames` setting.
import XCTest
@testable import KeelCore

final class AccountNamingTests: XCTestCase {

    private func account(_ id: String, _ label: String, dir: String? = nil, isDefault: Bool = false) -> Account {
        Account(id: id, label: label, colorIndex: 0, claudeDir: dir ?? "/Users/y/.claude-\(id)",
                codexHome: nil, isDefault: isDefault)
    }

    private let defaultAccount = Account(id: "default", label: "Default", colorIndex: 0,
                                         claudeDir: "/Users/y/.claude", codexHome: "/Users/y/.codex",
                                         isDefault: true)

    // MARK: - needsNaming

    func testAutomaticLabels() {
        XCTAssertEqual(AccountRules.automaticLabel(claudeDir: "/Users/y/.claude", isDefault: true), "Default")
        XCTAssertEqual(AccountRules.automaticLabel(claudeDir: "/Users/y/.claude", isDefault: false), "Default")
        XCTAssertEqual(AccountRules.automaticLabel(claudeDir: "/Users/y/.claude-work", isDefault: false), "Work")
        XCTAssertEqual(AccountRules.automaticLabel(claudeDir: "/Users/y/.claude-client-x/", isDefault: false), "Client-x")
        XCTAssertEqual(AccountRules.automaticLabel(claudeDir: "/Users/y/.claude-" + String(repeating: "a", count: 40),
                                                   isDefault: false).count, 24)
    }

    func testDefaultAccountStillCalledDefaultNeedsNaming() {
        XCTAssertTrue(AccountRules.needsNaming(account: defaultAccount, confirmed: []))
    }

    func testFoundProfileWithItsAutomaticLabelNeedsNaming() {
        XCTAssertTrue(AccountRules.needsNaming(account: account("work", "Work"), confirmed: []))
    }

    func testConfirmedAccountNeverNeedsNaming() {
        XCTAssertFalse(AccountRules.needsNaming(account: defaultAccount, confirmed: ["default"]))
        XCTAssertFalse(AccountRules.needsNaming(account: account("work", "Work"), confirmed: ["other", "work"]))
    }

    func testAccountTheUserRenamedCountsAsConfirmed() {
        var renamed = defaultAccount
        renamed.label = "Work"
        XCTAssertFalse(AccountRules.needsNaming(account: renamed, confirmed: []))
        XCTAssertFalse(AccountRules.needsNaming(account: account("work", "Office"), confirmed: []))
        // A name from the older profile list (0.3.0) is the user's too.
        XCTAssertFalse(AccountRules.needsNaming(account: account("client-x", "Client X"), confirmed: []))
    }

    func testAccountsNeedingNameAreOrderedDefaultFirstThenListOrder() {
        let list = [account("work", "Work"), account("zed", "Zed"), defaultAccount, account("amy", "Amy"),
                    account("done", "Done")]
        let pending = AccountRules.accountsNeedingName(accounts: list, confirmed: ["done"])
        XCTAssertEqual(pending.map { $0.id }, ["default", "work", "zed", "amy"])
        XCTAssertEqual(AccountRules.accountsNeedingName(accounts: list, confirmed: ["default", "work", "zed", "amy", "done"]).count, 0)
    }

    // MARK: - nameSuggestions and orgName

    func testSuggestionsForAWorkDomain() {
        XCTAssertEqual(AccountRules.nameSuggestions(email: "me@acme.com", currentLabel: "Default"),
                       ["Work", "Personal", "Acme"])
    }

    func testPersonalMailDomainGivesNoOrganisation() {
        XCTAssertEqual(AccountRules.nameSuggestions(email: "me@gmail.com", currentLabel: "Default"),
                       ["Work", "Personal"])
        for domain in ["googlemail.com", "icloud.com", "me.com", "mac.com", "outlook.com", "hotmail.com", "live.com",
                       "yahoo.com", "yahoo.co.uk", "proton.me", "protonmail.com", "hey.com", "fastmail.com",
                       "aol.com", "gmx.de", "gmx.net", "zoho.com", "mail.gmail.com"] {
            XCTAssertNil(AccountRules.orgName(fromEmail: "a@" + domain), domain)
        }
    }

    func testSecondLevelSuffixAndSubdomains() {
        XCTAssertEqual(AccountRules.nameSuggestions(email: "a@acme.co.uk", currentLabel: "Default"),
                       ["Work", "Personal", "Acme"])
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@mail.acme.co.uk"), "Acme")
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@eu.mail.acme.com"), "Acme")
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@acme.com.au"), "Acme")
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@acme.co.in"), "Acme")
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@acme.co.jp"), "Acme")
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@acme.com.br"), "Acme")
        XCTAssertEqual(AccountRules.orgName(fromEmail: "A@ACME.IO"), "Acme")
    }

    func testTwoLabelSuffixesAndMoreMailProviders() {
        for domain in ["acme.co.nz", "acme.com.sg", "acme.co.za", "acme.org.uk", "acme.co"] {
            XCTAssertEqual(AccountRules.orgName(fromEmail: "a@" + domain), "Acme", domain)
        }
        XCTAssertEqual(AccountRules.orgName(fromEmail: "a@uni.ac.uk"), "Uni")
        for domain in ["hotmail.co.uk", "outlook.de", "live.co.uk", "hotmail.fr", "pm.me", "protonmail.ch",
                       "yahoo.co.jp", "rediffmail.com", "mail.com"] {
            XCTAssertNil(AccountRules.orgName(fromEmail: "a@" + domain), domain)
        }
    }

    func testNoUsableEmailGivesNoOrganisation() {
        XCTAssertNil(AccountRules.orgName(fromEmail: nil))
        XCTAssertNil(AccountRules.orgName(fromEmail: ""))
        XCTAssertNil(AccountRules.orgName(fromEmail: "nobody"))
        XCTAssertNil(AccountRules.orgName(fromEmail: "a@localhost"))
        XCTAssertNil(AccountRules.orgName(fromEmail: "a@co.uk"))
        XCTAssertNil(AccountRules.orgName(fromEmail: "a@exa mple.com"))
    }

    func testNilEmailGivesWorkAndPersonal() {
        XCTAssertEqual(AccountRules.nameSuggestions(email: nil, currentLabel: "Default"), ["Work", "Personal"])
    }

    func testCurrentNameIsAChipUnlessItIsDefault() {
        XCTAssertEqual(AccountRules.nameSuggestions(email: nil, currentLabel: "Client X"),
                       ["Work", "Personal", "Client X"])
        XCTAssertEqual(AccountRules.nameSuggestions(email: nil, currentLabel: "default"), ["Work", "Personal"])
    }

    func testChipsAreDeduplicatedIgnoringCaseAndLimitedToFour() {
        XCTAssertEqual(AccountRules.nameSuggestions(email: nil, currentLabel: "work"), ["Work", "Personal"])
        XCTAssertEqual(AccountRules.nameSuggestions(email: "a@personal.dev", currentLabel: "Default"),
                       ["Work", "Personal"])
        let all = AccountRules.nameSuggestions(email: "a@acme.com", currentLabel: "Client X")
        XCTAssertEqual(all, ["Work", "Personal", "Acme", "Client X"])
        XCTAssertLessThanOrEqual(all.count, 4)
    }

    func testOrganisationNameIsCleanedAndCut() {
        let long = "a@" + String(repeating: "b", count: 40) + ".com"
        XCTAssertEqual(AccountRules.orgName(fromEmail: long)?.count, 24)
    }

    // MARK: - seededConfirmedNames

    func testSeededConfirmedNames() {
        let personal = account("personal", "Personal")
        let work = account("work", "Work")
        let client = account("client", "Client")
        let labels = ["/Users/y/.claude": "Default",
                      "/Users/y/.claude-personal": "Personal",
                      "/Users/y/.claude-client/": "Client"]
        let list = [defaultAccount, personal, work, client]
        // The default account is not seeded, a named folder is, a folder with no entry is not, and a
        // trailing slash in a key still matches.
        XCTAssertEqual(AccountRules.seededConfirmedNames(accounts: list, profileLabels: labels, confirmed: []),
                       ["personal", "client"])
        // An id that is already confirmed is not repeated, and the confirmed list keeps its order.
        XCTAssertEqual(AccountRules.seededConfirmedNames(accounts: list, profileLabels: labels, confirmed: ["client", "x"]),
                       ["client", "x", "personal"])
        XCTAssertEqual(AccountRules.seededConfirmedNames(accounts: list, profileLabels: [:], confirmed: []), [])
    }

    // MARK: - uniqueLabel

    func testUniqueLabel() {
        let list = [account("work", "Work"), account("work-2", "Work 2")]
        XCTAssertEqual(AccountRules.uniqueLabel("Home", accounts: list), "Home")
        XCTAssertEqual(AccountRules.uniqueLabel("work", accounts: list), "work 3")
        XCTAssertEqual(AccountRules.uniqueLabel("Work", accounts: list, exceptId: "work"), "Work")
        let longName = String(repeating: "x", count: 24)
        let taken = [account("x", longName)]
        let unique = AccountRules.uniqueLabel(longName, accounts: taken)
        XCTAssertLessThanOrEqual(unique.count, 24)
        XCTAssertTrue(unique.hasSuffix(" 2"))
    }

    // MARK: - Config.confirmedAccountNames

    func testConfirmedNamesDefaultToEmpty() throws {
        XCTAssertEqual(Config().confirmedAccountNames, [])
        let decoded = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.confirmedAccountNames, [])
    }

    func testConfirmedNamesDecodeTolerantly() throws {
        let wrongType = try JSONDecoder().decode(Config.self, from: Data("{\"confirmedAccountNames\": 7}".utf8))
        XCTAssertEqual(wrongType.confirmedAccountNames, [])
        let mixed = try JSONDecoder().decode(Config.self, from: Data("{\"confirmedAccountNames\": [\"a\", 3, \"b\"]}".utf8))
        XCTAssertEqual(mixed.confirmedAccountNames, [])
        let repeated = try JSONDecoder().decode(
            Config.self, from: Data("{\"confirmedAccountNames\": [\"a\", \"\", \"b\", \"a\"]}".utf8))
        XCTAssertEqual(repeated.confirmedAccountNames, ["a", "b"])
    }

    func testConfirmedNamesRoundTrip() throws {
        let original = Config(confirmedAccountNames: ["default", "work"])
        let data = try JSONEncoder().encode(original)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(back.confirmedAccountNames, ["default", "work"])
        XCTAssertEqual(back, original)
    }
}
