// MemoryGuardHookTests.swift
// Tests for how the guard hook carries "Pause agents when memory is tight": the hook entries (the long timeout
// only when the option is on, existing entries fixed in place), the text of keel-guard.sh, and the script run
// with /bin/sh against a throw-away HOME (waiting, the cap, prompts never waiting, a limit pause winning).
// Nothing here touches your real files.
import XCTest
@testable import KeelCore

// MARK: - Hook entries

final class MemoryGuardEntryTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private func entries(_ doc: [String: Any], _ event: String) -> [[String: Any]] {
        let groups = ((doc["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
        return groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
    }

    private func timeouts(_ doc: [String: Any], _ event: String) -> [Int] {
        entries(doc, event).compactMap { ClaudeSettingsEditor.timeoutSeconds(of: $0) }
    }

    func testTheNumbersAreConsistent() {
        // The script waits 540 s by default; the hook may run 600 s.
        XCTAssertEqual(ClaudeSettingsEditor.guardWaitSeconds, 540)
        XCTAssertEqual(ClaudeSettingsEditor.guardTimeoutSeconds, 600)
        XCTAssertGreaterThan(ClaudeSettingsEditor.guardTimeoutSeconds, ClaudeSettingsEditor.guardWaitSeconds)
        XCTAssertTrue(KeelScripts.guardScript.contains("max=\(ClaudeSettingsEditor.guardWaitSeconds)"))
        XCTAssertEqual(ClaudeSettingsEditor.guardTimeout(event: "PreToolUse", allowWait: true), 600)
        XCTAssertEqual(ClaudeSettingsEditor.guardTimeout(event: "PreToolUse", allowWait: false), 5)
        XCTAssertEqual(ClaudeSettingsEditor.guardTimeout(event: "UserPromptSubmit", allowWait: true), 5)
    }

    // Claude Code

    func testClaudeEntryGetsTheLongTimeoutOnlyOnPreToolUseAndOnlyWhenAsked() {
        let on = ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin, allowWait: true)
        XCTAssertEqual(timeouts(on, "PreToolUse"), [600])
        XCTAssertEqual(timeouts(on, "UserPromptSubmit"), [5])
        let off = ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin)
        XCTAssertEqual(timeouts(off, "PreToolUse"), [5])
    }

    func testAnOldClaudeEntryIsFixedInPlaceWhenTheOptionTurnsOn() {
        let user: [String: Any] = ["hooks": ["PreToolUse": [
            ["matcher": "Bash", "hooks": [["type": "command", "command": "my-check.sh"] as [String: Any]]] as [String: Any]]]]
        let old = ClaudeSettingsEditor.addGuard(settings: user, binDir: bin)
        let fixed = ClaudeSettingsEditor.addGuard(settings: old, binDir: bin, allowWait: true)
        XCTAssertEqual(timeouts(fixed, "PreToolUse"), [600], "only the guard entry has a timeout")
        XCTAssertEqual(entries(fixed, "PreToolUse").count, 2, "no second guard entry")
        XCTAssertEqual(entries(fixed, "PreToolUse").first?["command"] as? String, "my-check.sh")
        // Called again: nothing changes.
        let again = ClaudeSettingsEditor.addGuard(settings: fixed, binDir: bin, allowWait: true)
        XCTAssertTrue(NSDictionary(dictionary: again).isEqual(to: fixed))
        // Everything else the user had is untouched.
        XCTAssertEqual(entries(fixed, "UserPromptSubmit").count, 1)
    }

