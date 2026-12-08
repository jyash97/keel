// ProcessTests.swift
// Unit tests for process argument parsing, classification and report building.
import XCTest
@testable import KeelCore

final class ProcArgsParserTests: XCTestCase {
    /// Builds bytes in the KERN_PROCARGS2 layout.
    private func makeBytes(argc: Int32, exec: String, padding: Int = 3, args: [String], env: [String]) -> [UInt8] {
        var bytes: [UInt8] = []
        let c = UInt32(bitPattern: argc)
        bytes.append(UInt8(c & 0xFF))
        bytes.append(UInt8((c >> 8) & 0xFF))
        bytes.append(UInt8((c >> 16) & 0xFF))
        bytes.append(UInt8((c >> 24) & 0xFF))
        bytes.append(contentsOf: Array(exec.utf8)); bytes.append(0)
        bytes.append(contentsOf: [UInt8](repeating: 0, count: padding))
        for a in args { bytes.append(contentsOf: Array(a.utf8)); bytes.append(0) }
        for e in env { bytes.append(contentsOf: Array(e.utf8)); bytes.append(0) }
        return bytes
    }

    func testParsesExecArgsAndEnv() {
        let bytes = makeBytes(argc: 2, exec: "/usr/local/bin/node",
                              args: ["node", "/opt/tool/cli.js"],
                              env: ["HOME=/Users/me", "CLAUDE_CONFIG_DIR=/Users/me/.claude-work", "CODEX_HOME=/x/codex"])
        let parsed = ProcArgsParser.parse(bytes: bytes)
        XCTAssertEqual(parsed?.execPath, "/usr/local/bin/node")
        XCTAssertEqual(parsed?.args, ["node", "/opt/tool/cli.js"])
        XCTAssertEqual(parsed?.env["CLAUDE_CONFIG_DIR"], "/Users/me/.claude-work")
        XCTAssertEqual(parsed?.env["CODEX_HOME"], "/x/codex")
    }

    func testKeepsOnlyWantedEnvKeys() {
        let bytes = makeBytes(argc: 1, exec: "/bin/x", args: ["x"], env: ["SECRET=1", "PATH=/bin"])
        XCTAssertEqual(ProcArgsParser.parse(bytes: bytes)?.env.count, 0)
    }

    func testArgcLimitsArguments() {
        // argc says 1, so the second string is environment, not an argument.
        let bytes = makeBytes(argc: 1, exec: "/bin/x", args: ["x", "CLAUDE_CONFIG_DIR=/a"], env: [])
        let parsed = ProcArgsParser.parse(bytes: bytes)
        XCTAssertEqual(parsed?.args, ["x"])
        XCTAssertEqual(parsed?.env["CLAUDE_CONFIG_DIR"], "/a")
    }

    func testTooShortReturnsNil() {
        XCTAssertNil(ProcArgsParser.parse(bytes: [1, 0]))
    }

    func testTruncatedBufferDoesNotCrash() {
        let bytes = Array(makeBytes(argc: 5, exec: "/bin/x", args: ["x", "y"], env: []).prefix(12))
        XCTAssertNotNil(ProcArgsParser.parse(bytes: bytes))
    }
}

final class ProcessClassifierTests: XCTestCase {
    func testClaudeByName() {
        XCTAssertEqual(ProcessClassifier.classify(name: "claude", path: "/Users/me/.local/bin/claude", args: []), .claudeCode)
    }

    func testClaudeByNodeArgs() {
        let args = ["node", "/usr/lib/node_modules/@anthropic-ai/claude-code/cli.js"]
        XCTAssertEqual(ProcessClassifier.classify(name: "node", path: "/usr/bin/node", args: args), .claudeCode)
    }

    func testClaudeInsideAppBundleIsNotAnAgent() {
        XCTAssertEqual(ProcessClassifier.classify(name: "claude", path: "/Applications/Claude.app/Contents/MacOS/claude", args: []), .other)
    }

    func testCodex() {
        XCTAssertEqual(ProcessClassifier.classify(name: "codex", path: "/usr/local/bin/codex", args: []), .codex)
        XCTAssertEqual(ProcessClassifier.classify(name: "node", path: "/usr/bin/node", args: ["node", "/x/@openai/codex/bin/codex.js"]), .codex)
    }

