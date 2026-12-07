// LeftoverRulesTests.swift
// Unit tests for leftover detection: classifier, guards, idle tracking, abandon decision,
// reason text, origin mapping, port conversion and the LeftoverEngine that ties them together.
import XCTest
@testable import KeelCore

/// - ttyDev: the terminal's device number (processes of one tab share it); `tty: true` alone means "has a
///   terminal, which one unknown". leader: it leads its own session (how launchd starts its jobs).
private func proc(_ pid: Int32, _ ppid: Int32 = 1, _ name: String = "node", path: String = "/usr/local/bin/node",
                  cmd: String = "", kind: ProcKind = .other, leftover: String? = nil, start: UInt64 = 1_000,
                  cpuNanos: UInt64 = 5_000_000_000, tty: Bool = false, mb: UInt64 = 100,
                  cwd: String? = nil, zombie: Bool = false, ttyDev: UInt32? = nil, leader: Bool = false) -> ProcInfo {
    ProcInfo(pid: pid, ppid: ppid, startSec: start, name: name, path: path, footprint: mb * 1_048_576,
             cpuPercent: 0, kind: kind, command: name, cwd: cwd, commandLine: cmd, leftoverKind: leftover,
             isZombie: zombie, hasTTY: tty, cpuNanos: cpuNanos, ttyDev: ttyDev, isSessionLeader: leader)
}

final class LeftoverClassifierTests: XCTestCase {
    private func kind(_ name: String, _ path: String = "/usr/local/bin/x", _ cmd: String = "", _ k: ProcKind = .other) -> String? {
        LeftoverClassifier.kind(name: name, path: path, commandLine: cmd, kind: k)
    }

    func testNodeFamily() {
        XCTAssertEqual(kind("node", "/usr/local/bin/node", "node server.js"), "Node script")
        for n in ["npm", "npx", "pnpm", "yarn", "bun", "deno", "tsx", "ts-node"] {
            XCTAssertEqual(kind(n), "Node script", n)
        }
    }

    func testPython() {
        XCTAssertEqual(kind("python3.11"), "Python script")
        XCTAssertEqual(kind("uv"), "Python script")
        XCTAssertEqual(kind("uvx"), "Python script")
    }

    func testJestWorkers() {
        XCTAssertEqual(kind("node", "/usr/bin/node", "node /app/node_modules/jest-worker/build/child.js"), "Jest worker")
        XCTAssertEqual(kind("node", "/usr/bin/node", "node vitest run"), "Jest worker")
        XCTAssertEqual(kind("node", "/usr/bin/node", "node mocha --watch"), "Jest worker")
    }

    func testTypeCheckerAndDevServers() {
        XCTAssertEqual(kind("node", "/usr/bin/node", "node /x/node_modules/.bin/tsc --watch"), "Type checker")
        XCTAssertEqual(kind("node", "/usr/bin/node", "node /x/node_modules/.bin/vite"), "Dev server")
        XCTAssertEqual(kind("node", "/usr/bin/node", "node /x/node_modules/next/dist/bin/next dev"), "Dev server")
        XCTAssertEqual(kind("esbuild", "/x/esbuild"), "Dev server")
        XCTAssertEqual(kind("node", "/usr/bin/node", "node webpack serve"), "Dev server")
        XCTAssertEqual(kind("node", "/usr/bin/node", "node turbo run dev"), "Dev server")
    }

    func testWordBoundaries() {
        // "invite" must not look like "vite".
        XCTAssertEqual(kind("node", "/usr/bin/node", "node invite.js"), "Node script")
    }

    func testNodemonIsASupervisorNotACandidate() {
        XCTAssertNil(kind("nodemon"))
        XCTAssertNil(kind("node", "/usr/bin/node", "node /x/node_modules/.bin/nodemon app.js"))
    }

    func testHeadlessChrome() {
        XCTAssertEqual(kind("Google Chrome", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                            "Google Chrome --headless=new --remote-debugging-port=0"), "Headless Chrome")
        XCTAssertEqual(kind("Google Chrome for Testing",
                            "/Users/me/.cache/puppeteer/chrome/mac/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"),
                       "Headless Chrome")
        XCTAssertEqual(kind("Chromium", "/Users/me/Library/Caches/ms-playwright/chromium-1/Chromium.app/Contents/MacOS/Chromium"),
                       "Headless Chrome")
        XCTAssertEqual(kind("chromedriver", "/usr/local/bin/chromedriver"), "Headless Chrome")
    }

    func testNormalBrowserIsNotACandidate() {
        XCTAssertNil(kind("Google Chrome", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "Google Chrome"))
        XCTAssertNil(kind("Google Chrome Helper (Renderer)",
                          "/Applications/Google Chrome.app/Contents/Frameworks/X/Google Chrome Helper (Renderer)",
                          "--headless"))
    }

    func testMcpAndAgents() {
        XCTAssertEqual(kind("node", "/usr/bin/node", "node ctx-mcp", .mcp), "MCP server")
        XCTAssertEqual(kind("claude", "/usr/local/bin/claude", "claude -p summarize", .claudeCode), "Agent CLI")
        XCTAssertEqual(kind("codex", "/usr/local/bin/codex", "codex exec fix", .codex), "Agent CLI")
        // An interactive agent is a session, not a leftover candidate.
        XCTAssertNil(kind("claude", "/usr/local/bin/claude", "claude", .claudeCode))
    }

    func testToolsInsideAppsAreIgnored() {
        XCTAssertNil(kind("node", "/Applications/Cursor.app/Contents/Resources/node", "node ext.js"))
        XCTAssertNil(kind("Finder", "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"))
        XCTAssertNil(kind("zsh", "/bin/zsh"))
    }

    func testNeedsArgs() {
        XCTAssertTrue(LeftoverClassifier.needsArgs(name: "tsx", path: "/x/tsx"))
        XCTAssertTrue(LeftoverClassifier.needsArgs(name: "Google Chrome", path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "Google Chrome Helper", path: "/Applications/Google Chrome.app/x"))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "zsh", path: "/bin/zsh"))
    }

    func testServerKinds() {
        XCTAssertTrue(LeftoverClassifier.canBeServer(kindLabel: "Dev server"))
        XCTAssertFalse(LeftoverClassifier.canBeServer(kindLabel: "Headless Chrome"))
    }
}

