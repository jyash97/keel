// CodexAppServerTests.swift
// Unit tests for the Codex background service (`codex app-server`): the shared daemon a terminal `codex`
// starts by default, and the one the Codex desktop app and the IDE extensions start. It must never look
// like a session, never be part of one (stopping a session must not stop it), and never be offered as a
// leftover while anything uses it. Covers how a process is classified (positive and negative, the
// server / updater / lifecycle roles), `codex mcp-server`, where it is listed in the Memory report, the
// session tree that stops short of it, and when it is a leftover.
import XCTest
@testable import KeelCore

final class CodexAppServerClassificationTests: XCTestCase {
    private let home = "/Users/me"

    private func classify(_ name: String, _ path: String, _ args: [String]) -> ProcKind {
        ProcessClassifier.classify(name: name, path: path, args: args)
    }

    func testAppServerArgumentMakesItTheAppServer() {
        let path = home + "/.codex/packages/standalone/releases/0.50.0/codex"
        XCTAssertEqual(classify("codex", path, ["codex", "app-server"]), .codexAppServer)
        XCTAssertEqual(classify("codex", "/opt/homebrew/bin/codex", ["codex", "app-server", "--listen", "stdio://"]),
                       .codexAppServer)
        // The npm install runs the CLI through node.
        XCTAssertEqual(classify("node", "/usr/local/bin/node",
                                ["node", "/usr/lib/node_modules/@openai/codex/bin/codex.js", "app-server"]),
                       .codexAppServer)
    }

    func testAppServerBinaryUnderThePackagesFolderIsTheAppServer() {
        // The folder in the screenshot: the path itself says "app-server", with no argument.
        let path = home + "/.codex/packages/app-server-0.50.0/codex"
        XCTAssertEqual(classify("codex", path, ["codex"]), .codexAppServer)
        // The packages folder alone says nothing (see the next test), and neither does "app-server" alone.
        XCTAssertEqual(classify("codex", "/opt/app-server-tools/codex", ["codex"]), .codex)
    }

    func testStandaloneCliUnderThePackagesFolderIsStillASession() {
        // ~/.codex/packages/standalone is where the standalone CLI installs itself: a session, not a service.
        let path = home + "/.codex/packages/standalone/releases/0.50.0/codex"
        XCTAssertEqual(classify("codex", path, ["codex"]), .codex)
        XCTAssertEqual(classify("codex", path, ["codex", "resume"]), .codex)
        XCTAssertEqual(classify("codex", path, ["codex", "exec", "fix the build"]), .codex)
    }

    func testOrdinarySessionsAreStillSessions() {
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex"]), .codex)
        XCTAssertEqual(classify("node", "/usr/bin/node", ["node", "/x/@openai/codex/bin/codex.js"]), .codex)
        // A prompt that happens to say "app-server" is not a mode: only the first words count.
        let prompt = ["codex", "--model", "o3", "--profile", "x", "--sandbox", "read-only", "--cd", "/a",
                      "explain why the app-server restarts"]
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", prompt), .codex)
    }

