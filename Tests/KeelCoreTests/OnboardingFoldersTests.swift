// OnboardingFoldersTests.swift
// The setup's folders step as pure rules: when it shows, who a folder is signed in to, the choice ticked at first
// (same login -> Part of, different login -> Separate account, anything unknown -> Ignore), the words, the
// eyebrows with the extra step, the flow state's picks, and the "Part of" links in Config (tolerant decoding).
import XCTest
@testable import KeelCore

final class OnboardingFoldersTests: XCTestCase {
    private typealias F = OnboardingFolders

    private let home = "/Users/someone"
    private var defaultDir: String { home + "/.claude" }
    private var personalDir: String { home + "/.claude-personal" }

    private func account(_ id: String, _ dir: String, isDefault: Bool = false) -> Account {
        Account(id: id, label: id.capitalized, colorIndex: 0, claudeDir: dir, codexHome: nil, isDefault: isDefault)
    }

    // MARK: - When the step shows

    func testTheStepShowsWhenThereIsAFolderOrAnAccountBesidesClaude() {
        let main = OnboardingFolder(dir: defaultDir, label: "Default", isDefault: true, isAccount: true)
        XCTAssertFalse(F.showsStep([main]), "only ~/.claude: nothing to ask")
        let found = OnboardingFolder(dir: personalDir, label: "Personal")
        XCTAssertTrue(F.showsStep([main, found]))
        let added = OnboardingFolder(dir: personalDir, label: "Personal", isAccount: true)
        XCTAssertTrue(F.showsStep([main, added]), "an account has choices too: stays, part of another, or off the list")
        XCTAssertFalse(main.hasChoice)
        XCTAssertTrue(found.hasChoice)
        XCTAssertTrue(added.hasChoice)
        XCTAssertTrue(found.isFound)
        XCTAssertFalse(added.isFound)
        XCTAssertFalse(main.isFound)
        XCTAssertTrue(SetupSteps.applies(.folders, facts: SetupStepFacts(hasFoldersToChoose: F.showsStep([main, added]))))
        XCTAssertFalse(SetupSteps.applies(.folders, facts: SetupStepFacts(hasFoldersToChoose: F.showsStep([main]))))
    }

    func testTheTitleSaysFoundOnlyWhileAFolderIsNotAnAccount() {
        let main = OnboardingFolder(dir: defaultDir, label: "Default", isDefault: true, isAccount: true)
        let found = OnboardingFolder(dir: personalDir, label: "Personal")
        let added = OnboardingFolder(dir: personalDir, label: "Personal", isAccount: true)
        XCTAssertEqual(F.stepTitle(for: [main, found]), "Keel found more Claude folders")
        XCTAssertEqual(F.stepTitle(for: [main, added]), "Your Claude folders")
    }

    // MARK: - Accounts on the step

    func testAnAccountsRowStaysWhatItIsUnlessItSharesALogin() {
        let main = account("default", defaultDir, isDefault: true)
        let work = account("work", home + "/.claude-work")
        let personal = account("personal", personalDir)
        let rows = F.accountRows(accounts: [main, work, personal], merges: [], picks: [:])
        XCTAssertEqual(rows.map { $0.account.id }, ["work", "personal"], "~/.claude's account has no row of its own here")
        XCTAssertEqual(rows.map { $0.choice }, [.separate, .separate], "what it is now")
        XCTAssertEqual(rows.map { $0.into?.id }, ["default", "default"], "Part of means ~/.claude's account")
        XCTAssertEqual(rows.map { $0.reason }, [nil, nil])
        XCTAssertEqual(F.accountChanges(rows), [], "nothing changes until the person picks")
    }

    func testAnAccountOnTheSameLoginStartsAsPartOfWithTheReason() {
        let main = account("default", defaultDir, isDefault: true)
        let work = account("work", home + "/.claude-work")
        let work2 = account("work2", home + "/.claude-work2")
        // Work and Work 2 seem to share one login (not ~/.claude's): Work 2 is offered as part of Work.
        let merges = [AccountMerge(account: work2, into: work)]
        let rows = F.accountRows(accounts: [main, work, work2], merges: merges, picks: [:])
        let row = rows.last
        XCTAssertEqual(row?.choice, .partOf)
        XCTAssertEqual(row?.into?.id, "work")
        XCTAssertEqual(row?.reason, "Signed in as the same login as Work")
        XCTAssertEqual(F.choiceTitle(.partOf, defaultLabel: "Work"), "Part of Work")
        XCTAssertEqual(F.accountChanges(rows), [OnboardingAccountChange(account: work2, kind: .partOf(intoId: "work"))])
        // The person keeps it separate: nothing changes, the reason still shows.
        let kept = F.accountRows(accounts: [main, work, work2], merges: merges, picks: [work2.claudeDir: .separate])
        XCTAssertEqual(kept.last?.choice, .separate)
        XCTAssertEqual(kept.last?.reason, "Signed in as the same login as Work")
        XCTAssertEqual(F.accountChanges(kept), [])
    }

