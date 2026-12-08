// AskScriptTests.swift
// Tests for keel-ask.sh: its text, and the script run with /bin/sh against a throw-away HOME (no Keel, a stale
// heartbeat, an answer of each kind, the cap, a question, and that no file is left behind). Nothing here
// touches your real files.
import XCTest
@testable import KeelCore

final class AskScriptTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private let payload = #"{"hook_event_name":"PermissionRequest","session_id":"S1","cwd":"/tmp/x","tool_name":"Bash","tool_input":{"command":"npm test"}}"#

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-ask-script-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try AskFolder.installScript(paths: paths)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private let allowJSON = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
    private let denyJSON = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Denied in Keel."}}}"#

    private func beat(pid: Int32 = getpid(), at date: Date = Date()) {
        AskFolder(paths: paths).touchHeartbeat(now: date, pid: pid)
    }

    private func requestFiles() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: paths.askDir)) ?? []).filter { $0.hasSuffix(".json") }
    }

    private func leftovers() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: paths.askDir)) ?? []).filter { $0 != ".alive" }
    }

    /// How long a test waits for the script's request file. Generous: a shared CI runner can stall for seconds.
    private let requestDeadline: TimeInterval = 20

    /// Runs the script. `answer` is written as soon as the request file shows up.
    private func run(_ args: [String], stdin: String? = nil, answer: String? = nil, env: [String: String] = [:])
        throws -> (output: String, status: Int32, seconds: TimeInterval) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [paths.askScript] + args
        var environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        for (key, value) in env { environment[key] = value }
        process.environment = environment
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        let started = Date()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data((stdin ?? payload).utf8))
        try? input.fileHandleForWriting.close()
        if let answer = answer {
            let deadline = Date().addingTimeInterval(requestDeadline)
            while Date() < deadline, requestFiles().isEmpty { Thread.sleep(forTimeInterval: 0.05) }
            if let name = requestFiles().first {
                let id = String(name.dropLast(".json".count))
                // Atomic (like Keel's own AskFolder.writeAnswer), so the script never reads a half-written answer.
                try? Data((answer + "\n").utf8).write(to: URL(fileURLWithPath: paths.askDir + "/" + id + ".answer"),
                                                      options: .atomic)
            }
        }
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (text, process.terminationStatus, Date().timeIntervalSince(started))
    }

    // MARK: Text

    func testTheScriptTextStaysLocalAndNeverBlocks() {
        let script = KeelScripts.askScript
        XCTAssertTrue(script.hasPrefix("#!/bin/sh"))
        XCTAssertTrue(script.contains("KEEL_ASK_OFF"))
        XCTAssertTrue(script.contains("cap=\(AskHookEditor.waitSeconds)"))
        XCTAssertTrue(script.contains("-le \(AskRules.heartbeatFreshSeconds) ]"), "the script's heartbeat age is Keel's")
        XCTAssertTrue(script.contains("[ \"$cap\" -le \(AskRules.capRange.upperBound) ]"), "the script's cap range is Keel's")
        XCTAssertFalse(script.contains("exit 2"), "exit 2 would block the agent")
        XCTAssertFalse(script.contains("set -e"))
        for word in ["curl", "wget", "/dev/tcp", "ssh", "nc "] {
            XCTAssertFalse(script.contains(word), "keel-ask.sh must not use \(word)")
        }
    }

    // MARK: Does nothing

    func testWithoutKeelRunningItReturnsAtOnceWithNoOutput() throws {
        let r = try run(["claude", "PermissionRequest"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10, "not the 120 s default cap (generous: a CI runner can stall)")
        XCTAssertEqual(leftovers(), [])
    }

    func testAStaleHeartbeatOrADeadPidReturnsAtOnce() throws {
        beat(at: Date().addingTimeInterval(-600))
        XCTAssertEqual(try run(["claude", "PermissionRequest"]).output, "")
        XCTAssertTrue(requestFiles().isEmpty)
        beat(pid: 2_000_000_000)
        let r = try run(["claude", "PermissionRequest"])
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10, "not the 120 s default cap")
        XCTAssertTrue(requestFiles().isEmpty)
    }

    func testTheEscapeHatchAndOtherEventsAndQuestionsDoNothing() throws {
        beat()
        XCTAssertEqual(try run(["claude", "PermissionRequest"], env: ["KEEL_ASK_OFF": "1"]).output, "")
        XCTAssertEqual(try run(["claude", "PreToolUse"]).output, "")
        XCTAssertEqual(try run(["nobody", "PermissionRequest"]).output, "")
        let question = #"{"hook_event_name":"PermissionRequest","tool_name":"AskUserQuestion","tool_input":{}}"#
        let r = try run(["claude", "PermissionRequest"], stdin: question)
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10, "not the 120 s default cap")
        XCTAssertEqual(try run(["claude", "PermissionRequest"], stdin: "garbage").output, "")
        XCTAssertEqual(leftovers(), [], "none of these left a request behind")
    }

    // MARK: Answers

    func testAllowPrintsTheAllowAnswerAndCleansUp() throws {
        beat()
        let r = try run(["claude", "PermissionRequest"], answer: "allow")
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output.trimmingCharacters(in: .whitespacesAndNewlines), allowJSON)
        XCTAssertEqual(leftovers(), [], "the request and the answer are gone")
    }

    func testDenyPrintsTheDenyAnswerWithItsMessage() throws {
        beat()
        let r = try run(["codex", "PermissionRequest"], answer: "deny")
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output.trimmingCharacters(in: .whitespacesAndNewlines), denyJSON)
        XCTAssertEqual(leftovers(), [])
    }

    func testTerminalAndUnknownAnswersPrintNothing() throws {
        beat()
        for word in ["terminal", "maybe"] {
            let r = try run(["claude", "PermissionRequest"], answer: word)
            XCTAssertEqual(r.status, 0, word)
            XCTAssertEqual(r.output, "", word)
            XCTAssertEqual(leftovers(), [], word)
        }
    }

    func testTheRequestFileHoldsWhatKeelNeeds() throws {
        beat()
        // Answer after reading the request: the helper writes the answer once the file exists, so read it first.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // A cap far longer than this test needs, so the script cannot reach it (and delete the file) first.
        process.arguments = [paths.askScript, "claude", "PermissionRequest", "90"]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try? input.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(requestDeadline)
        while Date() < deadline, requestFiles().isEmpty { Thread.sleep(forTimeInterval: 0.05) }
        guard let name = requestFiles().first else {
            process.terminate()
            process.waitUntilExit()
            return XCTFail("the script wrote no request file")
        }
        let data = try XCTUnwrap(fm.contents(atPath: paths.askDir + "/" + name))
        let id = String(name.dropLast(".json".count))
        let parsed = try XCTUnwrap(AskRules.parse(data: data, fileId: id, now: Date()))
        XCTAssertEqual(parsed.agent, .claude)
        XCTAssertEqual(parsed.toolName, "Bash")
        XCTAssertEqual(parsed.summary.detail, "npm test")
        XCTAssertEqual(parsed.capSeconds, 90)
        XCTAssertFalse(parsed.pids.isEmpty, "the script's parent is recorded: it is how Keel finds the session")
        process.terminate()
        process.waitUntilExit()
    }

    /// Codex (on every surface) and a background Claude subagent show their own prompt only after the hook returns,
    /// so with no cap given the script waits 30 seconds for them instead of 120.
    func testCodexAndSubagentRequestsWaitLessByDefault() throws {
        for (tool, body) in [("codex", payload), ("claude", payload.replacingOccurrences(of: "{\"hook_event_name\"", with: "{\"agent_id\":\"a1\",\"hook_event_name\""))] {
            beat()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [paths.askScript, tool, "PermissionRequest"]
            process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
            let input = Pipe()
            process.standardInput = input
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try process.run()
            try? input.fileHandleForWriting.write(contentsOf: Data(body.utf8))
            try? input.fileHandleForWriting.close()
            let deadline = Date().addingTimeInterval(requestDeadline)
            while Date() < deadline, requestFiles().isEmpty { Thread.sleep(forTimeInterval: 0.05) }
            let name = requestFiles().first
            if let name = name, let data = fm.contents(atPath: paths.askDir + "/" + name) {
                XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"cap\":30,"), "\(tool): a 30 s wait")
            } else {
                XCTFail("\(tool): the script wrote no request file")
            }
            process.terminate()
            process.waitUntilExit()
        }
    }

    func testWithNoAnswerItGivesUpAtTheCapAndPrintsNothing() throws {
        beat()
        let r = try run(["claude", "PermissionRequest", "2"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "", "the agent asks in its terminal as usual")
        // The script counts whole seconds (`date +%s`), so a 2 s cap can end a little after 1 s.
        XCTAssertGreaterThanOrEqual(r.seconds, 0.9)
        XCTAssertLessThan(r.seconds, 20, "not the 120 s default cap (generous: a CI runner can stall)")
        XCTAssertEqual(leftovers(), [])
    }

    /// Starts the script with a 120 s cap and returns once its request file is there (the process, its output, the
    /// request's file name). Without the behaviour under test the script would wait for that cap, or until the
    /// heartbeat goes stale (45 s): both far above the 20 s the tests allow.
    private func startWaiting() throws -> (process: Process, output: Pipe, name: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [paths.askScript, "claude", "PermissionRequest", "120"]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try? input.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(requestDeadline)
        while Date() < deadline, requestFiles().isEmpty { Thread.sleep(forTimeInterval: 0.05) }
        let name = requestFiles().first
        if name == nil {
            process.terminate()
            process.waitUntilExit()
        }
        let found = try XCTUnwrap(name, "the script wrote no request file")
        return (process, output, found)
    }

    func testARequestDeletedWithoutAnAnswerStopsTheWaitAtOnce() throws {
        // Keel writes its answer before it deletes the request, so a request that is gone with no answer (the answer
        // could not be written, or Keel cleared its folder) will never get one: the agent asks in its terminal now.
        beat()
        let waiting = try startWaiting()
        let deleted = Date()
        try fm.removeItem(atPath: paths.askDir + "/" + waiting.name)
        waiting.process.waitUntilExit()
        let text = String(decoding: waiting.output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(waiting.process.terminationStatus, 0)
        XCTAssertEqual(text, "", "the agent asks in its terminal as usual")
        XCTAssertLessThan(Date().timeIntervalSince(deleted), 20, "it did not wait for the cap or a stale heartbeat")
        XCTAssertEqual(leftovers(), [])
    }

    func testAnAnswerWrittenRightBeforeTheRequestIsDeletedIsStillPassedOn() throws {
        // Keel's own order (AppModel.answerAsk): the answer file, then the request goes at once.
        beat()
        let waiting = try startWaiting()
        let id = String(waiting.name.dropLast(".json".count))
        let folder = AskFolder(paths: paths)
        XCTAssertTrue(folder.writeAnswer(.allow, forId: id))
        folder.removeRequest(id: id)
        waiting.process.waitUntilExit()
        let text = String(decoding: waiting.output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(text.trimmingCharacters(in: .whitespacesAndNewlines), allowJSON)
        XCTAssertEqual(leftovers(), [])
    }

    func testItStopsWaitingWhenKeelStopsBeating() throws {
        // A heartbeat with a pid that is alive but old enough to expire (after about 3 s) while the script waits.
        beat(at: Date().addingTimeInterval(-42))
        let r = try run(["claude", "PermissionRequest", "120"])
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 30, "the heartbeat went stale long before the 120 s cap")
        XCTAssertEqual(leftovers(), [])
    }
}
