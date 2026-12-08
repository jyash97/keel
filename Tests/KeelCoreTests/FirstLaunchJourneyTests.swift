// FirstLaunchJourneyTests.swift
// The first launch as a person meets it, end to end on a throw-away home folder, instead of one rule at a time:
//
//   Claude folders on disk -> ProfileDiscovery -> the first-run accounts (AccountDiscovery.migrate) -> the rows of the
//   setup's folders step -> who each folder is signed in to (AccountIdentityReader reads .claude.json) -> the choice
//   ticked at first (OnboardingFlowState.folderChoice) -> the choice applied to Keel's list -> config.json -> next launch
//
// The friend's Mac comes first: ~/.claude and ~/.claude-personal signed in to ONE Claude login must give ONE account,
// never "Default" and "Personal" side by side (every rule had a passing test while the app showed two accounts).
// The rows are built the way AppModel.onboardingFolders() builds them (Sources/Keel/Onboarding/AppModel+Onboarding.swift,
// which a KeelCore test cannot call), and the choice is applied the way AppModel.applyClaudeFolderChoice applies it.
// `claude auth status` is not run (nil = not asked), so the email in .claude.json decides, as when Claude Code is not
// installed or did not answer. Nothing here reads the real home folder.
import XCTest
@testable import KeelCore

