// CodexServiceTreeTests.swift
// Unit tests for the explanation of what runs inside the Codex background service group
// (tree grouping, kind words, ports, "Started by", idle and stuck rules, the idle list and the stricter
// bulk-stop list, service-owned helpers) and for QuitRules (which apps may get a Quit button, which
// process is the main app).
import XCTest
@testable import KeelCore

private let mb: UInt64 = 1_048_576
private let gb: UInt64 = 1_073_741_824
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

/// A process. `leftover` is the classifier label, as the scanner would have set it.
private func proc(_ pid: Int32, _ ppid: Int32, _ name: String = "node", megabytes: UInt64 = 10, start: UInt64 = 1_000,
                  kind: ProcKind = .other, leftover: String? = nil, cpu: Double = 0,
                  nanos: UInt64 = 5_000_000_000) -> ProcInfo {
    ProcInfo(pid: pid, ppid: ppid, startSec: start, name: name, path: "/usr/local/bin/" + name,
             footprint: megabytes * mb, cpuPercent: cpu, kind: kind, command: name, leftoverKind: leftover,
             cpuNanos: nanos)
}

private func service(_ pid: Int32 = 10, megabytes: UInt64 = 300) -> ProcInfo {
    ProcInfo(pid: pid, ppid: 1, startSec: 100, name: "codex", path: "/Users/me/.codex/packages/standalone/releases/0.50.0/codex",
             footprint: megabytes * mb, cpuPercent: 0, kind: .codexAppServer, command: "codex",
             codexServiceRole: .server)
}

/// The service with: a dev server (npm 20 -> node 21 -> next-server 22), an install (30) and an MCP server (40).
private func fixture() -> [ProcInfo] {
    return [
        service(),
        proc(20, 10, "node", megabytes: 27, start: 1_000, leftover: LeftoverClassifier.devServer),
        proc(21, 20, "node", megabytes: 33, start: 1_001, leftover: LeftoverClassifier.nodeScript),
        proc(22, 21, "next-server (v16.3.8)", megabytes: 3_300, start: 1_002, leftover: LeftoverClassifier.devServer),
        proc(30, 10, "node", megabytes: 96, start: 900, leftover: LeftoverClassifier.packageInstall),
        proc(40, 10, "codex-code-mcp", megabytes: 54, start: 800, kind: .mcp, leftover: LeftoverClassifier.mcpServer)
    ]
}

private func trees(_ procs: [ProcInfo], activity: [ProcKey: ProcessActivity] = [:],
                   ports: [ProcKey: UInt16] = [:]) -> [CommandTree] {
    let report = ReportBuilder.build(procs: procs, now: t0, ownPid: 99999, inUseCodexService: [10],
                                     activity: activity, ports: ports)
    for usage in report.aiApps where usage.name == ReportBuilder.codexServiceGroup {
        return usage.trees
    }
    return []
}

private func key(_ pid: Int32, _ procs: [ProcInfo]) -> ProcKey {
    for p in procs where p.pid == pid { return p.key }
    return ProcKey(pid: pid, startSec: 0)
}

/// Activity for every process below the service: idle for `seconds` (nil: no clock for the process).
private func idleAll(_ procs: [ProcInfo], seconds: Int, except: [Int32: Int] = [:]) -> [ProcKey: ProcessActivity] {
    var out: [ProcKey: ProcessActivity] = [:]
    for p in procs where p.pid != 10 {
        out[p.key] = ProcessActivity(idleSeconds: except[p.pid] ?? seconds)
    }
    return out
}

// MARK: - Grouping

final class CodexServiceTreeGroupingTests: XCTestCase {
    func testOneTreePerDirectChildOfTheService() {
        let list = trees(fixture())
        XCTAssertEqual(list.count, 3)
        // Oldest root first: the MCP server (800), the install (900), then the dev server (1000).
        XCTAssertEqual(list.map { $0.rootPid }, [40, 30, 20])
        let dev = list[2]
        XCTAssertEqual(dev.processCount, 3)
        XCTAssertEqual(Set(dev.processPids), [20, 21, 22])
        XCTAssertEqual(dev.bytes, (27 + 33 + 3_300) * mb)
        XCTAssertEqual(dev.servicePid, 10)
    }

    func testTheServiceItselfIsNotInATree() {
        let list = trees(fixture())
        for tree in list { XCTAssertFalse(tree.processPids.contains(10)) }
    }

    func testOrderDoesNotDependOnSizeOrInputOrder() {
        let a = trees(fixture())
        let b = trees(Array(fixture().reversed()))
        XCTAssertEqual(a.map { $0.rootPid }, b.map { $0.rootPid })
    }

    func testSameStartTimeFallsBackToPid() {
        let procs = [service(),
                     proc(51, 10, "node", start: 1_000, leftover: LeftoverClassifier.nodeScript),
                     proc(50, 10, "node", start: 1_000, leftover: LeftoverClassifier.nodeScript)]
        XCTAssertEqual(trees(procs).map { $0.rootPid }, [50, 51])
    }

    func testAGrandchildBelongsToTheTreeOfItsRoot() {
        let procs = [service(), proc(20, 10, "sh"), proc(21, 20, "node"), proc(22, 21, "node")]
        let list = trees(procs)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(Set(list[0].processPids), [20, 21, 22])
    }

    func testOnlyTheServiceGroupHasTrees() {
        let report = ReportBuilder.build(procs: fixture() + [proc(70, 1, "node", megabytes: 20)], now: t0)
        for usage in report.aiApps + report.otherApps where usage.name != ReportBuilder.codexServiceGroup {
            XCTAssertTrue(usage.trees.isEmpty)
        }
    }

    func testViewIdNamesPidAndStart() {
        let list = trees(fixture())
        XCTAssertEqual(list[2].viewId, "tree:20:1000")
    }
}

// MARK: - Kind words

final class CodexServiceKindWordTests: XCTestCase {
    func testTreeKinds() {
        let list = trees(fixture())
        XCTAssertEqual(list[0].kindLabel, LeftoverClassifier.mcpServer)
        XCTAssertEqual(list[0].kindWord, "MCP server")
        XCTAssertTrue(list[0].isMcp)
        XCTAssertEqual(list[1].kindLabel, LeftoverClassifier.packageInstall)
        XCTAssertEqual(list[1].kindWord, "Package install")
        XCTAssertFalse(list[1].isMcp)
        XCTAssertEqual(list[2].kindLabel, LeftoverClassifier.devServer)
        XCTAssertEqual(list[2].kindWord, "Dev server")
    }

    func testAStrongerKindBeatsTheNpmThatStartedIt() {
        // The npm root alone would be a Node script; the next-server below makes the tree a dev server.
        let procs = [service(),
                     proc(20, 10, "node", leftover: LeftoverClassifier.nodeScript),
                     proc(22, 20, "next-server", leftover: LeftoverClassifier.devServer)]
        XCTAssertEqual(trees(procs)[0].kindLabel, LeftoverClassifier.devServer)
    }

    func testAProcessWithNoKindGetsTheWordCommand() {
        let procs = [service(), proc(20, 10, "sleep")]
        let tree = trees(procs)[0]
        XCTAssertEqual(tree.kindLabel, "")
        XCTAssertEqual(tree.kindWord, "Command")
    }

