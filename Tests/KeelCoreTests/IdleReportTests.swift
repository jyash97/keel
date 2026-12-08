// IdleReportTests.swift
// Unit tests for "Idle for a while": the engine's quiet candidates, the report rules (threshold,
// 200 MB floor, guards, leftovers, sessions with and without hooks, order), the notification
// bookkeeping (each item once, one batch, 6 hour pause) and the new Config switches.
import XCTest
@testable import KeelCore

private let mb: UInt64 = 1_048_576
private let hour: TimeInterval = 3_600
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func qproc(_ pid: Int32, _ ppid: Int32, _ name: String = "node", kind: ProcKind = .other,
                   leftover: String? = LeftoverClassifier.nodeScript, megabytes: UInt64 = 300,
                   cpuPercent: Double = 0, cpuNanos: UInt64 = 500_000_000, ageSeconds: Int = 7_200,
                   path: String = "/usr/local/bin/node", tty: Bool = true) -> ProcInfo {
    ProcInfo(pid: pid, ppid: ppid, startSec: UInt64(Int(t0.timeIntervalSince1970) - ageSeconds), name: name,
             path: path, footprint: megabytes * mb, cpuPercent: cpuPercent, kind: kind, command: name,
             commandLine: "", leftoverKind: leftover, hasTTY: tty, cpuNanos: cpuNanos)
}

private func session(_ pid: Int32, cwd: String = "/Users/x/dunder", kind: ProcKind = .claudeCode,
                     megabytes: UInt64 = 800, leftoverMegabytes: UInt64 = 0, status: SessionStatus = .idle,
                     since: Date? = nil, turnCpu: Double = 0, host: String? = "iTerm2",
                     startSecondsAgo: Int = 40_000, workCpu: Double? = nil) -> AgentSession {
    AgentSession(pid: pid, startSec: UInt64(Int(t0.timeIntervalSince1970) - startSecondsAgo), kind: kind, cwd: cwd,
                 configDir: nil, rootBytes: megabytes * mb / 2, totalBytes: megabytes * mb, cpuPercent: turnCpu,
                 mcpChildren: [], helperCount: 0, helperBytes: 0, status: status, host: host,
                 workCpuPercent: workCpu, statusSince: since, leftoverBytes: leftoverMegabytes * mb,
                 turnCpuPercent: turnCpu)
}

private func quietProcess(_ pid: Int32, _ name: String = "vite", kind: IdleKind = .devServer,
                          megabytes: UInt64 = 400, idle: Int = 4_000, origin: String = "Terminal") -> QuietProcess {
    QuietProcess(pid: pid, startSec: 1_000, name: name, kind: kind, origin: origin, idleSeconds: idle,
                 treeBytes: megabytes * mb,
                 targets: [StopTarget(pid: pid, startSec: 1_000, name: name, footprint: megabytes * mb, detail: "x")])
}

// MARK: - The engine's quiet candidates

final class QuietCandidateTests: XCTestCase {
    private let threshold: TimeInterval = hour

    private func run(_ procs: [ProcInfo], sockets: [Int32: SocketSnapshot] = [:], at now: Date = t0,
                     engine: inout LeftoverEngine) -> [Leftover] {
        engine.update(procs: procs, sockets: sockets, idleThreshold: threshold, ownPid: 1, now: now)
    }