    func testAccountChangesFollowAChainAndDropAPartOfAnAccountLeavingTheList() {
        let main = account("default", defaultDir, isDefault: true)
        let work = account("work", home + "/.claude-work")
        let work2 = account("work2", home + "/.claude-work2")
        let old = account("old", home + "/.claude-old")
        let merges = [AccountMerge(account: work2, into: work)]
        // Work is counted as part of ~/.claude's account, Work 2 part of Work: Work 2 ends up with ~/.claude's account.
        var rows = F.accountRows(accounts: [main, work, work2, old], merges: merges,
                                 picks: [work.claudeDir: .partOf, old.claudeDir: .ignore])
        XCTAssertEqual(F.accountChanges(rows), [
            OnboardingAccountChange(account: work, kind: .partOf(intoId: "default")),
            OnboardingAccountChange(account: work2, kind: .partOf(intoId: "default")),
            OnboardingAccountChange(account: old, kind: .remove)
        ], "every Part of first, then the accounts that leave the list")
        // Work leaves the list: Work 2 is not counted as part of an account that is going away.
        rows = F.accountRows(accounts: [main, work, work2], merges: merges, picks: [work.claudeDir: .ignore])
        XCTAssertEqual(F.accountChanges(rows), [OnboardingAccountChange(account: work, kind: .remove)])
    }

    func testTheAccountWords() {
        XCTAssertEqual(F.accountCaption(.separate, label: "Work", into: "Personal"),
                       "Work stays its own account, with its own limits.")
        XCTAssertEqual(F.accountCaption(.partOf, label: "Work", into: "Personal"),
                       "Keel counts Work as part of Personal: one account, one set of limits. You confirm it next.")
        XCTAssertEqual(F.accountCaption(.ignore, label: "Work", into: "Personal"),
                       "Keel takes Work off its list. No folder or sign-in is deleted. You confirm it next.")
        XCTAssertEqual(F.accountChangesTitle(count: 2), "Change 2 accounts in Keel\u{2019}s list?")
        XCTAssertEqual(F.accountChangeLine(label: "Work", into: "Personal"),
                       "Count Work as part of Personal: its sessions and limits show under Personal.")
        XCTAssertEqual(F.accountChangeLine(label: "Old", into: nil), "Remove Old from Keel\u{2019}s list. Its folder stays.")
    }

    // MARK: - Who a folder is signed in to

    func testClaudeCodesOwnAnswerWinsOverTheEmail() {
        XCTAssertEqual(F.login(authLoggedIn: false, email: "me@x.com", hasLogin: true), .notSignedIn,
                       "a stale email after a logout is not signed in")
        XCTAssertEqual(F.login(authLoggedIn: true, email: " me@x.com ", hasLogin: true), .signedIn(email: "me@x.com"))
        XCTAssertEqual(F.login(authLoggedIn: true, email: nil, hasLogin: nil), .signedIn(email: nil))
    }

    func testWithoutAnAnswerTheEmailStandsInOrKeelCannotTell() {
        XCTAssertEqual(F.login(authLoggedIn: nil, email: "me@x.com", hasLogin: true), .signedIn(email: "me@x.com"))
        XCTAssertEqual(F.login(authLoggedIn: nil, email: nil, hasLogin: false), .notSignedIn)
        XCTAssertEqual(F.login(authLoggedIn: nil, email: "", hasLogin: nil), .unknown)
    }

    func testTheLoginLine() {
        XCTAssertEqual(F.loginLine(.checking), "Checking\u{2026}")
        XCTAssertEqual(F.loginLine(.signedIn(email: "me@x.com")), "Signed in as me@x.com")
        XCTAssertEqual(F.loginLine(.signedIn(email: nil)), "Signed in")
        XCTAssertEqual(F.loginLine(.notSignedIn), "Not signed in to Claude yet")
        XCTAssertEqual(F.loginLine(.unknown), "Couldn\u{2019}t check")
    }