    func testCodexMcpServerIsAnMcpServer() {
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "mcp-server"]), .mcp)
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "mcp"]), .mcp)
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "--verbose", "mcp", "serve"]), .mcp)
        XCTAssertEqual(classify("node", "/usr/bin/node",
                                ["node", "/x/@openai/codex/bin/codex.js", "mcp-server"]), .mcp)
        // Neither is an agent session.
        XCTAssertFalse(ProcKind.mcp.isAgent)
    }

    func testCodexMcpServerHasAPlainLabel() {
        XCTAssertEqual(ProcessClassifier.shortCommand(name: "codex", args: ["codex", "mcp-server"]), "Codex MCP server")
        XCTAssertEqual(ProcessClassifier.shortCommand(name: "codex", args: ["codex", "mcp"]), "Codex MCP server")
        // Other MCP servers keep the package name.
        XCTAssertEqual(ProcessClassifier.shortCommand(name: "node", args: ["node", "@upstash/context7-mcp@latest"]),
                       "context7-mcp")
    }

    func testOtherMcpWordsDoNotMakeACodexMcpServer() {
        // `codex` as a session with "mcp" only inside a later argument stays a session.
        let args = ["codex", "--model", "o3", "describe the mcp setup"]
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", args), .codex)
    }

    func testTheAppServerIsNotAnAgent() {
        XCTAssertFalse(ProcKind.codexAppServer.isAgent)
        XCTAssertTrue(ProcKind.codex.isAgent)
        XCTAssertEqual(ProcKind.codexAppServer.label, "Codex helper")
    }

    func testMcpSubcommandsAreNotMcpServers() {
        // `codex mcp list` / `add` / `remove` manage the configuration and end at once.
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "mcp", "list"]), .codex)
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "mcp", "add", "x"]), .codex)
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "mcp", "remove", "x"]), .codex)
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "mcp", "serve"]), .mcp)
    }

    func testTheThreeRolesOfTheService() {
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: ["codex", "app-server", "--listen", "unix://"]), .server)
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: ["codex", "app-server"]), .server)
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: ["codex", "app-server", "daemon", "pid-update-loop"]),
                       .updater)
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: ["codex", "app-server", "daemon", "start"]), .lifecycle)
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: ["codex", "app-server", "daemon", "stop"]), .lifecycle)
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: ["codex", "app-server", "daemon", "version"]), .lifecycle)
        // The updater and the lifecycle commands are part of the service too.
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "app-server", "daemon", "pid-update-loop"]),
                       .codexAppServer)
        XCTAssertEqual(classify("codex", "/usr/local/bin/codex", ["codex", "app-server", "daemon", "stop"]),
                       .codexAppServer)
    }

    func testRemoteControlIsRecognised() {
        XCTAssertTrue(ProcessClassifier.codexRemoteControl(args: ["codex", "app-server", "--remote-control"]))
        XCTAssertFalse(ProcessClassifier.codexRemoteControl(args: ["codex", "app-server", "--listen", "unix://"]))
    }

    func testResumeAndForkNameTheirConversation() {
        let id = "0199A213-81C0-7800-8AA1-BBAB2A035A53"
        XCTAssertEqual(ProcessClassifier.codexResumeId(args: ["codex", "resume", id]),
                       "0199a213-81c0-7800-8aa1-bbab2a035a53")
        XCTAssertEqual(ProcessClassifier.codexResumeId(args: ["codex", "--model", "o3", "fork", id]),
                       "0199a213-81c0-7800-8aa1-bbab2a035a53")
        XCTAssertNil(ProcessClassifier.codexResumeId(args: ["codex", "resume", "--last"]))
        XCTAssertNil(ProcessClassifier.codexResumeId(args: ["codex", "resume"]))
        XCTAssertNil(ProcessClassifier.codexResumeId(args: ["codex", "fix the build", id]))
        XCTAssertNil(ProcessClassifier.codexResumeId(args: ["codex", "resume", "not-an-id"]))
    }

    // MARK: Which server is the terminal daemon, and the servers apps ship

    func testCursorsCodexExtensionServerIsAServiceButNotTheDaemon() {
        // Codex for Cursor / VS Code starts its own server over stdio for the extension's chats.
        let path = home + "/.cursor/extensions/openai.chatgpt-0.4.46-darwin-arm64/bin/macos-aarch64/codex"
        let args = [path, "app-server", "--analytics-default-enabled"]
        XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: "codex", path: path))
        XCTAssertEqual(classify("codex", path, args), .codexAppServer)
        XCTAssertEqual(ProcessClassifier.codexServiceRole(args: args), .server)
        XCTAssertFalse(ProcessClassifier.codexListensUnix(args: args))
        XCTAssertFalse(ProcessClassifier.codexListensUnix(args: ["codex", "app-server", "--listen", "stdio://"]))
    }

    func testTheTerminalDaemonListensOnAUnixSocket() {
        let sock = "unix://" + home + "/.codex/app-server.sock"
        XCTAssertTrue(ProcessClassifier.codexListensUnix(args: ["codex", "app-server", "--listen", sock]))
        XCTAssertTrue(ProcessClassifier.codexListensUnix(args: ["codex", "app-server", "--listen=" + sock]))
        XCTAssertTrue(ProcessClassifier.codexListensUnix(args: ["codex", "app-server", "--listen", "unix://"]))
        // `--listen` as the last word, or a prompt that mentions a socket, is not a daemon.
        XCTAssertFalse(ProcessClassifier.codexListensUnix(args: ["codex", "app-server", "--listen"]))
        XCTAssertFalse(ProcessClassifier.codexListensUnix(args: ["codex", "explain unix:// sockets"]))
    }

    func testTheCodexAndChatGPTAppsOwnServerIsAService() {
        for app in ["Codex", "ChatGPT"] {
            let path = "/Applications/\(app).app/Contents/Resources/codex"
            XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: "codex", path: path), app)
            XCTAssertTrue(ProcessClassifier.isBundledCodex(name: "codex", path: path), app)
            XCTAssertEqual(classify("codex", path, [path, "app-server", "--analytics-default-enabled"]),
                           .codexAppServer, app)
            XCTAssertFalse(ProcessClassifier.codexListensUnix(args: [path, "app-server"]), app)
            // Anything else the bundled program runs stays part of the app, and nothing in a bundle is a session.
            XCTAssertEqual(classify("codex", path, [path, "login", "status"]), .other, app)
            XCTAssertEqual(classify("codex", path, [path]), .other, app)
        }
    }

    func testOtherProgramsInsideAnAppAreStillLeftAlone() {
        let cursor = "/Applications/Cursor.app/Contents/MacOS/Cursor"
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "Cursor", path: cursor))
        XCTAssertEqual(classify("Cursor", cursor, []), .other)
        // A `codex` in a bundle but outside Contents/Resources is not read.
        let helper = "/Applications/Codex.app/Contents/MacOS/codex"
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "codex", path: helper))
        XCTAssertEqual(classify("codex", helper, ["codex", "app-server"]), .other)
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "node", path: "/Applications/Cursor.app/Contents/Resources/node"))
    }
}

