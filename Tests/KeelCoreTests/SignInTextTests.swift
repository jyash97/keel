// SignInTextTests.swift
// Tests for the "not signed in" lines outside Settings (SignInText.swift): when Keel KNOWS an account has no Claude or
// Codex login (and that it says nothing when it cannot tell), the words with one account and with two, the sign-in
// line winning over the usage-off line, the dropdown row's lines and the menu bar tooltip.
import XCTest
@testable import KeelCore

final class SignInTextTests: XCTestCase {

    private let signedOut = ClaudeAuthStatus(loggedIn: false, authMethod: "none")
    private let signedIn = ClaudeAuthStatus(loggedIn: true, authMethod: "claude.ai")

    private func out(answer: ClaudeAuthStatus? = nil, current: Bool = true, file: Bool? = true,
                     version: String? = "2.1.320 (Claude Code)", key: Bool? = false) -> Bool {
        SignInRules.claudeSignedOut(answer: answer, answerIsCurrent: current, loginFileExists: file,
                                    versionOutput: version, keyInUse: key)
    }

    // MARK: - When Keel knows

    func testClaudeCodeSayingNotLoggedInIsKnown() {
        XCTAssertTrue(out(answer: signedOut))
        XCTAssertFalse(out(answer: signedIn))
        // Claude Code's answer wins over a stale email: the file exists and still the folder is signed out.
        XCTAssertTrue(out(answer: signedOut, file: true))
    }

    func testAnOldAnswerDoesNotCount() {
        // Something changed since (a sign-in terminal, a new email): the old "not logged in" may be wrong now.
        XCTAssertFalse(out(answer: signedOut, current: false, file: true))
        // ...unless there is still no `.claude.json` at all.
        XCTAssertTrue(out(answer: signedOut, current: false, file: false))
    }

    func testNoLoginFileMeansNotSignedInOnARecentClaudeCode() {
        XCTAssertTrue(out(file: false))
        XCTAssertTrue(out(file: false, version: "2.1.88"))
        // An older Claude Code shares one sign-in between folders: a new folder may well be signed in.
        XCTAssertFalse(out(file: false, version: "2.1.87"))
    }

    func testUnknownSaysNothing() {
        // Not looked yet, no answer, a file there without an answer, the version not known.
        XCTAssertFalse(out(file: nil))
        XCTAssertFalse(out(file: true))
        XCTAssertFalse(out(file: false, version: nil))
        XCTAssertFalse(out(file: false, version: "not a version"))
        // An answer that says neither way.
        XCTAssertFalse(out(answer: ClaudeAuthStatus(loggedIn: nil, authMethod: nil), file: true))
    }

    func testAKeyOrAnUnscannedEnvironmentSaysNothing() {
        // A credential variable or an apiKeyHelper applies: Claude Code may use it instead of a sign-in.
        XCTAssertFalse(out(answer: signedOut, key: true))
        XCTAssertFalse(out(file: false, key: true))
        // The environment scan has not run yet: Keel cannot rule a key out.
        XCTAssertFalse(out(answer: signedOut, key: nil))
        XCTAssertFalse(out(file: false, key: nil))
    }

    func testWhichOverridesApplyToAnAccount() {
        let variable = CredentialOverride(name: "ANTHROPIC_API_KEY", source: "~/.zshrc")
        let helper = CredentialOverride(name: "apiKeyHelper", source: "~/.claude-work/settings.json", accountId: "work")
        XCTAssertFalse(SignInRules.keyInUse([], accountId: "work"))
        XCTAssertTrue(SignInRules.keyInUse([variable], accountId: "personal"))
        XCTAssertTrue(SignInRules.keyInUse([helper], accountId: "work"))
        XCTAssertFalse(SignInRules.keyInUse([helper], accountId: "personal"))
    }

    func testCodexIsKnownOnlyFromItsOwnFolder() {
        XCTAssertTrue(SignInRules.codexSignedOut(.notLoggedIn, hasOwnFolder: true))
        XCTAssertFalse(SignInRules.codexSignedOut(.loggedIn, hasOwnFolder: true))
        XCTAssertFalse(SignInRules.codexSignedOut(.unknown, hasOwnFolder: true))
        XCTAssertFalse(SignInRules.codexSignedOut(nil, hasOwnFolder: true))
        // No Codex folder of its own (none, or another account's): not this account's sign-in to fix.
        XCTAssertFalse(SignInRules.codexSignedOut(.notLoggedIn, hasOwnFolder: false))
    }