    func testTheSessionsLine() {
        XCTAssertEqual(F.sessionsLine(0), "No sessions running")
        XCTAssertEqual(F.sessionsLine(1), "1 session running")
        XCTAssertEqual(F.sessionsLine(3), "3 sessions running")
    }

    // MARK: - The choice ticked at first

    func testTheSameLoginAsClaudeIsSameAsDefault() {
        // The friend's case: ~/.claude and ~/.claude-personal signed in to one Claude login.
        let choice = F.defaultChoice(login: .signedIn(email: "Me@X.com"), defaultLogin: .signedIn(email: "me@x.com"),
                                     linked: false, isReplay: false)
        XCTAssertEqual(choice, .partOf)
    }

    func testADifferentLoginIsASeparateAccount() {
        XCTAssertEqual(F.defaultChoice(login: .signedIn(email: "me@home.com"), defaultLogin: .signedIn(email: "me@work.com"),
                                       linked: false, isReplay: false), .separate)
        XCTAssertEqual(F.defaultChoice(login: .signedIn(email: "me@home.com"), defaultLogin: .notSignedIn,
                                       linked: false, isReplay: false), .separate,
                       "signed in where ~/.claude is signed out: a different login")
    }

    func testAnythingKeelCannotTellIsIgnore() {
        let known = OnboardingFolderLogin.signedIn(email: "me@work.com")
        let cases: [(OnboardingFolderLogin, OnboardingFolderLogin)] = [
            (.checking, known), (.notSignedIn, known), (.unknown, known), (.signedIn(email: nil), known),
            (known, .checking), (known, .unknown), (known, .signedIn(email: nil))
        ]
        for (folder, main) in cases {
            XCTAssertEqual(F.defaultChoice(login: folder, defaultLogin: main, linked: false, isReplay: false), .ignore,
                           "\(folder) vs \(main)")
        }
    }

    func testAReplayKeepsWhatIsThere() {
        let same = OnboardingFolderLogin.signedIn(email: "me@x.com")
        XCTAssertEqual(F.defaultChoice(login: same, defaultLogin: same, linked: false, isReplay: true), .ignore,
                       "a replay never adds or links anything by itself")
        XCTAssertEqual(F.defaultChoice(login: .unknown, defaultLogin: .unknown, linked: true, isReplay: true),
                       .partOf)
        XCTAssertEqual(F.defaultChoice(login: .unknown, defaultLogin: .unknown, linked: true, isReplay: false),
                       .partOf)
    }

    func testTheFolderTheShellUsesStartsAsASeparateAccount() {
        // ~/.zshrc exports CLAUDE_CONFIG_DIR=~/.claude-personal: the person works there today.
        let same = OnboardingFolderLogin.signedIn(email: "me@x.com")
        XCTAssertEqual(F.defaultChoice(login: same, defaultLogin: same, linked: false, isReplay: false,
                                       usedByShell: true), .separate, "even on the same login as ~/.claude")
        XCTAssertEqual(F.defaultChoice(login: .unknown, defaultLogin: .unknown, linked: false, isReplay: false,
                                       usedByShell: true, looksLikeCopy: true), .separate,
                       "the shell uses it, whatever its name")
        XCTAssertEqual(F.defaultChoice(login: .unknown, defaultLogin: .unknown, linked: false, isReplay: true,
                                       usedByShell: true), .ignore, "a replay still adds nothing by itself")
    }

    func testACopyStartsAsIgnoreWhateverItsLogin() {
        let same = OnboardingFolderLogin.signedIn(email: "me@x.com")
        let other = OnboardingFolderLogin.signedIn(email: "other@x.com")
        XCTAssertEqual(F.defaultChoice(login: same, defaultLogin: same, linked: false, isReplay: false,
                                       looksLikeCopy: true), .ignore)
        XCTAssertEqual(F.defaultChoice(login: other, defaultLogin: same, linked: false, isReplay: false,
                                       looksLikeCopy: true), .ignore)
        XCTAssertEqual(F.defaultChoice(login: same, defaultLogin: same, linked: true, isReplay: false,
                                       looksLikeCopy: true), .partOf, "a link the person made stays")
    }