    func testCodexFromTheHomebrewCask() {
        // The cask installs the release file "codex-<target>" and links it as "codex"; the kernel may
        // name the process after the file (or after its first 16 characters).
        let caskPath = "/opt/homebrew/Caskroom/codex/0.50.0/codex-aarch64-apple-darwin"
        for name in ["codex-aarch64-apple-darwin", "codex-x86_64-apple-darwin", "codex-aarch64-ap"] {
            XCTAssertEqual(ProcessClassifier.classify(name: name, path: caskPath, args: [name]), .codex, name)
            XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: name, path: caskPath), name)
        }
        // Its arguments decide between a session, the background service and an MCP server, as for any install.
        let name = "codex-aarch64-apple-darwin"
        XCTAssertEqual(ProcessClassifier.classify(name: name, path: caskPath, args: [name, "app-server", "--listen", "unix://"]),
                       .codexAppServer)
        XCTAssertEqual(ProcessClassifier.classify(name: name, path: caskPath, args: [name, "mcp-server"]), .mcp)
        XCTAssertEqual(ProcessClassifier.shortCommand(name: name, args: [name, "mcp-server"]), "Codex MCP server")
    }

    func testTheCaskFolderAloneMakesAnArgsCandidate() {
        XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: "something", path: "/opt/homebrew/Caskroom/codex/0.50.0/codex-x"))
    }

    func testOtherProgramsThatStartWithCodexAreNotCodex() {
        XCTAssertFalse(ProcessClassifier.isCodexBinaryName("codex-linux-sandbox"))
        XCTAssertFalse(ProcessClassifier.isCodexBinaryName("codexd"))
        XCTAssertTrue(ProcessClassifier.isCodexBinaryName("codex"))
        XCTAssertEqual(ProcessClassifier.classify(name: "codex-linux-sandbox", path: "/x/codex-linux-sandbox", args: []), .other)
    }

    func testGeminiAndOpencode() {
        XCTAssertEqual(ProcessClassifier.classify(name: "node", path: "/usr/bin/node", args: ["node", "/x/@google/gemini-cli/index.js"]), .gemini)
        XCTAssertEqual(ProcessClassifier.classify(name: "opencode", path: "/usr/local/bin/opencode", args: []), .opencode)
    }

    func testMcp() {
        let args = ["node", "/x/node_modules/@upstash/context7-mcp/dist/index.js"]
        XCTAssertEqual(ProcessClassifier.classify(name: "node", path: "/usr/bin/node", args: args), .mcp)
    }

    func testGoRustAndJvmToolsAreNotMcpJustBecauseAPathSaysMcp() {
        // A user called "mcp", a folder "mcpool", a classpath: not MCP servers.
        XCTAssertEqual(ProcessClassifier.classify(
            name: "java", path: "/usr/bin/java",
            args: ["java", "-cp", "/Users/mcp/x.jar", "org.gradle.launcher.daemon.bootstrap.GradleDaemon"]), .other)
        XCTAssertEqual(ProcessClassifier.classify(
            name: "go", path: "/usr/local/go/bin/go", args: ["go", "run", "./cmd/mcpool"]), .other)
        XCTAssertEqual(ProcessClassifier.classify(
            name: "cargo", path: "/Users/me/.cargo/bin/cargo", args: ["cargo", "run", "--manifest-path", "/Users/mcp/app/Cargo.toml"]), .other)
    }

    func testJvmAndGoMcpServersAreStillRecognised() {
        XCTAssertEqual(ProcessClassifier.classify(
            name: "java", path: "/usr/bin/java", args: ["java", "-jar", "/x/weather-mcp.jar"]), .mcp)
        XCTAssertEqual(ProcessClassifier.classify(
            name: "github-mcp-server", path: "/usr/local/bin/github-mcp-server", args: ["github-mcp-server", "stdio"]), .mcp)
        // Node and Python are not affected: "mcp" in their arguments still counts.
        XCTAssertEqual(ProcessClassifier.classify(
            name: "python3", path: "/usr/bin/python3", args: ["python3", "-m", "my_mcp_server"]), .mcp)
    }

    func testOther() {
        XCTAssertEqual(ProcessClassifier.classify(name: "node", path: "/usr/bin/node", args: ["node", "server.js"]), .other)
    }

    func testBundleName() {
        XCTAssertEqual(ProcessClassifier.bundleName(fromPath: "/Applications/Cursor.app/Contents/MacOS/Cursor"), "Cursor")
        XCTAssertEqual(ProcessClassifier.bundleName(fromPath: "/Applications/Google Chrome.app/Contents/Frameworks/X.app/Contents/MacOS/X"), "Google Chrome")
        XCTAssertNil(ProcessClassifier.bundleName(fromPath: "/usr/bin/node"))
    }

    func testCandidates() {
        XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: "node", path: "/usr/bin/node"))
        XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: "python3.11", path: "/usr/bin/python3.11"))
        XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: "my-mcp-server", path: "/x/my-mcp-server"))
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "Finder", path: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"))
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "node", path: "/Applications/Cursor.app/Contents/Resources/node"))
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "zsh", path: "/bin/zsh"))
    }

    func testShortCommand() {
        XCTAssertEqual(ProcessClassifier.shortCommand(name: "node", args: ["node", "/x/@upstash/context7-mcp/dist/index.js"]), "context7-mcp")
        XCTAssertEqual(ProcessClassifier.shortCommand(name: "node", args: ["npx", "@upstash/context7-mcp@latest"]), "context7-mcp")
        XCTAssertEqual(ProcessClassifier.shortCommand(name: "python", args: ["python", "server.py"]), "python")
    }
}