    func testTheLoginFilesOfAnAccount() {
        let home = "/Users/y"
        let personal = Account(id: "personal", label: "Personal", colorIndex: 1, claudeDir: home + "/.claude-personal",
                               codexHome: nil, isDefault: false)
        XCTAssertEqual(SignInRules.loginFiles(for: personal, home: home, keepDefaultConfigDir: nil),
                       [home + "/.claude-personal/.claude.json"])
        let main = Account(id: "default", label: "Default", colorIndex: 0, claudeDir: home + "/.claude",
                           codexHome: nil, isDefault: true)
        XCTAssertEqual(SignInRules.loginFiles(for: main, home: home, keepDefaultConfigDir: nil),
                       [home + "/.claude.json", home + "/.claude/.claude.json"])
    }

    // MARK: - Words

    func testCardLinesWithOneAccountAndWithTwo() {
        XCTAssertEqual(SignInText.claudeCard(account: "Personal"), "Personal isn't signed in to Claude yet.")
        XCTAssertEqual(SignInText.claudeCard(account: nil), "Claude isn't signed in yet.")
        XCTAssertEqual(SignInText.codexCard(account: "Personal"), "Codex isn't signed in for Personal yet.")
        XCTAssertEqual(SignInText.codexCard(account: nil), "Codex isn't signed in yet.")
        XCTAssertEqual(SignInText.button, "Sign in")
    }

    func testTheSignInLineWinsOverTheUsageOffLine() {
        let usageOff = StatusLineText.usageOff(account: "Personal")
        let signIn = SignInText.claudeCard(account: "Personal")
        let both = SignInText.cardLines(signIn: signIn, hint: usageOff)
        XCTAssertEqual(both.signIn, signIn)
        XCTAssertNil(both.hint, "never both lines")
        let onlyHint = SignInText.cardLines(signIn: nil, hint: usageOff)
        XCTAssertNil(onlyHint.signIn)
        XCTAssertEqual(onlyHint.hint, usageOff)
    }

    func testDropdownRowWords() {
        // The same words as the row's status line, so Settings and the dropdown say one thing.
        XCTAssertEqual(SignInText.claudeRow,
                       AccountText.statusLine(claudeSignedIn: false, codex: .noFolder))
        XCTAssertTrue(AccountText.statusLine(claudeSignedIn: true, codex: .notSignedIn).hasSuffix(SignInText.codexRow))
        XCTAssertEqual(SignInText.rowHelp(label: "Personal", codex: false), "Sign in to Claude as Personal")
        XCTAssertEqual(SignInText.rowHelp(label: "Personal", codex: true), "Sign in to Codex as Personal")
        XCTAssertEqual(SignInText.rowHelp(label: nil, codex: false), "Sign in to Claude")
    }

    func testTheQuietLineLosesWhatTheWarnLineSays() {
        let line = AccountText.statusLine(claudeSignedIn: false, codex: .signedIn, limitsOn: true)
        XCTAssertEqual(SignInText.statusWithoutSignIn(line, claude: true, codex: false),
                       "Codex signed in \u{00B7} Limits on")
        XCTAssertEqual(SignInText.statusWithoutSignIn(line, claude: false, codex: false), line)
        let both = AccountText.statusLine(claudeSignedIn: false, codex: .notSignedIn)
        XCTAssertEqual(SignInText.statusWithoutSignIn(both, claude: true, codex: true), "")
        // A quiet "Claude signed in" never stands next to a warn "Claude not signed in".
        let stale = AccountText.statusLine(claudeSignedIn: true, codex: .noFolder, limitsOn: false)
        XCTAssertEqual(SignInText.statusWithoutSignIn(stale, claude: true, codex: false), "Limits off")
    }

    func testMenuBarLine() {
        XCTAssertEqual(SignInText.menuBarLine(account: "Personal"), "Claude isn't signed in for Personal")
        XCTAssertEqual(SignInText.menuBarLine(account: nil), "Claude isn't signed in yet")
        XCTAssertEqual(SignInText.foldedShort, "not signed in")
    }
}