    func testWhichNamesLookLikeACopy() {
        for name in [".claude-backup", ".claude-old", ".claude-OLD2", ".claude_copy", ".claude-bak", ".claude-Archive-2025",
                     ".claude-tmp", ".claude-personal-backup", ".claude.bak"] {
            XCTAssertTrue(F.looksLikeCopy(home + "/" + name), name)
        }
        for name in [".claude-personal", ".claude-work", ".claude-golden", ".claude-bold", ".claude-client-x"] {
            XCTAssertFalse(F.looksLikeCopy(home + "/" + name), name)
        }
        XCTAssertTrue(F.looksLikeCopy(home + "/.claude-backup/"), "a trailing slash does not matter")
    }

    func testTheShellsClaudeConfigDirIsTheLastAssignment() {
        let files: [(path: String, text: String)] = [
            (path: "~/.zprofile", text: "export CLAUDE_CONFIG_DIR=~/.claude-work\n"),
            (path: "~/.zshrc", text: "# mine\nexport PATH=$PATH:/opt/bin\nexport CLAUDE_CONFIG_DIR=\"$HOME/.claude-personal/\"\n")
        ]
        XCTAssertEqual(F.shellConfigDir(files: files, home: home),
                       OnboardingShellFolder(source: "~/.zshrc", dir: personalDir))
        XCTAssertNil(F.shellConfigDir(files: [(path: "~/.zshrc", text: "export PATH=/bin\n")], home: home))
        XCTAssertNil(F.shellConfigDir(files: [(path: "~/.zshrc", text: "export CLAUDE_CONFIG_DIR=$(pick)\n")], home: home),
                     "a value Keel cannot read without running the shell")
    }

    func testTheRowNote() {
        let shell = OnboardingShellFolder(source: "~/.zshrc", dir: personalDir)
        XCTAssertEqual(F.rowNote(dir: personalDir + "/", shell: shell),
                       "Your terminals use this folder today (CLAUDE_CONFIG_DIR in ~/.zshrc).")
        XCTAssertEqual(F.rowNote(dir: home + "/.claude-old", shell: shell), F.looksLikeCopyLine)
        XCTAssertNil(F.rowNote(dir: home + "/.claude-work", shell: shell))
        XCTAssertNil(F.rowNote(dir: home + "/.claude-work", shell: nil))
    }

    func testTheFlowUsesTheShellFolderAndTheCopyRule() {
        var flow = OnboardingFlowState()
        let personal = OnboardingFolder(dir: personalDir, label: "Personal")
        let backup = OnboardingFolder(dir: home + "/.claude-backup", label: "Backup")
        flow.folderLogins[defaultDir] = .signedIn(email: "me@x.com")
        flow.folderLogins[personalDir] = .signedIn(email: "me@x.com")
        flow.folderLogins[backup.dir] = .signedIn(email: "me@x.com")
        XCTAssertEqual(flow.folderChoice(personal, defaultDir: defaultDir, linked: false), .partOf)
        XCTAssertEqual(flow.folderChoice(backup, defaultDir: defaultDir, linked: false), .ignore)
        flow.shellFolder = OnboardingShellFolder(source: "~/.zshrc", dir: personalDir)
        XCTAssertEqual(flow.folderChoice(personal, defaultDir: defaultDir, linked: false), .separate)
    }

    // MARK: - Words

    func testTheChoiceWords() {
        XCTAssertEqual(ClaudeFolderChoice.allCases.map { F.choiceTitle($0, defaultLabel: "Default") },
                       ["Separate account", "Part of Default", "Ignore"])
        XCTAssertEqual(F.choiceTitle(.partOf, defaultLabel: "My main Claude login"), "Part of My main Cla\u{2026}")
        XCTAssertEqual(F.choiceCaption(.ignore, label: "Personal", defaultLabel: "Default"),
                       "Keel leaves Personal alone. You can choose later in Settings > Accounts.")
        XCTAssertEqual(F.choiceCaption(.ignore, label: "Personal", defaultLabel: "Default", inSettings: true),
                       "Keel leaves Personal alone.")
        XCTAssertEqual(F.choiceCaption(.partOf, label: "Personal", defaultLabel: "Work"),
                       "Keel counts Personal as part of Work: one account, one set of limits.")
        XCTAssertNil(F.choiceToast(.separate, label: "Personal", defaultLabel: "Default"))
        XCTAssertEqual(F.choiceToast(.partOf, label: "Personal", defaultLabel: "Default"),
                       "Keel now counts Personal as part of Default.")
        let all = [F.title, F.accountsTitle, F.subtitle, F.defaultStaysLine,
                   F.defaultFoundLine(path: "~/.claude"), F.notChosenCaption, F.sameLoginLine(as: "Work"),
                   F.accountChangesTitle(count: 2), F.accountChangesMessage, F.accountChangesConfirm,
                   F.accountChangeLine(label: "Old", into: nil), F.accountChangeLine(label: "Old", into: "Work")]
            + ClaudeFolderChoice.allCases.map { F.choiceCaption($0, label: "Personal", defaultLabel: "Default") }
            + ClaudeFolderChoice.allCases.map { F.accountCaption($0, label: "Personal", into: "Default") }
        for text in all {
            XCTAssertFalse(text.contains("!"), text)
            XCTAssertFalse(text.lowercased().contains("simply"), text)
            XCTAssertFalse(text.contains(" we "), text)
        }
        XCTAssertEqual(F.defaultFoundLine(path: "~/.claude"), "Keel found your Claude Code folder: ~/.claude")
    }

