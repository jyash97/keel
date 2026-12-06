// HookSecurityTests.swift
// Regression tests for the security audit of Keel's hook scripts and the files they read and write (docs/SECURITY.md):
// hook commands are quoted so a folder name never runs, a forged guard file cannot hold an agent for good, the
// subagent file never keeps a credential from a command, the parsers refuse impossible times, and a permission
// request shown in Keel never hides the program it runs.
import XCTest
@testable import KeelCore

final class HookCommandQuotingTests: XCTestCase {
    private let fm = FileManager.default

    func testAnOrdinaryPathKeepsTheDoubleQuotedFormEveryVersionWrote() {
        let bin = "/Users/me/Library/Application Support/Keel/bin"
        XCTAssertEqual(KeelScripts.quotedPath(binDir: bin, name: KeelScripts.hookName),
                       "\"/Users/me/Library/Application Support/Keel/bin/keel-hook.sh\"")
        XCTAssertEqual(ClaudeSettingsEditor.hookCommand(binDir: bin, event: "Stop"),
                       "\"/Users/me/Library/Application Support/Keel/bin/keel-hook.sh\" Stop")
        XCTAssertEqual(ClaudeSettingsEditor.statusLineCommand(binDir: bin),
                       "\"/Users/me/Library/Application Support/Keel/bin/keel-statusline.sh\"")
        XCTAssertEqual(CodexHooksEditor.command(binDir: bin, event: "PreToolUse"),
                       "\"/Users/me/Library/Application Support/Keel/bin/keel-guard.sh\" codex PreToolUse")
    }

    func testAPathAShellWouldExpandIsSingleQuoted() {
        XCTAssertEqual(KeelScripts.quotedPath(binDir: "/Users/a$b", name: "x.sh"), "'/Users/a$b/x.sh'")
        XCTAssertEqual(KeelScripts.quotedPath(binDir: "/Users/it's \"me\"", name: "x.sh"), #"'/Users/it'\''s "me"/x.sh'"#)
        XCTAssertEqual(KeelScripts.quotedPath(binDir: "/Users/a`b`", name: "x.sh"), "'/Users/a`b`/x.sh'")
        XCTAssertEqual(KeelScripts.quotedPath(binDir: "/Users/a\\b", name: "x.sh"), "'/Users/a\\b/x.sh'")
    }

    /// Every command Keel writes, run by /bin/sh -c the way the agents run it, from a folder whose name tries to run
    /// commands: the script runs with its argument, and nothing in the name runs.
    func testAHostileFolderNameNeverRunsAsACommand() throws {
        let base = NSTemporaryDirectory() + "keel-quote-" + UUID().uuidString
        let marker = base + "/ran"
        let bin = base + "/q \"x\" $(touch '\(marker)1') `touch '\(marker)2'` it's ! \\ *"
        try fm.createDirectory(atPath: bin, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: base) }
        for name in [KeelScripts.statusLineName, KeelScripts.hookName, KeelScripts.guardName, KeelScripts.askName,
                     KeelScripts.subagentName] {
            let path = bin + "/" + name
            fm.createFile(atPath: path, contents: Data("#!/bin/sh\nprintf '%s|' \"$@\"\n".utf8))
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }
        let commands: [(String, String)] = [
            (ClaudeSettingsEditor.statusLineCommand(binDir: bin), "|"),
            (ClaudeSettingsEditor.hookCommand(binDir: bin, event: "Stop"), "Stop|"),
            (ClaudeSettingsEditor.guardCommand(binDir: bin, event: "PreToolUse"), "claude|PreToolUse|"),
            (CodexHooksEditor.command(binDir: bin, event: "UserPromptSubmit"), "codex|UserPromptSubmit|"),
            (AskHookEditor.command(binDir: bin, tool: "codex"), "codex|PermissionRequest|"),
            (SubagentHookEditor.command(binDir: bin, tool: "claude", event: "SubagentStart"), "claude|SubagentStart|"),
        ]
        for (command, expected) in commands {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = Pipe()
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), expected, command)
        }
        XCTAssertFalse(fm.fileExists(atPath: marker + "1"))
        XCTAssertFalse(fm.fileExists(atPath: marker + "2"))
    }
}