final class FirstLaunchJourneyTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        base = NSTemporaryDirectory() + "keel-first-launch-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        // /var is a link to /private/var on a Mac: the real path, so every path below is spelled one way.
        home = GitFixture.realPath(base)
    }

    override func tearDown() {
        if !base.isEmpty { try? fm.removeItem(atPath: base) }
        super.tearDown()
    }

    // MARK: - The person's Mac

    private func put(_ text: String, at path: String) throws {
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        XCTAssertTrue(fm.createFile(atPath: path, contents: Data(text.utf8)), path)
    }

    /// A `.claude.json` as Claude Code leaves it after a sign-in: project history (with a brace inside a prompt)
    /// next to the login.
    private func signIn(_ email: String, file: String) throws {
        try put(#"{"numStartups":3,"projects":{"/Users/x/app":{"history":[{"display":"fix the { bug"}]}},"oauthAccount":{"emailAddress":"\#(email)","displayName":"Me"}}"#,
                at: file)
    }

    /// ~/.claude with a settings.json of the person's. Its login lives in ~/.claude.json, not inside the folder.
    private func makeClaudeFolder(email: String?) throws {
        try put(#"{"model":"opus"}"#, at: home + "/.claude/settings.json")
        if let email = email { try signIn(email, file: home + "/.claude.json") }
    }

    /// Another Claude folder (one a CLAUDE_CONFIG_DIR points at). Its login lives in its own .claude.json.
    private func makeOtherFolder(_ name: String, email: String) throws {
        try signIn(email, file: home + "/" + name + "/.claude.json")
    }

    // MARK: - What Keel does with it

    private func discoverFolders(_ config: Config = Config()) -> [ClaudeProfile] {
        ProfileDiscovery(paths: paths).discover(extraDirs: [], config: config) { _ in false }
    }

    /// The rows of the folders step, as AppModel.onboardingFolders() builds them: ~/.claude first (always the Default
    /// account, even before Claude Code made it), then the other accounts, then every other folder found, each once.
    private func journeyFolderRows(profiles: [ClaudeProfile], accounts: [Account]) -> [OnboardingFolder] {
        var keys: Set<String> = [ProfileDiscovery.matchKey(paths.defaultClaudeDir)]
        var rows = [OnboardingFolder(dir: paths.defaultClaudeDir,
                                     label: accounts.first(where: { $0.isDefault })?.label ?? "Default",
                                     isDefault: true, isAccount: true)]
        for account in accounts where !account.isDefault && keys.insert(ProfileDiscovery.matchKey(account.claudeDir)).inserted {
            rows.append(OnboardingFolder(dir: account.claudeDir, label: account.label, isDefault: false, isAccount: true))
        }
        for profile in profiles where keys.insert(ProfileDiscovery.matchKey(profile.dir)).inserted {
            rows.append(OnboardingFolder(dir: profile.dir, label: profile.label, isDefault: false, isAccount: false))
        }
        return rows
    }

    /// The setup once every row's check came back (AppModel.checkOnboardingFolders, without `claude auth status`).
    private func journeyFlow(rows: [OnboardingFolder], isReplay: Bool = false) -> OnboardingFlowState {
        var flow = OnboardingFlowState(isReplay: isReplay)
        let reader = AccountIdentityReader(paths: paths)
        for row in rows {
            let identity = reader.identity(forClaudeDir: row.dir, isDefault: row.isDefault, force: true)
            let hasLogin = reader.hasLogin(forClaudeDir: row.dir, isDefault: row.isDefault)
            flow.folderLogins[row.dir] = OnboardingFolders.login(authLoggedIn: nil, email: identity?.emailAddress,
                                                                 hasLogin: hasLogin)
        }
        return flow
    }

    /// Each account's identity as Settings and the Now tab read it.
    private func journeyIdentities(_ accounts: [Account]) -> [String: ClaudeIdentity] {
        let reader = AccountIdentityReader(paths: paths)
        var result: [String: ClaudeIdentity] = [:]
        for account in accounts {
            result[account.id] = reader.identity(forClaudeDir: account.claudeDir, isDefault: account.isDefault, force: true)
        }
        return result
    }

    // MARK: - Two folders, one login: one account

    func testTwoFoldersOnOneLoginGiveOneAccountAndSameAsDefaultIsTicked() throws {
        try makeClaudeFolder(email: "me@example.com")
        try makeOtherFolder(".claude-personal", email: "Me@Example.com")

        // Keel finds both, ~/.claude first, each with a plain name.
        let profiles = discoverFolders()
        XCTAssertEqual(profiles.map { $0.dir }, [home + "/.claude", home + "/.claude-personal"])
        XCTAssertEqual(profiles.map { $0.label }, ["Default", "Personal"])

        // The first launch makes ONE account. The other folder waits under Found on this Mac.
        let accounts = AccountDiscovery(paths: paths).migrate(profiles: profiles)
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
        XCTAssertEqual(accounts.first?.label, "Default")
        XCTAssertEqual(accounts.first?.claudeDir, home + "/.claude")
        XCTAssertEqual(AccountRules.unlisted(profiles: profiles, accounts: accounts).map { $0.dir },
                       [home + "/.claude-personal"])
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: accounts, identities: journeyIdentities(accounts)).isEmpty,
                      "one account: no 'signed in to the same account' warning")

        // The setup asks about the other folder only.
        let rows = journeyFolderRows(profiles: profiles, accounts: accounts)
        XCTAssertEqual(rows.map { $0.label }, ["Default", "Personal"])
        XCTAssertEqual(rows.map { $0.hasChoice }, [false, true])
        XCTAssertTrue(OnboardingFolders.showsStep(rows))

        // Both logins are read from disk and match whatever the letter case: "Part of Default" is ticked.
        let flow = journeyFlow(rows: rows)
        let personal = try XCTUnwrap(rows.last)
        XCTAssertEqual(flow.login(for: paths.defaultClaudeDir), .signedIn(email: "me@example.com"))
        XCTAssertEqual(OnboardingFolders.loginLine(flow.login(for: personal.dir)), "Signed in as Me@Example.com")
        let choice = flow.folderChoice(personal, defaultDir: paths.defaultClaudeDir, linked: false)
        XCTAssertEqual(choice, .partOf)
        XCTAssertEqual(OnboardingFolders.choiceTitle(choice, defaultLabel: "Default"), "Part of Default")
        XCTAssertEqual(OnboardingFolders.choiceCaption(choice, label: personal.label, defaultLabel: "Default"),
                       "Keel counts Personal as part of Default: one account, one set of limits.")
        XCTAssertNil(OnboardingFolders.rowNote(dir: personal.dir, shell: nil))

        // Applied: still one account; the folder counts as Default's (one card, one set of limits).
        var config = Config()
        config.accounts = accounts
        config.activeAccountId = "default"
        config.linkedFolders = ClaudeFolderLinks.applying(choice, dir: personal.dir, accountId: "default",
                                                          to: config.linkedFolders)
        XCTAssertEqual(config.accounts.count, 1)
        XCTAssertEqual(ClaudeFolderLinks.targets(linked: config.linkedFolders, accounts: config.accounts),
                       [home + "/.claude-personal": home + "/.claude"])

        // The next launch reads the same list back: one account, the link kept, Settings shows "Part of Default".
        let store = ConfigStore(paths: paths)
        store.save(config)
        let next = store.load()
        XCTAssertNil(store.loadProblem)
        XCTAssertEqual(next.accounts.map { $0.id }, ["default"])
        XCTAssertEqual(next.activeAccount?.id, "default")
        XCTAssertEqual(ClaudeFolderLinks.currentChoice(dir: personal.dir + "/", accounts: next.accounts,
                                                       linked: next.linkedFolders), .partOf)
        // "Run setup again" later keeps the choice as it is.
        let replay = journeyFlow(rows: journeyFolderRows(profiles: discoverFolders(next), accounts: next.accounts),
                                 isReplay: true)
        XCTAssertEqual(replay.folderChoice(personal, defaultDir: paths.defaultClaudeDir, linked: true), .partOf)

        // Nothing in either folder was touched on the way.
        XCTAssertEqual(fm.contents(atPath: home + "/.claude/settings.json"), Data(#"{"model":"opus"}"#.utf8))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: home + "/.claude-personal"), [".claude.json"])
    }

    func testPickingSeparateForTheSameLoginShowsTheSharedLoginWarning() throws {
        try makeClaudeFolder(email: "me@example.com")
        try makeOtherFolder(".claude-personal", email: "me@example.com")
        let profiles = discoverFolders()
        var accounts = AccountDiscovery(paths: paths).migrate(profiles: profiles)
        let found = try XCTUnwrap(profiles.first { $0.dir == home + "/.claude-personal" })

        // The person overrides the tick and picks "Separate account" (AppModel.addFoundProfile).
        let discovery = AccountDiscovery(paths: paths)
        var added = AccountRules.makeAccount(from: found, home: home, usedIds: Set(accounts.map { $0.id }),
                                             codexFolderExists: { discovery.folderExists($0) })
        added.label = AccountRules.uniqueLabel(found.label, accounts: accounts)
        accounts.append(added)
        XCTAssertEqual(accounts.map { $0.id }, ["default", "personal"])

        // Two accounts on one login: Settings says so, and names the one the "Sign in again" button is for.
        let groups = AccountRules.sharedLoginGroups(accounts: accounts, identities: journeyIdentities(accounts))
        XCTAssertEqual(groups.map { $0.map { $0.id } }, [["default", "personal"]])
        XCTAssertTrue(AccountRules.sharedLoginWarning(labels: ["Default", "Personal"])
            .hasPrefix("Default and Personal are signed in to the same Claude account."))
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: groups.first ?? []).map { $0.id }, ["personal"])
    }

    // MARK: - Two folders, two logins: two accounts

    func testAFolderOnAnotherLoginBecomesItsOwnAccountWithItsOwnFolders() throws {
        try makeClaudeFolder(email: "me@gmail.com")
        try makeOtherFolder(".claude-work", email: "me@acme.com")
        try put("model = \"o3\"\n", at: home + "/.codex-work/config.toml")

        let profiles = discoverFolders()
        let first = AccountDiscovery(paths: paths).migrate(profiles: profiles)
        XCTAssertEqual(first.map { $0.id }, ["default"], "still one account until the person says otherwise")
        let rows = journeyFolderRows(profiles: profiles, accounts: first)
        let work = try XCTUnwrap(rows.last)
        XCTAssertEqual(work.label, "Work")
        let flow = journeyFlow(rows: rows)
        XCTAssertEqual(flow.folderChoice(work, defaultDir: paths.defaultClaudeDir, linked: false), .separate)

        // Applied like AppModel.addFoundProfile: one more line in Keel's list, paired with ~/.codex-work.
        let profile = try XCTUnwrap(profiles.first { $0.dir == work.dir })
        let discovery = AccountDiscovery(paths: paths)
        var added = AccountRules.makeAccount(from: profile, home: home, usedIds: Set(first.map { $0.id }),
                                             codexFolderExists: { discovery.folderExists($0) })
        added.label = AccountRules.uniqueLabel(work.label, accounts: first)
        let accounts = first + [added]
        XCTAssertEqual(accounts.map { $0.id }, ["default", "work"])
        XCTAssertEqual(accounts.map { $0.label }, ["Default", "Work"])
        XCTAssertFalse(added.isDefault)
        XCTAssertEqual(added.codexHome, home + "/.codex-work")

        // Switching to it gives new terminals its two folders; Default needs no variable at all.
        XCTAssertEqual(AccountRules.environment(for: added, home: home),
                       AccountEnvironment(claudeConfigDir: home + "/.claude-work", codexHome: home + "/.codex-work",
                                          label: "Work"))
        let main = try XCTUnwrap(accounts.first)
        XCTAssertEqual(AccountRules.environment(for: main, home: home),
                       AccountEnvironment(claudeConfigDir: nil, codexHome: nil, label: "Personal"))
        // Two logins: no warning, and each account owns its Codex folder.
        XCTAssertTrue(AccountRules.sharedLoginGroups(accounts: accounts, identities: journeyIdentities(accounts)).isEmpty)
        XCTAssertNil(AccountRules.codexSharedWith(added, accounts: accounts, home: home))
        // The name chips offer the company from the work email; a personal mail provider is never one.
        XCTAssertEqual(AccountRules.nameSuggestions(email: "me@acme.com", currentLabel: "Work"), ["Work", "Personal", "Acme"])
        XCTAssertEqual(AccountRules.nameSuggestions(email: "me@gmail.com", currentLabel: "Default"), ["Work", "Personal"])
    }

    // MARK: - Folders Keel must not guess about

    func testACopyAndASignedOutFolderStartAsIgnore() throws {
        try makeClaudeFolder(email: "me@example.com")
        try makeOtherFolder(".claude-backup", email: "me@example.com")
        try put(#"{"numStartups":1}"#, at: home + "/.claude-lab/.claude.json")   // never signed in

        let profiles = discoverFolders()
        let accounts = AccountDiscovery(paths: paths).migrate(profiles: profiles)
        let rows = journeyFolderRows(profiles: profiles, accounts: accounts)
        XCTAssertEqual(rows.map { $0.label }, ["Default", "Backup", "Lab"])
        let flow = journeyFlow(rows: rows)
        let copy = try XCTUnwrap(rows.first { $0.label == "Backup" })
        let lab = try XCTUnwrap(rows.first { $0.label == "Lab" })

        // The person's own backup: left alone even though it holds the same login, and the row says why.
        XCTAssertEqual(flow.folderChoice(copy, defaultDir: paths.defaultClaudeDir, linked: false), .ignore)
        XCTAssertEqual(OnboardingFolders.rowNote(dir: copy.dir, shell: nil), OnboardingFolders.looksLikeCopyLine)
        // Signed out: nothing is made on a guess.
        XCTAssertEqual(flow.login(for: lab.dir), .notSignedIn)
        XCTAssertEqual(OnboardingFolders.loginLine(flow.login(for: lab.dir)), "Not signed in to Claude yet")
        XCTAssertEqual(flow.folderChoice(lab, defaultDir: paths.defaultClaudeDir, linked: false), .ignore)

        // Ignore keeps Keel's list as it is: one account, no link.
        var linked: [String: String] = [:]
        for row in [copy, lab] {
            linked = ClaudeFolderLinks.applying(.ignore, dir: row.dir, accountId: "default", to: linked)
        }
        XCTAssertEqual(linked, [:])
        XCTAssertEqual(accounts.count, 1)
    }

    func testTheFolderTheShellUsesStartsAsSeparateEvenOnTheSameLogin() throws {
        try makeClaudeFolder(email: "me@example.com")
        try makeOtherFolder(".claude-personal", email: "me@example.com")
        let profiles = discoverFolders()
        let rows = journeyFolderRows(profiles: profiles, accounts: AccountDiscovery(paths: paths).migrate(profiles: profiles))
        let personal = try XCTUnwrap(rows.last)
        var flow = journeyFlow(rows: rows)
        // ~/.zshrc sets CLAUDE_CONFIG_DIR to it: the person's terminals work there today, so it must stay reachable.
        flow.shellFolder = OnboardingFolders.shellConfigDir(
            files: [(path: "~/.zshrc", text: "export CLAUDE_CONFIG_DIR=\"$HOME/.claude-personal\"\n")], home: home)
        XCTAssertEqual(flow.shellFolder?.dir, home + "/.claude-personal")
        XCTAssertEqual(flow.folderChoice(personal, defaultDir: paths.defaultClaudeDir, linked: false), .separate)
        XCTAssertEqual(OnboardingFolders.rowNote(dir: personal.dir, shell: flow.shellFolder),
                       "Your terminals use this folder today (CLAUDE_CONFIG_DIR in ~/.zshrc).")
    }

    // MARK: - One folder, or none

    func testOnlyClaudeCodesOwnFolderAsksNothing() throws {
        try makeClaudeFolder(email: "me@example.com")
        // Folders of other tools that start with .claude- are not Claude folders.
        try fm.createDirectory(atPath: home + "/.claude-squad", withIntermediateDirectories: true)
        try put("{}", at: home + "/.claude-code-router/config.json")

        let profiles = discoverFolders()
        XCTAssertEqual(profiles.map { $0.dir }, [home + "/.claude"])
        let accounts = AccountDiscovery(paths: paths).migrate(profiles: profiles)
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
        XCTAssertEqual(accounts.first?.codexHome, home + "/.codex")
        let rows = journeyFolderRows(profiles: profiles, accounts: accounts)
        XCTAssertEqual(rows.count, 1)
        XCTAssertFalse(OnboardingFolders.showsStep(rows), "nothing to ask: screen 1 names ~/.claude instead")
        XCTAssertEqual(OnboardingFolders.defaultFoundLine(path: "~/.claude"), "Keel found your Claude Code folder: ~/.claude")
        // The Default account's name chips: Work, Personal and the organisation of its email's domain.
        XCTAssertEqual(AccountRules.nameSuggestions(email: "me@example.com", currentLabel: "Default"),
                       ["Work", "Personal", "Example"])
    }

    func testAMacWhereClaudeCodeNeverRanStillHasTheDefaultAccountAndKeelMakesNoFolder() throws {
        let profiles = discoverFolders()
        XCTAssertTrue(profiles.isEmpty)
        let accounts = AccountDiscovery(paths: paths).migrate(profiles: profiles)
        XCTAssertEqual(accounts.map { $0.id }, ["default"])
        XCTAssertEqual(accounts.first?.claudeDir, home + "/.claude")
        XCTAssertTrue(accounts.first?.isDefault ?? false)
        XCTAssertFalse(OnboardingFolders.showsStep(journeyFolderRows(profiles: profiles, accounts: accounts)))
        XCTAssertFalse(fm.fileExists(atPath: home + "/.claude"), "Claude Code makes its folder, never Keel")
        XCTAssertFalse(fm.fileExists(atPath: home + "/.codex"))
    }

    // MARK: - Upgrade from 1.0.0, which made an account of every folder

    func testAnUpgradeKeepsTheAccountsAndOffersToCountOneLoginAsOne() throws {
        try makeClaudeFolder(email: "me@example.com")
        try makeOtherFolder(".claude-personal", email: "me@example.com")
        var old = Config()
        old.accounts = [Account(id: "default", label: "Default", colorIndex: 0, claudeDir: home + "/.claude",
                                codexHome: home + "/.codex", isDefault: true),
                        Account(id: "personal", label: "Personal", colorIndex: 1, claudeDir: home + "/.claude-personal",
                                codexHome: nil, isDefault: false)]
        old.activeAccountId = "personal"
        ConfigStore(paths: paths).save(old)

        // The app makes accounts only when the list is empty (AppModel.startAccounts): an upgrade keeps both, and the
        // account in use stays the one the person chose.
        let loaded = ConfigStore(paths: paths).load()
        XCTAssertFalse(loaded.accounts.isEmpty)
        XCTAssertEqual(loaded.accounts.map { $0.id }, ["default", "personal"])
        XCTAssertEqual(loaded.activeAccount?.id, "personal")
        // Both folders are accounts already: the folders step still has a row with choices for Personal (an account
        // can be counted as part of another one, or taken off Keel's list), so it applies.
        let rows = journeyFolderRows(profiles: discoverFolders(loaded), accounts: loaded.accounts)
        XCTAssertEqual(rows.map { $0.hasChoice }, [false, true])
        XCTAssertEqual(rows.map { $0.isFound }, [false, false])
        XCTAssertTrue(OnboardingFolders.showsStep(rows))
        XCTAssertEqual(OnboardingFolders.stepTitle(for: rows), "Your Claude folders")
        // They are found to share one login (the Now tab shows them as one card; Settings explains).
        let groups = AccountRules.sharedLoginGroups(accounts: loaded.accounts, identities: journeyIdentities(loaded.accounts))
        XCTAssertEqual(groups.map { $0.map { $0.id } }, [["default", "personal"]])

        // One login, one account: the update shows the folders step once (1.0.0's file has no list of steps seen), with
        // Personal's row ticked "Part of Default" and the reason, for the person to confirm.
        let seen100 = SetupSteps.migratedSeen(onboardingDone: true, foldersReviewed: false)
        let applying = SetupSteps.applying(facts: SetupStepFacts(hasFoldersToChoose: OnboardingFolders.showsStep(rows)))
        XCTAssertEqual(SetupSteps.stepsToShow(seen: seen100, applying: applying), [.folders, .backup])
        let merges = AccountRules.partOfSuggestions(groups: groups)
        XCTAssertEqual(merges.map { $0.account.id }, ["personal"])
        XCTAssertEqual(merges.first?.into.id, "default")
        let accountRows = OnboardingFolders.accountRows(accounts: loaded.accounts, merges: merges, picks: [:])
        XCTAssertEqual(accountRows.map { $0.account.id }, ["personal"])
        XCTAssertEqual(accountRows.first?.choice, .partOf)
        XCTAssertEqual(accountRows.first?.into?.id, "default")
        XCTAssertEqual(accountRows.first?.reason, "Signed in as the same login as Personal",
                       "~/.claude's account never shows as Default")
        let personalAccount = try XCTUnwrap(loaded.accounts.first { $0.id == "personal" })
        XCTAssertEqual(OnboardingFolders.accountChanges(accountRows),
                       [OnboardingAccountChange(account: personalAccount, kind: .partOf(intoId: "default"))])
        // Counted as part (what AppModel.removeAccount(_:partOf:) writes): Keel's list only.
        var merged = loaded
        merged.accounts.removeAll { $0.id == "personal" }
        let lists = FolderRoles.applying(.partOf, dir: home + "/.claude-personal", accountId: "default",
                                         linked: merged.linkedFolders, ignored: merged.ignoredFolders)
        merged.linkedFolders = lists.linked
        merged.ignoredFolders = lists.ignored
        let role = FolderRoles.role(of: home + "/.claude-personal", accounts: merged.accounts,
                                    linked: merged.linkedFolders, ignored: merged.ignoredFolders,
                                    defaultClaudeDir: home + "/.claude")
        XCTAssertEqual(role.owner?.id, "default")
        let main = try XCTUnwrap(merged.accounts.first)
        XCTAssertEqual(FolderRoles.folders(of: main, accounts: merged.accounts, linked: merged.linkedFolders),
                       [home + "/.claude", home + "/.claude-personal"])
        XCTAssertTrue(fm.fileExists(atPath: home + "/.claude-personal/.claude.json"), "the folder is not touched")
    }
}