    func testAnInstallBehindAShellIsAnInstall() {
        let procs = [service(),
                     proc(20, 10, "zsh"),
                     proc(21, 20, "npm", leftover: LeftoverClassifier.packageInstall)]
        XCTAssertEqual(trees(procs)[0].kindLabel, LeftoverClassifier.packageInstall)
        XCTAssertEqual(trees(procs)[0].kindWord, "Package install")
    }

    func testTheRootsOwnSpecificKindWinsOverAnEsbuildHelper() {
        let procs = [service(),
                     proc(20, 10, "node", leftover: LeftoverClassifier.jestWorker),
                     proc(21, 20, "esbuild", leftover: LeftoverClassifier.devServer)]
        XCTAssertEqual(trees(procs)[0].kindLabel, LeftoverClassifier.jestWorker)
        XCTAssertEqual(trees(procs)[0].kindWord, "Test runner")
    }

    func testAnEsbuildHelperDoesNotMakeAScriptADevServer() {
        let procs = [service(),
                     proc(20, 10, "node", leftover: LeftoverClassifier.nodeScript),
                     proc(21, 20, "esbuild", leftover: LeftoverClassifier.devServer)]
        XCTAssertEqual(trees(procs)[0].kindLabel, LeftoverClassifier.nodeScript)
    }

    func testARealDevServerBelowAScriptStillMakesTheTreeADevServer() {
        let procs = [service(),
                     proc(20, 10, "node", leftover: LeftoverClassifier.nodeScript),
                     proc(21, 20, "next-server (v16.3.8)", leftover: LeftoverClassifier.devServer)]
        XCTAssertEqual(trees(procs)[0].kindLabel, LeftoverClassifier.devServer)
    }

    func testMemberWords() {
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.jestWorker), "Test runner")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.nodeScript), "Script")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.pythonScript), "Script")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.packageInstall), "Package install")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.devServer), "Dev server")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.languageServer), "Language server")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.buildDaemon), "Build daemon")
        XCTAssertEqual(LeftoverClassifier.memberWord(forKind: LeftoverClassifier.mcpServer), "MCP server")
    }

    func testRowsCarryTheirKindWord() {
        let dev = trees(fixture())[2]
        var words: [Int32: String] = [:]
        for member in dev.members { words[member.pid] = member.kindWord }
        XCTAssertEqual(words[20], "Dev server")
        XCTAssertEqual(words[21], "Script")
        XCTAssertEqual(words[22], "Dev server")
    }

    private func kind(_ cmd: String, _ name: String = "node") -> String? {
        LeftoverClassifier.kind(name: name, path: "/usr/local/bin/" + name, commandLine: cmd, kind: .other)
    }

    func testPackageInstallCommands() {
        let install = LeftoverClassifier.packageInstall
        XCTAssertEqual(kind("node /usr/lib/node_modules/npm/bin/npm-cli.js install"), install)
        XCTAssertEqual(kind("npm i"), install)
        XCTAssertEqual(kind("npm ci"), install)
        XCTAssertEqual(kind("pnpm install --frozen-lockfile"), install)
        XCTAssertEqual(kind("node /x/pnpm.cjs add left-pad"), install)
        XCTAssertEqual(kind("bun install"), install)
        XCTAssertEqual(kind("yarn"), install)
        XCTAssertEqual(kind("yarn add react"), install)
        XCTAssertEqual(kind("python3 -m pip install requests", "python3"), install)
        XCTAssertEqual(kind("uv sync", "uv"), install)
        XCTAssertEqual(kind("uv pip install x", "uv"), install)
        // An install of something named like a dev tool is still an install.
        XCTAssertEqual(kind("npm install vite"), install)
    }

    func testPipInstallUnderAFrameworkPythonIsAnInstall() {
        let path = "/Library/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python"
        let base = "/library/frameworks/python.framework/versions/3.12/resources/python.app/contents/macos/python"
        XCTAssertEqual(LeftoverClassifier.kind(name: "Python", path: path, commandLine: base + " -m pip install requests",
                                               kind: .other),
                       LeftoverClassifier.packageInstall)
        // The same interpreter running a script stays what it was: no kind (it lives in an app bundle).
        XCTAssertNil(LeftoverClassifier.kind(name: "Python", path: path, commandLine: base + " script.py", kind: .other))
    }

    func testDevScriptsAreDevServers() {
        let dev = LeftoverClassifier.devServer
        XCTAssertEqual(kind("npm run dev --webpack -p 3241"), dev)
        XCTAssertEqual(kind("npm start"), dev)
        XCTAssertEqual(kind("pnpm dev"), dev)
        XCTAssertEqual(kind("yarn start"), dev)
        XCTAssertEqual(kind("bun run dev"), dev)
        XCTAssertEqual(kind("npm run dev:server"), dev)
    }

    func testOtherScriptsStayScripts() {
        XCTAssertEqual(kind("npm run build"), LeftoverClassifier.nodeScript)
        XCTAssertEqual(kind("npm test"), LeftoverClassifier.nodeScript)
        XCTAssertEqual(kind("node server.js"), LeftoverClassifier.nodeScript)
    }
}

// MARK: - Ports

final class CodexServiceTreePortTests: XCTestCase {
    func testThePortOfAnyProcessOfTheTreeIsAttached() {
        let procs = fixture()
        let list = trees(procs, ports: [key(22, procs): 3241])
        XCTAssertEqual(list[2].port, 3241)
        XCTAssertNil(list[0].port)
        XCTAssertNil(list[1].port)
    }

    func testNoSocketCheckMeansNoPort() {
        XCTAssertNil(trees(fixture())[2].port)
    }

    func testTheTitleNamesTheKindAndThePort() {
        let procs = fixture()
        let withPort = trees(procs, ports: [key(22, procs): 3241])[2]
        XCTAssertEqual(CommandTreeRules.title(of: withPort), "Dev server \u{00B7} :3241")
        XCTAssertEqual(CommandTreeRules.title(of: trees(procs)[1]), "Package install")
    }

    func testTheTotalLine() {
        let dev = trees(fixture())[2]
        XCTAssertEqual(CommandTreeRules.totalText(of: dev), "3.3 GB \u{00B7} 3 processes")
        let single = trees(fixture())[1]
        XCTAssertEqual(CommandTreeRules.totalText(of: single), "96 MB \u{00B7} 1 process")
    }
}

// MARK: - The engine's clocks and ports

final class CodexServiceActivityTests: XCTestCase {
    private func update(_ engine: inout LeftoverEngine, _ procs: [ProcInfo], at offset: TimeInterval,
                        sockets: [Int32: SocketSnapshot] = [:]) {
        _ = engine.update(procs: procs, sockets: sockets, idleThreshold: 1_800, ownPid: 99999,
                          now: t0.addingTimeInterval(offset))
    }

    func testIdleTimeGrowsWhileCpuIsQuietAndResetsOnActivity() {
        var engine = LeftoverEngine()
        let procs = fixture()
        update(&engine, procs, at: 0)
        update(&engine, procs, at: 4_000)
        let k = key(22, procs)
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 4_000)