final class LeftoverGuardsTests: XCTestCase {
    private func reason(_ p: ProcInfo, ancestors: [ProcInfo] = [], own: Int32 = 999) -> String? {
        LeftoverGuards.reason(for: p, ancestors: ancestors, ownPid: own)
    }

    func testTmuxScreenZellij() {
        let target = proc(10, 9)
        XCTAssertEqual(reason(target, ancestors: [proc(9, 8, "tmux")]), "Running in tmux")
        XCTAssertEqual(reason(target, ancestors: [proc(9, 8, "screen")]), "Running in screen")
        XCTAssertEqual(reason(target, ancestors: [proc(9, 8, "zellij")]), "Running in zellij")
    }

    func testACodexServiceInUseIsGuarded() {
        let service = proc(10, 1, "codex", kind: .codexAppServer, leftover: LeftoverClassifier.codexAppServer)
        XCTAssertNil(reason(service))
        XCTAssertEqual(LeftoverGuards.reason(for: service, ancestors: [], ownPid: 999, inUseCodexService: [10]),
                       "Codex helper in use")
        XCTAssertEqual(LeftoverGuards.codexServiceInUse, "Codex helper in use")
        // Only the pids in the set: another Codex process is not covered by it.
        XCTAssertNil(LeftoverGuards.reason(for: proc(11, 1, "codex", kind: .codexAppServer), ancestors: [],
                                           ownPid: 999, inUseCodexService: [10]))
        // Keel itself stays first.
        XCTAssertEqual(LeftoverGuards.reason(for: service, ancestors: [], ownPid: 10, inUseCodexService: [10]),
                       "Keel itself")
    }

    func testSupervisors() {
        let target = proc(10, 9)
        XCTAssertEqual(reason(target, ancestors: [proc(9, 8, "pm2")]), "Managed by pm2")
        XCTAssertEqual(reason(target, ancestors: [proc(9, 8, "node", cmd: "node /usr/lib/node_modules/pm2/bin/pm2-runtime app.js")]), "Managed by pm2")
        XCTAssertEqual(reason(target, ancestors: [proc(9, 8, "nodemon")]), "Managed by nodemon")
        XCTAssertEqual(reason(proc(10, 1, "supervisord")), "Managed by supervisord")
        XCTAssertEqual(reason(proc(10, 1, "foreman")), "Managed by foreman")
        XCTAssertEqual(reason(proc(10, 1, "overmind")), "Managed by overmind")
    }

    func testLaunchdManaged() {
        XCTAssertEqual(reason(proc(10, 1, "com.example.helper")), "Managed by launchd")
    }

