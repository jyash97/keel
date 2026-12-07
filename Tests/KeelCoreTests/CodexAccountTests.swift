// CodexAccountTests.swift
// Whose Codex a folder is (AccountRules.codexOwner / account(forCodexHome:) / codexMatchKey), which second folder the
// tick reads for the active account (activeCodexFolderToRead), and the user's own CODEX_HOME that the default account
// keeps (UserCodexHomeRules).
import XCTest
@testable import KeelCore

final class CodexAccountTests: XCTestCase {
    private let home = "/Users/y"
    private var defaultCodex: String { home + "/.codex" }

    private func make(_ id: String, codex: String?, isDefault: Bool = false) -> Account {
        Account(id: id, label: String(id.prefix(1)).uppercased() + String(id.dropFirst()), colorIndex: 0,
                claudeDir: isDefault ? home + "/.claude" : home + "/.claude-" + id, codexHome: codex, isDefault: isDefault)
    }

    // MARK: - Whose Codex a folder is

    func testTheDefaultFolderBelongsToTheDefaultAccountEvenWhenAnotherHasNoFolder() {
        // Personal has no Codex folder of its own: CODEX_HOME is cleared for it, so it uses ~/.codex too.
        let list = [make("default", codex: defaultCodex, isDefault: true), make("personal", codex: nil)]
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: defaultCodex, accounts: list, defaultCodexHome: defaultCodex)?.id,
                       "default")
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: nil, accounts: list, defaultCodexHome: defaultCodex)?.id, "default")
        XCTAssertEqual(AccountRules.account(forCodexHome: "", accounts: list, defaultCodexHome: defaultCodex)?.id, "default")
    }

    func testAnAccountWithNoCodexFolderOwnsTheDefaultFolderWhenNoOtherUsesIt() {
        let list = [make("work", codex: home + "/.codex-work"), make("personal", codex: nil)]
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: defaultCodex, accounts: list, defaultCodexHome: defaultCodex)?.id,
                       "personal")
        XCTAssertEqual(AccountRules.account(forCodexHome: nil, accounts: list, defaultCodexHome: defaultCodex)?.id,
                       "personal")
    }

    func testTheDefaultAccountWinsAFolderItSharesAndMatchesCodexSharedWith() {
        let work = make("work", codex: defaultCodex)
        let main = make("default", codex: nil, isDefault: true)
        let list = [work, main]
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: defaultCodex, accounts: list, defaultCodexHome: defaultCodex)?.id,
                       "default")
        XCTAssertEqual(AccountRules.account(forCodexHome: defaultCodex, accounts: list, defaultCodexHome: defaultCodex)?.id,
                       "default")
        XCTAssertEqual(AccountRules.codexSharedWith(work, accounts: list, home: home)?.id, "default")
        XCTAssertNil(AccountRules.codexSharedWith(main, accounts: list, home: home))
    }

    func testAFolderNoAccountUsesHasNoOwner() {
        let list = [make("default", codex: defaultCodex, isDefault: true), make("work", codex: home + "/.codex-work")]
        XCTAssertNil(AccountRules.codexOwner(ofFolder: home + "/.codex-lab", accounts: list, defaultCodexHome: defaultCodex))
        XCTAssertNil(AccountRules.codexOwner(ofFolder: defaultCodex, accounts: [], defaultCodexHome: defaultCodex))
    }

    func testSpellingsOfOneFolderMatch() {
        let list = [make("default", codex: defaultCodex, isDefault: true), make("work", codex: home + "//.codex-work/")]
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: home + "/.codex-work", accounts: list,
                                               defaultCodexHome: defaultCodex)?.id, "work")
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: home + "/.codex//", accounts: list,
                                               defaultCodexHome: defaultCodex)?.id, "default")
        XCTAssertEqual(AccountRules.codexMatchKey(home + "//.codex-work/"), home + "/.codex-work")
    }

    func testARelativeOrEmptyFolderIsOnlyCleaned() {
        XCTAssertEqual(AccountRules.codexMatchKey(""), "")
        XCTAssertEqual(AccountRules.codexMatchKey("codex//x/"), "codex/x")
    }

    func testALinkToAFolderIsThatFolder() throws {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("keel-codex-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let root = GitFixture.realPath(base.path)
        try fm.createDirectory(atPath: root + "/.codex", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: root + "/.codex-work", withDestinationPath: root + "/.codex")
        XCTAssertEqual(AccountRules.codexMatchKey(root + "/.codex-work"), AccountRules.codexMatchKey(root + "/.codex"))

        // Codex canonicalizes CODEX_HOME: the two accounts are one sign-in, the default account's.
        let main = Account(id: "default", label: "Default", colorIndex: 0, claudeDir: root + "/.claude",
                           codexHome: nil, isDefault: true)
        let work = Account(id: "work", label: "Work", colorIndex: 1, claudeDir: root + "/.claude-work",
                           codexHome: root + "/.codex-work", isDefault: false)
        XCTAssertEqual(AccountRules.codexSharedWith(work, accounts: [main, work], home: root)?.id, "default")
        XCTAssertEqual(AccountRules.codexOwner(ofFolder: root + "/.codex-work", accounts: [main, work],
                                               defaultCodexHome: root + "/.codex")?.id, "default")
        // Only matching follows the link: what the account stores (and exports) is the text it was given.
        XCTAssertEqual(AccountRules.environment(for: work, home: root).codexHome, root + "/.codex-work")
    }

    // MARK: - Which folders the tick reads

    func testRunningSpellingsOfOneFolderCountOnce() {
        let running = AccountRules.runningCodexHomes(sessionHomes: [home + "//.codex-work", home + "/.codex-work/", nil],
                                                     defaultHome: defaultCodex)
        XCTAssertEqual(running.count, 2)
        XCTAssertEqual(running.first, defaultCodex)
        XCTAssertEqual(AccountRules.codexFolderToRead(running: running, activeHome: home + "/.codex-work"),
                       home + "/.codex-work")
    }

    func testTheActiveFolderIsReadTooWhileASessionElsewhereIsRead() {
        let main = make("default", codex: defaultCodex, isDefault: true)
        let personal = make("personal", codex: home + "/.codex-personal")
        let list = [main, personal]
        XCTAssertEqual(AccountRules.activeCodexFolderToRead(readFolder: defaultCodex, active: personal, accounts: list,
                                                            defaultCodexHome: defaultCodex), home + "/.codex-personal")
        // The folder read already is the active one: nothing more.
        XCTAssertNil(AccountRules.activeCodexFolderToRead(readFolder: home + "/.codex-personal/", active: personal,
                                                          accounts: list, defaultCodexHome: defaultCodex))
        // One account: the Now tab shows every card, nothing more to read.
        XCTAssertNil(AccountRules.activeCodexFolderToRead(readFolder: home + "/.codex-lab", active: main, accounts: [main],
                                                          defaultCodexHome: defaultCodex))
        XCTAssertNil(AccountRules.activeCodexFolderToRead(readFolder: defaultCodex, active: nil, accounts: list,
                                                          defaultCodexHome: defaultCodex))
    }

    func testAnAccountThatSharesTheDefaultFolderHasNoCodexOfItsOwnToRead() {
        // Personal has no folder: it uses ~/.codex, Default's sign-in. Those numbers are Default's, not Personal's.
        let main = make("default", codex: defaultCodex, isDefault: true)
        let personal = make("personal", codex: nil)
        XCTAssertNil(AccountRules.activeCodexFolderToRead(readFolder: home + "/.codex-work", active: personal,
                                                          accounts: [main, personal], defaultCodexHome: defaultCodex))
        // Default itself does get its folder read.
        XCTAssertEqual(AccountRules.activeCodexFolderToRead(readFolder: home + "/.codex-work", active: main,
                                                            accounts: [main, personal], defaultCodexHome: defaultCodex),
                       defaultCodex)
    }

    // MARK: - The user's own CODEX_HOME

    func testTheLastAssignmentInTheShellFilesIsTheUsersCodexHome() {
        let files: [(path: String, text: String)] = [
            ("~/.zshenv", "export CODEX_HOME=/Users/y/.codex-old\n"),
            ("~/.zshrc", "# mine\nexport CODEX_HOME=\"$HOME/.config/codex\"\n")
        ]
        let found = UserCodexHomeRules.find(files: files, launchdValue: "/elsewhere", home: home,
                                            defaultCodexHome: defaultCodex)
        XCTAssertEqual(found, UserCodexHomeSetting(source: "~/.zshrc", value: home + "/.config/codex"))
    }

    func testKeelsOwnBlockIsNotTheUsersLine() {
        let text = "export CODEX_HOME=~/.config/codex\n" + ShellHookRules.beginMarker
            + "\nexport CODEX_HOME='/Users/y/.codex-work'\n" + ShellHookRules.endMarker + "\n"
        let found = UserCodexHomeRules.find(files: [("~/.zshrc", text)], launchdValue: nil, home: home,
                                            defaultCodexHome: defaultCodex)
        XCTAssertEqual(found?.value, home + "/.config/codex")
    }

    func testLaunchdCountsOnlyWithoutAShellLine() {
        XCTAssertEqual(UserCodexHomeRules.find(files: [], launchdValue: "/Volumes/x/codex", home: home,
                                               defaultCodexHome: defaultCodex),
                       UserCodexHomeSetting(source: "launchctl", value: "/Volumes/x/codex"))
        XCTAssertNil(UserCodexHomeRules.find(files: [], launchdValue: nil, home: home, defaultCodexHome: defaultCodex))
    }

    func testNothingToKeepForTheDefaultFolderAnUnreadableValueOrARelativePath() {
        func find(_ line: String) -> UserCodexHomeSetting? {
            UserCodexHomeRules.find(files: [("~/.zshrc", line)], launchdValue: "/Volumes/x/codex", home: home,
                                    defaultCodexHome: defaultCodex)
        }
        XCTAssertNil(find("export CODEX_HOME=~/.codex/"))
        XCTAssertNil(find("export CODEX_HOME=$XDG_CONFIG_HOME/codex"))
        XCTAssertNil(find("export CODEX_HOME=codex"))
    }

    func testTheDefaultAccountIsPairedWithTheUsersFolderAndExportsIt() throws {
        let main = make("default", codex: defaultCodex, isDefault: true)
        let work = make("work", codex: home + "/.codex-work")
        let paired = try XCTUnwrap(UserCodexHomeRules.pairingDefault(
            accounts: [main, work], userCodexHome: home + "/.config/codex/", defaultCodexHome: defaultCodex,
            folderExists: { _ in true }))
        XCTAssertEqual(paired.first(where: { $0.isDefault })?.codexHome, home + "/.config/codex")
        XCTAssertEqual(paired.first(where: { $0.id == "work" })?.codexHome, home + "/.codex-work")
        // Never unset: the default account's file exports the user's folder.
        let defaultAccount = try XCTUnwrap(paired.first(where: { $0.isDefault }))
        let text = ActiveAccountWriter.shContent(for: defaultAccount, home: home)
        XCTAssertTrue(text.contains("export CODEX_HOME='/Users/y/.config/codex'"), text)
        XCTAssertFalse(text.contains("unset CODEX_HOME"), text)
        XCTAssertTrue(ActiveAccountWriter.fishContent(for: defaultAccount, home: home)
            .contains("set -gx CODEX_HOME '/Users/y/.config/codex'"))
    }

    func testAnUnpairedDefaultAccountIsPairedToo() {
        let main = make("default", codex: nil, isDefault: true)
        let paired = UserCodexHomeRules.pairingDefault(accounts: [main], userCodexHome: "/Volumes/x/codex",
                                                       defaultCodexHome: defaultCodex, folderExists: { _ in true })
        XCTAssertEqual(paired?.first?.codexHome, "/Volumes/x/codex")
    }

    func testThePairingChangesNothingWhenItShouldNot() {
        let main = make("default", codex: defaultCodex, isDefault: true)
        let wanted = home + "/.config/codex"
        func pair(_ accounts: [Account], exists: Bool = true, value: String? = "/Users/y/.config/codex") -> [Account]? {
            UserCodexHomeRules.pairingDefault(accounts: accounts, userCodexHome: value, defaultCodexHome: defaultCodex,
                                              folderExists: { _ in exists })
        }
        XCTAssertNil(pair([main], value: nil))
        XCTAssertNil(pair([main], exists: false), "Codex refuses a CODEX_HOME that does not exist")
        XCTAssertNil(pair([main], value: "relative/codex"))
        XCTAssertNil(pair([make("work", codex: wanted)]), "no default account")
        XCTAssertNil(pair([make("default", codex: wanted + "/", isDefault: true)]), "already paired with it")
        XCTAssertNil(pair([make("default", codex: home + "/.codex-mine", isDefault: true)]),
                     "a folder the user chose for Default stays")
        XCTAssertNil(pair([main, make("work", codex: wanted)]), "that folder is Work's Codex sign-in")
    }

    func testTheCardLineSaysWhatStays() {
        XCTAssertEqual(UserCodexHomeRules.keptDetail(source: "~/.zshrc", value: "~/.config/codex", defaultName: "Default"),
                       "~/.zshrc sets CODEX_HOME to ~/.config/codex. Default keeps that Codex folder, so new terminals of"
                       + " Default still use it and its sign-in.")
    }

    func testTheScannerReadsTheShellFileAndLaunchd() throws {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("keel-codexhome-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let root = GitFixture.realPath(base.path)
        let paths = Paths(home: root)
        try "export CODEX_HOME=\"$HOME/.config/codex\"\n".write(toFile: root + "/.zshrc", atomically: true, encoding: .utf8)
        let scanner = UserCodexHomeScanner(paths: paths, getenv: { "/from/launchd" })
        XCTAssertEqual(scanner.find(shell: .zsh, keelSetsEnvironment: false),
                       UserCodexHomeSetting(source: "~/.zshrc", value: root + "/.config/codex"))

        try fm.removeItem(atPath: root + "/.zshrc")
        XCTAssertEqual(scanner.find(shell: .zsh, keelSetsEnvironment: false)?.value, "/from/launchd")
        // With the Dock setting on, launchd's CODEX_HOME is Keel's own.
        XCTAssertNil(scanner.find(shell: .zsh, keelSetsEnvironment: true))
    }
}