        var busy = procs
        busy[3] = proc(22, 21, "next-server (v16.3.8)", megabytes: 3_300, start: 1_002,
                       leftover: LeftoverClassifier.devServer, cpu: 40)
        update(&engine, busy, at: 4_010)
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 0)
    }

    func testTheServiceItselfHasNoClock() {
        var engine = LeftoverEngine()
        let procs = fixture()
        update(&engine, procs, at: 0)
        XCTAssertNil(engine.serviceActivity[key(10, procs)])
        XCTAssertNotNil(engine.serviceActivity[key(20, procs)])
    }

    func testConnectionsThatDoNotChangeMakeTheNetworkQuiet() {
        var engine = LeftoverEngine()
        let procs = fixture()
        let k = key(30, procs)
        update(&engine, procs, at: 0, sockets: [30: SocketSnapshot(listenPort: nil, established: 2)])
        update(&engine, procs, at: 3_600, sockets: [30: SocketSnapshot(listenPort: nil, established: 2)])
        XCTAssertEqual(engine.serviceActivity[k]?.networkQuietSeconds, 3_600)
        update(&engine, procs, at: 3_700, sockets: [30: SocketSnapshot(listenPort: nil, established: 3)])
        XCTAssertEqual(engine.serviceActivity[k]?.networkQuietSeconds, 0)
    }

    func testNoSocketLookMeansNoNetworkFigure() {
        var engine = LeftoverEngine()
        let procs = fixture()
        update(&engine, procs, at: 0)
        XCTAssertNil(engine.serviceActivity[key(30, procs)]?.networkQuietSeconds)
    }

    func testPortsAreRememberedBetweenSocketLooks() {
        var engine = LeftoverEngine()
        let procs = fixture()
        update(&engine, procs, at: 0, sockets: [22: SocketSnapshot(listenPort: 3241, established: 1)])
        update(&engine, procs, at: 15)
        XCTAssertEqual(engine.listenPorts[key(22, procs)], 3241)
    }

    func testEndedProcessesAreForgotten() {
        var engine = LeftoverEngine()
        let procs = fixture()
        update(&engine, procs, at: 0, sockets: [22: SocketSnapshot(listenPort: 3241, established: 1)])
        update(&engine, [service()], at: 15)
        XCTAssertTrue(engine.serviceActivity.isEmpty)
        XCTAssertTrue(engine.listenPorts.isEmpty)
    }

    func testAClientConnectedToTheListeningPortCountsAsUse() {
        var engine = LeftoverEngine()
        let procs = fixture()
        let k = key(22, procs)
        update(&engine, procs, at: 0)
        update(&engine, procs, at: 4_000, sockets: [22: SocketSnapshot(listenPort: 3241, established: 0, inbound: 0)])
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 4_000)
        update(&engine, procs, at: 4_010, sockets: [22: SocketSnapshot(listenPort: 3241, established: 1, inbound: 1)])
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 0)
        // An outbound connection (a database pool) is not a client.
        update(&engine, procs, at: 4_100, sockets: [22: SocketSnapshot(listenPort: 3241, established: 2, inbound: 0)])
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 90)
    }

    func testAQuietServerBelowTheServiceIsNotALeftover() {
        var engine = LeftoverEngine()
        let procs = [service(), proc(20, 10, "node", leftover: LeftoverClassifier.nodeScript)]
        let sockets: [Int32: SocketSnapshot] = [20: SocketSnapshot(listenPort: 3000, established: 0)]
        var leftovers: [Leftover] = []
        for offset in [0.0, 100.0, 4_000.0] {
            leftovers = engine.update(procs: procs, sockets: sockets, idleThreshold: 1_800, ownPid: 99999,
                                      now: t0.addingTimeInterval(offset))
        }
        XCTAssertFalse(leftovers.contains(where: { $0.pid == 20 }))
        // It is still tracked: the service's command tree reports its idle time.
        XCTAssertEqual(engine.serviceActivity[key(20, procs)]?.idleSeconds, 4_000)
    }

    func testSavedClocksSurviveARelaunchWhenTheProcessDidAlmostNothing() {
        let procs = fixture()
        let k = key(22, procs)
        var first = LeftoverEngine()
        update(&first, procs, at: 0)
        let records = first.activityRecords()
        XCTAssertEqual(records["22:1002"]?.count, 2)
        XCTAssertEqual(records["22:1002"]?.first, t0.timeIntervalSince1970)

        // A new run of Keel: the clock saved 2 h ago, the process used 0.5 s of CPU since.
        var second = LeftoverEngine()
        second.restoreActivity(["22:1002": [t0.timeIntervalSince1970 - 7_200, 5_000_000_000]])
        var quiet = procs
        quiet[3] = proc(22, 21, "next-server (v16.3.8)", megabytes: 3_300, start: 1_002,
                        leftover: LeftoverClassifier.devServer, nanos: 5_500_000_000)
        update(&second, quiet, at: 0)
        XCTAssertEqual(second.serviceActivity[k]?.idleSeconds, 7_200)
    }

    func testSavedClocksAreDroppedWhenTheProcessUsedCpuInBetween() {
        let procs = fixture()
        let k = key(22, procs)
        var engine = LeftoverEngine()
        engine.restoreActivity(["22:1002": [t0.timeIntervalSince1970 - 7_200, 5_000_000_000]])
        // Exactly 1 s of CPU since the save is no longer "almost nothing".
        var busy = procs
        busy[3] = proc(22, 21, "next-server (v16.3.8)", megabytes: 3_300, start: 1_002,
                       leftover: LeftoverClassifier.devServer, nanos: 6_000_000_000)
        update(&engine, busy, at: 0)
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 0)
    }

    func testSavedClocksAreUsedOnceAndBadRecordsAreIgnored() {
        let procs = fixture()
        let k = key(22, procs)
        var engine = LeftoverEngine()
        engine.restoreActivity(["22:1002": [t0.timeIntervalSince1970 - 7_200, 5_000_000_000],
                                "nonsense": [1, 2], "5:6": [1], "7:8": [Double.nan, 1], "9:9": [1, -1]])
        XCTAssertEqual(engine.trackedCount, 1)
        update(&engine, procs, at: 0)
        XCTAssertEqual(engine.serviceActivity[k]?.idleSeconds, 7_200)
        // Gone after the first scan: a fresh engine that saw the same processes remembers as much.
        var again = LeftoverEngine()
        again.restoreActivity(["22:1002": [t0.timeIntervalSince1970 - 7_200, 5_000_000_000]])
        update(&again, [service()], at: 0)
        var control = LeftoverEngine()
        update(&control, [service()], at: 0)
        XCTAssertEqual(again.trackedCount, control.trackedCount)
    }

    func testTheCombinedIdleTimeOfATreeIsTheLeastIdleProcess() {
        let procs = fixture()
        let activity = idleAll(procs, seconds: 10_800, except: [21: 600])
        let dev = trees(procs, activity: activity)[2]
        XCTAssertEqual(dev.idleSeconds, 600)
    }

    func testATreeWithAProcessWithoutAClockHasNoIdleTime() {
        let procs = fixture()
        var activity = idleAll(procs, seconds: 10_800)
        activity[key(21, procs)] = nil
        XCTAssertNil(trees(procs, activity: activity)[2].idleSeconds)
    }
}

// MARK: - Started by

final class CodexStartedByTests: XCTestCase {
    private let sessions: [String: CodexSessionLabel] = [
        "019a1111-aaaa": CodexSessionLabel(folder: "dunder", title: "Fix login", branch: "main"),
        "019a2222-bbbb": CodexSessionLabel(folder: "api", title: nil, branch: "feat/x"),
        "019a3333-cccc": CodexSessionLabel(folder: "web")
    ]

    func testAKnownConversationNamesTheSession() {
        XCTAssertEqual(CodexStartedBy.text(threadId: "019a1111-aaaa", sessions: sessions),
                       "Started by Codex in dunder \u{00B7} Fix login")
    }