    // MARK: - The screens with the folders step

    func testTheFoldersStepIsTwoOfFive() {
        XCTAssertEqual(OnboardingModel.eyebrow(.goals, showsFolders: true), "1 of 5")
        XCTAssertEqual(OnboardingModel.eyebrow(.folders, showsFolders: true), "2 of 5")
        XCTAssertEqual(OnboardingModel.eyebrow(.backup, showsFolders: true), "3 of 5")
        XCTAssertEqual(OnboardingModel.eyebrow(.changes, showsFolders: true), "4 of 5")
        XCTAssertEqual(OnboardingModel.eyebrow(.done, showsFolders: true), "5 of 5")
        XCTAssertEqual(OnboardingModel.eyebrow(.done), "4 of 4", "without the step the others count as before")
        XCTAssertEqual(OnboardingModel.number(.folders), 4, "the analytics numbers of the other screens stay 1 to 3")
        XCTAssertEqual(OnboardingModel.number(.changes), 2)
    }

    func testNothingTickedWithTheFoldersStepNextSaysContinue() {
        XCTAssertEqual(OnboardingGoals.primaryTitle(count: 0, foldersNext: true), "Continue")
        XCTAssertEqual(OnboardingGoals.primaryTitle(count: 0), "Skip setup")
        XCTAssertEqual(OnboardingGoals.primaryTitle(count: 2, foldersNext: true), "Set up 2 things")
    }

    // MARK: - The flow state

    func testARowFollowsTheLoginUntilThePersonPicks() {
        var flow = OnboardingFlowState()
        let folder = OnboardingFolder(dir: personalDir, label: "Personal")
        XCTAssertEqual(flow.login(for: personalDir), .checking)
        XCTAssertEqual(flow.folderChoice(folder, defaultDir: defaultDir, linked: false), .ignore, "nothing on a guess")
        flow.folderLogins[defaultDir] = .signedIn(email: "me@x.com")
        flow.folderLogins[personalDir] = .signedIn(email: "me@x.com")
        XCTAssertEqual(flow.folderChoice(folder, defaultDir: defaultDir, linked: false), .partOf)
        flow.folderChoices[personalDir] = .separate
        flow.folderLogins[personalDir] = .signedIn(email: "other@x.com")
        XCTAssertEqual(flow.folderChoice(folder, defaultDir: defaultDir, linked: false), .separate,
                       "a pick stays whatever comes back later")
        XCTAssertFalse(flow.stepsSettled, "the first setup settles its steps when the person leaves screen 1")
        XCTAssertNil(flow.defaultName)
    }

    func testOnlyTheRowsSeenOnTheStepCount() {
        var flow = OnboardingFlowState()
        XCTAssertFalse(flow.sawFolder(personalDir), "nothing was seen before the step")
        flow.foldersSeen = [ProfileDiscovery.matchKey(personalDir)]
        XCTAssertTrue(flow.sawFolder(personalDir + "/"), "a trailing slash is the same folder")
        XCTAssertFalse(flow.sawFolder(home + "/.claude-late"), "a folder found after Continue was never seen")
        XCTAssertFalse(flow.accountsChanged)
    }

    // MARK: - Asking Claude Code who is signed in