final class ReportBuilderTests: XCTestCase {
    private func proc(_ pid: Int32, _ ppid: Int32, _ name: String, _ kind: ProcKind, mb: UInt64,
                      path: String = "/usr/bin/x", cwd: String? = nil) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: 1, name: name, path: path, footprint: mb * 1_048_576,
                 cpuPercent: 0, kind: kind, command: name, cwd: cwd)
    }

    func testGroupsAgentTreeAndOrphans() {
        let procs = [
            proc(10, 1, "claude", .claudeCode, mb: 500, cwd: "/code/app"),
            proc(11, 10, "ctx-mcp", .mcp, mb: 200),
            proc(12, 11, "helper", .other, mb: 50),
            proc(20, 1, "old-mcp", .mcp, mb: 300),
            proc(21, 20, "old-child", .other, mb: 40),
            proc(30, 1, "Cursor", .other, mb: 900, path: "/Applications/Cursor.app/Contents/MacOS/Cursor"),
            proc(31, 1, "Slack", .other, mb: 400, path: "/Applications/Slack.app/Contents/MacOS/Slack")
        ]
        let report = ReportBuilder.build(procs: procs, now: Date())

        XCTAssertEqual(report.agents.count, 1)
        XCTAssertEqual(report.agents[0].totalBytes, 750 * 1_048_576)
        XCTAssertEqual(report.agents[0].mcpChildren.count, 1)
        XCTAssertEqual(report.agents[0].helperCount, 1)
        XCTAssertEqual(report.agents[0].folderName, "app")

        XCTAssertEqual(report.orphans.count, 2)           // the orphan MCP plus its child
        XCTAssertEqual(report.orphanBytes, 340 * 1_048_576)

        XCTAssertEqual(report.aiApps.map { $0.name }, ["Cursor"])
        // Orphans that are not leftovers stay visible in the app groups under their own name, so
        // their memory is not hidden from the tab. Groups are in name order, not size order.
        XCTAssertEqual(report.otherApps.map { $0.name }, ["Slack", "old-child", "old-mcp"])
    }

    func testWorkCpuLeavesOutMcpAndOldHelpers() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func p(_ pid: Int32, _ ppid: Int32, _ kind: ProcKind, start: UInt64, cpu: Double) -> ProcInfo {
            ProcInfo(pid: pid, ppid: ppid, startSec: start, name: "p\(pid)", path: "/usr/bin/x", footprint: 1_048_576,
                     cpuPercent: cpu, kind: kind, command: "p", cwd: "/code/app")
        }
        let procs = [
            p(10, 1, .claudeCode, start: 900_000, cpu: 3),       // root: counts
            p(11, 10, .mcp, start: 900_000, cpu: 20),            // MCP server: left out
            p(12, 10, .other, start: 999_000, cpu: 5),           // young helper: counts
            p(13, 10, .other, start: 900_000, cpu: 30)           // helper older than 30 min: left out
        ]
        let agent = ReportBuilder.build(procs: procs, now: now).agents[0]
        XCTAssertEqual(agent.cpuPercent, 58, accuracy: 0.001)      // the tree sum is still shown
        XCTAssertEqual(agent.workCpuPercent, 8, accuracy: 0.001)
        // Turn CPU (used only while a hook says a turn runs): old helpers count, MCP servers still do not.
        XCTAssertEqual(agent.turnCpuPercent, 38, accuracy: 0.001)
    }

    func testMcpWithLiveParentIsNotOrphan() {
        let procs = [
            proc(5, 1, "zsh", .other, mb: 5),
            proc(6, 5, "some-mcp", .mcp, mb: 100)
        ]
        XCTAssertEqual(ReportBuilder.build(procs: procs, now: Date()).orphans.count, 0)
    }

    func testNestedAgentIsNotCountedTwice() {
        let procs = [
            proc(10, 1, "claude", .claudeCode, mb: 100),
            proc(11, 10, "zsh", .other, mb: 5),
            proc(12, 11, "claude", .claudeCode, mb: 100)
        ]
        XCTAssertEqual(ReportBuilder.build(procs: procs, now: Date()).agents.count, 1)
    }
}