    func testWithoutATitleTheBranchIsUsed() {
        XCTAssertEqual(CodexStartedBy.text(threadId: "019a2222-bbbb", sessions: sessions),
                       "Started by Codex in api \u{00B7} feat/x")
    }

    func testFolderAlone() {
        XCTAssertEqual(CodexStartedBy.text(threadId: "019a3333-cccc", sessions: sessions), "Started by Codex in web")
    }

    func testTheThreadIdIsMatchedInLowerCase() {
        XCTAssertEqual(CodexStartedBy.text(threadId: "019A1111-AAAA", sessions: sessions),
                       "Started by Codex in dunder \u{00B7} Fix login")
    }

    func testAnUnknownConversationShowsTheStartOfItsId() {
        XCTAssertEqual(CodexStartedBy.text(threadId: "019abcde-1234", sessions: sessions),
                       "Started by Codex \u{00B7} conversation 019abcde\u{2026}")
    }

    func testNoThreadId() {
        XCTAssertEqual(CodexStartedBy.text(threadId: nil, sessions: sessions), "Started by Codex")
        XCTAssertEqual(CodexStartedBy.text(threadId: "", sessions: sessions), "Started by Codex")
    }

    func testAShortIdIsShownWhole() {
        XCTAssertEqual(CodexStartedBy.text(threadId: "ab", sessions: [:]), "Started by Codex \u{00B7} conversation ab")
        XCTAssertEqual(CodexStartedBy.text(threadId: "12345678", sessions: [:]), "Started by Codex \u{00B7} conversation 12345678")
    }

    func testIdsThatShareTheirFirstFourCharactersStillDiffer() {
        let a = CodexStartedBy.text(threadId: "019abcde-0001", sessions: [:])
        let b = CodexStartedBy.text(threadId: "019abcdf-0002", sessions: [:])
        XCTAssertNotEqual(a, b)
    }

    func testArticles() {
        XCTAssertEqual(CommandTreeRules.article(for: "Dev server"), "a")
        XCTAssertEqual(CommandTreeRules.article(for: "MCP server"), "an")
        XCTAssertEqual(CommandTreeRules.article(for: "Package install"), "a")
        XCTAssertEqual(CommandTreeRules.article(for: "Install"), "an")
        XCTAssertEqual(CommandTreeRules.article(for: "Codex helper"), "a")
        XCTAssertEqual(CommandTreeRules.article(for: ""), "a")
    }
}

// MARK: - Facts from the root command

final class CodexTreeFactsTests: XCTestCase {
    private func probed(_ pid: Int32, _ procs: [ProcInfo], thread: String?, tool: String?, cwd: String?,
                        ok: Bool = true) -> CodexProbedProc {
        CodexProbedProc(key: key(pid, procs), threadId: thread, toolCallId: tool, cwd: cwd, readOK: ok)
    }

    func testFactsAreAttachedToTheRoot() {
        let procs = fixture()
        let list = trees(procs)
        let probes = [key(20, procs): probed(20, procs, thread: "019A1111-AAAA", tool: "call_9", cwd: "/Users/me/dunder")]
        let out = CommandTreeRules.applyFacts(to: list, probes: probes, pendingCallIds: [])
        let dev = out[2]
        XCTAssertEqual(dev.threadId, "019a1111-aaaa")
        XCTAssertEqual(dev.toolCallId, "call_9")
        XCTAssertEqual(dev.folder, "/Users/me/dunder")
        XCTAssertFalse(dev.runsCall)
        XCTAssertNil(out[1].threadId)
    }

    func testATreeWhoseCallIsPendingRunsACall() {
        let procs = fixture()
        let probes = [key(20, procs): probed(20, procs, thread: "t", tool: "call_9", cwd: nil)]
        let out = CommandTreeRules.applyFacts(to: trees(procs), probes: probes, pendingCallIds: ["call_9", "call_1"])
        XCTAssertTrue(out[2].runsCall)
        XCTAssertFalse(out[1].runsCall)
    }

    func testAnUnreadRootKeepsWhatItHad() {
        let procs = fixture()
        var list = trees(procs)
        list[2].threadId = "kept"
        let probes = [key(20, procs): probed(20, procs, thread: nil, tool: nil, cwd: nil, ok: false)]
        let out = CommandTreeRules.applyFacts(to: list, probes: probes, pendingCallIds: [])
        XCTAssertEqual(out[2].threadId, "kept")
    }

    func testAReadRootWithNeitherIdIsAHelperTheServiceStartedItself() {
        let procs = fixture()
        let list = trees(procs, activity: idleAll(procs, seconds: 10_800))
        let probes = [key(20, procs): probed(20, procs, thread: nil, tool: nil, cwd: "/tmp/x")]
        let out = CommandTreeRules.applyFacts(to: list, probes: probes, pendingCallIds: [])
        let helper = out[2]
        XCTAssertTrue(helper.factsRead)
        XCTAssertTrue(helper.isServiceOwned)
        XCTAssertFalse(helper.isToolCommand)
        XCTAssertEqual(helper.kindWord, CommandTreeRules.serviceHelperWord)
        XCTAssertEqual(helper.kindWord, "Codex helper")
        XCTAssertNil(CommandTreeRules.idleText(helper, thresholdSeconds: 1_800))
        // It is not offered anywhere as idle.
        XCTAssertFalse(CommandTreeRules.idleTrees(out, thresholdSeconds: 1_800).contains(where: { $0.rootPid == 20 }))
    }

    func testAnUnreadRootIsNotServiceOwned() {
        let procs = fixture()
        let list = trees(procs)
        let probes = [key(20, procs): probed(20, procs, thread: nil, tool: nil, cwd: nil, ok: false)]
        let out = CommandTreeRules.applyFacts(to: list, probes: probes, pendingCallIds: [])
        XCTAssertFalse(out[2].factsRead)
        XCTAssertFalse(out[2].isServiceOwned)
        XCTAssertFalse(out[2].isToolCommand)
        XCTAssertEqual(out[2].kindWord, "Dev server")
    }

    func testAnMcpServerIsServiceOwnedWithoutReadingAnything() {
        let list = trees(fixture())
        XCTAssertTrue(list[0].isMcp)
        XCTAssertTrue(list[0].isServiceOwned)
        XCTAssertEqual(list[0].kindWord, "MCP server")
    }

    func testARootWithAToolCallIdIsAToolCommand() {
        let procs = fixture()
        let probes = [key(20, procs): probed(20, procs, thread: "t", tool: "call_9", cwd: nil)]
        let out = CommandTreeRules.applyFacts(to: trees(procs), probes: probes, pendingCallIds: [])
        XCTAssertTrue(out[2].isToolCommand)
        XCTAssertFalse(out[2].isServiceOwned)
        // A user's own `!cmd` carries the thread id only: not service-owned, but not a tool command either.
        let userProbes = [key(20, procs): probed(20, procs, thread: "t", tool: nil, cwd: nil)]
        let user = CommandTreeRules.applyFacts(to: trees(procs), probes: userProbes, pendingCallIds: [])
        XCTAssertFalse(user[2].isToolCommand)
        XCTAssertFalse(user[2].isServiceOwned)
    }