final class CodexAppServerReportTests: XCTestCase {
    private func p(_ pid: Int32, _ ppid: Int32, _ name: String, path: String, kind: ProcKind, mb: UInt64,
                   start: UInt64 = 1, role: CodexServiceRole? = nil, home: String? = nil) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: start, name: name, path: path, footprint: mb * 1_048_576,
                 cpuPercent: 0, kind: kind, command: name, codexHome: home, codexServiceRole: role)
    }

    private let server = "/Users/me/.codex/packages/standalone/releases/0.50.0/codex"
    private let codexApp = "/Applications/Codex.app/Contents/MacOS/Codex"
    private let terminal = "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"

    func testItIsNeverASession() {
        let procs = [p(10, 1, "codex", path: server, kind: .codexAppServer, mb: 300)]
        let report = ReportBuilder.build(procs: procs, now: Date())
        XCTAssertTrue(report.agents.isEmpty)
    }

    func testUnderTheCodexAppItJoinsTheCodexGroup() {
        let procs = [p(5, 1, "Codex", path: codexApp, kind: .other, mb: 200),
                     p(10, 5, "codex", path: server, kind: .codexAppServer, mb: 300)]
        let report = ReportBuilder.build(procs: procs, now: Date())
        XCTAssertTrue(report.agents.isEmpty)
        let group = report.aiApps.first { $0.name == "Codex" }
        XCTAssertEqual(group?.processCount, 2)
        XCTAssertEqual(group?.bundlePath, "/Applications/Codex.app")
        // It is listed as a helper of the app, not as the app itself.
        let member = group?.members.first { $0.pid == 10 }
        XCTAssertNotNil(member)
        XCTAssertEqual(member?.tag, .helper)
        XCTAssertFalse(report.aiApps.contains { $0.name == ReportBuilder.codexServiceGroup })
        XCTAssertFalse(report.otherApps.contains { $0.name == ReportBuilder.codexServiceGroup })
    }

    func testWithoutTheCodexAppItHasARowOfItsOwn() {
        let procs = [p(10, 1, "codex", path: server, kind: .codexAppServer, mb: 300)]
        let report = ReportBuilder.build(procs: procs, now: Date())
        XCTAssertEqual(ReportBuilder.codexServiceGroup, "Codex helper")
        let row = report.aiApps.first { $0.name == ReportBuilder.codexServiceGroup }
        XCTAssertNotNil(row)
        XCTAssertEqual(row?.processCount, 1)
        XCTAssertFalse(report.aiApps.contains { $0.name == "Codex" })
        // It is carried under AI apps, so the top-5 rule of the other apps can never hide it.
        XCTAssertFalse(report.otherApps.contains { $0.name == ReportBuilder.codexServiceGroup })
        // The row has no app bundle (nothing to open or quit).
        XCTAssertNil(row?.bundlePath)
    }

    func testASessionWithTheServerBesideItKeepsOneSession() {
        let procs = [p(20, 1, "codex", path: "/usr/local/bin/codex", kind: .codex, mb: 150),
                     p(10, 1, "codex", path: server, kind: .codexAppServer, mb: 300)]
        let report = ReportBuilder.build(procs: procs, now: Date())
        XCTAssertEqual(report.agents.map { $0.pid }, [20])
    }

    /// The first terminal `codex` starts the shared daemon, so the daemon is that session's child. The
    /// session must not contain it, nor anything the daemon started for any session.
    private func sessionWithDaemon() -> [ProcInfo] {
        [p(2, 1, "Terminal", path: terminal, kind: .other, mb: 100),
         p(20, 2, "codex", path: "/usr/local/bin/codex", kind: .codex, mb: 150, start: 100),
         p(21, 20, "rg", path: "/usr/bin/rg", kind: .other, mb: 10, start: 200),
         p(10, 20, "codex", path: server, kind: .codexAppServer, mb: 300, start: 110, role: .server),
         p(11, 10, "context7-mcp", path: "/usr/bin/node", kind: .mcp, mb: 50, start: 120),
         p(12, 10, "sleep", path: "/bin/sleep", kind: .other, mb: 5, start: 210),
         p(13, 1, "codex", path: server, kind: .codexAppServer, mb: 20, start: 115, role: .updater),
         p(14, 1, "codex", path: server, kind: .codexAppServer, mb: 8, start: 300, role: .lifecycle)]
    }

    func testTheSessionStopsShortOfTheDaemon() {
        let report = ReportBuilder.build(procs: sessionWithDaemon(), now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(report.agents.count, 1)
        let agent = report.agents[0]
        // Only the session's own process and its own command: neither the daemon nor what it started.
        XCTAssertEqual(Set(agent.members.map { $0.pid }), [20, 21])
        XCTAssertTrue(agent.hiddenTargets.isEmpty)
        XCTAssertTrue(agent.mcpChildren.isEmpty)
        XCTAssertEqual(agent.totalBytes, (150 + 10) * 1_048_576)
        XCTAssertEqual(agent.commandChildren, 1)
        XCTAssertEqual(agent.commandKeys, [ProcKey(pid: 21, startSec: 200)])
        XCTAssertEqual(agent.newestCommandChildStart, 200)
    }

    func testTheDaemonIsReportedAsAServiceWithItsOwnProcesses() {
        let report = ReportBuilder.build(procs: sessionWithDaemon(), now: Date(timeIntervalSince1970: 1_000),
                                         codexServiceThreads: [10: 2])
        XCTAssertEqual(report.codexServices.count, 1)
        let service = report.codexServices[0]
        XCTAssertEqual(service.pid, 10)
        XCTAssertEqual(service.childCount, 2)
        XCTAssertEqual(service.mcpCount, 1)
        XCTAssertEqual(service.openThreads, 2)
        XCTAssertEqual(service.bytes, (300 + 20 + 50 + 5) * 1_048_576)
        XCTAssertEqual(service.commandKeys, [ProcKey(pid: 11, startSec: 120), ProcKey(pid: 12, startSec: 210)])
        XCTAssertFalse(service.inUse)
    }

    func testTheServiceRowListsTheDaemonItsChildrenAndTheUpdaterButNotTheShortCommands() {
        let report = ReportBuilder.build(procs: sessionWithDaemon(), now: Date(timeIntervalSince1970: 1_000))
        let row = report.aiApps.first { $0.name == ReportBuilder.codexServiceGroup }
        XCTAssertNotNil(row)
        XCTAssertEqual(Set(row?.members.map { $0.pid } ?? []), [10, 11, 12, 13])
        XCTAssertFalse(report.otherApps.contains { $0.members.contains { $0.pid == 14 } })
        XCTAssertFalse(report.aiApps.contains { $0.members.contains { $0.pid == 14 } })
    }

    func testAServiceInUseIsListedButProtected() {
        let report = ReportBuilder.build(procs: sessionWithDaemon(), now: Date(timeIntervalSince1970: 1_000),
                                         inUseCodexService: [10, 13])
        XCTAssertTrue(report.codexServices[0].inUse)
        let row = report.aiApps.first { $0.name == ReportBuilder.codexServiceGroup }
        let daemon = row?.members.first { $0.pid == 10 }
        XCTAssertEqual(daemon?.protectedReason, LeftoverGuards.codexServiceInUse)
        XCTAssertEqual(daemon?.isSelectable, false)
        XCTAssertEqual(row?.members.first { $0.pid == 13 }?.isSelectable, false)
    }

    func testTwoServicesWithDifferentHomesKeepTheirOwnUpdater() {
        let procs = [p(10, 1, "codex", path: server, kind: .codexAppServer, mb: 300, start: 100, role: .server, home: "/h/a"),
                     p(11, 1, "codex", path: server, kind: .codexAppServer, mb: 20, start: 101, role: .updater, home: "/h/a"),
                     p(30, 1, "codex", path: server, kind: .codexAppServer, mb: 400, start: 102, role: .server, home: "/h/b"),
                     p(31, 1, "codex", path: server, kind: .codexAppServer, mb: 30, start: 103, role: .updater, home: "/h/b")]
        let report = ReportBuilder.build(procs: procs, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(report.codexServices.map { $0.pid }, [10, 30])
        XCTAssertEqual(report.codexServices[0].bytes, 320 * 1_048_576)
        XCTAssertEqual(report.codexServices[1].bytes, 430 * 1_048_576)
    }

    func testAnAgentTreeKeepsItsOwnCommandsWhenNoDaemonIsBelow() {
        // Codex started with --no-daemon: nothing to cut, the commands are the session's.
        let procs = [p(20, 1, "codex", path: "/usr/local/bin/codex", kind: .codex, mb: 150, start: 100),
                     p(21, 20, "rg", path: "/usr/bin/rg", kind: .other, mb: 10, start: 200),
                     p(22, 20, "context7-mcp", path: "/usr/bin/node", kind: .mcp, mb: 50, start: 150)]
        let report = ReportBuilder.build(procs: procs, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(Set(report.agents[0].members.map { $0.pid }), [20, 21, 22])
        XCTAssertEqual(report.agents[0].commandKeys.count, 2)
        // The newest start of anything alive below the root that is not an agent: the MCP server counts too.
        XCTAssertEqual(report.agents[0].newestCommandChildStart, 200)
        XCTAssertTrue(report.codexServices.isEmpty)
    }

    func testTheDaemonFlagReachesTheService() {
        var daemon = p(10, 1, "codex", path: server, kind: .codexAppServer, mb: 300, start: 100, role: .server)
        daemon.codexListensUnix = true
        let ext = p(30, 1, "codex", path: "/Users/me/.cursor/extensions/openai.chatgpt-1/bin/macos-aarch64/codex",
                    kind: .codexAppServer, mb: 200, start: 50, role: .server)
        let report = ReportBuilder.build(procs: [daemon, ext], now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(report.codexServices.map { $0.pid }, [30, 10])
        XCTAssertEqual(report.codexServices.map { $0.isDaemon }, [false, true])
    }

    func testAnAppsOwnServerStaysInTheAppsGroupAndIsAService() {
        // The Codex app's and the ChatGPT app's bundled `codex app-server` are listed with their app, as before they
        // were seen as Codex servers, and are now also Codex services (their CODEX_HOME and chats count).
        for app in ["Codex", "ChatGPT"] {
            let main = p(5, 1, app, path: "/Applications/\(app).app/Contents/MacOS/\(app)", kind: .other, mb: 200)
            let bundled = p(10, 5, "codex", path: "/Applications/\(app).app/Contents/Resources/codex",
                            kind: .codexAppServer, mb: 300, role: .server, home: "/Users/me/.codex")
            let report = ReportBuilder.build(procs: [main, bundled], now: Date(timeIntervalSince1970: 1_000))
            let group = report.aiApps.first { $0.name == app }
            XCTAssertEqual(group?.processCount, 2, app)
            XCTAssertEqual(group?.bundlePath, "/Applications/\(app).app", app)
            XCTAssertEqual(group?.members.first { $0.pid == 10 }?.tag, .helper, app)
            XCTAssertFalse(report.aiApps.contains { $0.name == ReportBuilder.codexServiceGroup }, app)
            XCTAssertEqual(report.codexServices.map { $0.pid }, [10], app)
            XCTAssertEqual(report.codexServices.first?.codexHome, "/Users/me/.codex", app)
            XCTAssertEqual(report.codexServices.first?.isDaemon, false, app)
        }
    }
}

final class CodexAppServerLeftoverTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private let hour: TimeInterval = 3_600

    private func server(_ pid: Int32 = 10, ppid: Int32 = 1, remote: Bool = false) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: 1_000, name: "codex",
                 path: "/Users/me/.codex/packages/standalone/releases/0.50.0/codex",
                 footprint: 300 * 1_048_576, cpuPercent: 0, kind: .codexAppServer, command: "codex",
                 commandLine: "codex app-server", leftoverKind: LeftoverClassifier.codexAppServer,
                 cpuNanos: 5_000_000_000, codexServiceRole: .server, codexRemoteControl: remote)
    }

    private func updater(_ pid: Int32 = 11) -> ProcInfo {
        ProcInfo(pid: pid, ppid: 1, startSec: 1_001, name: "codex",
                 path: "/Users/me/.codex/packages/standalone/releases/0.50.0/codex",
                 footprint: 20 * 1_048_576, cpuPercent: 0, kind: .codexAppServer, command: "codex",
                 commandLine: "codex app-server daemon pid-update-loop",
                 leftoverKind: LeftoverClassifier.codexAppServer, cpuNanos: 1_000_000_000,
                 codexServiceRole: .updater)
    }

    private func app(_ pid: Int32, _ name: String, path: String) -> ProcInfo {
        ProcInfo(pid: pid, ppid: 1, startSec: 900, name: name, path: path, footprint: 200 * 1_048_576,
                 cpuPercent: 1, kind: .other, command: name, cpuNanos: 9_000_000_000)
    }

    private func session(_ pid: Int32 = 20) -> ProcInfo {
        ProcInfo(pid: pid, ppid: 1, startSec: 950, name: "codex", path: "/usr/local/bin/codex",
                 footprint: 150 * 1_048_576, cpuPercent: 0, kind: .codex, command: "codex",
                 cpuNanos: 2_000_000_000)
    }

    private func run(_ engine: inout LeftoverEngine, _ procs: [ProcInfo], at offset: TimeInterval,
                     threads: [Int32: Int] = [:]) -> [Leftover] {
        engine.update(procs: procs, sockets: [:], idleThreshold: hour, ownPid: 999,
                      now: t0.addingTimeInterval(offset), codexServiceThreads: threads)
    }

    func testKindLabel() {
        XCTAssertEqual(LeftoverClassifier.codexAppServer, "Codex helper")
        XCTAssertEqual(LeftoverClassifier.kind(name: "codex", path: "/x/codex", commandLine: "codex app-server",
                                               kind: .codexAppServer), "Codex helper")
        // A normal Codex session is not a candidate at all.
        XCTAssertNil(LeftoverClassifier.kind(name: "codex", path: "/x/codex", commandLine: "codex", kind: .codex))
        XCTAssertEqual(LeftoverClassifier.reasonNote(kindLabel: LeftoverClassifier.codexAppServer),
                       "Codex starts it again when needed")
    }

    func testItIsALeftoverOnlyWhenNothingUsesIt() {
        var engine = LeftoverEngine()
        _ = run(&engine, [server()], at: 0)
        // Not before it has been unused for the whole threshold.
        XCTAssertTrue(run(&engine, [server()], at: hour / 2).isEmpty)
        let result = run(&engine, [server()], at: 2 * hour)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].kindLabel, "Codex helper")
        XCTAssertTrue(result[0].isIdle)
        XCTAssertTrue(result[0].reasonText.hasPrefix("No Codex session, app or editor is using it"))
        XCTAssertFalse(engine.inUseCodexService.contains(10))
    }

    func testARunningCodexSessionMeansInUse() {
        // The common case: a terminal `codex` is open and the daemon's parent is launchd (or the first
        // terminal). The daemon is never a leftover, however long it has been quiet.
        var engine = LeftoverEngine()
        _ = run(&engine, [session(), server()], at: 0)
        XCTAssertTrue(run(&engine, [session(), server()], at: 5 * hour).isEmpty)
        XCTAssertTrue(engine.inUseCodexService.contains(10))
    }

    func testTheClockStartsOnlyWhenTheLastSessionIsGone() {
        var engine = LeftoverEngine()
        _ = run(&engine, [session(), server()], at: 0)
        _ = run(&engine, [session(), server()], at: 5 * hour)
        // The session ends: the service is unused from now, not from when it started.
        XCTAssertTrue(run(&engine, [server()], at: 5 * hour + 60).isEmpty)
        XCTAssertTrue(run(&engine, [server()], at: 5 * hour + 120).isEmpty)
        XCTAssertEqual(run(&engine, [server()], at: 6 * hour + 120).count, 1)
    }

    func testTheCodexAppRunningMeansNotALeftover() {
        var engine = LeftoverEngine()
        let codex = app(5, "Codex", path: "/Applications/Codex.app/Contents/MacOS/Codex")
        _ = run(&engine, [codex, server(10, ppid: 5)], at: 0)
        XCTAssertTrue(run(&engine, [codex, server(10, ppid: 5)], at: 3 * hour).isEmpty)
        // Orphaned (parent launchd) but the app still runs: still in use.
        XCTAssertTrue(run(&engine, [codex, server()], at: 4 * hour).isEmpty)
    }

    func testAnEditorRunningMeansNotALeftover() {
        for (name, path) in [("Code", "/Applications/Visual Studio Code.app/Contents/MacOS/Code"),
                             ("Cursor", "/Applications/Cursor.app/Contents/MacOS/Cursor"),
                             ("ChatGPT", "/Applications/ChatGPT.app/Contents/MacOS/ChatGPT"),
                             ("Visual Studio Code - Insiders",
                              "/Applications/Visual Studio Code - Insiders.app/Contents/MacOS/Electron")] {
            var engine = LeftoverEngine()
            let editor = app(6, name, path: path)
            _ = run(&engine, [editor, server()], at: 0)
            XCTAssertTrue(run(&engine, [editor, server()], at: 3 * hour).isEmpty, name)
        }
    }

    func testALiveParentThatIsNotLaunchdMeansInUse() {
        var engine = LeftoverEngine()
        let shell = ProcInfo(pid: 7, ppid: 1, startSec: 800, name: "zsh", path: "/bin/zsh", footprint: 5 * 1_048_576,
                             cpuPercent: 0, kind: .other, command: "zsh", cpuNanos: 1)
        _ = run(&engine, [shell, server(10, ppid: 7)], at: 0)
        XCTAssertTrue(run(&engine, [shell, server(10, ppid: 7)], at: 4 * hour).isEmpty)
        XCTAssertTrue(engine.inUseCodexService.contains(10))
    }

    func testAnOpenConversationMeansInUse() {
        var engine = LeftoverEngine()
        // Codex keeps a conversation loaded after its terminal is gone, and a turn may still run.
        _ = run(&engine, [server()], at: 0, threads: [10: 1])
        XCTAssertTrue(run(&engine, [server()], at: 4 * hour, threads: [10: 1]).isEmpty)
        XCTAssertTrue(engine.inUseCodexService.contains(10))
        // Once it lets go, the clock starts again; it does not count the time the thread was open.
        XCTAssertTrue(run(&engine, [server()], at: 4 * hour + 60, threads: [10: 0]).isEmpty)
        XCTAssertEqual(run(&engine, [server()], at: 5 * hour + 120, threads: [10: 0]).count, 1)
    }

    func testRemoteControlMeansAlwaysInUse() {
        var engine = LeftoverEngine()
        _ = run(&engine, [server(remote: true)], at: 0)
        XCTAssertTrue(run(&engine, [server(remote: true)], at: 10 * hour).isEmpty)
        XCTAssertTrue(engine.inUseCodexService.contains(10))
    }

    func testTheUpdaterIsNeverALeftoverAndFollowsItsServer() {
        var engine = LeftoverEngine()
        _ = run(&engine, [session(), server(), updater()], at: 0)
        XCTAssertTrue(run(&engine, [session(), server(), updater()], at: 5 * hour).isEmpty)
        XCTAssertEqual(engine.inUseCodexService, [10, 11])
        // Nothing uses the service any more: the server is offered, the updater is not.
        var again = LeftoverEngine()
        _ = run(&again, [server(), updater()], at: 0)
        let result = run(&again, [server(), updater()], at: 2 * hour)
        XCTAssertEqual(result.map { $0.pid }, [10])
    }

    func testBusyServerIsNotOfferedYet() {
        var engine = LeftoverEngine()
        var busy = server()
        _ = run(&engine, [busy], at: 0)
        busy.cpuNanos += 4_000_000_000
        // Unused for the whole threshold, but it used CPU a moment ago: not offered yet.
        XCTAssertTrue(run(&engine, [busy], at: 2 * hour).isEmpty)
    }

    func testWhatTheServiceStartedHasNoSessionToExit() {
        // The daemon is the first session's child, so the commands it runs for ANY session used to look
        // like they belonged to that session. When that session ends they must not become "Codex exited".
        let command = ProcInfo(pid: 12, ppid: 10, startSec: 1_100, name: "node", path: "/usr/bin/node",
                               footprint: 80 * 1_048_576, cpuPercent: 0, kind: .other, command: "node",
                               commandLine: "node server.js", leftoverKind: "Dev server", cpuNanos: 3)
        var engine = LeftoverEngine()
        let first = ProcInfo(pid: 20, ppid: 1, startSec: 950, name: "codex", path: "/usr/local/bin/codex",
                             footprint: 150 * 1_048_576, cpuPercent: 0, kind: .codex, command: "codex", cpuNanos: 2)
        _ = run(&engine, [first, server(10, ppid: 20), command], at: 0)
        let result = run(&engine, [server(), command], at: 60)
        XCTAssertFalse(result.contains { $0.pid == 12 })
    }

    func testAbandonReasonText() {
        let text = LeftoverReason.text(abandon: .codexServiceUnused, idleSeconds: 3_600)
        XCTAssertTrue(text.hasPrefix("No Codex session, app or editor is using it"))
    }
}