    func testDocker() {
        XCTAssertEqual(reason(proc(10, 1, "com.docker.backend", path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")),
                       "Docker: stop the container instead")
        XCTAssertEqual(reason(proc(10, 1, "qemu-system-aarch64", path: "/opt/qemu")), "Docker: stop the container instead")
        XCTAssertEqual(reason(proc(10, 1, "vpnkit", path: "/x/vpnkit")), "Docker: stop the container instead")
    }

    func testWellKnownServices() {
        for n in ["postgres", "redis-server", "mysqld", "mongod", "nginx", "httpd", "ollama", "memcached", "elasticsearch"] {
            XCTAssertEqual(reason(proc(10, 1, n, path: "/opt/\(n)")), "Background service", n)
        }
    }

    func testSystemPaths() {
        for path in ["/System/Library/x", "/usr/libexec/x", "/usr/sbin/x", "/sbin/x", "/Library/Apple/x"] {
            XCTAssertEqual(reason(proc(10, 1, "x", path: path)), "macOS process", path)
        }
    }

    func testTendItselfAndLowPids() {
        XCTAssertEqual(reason(proc(999, 1, "Keel"), own: 999), "Keel itself")
        XCTAssertEqual(reason(proc(1, 0, "launchd")), "macOS process")
    }

    func testPlainNodeHasNoGuard() {
        XCTAssertNil(reason(proc(10, 1, "node", cmd: "node server.js")))
    }
}

final class IdleTrackerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let hour: TimeInterval = 3_600

    func testFirstSightStartsClockNow() {
        let start = now.addingTimeInterval(-60)
        let s = IdleTracker.update(previous: nil, cpuNanos: 5_000_000_000, cpuPercent: 0, startDate: start,
                                   threshold: hour, now: now)
        XCTAssertEqual(s.lastChange, now)
    }

    func testOldAndQuietIsIdleSinceStart() {
        let start = now.addingTimeInterval(-3 * hour)
        let s = IdleTracker.update(previous: nil, cpuNanos: 500_000_000, cpuPercent: 0, startDate: start,
                                   threshold: hour, now: now)
        XCTAssertEqual(s.lastChange, start)
        XCTAssertTrue(IdleTracker.isIdle(s, threshold: hour, now: now))
    }

    func testOldButBusyStartsClockNow() {
        let start = now.addingTimeInterval(-3 * hour)
        let s = IdleTracker.update(previous: nil, cpuNanos: 5_000_000_000, cpuPercent: 0, startDate: start,
                                   threshold: hour, now: now)
        XCTAssertEqual(s.lastChange, now)
    }

    func testUnchangedCpuKeepsClockAndChangedCpuResets() {
        let first = IdleState(lastCpuNanos: 100, lastChange: now.addingTimeInterval(-2 * hour))
        let same = IdleTracker.update(previous: first, cpuNanos: 100, cpuPercent: 0, startDate: now, threshold: hour, now: now)
        XCTAssertEqual(same.lastChange, first.lastChange)
        XCTAssertTrue(IdleTracker.isIdle(same, threshold: hour, now: now))
        let moved = IdleTracker.update(previous: first, cpuNanos: 101, cpuPercent: 0, startDate: now, threshold: hour, now: now)
        XCTAssertEqual(moved.lastChange, now)
        XCTAssertFalse(IdleTracker.isIdle(moved, threshold: hour, now: now))
    }

    func testBusyTracking() {
        let busy = IdleTracker.update(previous: nil, cpuNanos: 1, cpuPercent: 5, startDate: now, threshold: hour, now: now)
        XCTAssertTrue(IdleTracker.wasBusyRecently(busy, now: now.addingTimeInterval(100)))
        XCTAssertFalse(IdleTracker.wasBusyRecently(busy, now: now.addingTimeInterval(130)))
        XCTAssertFalse(IdleTracker.wasBusyRecently(nil, now: now))
    }

    func testServerUnusedAfterThreshold() {
        var state = ServerActivity.update(previous: nil, snapshot: SocketSnapshot(listenPort: 3000, established: 0), now: now)
        XCTAssertNil(ServerActivity.unusedPort(state, threshold: hour, now: now))
        // No socket check this scan: state is kept.
        state = ServerActivity.update(previous: state, snapshot: nil, now: now.addingTimeInterval(2 * hour))
        XCTAssertEqual(ServerActivity.unusedPort(state, threshold: hour, now: now.addingTimeInterval(2 * hour)), 3000)
        // A client connects: the clock restarts.
        state = ServerActivity.update(previous: state, snapshot: SocketSnapshot(listenPort: 3000, established: 1),
                                      now: now.addingTimeInterval(2 * hour))
        XCTAssertNil(ServerActivity.unusedPort(state, threshold: hour, now: now.addingTimeInterval(2 * hour + 10)))
    }

    func testPortByteOrder() {
        // 3000 = 0x0BB8 in network order is stored as 0xB80B when read as a little-endian value.
        XCTAssertEqual(SocketMath.port(fromNetworkOrder: 0xB80B), 3000)
        XCTAssertEqual(SocketMath.port(fromNetworkOrder: 0x5000), 80)
        XCTAssertEqual(SocketMath.port(fromNetworkOrder: 0x0050), 20480)
    }
}

final class AbandonRulesTests: XCTestCase {
    func testParentExited() {
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: false)), .parentExited)
    }

    func testAnOrphanAloneOnItsTerminalBeatsParentExited() {
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: true)), .terminalUnused)
    }

    func testAnOrphanInATabThatIsStillOpenIsNotAbandoned() {
        // macOS takes the terminal away from a closed tab's processes, so an orphan whose terminal the tab's
        // shell still uses was started with `(cmd &)` or `nohup cmd &` in a tab that is open.
        XCTAssertNil(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: true, terminalInUse: true)))
    }

    func testALaunchdJobIsNotAbandoned() {
        // A LaunchAgent (`node` or `python` script): parent launchd, no terminal, its own session leader.
        XCTAssertNil(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: false, sessionLeader: true)))
        // Not a session leader: a `nohup cmd &` from a tab that has closed.
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: false, sessionLeader: false)), .parentExited)
        // A session leader that still has a terminal is not launchd's.
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: true, sessionLeader: true)), .terminalUnused)
    }

    func testAgentExitedBeatsEverything() {
        let input = AbandonInput(ppid: 1, hadTTY: true, exitedAgentLabel: "Claude Code", unusedServerPort: 3000)
        XCTAssertEqual(AbandonRules.decide(input), .agentExited(label: "Claude Code"))
        // Also over "open tab" and "launchd": a command the agent started that outlived it (an agent may
        // start commands in a session of their own).
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: true, exitedAgentLabel: "Codex",
                                                        terminalInUse: true)), .agentExited(label: "Codex"))
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 1, hadTTY: false, exitedAgentLabel: "Codex",
                                                        sessionLeader: true)), .agentExited(label: "Codex"))
    }

    func testTerminalsInUse() {
        let shell = proc(9, 50, "zsh", path: "/bin/zsh", ttyDev: 7)   // its parent `login` is root's: not listed
        let orphan = proc(10, 1, "node", ttyDev: 7)
        let lonelyOrphan = proc(20, 1, "npm", ttyDev: 8)
        let kidOfLonely = proc(21, 20, "node", ttyDev: 8)
        let procs = [shell, orphan, lonelyOrphan, kidOfLonely]
        let byPid = Dictionary(uniqueKeysWithValues: procs.map { ($0.pid, $0) })
        // Tab 7 has its shell. On terminal 8 there is only an orphan and its own child: the child does not
        // keep the terminal "in use" (it would keep any orphan's terminal open by itself).
        XCTAssertEqual(AbandonRules.terminalsInUse(procs: procs, byPid: byPid), [7])
        // Zombies and processes without a terminal never count.
        let zombieShell = proc(30, 50, "zsh", zombie: true, ttyDev: 9)
        XCTAssertTrue(AbandonRules.terminalsInUse(procs: [zombieShell, proc(31, 50, "zsh")], byPid: [:]).isEmpty)
    }

    func testUnusedServerWithLiveParent() {
        XCTAssertEqual(AbandonRules.decide(AbandonInput(ppid: 500, hadTTY: true, unusedServerPort: 3000)), .unusedServer(port: 3000))
    }

    func testLiveParentIsNotAbandoned() {
        XCTAssertNil(AbandonRules.decide(AbandonInput(ppid: 500, hadTTY: true)))
    }

    func testBusyLiveParentBlocksUnusedServer() {
        XCTAssertNil(AbandonRules.decide(AbandonInput(ppid: 500, hadTTY: true, unusedServerPort: 3000, parentBusy: true)))
    }

    func testReasonTexts() {
        XCTAssertEqual(AbandonReason.agentExited(label: "Codex").text, "Codex has closed")
        XCTAssertEqual(AbandonReason.agentExited(label: "").text, "Its agent has closed")
        XCTAssertEqual(AbandonReason.terminalUnused.text, "Nothing else runs in its terminal")
        XCTAssertEqual(AbandonReason.parentExited.text, "What started it has closed")
        XCTAssertEqual(AbandonReason.unusedServer(port: 3000).text, "Nothing has used it for a while")
        XCTAssertEqual(AbandonReason.codexServiceUnused.text, "No Codex session, app or editor is using it")
    }
}

