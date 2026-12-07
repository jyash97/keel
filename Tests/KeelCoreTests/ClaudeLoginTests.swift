// ClaudeLoginTests.swift
// Tests for what Keel asks Claude Code itself: the parser of `claude auth status --json` (three fields, both
// spellings, "can't tell" without noise, the email never printed), the row's state, when an account is due (30
// minutes, held back while a session runs, timed only from 2.1.317), which .claude.json must exist first, the version
// rules (2.1.88, 2.1.290, 2.1.317), and where `claude` is looked for.
import XCTest
@testable import KeelCore

final class ClaudeLoginTests: XCTestCase {
    private let home = "/Users/y"

    // MARK: - claude auth status --json

    func testThreeFieldsAreReadAndTheEmailIsNeverPrinted() {
        let output = #"{"loggedIn": true, "authMethod": "claude.ai", "email": "me@work.com", "orgName": "Acme"}"#
        let status = ClaudeAuthStatusParser.parse(output)
        XCTAssertEqual(status, ClaudeAuthStatus(loggedIn: true, authMethod: "claude.ai", email: "me@work.com"))
        // Memory only: a log line or a test failure never shows it.
        XCTAssertFalse(String(describing: status).contains("me@work.com"))
        XCTAssertFalse(String(reflecting: status).contains("me@work.com"))
        XCTAssertFalse("\(String(describing: status))".contains("Acme"))
        XCTAssertEqual(ClaudeAuthStatusParser.state(status), .signedIn)
        // Signed out: no email is kept, whatever the answer says.
        XCTAssertNil(ClaudeAuthStatusParser.parse(#"{"loggedIn": false, "authMethod": "none", "email": "me@work.com"}"#)?.email)
        // Something that is not an email is not kept either.
        XCTAssertNil(ClaudeAuthStatusParser.parse(#"{"loggedIn": true, "email": "nobody"}"#)?.email)
    }

    func testTheSnakeCaseSpellingIsAcceptedToo() {
        let status = ClaudeAuthStatusParser.parse(#"{"logged_in": false, "auth_method": "none"}"#)
        XCTAssertEqual(status, ClaudeAuthStatus(loggedIn: false, authMethod: "none"))
        XCTAssertEqual(ClaudeAuthStatusParser.state(status), .notSignedIn)
    }

    func testTheMethodAloneSaysEnough() {
        // Seen in the wild: only authMethod (and loginExpiresAt), "none" when logged out.
        XCTAssertEqual(ClaudeAuthStatusParser.parse(#"{"authMethod": "api_key", "loginExpiresAt": null}"#),
                       ClaudeAuthStatus(loggedIn: true, authMethod: "api_key"))
        XCTAssertEqual(ClaudeAuthStatusParser.parse(#"{"authMethod": "none"}"#)?.loggedIn, false)
        XCTAssertEqual(ClaudeAuthStatusParser.state(ClaudeAuthStatusParser.parse(#"{"authMethod": "api_key"}"#)), .apiKey)
        XCTAssertEqual(ClaudeAuthStatusParser.state(ClaudeAuthStatusParser.parse(#"{"authMethod": "oauth_token"}"#)), .token)
        XCTAssertEqual(ClaudeAuthStatusParser.state(ClaudeAuthStatusParser.parse(#"{"loggedIn": true, "authMethod": "Claude.AI"}"#)),
                       .signedIn)
    }

    func testTheFullPrettyPrintedAnswerOfARecentClaudeCode() {
        // The shape `claude auth status --json` prints: several lines, more fields than Keel keeps.
        let signedIn = """
        {
          "loggedIn": true,
          "authMethod": "claude.ai",
          "apiProvider": "firstParty",
          "email": "me@example.com",
          "orgId": "00000000-0000-0000-0000-000000000000",
          "orgName": "Example",
          "subscriptionType": "max",
          "loginExpiresAt": null
        }

        """
        XCTAssertEqual(ClaudeAuthStatusParser.parse(signedIn),
                       ClaudeAuthStatus(loggedIn: true, authMethod: "claude.ai", email: "me@example.com"))
        // A new account's folder before /login (exit code 1, the JSON is still printed).
        let signedOut = "{\n  \"loggedIn\": false,\n  \"authMethod\": \"none\",\n  \"apiProvider\": \"firstParty\"\n}\n"
        XCTAssertEqual(ClaudeAuthStatusParser.state(ClaudeAuthStatusParser.parse(signedOut)), .notSignedIn)
        // An older Claude Code that does not know --json prints an error: can't tell, quietly.
        XCTAssertNil(ClaudeAuthStatusParser.parse("error: unknown option '--json'\n"))
    }

    func testALinePrintedBeforeTheJsonIsSkipped() {
        XCTAssertEqual(ClaudeAuthStatusParser.parse("Warning: something\n{\"loggedIn\": true}\n"),
                       ClaudeAuthStatus(loggedIn: true, authMethod: nil))
    }

    func testAnythingElseIsCantTell() {
        XCTAssertNil(ClaudeAuthStatusParser.parse("not json"))
        XCTAssertNil(ClaudeAuthStatusParser.parse(""))
        XCTAssertNil(ClaudeAuthStatusParser.parse(#"{"foo": "bar"}"#))
        // A number or a string is not a JSON true or false.
        XCTAssertNil(ClaudeAuthStatusParser.parse(#"{"loggedIn": 1}"#))
        XCTAssertEqual(ClaudeAuthStatusParser.parse(#"{"loggedIn": "yes", "authMethod": "claude.ai"}"#)?.loggedIn, true)
        XCTAssertEqual(ClaudeAuthStatusParser.state(nil), .unknown)
        XCTAssertEqual(ClaudeAuthStatusParser.state(ClaudeAuthStatus(loggedIn: nil, authMethod: "claude.ai")), .unknown)
    }

    // MARK: - When and where to ask

    func testAnAccountIsAskedAtMostEveryThirtyMinutes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(ClaudeLoginRules.isDue(lastAsked: nil, now: now, force: false))
        XCTAssertFalse(ClaudeLoginRules.isDue(lastAsked: now.addingTimeInterval(-600), now: now, force: false))
        XCTAssertFalse(ClaudeLoginRules.isDue(lastAsked: now.addingTimeInterval(-29 * 60), now: now, force: false))
        XCTAssertTrue(ClaudeLoginRules.isDue(lastAsked: now.addingTimeInterval(-30 * 60), now: now, force: false))
        XCTAssertTrue(ClaudeLoginRules.isDue(lastAsked: now, now: now, force: true))   // the row was opened
    }

    func testAnAccountWithASessionRunningIsHeldBackForAFewMinutes() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let held = ClaudeLoginRules.heldBack(now: now)
        XCTAssertFalse(ClaudeLoginRules.isDue(lastAsked: held, now: now, force: false))
        XCTAssertFalse(ClaudeLoginRules.isDue(lastAsked: held, now: now.addingTimeInterval(60), force: false))
        XCTAssertTrue(ClaudeLoginRules.isDue(lastAsked: held, now: now.addingTimeInterval(ClaudeLoginRules.busyRetry), force: false))
    }

    func testWhichAccountsHaveASessionRunning() {
        let work = Account(id: "work", label: "Work", colorIndex: 0, claudeDir: "/Users/y/.claude-work",
                           codexHome: nil, isDefault: false)
        let main = Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/Users/y/.claude",
                           codexHome: nil, isDefault: true)
        let accounts = [main, work]
        // A session without CLAUDE_CONFIG_DIR runs in the default folder; two spellings of one folder match.
        XCTAssertEqual(ClaudeLoginRules.busyAccountIds(claudeSessionDirs: [nil], accounts: accounts,
                                                       defaultClaudeDir: "/Users/y/.claude"), ["default"])
        XCTAssertEqual(ClaudeLoginRules.busyAccountIds(claudeSessionDirs: ["/Users/y//.claude-work/", ""], accounts: accounts,
                                                       defaultClaudeDir: "/Users/y/.claude"), ["default", "work"])
        XCTAssertEqual(ClaudeLoginRules.busyAccountIds(claudeSessionDirs: ["/elsewhere"], accounts: accounts,
                                                       defaultClaudeDir: "/Users/y/.claude"), [])
    }

    func testTimedChecksOnlyFromTheVersionThatSavesASlowRefresh() {
        // 2.1.317 fixed `claude auth status` exiting before a slow token refresh was saved (changelog).
        XCTAssertFalse(ClaudeLoginRules.timedChecksAllowed(versionOutput: "2.1.316 (Claude Code)"))
        XCTAssertTrue(ClaudeLoginRules.timedChecksAllowed(versionOutput: "2.1.317 (Claude Code)"))
        XCTAssertTrue(ClaudeLoginRules.timedChecksAllowed(versionOutput: "2.2.0 (Claude Code)"))
        // Unknown: not on a timer (only when a row is opened).
        XCTAssertFalse(ClaudeLoginRules.timedChecksAllowed(versionOutput: nil))
        XCTAssertFalse(ClaudeLoginRules.timedChecksAllowed(versionOutput: "Claude Code"))
        // Keel waits long for an answer and never stops a check early.
        XCTAssertGreaterThanOrEqual(ClaudeLoginRules.statusTimeout, 30)
        XCTAssertGreaterThan(ClaudeLoginRules.abandonedCheckLimit, ClaudeLoginRules.statusTimeout)
    }

    func testSignInUsesAuthLoginFromTheVersionWhoseSetupSkipsThePrompt() {
        // Docs: before v2.1.290 first-run setup showed the login prompt whether or not you were signed in.
        XCTAssertFalse(ClaudeLoginRules.prefersAuthLogin(versionOutput: "2.1.289 (Claude Code)"))
        XCTAssertTrue(ClaudeLoginRules.prefersAuthLogin(versionOutput: "2.1.290 (Claude Code)"))
        // Unknown: `claude auth login` still signs in to the right folder.
        XCTAssertTrue(ClaudeLoginRules.prefersAuthLogin(versionOutput: nil))
    }

    func testAHelperIsAnApiKeyAndACloudProviderIsNamed() {
        let helper = ClaudeAuthStatusParser.parse(#"{"loggedIn": true, "authMethod": "api_key_helper"}"#)
        XCTAssertEqual(ClaudeAuthStatusParser.state(helper), .apiKey)
        XCTAssertTrue(ClaudeAuthStatusParser.usesApiKeyHelper(helper))
        let cloud = ClaudeAuthStatusParser.parse(#"{"loggedIn": true, "authMethod": "third_party"}"#)
        XCTAssertTrue(ClaudeAuthStatusParser.usesCloudProvider(cloud))
        XCTAssertFalse(ClaudeAuthStatusParser.usesCloudProvider(ClaudeAuthStatusParser.parse(#"{"authMethod": "claude.ai"}"#)))
        XCTAssertFalse(ClaudeAuthStatusParser.usesApiKeyHelper(nil))
    }

    func testTheLoginFileFollowsTheEnvironment() {
        let unset = AccountEnvironment(claudeConfigDir: nil, codexHome: nil, label: "Default")
        XCTAssertEqual(ClaudeLoginRules.loginFile(environment: unset, home: home), "/Users/y/.claude.json")
        let work = AccountEnvironment(claudeConfigDir: "/Users/y/.claude-work/", codexHome: nil, label: "Work")
        XCTAssertEqual(ClaudeLoginRules.loginFile(environment: work, home: home), "/Users/y/.claude-work/.claude.json")
        let kept = AccountEnvironment(claudeConfigDir: "~/.claude", codexHome: nil, label: "Default")
        XCTAssertEqual(ClaudeLoginRules.loginFile(environment: kept, home: home), "/Users/y/.claude/.claude.json")
    }

    func testNothingRunsWithoutClaudeOrWithoutAClaudeJson() throws {
        let temp = NSTemporaryDirectory() + "keel-login-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: temp) }
        let checker = ClaudeLoginChecker(paths: Paths(home: temp), locate: { nil })
        let unset = AccountEnvironment(claudeConfigDir: nil, codexHome: nil, label: "Default")
        XCTAssertFalse(checker.mayAsk(environment: unset))   // an empty home: claude would create ~/.claude.json
        try "{}".write(toFile: temp + "/.claude.json", atomically: true, encoding: .utf8)
        XCTAssertTrue(checker.mayAsk(environment: unset))
        XCTAssertNil(checker.status(environment: unset))     // `claude` is not installed
        XCTAssertNil(checker.versionOutput())
        let empty = AccountEnvironment(claudeConfigDir: temp + "/.claude-new", codexHome: nil, label: "New")
        XCTAssertFalse(checker.mayAsk(environment: empty))
    }

    // MARK: - claude --version

    func testTheVersionIsRead() {
        XCTAssertEqual(ClaudeLoginRules.parseVersion("2.1.88 (Claude Code)"), [2, 1, 88])
        XCTAssertEqual(ClaudeLoginRules.parseVersion("claude v2.0.5"), [2, 0, 5])
        XCTAssertEqual(ClaudeLoginRules.parseVersion("2.1.100-beta.1"), [2, 1, 100, 1])
        XCTAssertNil(ClaudeLoginRules.parseVersion("Claude Code"))
        XCTAssertNil(ClaudeLoginRules.parseVersion("abc.def"))
    }

    func testVersionsAreComparedAsNumbers() {
        XCTAssertTrue(ClaudeLoginRules.isAtLeast([2, 1, 88], [2, 1, 88]))
        XCTAssertFalse(ClaudeLoginRules.isAtLeast([2, 1, 87], [2, 1, 88]))
        XCTAssertTrue(ClaudeLoginRules.isAtLeast([2, 1, 100], [2, 1, 88]))   // not text order
        XCTAssertTrue(ClaudeLoginRules.isAtLeast([2, 2, 0], [2, 1, 88]))
        XCTAssertTrue(ClaudeLoginRules.isAtLeast([3], [2, 1, 88]))
        XCTAssertFalse(ClaudeLoginRules.isAtLeast([2, 1], [2, 1, 88]))
    }

    func testTheUpdateLineShowsOnlyForAKnownOldVersion() {
        XCTAssertTrue(ClaudeLoginRules.needsUpdate(versionOutput: "2.1.87 (Claude Code)"))
        XCTAssertFalse(ClaudeLoginRules.needsUpdate(versionOutput: "2.1.88 (Claude Code)"))
        XCTAssertFalse(ClaudeLoginRules.needsUpdate(versionOutput: nil))
        XCTAssertFalse(ClaudeLoginRules.needsUpdate(versionOutput: "something else"))
    }

    // MARK: - Where claude is looked for

    func testClaudeIsLookedForInTheUsualPlaces() {
        let list = CLILocator.candidatePaths(program: "claude", home: "/h", nodeVersions: ["v9.0.0", "v22.1.0"])
        XCTAssertEqual(list.first, "/opt/homebrew/bin/claude")
        XCTAssertTrue(list.contains("/h/.local/bin/claude"))
        XCTAssertTrue(list.contains("/h/.claude/local/claude"))
        let nvm = list.filter { $0.contains("/.nvm/") }
        XCTAssertEqual(nvm, ["/h/.nvm/versions/node/v22.1.0/bin/claude", "/h/.nvm/versions/node/v9.0.0/bin/claude"])
        XCTAssertFalse(CLILocator.candidatePaths(program: "codex", home: "/h", nodeVersions: []).contains { $0.contains("/.claude/") })
        XCTAssertNil(CLILocator.locate(program: "keel-no-such-program", home: "/nonexistent", pathVariable: "/usr/bin:/bin"))
    }
}