    func testAnIdleScriptWithALiveParentIsQuietAndNotALeftover() {
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil), qproc(200, 100)]
        let leftovers = run(procs, engine: &engine)
        XCTAssertTrue(leftovers.isEmpty)
        XCTAssertEqual(engine.quiet.map { $0.pid }, [200])
        XCTAssertEqual(engine.quiet.first?.kind, .script)
        XCTAssertEqual(engine.quiet.first?.treeBytes, 300 * mb)
        XCTAssertGreaterThanOrEqual(engine.quiet.first?.idleSeconds ?? 0, 3_600)
    }

    func testAProcessThatJustStartedIsNotQuiet() {
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil), qproc(200, 100, cpuNanos: 2_000_000_000, ageSeconds: 60)]
        _ = run(procs, engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)
    }

    func testAProcessWhoseCpuTimeKeepsChangingIsNotQuiet() {
        var engine = LeftoverEngine()
        let parent = qproc(100, 1, "zsh", leftover: nil)
        _ = run([parent, qproc(200, 100, cpuNanos: 5_000_000_000)], at: t0, engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)   // first sight and busy before: the clock starts now
        _ = run([parent, qproc(200, 100, cpuNanos: 5_100_000_000)], at: t0.addingTimeInterval(2 * hour), engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)   // CPU time moved: the clock started again
        _ = run([parent, qproc(200, 100, cpuNanos: 5_100_000_000)], at: t0.addingTimeInterval(3 * hour + 10), engine: &engine)
        XCTAssertEqual(engine.quiet.map { $0.pid }, [200])
    }

    func testAnOrphanIsALeftoverNotQuiet() {
        var engine = LeftoverEngine()
        let leftovers = run([qproc(200, 1)], engine: &engine)
        XCTAssertEqual(leftovers.map { $0.pid }, [200])
        XCTAssertTrue(engine.quiet.isEmpty)
    }

    func testAProcessInsideAnAgentTreeIsNotListedOnItsOwn() {
        var engine = LeftoverEngine()
        let agent = qproc(100, 50, "claude", kind: .claudeCode, leftover: nil)
        _ = run([agent, qproc(200, 100)], engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)
    }

    func testGuardedProcessesAreNeverQuiet() {
        var engine = LeftoverEngine()
        let tmux = qproc(100, 1, "tmux", leftover: nil)
        _ = run([tmux, qproc(200, 100)], engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)
        var engine2 = LeftoverEngine()
        _ = run([qproc(100, 1, "zsh", leftover: nil), qproc(200, 100, "pm2", leftover: LeftoverClassifier.nodeScript)], engine: &engine2)
        XCTAssertTrue(engine2.quiet.isEmpty)
    }

    func testABusyChildMakesTheWholeTreeNotQuiet() {
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil), qproc(200, 100), qproc(300, 200, "esbuild", leftover: nil, cpuPercent: 12)]
        _ = run(procs, engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)
    }

    func testANestedCandidateIsFoldedIntoItsParentsRow() {
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil), qproc(200, 100, megabytes: 250), qproc(300, 200, megabytes: 150)]
        _ = run(procs, engine: &engine)
        XCTAssertEqual(engine.quiet.map { $0.pid }, [200])
        XCTAssertEqual(engine.quiet.first?.treeBytes, 400 * mb)
        // The stop list names the process first, then what it started.
        XCTAssertEqual(engine.quiet.first?.targets.map { $0.pid }, [200, 300])
    }

    func testAServerWithAClientIsInUse() {
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil), qproc(200, 100, leftover: LeftoverClassifier.devServer)]
        let leftovers = run(procs, sockets: [200: SocketSnapshot(listenPort: 3000, established: 1)], engine: &engine)
        XCTAssertTrue(leftovers.isEmpty)
        XCTAssertTrue(engine.quiet.isEmpty)
        // A client connected a moment ago: still in use a minute short of the threshold.
        let leftovers2 = run(procs, sockets: [200: SocketSnapshot(listenPort: 3000, established: 0)],
                             at: t0.addingTimeInterval(hour - 60), engine: &engine)
        XCTAssertTrue(leftovers2.isEmpty)
        XCTAssertTrue(engine.quiet.isEmpty)
    }

    func testAnUnusedServerOpenInATerminalIsQuietNotALeftover() {
        // A dev server nobody has talked to, in a terminal tab that is still open: not abandoned (a live
        // parent on a terminal), so it is listed here once it has been quiet for the threshold.
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil), qproc(200, 100, leftover: LeftoverClassifier.devServer)]
        _ = run(procs, sockets: [200: SocketSnapshot(listenPort: 3000, established: 1)], engine: &engine)
        let leftovers = run(procs, sockets: [200: SocketSnapshot(listenPort: 3000, established: 0)],
                            at: t0.addingTimeInterval(hour + 60), engine: &engine)
        XCTAssertTrue(leftovers.isEmpty)
        XCTAssertEqual(engine.quiet.map { $0.pid }, [200])
        XCTAssertEqual(engine.quiet.first?.port, 3000)
    }

    func testALeftoverBelowAQuietWrapperIsNotCountedTwice() {
        // `npm run dev`: npm -> sh -> vite. vite (no terminal) is a leftover and is listed there; the quiet
        // npm row must not count its memory or offer it as a stop target a second time.
        var engine = LeftoverEngine()
        let procs = [qproc(100, 1, "zsh", leftover: nil),
                     qproc(200, 100, "npm", megabytes: 250),
                     qproc(250, 200, "sh", leftover: nil, megabytes: 1),
                     qproc(300, 250, "node", leftover: LeftoverClassifier.devServer, megabytes: 300, tty: false)]
        _ = run(procs, sockets: [300: SocketSnapshot(listenPort: 3000, established: 1)], engine: &engine)
        let leftovers = run(procs, sockets: [300: SocketSnapshot(listenPort: 3000, established: 0)],
                            at: t0.addingTimeInterval(hour + 60), engine: &engine)
        XCTAssertEqual(leftovers.map { $0.pid }, [300])
        let wrapper = engine.quiet.first { $0.pid == 200 }
        XCTAssertNotNil(wrapper)
        XCTAssertEqual(wrapper?.treeBytes, 251 * mb)
        XCTAssertEqual(wrapper?.targets.map { $0.pid }, [200, 250])
    }

    func testAnUnusedServerUnderABusyParentIsQuiet() {
        var engine = LeftoverEngine()
        let parent = qproc(100, 1, "zsh", leftover: nil, cpuPercent: 30)
        let child = qproc(200, 100, leftover: LeftoverClassifier.devServer)
        _ = run([parent, child], sockets: [200: SocketSnapshot(listenPort: 3000, established: 1)], engine: &engine)
        let leftovers = run([parent, child], sockets: [200: SocketSnapshot(listenPort: 3000, established: 0)],
                            at: t0.addingTimeInterval(hour + 60), engine: &engine)
        XCTAssertTrue(leftovers.isEmpty)
        XCTAssertEqual(engine.quiet.map { $0.pid }, [200])
        XCTAssertEqual(engine.quiet.first?.port, 3000)
        XCTAssertEqual(engine.quiet.first?.kind, .devServer)
    }

    func testTypeCheckersAndDebuggersAreNotCovered() {
        XCTAssertNil(IdleKind.from(leftoverKind: LeftoverClassifier.typeChecker))
        XCTAssertNil(IdleKind.from(leftoverKind: LeftoverClassifier.debugger))
        XCTAssertNil(IdleKind.from(leftoverKind: LeftoverClassifier.agentCLI))
        XCTAssertEqual(IdleKind.from(leftoverKind: LeftoverClassifier.jestWorker), .testRunner)
        XCTAssertEqual(IdleKind.from(leftoverKind: LeftoverClassifier.headlessChrome), .browser)
    }

    func testQuietEntriesAreForgottenWhenTheProcessesGo() {
        var engine = LeftoverEngine()
        _ = run([qproc(100, 1, "zsh", leftover: nil), qproc(200, 100)], engine: &engine)
        XCTAssertFalse(engine.quiet.isEmpty)
        _ = run([], engine: &engine)
        XCTAssertTrue(engine.quiet.isEmpty)
        XCTAssertEqual(engine.trackedCount, 0)
    }
}