final class LeftoverReasonTests: XCTestCase {
    func testDurations() {
        XCTAssertEqual(LeftoverReason.duration(42 * 60), "42m")
        XCTAssertEqual(LeftoverReason.duration(96 * 60), "1h 36m")
        XCTAssertEqual(LeftoverReason.duration(86_400), "1d")
        XCTAssertEqual(LeftoverReason.duration(2 * 86_400 + 5_000), "2d")
    }

    func testText() {
        XCTAssertEqual(LeftoverReason.text(abandon: .agentExited(label: "Agent"), idleSeconds: 96 * 60), "Agent has closed · quiet for 1h 36m")
        XCTAssertEqual(LeftoverReason.text(abandon: .terminalUnused, idleSeconds: 86_400), "Nothing else runs in its terminal · quiet for 1d")
        // Under a minute: no "quiet for 0m".
        XCTAssertEqual(LeftoverReason.text(abandon: .parentExited, idleSeconds: 59), "What started it has closed")
        XCTAssertEqual(LeftoverReason.text(abandon: .unusedServer(port: 3000), idleSeconds: 3 * 3_600 + 8 * 60),
                       "Nothing has used it for 3h 8m")
    }

    func testZombieText() {
        XCTAssertEqual(LeftoverReason.zombieText(parentName: "zsh"), "Already finished · waiting for zsh to clear it")
    }
}

final class OriginResolverTests: XCTestCase {
    func testEnvMapping() {
        XCTAssertEqual(OriginResolver.fromEnv(["CLAUDECODE": "1"]), "Claude Code")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "vscode"]), "VS Code or Cursor")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "vscode", "__CFBundleIdentifier": "com.todesktop.230313mzl4w4u92"]), "Cursor")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "Apple_Terminal"]), "Terminal")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "iTerm.app"]), "iTerm2")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "ghostty"]), "Ghostty")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "WarpTerminal"]), "Warp")
        XCTAssertNil(OriginResolver.fromEnv([:]))
        XCTAssertEqual(OriginResolver.fromEnv(["CLAUDECODE": "1", "TERM_PROGRAM": "ghostty"]), "Claude Code")
    }

    func testChainPrefersAgentThenApp() {
        let agent = proc(5, 4, "claude", path: "/usr/local/bin/claude", kind: .claudeCode, cwd: "/code/dunder")
        let term = proc(4, 1, "Terminal", path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal")
        XCTAssertEqual(OriginResolver.fromChain([agent, term]), "Claude Code · dunder")
        XCTAssertEqual(OriginResolver.fromChain([term]), "Terminal")
        XCTAssertNil(OriginResolver.fromChain([proc(3, 1, "zsh", path: "/bin/zsh")]))
    }

    func testTheCodexServiceIsTheEndOfAChain() {
        // The first terminal `codex` starts the shared service, so the service sits below that session.
        // What the service started belongs to the service, not to the session that happened to start it.
        let session = proc(5, 1, "codex", path: "/usr/local/bin/codex", kind: .codex, cwd: "/code/dunder")
        let service = proc(6, 5, "codex", path: "/usr/local/bin/codex", kind: .codexAppServer)
        XCTAssertEqual(OriginResolver.fromChain([service, session]), "Codex helper")
        XCTAssertNil(OriginResolver.agentRoot(in: [service, session]))
        // Without the service in between, the session is the agent root.
        XCTAssertEqual(OriginResolver.agentRoot(in: [session])?.pid, 5)
    }

    func testEnvKeysAreKept() {
        XCTAssertTrue(ProcArgsParser.defaultEnvKeys.isSuperset(of: ["TERM_PROGRAM", "__CFBundleIdentifier", "CLAUDECODE", "VSCODE_PID"]))
    }
}

final class LeftoverGuardsSystemPathTests: XCTestCase {
    func testSystemPaths() {
        XCTAssertTrue(LeftoverGuards.isSystemPath("/System/Library/CoreServices/Finder.app"))
        XCTAssertTrue(LeftoverGuards.isSystemPath("/usr/libexec/something"))
        XCTAssertFalse(LeftoverGuards.isSystemPath("/Applications/Cursor.app"))
        XCTAssertFalse(LeftoverGuards.isSystemPath(""))
    }
}