    func testTurningTheOptionOffLeavesTheEntryAlone() {
        let on = ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin, allowWait: true)
        let off = ClaudeSettingsEditor.addGuard(settings: on, binDir: bin, allowWait: false)
        XCTAssertTrue(NSDictionary(dictionary: off).isEqual(to: on))
        XCTAssertTrue(ClaudeSettingsEditor.hasGuard(off))
    }

    func testRemovingTheGuardAfterTheLongTimeoutLeavesNothing() {
        let on = ClaudeSettingsEditor.addGuard(settings: [:], binDir: bin, allowWait: true)
        XCTAssertTrue(ClaudeSettingsEditor.removeGuard(settings: on).isEmpty)
    }

    // Codex

    func testCodexEntryGetsTheLongTimeoutOnlyOnPreToolUseAndOnlyWhenAsked() {
        let on = CodexHooksEditor.addGuard(doc: [:], binDir: bin, allowWait: true)
        XCTAssertEqual(timeouts(on, "PreToolUse"), [600])
        XCTAssertEqual(timeouts(on, "UserPromptSubmit"), [5])
        XCTAssertTrue(CodexHooksEditor.hasCurrentGuard(on, binDir: bin, allowWait: true))
        XCTAssertEqual(timeouts(CodexHooksEditor.addGuard(doc: [:], binDir: bin), "PreToolUse"), [5])
    }

    func testCodexEntryIsNotCurrentWithoutTheLongTimeoutWhenTheOptionIsOn() {
        let old = CodexHooksEditor.addGuard(doc: [:], binDir: bin)
        XCTAssertTrue(CodexHooksEditor.hasCurrentGuard(old, binDir: bin), "fine while the option is off")
        XCTAssertFalse(CodexHooksEditor.hasCurrentGuard(old, binDir: bin, allowWait: true), "out of date when it is on")
    }

    func testAnOldCodexEntryIsFixedInPlaceAndKeepsItsCodexCommandAndStatusMessage() {
        let user: [String: Any] = ["hooks": ["PreToolUse": [
            ["hooks": [["type": "command", "command": "audit.sh"] as [String: Any]]] as [String: Any]]]]
        let old = CodexHooksEditor.addGuard(doc: user, binDir: bin)
        let fixed = CodexHooksEditor.addGuard(doc: old, binDir: bin, allowWait: true)
        let pre = entries(fixed, "PreToolUse")
        XCTAssertEqual(pre.count, 2)
        XCTAssertEqual(pre.first?["command"] as? String, "audit.sh")
        XCTAssertEqual(pre.last?["command"] as? String, "\"\(bin)/keel-guard.sh\" codex PreToolUse")
        XCTAssertEqual(pre.last?["statusMessage"] as? String, "Keel")
        XCTAssertEqual(timeouts(fixed, "PreToolUse"), [600])
        XCTAssertTrue(CodexHooksEditor.hasCurrentGuard(fixed, binDir: bin, allowWait: true))
        let again = CodexHooksEditor.addGuard(doc: fixed, binDir: bin, allowWait: true)
        XCTAssertTrue(NSDictionary(dictionary: again).isEqual(to: fixed))
    }

    func testAMovedCodexGuardIsReplacedWithTheLongTimeout() {
        let old = CodexHooksEditor.addGuard(doc: [:], binDir: "/old/bin")
        let moved = CodexHooksEditor.addGuard(doc: old, binDir: bin, allowWait: true)
        XCTAssertEqual(entries(moved, "PreToolUse").count, 1)
        XCTAssertEqual(timeouts(moved, "PreToolUse"), [600])
    }
}

// MARK: - The file service (Claude Code)

final class MemoryGuardClaudeFileTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var profile: String { home + "/.claude" }
    private var settingsPath: String { profile + "/settings.json" }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-memory-claude-" + UUID().uuidString
        try? fm.createDirectory(atPath: profile, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func preToolUseTimeouts() -> [Int] {
        guard let data = fm.contents(atPath: settingsPath),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hooks = object["hooks"] as? [String: Any],
              let groups = hooks["PreToolUse"] as? [[String: Any]] else { return [] }
        return groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { ClaudeSettingsEditor.timeoutSeconds(of: $0) }
    }

    func testAnExistingInstallIsUpdatedThroughTheNormalPathWhenTheOptionTurnsOn() throws {
        fm.createFile(atPath: settingsPath, contents: Data(#"{"model":"opus"}"#.utf8))
        let integration = ClaudeIntegration(paths: paths)
        try integration.addGuard(profileDir: profile)                     // an install from before this option
        XCTAssertEqual(preToolUseTimeouts(), [5])
        let before = fm.contents(atPath: settingsPath)
        try integration.addGuard(profileDir: profile)                     // option off: nothing to rewrite
        XCTAssertEqual(fm.contents(atPath: settingsPath), before)
        try integration.addGuard(profileDir: profile, allowWait: true)    // option on: the timeout is raised
        XCTAssertEqual(preToolUseTimeouts(), [600])
        XCTAssertTrue(integration.hasGuard(profileDir: profile))
        let backup = String(decoding: fm.contents(atPath: settingsPath + ".keel-backup") ?? Data(), as: UTF8.self)
        XCTAssertEqual(backup, #"{"model":"opus"}"#, "the backup is still the user's own file")
        let after = fm.contents(atPath: settingsPath)
        try integration.addGuard(profileDir: profile, allowWait: true)    // and then it is stable
        XCTAssertEqual(fm.contents(atPath: settingsPath), after)
    }
}

// MARK: - The script

final class GuardScriptTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var files: GuardFiles!

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-guard-script-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        files = GuardFiles(paths: paths)
        try files.installScript()
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    /// Runs the installed script with /bin/sh and a bare environment (HOME is the throw-away folder).
    private func runGuard(_ args: [String], stdin: String = #"{"session_id":"abc"}"#, extraEnv: [String: String] = [:],
                          whileRunning: (() -> Void)? = nil) throws -> (output: String, status: Int32, seconds: TimeInterval) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [paths.guardScript] + args
        var env = ["HOME": home, "PATH": "/usr/bin:/bin"]
        for (key, value) in extraEnv { env[key] = value }
        process.environment = env
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        let started = Date()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
        try? input.fileHandleForWriting.close()
        whileRunning?()
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (text, process.terminationStatus, Date().timeIntervalSince(started))
    }

    private func holdMemory(for seconds: TimeInterval = 120) throws {
        // The service writes "now + 2 minutes"; a test that needs a shorter hold writes the file itself.
        if seconds >= 120 {
            files.syncMemory(reason: "Keel is holding agents while memory is very tight.", now: Date())
        } else {
            try fm.createDirectory(atPath: paths.guardDir, withIntermediateDirectories: true)
            let expiry = Int(Date().timeIntervalSince1970 + seconds)
            fm.createFile(atPath: paths.guardDir + "/memory",
                          contents: Data("\(expiry)\nKeel is holding agents while memory is very tight.\n".utf8))
        }
    }

    // MARK: Text

    func testTheScriptWaitsOnlyForMemoryAndOnlyBeforeATool() {
        let script = KeelScripts.guardScript
        XCTAssertTrue(script.hasPrefix("#!/bin/sh"))
        XCTAssertTrue(script.contains(#"[ "$event" = "PreToolUse" ] && live "$dir/memory""#))
        XCTAssertTrue(script.contains("sleep 2"))
        XCTAssertTrue(script.contains(#"max="$3""#), "the cap is an optional third argument")
        XCTAssertTrue(script.contains("KEEL_GUARD_OFF"))
    }

    func testTheScriptStaysReadOnlyAndOffline() {
        let script = KeelScripts.guardScript
        for word in ["curl", "wget", "/dev/tcp", "nc ", "ssh", "mv ", "rm ", "mkdir", "touch", "tee "] {
            XCTAssertFalse(script.contains(word), "keel-guard.sh must not use \(word)")
        }
        // The only redirections are to /dev/null.
        for line in script.components(separatedBy: "\n") where line.contains(">") && !line.hasPrefix("#") {
            let stripped = line.replacingOccurrences(of: ">/dev/null", with: "").replacingOccurrences(of: "2>&1", with: "")
            // JSON output lines hold ">" only inside the printf format of the stop answer (no such character).
            XCTAssertFalse(stripped.contains(">"), line)
        }
    }

    // MARK: Behaviour
    // Time bounds: a step that waits sleeps 2 s at a time until the cap or the hold's end (2 minutes), so the bounds
    // below are generous (a shared CI runner can stall for seconds) and still far below what a wrong wait would take.

    func testNothingHeldReturnsAtOnceWithNoOutput() throws {
        let r = try runGuard(["claude", "PreToolUse"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10)
    }

    func testAMemoryHoldMakesAToolCallWaitThenGoOnAtTheCap() throws {
        try holdMemory()
        let r = try runGuard(["claude", "PreToolUse", "2"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "", "the step is allowed: no stop answer")
        XCTAssertGreaterThanOrEqual(r.seconds, 1.8)
        XCTAssertLessThan(r.seconds, 30, "the 2 s cap, not the 2 minute hold")
    }

    func testAMemoryHoldNeverMakesAPromptWait() throws {
        try holdMemory()
        for tool in ["claude", "codex"] {
            let r = try runGuard([tool, "UserPromptSubmit"])
            XCTAssertEqual(r.status, 0)
            XCTAssertEqual(r.output, "")
            XCTAssertLessThan(r.seconds, 10, tool)
        }
    }

    func testTheWaitEndsByItselfWhenTheFileIsRemoved() throws {
        try holdMemory()
        let guardPath = paths.guardDir + "/memory"
        let r = try runGuard(["codex", "PreToolUse", "300"], whileRunning: {
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { try? FileManager.default.removeItem(atPath: guardPath) }
        })
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 20, "it left long before the hold's 2 minutes and the 300 s cap")
    }

    func testTheWaitEndsByItselfWhenTheFileExpires() throws {
        try holdMemory(for: 2)
        let r = try runGuard(["claude", "PreToolUse", "300"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 20, "the 2 s hold, not the 300 s cap")
    }

    func testAnExpiredMemoryFileDoesNotWaitAtAll() throws {
        try fm.createDirectory(atPath: paths.guardDir, withIntermediateDirectories: true)
        fm.createFile(atPath: paths.guardDir + "/memory", contents: Data("1000\nold\n".utf8))
        let r = try runGuard(["claude", "PreToolUse", "30"])
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10)
    }

    func testABadCapFallsBackToTheDefaultAndStillReturns() throws {
        // A cap that is not a number is read as 540: with the file expiring in 2 s the script still leaves.
        try holdMemory(for: 2)
        let r = try runGuard(["claude", "PreToolUse", "soon"])
        XCTAssertEqual(r.status, 0)
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 20, "the 2 s hold, not the 540 s default cap")
    }

    func testALimitPauseWinsOverTheMemoryHoldAndStopsAtOnce() throws {
        try holdMemory()
        let key = GuardFileRules.key(forFolder: home + "/.claude")
        let expiry = Int(Date().timeIntervalSince1970 + 300)
        fm.createFile(atPath: paths.guardDir + "/claude-" + key,
                      contents: Data("\(expiry)\nKeel paused Claude: weekly limit at 93 percent.\n".utf8))
        let r = try runGuard(["claude", "PreToolUse", "30"])
        XCTAssertLessThan(r.seconds, 10, "a limit pause does not wait")
        // The limit pause is looked at before the memory wait begins (a time bound tight enough to see one 2 s
        // sleep would be flaky on a busy runner, so the order is checked in the text).
        let script = KeelScripts.guardScript
        if let limitFirst = script.range(of: "if ! limit_live; then"), let wait = script.range(of: "sleep 2") {
            XCTAssertLessThan(limitFirst.lowerBound, wait.lowerBound)
        } else {
            XCTFail("the limit check or the memory wait is missing from keel-guard.sh")
        }
        XCTAssertTrue(r.output.contains(#""continue":false"#))
        XCTAssertTrue(r.output.contains("weekly limit at 93 percent"))
        // A prompt is stopped too.
        let p = try runGuard(["claude", "UserPromptSubmit"])
        XCTAssertTrue(p.output.contains(#""decision":"block""#))
    }

    func testALimitPauseForAnotherFolderDoesNotStopThisAgent() throws {
        try holdMemory(for: 2)
        let other = GuardFileRules.key(forFolder: home + "/.claude-other")
        fm.createFile(atPath: paths.guardDir + "/claude-" + other,
                      contents: Data("\(Int(Date().timeIntervalSince1970 + 300))\nOther account.\n".utf8))
        let r = try runGuard(["claude", "PreToolUse", "30"])
        XCTAssertEqual(r.output, "", "only the memory hold applies, and it ends by itself")
    }

    func testTheEscapeHatchSkipsTheWait() throws {
        try holdMemory()
        let r = try runGuard(["claude", "PreToolUse", "30"], extraEnv: ["KEEL_GUARD_OFF": "1"])
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10)
    }

    func testAnUnknownToolOrEventReturnsAtOnce() throws {
        try holdMemory()
        XCTAssertLessThan(try runGuard(["gemini", "PreToolUse"]).seconds, 10)
        XCTAssertLessThan(try runGuard(["claude", "Stop"]).seconds, 10)
    }
}