    func testABusyConversationMarksItsTreesAsRunningACall() {
        let procs = fixture()
        // The tool call id is no longer pending (write_stdin polls with other ids), the conversation is busy.
        let probes = [key(20, procs): probed(20, procs, thread: "T", tool: "call_9", cwd: nil)]
        let busy = CommandTreeRules.applyFacts(to: trees(procs), probes: probes, pendingCallIds: [],
                                               busyThreads: ["t"])
        XCTAssertTrue(busy[2].runsCall)
        XCTAssertFalse(busy[1].runsCall)
        let quiet = CommandTreeRules.applyFacts(to: trees(procs), probes: probes, pendingCallIds: [],
                                                busyThreads: ["other"])
        XCTAssertFalse(quiet[2].runsCall)
    }

    func testPendingCallIdsAreTheCallsWithoutOutput() {
        let events = [
            CodexEvent(type: "event_msg", payloadType: "task_started"),
            CodexEvent(type: "response_item", payloadType: "function_call", callId: "a", name: "shell"),
            CodexEvent(type: "response_item", payloadType: "function_call", callId: "b", name: "shell"),
            CodexEvent(type: "response_item", payloadType: "function_call_output", callId: "a"),
            CodexEvent(type: "response_item", payloadType: "custom_tool_call", callId: "c", name: "apply_patch")
        ]
        XCTAssertEqual(CodexTurnRules.pendingCallIds(events: events), ["b", "c"])
    }

    func testATurnBoundaryEndsEarlierCalls() {
        let events = [
            CodexEvent(type: "response_item", payloadType: "function_call", callId: "a", name: "shell"),
            CodexEvent(type: "event_msg", payloadType: "turn_aborted"),
            CodexEvent(type: "response_item", payloadType: "function_call", callId: "b", name: "shell")
        ]
        XCTAssertEqual(CodexTurnRules.pendingCallIds(events: events), ["b"])
    }
}

// MARK: - Idle, stuck and the bulk list

final class CodexTreeIdleRulesTests: XCTestCase {
    private let threshold: TimeInterval = 1_800

    private func idleFixture(seconds: Int = 10_800) -> [CommandTree] {
        let procs = fixture()
        return trees(procs, activity: idleAll(procs, seconds: seconds))
    }

    func testIdleNeedsTheThreshold() {
        let list = idleFixture(seconds: 1_799)
        XCTAssertFalse(CommandTreeRules.isIdle(list[2], thresholdSeconds: threshold))
        let later = idleFixture(seconds: 1_800)
        XCTAssertTrue(CommandTreeRules.isIdle(later[2], thresholdSeconds: threshold))
    }

    func testAnUnknownIdleTimeIsNotIdle() {
        let list = trees(fixture())
        XCTAssertFalse(CommandTreeRules.isIdle(list[2], thresholdSeconds: threshold))
        XCTAssertNil(CommandTreeRules.idleText(list[2], thresholdSeconds: threshold))
    }

    func testIdleWords() {
        let list = idleFixture(seconds: 10_800)
        XCTAssertEqual(CommandTreeRules.idleText(list[2], thresholdSeconds: threshold), "quiet 3 h")
    }

    func testShortDurations() {
        XCTAssertEqual(CommandTreeRules.shortDuration(0), "1 min")
        XCTAssertEqual(CommandTreeRules.shortDuration(45 * 60), "45 min")
        XCTAssertEqual(CommandTreeRules.shortDuration(4 * 3_600 + 20), "4 h")
        XCTAssertEqual(CommandTreeRules.shortDuration(2 * 86_400), "2 d")
    }

    func testPossiblyStuckNeedsAnInstallWithNoCpuAndNoNetwork() {
        let procs = fixture()
        var install = trees(procs, activity: idleAll(procs, seconds: 4 * 3_600))[1]
        install.networkQuietSeconds = 4 * 3_600
        XCTAssertEqual(CommandTreeRules.stuckText(install), "Possibly stuck: no CPU or network for 4 h")
    }

    func testPossiblyStuckIsTheShorterOfTheTwoClocks() {
        let procs = fixture()
        var install = trees(procs, activity: idleAll(procs, seconds: 4 * 3_600))[1]
        install.networkQuietSeconds = 2 * 3_600
        XCTAssertEqual(CommandTreeRules.stuckText(install), "Possibly stuck: no CPU or network for 2 h")
    }

    func testNotStuckWhenTheNetworkMoved() {
        let procs = fixture()
        var install = trees(procs, activity: idleAll(procs, seconds: 4 * 3_600))[1]
        install.networkQuietSeconds = 60
        XCTAssertNil(CommandTreeRules.stuckText(install))
    }

    func testNotStuckWithoutANetworkReading() {
        let procs = fixture()
        let install = trees(procs, activity: idleAll(procs, seconds: 4 * 3_600))[1]
        XCTAssertNil(install.networkQuietSeconds)
        XCTAssertNil(CommandTreeRules.stuckText(install))
    }

    func testNotStuckUnder30Minutes() {
        let procs = fixture()
        var install = trees(procs, activity: idleAll(procs, seconds: 1_800))[1]
        install.networkQuietSeconds = 1_800
        XCTAssertNil(CommandTreeRules.stuckText(install))
    }

    func testOnlyAnInstallCanBeStuck() {
        let procs = fixture()
        var dev = trees(procs, activity: idleAll(procs, seconds: 4 * 3_600))[2]
        dev.networkQuietSeconds = 4 * 3_600
        XCTAssertNil(CommandTreeRules.stuckText(dev))
    }

    // MARK: Bulk stop

    func testBulkListHasIdleCommandsOnly() {
        let list = idleFixture()
        let bulk = CommandTreeRules.idleTrees(list, thresholdSeconds: threshold)
        // The MCP server (40) is never in it; the install (30) and the dev server (20) are, oldest first.
        XCTAssertEqual(bulk.map { $0.rootPid }, [30, 20])
    }

    func testBulkListNeverHasTheServiceOrItsMcpServers() {
        let bulk = CommandTreeRules.idleTrees(idleFixture(), thresholdSeconds: threshold)
        for tree in bulk {
            XCTAssertFalse(tree.isMcp)
            XCTAssertFalse(tree.processPids.contains(10))
            XCTAssertFalse(tree.stopTargets.contains(where: { $0.pid == 10 }))
        }
    }

    func testBulkListSkipsABusyTree() {
        let procs = fixture()
        let activity = idleAll(procs, seconds: 10_800, except: [22: 5])
        let bulk = CommandTreeRules.idleTrees(trees(procs, activity: activity), thresholdSeconds: threshold)
        XCTAssertEqual(bulk.map { $0.rootPid }, [30])
    }

    func testBulkListSkipsATreeThatARunningCallWaitsFor() {
        var list = idleFixture()
        list[2].runsCall = true
        let bulk = CommandTreeRules.idleTrees(list, thresholdSeconds: threshold)
        XCTAssertEqual(bulk.map { $0.rootPid }, [30])
    }

    func testBulkListIsEmptyWhenNothingIsIdle() {
        XCTAssertTrue(CommandTreeRules.idleTrees(trees(fixture()), thresholdSeconds: threshold).isEmpty)
        XCTAssertNil(CommandTreeRules.bulkLabel(for: []))
    }