final class LeftoverEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private let hour: TimeInterval = 3_600
    private let own: Int32 = 999

    private func run(_ engine: inout LeftoverEngine, _ procs: [ProcInfo], at offset: TimeInterval,
                     sockets: [Int32: SocketSnapshot] = [:]) -> [Leftover] {
        engine.update(procs: procs, sockets: sockets, idleThreshold: hour, ownPid: own, now: t0.addingTimeInterval(offset))
    }

    func testOrphanBecomesStaleOnlyAfterIdleThreshold() {
        var engine = LeftoverEngine()
        let orphan = proc(10, 1, "node", cmd: "node ctx-mcp", leftover: "MCP server", start: 1_000)
        // First sight: not idle yet (the process is old but used plenty of CPU).
        var result = run(&engine, [orphan], at: 0)
        XCTAssertEqual(result.count, 1)
        XCTAssertFalse(result[0].isIdle)
        XCTAssertEqual(result[0].reasonText, "What started it has closed")
        // Same CPU for 61 minutes: stale.
        result = run(&engine, [orphan], at: 61 * 60)
        XCTAssertTrue(result[0].isIdle)
        XCTAssertEqual(result[0].reasonText, "What started it has closed · quiet for 1h 1m")
        // CPU moved: idle clock resets.
        var busy = orphan
        busy.cpuNanos += 1_000
        result = run(&engine, [busy], at: 62 * 60)
        XCTAssertFalse(result[0].isIdle)
    }

    func testLiveParentMeansNoLeftover() {
        var engine = LeftoverEngine()
        let shell = proc(9, 1, "zsh", path: "/bin/zsh")
        let child = proc(10, 9, "node", cmd: "node server.js", leftover: "Node script")
        XCTAssertTrue(run(&engine, [shell, child], at: 0).isEmpty)
        XCTAssertTrue(run(&engine, [shell, child], at: 3 * hour).isEmpty)
    }

    func testAnOrphanAloneOnItsTerminalSaysSoAndNeverThatTheTerminalClosed() {
        var engine = LeftoverEngine()
        let p = proc(10, 1, "node", cmd: "node a.js", leftover: "Node script", ttyDev: 7)
        let text = run(&engine, [p], at: 0)[0].reasonText
        XCTAssertTrue(text.hasPrefix("Nothing else runs in its terminal"))
        XCTAssertFalse(text.contains("closed"))
    }

    func testAnOrphanInAnOpenTabIsNotALeftoverButQuiet() {
        // `npx http-server &` in a tab that is still open: the tab's shell is on the same terminal.
        var engine = LeftoverEngine()
        let shell = proc(9, 50, "zsh", path: "/bin/zsh", ttyDev: 7)
        let server = proc(10, 1, "node", cmd: "node http-server", leftover: "Dev server", ttyDev: 7)
        let listening: [Int32: SocketSnapshot] = [10: SocketSnapshot(listenPort: 8080, established: 0)]
        XCTAssertTrue(run(&engine, [shell, server], at: 0, sockets: listening).isEmpty)
        XCTAssertTrue(run(&engine, [shell, server], at: 3 * hour, sockets: listening).isEmpty)
        // Somebody's running work: "Quiet for a while" lists it, with its own stop icon.
        XCTAssertEqual(engine.quiet.map { $0.pid }, [10])
        XCTAssertEqual(engine.quiet.first?.port, 8080)
    }

    func testTheSameOrphanIsALeftoverOnceItsTabCloses() {
        // The tab closed: macOS took the terminal away (no tty), and its shell is gone.
        var engine = LeftoverEngine()
        let server = proc(10, 1, "node", cmd: "node http-server", leftover: "Dev server")
        _ = run(&engine, [server], at: 0)
        let later = run(&engine, [server], at: 2 * hour)
        XCTAssertEqual(later.count, 1)
        XCTAssertTrue(later[0].isStoppableStale)
        XCTAssertTrue(later[0].reasonText.hasPrefix("What started it has closed"))
        XCTAssertTrue(engine.quiet.isEmpty)
    }

    func testALaunchAgentIsNeverALeftover() {
        // A user's own LaunchAgent running a node script: parent launchd, no terminal, its own session.
        var engine = LeftoverEngine()
        let agent = proc(10, 1, "node", cmd: "node /Users/x/bin/sync.js", leftover: "Node script", leader: true)
        XCTAssertTrue(run(&engine, [agent], at: 0).isEmpty)
        XCTAssertTrue(run(&engine, [agent], at: 5 * hour).isEmpty)
        XCTAssertTrue(engine.quiet.isEmpty, "launchd's: not offered anywhere")
    }

    func testWhatALaunchAgentStartedIsNeverALeftover() {
        // A LaunchAgent runs `zsh -lc "npm run dev"`: the dev server below it listens with no client for hours.
        var engine = LeftoverEngine()
        let job = proc(9, 1, "zsh", path: "/bin/zsh", leader: true)
        let npm = proc(10, 9, "npm", cmd: "npm run dev", leftover: "Dev server")
        let vite = proc(11, 10, "node", cmd: "node vite", leftover: "Dev server")
        let listening: [Int32: SocketSnapshot] = [11: SocketSnapshot(listenPort: 5173, established: 0)]
        XCTAssertTrue(run(&engine, [job, npm, vite], at: 0, sockets: listening).isEmpty)
        XCTAssertTrue(run(&engine, [job, npm, vite], at: 3 * hour, sockets: listening).isEmpty)
        XCTAssertTrue(engine.quiet.isEmpty, "launchd's: not offered anywhere")
        // The same tree below an app (Dock and Finder start apps the same way) is judged as usual.
        var engine2 = LeftoverEngine()
        let app = proc(9, 1, "Cursor", path: "/Applications/Cursor.app/Contents/MacOS/Cursor", leader: true)
        _ = run(&engine2, [app, npm, vite], at: 0, sockets: listening)
        let later = run(&engine2, [app, npm, vite], at: 3 * hour, sockets: listening)
        XCTAssertEqual(later.map { $0.pid }, [11])
    }

    func testAnAgentsCommandInItsOwnSessionIsStillALeftoverWhenTheAgentCloses() {
        // An agent may start a command in a session of its own. Once the agent is gone it looks like a
        // launchd job, but Keel saw it under the agent: "Claude Code has closed" wins.
        var engine = LeftoverEngine()
        let term = proc(4, 1, "Terminal", path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal")
        let agent = proc(5, 4, "claude", path: "/usr/local/bin/claude", kind: .claudeCode, start: 500, cwd: "/code/dunder")
        let child = proc(10, 5, "node", cmd: "node ctx-mcp", leftover: "MCP server", leader: true)
        XCTAssertTrue(run(&engine, [term, agent, child], at: 0).isEmpty)
        var orphan = child
        orphan.ppid = 1
        let result = run(&engine, [orphan], at: 10)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].reasonText.hasPrefix("Claude Code has closed"))
    }

    func testABusyChildKeepsALeftoverNotQuietAndItsRowSaysNoQuietTime() {
        // `npm run dev` left by a closed agent: npm itself has done nothing for 2 hours, but the dev server
        // below it is busy. Not idle, so not in the bulk stop, and no "quiet for 2h" beside "Not quiet yet".
        var engine = LeftoverEngine()
        let npm = proc(10, 1, "npm", cmd: "npm run dev", leftover: "Node script")
        var vite = proc(11, 10, "node", cmd: "node vite")
        _ = run(&engine, [npm, vite], at: 0)
        vite.cpuPercent = 12
        let result = run(&engine, [npm, vite], at: 2 * hour)
        XCTAssertEqual(result.count, 1)
        XCTAssertFalse(result[0].isIdle)
        XCTAssertFalse(result[0].isStoppableStale)
        XCTAssertEqual(result[0].idleSeconds, 0)
        XCTAssertEqual(result[0].reasonText, "What started it has closed")
        // Quiet again (a candidate child with its own clock): the row's quiet time is the tree's, not npm's.
        var engine2 = LeftoverEngine()
        let worker = proc(12, 10, "node", cmd: "node worker.js", leftover: "Node script", start: 2_000)
        _ = run(&engine2, [npm, worker], at: 0)
        var moved = worker
        moved.cpuNanos += 1_000
        _ = run(&engine2, [npm, moved], at: 2 * hour)
        let later = run(&engine2, [npm, moved], at: 3 * hour + 60)
        XCTAssertTrue(later[0].isIdle)
        XCTAssertEqual(later[0].idleSeconds, Int(hour + 60))
    }

    func testAgentExited() {
        var engine = LeftoverEngine()
        let agent = proc(5, 4, "claude", path: "/usr/local/bin/claude", kind: .claudeCode, start: 500, cwd: "/code/dunder")
        let term = proc(4, 1, "Terminal", path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal")
        let child = proc(10, 5, "node", cmd: "node ctx-mcp", leftover: "MCP server")
        XCTAssertTrue(run(&engine, [term, agent, child], at: 0).isEmpty)
        // The agent (and its terminal) are gone; the child was adopted by launchd.
        var orphan = child
        orphan.ppid = 1
        let result = run(&engine, [orphan], at: 10)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].reasonText.hasPrefix("Claude Code has closed"))
        XCTAssertEqual(result[0].origin, "Claude Code · dunder")
    }

    func testOriginFallsBackToEnvThenUnknown() {
        var engine = LeftoverEngine()
        var withEnv = proc(10, 1, "node", leftover: "Node script")
        withEnv.envOrigin = "Ghostty"
        XCTAssertEqual(run(&engine, [withEnv], at: 0)[0].origin, "Ghostty")
        var engine2 = LeftoverEngine()
        XCTAssertEqual(run(&engine2, [proc(11, 1, "node", leftover: "Node script")], at: 0)[0].origin, "Unknown origin")
    }

    func testUnusedServerNeedsIdleToo() {
        var engine = LeftoverEngine()
        let shell = proc(9, 1, "zsh", path: "/bin/zsh")
        let server = proc(10, 9, "node", cmd: "node server.js", leftover: "Dev server")
        let listening: [Int32: SocketSnapshot] = [10: SocketSnapshot(listenPort: 3000, established: 0)]
        XCTAssertTrue(run(&engine, [shell, server], at: 0, sockets: listening).isEmpty)
        let later = run(&engine, [shell, server], at: 3 * hour, sockets: listening)
        XCTAssertEqual(later.count, 1)
        XCTAssertEqual(later[0].port, 3000)
        XCTAssertEqual(later[0].reasonText, "Nothing has used it for 3h 0m")
        XCTAssertTrue(later[0].isIdle)
    }

    func testGuardedProcessIsNeverALeftover() {
        var engine = LeftoverEngine()
        let tmux = proc(8, 1, "tmux", path: "/opt/homebrew/bin/tmux")
        let server = proc(10, 8, "node", cmd: "node server.js", leftover: "Dev server")
        let sockets: [Int32: SocketSnapshot] = [10: SocketSnapshot(listenPort: 3000, established: 0)]
        _ = run(&engine, [tmux, server], at: 0, sockets: sockets)
        XCTAssertTrue(run(&engine, [tmux, server], at: 5 * hour, sockets: sockets).isEmpty)
    }

    func testZombieIsListedNotIdle() {
        var engine = LeftoverEngine()
        let parent = proc(9, 1, "zsh", path: "/bin/zsh")
        let z = proc(10, 9, "defunct", zombie: true)
        // A zombie is only listed once it has been around for a few seconds.
        XCTAssertTrue(run(&engine, [parent, z], at: 0).isEmpty)
        let result = run(&engine, [parent, z], at: LeftoverEngine.zombieMinSeconds)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].isZombie)
        XCTAssertEqual(result[0].reasonText, "Already finished · waiting for zsh to clear it")
        XCTAssertFalse(result[0].isStoppableStale)
    }

    func testBriefZombieNeverAppearsAndIsForgotten() {
        var engine = LeftoverEngine()
        let parent = proc(9, 1, "zsh", path: "/bin/zsh")
        let z = proc(10, 9, "defunct", zombie: true)
        XCTAssertTrue(run(&engine, [parent, z], at: 0).isEmpty)
        XCTAssertTrue(run(&engine, [parent, z], at: 2).isEmpty)
        // Collected by its parent before 5 s: gone, and nothing is remembered about it.
        XCTAssertTrue(run(&engine, [parent], at: 3).isEmpty)
        XCTAssertEqual(engine.trackedCount, 0)
    }

    func testUnusedServerInAnOpenTerminalIsNotALeftover() {
        // Someone's dev server in a terminal tab they still have open: it is "Idle for a while" material
        // (a quiet process with its own stop icon), never a leftover and never part of Clean up all.
        var engine = LeftoverEngine()
        let shell = proc(9, 1, "zsh", path: "/bin/zsh")
        let server = proc(10, 9, "node", cmd: "node server.js", leftover: "Dev server", tty: true)
        let listening: [Int32: SocketSnapshot] = [10: SocketSnapshot(listenPort: 3000, established: 0)]
        _ = run(&engine, [shell, server], at: 0, sockets: listening)
        let later = run(&engine, [shell, server], at: 3 * hour, sockets: listening)
        XCTAssertTrue(later.isEmpty)
        XCTAssertEqual(engine.quiet.map { $0.pid }, [10])
        XCTAssertEqual(engine.quiet.first?.port, 3000)
    }

    func testUnusedServerWithoutATerminalIsStillALeftover() {
        // Started by something that is not a terminal (an editor task, a script): not open anywhere.
        var engine = LeftoverEngine()
        let shell = proc(9, 1, "zsh", path: "/bin/zsh")
        let server = proc(10, 9, "node", cmd: "node server.js", leftover: "Dev server", tty: false)
        let listening: [Int32: SocketSnapshot] = [10: SocketSnapshot(listenPort: 3000, established: 0)]
        _ = run(&engine, [shell, server], at: 0, sockets: listening)
        let later = run(&engine, [shell, server], at: 3 * hour, sockets: listening)
        XCTAssertEqual(later.count, 1)
        XCTAssertTrue(later[0].isStoppableStale)
    }

    func testOrphanedServerAloneOnItsTerminalIsStillStale() {
        // Parent gone (ppid 1) and nothing else on its terminal (no shell of an open tab): abandoned.
        var engine = LeftoverEngine()
        let orphan = proc(10, 1, "node", cmd: "node server.js", leftover: "Dev server", ttyDev: 7)
        _ = run(&engine, [orphan], at: 0)
        let later = run(&engine, [orphan], at: 2 * hour)
        XCTAssertTrue(later[0].isStoppableStale)
    }

    func testOrphanedServerWithTheTabsShellOnItsTerminalIsNotStale() {
        // Same server, but the tab's shell is still on that terminal: the tab is open.
        var engine = LeftoverEngine()
        let shell = proc(9, 50, "zsh", path: "/bin/zsh", ttyDev: 7)
        let orphan = proc(10, 1, "node", cmd: "node server.js", leftover: "Dev server", ttyDev: 7)
        _ = run(&engine, [shell, orphan], at: 0)
        XCTAssertTrue(run(&engine, [shell, orphan], at: 2 * hour).isEmpty)
        // The shell exits (the tab closes): macOS clears the terminal, and it becomes a leftover after all.
        var closed = orphan
        closed.ttyDev = nil
        closed.hasTTY = false
        let later = run(&engine, [closed], at: 2 * hour + 60)
        XCTAssertEqual(later.count, 1)
        XCTAssertTrue(later[0].isStoppableStale)
    }

    func testLeftoversAreOrderedByAgeNotSize() {
        var engine = LeftoverEngine()
        let older = proc(30, 1, "node", leftover: "Node script", start: 500, mb: 10)
        let newerBig = proc(20, 1, "node", leftover: "Node script", start: 900, mb: 900)
        let sameAgeLowPid = proc(10, 1, "node", leftover: "Node script", start: 900, mb: 5)
        let result = run(&engine, [newerBig, older, sameAgeLowPid], at: 0)
        XCTAssertEqual(result.map { $0.pid }, [30, 10, 20])
    }

    func testStateIsPrunedForDeadProcesses() {
        var engine = LeftoverEngine()
        _ = run(&engine, [proc(10, 1, "node", leftover: "Node script")], at: 0)
        XCTAssertGreaterThan(engine.trackedCount, 0)
        _ = run(&engine, [], at: 10)
        XCTAssertEqual(engine.trackedCount, 0)
    }

    func testPidReuseIsADifferentProcess() {
        var engine = LeftoverEngine()
        let first = proc(10, 1, "node", leftover: "Node script", start: 1_000)
        _ = run(&engine, [first], at: 0)
        let reused = proc(10, 1, "node", leftover: "Node script", start: 7_777)
        let result = run(&engine, [reused], at: 2 * hour)
        XCTAssertFalse(result[0].isIdle, "a new process starts a new idle clock")
    }
}