// MARK: - The report rules

final class IdleReportRulesTests: XCTestCase {
    // Sample pids start at 2: the report leaves out pid 1 (launchd) and 0 on purpose.


    private func items(sessions: [AgentSession] = [], clocks: [String: Date] = [:], quiet: [QuietProcess] = [],
                       threshold: TimeInterval = hour) -> [IdleItem] {
        IdleReportRules.items(sessions: sessions, quietClocks: clocks, quiet: quiet, thresholdSeconds: threshold, now: t0)
    }

    private func clock(for s: AgentSession, secondsAgo: Double) -> [String: Date] {
        [SessionActivity.key(pid: s.pid, startSec: s.startSec): t0.addingTimeInterval(-secondsAgo)]
    }

    // Threshold and floor

    func testProcessesNeedTheWholeThreshold() {
        XCTAssertEqual(items(quiet: [quietProcess(6, idle: 3_599)]).count, 0)
        XCTAssertEqual(items(quiet: [quietProcess(6, idle: 3_600)]).count, 1)
        XCTAssertEqual(items(quiet: [quietProcess(6, idle: 1_800)], threshold: 1_800).count, 1)
        XCTAssertEqual(items(quiet: [quietProcess(6, idle: 5_000)], threshold: 7_200).count, 0)
    }

    func testTheMemoryFloorIs200MB() {
        XCTAssertEqual(IdleReportRules.minimumBytes, 200 * mb)
        XCTAssertEqual(items(quiet: [quietProcess(6, megabytes: 199)]).count, 0)
        XCTAssertEqual(items(quiet: [quietProcess(6, megabytes: 200)]).count, 1)
    }