    func testBulkLabelForDevServers() {
        // Make the install a dev server too, so the noun is "dev servers".
        var list = idleFixture()
        list[1].kindLabel = LeftoverClassifier.devServer
        list[1].kindWord = "Dev server"
        let bulk = CommandTreeRules.idleTrees(list, thresholdSeconds: threshold)
        let label = CommandTreeRules.bulkLabel(for: bulk)
        XCTAssertNotNil(label)
        XCTAssertTrue(label?.hasPrefix("Stop 2 quiet dev servers \u{00B7} ") ?? false)
        XCTAssertTrue(label?.hasSuffix("3.4 GB") ?? false)
    }

    func testBulkLabelForOneAndForMixedKinds() {
        let list = idleFixture()
        let one = CommandTreeRules.bulkLabel(for: [list[2]])
        XCTAssertEqual(one, "Stop 1 quiet dev server \u{00B7} 3.3 GB")
        let mixed = CommandTreeRules.bulkLabel(for: [list[1], list[2]])
        XCTAssertTrue(mixed?.hasPrefix("Stop 1 quiet dev server and 1 stuck install \u{00B7} ") ?? false)
        XCTAssertEqual(CommandTreeRules.bulkLabel(for: [list[1]]), "Stop 1 stuck install \u{00B7} 96 MB")
    }

    func testBulkLabelNamesTheKindsAndFallsBackToCommands() {
        let list = idleFixture()
        XCTAssertTrue(CommandTreeRules.bulkLabel(for: [list[2], list[2]])?.hasPrefix("Stop 2 quiet dev servers \u{00B7} ") ?? false)
        XCTAssertTrue(CommandTreeRules.bulkLabel(for: [list[1], list[1]])?.hasPrefix("Stop 2 stuck installs \u{00B7} ") ?? false)
        // The MCP server tree is of no bulk kind: the fallback words.
        XCTAssertTrue(CommandTreeRules.bulkLabel(for: [list[0]])?.hasPrefix("Stop 1 quiet command \u{00B7} ") ?? false)
        XCTAssertTrue(CommandTreeRules.bulkLabel(for: [list[0], list[0]])?.hasPrefix("Stop 2 quiet commands \u{00B7} ") ?? false)
    }

    // MARK: The stricter bulk list

    /// A tree that a Codex tool call started: its environment was read and has CODEX_TOOL_CALL_ID.
    private func started(_ tree: CommandTree, call: String = "c1") -> CommandTree {
        var out = tree
        out.factsRead = true
        out.toolCallId = call
        out.threadId = "t"
        return out
    }

    func testBulkTreesIncludeAnIdleDevServerStartedByAToolCall() {
        let list = idleFixture()
        let bulk = CommandTreeRules.bulkTrees([started(list[2])], thresholdSeconds: threshold)
        XCTAssertEqual(bulk.map { $0.rootPid }, [20])
    }

    func testBulkTreesExcludeATreeWhoseEnvironmentWasNotRead() {
        var tree = started(list2())
        tree.factsRead = false
        XCTAssertTrue(CommandTreeRules.bulkTrees([tree], thresholdSeconds: threshold).isEmpty)
        // The same without any facts at all.
        XCTAssertTrue(CommandTreeRules.bulkTrees([list2()], thresholdSeconds: threshold).isEmpty)
    }

    func testBulkTreesExcludeAReadRootWithNoIds() {
        var tree = list2()
        tree.factsRead = true
        XCTAssertTrue(tree.isServiceOwned)
        XCTAssertTrue(CommandTreeRules.bulkTrees([tree], thresholdSeconds: threshold).isEmpty)
    }

    func testBulkTreesExcludeAUserCommandThatCarriesOnlyTheThreadId() {
        var tree = list2()
        tree.factsRead = true
        tree.threadId = "t"
        XCTAssertTrue(CommandTreeRules.bulkTrees([tree], thresholdSeconds: threshold).isEmpty)
    }

    func testBulkTreesIncludeAnInstallOnlyWhenItLooksStuck() {
        var install = started(idleFixture()[1], call: "c2")
        XCTAssertNil(install.networkQuietSeconds)
        XCTAssertTrue(CommandTreeRules.bulkTrees([install], thresholdSeconds: threshold).isEmpty)
        install.networkQuietSeconds = 4 * 3_600
        XCTAssertEqual(CommandTreeRules.bulkTrees([install], thresholdSeconds: threshold).map { $0.rootPid }, [30])
    }

    func testBulkTreesExcludeATreeWithAProtectedProcessInside() {
        var tree = started(list2())
        XCTAssertTrue(CommandTreeRules.isFullyStoppable(tree))
        tree.processPids.append(999)
        XCTAssertFalse(CommandTreeRules.isFullyStoppable(tree))
        XCTAssertTrue(CommandTreeRules.bulkTrees([tree], thresholdSeconds: threshold).isEmpty)
    }

    func testBulkTreesExcludeAnIdleTestRunner() {
        let procs = [service(), proc(20, 10, "node", leftover: LeftoverClassifier.jestWorker)]
        let list = trees(procs, activity: idleAll(procs, seconds: 10_800))
        XCTAssertEqual(list[0].kindLabel, LeftoverClassifier.jestWorker)
        XCTAssertEqual(CommandTreeRules.idleTrees(list, thresholdSeconds: threshold).count, 1)
        XCTAssertTrue(CommandTreeRules.bulkTrees([started(list[0])], thresholdSeconds: threshold).isEmpty)
    }

    func testBulkTreesAreOldestFirstAndSkipABusyTree() {
        let procs = fixture()
        var list = trees(procs, activity: idleAll(procs, seconds: 10_800))
        list[1] = started(list[1], call: "c2")
        list[1].networkQuietSeconds = 4 * 3_600
        list[2] = started(list[2])
        XCTAssertEqual(CommandTreeRules.bulkTrees(list, thresholdSeconds: threshold).map { $0.rootPid }, [30, 20])
        list[2].runsCall = true
        XCTAssertEqual(CommandTreeRules.bulkTrees(list, thresholdSeconds: threshold).map { $0.rootPid }, [30])
    }

    /// The idle dev server tree (root 20) of the fixture.
    private func list2() -> CommandTree {
        idleFixture()[2]
    }

    func testIdleTreesBecomeQuietProcessesForIdleForAWhile() {
        let list = idleFixture()
        let quiet = CommandTreeRules.quietProcesses(list, thresholdSeconds: threshold)
        XCTAssertEqual(quiet.map { $0.pid }, [30, 20])
        let dev = quiet[1]
        XCTAssertEqual(dev.kind, .devServer)
        XCTAssertEqual(dev.treeBytes, (27 + 33 + 3_300) * mb)
        XCTAssertEqual(dev.origin, OriginResolver.codexService)
        XCTAssertEqual(dev.idleSeconds, 10_800)
        XCTAssertEqual(Set(dev.targets.map { $0.pid }), [20, 21, 22])

        // And the rules of the report list them (200 MB floor, threshold).
        let items = IdleReportRules.items(sessions: [], quietClocks: [:], quiet: quiet,
                                          thresholdSeconds: threshold, now: t0)
        XCTAssertEqual(items.map { $0.pid }, [20])
        XCTAssertEqual(items.first?.kind, .devServer)
        XCTAssertEqual(items.first?.bytes, (27 + 33 + 3_300) * mb)
    }

    func testPortsShowInTheIdleItemName() {
        let procs = fixture()
        let list = trees(procs, activity: idleAll(procs, seconds: 10_800), ports: [key(22, procs): 3241])
        let quiet = CommandTreeRules.quietProcesses(list, thresholdSeconds: threshold)
        let items = IdleReportRules.items(sessions: [], quietClocks: [:], quiet: quiet,
                                          thresholdSeconds: threshold, now: t0)
        XCTAssertTrue(items.first?.name.hasSuffix(":3241") ?? false)
    }