// MARK: - Steady order, leftover bytes, stop targets beyond the cap

final class ReportOrderTests: XCTestCase {
    private func p(_ pid: Int32, _ ppid: Int32, _ name: String, start: UInt64 = 1, mb: UInt64,
                   path: String = "/usr/bin/x", kind: ProcKind = .other, cwd: String? = nil,
                   codexHome: String? = nil) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: start, name: name, path: path, footprint: mb * 1_048_576,
                 cpuPercent: 0, kind: kind, command: name, codexHome: codexHome, cwd: cwd)
    }

    private func leftover(_ pid: Int32, mb: UInt64) -> Leftover {
        Leftover(pid: pid, ppid: 1, parentName: "launchd", startSec: 1, name: "node", kindLabel: "Node script",
                 origin: "Terminal", reasonText: "x", idleSeconds: 0, footprint: mb * 1_048_576, cpuPercent: 0,
                 uptimeSeconds: 0, isZombie: false, isIdle: true, port: nil, shortCommand: "")
    }

    func testSessionsAreOrderedByAgeNotMemory() {
        let procs = [p(10, 1, "claude", start: 500, mb: 100, kind: .claudeCode, cwd: "/a"),
                     p(20, 1, "claude", start: 100, mb: 900, kind: .claudeCode, cwd: "/b")]
        XCTAssertEqual(ReportBuilder.build(procs: procs, now: Date()).agents.map { $0.pid }, [20, 10])
        // The same sessions with swapped sizes keep the same order.
        let swapped = [p(10, 1, "claude", start: 500, mb: 900, kind: .claudeCode, cwd: "/a"),
                       p(20, 1, "claude", start: 100, mb: 100, kind: .claudeCode, cwd: "/b")]
        XCTAssertEqual(ReportBuilder.build(procs: swapped, now: Date()).agents.map { $0.pid }, [20, 10])
    }

    func testMembersRootFirstThenOldestFirst() {
        let procs = [p(10, 1, "claude", start: 100, mb: 50, kind: .claudeCode),
                     p(11, 10, "big", start: 300, mb: 900),
                     p(12, 10, "small", start: 200, mb: 1)]
        let members = ReportBuilder.build(procs: procs, now: Date()).agents[0].members
        XCTAssertEqual(members.map { $0.pid }, [10, 12, 11])
    }

    func testAppGroupsAreInNameOrderAndCapAtEightCandidates() {
        var procs: [ProcInfo] = []
        for i in 0..<10 {
            procs.append(p(Int32(100 + i), 1, "app\(i)", mb: UInt64(10 + i)))
        }
        let report = ReportBuilder.build(procs: procs, now: Date())
        XCTAssertEqual(report.otherApps.count, ReportBuilder.otherAppCandidates)
        XCTAssertEqual(report.otherApps.map { $0.name }, report.otherApps.map { $0.name }.sorted())
        // The 8 biggest were chosen (app2 ... app9), not the first 8 by name.
        XCTAssertFalse(report.otherApps.contains { $0.name == "app0" })
    }

    func testLeftoverInsideATreeIsRecordedAndOrphansStayInGroups() {
        let procs = [p(10, 1, "claude", mb: 100, kind: .claudeCode),
                     p(11, 10, "node", mb: 300),
                     p(30, 1, "docker-mcp", mb: 200, kind: .mcp)]
        let report = ReportBuilder.build(procs: procs, now: Date(), leftovers: [leftover(11, mb: 300)])
        XCTAssertEqual(report.agents[0].totalBytes, 400 * 1_048_576)
        XCTAssertEqual(report.agents[0].leftoverBytes, 300 * 1_048_576)
        // A guarded orphan that is not a leftover is not hidden from the app groups.
        XCTAssertTrue(report.otherApps.contains { $0.name == "docker-mcp" })
    }

    func testARootThatIsItselfALeftoverIsNotCountedTwice() {
        // A headless `claude -p` whose starter closed is a session AND a leftover: its own memory goes in
        // leftoverBytes too, so the session's share (totalBytes - leftoverBytes) does not count it again.
        let procs = [p(10, 1, "claude", mb: 100, kind: .claudeCode),
                     p(11, 10, "node", mb: 300)]
        let report = ReportBuilder.build(procs: procs, now: Date(),
                                         leftovers: [leftover(10, mb: 100), leftover(11, mb: 300)])
        XCTAssertEqual(report.agents[0].totalBytes, 400 * 1_048_576)
        XCTAssertEqual(report.agents[0].leftoverBytes, 400 * 1_048_576)
        // Only the root a leftover: just its own memory.
        let rootOnly = ReportBuilder.build(procs: procs, now: Date(), leftovers: [leftover(10, mb: 100)])
        XCTAssertEqual(rootOnly.agents[0].leftoverBytes, 100 * 1_048_576)
    }

    func testSessionKnowsItsAgentChildrenAndRunningCommands() {
        // npm-installed Codex: a node wrapper (root) -> the native codex -> a command, an MCP server, a zombie.
        var zombie = p(15, 11, "defunct", start: 300, mb: 0)
        zombie.isZombie = true
        let procs = [p(10, 1, "node", start: 100, mb: 50, kind: .codex),
                     p(11, 10, "codex", start: 101, mb: 80, kind: .codex),
                     p(12, 11, "zsh", start: 200, mb: 5),
                     p(13, 11, "ctx-mcp", start: 150, mb: 5, kind: .mcp),
                     p(14, 11, "sleep", start: 260, mb: 1),
                     zombie]
        let session = ReportBuilder.build(procs: procs, now: Date()).agents[0]
        XCTAssertEqual(session.pid, 10)
        XCTAssertEqual(session.agentPids, [11])                 // the native child holds the log file
        XCTAssertEqual(session.commandChildren, 2)               // zsh and sleep: not the MCP server, not the zombie
        XCTAssertEqual(session.newestCommandChildStart, 260)
    }

    func testASessionWithoutAnyProcessBelowItHasNoNewestStart() {
        let procs = [p(10, 1, "codex", start: 100, mb: 50, kind: .codex)]
        let session = ReportBuilder.build(procs: procs, now: Date()).agents[0]
        XCTAssertEqual(session.commandChildren, 0)
        XCTAssertNil(session.newestCommandChildStart)
        XCTAssertEqual(session.agentPids, [])
        XCTAssertTrue(session.commandKeys.isEmpty)
    }

    func testAnMcpServerIsNotACommandButStillCountsForTheNewestStart() {
        // A test runner in a folder with "mcp" in its name is classified as an MCP server: the fallback
        // start time must not miss it. commandChildren (the count) still leaves it out.
        let procs = [p(10, 1, "codex", start: 100, mb: 50, kind: .codex),
                     p(13, 10, "ctx-mcp", start: 150, mb: 5, kind: .mcp)]
        let session = ReportBuilder.build(procs: procs, now: Date()).agents[0]
        XCTAssertEqual(session.commandChildren, 0)
        XCTAssertEqual(session.newestCommandChildStart, 150)
        XCTAssertEqual(session.commandKeys, [ProcKey(pid: 13, startSec: 150)])
        XCTAssertEqual(session.agentPids, [])
    }

    func testSessionCarriesCodexHome() {
        let procs = [p(10, 1, "codex", mb: 100, kind: .codex, codexHome: "/h/.codex-work")]
        XCTAssertEqual(ReportBuilder.build(procs: procs, now: Date()).agents[0].codexHome, "/h/.codex-work")
    }

    func testSessionStopTargetsBeyondTheCap() {
        var procs = [p(10, 1, "claude", start: 1, mb: 500, kind: .claudeCode)]
        for i in 0..<60 {
            procs.append(p(Int32(100 + i), 10, "tool", start: 2, mb: UInt64(i + 1)))
        }
        // One protected helper among the smallest: it must not become a stop target.
        procs.append(p(500, 10, "postgres", start: 2, mb: 0, path: "/opt/postgres"))
        let session = ReportBuilder.build(procs: procs, now: Date()).agents[0]
        XCTAssertEqual(session.members.count, ReportBuilder.memberCap)
        // 62 processes, 50 listed: the 11 smallest tools and the postgres helper are not.
        XCTAssertEqual(session.hiddenCount, 12)
        XCTAssertEqual(session.hiddenTargets.count, 11)
        XCTAssertFalse(session.hiddenTargets.contains { $0.pid == 500 })
        XCTAssertTrue(session.hiddenTargets.allSatisfy { $0.protectedReason == nil })
    }
}