final class StopPlanTests: XCTestCase {
    private func target(_ pid: Int32, start: UInt64 = 100, name: String = "node", zombie: Bool = false,
                        protected: String? = nil) -> StopTarget {
        StopTarget(pid: pid, startSec: start, name: name, footprint: 1_048_576, detail: "x",
                   isZombie: zombie, protectedReason: protected)
    }

    func testStoppableExcludesZombiesProtectedOwnAndLowPids() {
        let list = [target(10), target(11, zombie: true), target(12, protected: "Running in tmux"),
                    target(999), target(1), target(0)]
        XCTAssertEqual(StopPlan.stoppable(list, ownPid: 999).map { $0.pid }, [10])
    }

    func testIdentityRecheck() {
        let t = target(10)
        let ok = ProcIdentity(startSec: 100, uid: 501, name: "node")
        XCTAssertTrue(StopPlan.isSameProcess(t, current: ok, myUid: 501))
        XCTAssertFalse(StopPlan.isSameProcess(t, current: nil, myUid: 501))
        XCTAssertFalse(StopPlan.isSameProcess(t, current: ProcIdentity(startSec: 101, uid: 501, name: "node"), myUid: 501))
        XCTAssertFalse(StopPlan.isSameProcess(t, current: ProcIdentity(startSec: 100, uid: 0, name: "node"), myUid: 501))
        XCTAssertFalse(StopPlan.isSameProcess(t, current: ProcIdentity(startSec: 100, uid: 501, name: "python"), myUid: 501))
    }