    func testTheConfirmLineHasKindPortFolderSizeIdleAndStartedBy() {
        let procs = fixture()
        var dev = trees(procs, activity: idleAll(procs, seconds: 10_800), ports: [key(22, procs): 3241])[2]
        dev.folder = "/Users/me/Desktop/dunder"
        let line = CommandTreeRules.confirmLine(for: dev, folder: "~/Desktop/dunder",
                                                startedBy: "Started by Codex in dunder", thresholdSeconds: threshold)
        XCTAssertEqual(line, "Dev server \u{00B7} :3241 \u{00B7} ~/Desktop/dunder \u{00B7} 3.3 GB \u{00B7} quiet 3 h \u{00B7} Started by Codex in dunder")
    }

    func testTildePaths() {
        XCTAssertEqual(CommandTreeRules.tildePath("/Users/me/Desktop/dunder", home: "/Users/me"), "~/Desktop/dunder")
        XCTAssertEqual(CommandTreeRules.tildePath("/Users/me", home: "/Users/me"), "~")
        XCTAssertEqual(CommandTreeRules.tildePath("/private/tmp/x", home: "/Users/me"), "/private/tmp/x")
        XCTAssertEqual(CommandTreeRules.tildePath("/Users/meow/x", home: "/Users/me"), "/Users/meow/x")
    }
}

// MARK: - The header

final class CodexServiceBreakdownTests: XCTestCase {
    private let threshold: TimeInterval = 1_800

    func testServiceBytesAreTheGroupWithoutTheTrees() {
        let list = trees(fixture())
        let total = (300 + 27 + 33 + 3_300 + 96 + 54) * mb
        XCTAssertEqual(CodexServiceBreakdown.serviceBytes(total: total, trees: list), 300 * mb)
        XCTAssertEqual(CodexServiceBreakdown.serviceBytes(total: 10, trees: list), 0)
    }

    func testTheLineSaysServiceCommandsAndMcpServers() {
        let procs = fixture()
        let list = trees(procs, activity: idleAll(procs, seconds: 10_800))
        let line = CodexServiceBreakdown.line(serviceBytes: 321 * mb, trees: list, thresholdSeconds: threshold)
        XCTAssertEqual(line, "Service 321 MB \u{00B7} 1 dev server 3.3 GB (quiet 3 h) \u{00B7} 1 package install 96 MB (quiet 3 h)"
            + " \u{00B7} 1 MCP server 54 MB")
    }

    func testAServiceOwnedHelperGetsNoIdleWordAndIsNotCountedInMostly() {
        let procs = fixture()
        var list = trees(procs, activity: idleAll(procs, seconds: 10_800))
        list[2].factsRead = true
        list[2].kindWord = CommandTreeRules.serviceHelperWord
        let line = CodexServiceBreakdown.line(serviceBytes: 321 * mb, trees: list, thresholdSeconds: threshold)
        XCTAssertTrue(line.contains("1 codex helper 3.3 GB"))
        XCTAssertFalse(line.contains("codex helper 3.3 GB (quiet"))
        let total = (300 + 27 + 33 + 3_300 + 96 + 54) * mb
        XCTAssertNil(CodexServiceBreakdown.mostlyWord(total: total, trees: list))
    }

    func testBusyTreesGetNoIdleWord() {
        let line = CodexServiceBreakdown.line(serviceBytes: 321 * mb, trees: trees(fixture()), thresholdSeconds: threshold)
        XCTAssertFalse(line.contains("idle"))
    }

    func testSomeIdleTreesOfAKindAreCounted() {
        let procs = fixture()
        var list = trees(procs, activity: idleAll(procs, seconds: 10_800))
        var other = list[2]
        other.rootPid = 25
        other.idleSeconds = 10
        list.append(other)
        let line = CodexServiceBreakdown.line(serviceBytes: 1 * mb, trees: list, thresholdSeconds: threshold)
        XCTAssertTrue(line.contains("2 dev servers"))
        XCTAssertTrue(line.contains("(1 quiet)"))
    }

    func testMostlyWordWhenCommandsHoldTheMemory() {
        let procs = fixture()
        let list = trees(procs)
        let total = (300 + 27 + 33 + 3_300 + 96 + 54) * mb
        XCTAssertEqual(CodexServiceBreakdown.mostlyWord(total: total, trees: list), "mostly dev servers")
    }

    func testNoMostlyWordForASmallGroupOrWhenTheServiceIsTheBigPart() {
        let procs = fixture()
        let list = trees(procs)
        XCTAssertNil(CodexServiceBreakdown.mostlyWord(total: 100 * gb, trees: list))
        XCTAssertNil(CodexServiceBreakdown.mostlyWord(total: 0, trees: list))
        let small = [proc(20, 10, "node", megabytes: 100, leftover: LeftoverClassifier.devServer)]
        XCTAssertNil(CodexServiceBreakdown.mostlyWord(total: 150 * mb, trees: trees([service()] + small)))
    }
}

// MARK: - Quit

final class QuitRulesTests: XCTestCase {
    private func can(_ path: String?, _ id: String? = nil, main: Bool = true) -> Bool {
        QuitRules.canOfferQuit(bundlePath: path, bundleId: id, hasMainApp: main)
    }

    func testARealAppMayBeQuit() {
        XCTAssertTrue(can("/Applications/1Password.app", "com.1password.1password"))
        XCTAssertTrue(can("/Applications/Slack.app", "com.tinyspeck.slackmacgap"))
        XCTAssertTrue(can("/Users/me/Applications/Foo.app"))
        XCTAssertTrue(can("/Applications/iTerm.app", "com.googlecode.iterm2"))
    }

    func testNeverWithoutAMainApp() {
        XCTAssertFalse(can("/Applications/1Password.app", "com.1password.1password", main: false))
        XCTAssertFalse(can("/System/Library/Frameworks/Metal.framework/MTLCompilerService.xpc", main: false))
    }

    func testNeverWithoutAPath() {
        XCTAssertFalse(can(nil))
        XCTAssertFalse(can(""))
    }

    func testNeverForMacOSItself() {
        XCTAssertFalse(can("/System/Library/CoreServices/Finder.app", "com.apple.finder"))
        XCTAssertFalse(can("/System/Library/CoreServices/Dock.app", "com.apple.dock"))
        XCTAssertFalse(can("/System/Library/CoreServices/loginwindow.app", "com.apple.loginwindow"))
        XCTAssertFalse(can("/System/Library/CoreServices/SystemUIServer.app", "com.apple.systemuiserver"))
        XCTAssertFalse(can("/System/Library/CoreServices/ControlCenter.app", "com.apple.controlcenter"))
        XCTAssertFalse(can("/System/Library/CoreServices/WindowServer.app"))
        XCTAssertFalse(can("/usr/libexec/Something.app"))
    }

    func testNeverByNameOrIdentifierEvenOutsideSystem() {
        XCTAssertFalse(can("/Applications/Finder.app"))
        XCTAssertFalse(can("/Applications/Dock.app"))
        XCTAssertFalse(can("/Applications/Whatever.app", "com.apple.dock"))
        XCTAssertFalse(can("/Applications/Whatever.app", "COM.APPLE.FINDER"))
    }