    func testTheSetupAsksClaudeCodeOnlyWhereItCannotSignAnyoneOut() {
        XCTAssertTrue(F.mayAskClaude(versionOutput: "2.1.317 (Claude Code)", sessionsRunning: 0))
        XCTAssertFalse(F.mayAskClaude(versionOutput: "2.1.317 (Claude Code)", sessionsRunning: 1),
                       "a running session may be refreshing the same sign-in")
        XCTAssertFalse(F.mayAskClaude(versionOutput: "2.1.316 (Claude Code)", sessionsRunning: 0),
                       "an older Claude Code could exit before a refresh was saved")
        XCTAssertFalse(F.mayAskClaude(versionOutput: nil, sessionsRunning: 0), "an unknown version is not asked")
    }

    func testTheDefaultRowSaysItIsPermanent() {
        // The one sentence every screen uses for ~/.claude (the owner's words).
        XCTAssertEqual(F.defaultStaysLine, AccountText.alwaysKeptLine)
        XCTAssertEqual(F.defaultStaysLine, "Keel always keeps this folder: you can rename it, not remove it."
                       + " Keel never moves or deletes anything in it.")
        XCTAssertFalse(F.defaultStaysLine.contains("Default"))
    }

    // MARK: - "Part of" links

    func testTheCurrentChoiceOfAFoundFolder() {
        let accounts = [account("default", defaultDir, isDefault: true), account("work", home + "/.claude-work")]
        let links = [personalDir: "default", home + "/.claude-old": "gone"]
        XCTAssertEqual(ClaudeFolderLinks.currentChoice(dir: home + "/.claude-work/", accounts: accounts, linked: links),
                       .separate)
        XCTAssertEqual(ClaudeFolderLinks.currentChoice(dir: personalDir + "/", accounts: accounts, linked: links),
                       .partOf, "a trailing slash is the same folder")
        XCTAssertEqual(ClaudeFolderLinks.currentChoice(dir: home + "/.claude-old", accounts: accounts, linked: links),
                       .ignore, "a link to a removed account counts as Ignore")
        XCTAssertEqual(ClaudeFolderLinks.currentChoice(dir: home + "/.claude-new", accounts: accounts, linked: links),
                       .ignore)
    }

    func testTargetsLeaveOutRemovedAccountsAndFoldersThatAreAccounts() {
        let accounts = [account("default", defaultDir, isDefault: true), account("work", home + "/.claude-work")]
        let links = [personalDir + "/": "default", home + "/.claude-old": "gone", home + "/.claude-work": "default"]
        XCTAssertEqual(ClaudeFolderLinks.targets(linked: links, accounts: accounts), [personalDir: defaultDir])
    }

    func testApplyingAChoiceSetsOrRemovesTheLink() {
        var links: [String: String] = [:]
        links = ClaudeFolderLinks.applying(.partOf, dir: personalDir + "/", accountId: "default", to: links)
        XCTAssertEqual(links, [personalDir: "default"])
        XCTAssertEqual(ClaudeFolderLinks.linkedAccountId(dir: personalDir, linked: links), "default")
        XCTAssertEqual(ClaudeFolderLinks.applying(.ignore, dir: personalDir, accountId: "default", to: links), [:])
        XCTAssertEqual(ClaudeFolderLinks.applying(.separate, dir: personalDir + "//", accountId: "personal", to: links), [:],
                       "an account owns the folder now")
    }

    // MARK: - Config

    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testOlderFilesHaveNoLinkedFolders() throws {
        XCTAssertEqual(try decode("{}").linkedFolders, [:])
        XCTAssertEqual(Config().linkedFolders, [:])
    }

    func testLinkedFoldersDecodeTolerantly() throws {
        let config = try decode("""
        {"staleDays": 9,
         "linkedFolders": {"/Users/someone/.claude-personal/": "default", "/Users/someone/.claude-x": 3,
                           "": "default", "/Users/someone/.claude-y": ""}}
        """)
        XCTAssertEqual(config.linkedFolders, ["/Users/someone/.claude-personal": "default"],
                       "a bad entry is dropped on its own; the folder loses its trailing slash")
        XCTAssertEqual(config.staleDays, 9, "the other settings are kept")
        let wrongType = try decode(#"{"linkedFolders": ["/Users/someone/.claude-personal"], "staleDays": 9}"#)
        XCTAssertEqual(wrongType.linkedFolders, [:])
        XCTAssertEqual(wrongType.staleDays, 9)
    }

    func testLinkedFoldersSurviveARoundTrip() throws {
        var config = Config()
        config.linkedFolders = [personalDir: "default"]
        let data = try JSONEncoder().encode(config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(back.linkedFolders, [personalDir: "default"])
        XCTAssertEqual(back, config)
    }
}