final class CommandLineRedactionTests: XCTestCase {
    private func red(_ args: [String], agent: Bool = false) -> String {
        ProcessClassifier.redactedCommandLine(args: args, isAgent: agent)
    }

    func testPlainCommandsAreUntouched() {
        XCTAssertEqual(red(["node", "server.js", "--port", "3000"]), "node server.js --port 3000")
    }

    func testFlagValuesThatLookSecret() {
        XCTAssertEqual(red(["node", "server.js", "--token=abc123"]), "node server.js --token=•••")
        XCTAssertEqual(red(["tool", "--api-key", "abc123", "--verbose"]), "tool --api-key ••• --verbose")
        XCTAssertEqual(red(["tool", "--password", "hunter2"]), "tool --password •••")
        // A secret-looking switch that is followed by another flag has no value to hide.
        XCTAssertEqual(red(["tool", "--auth", "--verbose"]), "tool --auth --verbose")
    }

    func testEnvStyleArguments() {
        XCTAssertEqual(red(["env", "API_KEY=abc", "NODE_ENV=dev", "node"]), "env API_KEY=••• NODE_ENV=dev node")
    }

    func testUrlUserInfoAndAuthorizationHeaders() {
        XCTAssertEqual(red(["tool", "https://user:pw@example.com/x"]), "tool https://•••@example.com/x")
        XCTAssertEqual(red(["tool", "DATABASE_URL=postgres://u:p@db/app"]), "tool DATABASE_URL=postgres://•••@db/app")
        XCTAssertEqual(red(["curl", "-H", "Authorization: Bearer abc"]), "curl -H •••")
        // A URL without credentials is kept as is.
        XCTAssertEqual(red(["tool", "https://example.com/@user"]), "tool https://example.com/@user")
    }