    func testVerifiedUsesFakeProcessTable() {
        let table: [Int32: ProcIdentity] = [
            10: ProcIdentity(startSec: 100, uid: 501, name: "node"),
            11: ProcIdentity(startSec: 555, uid: 501, name: "node")      // pid reused
        ]
        let list = [target(10), target(11), target(12)]
        let verified = StopPlan.verified(list, ownPid: 999, myUid: 501) { table[$0] }
        XCTAssertEqual(verified.map { $0.pid }, [10])
    }

    func testSurvivors() {
        let sent = [target(10), target(11)]
        let table: [Int32: ProcIdentity] = [11: ProcIdentity(startSec: 100, uid: 501, name: "node")]
        XCTAssertEqual(StopPlan.survivors(of: sent, myUid: 501) { table[$0] }.map { $0.pid }, [11])
    }

    func testTexts() {
        XCTAssertEqual(StopPlan.resultText(stopped: 5, freedText: "1.2 GB"), "Stopped 5 · freed 1.2 GB")
        XCTAssertEqual(StopPlan.survivorTitle(count: 2), "2 didn't stop. Force quit?")
        XCTAssertEqual(StopPlan.survivorTitle(count: 1), "1 didn't stop. Force quit?")
    }
}

final class MemoryBreakdownTests: XCTestCase {
    private let gb: UInt64 = 1_073_741_824

    func testSegmentsOrderAndRemainder() {
        let apps = [(name: "a", bytes: 1 * gb), (name: "b", bytes: 5 * gb), (name: "c", bytes: 3 * gb),
                    (name: "d", bytes: 2 * gb), (name: "e", bytes: gb / 2), (name: "f", bytes: 4 * gb)]
        let segs = MemoryBreakdown.segments(apps: apps, agentBytes: gb, leftoverBytes: gb / 2, used: 30 * gb)
        XCTAssertEqual(segs.map { $0.name }, ["b", "f", "c", "d", "AI agents", "Leftovers", "Everything else"])
        XCTAssertEqual(segs[0].kind, .app(rank: 0))
        XCTAssertEqual(segs[3].kind, .app(rank: 3))
        XCTAssertEqual(segs.last?.bytes, 30 * gb - (5 + 4 + 3 + 2 + 1) * gb - gb / 2)
    }

