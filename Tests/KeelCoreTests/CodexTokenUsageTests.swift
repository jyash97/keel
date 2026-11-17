// CodexTokenUsageTests.swift
// Tests for the Codex per-conversation token total: the blended number, the tolerant parse of a
// `token_count` line, the extractor's kept fields, and the rollout reader's conversation total.
import XCTest
@testable import KeelCore

final class CodexTokenUsageTests: XCTestCase {
    private func payload(_ json: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    func testBlendedIsNewInputPlusOutput() {
        let usage = CodexTokenUsage.parse(payload: payload(
            #"{"type":"token_count","info":{"total_token_usage":{"input_tokens":1200,"cached_input_tokens":800,"output_tokens":300,"reasoning_output_tokens":120,"total_tokens":1500}}}"#))
        XCTAssertEqual(usage?.blended, 700)      // (1200 - 800) + 300; reasoning is already inside output
    }

    func testMissingCachedCountsAsZero() {
        let usage = CodexTokenUsage.parse(payload: payload(
            #"{"info":{"total_token_usage":{"input_tokens":1000,"output_tokens":50}}}"#))
        XCTAssertEqual(usage?.blended, 1050)
    }

    func testOnlyTotalIsUsedWhenThatIsAllThereIs() {
        let usage = CodexTokenUsage.parse(payload: payload(#"{"info":{"total_token_usage":{"total_tokens":4200}}}"#))
        XCTAssertEqual(usage?.blended, 4200)
    }

    func testNullInfoGivesNothing() {
        XCTAssertNil(CodexTokenUsage.parse(payload: payload(#"{"type":"token_count","info":null}"#)))
        XCTAssertNil(CodexTokenUsage.parse(payload: payload(#"{"type":"token_count"}"#)))
        XCTAssertNil(CodexTokenUsage.parse(payload: payload(#"{"info":{"total_token_usage":{}}}"#)))
        XCTAssertNil(CodexTokenUsage.parse(payload: payload(#"{"info":{"total_token_usage":{"input_tokens":"many"}}}"#)))
    }

    func testCachedLargerThanInputNeverGoesNegative() {
        let usage = CodexTokenUsage(input: 100, cachedInput: 400, output: 20, total: nil)
        XCTAssertEqual(usage.blended, 20)
    }

    func testLastTokenUsageIsNotTheTotal() {
        let usage = CodexTokenUsage.parse(payload: payload(
            #"{"info":{"last_token_usage":{"input_tokens":9999,"output_tokens":9999},"total_token_usage":{"input_tokens":10,"output_tokens":5}}}"#))
        XCTAssertEqual(usage?.blended, 15)
    }

    // MARK: - The extractor

    func testExtractorKeepsTheUsageOnlyForTokenCountLines() {
        let line = #"{"timestamp":"2026-05-17T10:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":10,"cached_input_tokens":4,"output_tokens":2}}}}"#
        let parsed = CodexEventExtractor.parse(line: Data(line.utf8))
        XCTAssertEqual(parsed?.event.payloadType, "token_count")
        XCTAssertEqual(parsed?.usage?.blended, 8)
        // The same numbers on another kind of line are not read.
        let other = #"{"type":"response_item","payload":{"type":"message","info":{"total_token_usage":{"input_tokens":10,"output_tokens":2}}}}"#
        XCTAssertNil(CodexEventExtractor.parse(line: Data(other.utf8))?.usage)
    }

    func testEventFromLineStillWorks() {
        let line = #"{"type":"event_msg","payload":{"type":"task_started"}}"#
        XCTAssertEqual(CodexEventExtractor.event(fromLine: Data(line.utf8))?.payloadType, "task_started")
    }

    func testKeptFieldNamesAreUnchanged() {
        XCTAssertEqual(CodexEvent.keptFieldNames, ["type", "payloadType", "callId", "name", "timestamp"])
    }
}

final class CodexConversationTokensTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tend-codex-tokens-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func path() -> String {
        root.appendingPathComponent("sessions/2026/05/17/rollout-2026-05-17T10-00-00-abc.jsonl").path
    }

    private func write(_ lines: [String]) throws {
        let p = path()
        try FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(toFile: p, atomically: true, encoding: .utf8)
    }

    private func append(_ line: String) throws {
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path()))
        handle.seekToEndOfFile()
        handle.write(Data((line + "\n").utf8))
        try handle.close()
    }

    private func request() -> CodexRolloutRequest {
        CodexRolloutRequest(pid: 2_000_000_001, startSec: UInt64(Date().timeIntervalSince1970) - 600, cwd: "/work/app",
                            codexHome: root.path)
    }

    private let meta = #"{"timestamp":"t0","type":"session_meta","payload":{"id":"abc","cwd":"/work/app"}}"#

    private func tokens(_ input: Int, _ cached: Int, _ output: Int) -> String {
        #"{"timestamp":"t1","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"output_tokens":\#(output)}}}}"#
    }

    func testTheNewestTokenCountIsTheConversationTotal() throws {
        try write([meta, tokens(100, 50, 10), tokens(900, 400, 80)])
        let result = CodexRolloutReader().read(request(), now: Date())
        XCTAssertEqual(result?.conversationTokens, 580)    // (900 - 400) + 80
    }

    func testNoTokenCountMeansNoTotal() throws {
        try write([meta, #"{"type":"event_msg","payload":{"type":"task_started"}}"#])
        XCTAssertNil(CodexRolloutReader().read(request(), now: Date())?.conversationTokens)
    }

    func testANullInfoLineDoesNotEraseTheTotal() throws {
        try write([meta, tokens(100, 0, 10), #"{"type":"event_msg","payload":{"type":"token_count","info":null}}"#])
        XCTAssertEqual(CodexRolloutReader().read(request(), now: Date())?.conversationTokens, 110)
    }

    func testTheTotalIsCarriedOverWhenTheFileOnlyGrows() throws {
        try write([meta, tokens(100, 0, 10)])
        let reader = CodexRolloutReader()
        let req = request()          // one request value: the same session key on every read
        XCTAssertEqual(reader.read(req, now: Date())?.conversationTokens, 110)
        // More than the 64 KB tail of other lines: the token_count falls out of the window.
        let filler = String(repeating: "y", count: 400)
        for i in 0..<300 {
            try append(#"{"type":"response_item","payload":{"type":"reasoning","summary":"\#(filler)\#(i)"}}"#)
        }
        XCTAssertEqual(reader.read(req, now: Date())?.conversationTokens, 110, "carried over from the last read")
        try append(tokens(500, 100, 40))
        XCTAssertEqual(reader.read(req, now: Date())?.conversationTokens, 440, "a newer token_count replaces it")
    }
}