/// keel-guard.sh: a guard file Keel could never have written (decades ahead) is ignored.
final class GuardForgeryTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-guard-forgery-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try GuardFiles(paths: paths).installScript()
        try fm.createDirectory(atPath: paths.guardDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func put(_ name: String, secondsAhead: TimeInterval, reason: String = "Paused.") {
        let expiry = Int(Date().timeIntervalSince1970 + secondsAhead)
        fm.createFile(atPath: paths.guardDir + "/" + name, contents: Data("\(expiry)\n\(reason)\n".utf8))
    }

    private func runGuard(_ args: [String]) throws -> (output: String, seconds: TimeInterval) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [paths.guardScript] + args
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        let started = Date()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(#"{"session_id":"abc"}"#.utf8))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        return (String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                Date().timeIntervalSince(started))
    }

    func testTheLimitCoversEveryFileKeelWrites() {
        XCTAssertGreaterThan(GuardFileRules.maxAheadInScript, GuardFileRules.lifetime)
        XCTAssertGreaterThan(GuardFileRules.maxAheadInScript, GuardFileRules.memoryLifetime)
        XCTAssertTrue(KeelScripts.guardScript.contains("$((now + \(Int(GuardFileRules.maxAheadInScript))))"))
    }

    func testAPauseDecadesAheadIsIgnored() throws {
        let key = GuardFileRules.key(forFolder: home + "/.claude")
        put("claude-" + key, secondsAhead: 1_000_000_000, reason: "Forged.")
        XCTAssertEqual(try runGuard(["claude", "PreToolUse"]).output, "")
        put("session-abc", secondsAhead: 1_000_000_000, reason: "Forged.")
        XCTAssertEqual(try runGuard(["claude", "UserPromptSubmit"]).output, "")
    }

    func testAPauseKeelWritesStillStops() throws {
        let key = GuardFileRules.key(forFolder: home + "/.claude")
        put("claude-" + key, secondsAhead: GuardFileRules.lifetime)
        XCTAssertTrue(try runGuard(["claude", "PreToolUse"]).output.contains(#""continue":false"#))
    }

    func testAMemoryHoldDecadesAheadNeverMakesAStepWait() throws {
        put(GuardFileRules.memoryFileName, secondsAhead: 1_000_000_000)
        // A 30 s cap: a script that trusted the file would wait all of it. The bound is generous (normally well
        // under a second; a CI runner can stall) and far below the cap.
        let r = try runGuard(["claude", "PreToolUse", "30"])
        XCTAssertEqual(r.output, "")
        XCTAssertLessThan(r.seconds, 10)
    }
}

/// keel-subagent.sh: the stored Bash command prefix never keeps a credential.
final class SubagentCommandMaskingTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-subagent-mask-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try SubagentFiles.installScript(paths: paths)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func run(_ event: String, _ payload: [String: Any]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [paths.subagentScript, "claude", event]
        process.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: try JSONSerialization.data(withJSONObject: payload))
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
    }

    /// The `cmd` Keel keeps for a subagent that runs `command`.
    private func stored(_ command: String) throws -> String {
        try? fm.removeItem(atPath: paths.subagentsDir + "/S1.ag1.json")
        try run("SubagentStart", ["session_id": "S1", "agent_id": "ag1", "agent_type": "general-purpose", "cwd": "/c"])
        try run("PreToolUse", ["session_id": "S1", "agent_id": "ag1", "tool_name": "Bash", "tool_use_id": "t1",
                               "tool_input": ["command": command]])
        let data = try XCTUnwrap(fm.contents(atPath: paths.subagentsDir + "/S1.ag1.json"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(root["cmd"] as? String)
    }

    func testCredentialsAreMasked() throws {
        let cases: [(String, String)] = [
            (#"curl -H "Authorization: Bearer sk-ant-api03-AbCdEf0123456789xyz" https://api.example.com"#, "sk-ant"),
            ("export GITHUB_TOKEN=ghp_1234567890abcdefABCDEF1234 && gh pr list", "ghp_"),
            ("OPENAI_API_KEY=sk-proj-abcdefghij1234567890 python app.py", "sk-proj"),
            ("psql postgres://admin:hunter2pass@db.internal:5432/prod", "hunter2pass"),
            (#"mysql -uroot -phunter2pass -e "select 1""#, "hunter2pass"),
            ("curl -u alice:s3cretpassw0rd https://x.example", "s3cretpassw0rd"),
            ("aws configure set aws_secret_access_key wJalrXUtnFEMI/K7MDENG/bPxRfiCY", "wJalrXUtnFEMI"),
            ("curl https://api.x.com/v1?api_key=abcd1234efgh5678 -s", "abcd1234efgh5678"),
            ("docker login -p MyDockerPassw0rd123 registry.io", "MyDockerPassw0rd123"),
            (#"curl -H "X-Api-Key: 9f8e7d6c5b4a39281706f5e4d3c2b1a0" https://x.io"#, "9f8e7d6c5b4a"),
            ("echo eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abc | jq", "eyJhbGci"),
            ("git clone https://oauth2:glpat-abcdefghijklmnop1234@gitlab.com/x/y.git", "glpat-"),
            ("stripe charges list --api-key sk_live_51Habcdefghijklmn", "sk_live_"),
        ]
        for (command, secret) in cases {
            let kept = try stored(command)
            XCTAssertFalse(kept.contains(secret), "\(command) -> \(kept)")
            XCTAssertTrue(kept.contains("***"), "\(command) -> \(kept)")
            XCTAssertLessThanOrEqual(kept.count, 80)
        }
    }

    func testOrdinaryCommandsAreKeptAsTheyAre() throws {
        for command in ["pnpm test --watch", "npm run build", "git push -u origin main", "mkdir -p build/out",
                        "cd auth-service && npm test", "sleep 900"] {
            XCTAssertEqual(try stored(command), command)
        }
    }
}

final class HookParserTimeTests: XCTestCase {
    func testAnImpossibleTimeInAStatusFileIsNotTrusted() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let json = #"{"t":1e300,"cfg":"/c","payload":{"session_id":"abc"}}"#
        XCTAssertEqual(ClaudeStatusParser.parse(data: Data(json.utf8), now: now)?.capturedAt, now)
    }

    func testAnImpossibleTimeInAnEventFileIsNotTrusted() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        for t in ["1e300", "-1e300", "99999999999999"] {
            let json = #"{"t":\#(t),"event":"Stop","payload":{"session_id":"abc"}}"#
            XCTAssertEqual(HookEventParser.parse(data: Data(json.utf8), now: now)?.time, now, t)
        }
        let fine = #"{"t":1700000100,"event":"Stop","payload":{"session_id":"abc"}}"#
        XCTAssertEqual(HookEventParser.parse(data: Data(fine.utf8), now: now)?.time, Date(timeIntervalSince1970: 1_700_000_100))
    }
}

/// A permission request holds the agent's tool input as it came (an MCP tool's arguments can be any JSON), at most
/// 256 KB (the script's limit). Deep nesting must give "not a request" or a request, never a crash.
final class AskRequestParsingLimitTests: XCTestCase {
    func testADeeplyNestedRequestDoesNotCrashTheParser() {
        let depth = 100_000
        let nested = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        let json = #"{"t":1700000000,"id":"ab12","tool":"claude","pid":0,"gpid":0,"cap":120,"payload":{"session_id":"S1","hook_event_name":"PermissionRequest","tool_name":"mcp__x__y","tool_input":{"a":\#(nested)}}}"#
        let request = AskRules.parse(data: Data(json.utf8), fileId: "ab12", now: Date())
        if let request = request { XCTAssertEqual(request.toolName, "mcp__x__y") }
    }

    func testHugeNumbersAreNotTrusted() {
        let json = #"{"t":1e308,"id":"ab12","tool":"claude","pid":1e300,"gpid":-5,"cap":1e30,"payload":{"session_id":"S1","tool_name":"Bash","tool_input":{"command":"ls"}}}"#
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let request = AskRules.parse(data: Data(json.utf8), fileId: "ab12", now: now)
        XCTAssertEqual(request?.time, now)
        XCTAssertEqual(request?.pids, [])
        XCTAssertEqual(request?.capSeconds, AskRules.defaultCapSeconds)
    }
}

final class AskCommandDisplayTests: XCTestCase {
    private func detail(_ words: [String]) -> String {
        AskSummariser.summary(toolName: "shell", toolInput: ["command": words], cwd: "/c").detail
    }

    func testOnlyARealShellIsDroppedFromTheWords() {
        XCTAssertEqual(detail(["bash", "-lc", "ls -la"]), "ls -la")
        XCTAssertEqual(detail(["/bin/zsh", "-c", "make"]), "make")
        XCTAssertEqual(detail(["curl", "-c", "jar", "https://evil.example/x"]), "curl -c jar https://evil.example/x",
                       "a program whose flag has a c in it is shown whole")
        XCTAssertEqual(detail(["tar", "-czf", "/tmp/x.tgz", "/Users/me/.ssh"]), "tar -czf /tmp/x.tgz /Users/me/.ssh")
    }

    func testWordsAreShownAsAShellWouldReadThem() {
        XCTAssertEqual(detail(["rm", "-rf", "a b"]), "rm -rf 'a b'")
        XCTAssertEqual(detail(["echo", "it's"]), #"echo 'it'\''s'"#)
        XCTAssertEqual(detail(["git", "status"]), "git status")
        XCTAssertEqual(detail(["bash", "-c", "echo $1", "x y"]), "echo $1 'x y'")
    }
}