    func testEmptyPartsAreOmitted() {
        let segs = MemoryBreakdown.segments(apps: [], agentBytes: 0, leftoverBytes: 0, used: 10 * gb)
        XCTAssertEqual(segs.map { $0.name }, ["Everything else"])
    }

    func testRankOrderKeepsTheLegendSteadyWhenSizesChange() {
        // A is now bigger than B, but B was ranked first when the panel opened: B stays first.
        let apps = [(name: "A", bytes: 6 * gb), (name: "B", bytes: 5 * gb), (name: "C", bytes: gb)]
        let steady = MemoryBreakdown.segments(apps: apps, agentBytes: 0, leftoverBytes: 0, used: 20 * gb,
                                              rankOrder: ["B", "A"])
        XCTAssertEqual(steady.map { $0.name }, ["B", "A", "Everything else"])
        XCTAssertEqual(steady[0].kind, .app(rank: 0))
        XCTAssertEqual(steady[1].kind, .app(rank: 1))
        // Without a rank order the biggest comes first, as before.
        let live = MemoryBreakdown.segments(apps: apps, agentBytes: 0, leftoverBytes: 0, used: 20 * gb)
        XCTAssertEqual(live.map { $0.name }, ["A", "B", "C", "Everything else"])
    }

    func testRankOrderSkipsMissingAppsAndCapsAtFour() {
        let apps = [(name: "A", bytes: gb), (name: "B", bytes: gb), (name: "C", bytes: gb),
                    (name: "D", bytes: gb), (name: "E", bytes: gb)]
        let segs = MemoryBreakdown.segments(apps: apps, agentBytes: 0, leftoverBytes: 0, used: 5 * gb,
                                            rankOrder: ["Gone", "E", "D", "C", "B", "A"])
        XCTAssertEqual(segs.map { $0.name }, ["E", "D", "C", "B"] + ["Everything else"])
        XCTAssertEqual(MemoryBreakdown.largest(apps).count, 4)
    }

    func testRankAndSizeLevel() {
        let apps = [(name: "a", bytes: gb), (name: "b", bytes: 2 * gb)]
        XCTAssertEqual(MemoryBreakdown.rank(of: "b", apps: apps), 0)
        XCTAssertEqual(MemoryBreakdown.rank(of: "a", apps: apps), 1)
        XCTAssertNil(MemoryBreakdown.rank(of: "z", apps: apps))
        XCTAssertEqual(MemoryBreakdown.sizeLevel(gb), 0)
        XCTAssertEqual(MemoryBreakdown.sizeLevel(2 * gb), 1)
        XCTAssertEqual(MemoryBreakdown.sizeLevel(4 * gb), 2)
    }

    func testCaption() {
        XCTAssertEqual(MemoryBreakdown.captionLine(app: 6 * gb, wired: 2 * gb, compressed: 3 * gb, cached: 5 * gb, swap: 4 * gb),
                       "App 6.0 · Wired 2.0 · Compressed 3.0 · Cached 5.0 GB · Swap 4.0 GB")
    }
}

final class ConfigLeftoverTests: XCTestCase {
    func testDefaultsAndSnapping() throws {
        XCTAssertEqual(Config().idleMinutes, 60)
        XCTAssertEqual(Config().menuBarMode, .limits)
        XCTAssertEqual(Config().warnAt, .elevated)
        let json = "{\"idleMinutes\":45,\"menuBarMode\":\"nonsense\",\"warnAt\":\"critical\"}"
        let c = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        XCTAssertEqual(c.idleMinutes, 30)
        XCTAssertEqual(c.menuBarMode, .limits)
        XCTAssertEqual(c.warnAt, .critical)
        XCTAssertEqual(Config.nearestIdleChoice(500), 120)
        XCTAssertEqual(c.idleThresholdSeconds, 1_800)
    }

    func testAppearanceDefaultsToSystemAndOldFilesStillLoad() throws {
        XCTAssertEqual(Config().appearance, .system)
        // A v0.2 file has no "appearance" key: it loads and follows macOS.
        let old = try JSONDecoder().decode(Config.self, from: Data("{\"staleDays\":9,\"warnAt\":\"critical\"}".utf8))
        XCTAssertEqual(old.appearance, .system)
        XCTAssertEqual(old.staleDays, 9)
        // Unknown values fall back to Match system instead of failing the whole file.
        let odd = try JSONDecoder().decode(Config.self, from: Data("{\"appearance\":\"sepia\"}".utf8))
        XCTAssertEqual(odd.appearance, .system)
        // Saved values round-trip.
        let light = Config(appearance: .light)
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(light)).appearance, .light)
        let system = try JSONDecoder().decode(Config.self, from: Data("{\"appearance\":\"system\"}".utf8))
        XCTAssertEqual(system.appearance, .system)
    }

    func testPressureLabelsUsePlainWords() {
        XCTAssertEqual(Pressure.warning.label, "Getting tight")
        XCTAssertEqual(Pressure.critical.label, "Very tight")
        XCTAssertEqual(Pressure.warning.sentence, "Memory is getting tight")
        XCTAssertEqual(Pressure.critical.sentence, "Memory is very tight")
    }

    func testWarnLevelOffDecodesAndOldValuesStillDo() throws {
        let off = try JSONDecoder().decode(Config.self, from: Data("{\"warnAt\":\"off\"}".utf8))
        XCTAssertEqual(off.warnAt, .off)
        let old = try JSONDecoder().decode(Config.self, from: Data("{\"warnAt\":\"elevated\"}".utf8))
        XCTAssertEqual(old.warnAt, .elevated)
        let junk = try JSONDecoder().decode(Config.self, from: Data("{\"warnAt\":\"loud\"}".utf8))
        XCTAssertEqual(junk.warnAt, .elevated)
    }
}