    // Sessions

    func testAnIdleSessionIsListedAfterTheThreshold() {
        let s = session(10)
        XCTAssertEqual(items(sessions: [s], clocks: clock(for: s, secondsAgo: 3_700)).count, 1)
        XCTAssertEqual(items(sessions: [s], clocks: clock(for: s, secondsAgo: 3_000)).count, 0)
        XCTAssertEqual(items(sessions: [s]).count, 0)   // no clock yet
    }

    func testExcludedSessionsAreLeftOut() {
        // Editor chats left behind have one group per editor (LeftBehindRules), so they are not listed here as well.
        let kept = session(10)
        let left = session(11)
        let clocks = clock(for: kept, secondsAgo: 9_000).merging(clock(for: left, secondsAgo: 9_000)) { a, _ in a }
        let all = IdleReportRules.items(sessions: [kept, left], quietClocks: clocks, quiet: [], thresholdSeconds: hour,
                                        now: t0)
        XCTAssertEqual(all.map { $0.pid }, [10, 11])
        let some = IdleReportRules.items(sessions: [kept, left], quietClocks: clocks, quiet: [quietProcess(6)],
                                         thresholdSeconds: hour, now: t0, excluding: [left.sessionKey])
        XCTAssertEqual(some.map { $0.pid }.sorted(), [6, 10])
    }

    func testWorkingAndNeedsYouSessionsAreNeverListed() {
        let working = session(10, status: .working)
        let waiting = session(11, status: .needsYou("Waiting for you"))
        let clocks = clock(for: working, secondsAgo: 9_000).merging(clock(for: waiting, secondsAgo: 9_000)) { a, _ in a }
        XCTAssertTrue(items(sessions: [working, waiting], clocks: clocks).isEmpty)
    }

