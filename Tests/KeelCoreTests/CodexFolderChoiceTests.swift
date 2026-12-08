// CodexFolderChoiceTests.swift
// Which Codex folder the usage row reads (AccountRules.runningCodexHomes / codexFolderToRead).
import XCTest
@testable import KeelCore

final class CodexFolderChoiceTests: XCTestCase {
    private let home = "/Users/y"

    func testASessionWithoutCodexHomeCountsAsTheDefaultFolder() {
        let running = AccountRules.runningCodexHomes(sessionHomes: [nil, ""], defaultHome: home + "/.codex")
        XCTAssertEqual(running, [home + "/.codex"])
    }

    func testRunningFoldersAreCleanedDeduplicatedAndSorted() {
        let running = AccountRules.runningCodexHomes(
            sessionHomes: [home + "/.codex-work/", home + "/.codex-work", nil], defaultHome: home + "/.codex")
        XCTAssertEqual(running, [home + "/.codex", home + "/.codex-work"])
    }

    func testARunningDefaultFolderSessionIsReadEvenWhenWorkIsActive() {
        // Work is the active account, but the only Codex session runs in ~/.codex (no CODEX_HOME).
        let running = AccountRules.runningCodexHomes(sessionHomes: [nil], defaultHome: home + "/.codex")
        XCTAssertEqual(AccountRules.codexFolderToRead(running: running, activeHome: home + "/.codex-work"),
                       home + "/.codex")
    }

    func testTheActiveAccountsFolderWinsWhenASessionRunsThere() {
        let running = [home + "/.codex", home + "/.codex-work"]
        XCTAssertEqual(AccountRules.codexFolderToRead(running: running, activeHome: home + "/.codex-work/"),
                       home + "/.codex-work")
    }

    func testWithTwoOtherFoldersRunningTheFirstSortedOneIsStable() {
        let running = [home + "/.codex-a", home + "/.codex-b"]
        XCTAssertEqual(AccountRules.codexFolderToRead(running: running, activeHome: home + "/.codex"),
                       home + "/.codex-a")
    }

    func testWithNoCodexRunningTheRowFollowsTheActiveAccount() {
        XCTAssertEqual(AccountRules.codexFolderToRead(running: [], activeHome: home + "/.codex-work"),
                       home + "/.codex-work")
    }

    func testAServerWithOpenChatsCountsAsRunning() {
        // Someone who only uses Codex in Cursor: no terminal session, but the extension's server holds a chat in
        // ~/.codex-work (the caller passes only servers with open conversations).
        let running = AccountRules.runningCodexHomes(sessionHomes: [], serviceHomes: [home + "/.codex-work"],
                                                     defaultHome: home + "/.codex")
        XCTAssertEqual(running, [home + "/.codex-work"])
        XCTAssertEqual(AccountRules.codexFolderToRead(running: running, activeHome: home + "/.codex"),
                       home + "/.codex-work")
        // A server without CODEX_HOME is ~/.codex; one folder seen twice is listed once.
        let both = AccountRules.runningCodexHomes(sessionHomes: [nil], serviceHomes: [nil, home + "/.codex/"],
                                                  defaultHome: home + "/.codex")
        XCTAssertEqual(both, [home + "/.codex"])
    }
}

final class BadgeLetterTests: XCTestCase {
    private typealias Entry = (dir: String, label: String, profileIndex: Int?)

    func testOneProfileIsAlwaysC() {
        let letters = AccountRules.badgeLetters(stable: [(dir: "/a", label: "Work", profileIndex: 0)] as [Entry],
                                                profileCount: 1)
        XCTAssertEqual(letters["/a"], "C")
    }

    func testTheInitialIsUsedWhenItIsFree() {
        let entries: [Entry] = [(dir: "/a", label: "Personal", profileIndex: 0), (dir: "/b", label: "Work", profileIndex: 1)]
        let letters = AccountRules.badgeLetters(stable: entries, profileCount: 2)
        XCTAssertEqual(letters["/a"], "P")
        XCTAssertEqual(letters["/b"], "W")
    }

    func testTwoAccountsWithTheSameInitialKeepTheirLettersWhateverTheActiveAccountIs() {
        // The stable order is fixed by the profile list: the first one keeps the initial, the second
        // gets its number. The caller never passes the active account first, so this cannot swap.
        let entries: [Entry] = [(dir: "/a", label: "Work", profileIndex: 0), (dir: "/b", label: "Web", profileIndex: 1)]
        let first = AccountRules.badgeLetters(stable: entries, profileCount: 2)
        let second = AccountRules.badgeLetters(stable: entries, profileCount: 2)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first["/a"], "W")
        XCTAssertEqual(first["/b"], "2")
    }

    func testXIsLeftToCodex() {
        let entries: [Entry] = [(dir: "/a", label: "Xavier", profileIndex: 0), (dir: "/b", label: "Work", profileIndex: 1)]
        let letters = AccountRules.badgeLetters(stable: entries, profileCount: 2)
        XCTAssertEqual(letters["/a"], "1")
        XCTAssertEqual(letters["/b"], "W")
    }

    func testAFolderOutsideTheProfileListGetsANumberAfterTheListed() {
        let entries: [Entry] = [(dir: "/a", label: "Work", profileIndex: 0), (dir: "/z", label: "Wild", profileIndex: nil)]
        let letters = AccountRules.badgeLetters(stable: entries, profileCount: 1)
        XCTAssertEqual(letters["/z"], "3")   // profileCount (1) + position (1) + 1
    }
}
