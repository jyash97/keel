// CodexResetReadingTests.swift
// Tests for what reset detection needs from the Codex session logs: the timestamp of the line that holds
// `rate_limits`, and its `plan_type` and `limit_id`. The fixture lines are typed from the real rollout
// format (codex-rs/rollout writes {"timestamp": "...Z", "type": "event_msg", "payload": {"type":
// "token_count", "info": ..., "rate_limits": {...}}}). Run against a throw-away home folder.
import XCTest
@testable import KeelCore

final class CodexResetReadingTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    // 2025-01-03T12:00:00Z
    private let lineEpoch: TimeInterval = 1_735_905_600

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-test-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try? paths.ensureSupportDirs()
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    // MARK: - Helpers

    private func write(_ lines: [String], name: String = "rollout.jsonl", modified: Date) {
        let path = home + "/.codex/sessions/2025/01/03/" + name
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data((lines.joined(separator: "\n") + "\n").utf8))
        try? fm.setAttributes([.modificationDate: modified], ofItemAtPath: path)
    }

    private func read() -> CodexUsageReading? {
        CodexLimitsReader(paths: paths).readDetailed(codexHome: home + "/.codex")
    }

    /// A token_count line as Codex writes it, with the given extra fields in `rate_limits`.
    private func tokenCount(timestamp: String?, limitFields: String, week: Int = 72, five: Int = 12) -> String {
        let stamp = timestamp.map { "\"timestamp\":\"\($0)\"," } ?? ""
        let windows = "\"primary\":{\"used_percent\":\(five).5,\"window_minutes\":300,\"resets_at\":1735920000},"
            + "\"secondary\":{\"used_percent\":\(week).0,\"window_minutes\":10080,\"resets_at\":1736200000}"
        return "{\(stamp)\"ordinal\":7,\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":null,"
            + "\"rate_limits\":{\(limitFields)\(windows),\"credits\":null,\"rate_limit_reached_type\":null}}}"
    }

    // MARK: - Tests

    func testTheLineTimestampIsWhenTheNumbersWereTrue() {
        let line = tokenCount(timestamp: "2025-01-03T12:00:00.000Z",
                              limitFields: "\"limit_id\":\"codex\",\"limit_name\":null,\"plan_type\":\"plus\",")
        write([line], modified: Date(timeIntervalSince1970: lineEpoch + 5))

        let found = read()

        XCTAssertEqual(found?.limits.asOf, Date(timeIntervalSince1970: lineEpoch))
        XCTAssertEqual(found?.limits.weekly?.usedPercent, 72)
        XCTAssertEqual(found?.limits.fiveHour?.usedPercent, 12.5)
        XCTAssertEqual(found?.planType, "plus")
        XCTAssertEqual(found?.limitId, "codex")
        XCTAssertEqual(found?.fiveMinutes, 300)
        XCTAssertEqual(found?.weekMinutes, 10080)
    }

    func testTheNewestLineOfTheFileWinsAndKeepsItsOwnTimestamp() {
        let older = tokenCount(timestamp: "2025-01-03T11:00:00.000Z", limitFields: "\"plan_type\":\"plus\",", week: 60)
        let newer = tokenCount(timestamp: "2025-01-03T12:00:00.000Z", limitFields: "\"plan_type\":\"plus\",", week: 72)
        write([older, newer], modified: Date(timeIntervalSince1970: lineEpoch + 5))

        let found = read()

        XCTAssertEqual(found?.limits.weekly?.usedPercent, 72)
        XCTAssertEqual(found?.limits.asOf, Date(timeIntervalSince1970: lineEpoch))
    }

    func testWithoutATimestampTheFileModificationTimeIsUsedAsBefore() {
        let line = tokenCount(timestamp: nil, limitFields: "")
        let modified = Date(timeIntervalSince1970: lineEpoch + 3_600)
        write([line], modified: modified)

        let found = read()

        XCTAssertNotNil(found)
        XCTAssertEqual(found?.limits.asOf.timeIntervalSince1970 ?? 0, modified.timeIntervalSince1970, accuracy: 1)
        XCTAssertNil(found?.planType)
        XCTAssertEqual(found?.limitId, "codex")
    }

    func testAnUnreadableOrFutureTimestampFallsBackToTheFileTime() {
        let modified = Date(timeIntervalSince1970: lineEpoch)
        // Not a date at all.
        write([tokenCount(timestamp: "yesterday-ish", limitFields: "")], modified: modified)
        XCTAssertEqual(read()?.limits.asOf.timeIntervalSince1970 ?? 0, modified.timeIntervalSince1970, accuracy: 1)
        // An hour after the file was last written: not believed.
        write([tokenCount(timestamp: "2025-01-03T13:00:00.000Z", limitFields: "")], modified: modified)
        XCTAssertEqual(read()?.limits.asOf.timeIntervalSince1970 ?? 0, modified.timeIntervalSince1970, accuracy: 1)
    }

    func testNullAndMissingIdentityFieldsFollowCodexDefaults() {
        // The shape of the fixture in codex-rs/rollout/src/tests.rs: both fields null. Codex itself reads a
        // missing limit_id as "codex" (core/src/state/session.rs), and so does the reader.
        let nulls = tokenCount(timestamp: "2025-01-03T12:00:00.000Z",
                               limitFields: "\"limit_id\":null,\"limit_name\":null,\"plan_type\":null,")
        write([nulls], modified: Date(timeIntervalSince1970: lineEpoch))
        XCTAssertNil(read()?.planType)
        XCTAssertEqual(read()?.limitId, "codex")
        // An empty string is not an identity either.
        let empty = tokenCount(timestamp: "2025-01-03T12:00:00.000Z", limitFields: "\"limit_id\":\"\",\"plan_type\":\" \",")
        write([empty], modified: Date(timeIntervalSince1970: lineEpoch))
        XCTAssertNil(read()?.planType)
        XCTAssertEqual(read()?.limitId, "codex")
    }

    func testRelativeResetsAreMeasuredFromTheLineTime() {
        let line = "{\"timestamp\":\"2025-01-03T12:00:00.000Z\",\"type\":\"event_msg\",\"payload\":{\"rate_limits\":"
            + "{\"primary\":{\"used_percent\":10,\"window_minutes\":300,\"resets_in_seconds\":600}}}}"
        write([line], modified: Date(timeIntervalSince1970: lineEpoch + 7_200))
        XCTAssertEqual(read()?.limits.fiveHour?.resetsAt, Date(timeIntervalSince1970: lineEpoch + 600))
    }

    func testReadStillReturnsTheSameLimits() {
        let line = tokenCount(timestamp: "2025-01-03T12:00:00.000Z", limitFields: "\"plan_type\":\"pro\",")
        write([line], modified: Date(timeIntervalSince1970: lineEpoch + 5))
        let detailed = read()
        let plain = CodexLimitsReader(paths: paths).read(codexHome: home + "/.codex")
        XCTAssertNotNil(plain)
        XCTAssertEqual(plain, detailed?.limits)
    }

    func testAuthFileIsOnlyStatedForTheLoginTag() {
        let line = tokenCount(timestamp: "2025-01-03T12:00:00.000Z",
                              limitFields: "\"limit_id\":\"codex\",\"plan_type\":\"plus\",")
        write([line], modified: Date(timeIntervalSince1970: lineEpoch + 5))
        let auth = home + "/.codex/auth.json"
        fm.createFile(atPath: auth, contents: Data("{}".utf8))
        // Written an hour before the numbers, and made unreadable: only a stat can see it.
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: lineEpoch - 3_600)], ofItemAtPath: auth)
        try? fm.setAttributes([.posixPermissions: 0], ofItemAtPath: auth)
        XCTAssertNotNil(read())
        XCTAssertEqual(read()?.loginTag, String(Int(lineEpoch - 3_600)))

        // A login after the numbers must not be pinned on them.
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: lineEpoch + 60)], ofItemAtPath: auth)
        XCTAssertNil(read()?.loginTag)

        // No file, no tag.
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: auth)
        try? fm.removeItem(atPath: auth)
        XCTAssertNotNil(read())
        XCTAssertNil(read()?.loginTag)
    }

    // MARK: - Sessions running at the same time

    func testAParallelRolloutWithAHigherPercentOfTheSameWindowWins() {
        let plus = "\"limit_id\":\"codex\",\"plan_type\":\"plus\","
        // The newest file: its session's last turn saw 12.5% of the 5-hour window and 72% of the week.
        write([tokenCount(timestamp: "2025-01-03T12:00:00.000Z", limitFields: plus, week: 72, five: 12)],
              name: "a.jsonl", modified: Date(timeIntervalSince1970: lineEpoch + 5))
        // A session that went quiet two minutes earlier had already seen 15.5% of the same window.
        write([tokenCount(timestamp: "2025-01-03T11:58:00.000Z", limitFields: plus, week: 70, five: 15)],
              name: "b.jsonl", modified: Date(timeIntervalSince1970: lineEpoch - 115))
        let found = read()
        XCTAssertEqual(found?.limits.fiveHour?.usedPercent, 15.5)
        XCTAssertEqual(found?.limits.weekly?.usedPercent, 72)
        XCTAssertEqual(found?.limits.asOf, Date(timeIntervalSince1970: lineEpoch), "the newest time")

        // A rollout written an hour before the newest one is no session running now.
        write([tokenCount(timestamp: "2025-01-03T11:00:00.000Z", limitFields: plus, week: 90, five: 40)],
              name: "c.jsonl", modified: Date(timeIntervalSince1970: lineEpoch - 3_595))
        XCTAssertEqual(read()?.limits.fiveHour?.usedPercent, 15.5)
    }

    func testOnlyTheSameBucketPlanAndLoginAreMerged() {
        let reset = Date(timeIntervalSince1970: 1_800_010_000)
        func reading(_ five: Double, resets: Date, at seconds: TimeInterval, limitId: String? = "codex",
                     plan: String? = "plus") -> CodexUsageReading {
            CodexUsageReading(limits: ProfileLimits(profileDir: "/c", fiveHour: LimitWindow(usedPercent: five, resetsAt: resets),
                                                    weekly: LimitWindow(usedPercent: 30, resetsAt: reset.addingTimeInterval(86_400)),
                                                    asOf: Date(timeIntervalSince1970: seconds)),
                              planType: plan, limitId: limitId, fiveMinutes: 300, weekMinutes: 10_080)
        }
        let newest = reading(61, resets: reset.addingTimeInterval(2), at: 1_800_000_100)
        let other = reading(64, resets: reset, at: 1_800_000_060)
        let merged = CodexLimitsReader.merged(newest, with: [other], loginAt: nil)
        XCTAssertEqual(merged.limits.fiveHour?.usedPercent, 64)
        XCTAssertEqual(merged.limits.fiveHour?.resetsAt, reset.addingTimeInterval(2))
        XCTAssertEqual(merged.limits.asOf, Date(timeIntervalSince1970: 1_800_000_100))
        XCTAssertEqual(merged.planType, "plus")
        // Another bucket, another plan, or numbers from before the current login never count.
        let bucket = reading(64, resets: reset, at: 1_800_000_060, limitId: "codex_other")
        XCTAssertEqual(CodexLimitsReader.merged(newest, with: [bucket], loginAt: nil).limits.fiveHour?.usedPercent, 61)
        let plan = reading(64, resets: reset, at: 1_800_000_060, plan: "pro")
        XCTAssertEqual(CodexLimitsReader.merged(newest, with: [plan], loginAt: nil).limits.fiveHour?.usedPercent, 61)
        let login = Date(timeIntervalSince1970: 1_800_000_080)
        XCTAssertEqual(CodexLimitsReader.merged(newest, with: [other], loginAt: login).limits.fiveHour?.usedPercent, 61)
    }
}