    func testAgentPromptsAreMasked() {
        XCTAssertEqual(red(["claude", "-p", "fix the login bug", "--output-format", "json"], agent: true), "claude -p •••")
        XCTAssertEqual(red(["claude", "--print", "secret plan"], agent: true), "claude --print •••")
        XCTAssertEqual(red(["claude", "--print=secret plan"], agent: true), "claude --print=•••")
        XCTAssertEqual(red(["claude", "fix the login bug"], agent: true), "claude •••")
        XCTAssertEqual(red(["claude", "--model", "opus"], agent: true), "claude --model opus")
        // Not an agent: the same words are left alone.
        XCTAssertEqual(red(["tool", "-p", "8080"]), "tool -p 8080")
    }

    func testDisplayNameOfNativeClaudeInstall() {
        XCTAssertEqual(ProcessClassifier.displayName(name: "2.0.14", path: "/Users/me/.local/share/claude/versions/2.0.14"), "claude")
        XCTAssertEqual(ProcessClassifier.displayName(name: "node", path: "/usr/local/bin/node"), "node")
    }

    func testDisplayNameDoesNotChangeStopIdentity() {
        let info = ProcInfo(pid: 5, ppid: 1, startSec: 9, name: "2.0.14", path: "/x/claude/versions/2.0.14", footprint: 1,
                            cpuPercent: 0, kind: .claudeCode, command: "2.0.14", displayName: "claude")
        let member = ProcMember(pid: info.pid, ppid: 1, parentName: "launchd", startSec: 9, name: info.name,
                                shortCommand: "", footprint: 1, cpuPercent: 0, uptimeSeconds: 0, tag: .agent,
                                displayName: info.displayName)
        let target = StopTarget(member, detail: "Session")
        XCTAssertEqual(target.displayName, "claude")
        XCTAssertEqual(target.name, "2.0.14", "the identity check compares the kernel name")
        XCTAssertTrue(StopPlan.isSameProcess(target, current: ProcIdentity(startSec: 9, uid: 501, name: "2.0.14"), myUid: 501))
        XCTAssertFalse(StopPlan.isSameProcess(target, current: ProcIdentity(startSec: 9, uid: 501, name: "claude"), myUid: 501))
    }

