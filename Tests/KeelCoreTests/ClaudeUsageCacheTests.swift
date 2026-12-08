// ClaudeUsageCacheTests.swift
// Tests for the usage numbers Claude Code saves in `.claude.json` (`cachedUsageUtilization`): the parser (shapes,
// the login check, the time), the cached reader, and the rule that the newer of the two sources wins.
import XCTest
@testable import KeelCore

final class ClaudeUsageCacheTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private let now = Date(timeIntervalSince1970: 1_765_190_000)   // 2025-12-08 10:33 UTC
    private let uuid = "11111111-2222-3333-4444-555555555555"

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-usagecache-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    /// A `.claude.json` with history (braces and the key's name inside strings), a login and saved numbers.
    private func file(fetchedMs: Double, five: String = #"{ "utilization": 42.0, "resets_at": "2025-12-08T12:00:00.000Z" }"#,
                      week: String = #"{ "utilization": 12, "resets_at": "2025-12-12T09:00:00Z" }"#,
                      savedFor: String? = nil, login: String? = nil) -> String {
        let savedAccount = savedFor.map { #""accountUuid": "\#($0)","# } ?? ""
        let oauth = (login ?? uuid).isEmpty ? "" : #""oauthAccount": { "accountUuid": "\#(login ?? uuid)", "emailAddress": "me@work.com" },"#
        return #"""
        {
          "numStartups": 3,
          "projects": { "/Users/y/app": { "history": [ { "display": "fake {\"cachedUsageUtilization\": {\"fetchedAtMs\": 1}} \\ end" } ] } },
          \#(oauth)
          "cachedUsageUtilization": {
            "fetchedAtMs": \#(fetchedMs),
            \#(savedAccount)
            "utilization": { "five_hour": \#(five), "seven_day": \#(week), "seven_day_opus": null },
            "limits": [ { "kind": "session", "percent": 99, "resets_at": "2025-12-08T12:00:00Z" } ]
          },
          "mcpServers": { "x": { "env": { "TOKEN": "secret-value" } } }
        }
        """#
    }

    private func parse(_ text: String) -> ClaudeUsageCacheReading? {
        ClaudeUsageCacheParser.parse(Data(text.utf8), now: now)
    }

    // MARK: - Parser

    func testReadsBothWindowsAndTheFetchTime() throws {
        let r = try XCTUnwrap(parse(file(fetchedMs: (now.timeIntervalSince1970 - 120) * 1000)))
        XCTAssertEqual(r.fiveHour?.usedPercent, 42)
        XCTAssertEqual(r.weekly?.usedPercent, 12)
        XCTAssertEqual(r.fiveHour?.resetsAt, ISO8601DateFormatter().date(from: "2025-12-08T12:00:00Z"))
        XCTAssertEqual(r.fetchedAt.timeIntervalSince1970, now.timeIntervalSince1970 - 120, accuracy: 0.01)
    }

    func testNoSavedNumbersGivesNothing() {
        XCTAssertNil(parse(#"{ "oauthAccount": { "accountUuid": "a" }, "projects": {} }"#))
        XCTAssertNil(parse("{}"))
        XCTAssertNil(parse("not json"))
    }

    func testANullFiveHourMeansNoFiveHourLimitNotTheListEntry() throws {
        let r = try XCTUnwrap(parse(file(fetchedMs: now.timeIntervalSince1970 * 1000, five: "null")))
        XCTAssertNil(r.fiveHour)   // Claude Ultra: no 5-hour limit; the "limits" list is not asked
        XCTAssertEqual(r.weekly?.usedPercent, 12)
    }

    func testTheListFormIsUsedWhenTheObjectIsMissing() throws {
        let cache: [String: Any] = [
            "fetchedAtMs": now.timeIntervalSince1970 * 1000,
            "limits": [["kind": "session", "percent": 30, "resets_at": "2025-12-08T12:00:00Z"],
                       ["kind": "weekly_scoped", "percent": 80],
                       ["kind": "weekly_all", "percent": 7]],
        ]
        let r = try XCTUnwrap(ClaudeUsageCacheParser.reading(cache: cache, oauthAccount: ["accountUuid": uuid], now: now))
        XCTAssertEqual(r.fiveHour?.usedPercent, 30)
        XCTAssertEqual(r.weekly?.usedPercent, 7)
    }

    func testNumbersOfAnotherLoginAreSkipped() {
        XCTAssertNil(parse(file(fetchedMs: now.timeIntervalSince1970 * 1000, savedFor: "someone-else")))
        XCTAssertNotNil(parse(file(fetchedMs: now.timeIntervalSince1970 * 1000, savedFor: uuid)))
    }

    func testAFolderWithNoLoginGetsNoNumbers() {
        XCTAssertNil(parse(file(fetchedMs: now.timeIntervalSince1970 * 1000, savedFor: uuid, login: "")))
        XCTAssertNil(parse(file(fetchedMs: now.timeIntervalSince1970 * 1000, login: "")))
    }

    func testNoTimeOrAFutureTimeGivesNothing() {
        let noTime: [String: Any] = ["utilization": ["five_hour": ["utilization": 5]]]
        XCTAssertNil(ClaudeUsageCacheParser.reading(cache: noTime, oauthAccount: ["accountUuid": uuid], now: now))
        XCTAssertNil(parse(file(fetchedMs: (now.timeIntervalSince1970 + 3600) * 1000)))
    }

    // MARK: - Reader

    func testTheReaderUsesHomeClaudeJSONForTheDefaultFolderAndTheFolderFileForOthers() throws {
        let fetched = (now.timeIntervalSince1970 - 60) * 1000
        try file(fetchedMs: fetched).write(toFile: home + "/.claude.json", atomically: true, encoding: .utf8)
        let work = home + "/.claude-work"
        try fm.createDirectory(atPath: work, withIntermediateDirectories: true)
        try file(fetchedMs: fetched, five: #"{ "utilization": 3 }"#).write(toFile: work + "/.claude.json",
                                                                          atomically: true, encoding: .utf8)
        let reader = ClaudeUsageCacheReader(paths: Paths(home: home))
        let main = try XCTUnwrap(reader.limits(forClaudeDir: home + "/.claude", isDefault: true, now: now))
        XCTAssertEqual(main.profileDir, home + "/.claude")
        XCTAssertEqual(main.fiveHour?.usedPercent, 42)
        let other = try XCTUnwrap(reader.limits(forClaudeDir: work, isDefault: false, now: now))
        XCTAssertEqual(other.fiveHour?.usedPercent, 3)
        XCTAssertEqual(other.asOf.timeIntervalSince1970, fetched / 1000, accuracy: 0.01)
    }

    func testAFileCutInHalfKeepsTheLastAnswer() throws {
        let path = home + "/.claude.json"
        try file(fetchedMs: now.timeIntervalSince1970 * 1000).write(toFile: path, atomically: true, encoding: .utf8)
        let reader = ClaudeUsageCacheReader(paths: Paths(home: home))
        XCTAssertNotNil(reader.limits(forClaudeDir: home + "/.claude", isDefault: true, now: now))
        try #"{ "numStartups": 3, "cachedUsageUt"#.write(toFile: path, atomically: true, encoding: .utf8)
        let later = now.addingTimeInterval(ClaudeUsageCacheReader.reparseFloor + 1)
        XCTAssertEqual(reader.limits(forClaudeDir: home + "/.claude", isDefault: true, now: later)?.fiveHour?.usedPercent, 42)
    }

    func testNoFileGivesNothing() {
        let reader = ClaudeUsageCacheReader(paths: Paths(home: home))
        XCTAssertNil(reader.limits(forClaudeDir: home + "/.claude", isDefault: true, now: now))
    }

    // MARK: - The newer source wins

    private func limits(_ dir: String, five: Double, resets: TimeInterval, asOf: TimeInterval,
                        spend: ClaudeSpendLimit? = nil) -> ProfileLimits {
        ProfileLimits(profileDir: dir,
                      fiveHour: LimitWindow(usedPercent: five, resetsAt: now.addingTimeInterval(resets)),
                      weekly: nil, asOf: now.addingTimeInterval(asOf), spendLimit: spend)
    }

    func testNewerSavedNumbersReplaceAnOldStatusLine() {
        // The status line is from yesterday's terminal session (an earlier window); the extension saved today's.
        let status = limits("/u/.claude", five: 80, resets: -20 * 3600, asOf: -24 * 3600)
        let saved = limits("/u/.claude/", five: 15, resets: 3 * 3600, asOf: -60)
        let merged = ClaudeLimitSources.merged(status: [status], saved: [saved])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].profileDir, "/u/.claude")       // named as the status line names it
        XCTAssertEqual(merged[0].fiveHour?.usedPercent, 15)
        XCTAssertEqual(merged[0].asOf, now.addingTimeInterval(-60))
    }

    func testANewerStatusLineWinsAndKeepsItsSpendLimit() {
        let spend = ClaudeSpendLimit(usedPercent: 10, resetsAt: nil, usedUSD: nil, limitUSD: nil, period: nil)
        let status = limits("/u/.claude", five: 50, resets: 3600, asOf: -10, spend: spend)
        let saved = limits("/u/.claude", five: 40, resets: 3600, asOf: -600)
        let merged = ClaudeLimitSources.merged(status: [status], saved: [saved])
        XCTAssertEqual(merged[0].fiveHour?.usedPercent, 50)
        XCTAssertEqual(merged[0].asOf, now.addingTimeInterval(-10))
        XCTAssertEqual(merged[0].spendLimit, spend)
    }

    func testWithinOneWindowTheHigherPercentStays() {
        // Saved a moment later but from an older reply: usage does not go down inside a window.
        let status = limits("/u/.claude", five: 50, resets: 3600, asOf: -120)
        let saved = limits("/u/.claude", five: 45, resets: 3600, asOf: -30)
        XCTAssertEqual(ClaudeLimitSources.merged(status: [status], saved: [saved])[0].fiveHour?.usedPercent, 50)
    }

    func testAFolderWithOnlySavedNumbersIsShown() {
        let saved = limits("/u/.claude-work", five: 22, resets: 3600, asOf: -30)
        let merged = ClaudeLimitSources.merged(status: [limits("/u/.claude", five: 1, resets: 3600, asOf: -5)],
                                               saved: [saved])
        XCTAssertEqual(merged.map { $0.profileDir }, ["/u/.claude", "/u/.claude-work"])
        XCTAssertEqual(merged[1].fiveHour?.usedPercent, 22)
    }
}
