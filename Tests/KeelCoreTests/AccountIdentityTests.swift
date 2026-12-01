// AccountIdentityTests.swift
// Tests for what Keel learns about a login: the `oauthAccount` part of `.claude.json` (three text fields
// and nothing else), the cached reader, and the output of `codex login status`.
import XCTest
@testable import KeelCore

final class AccountIdentityTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-id-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    /// A shortened `.claude.json`: a project history with prompts and braces in strings, an
    /// `oauthAccount` object with more fields than Keel keeps, and things around it.
    private let sample = #"""
    {
      "numStartups": 12,
      "projects": {
        "/Users/y/code/app": {
          "history": [ { "display": "please {\"oauthAccount\": {\"emailAddress\": \"fake@evil.com\"}} \\ done" } ],
          "allowedTools": []
        }
      },
      "oauthAccount": {
        "accountUuid": "11111111-2222-3333-4444-555555555555",
        "emailAddress": "me@work.com",
        "organizationUuid": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
        "displayName": "Me Myself",
        "organizationName": "Acme Inc",
        "hasExtraUsageEnabled": true
      },
      "userID": "abcdef",
      "theme": "dark"
    }
    """#

    // MARK: - oauthAccount

    func testTheThreeFieldsAreRead() {
        let identity = OAuthAccountParser.parse(Data(sample.utf8))
        XCTAssertEqual(identity?.emailAddress, "me@work.com")
        XCTAssertEqual(identity?.displayName, "Me Myself")
        XCTAssertEqual(identity?.organizationName, "Acme Inc")
    }

    func testAMentionInsideAPromptIsNotTheAccount() {
        let text = #"{"projects":{"a":{"history":["{\"oauthAccount\": {\"emailAddress\": \"fake@evil.com\"}}"]}}}"#
        XCTAssertNil(OAuthAccountParser.parse(Data(text.utf8)))
    }

    func testNothingElseOfTheFileIsKept() {
        // ClaudeIdentity has exactly three fields; the ids, flags and project history have nowhere to go.
        let identity = OAuthAccountParser.parse(Data(sample.utf8))
        let fields = Mirror(reflecting: ClaudeIdentity()).children.map { $0.label ?? "" }.sorted()
        XCTAssertEqual(fields, ["displayName", "emailAddress", "organizationName"])
        XCTAssertFalse(String(describing: identity as Any).contains("11111111"))
        XCTAssertFalse(String(describing: identity as Any).contains("userID"))
    }

    func testMissingOrOddShapesGiveNil() {
        XCTAssertNil(OAuthAccountParser.parse(Data("{}".utf8)))
        XCTAssertNil(OAuthAccountParser.parse(Data(#"{"oauthAccount": null}"#.utf8)))
        XCTAssertNil(OAuthAccountParser.parse(Data(#"{"oauthAccount": "me@work.com"}"#.utf8)))
        XCTAssertNil(OAuthAccountParser.parse(Data(#"{"oauthAccount": {}}"#.utf8)))
        XCTAssertNil(OAuthAccountParser.parse(Data("[1,2,3]".utf8)))
        XCTAssertNil(OAuthAccountParser.parse(Data("not json at all".utf8)))
        XCTAssertNil(OAuthAccountParser.parse(Data()))
    }

    func testTextFieldsAreCleanedAndCut() {
        let long = String(repeating: "x", count: 500)
        let text = "{\"oauthAccount\": {\"emailAddress\": \"a@b.com\\nINJECT\", \"displayName\": \"\(long)\"}}"
        let identity = OAuthAccountParser.parse(Data(text.utf8))
        XCTAssertEqual(identity?.emailAddress, "a@b.com INJECT")
        XCTAssertEqual(identity?.displayName?.count, 80)
        XCTAssertNil(identity?.organizationName)
    }

    func testAKeyOrderWithTheAccountFirstOrLastWorks() {
        XCTAssertEqual(OAuthAccountParser.parse(Data(#"{"oauthAccount":{"emailAddress":"a@b.com"}}"#.utf8))?.emailAddress, "a@b.com")
        XCTAssertEqual(OAuthAccountParser.parse(Data(#"{"a":1,"b":[1,{"c":2}],"oauthAccount":{"emailAddress":"z@b.com"}}"#.utf8))?.emailAddress, "z@b.com")
    }

    // MARK: - The reader

    private func writeFile(_ text: String, to path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }

    func testTheDefaultProfileReadsHomeClaudeJson() {
        writeFile(sample, to: home + "/.claude.json")
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude", isDefault: true)?.emailAddress, "me@work.com")
    }

    func testAnotherProfileReadsItsOwnFolder() {
        writeFile(sample, to: home + "/.claude.json")
        writeFile(#"{"oauthAccount":{"emailAddress":"p@home.com"}}"#, to: home + "/.claude-personal/.claude.json")
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-personal", isDefault: false)?.emailAddress, "p@home.com")
        XCTAssertNil(reader.identity(forClaudeDir: home + "/.claude-none", isDefault: false))
    }

    func testAHalfWrittenFileKeepsTheLastGoodAnswer() throws {
        let path = home + "/.claude-work/.claude.json"
        writeFile(#"{"oauthAccount":{"emailAddress":"w@work.com"},"x":1}"#, to: path)
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false)?.emailAddress, "w@work.com")
        // Claude Code is saving: the file is cut in the middle (and its size and date change).
        writeFile(#"{"oauthAccount":{"emailAddress":"w@wo"#, to: path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: path)
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false)?.emailAddress, "w@work.com")
    }

    func testALoginThatChangesIsSeenOnTheNextRead() throws {
        let path = home + "/.claude-work/.claude.json"
        writeFile(#"{"oauthAccount":{"emailAddress":"old@work.com"}}"#, to: path)
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false)?.emailAddress, "old@work.com")
        writeFile(#"{"oauthAccount":{"emailAddress":"new-address@work.com"}}"#, to: path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: path)
        // A minute later (the periodic look reads a changed file at most once a minute).
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false,
                                       now: Date().addingTimeInterval(120))?.emailAddress, "new-address@work.com")
    }

    func testAChangedFileIsNotReadAgainWithinAMinuteUnlessForced() throws {
        let path = home + "/.claude-work/.claude.json"
        let first = Date()
        writeFile(#"{"oauthAccount":{"emailAddress":"old@work.com"}}"#, to: path)
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false, now: first)?.emailAddress,
                       "old@work.com")
        // Claude Code saved the file again (new size and date), but the last read was 10 s ago.
        writeFile(#"{"oauthAccount":{"emailAddress":"new-address@work.com"},"more":"data"}"#, to: path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: path)
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false,
                                       now: first.addingTimeInterval(10))?.emailAddress, "old@work.com")
        // Opening the panel forces a fresh look.
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false, force: true,
                                       now: first.addingTimeInterval(11))?.emailAddress, "new-address@work.com")
    }

    func testAChangedFileIsReadAgainAfterTheFloor() throws {
        let path = home + "/.claude-work/.claude.json"
        let first = Date()
        writeFile(#"{"oauthAccount":{"emailAddress":"old@work.com"}}"#, to: path)
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false, now: first)?.emailAddress,
                       "old@work.com")
        writeFile(#"{"oauthAccount":{"emailAddress":"new-address@work.com"},"more":"data"}"#, to: path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: path)
        let later = first.addingTimeInterval(AccountIdentityReader.reparseFloor + 1)
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false, now: later)?.emailAddress,
                       "new-address@work.com")
    }

    func testALogoutIsNotHiddenByTheFloor() throws {
        // The floor only keeps an answer that HAS a login; a file without one is read every time.
        let path = home + "/.claude-work/.claude.json"
        let first = Date()
        writeFile(#"{"numStartups":1}"#, to: path)
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertNil(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false, now: first))
        writeFile(#"{"oauthAccount":{"emailAddress":"in@work.com"},"more":"data"}"#, to: path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: path)
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-work", isDefault: false,
                                       now: first.addingTimeInterval(5))?.emailAddress, "in@work.com")
    }

    func testTheDefaultProfileUsesTheSecondFileOnlyWhenTheFirstIsMissing() {
        let reader = AccountIdentityReader(paths: Paths(home: home))
        writeFile(#"{"oauthAccount":{"emailAddress":"old@past.com"}}"#, to: home + "/.claude/.claude.json")
        // ~/.claude.json does not exist: the file in ~/.claude is looked at.
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude", isDefault: true)?.emailAddress, "old@past.com")
        // ~/.claude.json exists and is logged out: it decides, the old file must not show a stale email.
        writeFile(#"{"numStartups": 3}"#, to: home + "/.claude.json")
        XCTAssertNil(reader.identity(forClaudeDir: home + "/.claude", isDefault: true))
        // ~/.claude.json logged in: its own email.
        writeFile(sample, to: home + "/.claude.json")
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude", isDefault: true)?.emailAddress, "me@work.com")
    }

    func testAHalfWrittenHomeClaudeJsonNeverLetsTheOldFileStandIn() throws {
        // The work account is the default one: Claude Code saves ~/.claude.json while Keel looks for the first
        // time. The old ~/.claude/.claude.json (from a time CLAUDE_CONFIG_DIR was set) must not show its email.
        writeFile(#"{"oauthAccount":{"emailAddress":"old@past.com"}}"#, to: home + "/.claude/.claude.json")
        writeFile(#"{"oauthAccount":{"emailAddress":"me@wo"#, to: home + "/.claude.json")
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertNil(reader.identity(forClaudeDir: home + "/.claude", isDefault: true, force: true))
        XCTAssertNil(reader.hasLogin(forClaudeDir: home + "/.claude", isDefault: true), "unknown, not logged out")
        // Saved whole: its own email.
        writeFile(sample, to: home + "/.claude.json")
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: home + "/.claude.json")
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude", isDefault: true, force: true)?.emailAddress,
                       "me@work.com")
        // Cut in half again: the last good answer of ~/.claude.json, still not the old file.
        writeFile(#"{"oauthAccount":{"emailAddress":"me@wo"#, to: home + "/.claude.json")
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: home + "/.claude.json")
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude", isDefault: true, force: true)?.emailAddress,
                       "me@work.com")
    }

    func testANamedFolderNeverReadsTheHomeFile() {
        // A personal account added next to the work one: its login is only ever its own folder's file.
        writeFile(sample, to: home + "/.claude.json")
        let reader = AccountIdentityReader(paths: Paths(home: home))
        XCTAssertNil(reader.identity(forClaudeDir: home + "/.claude-personal", isDefault: false))
        XCTAssertNil(reader.hasLogin(forClaudeDir: home + "/.claude-personal", isDefault: false))
        writeFile(#"{"oauthAccount":{"emailAddress":"me@home.com"}}"#, to: home + "/.claude-personal/.claude.json")
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude-personal", isDefault: false)?.emailAddress,
                       "me@home.com")
        // The work account still reads ~/.claude.json.
        XCTAssertEqual(reader.identity(forClaudeDir: home + "/.claude", isDefault: true)?.emailAddress, "me@work.com")
    }

    func testHasLoginIsTrueFalseOrUnknown() {
        let reader = AccountIdentityReader(paths: Paths(home: home))
        writeFile(#"{"oauthAccount":{"emailAddress":"w@work.com"}}"#, to: home + "/.claude-work/.claude.json")
        XCTAssertEqual(reader.hasLogin(forClaudeDir: home + "/.claude-work", isDefault: false), true)
        // Read whole, no login: an API key, Bedrock or Vertex profile.
        writeFile(#"{"numStartups": 3}"#, to: home + "/.claude-api/.claude.json")
        XCTAssertEqual(reader.hasLogin(forClaudeDir: home + "/.claude-api", isDefault: false), false)
        // No file, or a file cut in the middle (Claude Code is saving it): unknown, never "no login".
        XCTAssertNil(reader.hasLogin(forClaudeDir: home + "/.claude-none", isDefault: false))
        writeFile(#"{"numStartups": 3, "x": "#, to: home + "/.claude-half/.claude.json")
        XCTAssertNil(reader.hasLogin(forClaudeDir: home + "/.claude-half", isDefault: false))
        // The default profile: ~/.claude.json decides.
        writeFile(#"{"numStartups": 3}"#, to: home + "/.claude.json")
        XCTAssertEqual(reader.hasLogin(forClaudeDir: home + "/.claude", isDefault: true), false)
    }

    func testWhereTheLoginFileIs() {
        XCTAssertEqual(AccountIdentityReader.candidatePaths(claudeDir: "/h/.claude", isDefault: true, home: "/h"),
                       ["/h/.claude.json", "/h/.claude/.claude.json"])
        XCTAssertEqual(AccountIdentityReader.candidatePaths(claudeDir: "/h/.claude-w", isDefault: false, home: "/h"),
                       ["/h/.claude-w/.claude.json"])
    }

    // MARK: - codex login status

    func testStatusOutputIsReadByItsFirstStateLine() {
        XCTAssertEqual(CodexLoginStatus.parse("Logged in using ChatGPT\n"), .loggedIn)
        XCTAssertEqual(CodexLoginStatus.parse("Logged in using an API key - sk-***abcd\n"), .loggedIn)
        XCTAssertEqual(CodexLoginStatus.parse("Not logged in\n"), .notLoggedIn)
        XCTAssertEqual(CodexLoginStatus.parse("not logged in"), .notLoggedIn)
        XCTAssertEqual(CodexLoginStatus.parse("WARNING: something\nLogged in using ChatGPT"), .loggedIn)
        XCTAssertEqual(CodexLoginStatus.parse(""), .unknown)
        XCTAssertEqual(CodexLoginStatus.parse("error: unrecognized subcommand 'login'"), .unknown)
    }

    func testFallbackLooksOnlyAtWhetherTheFileExists() {
        XCTAssertEqual(CodexLoginStatus.fallback(authFileExists: true), .loggedIn)
        XCTAssertEqual(CodexLoginStatus.fallback(authFileExists: false), .unknown)
    }

    func testCheckerFallsBackToTheExistenceOfAuthJsonWithoutReadingIt() throws {
        // `locate: { nil }` says "codex is not installed", whatever this Mac has in /opt/homebrew/bin,
        // so the fallback is always the one that answers.
        let codexHome = home + "/.codex-work"
        try fm.createDirectory(atPath: codexHome, withIntermediateDirectories: true)
        let checker = CodexLoginChecker(paths: Paths(home: home), locate: { nil })
        XCTAssertEqual(checker.check(codexHome: codexHome), .unknown)
        fm.createFile(atPath: codexHome + "/auth.json", contents: Data("not even json".utf8))
        XCTAssertEqual(checker.check(codexHome: codexHome), .loggedIn)
    }

    func testWhereCodexMayLive() {
        let list = CodexLoginStatus.candidatePaths(home: "/h", nodeVersions: ["v18.0.0", "v22.1.0", "v20.5.1"])
        XCTAssertEqual(list.first, "/opt/homebrew/bin/codex")
        XCTAssertTrue(list.contains("/h/.local/bin/codex"))
        let nvm = list.filter { $0.contains(".nvm") }
        XCTAssertEqual(nvm, ["/h/.nvm/versions/node/v22.1.0/bin/codex",
                             "/h/.nvm/versions/node/v20.5.1/bin/codex",
                             "/h/.nvm/versions/node/v18.0.0/bin/codex"])
    }

    func testNodeVersionsAreComparedAsNumbersNotAsText() {
        let list = CodexLoginStatus.candidatePaths(home: "/h", nodeVersions: ["v9.0.0", "v22.1.0", "v10.24.1", "v22.10.0"])
        let nvm = list.filter { $0.contains(".nvm") }
        XCTAssertEqual(nvm, ["/h/.nvm/versions/node/v22.10.0/bin/codex",
                             "/h/.nvm/versions/node/v22.1.0/bin/codex",
                             "/h/.nvm/versions/node/v10.24.1/bin/codex",
                             "/h/.nvm/versions/node/v9.0.0/bin/codex"])
        XCTAssertEqual(CodexLoginStatus.versionNumbers("v22.1.0"), [22, 1, 0])
        XCTAssertEqual(CodexLoginStatus.versionNumbers("system"), [0])
        XCTAssertEqual(CodexLoginStatus.newestFirst([]), [])
    }
}