    // MARK: - Argument bytes (KERN_PROCARGS2)

    /// The read as it was before the size probe: one call into a zero-filled `kern.argmax` buffer.
    private func argMaxRead(_ pid: pid_t) -> [UInt8]? {
        var maxMib: [Int32] = [CTL_KERN, KERN_ARGMAX]
        var argmax: Int32 = 0
        var length = MemoryLayout<Int32>.size
        guard sysctl(&maxMib, 2, &argmax, &length, nil, 0) == 0, argmax > 0 else { return nil }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = Int(argmax)
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 0 else { return nil }
        return Array(buffer.prefix(size))
    }

    func testRawArgsAreTheSameBytesAsAFullSizeRead() throws {
        let own = try XCTUnwrap(Libproc.rawArgs(getpid()))
        XCTAssertEqual(own, argMaxRead(getpid()))

        // A long command line (300 KB) in a child that stays alive while it is read.
        let long = String(repeating: "a", count: 300_000)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        // `read` is built into sh, so it waits on the open pipe without starting a child of its own.
        child.arguments = ["-c", "read line", "keel-args-test", long]
        let input = Pipe()
        child.standardInput = input
        try child.run()
        defer { child.terminate(); child.waitUntilExit() }
        // macOS's /bin/sh is a small launcher that execs the selected shell (same pid, new exec path): let that
        // happen first, so both reads below see the same process image. On a busy CI runner the exec can come
        // late, so the two reads are repeated (for up to 20 s) until they see the same, settled image.
        let pid = child.processIdentifier
        Thread.sleep(forTimeInterval: 0.5)
        var probed = Libproc.rawArgs(pid)
        var full = argMaxRead(pid)
        let deadline = Date().addingTimeInterval(20)
        while probed == nil || probed != full, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
            probed = Libproc.rawArgs(pid)
            full = argMaxRead(pid)
        }
        let bytes = try XCTUnwrap(probed)
        XCTAssertEqual(bytes, full)
        XCTAssertGreaterThan(bytes.count, 300_000)
        XCTAssertTrue(ProcArgsParser.parse(bytes: bytes)?.args.contains(long) ?? false)

        XCTAssertNil(Libproc.rawArgs(99_999_999), "no such process")
    }
}