    func testHooksStatusSinceMustAlsoCoverTheThreshold() {
        // The CPU has been quiet for 3 hours, but the Stop hook came 10 minutes ago.
        let recentStop = session(10, since: t0.addingTimeInterval(-600))
        XCTAssertTrue(items(sessions: [recentStop], clocks: clock(for: recentStop, secondsAgo: 10_800)).isEmpty)
        // Stop came 2 hours ago and the CPU has been quiet since: listed, idle since the later of the two.
        let oldStop = session(11, since: t0.addingTimeInterval(-7_200))
        let list = items(sessions: [oldStop], clocks: clock(for: oldStop, secondsAgo: 5_000))
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.idleSeconds, 5_000)
    }

    func testSessionsMemoryExcludesLeftoversInsideItAndNeedsTheFloor() {
        let s = session(10, megabytes: 500, leftoverMegabytes: 350)
        XCTAssertTrue(items(sessions: [s], clocks: clock(for: s, secondsAgo: 5_000)).isEmpty)   // 150 MB left
        let big = session(11, megabytes: 900, leftoverMegabytes: 300)
        let list = items(sessions: [big], clocks: clock(for: big, secondsAgo: 5_000))
        XCTAssertEqual(list.first?.bytes, 600 * mb)
    }

    func testSessionsInTerminalMultiplexersAreLeftAlone() {
        for host in ["tmux", "screen", "zellij"] {
            let s = session(10, host: host)
            XCTAssertTrue(items(sessions: [s], clocks: clock(for: s, secondsAgo: 5_000)).isEmpty, host)
        }
        let plain = session(11, host: nil)
        XCTAssertEqual(items(sessions: [plain], clocks: clock(for: plain, secondsAgo: 5_000)).count, 1)
    }

    func testASessionRowNamesTheFolderAndTheTool() {
        let s = session(10, cwd: "/Users/x/dunder")
        let row = items(sessions: [s], clocks: clock(for: s, secondsAgo: 5_000)).first
        XCTAssertEqual(row?.kind, .session)
        XCTAssertEqual(row?.name, "dunder")
        XCTAssertEqual(row?.place, "Claude Code · iTerm2")
        XCTAssertEqual(row?.note, "This ends the Claude Code session in dunder. You can resume it later with claude --continue.")
        let codex = session(11, cwd: "/Users/x/api", kind: .codex)
        let note = items(sessions: [codex], clocks: clock(for: codex, secondsAgo: 5_000)).first?.note
        XCTAssertEqual(note, "This ends the Codex session in api. You can resume it later with codex resume.")
        let gemini = session(12, kind: .gemini)
        XCTAssertEqual(IdleReportRules.sessionNote(gemini), "This ends the Gemini CLI session in dunder.")
    }

    // Order

    func testTheOrderIsKindThenNameThenPidNeverSizeOrIdleTime() {
        let s = session(10)
        let list = items(sessions: [s], clocks: clock(for: s, secondsAgo: 5_000), quiet: [
            quietProcess(5, "vite", kind: .devServer, megabytes: 900, idle: 9_000),
            quietProcess(4, "vite", kind: .devServer, megabytes: 300, idle: 4_000),
            quietProcess(3, "gopls", kind: .languageServer, megabytes: 250, idle: 4_000),
            quietProcess(2, "Apple", kind: .script, megabytes: 250, idle: 4_000),
            quietProcess(6, "banana", kind: .script, megabytes: 250, idle: 4_000)
        ])
        XCTAssertEqual(list.map { $0.pid }, [10, 4, 5, 3, 2, 6])
        // The same input in another order gives the same list.
        let reversed = items(sessions: [s], clocks: clock(for: s, secondsAgo: 5_000), quiet: [
            quietProcess(6, "banana", kind: .script), quietProcess(2, "Apple", kind: .script),
            quietProcess(3, "gopls", kind: .languageServer), quietProcess(4, "vite"), quietProcess(5, "vite")
        ])
        XCTAssertEqual(reversed.map { $0.pid }, [10, 4, 5, 3, 2, 6])
    }

    func testAServersPortIsPartOfItsName() {
        var q = quietProcess(6, "node", kind: .devServer)
        q.port = 3000
        XCTAssertEqual(items(quiet: [q]).first?.name, "node :3000")
    }

    // The quiet clock

    func testQuietClocksStartAtTheHooksIdleTimeAndResetOnWork() {
        let withHook = session(10, since: t0.addingTimeInterval(-7_200))
        let noHook = session(11)
        var clocks = IdleReportRules.updateQuietClocks(previous: [:], sessions: [withHook, noHook], now: t0)
        XCTAssertEqual(clocks[SessionActivity.key(pid: 10, startSec: withHook.startSec)], t0.addingTimeInterval(-7_200))
        XCTAssertEqual(clocks[SessionActivity.key(pid: 11, startSec: noHook.startSec)], t0)

        // Quiet readings keep the clock; a busy reading moves it to now.
        let later = t0.addingTimeInterval(60)
        clocks = IdleReportRules.updateQuietClocks(previous: clocks, sessions: [withHook, noHook], now: later)
        XCTAssertEqual(clocks[SessionActivity.key(pid: 11, startSec: noHook.startSec)], t0)
        let busy = session(11, turnCpu: 40)
        clocks = IdleReportRules.updateQuietClocks(previous: clocks, sessions: [withHook, busy], now: later)
        XCTAssertEqual(clocks[SessionActivity.key(pid: 11, startSec: noHook.startSec)], later)
    }

    func testSmallOldHelperCpuDoesNotKeepASessionBusy() {
        // Work CPU 0.5 %, but a language server older than 30 minutes ticks at 2 to 3 %: not use.
        let ticking = session(10, turnCpu: 3, workCpu: 0.5)
        var clocks = IdleReportRules.updateQuietClocks(previous: [:], sessions: [ticking], now: t0)
        let later = t0.addingTimeInterval(60)
        clocks = IdleReportRules.updateQuietClocks(previous: clocks, sessions: [ticking], now: later)
        XCTAssertEqual(clocks[SessionActivity.key(pid: 10, startSec: ticking.startSec)], t0)
    }

    func testABusyOldJobStillCountsAsUse() {
        // A training run or a long build (10 % or more, older than 30 minutes) is use.
        let building = session(10, turnCpu: 12, workCpu: 0.5)
        var clocks = IdleReportRules.updateQuietClocks(previous: [:], sessions: [session(10)], now: t0)
        let later = t0.addingTimeInterval(60)
        clocks = IdleReportRules.updateQuietClocks(previous: clocks, sessions: [building], now: later)
        XCTAssertEqual(clocks[SessionActivity.key(pid: 10, startSec: building.startSec)], later)
        XCTAssertEqual(IdleReportRules.oldHelperBusyPercent, 10)
    }

    func testQuietClocksForGoneSessionsAreDropped() {
        let s = session(10)
        var clocks = IdleReportRules.updateQuietClocks(previous: [:], sessions: [s], now: t0)
        XCTAssertEqual(clocks.count, 1)
        clocks = IdleReportRules.updateQuietClocks(previous: clocks, sessions: [], now: t0)
        XCTAssertTrue(clocks.isEmpty)
    }

    func testTheSeedNeverPrecedesTheSessionStart() {
        let s = session(10, since: t0.addingTimeInterval(-90_000), startSecondsAgo: 3_000)
        let clocks = IdleReportRules.updateQuietClocks(previous: [:], sessions: [s], now: t0)
        XCTAssertEqual(clocks[SessionActivity.key(pid: 10, startSec: s.startSec)], t0.addingTimeInterval(-3_000))
    }

    // Summary and words

    func testDockerContainersAreOnlyCountedInTheSummary() {
        let list = items(quiet: [quietProcess(6, megabytes: 500)])
        let containers = [
            DockerContainer(id: "a", name: "db", image: "postgres", memoryBytes: 600 * mb, idleSeconds: 4_000, isIdle: true),
            DockerContainer(id: "b", name: "tiny", image: "x", memoryBytes: 50 * mb, idleSeconds: 4_000, isIdle: true),
            DockerContainer(id: "c", name: "busy", image: "x", memoryBytes: 900 * mb, idleSeconds: 0, isIdle: false)
        ]
        let fresh = DockerSnapshot(containers: containers, hiddenCount: 0, fetchedAt: t0.addingTimeInterval(-30))
        let summary = IdleReportRules.summary(items: list, docker: fresh, now: t0)
        XCTAssertEqual(summary.count, 2)
        XCTAssertEqual(summary.containerCount, 1)
        XCTAssertEqual(summary.bytes, 1_100 * mb)
        XCTAssertEqual(IdleReportRules.summaryLine(summary, thresholdSeconds: hour), "1.1 GB · 2 things quiet for over 1 h")
        // An old reading (the tab was closed) is not counted.
        let old = DockerSnapshot(containers: containers, hiddenCount: 0, fetchedAt: t0.addingTimeInterval(-3_600))
        XCTAssertEqual(IdleReportRules.summary(items: list, docker: old, now: t0).count, 1)
        XCTAssertEqual(IdleReportRules.summary(items: [], docker: nil, now: t0), IdleSummary.none)
        XCTAssertNil(IdleReportRules.summaryLine(IdleSummary.none, thresholdSeconds: hour))
    }

    func testWords() {
        XCTAssertEqual(IdleReportRules.thresholdShort(1_800), "30 min")
        XCTAssertEqual(IdleReportRules.thresholdShort(3_600), "1 h")
        XCTAssertEqual(IdleReportRules.thresholdShort(7_200), "2 h")
        XCTAssertEqual(IdleReportRules.thresholdLong(1_800), "30 minutes")
        XCTAssertEqual(IdleReportRules.thresholdLong(3_600), "an hour")
        XCTAssertEqual(IdleReportRules.thresholdLong(7_200), "2 hours")
        XCTAssertEqual(IdleReportRules.idleText(2_400), "quiet 40 min")
        XCTAssertEqual(IdleReportRules.idleText(3 * 3_600 + 100), "quiet 3 h")
        XCTAssertEqual(IdleReportRules.idleText(2 * 86_400 + 5), "quiet 2 d")
        XCTAssertEqual(IdleKind.session.word, "Session")
        XCTAssertEqual(IdleKind.allCases.map { $0.order }, Array(0..<IdleKind.allCases.count))
    }

    // Notification

    private func item(_ id: String, megabytes: UInt64 = 400) -> IdleItem {
        IdleItem(id: id, pid: 1, startSec: 1, kind: .devServer, name: id, place: "Terminal", idleSeconds: 4_000,
                 bytes: megabytes * mb, targets: [])
    }

    func testOneBatchedNoticeForTheNewItems() {
        let list = [item("a", megabytes: 1_000), item("b", megabytes: 1_400), item("c", megabytes: 100)]
        let notice = IdleReportRules.notice(items: list, notified: [:], lastNotice: nil, thresholdSeconds: hour, now: t0)
        XCTAssertEqual(notice?.title, "Quiet for a while")
        XCTAssertEqual(notice?.body, "3 processes quiet for over an hour are using 2.4 GB")
        XCTAssertEqual(notice?.itemIds, ["a", "b", "c"])
        let one = IdleReportRules.notice(items: [item("a", megabytes: 640)], notified: [:], lastNotice: nil,
                                         thresholdSeconds: 7_200, now: t0)
        XCTAssertEqual(one?.body, "1 process quiet for over 2 hours is using 640 MB")
    }

    func testEachItemIsAnnouncedOnce() {
        let list = [item("a"), item("b")]
        let first = IdleReportRules.notice(items: list, notified: [:], lastNotice: nil, thresholdSeconds: hour, now: t0)!
        let notified = IdleReportRules.markNotified([:], itemIds: first.itemIds, items: list, now: t0)
        // Seven hours later nothing new: silent.
        let later = t0.addingTimeInterval(7 * hour)
        XCTAssertNil(IdleReportRules.notice(items: list, notified: notified, lastNotice: t0, thresholdSeconds: hour, now: later))
        // A third item appears: only it is announced.
        let more = list + [item("c")]
        let second = IdleReportRules.notice(items: more, notified: notified, lastNotice: t0, thresholdSeconds: hour, now: later)
        XCTAssertEqual(second?.itemIds, ["c"])
    }

    func testSixHoursBetweenNotices() {
        let list = [item("a")]
        XCTAssertNil(IdleReportRules.notice(items: list, notified: [:], lastNotice: t0, thresholdSeconds: hour,
                                            now: t0.addingTimeInterval(6 * hour - 1)))
        XCTAssertNotNil(IdleReportRules.notice(items: list, notified: [:], lastNotice: t0, thresholdSeconds: hour,
                                               now: t0.addingTimeInterval(6 * hour)))
        XCTAssertEqual(IdleReportRules.noticeCooldown, 6 * hour)
    }

    func testAnItemThatWaitedOutTheCooldownIsAnnouncedAfterwards() {
        let list = [item("late")]
        // During the pause it is not marked as announced...
        XCTAssertNil(IdleReportRules.notice(items: list, notified: [:], lastNotice: t0, thresholdSeconds: hour,
                                            now: t0.addingTimeInterval(hour)))
        // ...so it is announced when the pause ends.
        let notice = IdleReportRules.notice(items: list, notified: [:], lastNotice: t0, thresholdSeconds: hour,
                                            now: t0.addingTimeInterval(7 * hour))
        XCTAssertEqual(notice?.itemIds, ["late"])
    }

    func testTheAnnouncedMapStaysSmall() {
        let old = t0.addingTimeInterval(-8 * 24 * 3_600)
        let recent = t0.addingTimeInterval(-3_600)
        let pruned = IdleReportRules.prune(["gone-old": old, "gone-recent": recent, "listed-old": old],
                                           items: [item("listed-old")], now: t0)
        XCTAssertEqual(Set(pruned.keys), ["gone-recent", "listed-old"])
        // Something that went busy for a minute and is idle again is not announced twice.
        let notified = IdleReportRules.markNotified([:], itemIds: ["a"], items: [], now: t0)
        XCTAssertNil(IdleReportRules.notice(items: [item("a")], notified: notified, lastNotice: nil,
                                            thresholdSeconds: hour, now: t0.addingTimeInterval(8 * hour)))
    }
}

// MARK: - Settings

final class IdleSettingsTests: XCTestCase {
    func testDefaults() {
        XCTAssertTrue(Config().notifyIdle)
        XCTAssertFalse(Config().notifyFinished)
    }

    func testOlderFilesGetTheDefaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data("{\"idleMinutes\": 30}".utf8))
        XCTAssertTrue(config.notifyIdle)
        XCTAssertFalse(config.notifyFinished)
        XCTAssertEqual(config.idleMinutes, 30)
    }

    func testWrongTypesFallBackToTheDefaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data("{\"notifyIdle\": \"yes\", \"notifyFinished\": 3}".utf8))
        XCTAssertTrue(config.notifyIdle)
        XCTAssertFalse(config.notifyFinished)
    }

    func testTheSwitchesSurviveASaveAndLoad() throws {
        let original = Config(notifyIdle: false, notifyFinished: true)
        let data = try JSONEncoder().encode(original)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertFalse(back.notifyIdle)
        XCTAssertTrue(back.notifyFinished)
        XCTAssertEqual(back, original)
    }
}
