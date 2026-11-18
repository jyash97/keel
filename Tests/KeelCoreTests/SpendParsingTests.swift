// SpendParsingTests.swift
// Usage credits and token burn, the reading side:
//   - keel-hook.sh run with /bin/sh for StopFailure: one classified word, never the error text;
//   - HookEventParser's "fail", the resolver (a StopFailure ends the turn), SpendInputs.stopSignal;
//   - the StopFailure entry in Claude Code's settings (Connect and the launch refresh);
//   - ClaudeStatusParser: rate_limits.spend_limit and cost.total_duration_ms;
//   - Codex: credits, rate_limit_reached_type and used_percent over 100 from the research sample line; credits
//     carried forward from an older line; the token weight; the counter reset after a context-window overflow.
// Nothing here touches your real files.
import XCTest
@testable import KeelCore

// MARK: - keel-hook.sh StopFailure, run for real

final class HookScriptStopFailureTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var script: String { home + "/keel-hook.sh" }
    private var eventFile: String { paths.eventsDir + "/S1.json" }

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-hook-stopfailure-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try KeelScripts.hook.write(toFile: script, atomically: true, encoding: .utf8)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    @discardableResult
    private func run(_ event: String, _ payload: String) throws -> (output: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, event]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (text, process.terminationStatus)
    }

    private func stopFailure(error: String?, message: String, details: String? = nil) -> String {
        var fields = [#""session_id":"S1""#, #""cwd":"/w/api""#, #""hook_event_name":"StopFailure""#]
        if let error = error { fields.append(#""error":"\#(error)""#) }
        if let details = details { fields.append(#""error_details":"\#(details)""#) }
        fields.append(#""last_assistant_message":"\#(message)""#)
        return "{" + fields.joined(separator: ",") + "}"
    }

    private func written() throws -> (event: SessionEvent, raw: String) {
        let data = try XCTUnwrap(fm.contents(atPath: eventFile))
        let event = try XCTUnwrap(HookEventParser.parse(data: data))
        return (event, String(decoding: data, as: UTF8.self))
    }

    func testEachErrorIsOneWordAndNeverTheMessage() throws {
        let cases: [(String?, String, String?, StopFailureKind)] = [
            ("rate_limit", #"You've hit your session limit · resets 3pm"#, nil, .limitSession),
            ("rate_limit", "You've hit your 5-hour limit", nil, .limitSession),
            ("rate_limit", #"You've hit your Weekly Limit · resets Sat 9am"#, nil, .limitWeekly),
            ("billing_error", #"You've hit your monthly spend limit. \"Raise it\" in settings"#, nil, .limitSpend),
            ("rate_limit", "Over budget for this period", nil, .limitSpend),
            ("rate_limit", "API Error: Rate limited", "429 Too many requests", .limit),
            ("billing_error", "Credit balance is too low", nil, .billing),
            ("server_error", #"API Error: 500 \"internal\" \\ café"#, nil, .other),
            (nil, "Something went wrong", nil, .other)
        ]
        for (error, message, details, kind) in cases {
            let r = try run("StopFailure", stopFailure(error: error, message: message, details: details))
            XCTAssertEqual(r.status, 0, message)
            XCTAssertEqual(r.output, "", "the hook prints nothing: \(message)")
            let w = try written()
            XCTAssertEqual(w.event.name, "StopFailure")
            XCTAssertEqual(w.event.stopFailure, kind, message)
            XCTAssertTrue(w.raw.contains(#""fail":"\#(kind.rawValue)""#), message)
            XCTAssertFalse(w.raw.lowercased().contains("hit your"), "the error text is never written")
            XCTAssertFalse(w.raw.contains("Rate limited"))
            XCTAssertFalse(w.raw.contains("Credit balance"))
            XCTAssertTrue(HookEventParser.holdsOnlyCurrentFields(Data(w.raw.utf8)), "the launch tidy-up keeps it")
        }
    }

    func testOtherEventsCarryAnEmptyFailAndKeepTheirFixedStart() throws {
        try run("Stop", #"{"session_id":"S1","cwd":"/w","error":"rate_limit","last_assistant_message":"session limit"}"#)
        let w = try written()
        XCTAssertNil(w.event.stopFailure)
        XCTAssertTrue(w.raw.hasPrefix(#"{"t":"#))
        XCTAssertTrue(w.raw.contains(#","q":0,"fail":"","cfg":"#), "the question read still finds its fixed start")
    }

    func testAStopFailureEndsTheTurnAndIsAStopSign() throws {
        try run("StopFailure", stopFailure(error: "rate_limit", message: "You've hit your weekly limit"))
        let e = try written().event
        let r = SessionStateResolver.resolveDetailed(event: e, processStart: e.time.addingTimeInterval(-60),
                                                     cpuPercent: 0, now: e.time.addingTimeInterval(1))
        XCTAssertEqual(r.status, .idle)
        XCTAssertEqual(r.since, e.time)
        XCTAssertEqual(SpendInputs.stopSignal(for: e), SpendStopSignal(kind: .limit(.weekly), at: e.time))
    }
}

// MARK: - Parsers and the settings entry

final class StopFailureParsingTests: XCTestCase {
    func testParserReadsTheWordOnlyForAStopFailure() {
        let stop = #"{"t":1795010400,"event":"StopFailure","tool":"","q":0,"fail":"limit-weekly","cfg":"/c","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/w","message":"","notification_type":""}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(stop.utf8))?.stopFailure, .limitWeekly)
        let unknown = #"{"t":1,"event":"StopFailure","fail":"brand-new","payload":{"session_id":"a"}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(unknown.utf8))?.stopFailure, .other)
        let none = #"{"t":1,"event":"StopFailure","payload":{"session_id":"a"}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(none.utf8))?.stopFailure, .other, "an older script")
        let other = #"{"t":1,"event":"Stop","fail":"limit-session","payload":{"session_id":"a"}}"#
        XCTAssertNil(HookEventParser.parse(data: Data(other.utf8))?.stopFailure)
    }

    func testStopSignsFromEachKind() {
        let at = Date(timeIntervalSince1970: 1_795_010_400)
        func stop(_ kind: StopFailureKind) -> SpendStopSignal? {
            SpendInputs.stopSignal(for: SessionEvent(name: "StopFailure", sessionId: "s", cwd: nil, message: nil,
                                                     time: at, stopFailure: kind))
        }
        XCTAssertEqual(stop(.limitSession)?.kind, .limit(.fiveHour))
        XCTAssertEqual(stop(.limitWeekly)?.kind, .limit(.weekly))
        XCTAssertEqual(stop(.limitSpend)?.kind, .spendLimit)
        XCTAssertEqual(stop(.limit)?.kind, .limit(nil))
        XCTAssertEqual(stop(.billing)?.kind, .billing)
        XCTAssertNil(stop(.other))
        XCTAssertTrue(StopFailureKind.limitSpend.isLimit)
        XCTAssertFalse(StopFailureKind.billing.isLimit)
        for kind in ["quota_auto_resume_fired", "quota_auto_resume_stale", "quota_auto_resume_disabled"] {
            let n = SessionEvent(name: "Notification", sessionId: "s", cwd: nil, message: "m", time: at, notificationType: kind)
            XCTAssertEqual(SpendInputs.stopSignal(for: n), SpendStopSignal(kind: .limit(nil), at: at), kind)
        }
        let prompt = SessionEvent(name: "Notification", sessionId: "s", cwd: nil, message: "m", time: at,
                                  notificationType: "permission_prompt")
        XCTAssertNil(SpendInputs.stopSignal(for: prompt))
        XCTAssertNil(SpendInputs.stopSignal(for: SessionEvent(name: "Stop", sessionId: "s", cwd: nil, message: nil, time: at)))
    }

    func testStopsAndSessionsAreTakenFromTheAccountsFoldersOnly() {
        let at = Date(timeIntervalSince1970: 1_795_010_400)
        let events = [
            SessionEvent(name: "StopFailure", sessionId: "a", cwd: nil, message: nil, time: at, configDir: "/u/.claude-work/",
                         stopFailure: .limitSession),
            SessionEvent(name: "StopFailure", sessionId: "b", cwd: nil, message: nil, time: at, configDir: nil,
                         stopFailure: .limitWeekly),
            SessionEvent(name: "StopFailure", sessionId: "c", cwd: nil, message: nil, time: at, configDir: "/u/.claude-other",
                         stopFailure: .limitSpend)
        ]
        let stops = SpendInputs.claudeStops(events: events, folders: ["/u/.claude-work", "/u/.claude"], defaultFolder: "/u/.claude")
        XCTAssertEqual(stops.map { $0.kind }, [.limit(.fiveHour), .limit(.weekly)])

        let statuses = [
            StatusSnapshot(sessionId: "s1", cwd: nil, model: nil, contextPercent: nil, fiveHour: nil, weekly: nil,
                           capturedAt: at, configDir: "/u/.claude", costUSD: 1.0),
            StatusSnapshot(sessionId: "s1", cwd: nil, model: nil, contextPercent: nil, fiveHour: nil, weekly: nil,
                           capturedAt: at.addingTimeInterval(60), configDir: "/u/.claude", costUSD: 1.5),
            StatusSnapshot(sessionId: "s2", cwd: nil, model: nil, contextPercent: nil, fiveHour: nil, weekly: nil,
                           capturedAt: at, configDir: "/u/.claude", costUSD: nil),
            StatusSnapshot(sessionId: "s3", cwd: nil, model: nil, contextPercent: nil, fiveHour: nil, weekly: nil,
                           capturedAt: at, configDir: "/u/.claude-other", costUSD: 9)
        ]
        let sessions = SpendInputs.claudeSessions(statuses: statuses, folders: ["/u/.claude"], defaultFolder: "/u/.claude",
                                                  startedAt: ["s1": at.addingTimeInterval(-600)])
        XCTAssertEqual(sessions, [SpendSessionReading(id: "s1", amount: 1.5, at: at.addingTimeInterval(60),
                                                      startedAt: at.addingTimeInterval(-600))])
    }

    func testConnectAddsStopFailureAndTheLaunchRefreshAddsItToAnOlderConnect() {
        let bin = "/Users/me/Library/Application Support/Keel/bin"
        XCTAssertTrue(ClaudeSettingsEditor.hookEvents.contains("StopFailure"))
        let out = ClaudeSettingsEditor.connect(settings: [:], binDir: bin)
        let groups = (out["hooks"] as? [String: Any])?["StopFailure"] as? [[String: Any]]
        XCTAssertEqual(groups?.count, 1)
        XCTAssertNil(groups?.first?["matcher"])
        let entry = (groups?.first?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(entry?["command"] as? String, "\"\(bin)/keel-hook.sh\" StopFailure")

        // A profile Connected before StopFailure existed gets just that entry at launch.
        var hooks = out["hooks"] as? [String: Any] ?? [:]
        hooks.removeValue(forKey: "StopFailure")
        var older = out
        older["hooks"] = hooks
        let refreshed = ClaudeSettingsEditor.addingMissingHooks(settings: older, binDir: bin)
        XCTAssertTrue(NSDictionary(dictionary: refreshed).isEqual(to: out))
        // Disconnect takes it out again.
        let gone = ClaudeSettingsEditor.disconnect(settings: out, originalStatusLine: nil)
        XCTAssertNil(gone["hooks"])
    }
}

// MARK: - Claude status line

final class ClaudeSpendLimitParsingTests: XCTestCase {
    private let json = #"""
    {"t":1795010400,"cfg":"/Users/me/.claude","pid":10,"gpid":9,"payload":{"session_id":"s1",
     "cost":{"total_cost_usd":4.2,"total_duration_ms":123456},
     "rate_limits":{"five_hour":{"used_percentage":100,"resets_at":1795016700},
                    "seven_day":{"used_percentage":64,"resets_at":"2026-11-21T09:00:00Z"},
                    "spend_limit":{"used_percentage":104.5,"resets_at":1796083200,"used_usd":52.25,"limit_usd":50,"period":"month"}}}}
    """#

    func testSpendLimitAndDurationAreRead() throws {
        let s = try XCTUnwrap(ClaudeStatusParser.parse(data: Data(json.utf8)))
        XCTAssertEqual(s.costUSD, 4.2)
        XCTAssertEqual(s.durationMs, 123_456)
        XCTAssertEqual(s.fiveHour?.usedPercent, 100)
        let limit = try XCTUnwrap(s.spendLimit)
        XCTAssertEqual(limit.usedPercent, 104.5, "over 100 is kept")
        XCTAssertEqual(limit.usedUSD, 52.25)
        XCTAssertEqual(limit.limitUSD, 50)
        XCTAssertEqual(limit.period, "month")
        XCTAssertEqual(limit.resetsAt, Date(timeIntervalSince1970: 1_796_083_200))
        let profiles = ClaudeStatusParser.limits(from: [s])
        XCTAssertEqual(profiles.first?.spendLimit, limit)
    }

    func testNoGatewayMeansNoSpendLimitAndASpendOnlyProfileIsStillFound() throws {
        let plain = #"{"t":1,"cfg":"/c","payload":{"session_id":"s","rate_limits":{"five_hour":{"used_percentage":5}},"cost":{"total_cost_usd":-1,"total_duration_ms":"x"}}}"#
        let s = try XCTUnwrap(ClaudeStatusParser.parse(data: Data(plain.utf8)))
        XCTAssertNil(s.spendLimit)
        XCTAssertNil(s.costUSD, "a negative cost is not a cost")
        XCTAssertNil(s.durationMs)
        XCTAssertNil(ClaudeStatusParser.spendLimit(["period": "month"]), "no number at all")

        let only = #"{"t":5,"cfg":"/g","payload":{"session_id":"g","rate_limits":{"spend_limit":{"used_usd":"12.5","limit_usd":50}}}}"#
        let g = try XCTUnwrap(ClaudeStatusParser.parse(data: Data(only.utf8)))
        XCTAssertTrue(ClaudeStatusParser.limits(from: [g]).isEmpty, "no window: no usage bar")
        let spend = ClaudeStatusParser.spendLimits(from: [g, s])
        XCTAssertEqual(spend.count, 1)
        XCTAssertEqual(spend["/g"]?.limit.effectivePercent, 25)
        XCTAssertEqual(spend["/g"]?.asOf, Date(timeIntervalSince1970: 5))
    }
}

// MARK: - Codex rate limits: credits, reached type, over 100

final class CodexCreditsReadingTests: XCTestCase {
    /// The sample line from the research notes (the real rollout format).
    static let sample = #"{"timestamp":"2026-11-18T10:12:03.412Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":812345,"cached_input_tokens":701234,"cache_write_input_tokens":0,"output_tokens":20345,"reasoning_output_tokens":9876,"total_tokens":832690},"last_token_usage":{"input_tokens":61000,"cached_input_tokens":58000,"cache_write_input_tokens":0,"output_tokens":900,"reasoning_output_tokens":400,"total_tokens":61900},"model_context_window":272000},"rate_limits":{"limit_id":"codex","limit_name":null,"primary":{"used_percent":100.0,"window_minutes":300,"resets_at":1763475000},"secondary":{"used_percent":64.0,"window_minutes":10080,"resets_at":1763900000},"credits":{"has_credits":true,"unlimited":false,"balance":"412"},"individual_limit":null,"spend_control_reached":null,"plan_type":"plus","rate_limit_reached_type":null}}}"#

    private let fileTime = Date(timeIntervalSince1970: 1_795_000_000)   // 2026-11-18 11:06 UTC, after the line

    func testTheSampleLine() throws {
        let r = try XCTUnwrap(CodexLimitsReader.reading(fromLine: Self.sample, fileTime: fileTime, home: "/u/.codex"))
        XCTAssertEqual(r.limits.fiveHour?.usedPercent, 100)
        XCTAssertEqual(r.limits.fiveHour?.resetsAt, Date(timeIntervalSince1970: 1_763_475_000))
        XCTAssertEqual(r.limits.weekly?.usedPercent, 64)
        XCTAssertEqual(r.limits.asOf.timeIntervalSince1970, 1_794_996_723.412, accuracy: 0.001)
        XCTAssertEqual(r.planType, "plus")
        XCTAssertEqual(r.limitId, "codex")
        XCTAssertEqual(r.credits, CodexCredits(hasCredits: true, unlimited: false, balance: 412))
        XCTAssertEqual(r.creditsAsOf, r.limits.asOf)
        XCTAssertNil(r.limitReachedType)
        XCTAssertTrue(r.credits?.canContinue ?? false)

        // The token usage of the same line: blended and the burn weight.
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(Self.sample.utf8)) as? [String: Any])
        let usage = try XCTUnwrap(CodexTokenUsage.parse(payload: try XCTUnwrap(json["payload"] as? [String: Any])))
        XCTAssertEqual(usage.blended, 131_456)                       // (812345 - 701234) + 20345
        XCTAssertEqual(usage.weight ?? 0, 111_111 + 0.05 * 701_234 + 5 * 20_345, accuracy: 0.001)
    }

    func testOverOneHundredAndAReachedTypeAreKept() throws {
        let line = Self.sample
            .replacingOccurrences(of: #""used_percent":100.0"#, with: #""used_percent":112.5"#)
            .replacingOccurrences(of: #""rate_limit_reached_type":null"#,
                                  with: #""rate_limit_reached_type":"workspace_member_credits_depleted""#)
            .replacingOccurrences(of: #""balance":"412""#, with: #""balance":null"#)
        let r = try XCTUnwrap(CodexLimitsReader.reading(fromLine: line, fileTime: fileTime, home: "/u/.codex"))
        XCTAssertEqual(r.limits.fiveHour?.usedPercent, 112.5)
        XCTAssertEqual(r.limits.fiveHour?.effectivePercent(now: Date(timeIntervalSince1970: 0)), 100, "the bar stays full")
        XCTAssertEqual(r.limitReachedType, "workspace_member_credits_depleted")
        XCTAssertEqual(r.credits, CodexCredits(hasCredits: true, unlimited: false, balance: nil))
    }

    func testCreditsObjectShapes() {
        XCTAssertNil(CodexCredits.parse(nil))
        XCTAssertNil(CodexCredits.parse(NSNull()))
        XCTAssertNil(CodexCredits.parse([String: Any]()))
        XCTAssertEqual(CodexCredits.parse(["unlimited": true]), CodexCredits(hasCredits: false, unlimited: true, balance: nil))
        XCTAssertEqual(CodexCredits.parse(["balance": "12.5"])?.balance, 12.5)
        XCTAssertNil(CodexCredits.parse(["has_credits": true, "balance": "lots"] as [String: Any])?.balance)
        XCTAssertNil(CodexCredits.parse(["has_credits": true, "balance": "-3"] as [String: Any])?.balance)
    }

    func testCreditsAreCarriedForwardFromAnOlderLineOfTheSameFile() throws {
        let home = NSTemporaryDirectory() + "keel-codex-credits-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: home) }
        let folder = home + "/sessions/2026/11/18"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let older = Self.sample
        let newer = Self.sample
            .replacingOccurrences(of: "2026-11-18T10:12:03.412Z", with: "2026-11-18T10:20:00.000Z")
            .replacingOccurrences(of: #""credits":{"has_credits":true,"unlimited":false,"balance":"412"}"#,
                                  with: #""credits":null"#)
        let file = folder + "/rollout-2026-11-18T10-00-00-abc.jsonl"
        try ([older, newer].joined(separator: "\n") + "\n").write(toFile: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: fileTime], ofItemAtPath: file)

        let r = try XCTUnwrap(CodexLimitsReader().readDetailed(codexHome: home))
        XCTAssertEqual(r.limits.asOf.timeIntervalSince1970, 1_794_997_200, accuracy: 0.001, "numbers of the newest line")
        XCTAssertEqual(r.credits?.balance, 412, "credits of the older line")
        XCTAssertEqual(r.creditsAsOf?.timeIntervalSince1970 ?? 0, 1_794_996_723.412, accuracy: 0.001)
    }
}

// MARK: - Codex counters that reset after a context-window overflow

final class CodexTokenResetTests: XCTestCase {
    private func usage(_ input: Int, _ cached: Int, _ output: Int, total: Int? = nil) -> CodexTokenUsage {
        CodexTokenUsage(input: input, cachedInput: cached, output: output, total: total ?? input + output)
    }

    func testADropIsAResetAndTheAmountNeverGoesBack() {
        var acc = CodexTokenAccumulator()
        XCTAssertNil(acc.current)
        acc.add(usage(800_000, 700_000, 20_000))
        XCTAssertEqual(acc.current?.blended, 120_000)
        // Context window exceeded: {total_tokens: window, everything else 0}.
        acc.add(CodexTokenUsage(input: 0, cachedInput: 0, output: 0, total: 272_000))
        XCTAssertEqual(acc.current?.blended, 120_000, "the amount does not fall to 0")
        XCTAssertEqual(acc.resets, 1)
        acc.add(usage(50_000, 10_000, 2_000))
        XCTAssertEqual(acc.current?.blended, 162_000, "new use is added on top")
        acc.add(usage(60_000, 10_000, 3_000))
        XCTAssertEqual(acc.current?.blended, 173_000)
        XCTAssertEqual(acc.resets, 1)
    }

    func testTheReaderFeedsEachLineOnceAcrossReads() throws {
        let root = NSTemporaryDirectory() + "keel-codex-reset-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: root) }
        let path = root + "/sessions/2026/11/18/rollout-2026-11-18T10-00-00-abc.jsonl"
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        func line(_ input: Int, _ cached: Int, _ output: Int, _ total: Int) -> String {
            #"{"timestamp":"t","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"output_tokens":\#(output),"total_tokens":\#(total)}}}}"#
        }
        let meta = #"{"timestamp":"t0","type":"session_meta","payload":{"id":"abc","cwd":"/work/app"}}"#
        try ([meta, line(800_000, 700_000, 20_000, 820_000)].joined(separator: "\n") + "\n")
            .write(toFile: path, atomically: true, encoding: .utf8)
        func append(_ text: String) throws {
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
            handle.seekToEndOfFile()
            handle.write(Data((text + "\n").utf8))
            try handle.close()
        }
        let reader = CodexRolloutReader()
        let request = CodexRolloutRequest(pid: 2_000_000_002, startSec: UInt64(Date().timeIntervalSince1970) - 600,
                                          cwd: "/work/app", codexHome: root)
        XCTAssertEqual(reader.read(request, now: Date())?.conversationTokens, 120_000)
        try append(line(0, 0, 0, 272_000))
        XCTAssertEqual(reader.read(request, now: Date())?.conversationTokens, 120_000, "the reset does not lower it")
        try append(line(50_000, 10_000, 2_000, 324_000))
        let read = reader.read(request, now: Date())
        XCTAssertEqual(read?.conversationTokens, 162_000)
        XCTAssertEqual(read?.conversationUsage?.output, 22_000)
        // Read again with nothing new: the same, no line counted twice.
        XCTAssertEqual(reader.read(request, now: Date())?.conversationTokens, 162_000)
        // A fresh reader that sees the whole file at once gets the same answer.
        XCTAssertEqual(CodexRolloutReader().read(request, now: Date())?.conversationTokens, 162_000)
    }
}
