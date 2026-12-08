// AccountSharedLoginTests.swift
// Tests for the account-switching risks fixed after v0.9: the shared-login wording and its "Sign in again" fix,
// the default account keeping the user's own CLAUDE_CONFIG_DIR (files, terminal line, launchctl), two accounts on
// one Codex folder, a Codex folder that went missing, folder spellings for matching (never for writing), and a
// limit pause that holds every folder of one account (its own and its parts) but never another account that only
// seems signed in to the same login.
import XCTest
@testable import KeelCore

final class AccountSharedLoginTests: XCTestCase {
    private let home = "/Users/y"

    private var defaultAccount: Account {
        Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/Users/y/.claude",
                codexHome: "/Users/y/.codex", isDefault: true)
    }

    private var workAccount: Account {
        Account(id: "work", label: "Work", colorIndex: 1, claudeDir: "/Users/y/.claude-work",
                codexHome: "/Users/y/.codex-work", isDefault: false)
    }

    // MARK: - Folder spellings

    func testTwoSpellingsOfOneFolderMatch() {
        XCTAssertEqual(ProfileDiscovery.matchKey("/Users/y//.claude-work/"), "/Users/y/.claude-work")
        XCTAssertEqual(ProfileDiscovery.matchKey("/Users/y/.claude-work"), "/Users/y/.claude-work")
        XCTAssertEqual(ProfileDiscovery.matchKey("//"), "/")
        XCTAssertEqual(ProfileDiscovery.matchKey("/"), "/")
        XCTAssertEqual(ProfileDiscovery.matchKey(" /a// "), "/a")
        let found = AccountRules.account(forClaudeDir: "/Users/y//.claude-work/", accounts: [defaultAccount, workAccount],
                                         defaultClaudeDir: "/Users/y/.claude")
        XCTAssertEqual(found?.id, "work")
        XCTAssertEqual(AccountRules.account(forCodexHome: "/Users/y/.codex-work//", accounts: [workAccount],
                                            defaultCodexHome: "/Users/y/.codex")?.id, "work")
    }

    func testTheStatusLineLimitsOfTwoSpellingsAreOneProfile() {
        let w = LimitWindow(usedPercent: 40, resetsAt: nil)
        func snap(_ dir: String, _ t: TimeInterval) -> StatusSnapshot {
            StatusSnapshot(sessionId: dir, cwd: nil, model: nil, contextPercent: nil, fiveHour: w, weekly: nil,
                           capturedAt: Date(timeIntervalSince1970: t), configDir: dir)
        }
        let limits = ClaudeStatusParser.limits(from: [snap("/a//b/", 100), snap("/a/b", 200), snap("/c", 150)])
        XCTAssertEqual(limits.map { $0.profileDir }, ["/a/b", "/c"])   // the newest snapshot's text, unchanged
    }

    func testAnEventMatchesItsSessionWhateverTheSpelling() {
        XCTAssertTrue(SessionAssembler.sameProfile("/a/b/", "/a//b", "/d"))
        XCTAssertTrue(SessionAssembler.sameProfile(nil, "/d", "/d/"))
        XCTAssertTrue(SessionAssembler.sameProfile("", "/d", "/d"))
        XCTAssertFalse(SessionAssembler.sameProfile("/x", "/y", "/d"))
    }

    func testOneFolderInTwoSpellingsIsNotASharedLogin() {
        let a = Account(id: "a", label: "A", colorIndex: 0, claudeDir: "/Users/y/.claude-a", codexHome: nil, isDefault: false)
        let b = Account(id: "b", label: "B", colorIndex: 1, claudeDir: "/Users/y//.claude-a/", codexHome: nil, isDefault: false)
        let same = ClaudeIdentity(emailAddress: "me@x.com")
        XCTAssertEqual(AccountRules.sharedLoginGroups(accounts: [a, b], identities: ["a": same, "b": same]).count, 0)
    }

    // MARK: - Shared login: the fix

    func testTheAccountThatKeepsTheLoginGetsNoButton() {
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: [workAccount, defaultAccount]).map { $0.id }, ["work"])
        let a = Account(id: "a", label: "A", colorIndex: 0, claudeDir: "/a", codexHome: nil, isDefault: false)
        let b = Account(id: "b", label: "B", colorIndex: 0, claudeDir: "/b", codexHome: nil, isDefault: false)
        let c = Account(id: "c", label: "C", colorIndex: 0, claudeDir: "/c", codexHome: nil, isDefault: false)
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: [a, b, c]).map { $0.id }, ["b", "c"])
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: [a]).count, 0)
        XCTAssertEqual(AccountText.signInAgain(label: "Work"), "Sign in again in Work")
    }

    func testNoSignInAgainButtonWhileClaudeCodeKeepsOneSignInForEveryFolder() {
        // Older than 2.1.88: `claude auth logout` in Work would sign Default out too, so no button is offered.
        let group = [defaultAccount, workAccount]
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: "2.1.87 (Claude Code)").count, 0)
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: "2.1.88 (Claude Code)")
                       .map { $0.id }, ["work"])
        // An unknown version (claude not found, or an answer Keel cannot read) keeps the button.
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: nil).map { $0.id }, ["work"])
        XCTAssertEqual(AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: "Claude Code").map { $0.id },
                       ["work"])
    }

    func testSignInAgainRunsOnlyInTheAccountsOwnFolder() {
        let work = TerminalCommandRules.claudeReloginCommand(account: workAccount, home: home, shell: .zsh)
        let check = "[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude-work' ]"
        // The browser line first: the browser's claude.ai session decides the account, so it must change first.
        let intro = "Keel: signing in Work. Your browser decides which Claude account signs in. If it is signed in to"
            + " another account, sign out of claude.ai there first, or open the sign-in page in a private window."
        XCTAssertEqual(work, check + " && echo '" + intro + "'; "
                       + check + " && command claude auth logout; " + check + " && command claude auth login; " + check
                       + " || echo 'Keel: CLAUDE_CONFIG_DIR in this terminal is not /Users/y/.claude-work, so Keel did not sign out or in. Close this window and try again from Keel.'")
        let unset = TerminalCommandRules.claudeReloginCommand(account: defaultAccount, home: home, shell: .bash)
        XCTAssertTrue(unset.hasPrefix("[ -z \"$CLAUDE_CONFIG_DIR\" ] && echo 'Keel: signing in Personal. "))
        XCTAssertTrue(unset.contains("; [ -z \"$CLAUDE_CONFIG_DIR\" ] && command claude auth logout; "))
        XCTAssertTrue(unset.contains("is not empty, so Keel did not sign out"))
        // With the user's own value kept, the check is for that exact text.
        let kept = TerminalCommandRules.claudeReloginCommand(account: defaultAccount, home: home, shell: .fish,
                                                             keepDefaultConfigDir: "/Users/y/.claude/")
        XCTAssertTrue(kept.hasPrefix("[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude/' ] && echo "))
        XCTAssertTrue(kept.contains("; [ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude/' ] && command claude auth logout; "))
    }

    // MARK: - The default account keeps the user's own CLAUDE_CONFIG_DIR

    func testTheKeptTextIsExportedExactly() {
        let kept = "/Users/y/.claude/"
        let env = AccountRules.environment(for: defaultAccount, home: home, keepDefaultConfigDir: kept)
        XCTAssertEqual(env.claudeConfigDir, kept)
        XCTAssertNil(AccountRules.environment(for: defaultAccount, home: home).claudeConfigDir)
        XCTAssertNil(AccountRules.environment(for: defaultAccount, home: home, keepDefaultConfigDir: "").claudeConfigDir)
        // Another account is never changed by it.
        XCTAssertEqual(AccountRules.environment(for: workAccount, home: home, keepDefaultConfigDir: kept).claudeConfigDir,
                       "/Users/y/.claude-work")

        let sh = ActiveAccountWriter.shContent(for: defaultAccount, home: home, keepDefaultConfigDir: kept)
        XCTAssertTrue(sh.contains("export CLAUDE_CONFIG_DIR='/Users/y/.claude/'\n"))
        XCTAssertFalse(sh.contains("unset CLAUDE_CONFIG_DIR"))
        let fish = ActiveAccountWriter.fishContent(for: defaultAccount, home: home, keepDefaultConfigDir: kept)
        XCTAssertTrue(fish.contains("set -gx CLAUDE_CONFIG_DIR '/Users/y/.claude/'\n"))
        XCTAssertFalse(fish.contains("set -e -g CLAUDE_CONFIG_DIR"))
        XCTAssertEqual(LaunchctlEnv.commands(for: defaultAccount, home: home, keepDefaultConfigDir: kept).first,
                       ["setenv", "CLAUDE_CONFIG_DIR", kept])
        let line = TerminalCommandRules.setupCommand(account: defaultAccount, home: home, shell: .zsh, extra: nil,
                                                     keepDefaultConfigDir: "~/.claude")
        XCTAssertTrue(line.hasPrefix("export CLAUDE_CONFIG_DIR='~/.claude'; "))   // a quoted ~ stays a ~
        let note = TerminalCommandRules.claudeLoginCommand(account: defaultAccount, home: home, shell: .zsh,
                                                           keepDefaultConfigDir: kept)
        XCTAssertTrue(note.contains("[ \"$CLAUDE_CONFIG_DIR\" = '/Users/y/.claude/' ] && command claude auth login"))
        XCTAssertEqual(TerminalCommandRules.copyableClaudeLogin(account: defaultAccount, home: home, shell: .zsh,
                                                                keepDefaultConfigDir: kept),
                       "CLAUDE_CONFIG_DIR='/Users/y/.claude/' claude auth login")
        // Without the setting nothing changed.
        XCTAssertTrue(ActiveAccountWriter.shContent(for: defaultAccount, home: home).contains("unset CLAUDE_CONFIG_DIR\n"))
    }

    func testTheSettingIsSavedWithItsTextAsWritten() throws {
        let json = #"{"defaultAccountKeepsConfigDir": true, "defaultAccountConfigDir": "/Users/y//.claude/"}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        XCTAssertTrue(config.defaultAccountKeepsConfigDir)
        XCTAssertEqual(config.defaultConfigDirToKeep, "/Users/y//.claude/")
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(back, config)
        let off = try JSONDecoder().decode(Config.self, from: Data(#"{"defaultAccountKeepsConfigDir": "yes", "defaultAccountConfigDir": ""}"#.utf8))
        XCTAssertFalse(off.defaultAccountKeepsConfigDir)
        XCTAssertNil(off.defaultAccountConfigDir)
        XCTAssertNil(Config(defaultAccountKeepsConfigDir: false, defaultAccountConfigDir: "/x").defaultConfigDirToKeep)
        XCTAssertNil(Config().defaultConfigDirToKeep)
    }

    func testTheWordsOfTheWarningAndTheNote() {
        XCTAssertEqual(AccountText.defaultConfigDirWarning(source: "~/.zshrc", value: "~/.claude", defaultName: "Default"),
                       "Your ~/.zshrc sets CLAUDE_CONFIG_DIR to ~/.claude. Claude Code treats that as a separate sign-in from leaving it unset, so with this on, new terminals for Default may ask you to sign in again.")
        XCTAssertTrue(AccountText.defaultConfigDirWarning(source: "launchctl", value: "~/.claude", defaultName: "Home")
            .hasPrefix("Your launchctl environment sets CLAUDE_CONFIG_DIR to ~/.claude."))
        // An API key is asked about once per account in a session, and always used by claude -p (docs).
        XCTAssertEqual(AccountText.credentialOverrideNote(name: "ANTHROPIC_API_KEY", source: "~/.zshrc", accountLabel: nil, more: []),
                       "ANTHROPIC_API_KEY is set in ~/.zshrc. Claude Code asks once in each account whether to use it. Where you said yes, and in every claude -p run, that key is billed instead of the account's sign-in.")
        XCTAssertEqual(AccountText.credentialOverrideNote(name: "CLAUDE_CODE_OAUTH_TOKEN", source: "~/.zshrc", accountLabel: nil, more: []),
                       "CLAUDE_CODE_OAUTH_TOKEN is set in ~/.zshrc. While it is set, every account uses that one sign-in, so switching accounts does not change who Claude Code bills.")
        XCTAssertTrue(AccountText.credentialOverrideNote(name: "ANTHROPIC_API_KEY", source: "~/.zshrc", accountLabel: nil,
                                                         more: ["ANTHROPIC_PROFILE (launchctl)"])
            .hasSuffix(" Also set: ANTHROPIC_PROFILE (launchctl)."))
        XCTAssertTrue(AccountText.credentialOverrideNote(name: "apiKeyHelper", source: "~/.claude-work/settings.json",
                                                         accountLabel: "Work", more: [])
            .contains("Work uses the key it gives"))
        XCTAssertEqual(AccountText.claudeLoginApiKey(source: "ANTHROPIC_API_KEY"), "Uses an API key (ANTHROPIC_API_KEY)")
        XCTAssertEqual(AccountText.claudeLoginApiKey(source: nil), "Uses an API key")
        XCTAssertEqual(AccountText.claudeVersionNote,
                       "Separate sign-ins per account need a recent Claude Code. Update with `claude update`.")
        XCTAssertTrue(AccountText.dockSwitchCaption(terminalsFollow: true).contains("only to apps you open after a switch"))
    }

    // MARK: - Two accounts on one Codex folder

    func testAnAccountOnTheSameCodexFolderSharesItsSignIn() {
        // No Codex folder of its own means ~/.codex, which the default account uses.
        var personal = workAccount
        personal.id = "personal"
        personal.label = "Personal"
        personal.codexHome = nil
        let accounts = [defaultAccount, personal, workAccount]
        XCTAssertEqual(AccountRules.codexSharedWith(personal, accounts: accounts, home: home)?.id, "default")
        XCTAssertNil(AccountRules.codexSharedWith(defaultAccount, accounts: accounts, home: home))
        XCTAssertNil(AccountRules.codexSharedWith(workAccount, accounts: accounts, home: home))
        // Two spellings of one folder are one folder; the first account in the list keeps it.
        var other = workAccount
        other.id = "other"
        other.label = "Other"
        other.codexHome = "/Users/y/.codex-work/"
        XCTAssertEqual(AccountRules.codexSharedWith(other, accounts: [workAccount, other], home: home)?.id, "work")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: true, codex: .noFolder, codexSharedWith: "Default"),
                       "Claude signed in \u{00B7} Shares Default's Codex sign-in")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: true, codex: .notSignedIn, limitsOn: true, codexSharedWith: "Default"),
                       "Claude signed in \u{00B7} Shares Default's Codex sign-in \u{00B7} Limits on")
    }

    // MARK: - A Codex folder that went missing

    func testAMissingCodexFolderIsMadeAgainOnlyWhereKeelMayMakeIt() throws {
        let temp = NSTemporaryDirectory() + "keel-codex-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: temp) }
        let discovery = AccountDiscovery(paths: Paths(home: temp))
        let folder = temp + "/.codex-work"
        XCTAssertTrue(discovery.recreateMissingCodexFolder(folder))
        XCTAssertTrue(discovery.folderExists(folder))
        let mode = ((try? FileManager.default.attributesOfItem(atPath: folder))?[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o700)
        XCTAssertFalse(discovery.recreateMissingCodexFolder(folder))          // there now: nothing to do
        XCTAssertFalse(discovery.recreateMissingCodexFolder(temp + "/.codex")) // never exported, never made
        XCTAssertFalse(discovery.folderExists(temp + "/.codex"))
        XCTAssertFalse(discovery.recreateMissingCodexFolder(temp + "/.codex-a/deeper"))
        XCTAssertFalse(discovery.recreateMissingCodexFolder(temp + "/visible"))
        XCTAssertFalse(discovery.recreateMissingCodexFolder("/tmp/.codex-elsewhere-" + UUID().uuidString))
        XCTAssertFalse(discovery.recreateMissingCodexFolder(nil))
        // A file of that name is never replaced.
        try "x".write(toFile: temp + "/.codex-file", atomically: true, encoding: .utf8)
        XCTAssertFalse(discovery.recreateMissingCodexFolder(temp + "/.codex-file"))
        XCTAssertEqual(AccountText.codexFolderRecreated, "Codex folder was missing; Keel made it again, sign in to Codex.")
    }

    // MARK: - A limit pause holds every folder of one account, and no other account

    private func pause(_ dir: String, kind: LimitPauseKind = .weekly) -> LimitPause {
        let target: PauseTarget = kind == .budget ? .conversation(.claude, "s1") : .claudeProfile(dir)
        return LimitPause(target: target, provider: .claude, kind: kind, value: 92, threshold: 90, resetsAt: nil,
                          tripped: [TrippedWindow(kind: .weekly, usedPercent: 92, threshold: 90, resetsAt: nil)],
                          title: "Claude Code \u{00B7} Work", detail: "Weekly limit 92%", reason: "Paused",
                          notifyKey: "claude:" + dir + "|weekly|open")
    }

    func testAPauseOfOneFolderHoldsTheOthersOfItsAccount() {
        let work = "/Users/me/.claude-work"
        let personal = "/Users/me/.claude"
        let groups = [[work, personal]]
        let guarded: Set<String> = ["claude:" + work, "claude:" + personal]
        let expanded = SessionLimitRules.expandingAccountFolders([pause(work)], groups: groups, guarded: guarded)
        XCTAssertEqual(expanded.map { $0.id }, ["claude:" + personal, "claude:" + work])   // sorted by id
        let copy = expanded[0]
        XCTAssertEqual(copy.target, .claudeProfile(personal))
        XCTAssertEqual(copy.sharedFrom, .claudeProfile(work))
        XCTAssertEqual(copy.notifyKey, expanded[1].notifyKey)
        XCTAssertEqual(copy.reason, "Paused")
        // One limit, one notification.
        XCTAssertEqual(SessionLimitNotices.fresh(expanded, announced: [:]).count, 1)
        // Resume on the copy resumes the pause it came from.
        XCTAssertEqual(SessionLimitRules.resumeSource(for: copy, in: expanded).target, .claudeProfile(work))
        XCTAssertNil(SessionLimitRules.resumeSource(for: copy, in: expanded).sharedFrom)
        XCTAssertEqual(SessionLimitRules.resumeSource(for: copy, in: [copy]).target, .claudeProfile(work))
        XCTAssertEqual(SessionLimitRules.resumeSource(for: expanded[1], in: expanded), expanded[1])
    }

    func testOnlyGuardedFoldersAreHeldAndNothingElseIsCopied() {
        let work = "/Users/me/.claude-work"
        let personal = "/Users/me/.claude"
        // The other folder has no guard: a pause nothing enforces is never made.
        XCTAssertEqual(SessionLimitRules.expandingAccountFolders([pause(work)], groups: [[work, personal]],
                                                                 guarded: ["claude:" + work]).count, 1)
        // No group: nothing changes.
        XCTAssertEqual(SessionLimitRules.expandingAccountFolders([pause(work)], groups: [],
                                                                 guarded: ["claude:" + work, "claude:" + personal]).count, 1)
        // A folder paused on its own keeps its own pause.
        let both = SessionLimitRules.expandingAccountFolders([pause(work), pause(personal)], groups: [[work, personal]],
                                                             guarded: ["claude:" + work, "claude:" + personal])
        XCTAssertEqual(both.count, 2)
        XCTAssertTrue(both.allSatisfy { $0.sharedFrom == nil })
        // A budget belongs to one conversation.
        XCTAssertEqual(SessionLimitRules.expandingAccountFolders([pause(work, kind: .budget)], groups: [[work, personal]],
                                                                 guarded: ["claude:" + work, "claude:" + personal]).count, 1)
        // Spellings: the group's folder with a trailing slash still matches the pause.
        let slashed = SessionLimitRules.expandingAccountFolders([pause(work)], groups: [[work + "/", personal + "/"]],
                                                                guarded: ["claude:" + work, "claude:" + personal])
        XCTAssertEqual(slashed.map { $0.id }, ["claude:" + personal, "claude:" + work])
    }

    /// Personal and Default both say me@x.com (the guess behind the shared-login warning). Neither is part of the
    /// other, so there is no folder group: a pause from Default's numbers holds Default only, and a Resume of it lets
    /// Personal's own pause stand. A folder the person counted as part of Default IS held with it.
    func testTwoAccountsWithTheSameEmailPauseFromTheirOwnNumbersOnly() throws {
        let personalAccount = Account(id: "personal", label: "Personal", colorIndex: 2,
                                      claudeDir: "/Users/y/.claude-personal", codexHome: nil, isDefault: false)
        let accounts = [defaultAccount, personalAccount]
        let same = ClaudeIdentity(emailAddress: "me@x.com")
        XCTAssertEqual(AccountRules.sharedLoginGroups(accounts: accounts,
                                                      identities: ["default": same, "personal": same]).count, 1)
        let groups = FolderRoles.folderGroups(accounts: accounts, linked: [:])
        XCTAssertTrue(groups.isEmpty)
        let guarded: Set<String> = ["claude:" + defaultAccount.claudeDir, "claude:" + personalAccount.claudeDir]
        let held = SessionLimitRules.expandingAccountFolders([pause(defaultAccount.claudeDir)], groups: groups,
                                                             guarded: guarded)
        XCTAssertEqual(held.map { $0.id }, ["claude:" + defaultAccount.claudeDir])
        let both = [pause(defaultAccount.claudeDir), pause(personalAccount.claudeDir)]
        let shown = try XCTUnwrap(both.first)
        XCTAssertEqual(SessionLimitRules.resumeSources(for: shown, in: both, groups: groups).map { $0.id },
                       [shown.id])

        // "Part of Default": the extra folder pauses with Default (and only it).
        let extra = "/Users/y/.claude-extra"
        let linkedGroups = FolderRoles.folderGroups(accounts: accounts, linked: [extra: "default"])
        XCTAssertEqual(linkedGroups, [[defaultAccount.claudeDir, extra]])
        let withPart = SessionLimitRules.expandingAccountFolders([pause(defaultAccount.claudeDir)], groups: linkedGroups,
                                                                 guarded: guarded.union(["claude:" + extra]))
        XCTAssertEqual(withPart.map { $0.id }, ["claude:" + defaultAccount.claudeDir, "claude:" + extra])
    }
}