    func testNeverForXPCServicesOrHelperApps() {
        XCTAssertFalse(can("/Applications/Foo.app/Contents/XPCServices/Bar.xpc"))
        XCTAssertFalse(can("/Applications/Foo.app/Contents/Frameworks/Foo Helper.app"))
        XCTAssertFalse(can("/Applications/Foo.xpc"))
        XCTAssertFalse(can("/Applications/NotAnApp"))
    }

    func testATrailingSlashIsTolerated() {
        XCTAssertTrue(can("/Applications/1Password.app/"))
        XCTAssertFalse(can("/System/Library/CoreServices/Finder.app/"))
    }

    func testAppNames() {
        XCTAssertEqual(QuitRules.appName(ofPath: "/Applications/1Password.app"), "1Password")
        XCTAssertEqual(QuitRules.appName(ofPath: "/Applications/Google Chrome.app"), "Google Chrome")
    }

    func testTerminalApps() {
        XCTAssertTrue(QuitRules.isTerminalApp(name: "Terminal", bundleId: nil))
        XCTAssertTrue(QuitRules.isTerminalApp(name: "iTerm2", bundleId: nil))
        XCTAssertTrue(QuitRules.isTerminalApp(name: "iTerm", bundleId: "com.googlecode.iterm2"))
        XCTAssertTrue(QuitRules.isTerminalApp(name: "Something", bundleId: "com.apple.Terminal"))
        XCTAssertFalse(QuitRules.isTerminalApp(name: "Cursor", bundleId: "com.todesktop.230313mzl4w4u92"))
        XCTAssertEqual(QuitRules.sessionHost(forApp: "iTerm2", bundleId: nil), "iTerm2")
        XCTAssertEqual(QuitRules.sessionHost(forApp: "iTerm", bundleId: nil), "iTerm2")
        XCTAssertEqual(QuitRules.sessionHost(forApp: "Terminal", bundleId: nil), "Terminal")
        XCTAssertNil(QuitRules.sessionHost(forApp: "Slack", bundleId: nil))
    }

    func testTheBundleIdentifierDecidesTheSessionHost() {
        XCTAssertEqual(QuitRules.sessionHost(forApp: "Something", bundleId: "com.apple.Terminal"), "Terminal")
        XCTAssertEqual(QuitRules.sessionHost(forApp: "Something", bundleId: "com.googlecode.iterm2"), "iTerm2")
        XCTAssertNil(QuitRules.sessionHost(forApp: "Something", bundleId: "com.example.other"))
    }

    func testAppleTerminalNeverGetsAQuitButton() {
        XCTAssertFalse(can("/System/Applications/Utilities/Terminal.app", "com.apple.Terminal"))
    }

    func testTheMainAppPidIsTheOldestProcessRunningFromTheBundle() {
        let app = "/Applications/1Password.app"
        let procs = [
            ProcInfo(pid: 5, ppid: 1, startSec: 500, name: "1Password Helper", path: app + "/Contents/Frameworks/1Password Helper.app/Contents/MacOS/1Password Helper",
                     footprint: 50 * mb, cpuPercent: 0, kind: .other, command: "1Password Helper"),
            ProcInfo(pid: 9, ppid: 1, startSec: 600, name: "1Password", path: app + "/Contents/MacOS/1Password",
                     footprint: 100 * mb, cpuPercent: 0, kind: .other, command: "1Password"),
            ProcInfo(pid: 7, ppid: 1, startSec: 400, name: "1Password", path: app + "/Contents/MacOS/1Password",
                     footprint: 100 * mb, cpuPercent: 0, kind: .other, command: "1Password")
        ]
        let report = ReportBuilder.build(procs: procs, now: t0)
        var found: AppUsage?
        for usage in report.aiApps + report.otherApps where usage.name == "1Password" { found = usage }
        XCTAssertEqual(found?.mainAppPid, 7)
        XCTAssertEqual(found?.mainApps.map { $0.pid }, [7, 9])
        XCTAssertEqual(found?.bundlePath, app)
    }

    func testAGroupOfOnlyHelpersHasNoMainApp() throws {
        let procs = [
            ProcInfo(pid: 5, ppid: 1, startSec: 500, name: "MTLCompilerService",
                     path: "/System/Library/Frameworks/Metal.framework/Versions/A/XPCServices/MTLCompilerService.xpc/Contents/MacOS/MTLCompilerService",
                     footprint: 50 * mb, cpuPercent: 0, kind: .other, command: "MTLCompilerService")
        ]
        let report = ReportBuilder.build(procs: procs, now: t0)
        let usage = try XCTUnwrap((report.aiApps + report.otherApps).first(where: { $0.name == "MTLCompilerService" }))
        XCTAssertNil(usage.mainAppPid)
        XCTAssertTrue(usage.mainApps.isEmpty)
        XCTAssertNil(usage.bundlePath)
    }

    func testTheMainAppIsTheExecutableNamedLikeTheBundleNotADaemonInTheSameFolder() throws {
        let app = "/Applications/Docker.app"
        let procs = [
            ProcInfo(pid: 5, ppid: 1, startSec: 400, name: "com.docker.backend", path: app + "/Contents/MacOS/com.docker.backend",
                     footprint: 80 * mb, cpuPercent: 0, kind: .other, command: "com.docker.backend"),
            ProcInfo(pid: 9, ppid: 1, startSec: 600, name: "Docker", path: app + "/Contents/MacOS/Docker",
                     footprint: 100 * mb, cpuPercent: 0, kind: .other, command: "Docker")
        ]
        let report = ReportBuilder.build(procs: procs, now: t0)
        let usage = try XCTUnwrap((report.aiApps + report.otherApps).first(where: { $0.name == "Docker" }))
        XCTAssertEqual(usage.mainAppPid, 9)
        XCTAssertEqual(usage.mainApps.map { $0.pid }, [5, 9])
        XCTAssertEqual(usage.mainApps.count, 2)
        XCTAssertEqual(usage.bundlePath, app)
        // Identity travels with the report: start time and name are what Force quit re-checks.
        XCTAssertEqual(usage.mainApps.last?.startSec, 600)
        XCTAssertEqual(usage.mainApps.last?.name, "Docker")
    }

    func testTheBundleIsTakenFromTheMainAppProcessNotFromWhicheverHelperCameFirst() {
        let other = "/Applications/Other.app"
        let app = "/Applications/1Password.app"
        let procs = [
            // A helper app of another bundle that happens to come first in the group.
            ProcInfo(pid: 3, ppid: 1, startSec: 100, name: "Other Helper",
                     path: other + "/Contents/Frameworks/Other Helper.app/Contents/MacOS/Other Helper",
                     footprint: 10 * mb, cpuPercent: 0, kind: .other, command: "x"),
            ProcInfo(pid: 9, ppid: 1, startSec: 600, name: "1Password", path: app + "/Contents/MacOS/1Password",
                     footprint: 100 * mb, cpuPercent: 0, kind: .other, command: "1Password")
        ]
        XCTAssertEqual(ReportBuilder.preferredBundle(procs), app)
        XCTAssertEqual(ReportBuilder.preferredBundle(Array(procs.reversed())), app)
        // Without any main app process the first bundle seen is kept, as before.
        XCTAssertEqual(ReportBuilder.preferredBundle([procs[0]]), other)
        XCTAssertNil(ReportBuilder.preferredBundle([]))
    }
}
