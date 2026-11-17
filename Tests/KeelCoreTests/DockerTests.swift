// DockerTests.swift
// Tests for the Docker section: parsing `docker ps` / `docker stats` sample lines, joining them,
// the idle clock, the rules that keep Keel away from remote engines, the VM process names and
// the extra memory number in the process report. No Docker is needed: everything runs on sample text.
import XCTest
@testable import KeelCore

private let psCompose = #"{"CreatedAt":"2026-10-20 08:00:00 +0200 CEST","ID":"a1b2c3d4e5f6","Image":"postgres:16","Labels":"com.docker.compose.project=shop,com.docker.compose.project.working_dir=/Users/me/code/shop,com.docker.compose.service=db,maintainer=PostgreSQL Docker Team <docker-maint@postgres.org>","Names":"shop-db-1","Networks":"shop_default","Ports":"5432/tcp","RunningFor":"3 hours ago","State":"running","Status":"Up 3 hours"}"#
private let psStandalone = #"{"ID":"0f9e8d7c6b5a","Image":"redis:7","Labels":"","Names":"cache","RunningFor":"About an hour ago","State":"running","Status":"Up About an hour"}"#
private let psExited = #"{"ID":"111111111111","Image":"busybox","Labels":"","Names":"old","RunningFor":"2 days ago","State":"exited","Status":"Exited (0) 2 days ago"}"#

private let statsDb = #"{"BlockIO":"0B / 0B","CPUPerc":"0.07%","Container":"a1b2c3d4e5f6","ID":"a1b2c3d4e5f6","MemPerc":"0.12%","MemUsage":"412.5MiB / 7.667GiB","Name":"shop-db-1","NetIO":"1kB / 0B","PIDs":"9"}"#
private let statsCache = #"{"CPUPerc":"12.50%","Container":"cache","ID":"0f9e8d7c6b5a","MemUsage":"1.5GiB / 7.667GiB","Name":"cache"}"#

final class DockerParserTests: XCTestCase {

    // MARK: ps

    func testParsesComposeAndStandaloneContainers() {
        let rows = DockerParser.parsePS([psCompose, "WARNING: something odd", psStandalone, ""].joined(separator: "\n"))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].id, "a1b2c3d4e5f6")
        XCTAssertEqual(rows[0].name, "shop-db-1")
        XCTAssertEqual(rows[0].image, "postgres:16")
        XCTAssertEqual(rows[0].composeProject, "shop")
        XCTAssertEqual(rows[0].composeWorkingDir, "/Users/me/code/shop")
        XCTAssertEqual(rows[0].state, "running")
        XCTAssertNil(rows[1].composeProject)
        XCTAssertNil(rows[1].composeWorkingDir)
    }

    func testLabelValueIsExactAndHandlesCommas() {
        let labels = "a=1,com.docker.compose.project.working_dir=/x/y,com.docker.compose.project=demo,note=hello, world,z=2"
        XCTAssertEqual(DockerParser.labelValue(labels, key: "com.docker.compose.project"), "demo")
        XCTAssertEqual(DockerParser.labelValue(labels, key: "com.docker.compose.project.working_dir"), "/x/y")
        XCTAssertEqual(DockerParser.labelValue(labels, key: "note"), "hello, world")
        XCTAssertNil(DockerParser.labelValue(labels, key: "missing"))
        XCTAssertNil(DockerParser.labelValue("x.com.docker.compose.project=nope", key: "com.docker.compose.project"))
        XCTAssertNil(DockerParser.labelValue("", key: "a"))
    }

    func testNamesWithLinksUseTheFirstName() {
        let line = #"{"ID":"abcdefabcdef","Image":"x","Names":"web,app/web","State":"running"}"#
        XCTAssertEqual(DockerParser.parsePS(line).first?.name, "web")
    }

    func testUptimeText() {
        XCTAssertEqual(DockerParser.uptimeText(runningFor: "3 hours ago", status: "Up 3 hours"), "up 3 hours")
        XCTAssertEqual(DockerParser.uptimeText(runningFor: "About an hour ago", status: ""), "up about an hour")
        XCTAssertEqual(DockerParser.uptimeText(runningFor: "", status: "Up 2 minutes (healthy)"), "up 2 minutes")
        XCTAssertEqual(DockerParser.uptimeText(runningFor: "", status: ""), "")
    }

    // MARK: stats

    func testParsesStats() {
        let rows = DockerParser.parseStats(statsDb + "\n" + statsCache)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].memoryBytes, UInt64(412.5 * 1_048_576))
        XCTAssertEqual(rows[0].cpuPercent ?? -1, 0.07, accuracy: 0.0001)
        XCTAssertEqual(rows[1].memoryBytes, UInt64(1.5 * 1_073_741_824))
        XCTAssertEqual(rows[1].cpuPercent ?? -1, 12.5, accuracy: 0.0001)
    }

    func testByteAndPercentParsing() {
        XCTAssertEqual(DockerParser.parseBytes("0B"), 0)
        XCTAssertEqual(DockerParser.parseBytes("1KiB"), 1_024)
        XCTAssertEqual(DockerParser.parseBytes("2 MiB"), 2 * 1_048_576)
        XCTAssertEqual(DockerParser.parseBytes("1GiB"), 1_073_741_824)
        XCTAssertEqual(DockerParser.parseBytes("5MB"), 5_000_000)
        XCTAssertEqual(DockerParser.parseBytes("12kB"), 12_000)
        XCTAssertNil(DockerParser.parseBytes("--"))
        XCTAssertNil(DockerParser.parseBytes("12 parsecs"))
        XCTAssertNil(DockerParser.parseBytes(""))
        XCTAssertEqual(DockerParser.parsePercent("0.00%"), 0)
        XCTAssertEqual(DockerParser.parsePercent("101.5%"), 101.5)
        XCTAssertNil(DockerParser.parsePercent("--"))
    }

    // MARK: joining

    func testJoinsPsAndStatsAndFlagsOrphans() {
        let ps = DockerParser.parsePS(psCompose + "\n" + psStandalone + "\n" + psExited)
        let stats = DockerParser.parseStats(statsDb + "\n" + statsCache)
        // The compose folder is gone from disk.
        let result = DockerParser.containers(ps: ps, stats: stats) { _ in false }
        XCTAssertEqual(result.hidden, 0)
        XCTAssertEqual(result.containers.map { $0.name }, ["shop-db-1", "cache"], "compose first, standalone after; exited is left out")
        let db = result.containers[0]
        XCTAssertTrue(db.isOrphaned)
        XCTAssertEqual(db.memoryBytes, UInt64(412.5 * 1_048_576))
        XCTAssertEqual(db.uptimeText, "up 3 hours")
        let cache = result.containers[1]
        XCTAssertFalse(cache.isOrphaned, "a container without a compose folder is never orphaned")
        XCTAssertEqual(cache.cpuPercent ?? -1, 12.5, accuracy: 0.0001)

        // The folder still exists: not orphaned.
        let present = DockerParser.containers(ps: ps, stats: stats) { $0 == "/Users/me/code/shop" }
        XCTAssertFalse(present.containers[0].isOrphaned)
    }

    func testMissingStatsGiveNoNumbers() {
        let ps = DockerParser.parsePS(psStandalone)
        let result = DockerParser.containers(ps: ps, stats: []) { _ in true }
        XCTAssertNil(result.containers[0].memoryBytes)
        XCTAssertNil(result.containers[0].cpuPercent)
    }

    func testOnlyFiftyContainersAreKept() {
        var lines: [String] = []
        for i in 0..<60 {
            let id = String(i + 1000, radix: 16).padding(toLength: 12, withPad: "0", startingAt: 0)
            let name = i < 10 ? "c0" + String(i) : "c" + String(i)
            lines.append(#"{"ID":"\#(id)","Image":"img","Names":"\#(name)","State":"running"}"#)
        }
        let result = DockerParser.containers(ps: DockerParser.parsePS(lines.joined(separator: "\n")), stats: []) { _ in true }
        XCTAssertEqual(result.containers.count, 50)
        XCTAssertEqual(result.hidden, 10)
        XCTAssertEqual(result.containers.first?.name, "c00")
    }

    func testOrderIsStableAndDoesNotDependOnMemory() {
        let a = #"{"ID":"aaaaaaaaaaaa","Image":"i","Names":"zeta","Labels":"com.docker.compose.project=alpha","State":"running"}"#
        let b = #"{"ID":"bbbbbbbbbbbb","Image":"i","Names":"beta","Labels":"","State":"running"}"#
        let c = #"{"ID":"cccccccccccc","Image":"i","Names":"alpha","Labels":"com.docker.compose.project=alpha","State":"running"}"#
        let first = DockerParser.containers(ps: DockerParser.parsePS([a, b, c].joined(separator: "\n")), stats: []) { _ in true }
        let second = DockerParser.containers(ps: DockerParser.parsePS([c, b, a].joined(separator: "\n")), stats: []) { _ in true }
        XCTAssertEqual(first.containers.map { $0.name }, ["alpha", "zeta", "beta"])
        XCTAssertEqual(second.containers.map { $0.name }, ["alpha", "zeta", "beta"])
    }

    // MARK: words

    func testReasonTexts() {
        XCTAssertEqual(DockerParser.idleReason(seconds: 4_320), "Doing nothing · CPU under 1% for 1h 12m")
        XCTAssertEqual(DockerParser.orphanReason(workingDir: "/Users/me/code/old-app"),
                       "Its project folder is gone (old-app)")
        XCTAssertEqual(DockerParser.orphanReason(workingDir: nil), "Its project folder is gone")
    }

    // MARK: finding Docker and staying local

    func testCliLocationsAreTriedInOrder() {
        XCTAssertEqual(DockerParser.cliCandidates(home: "/Users/me"), [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "/Users/me/.docker/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
            "/Users/me/.orbstack/bin/docker"])
    }

    func testRemoteEnginesAreNeverUsed() {
        XCTAssertTrue(DockerParser.isLocalEngine(dockerHost: nil, contextName: nil, contextHost: nil))
        XCTAssertTrue(DockerParser.isLocalEngine(dockerHost: "", contextName: "default", contextHost: nil))
        XCTAssertTrue(DockerParser.isLocalEngine(dockerHost: "unix:///var/run/docker.sock", contextName: nil, contextHost: nil))
        XCTAssertFalse(DockerParser.isLocalEngine(dockerHost: "tcp://10.0.0.5:2375", contextName: nil, contextHost: nil))
        XCTAssertFalse(DockerParser.isLocalEngine(dockerHost: "ssh://me@server", contextName: nil, contextHost: nil))
        // A named context counts only when its endpoint is known and local.
        XCTAssertTrue(DockerParser.isLocalEngine(dockerHost: nil, contextName: "desktop-linux",
                                                 contextHost: "unix:///Users/me/.docker/run/docker.sock"))
        XCTAssertFalse(DockerParser.isLocalEngine(dockerHost: nil, contextName: "prod", contextHost: "ssh://me@server"))
        XCTAssertFalse(DockerParser.isLocalEngine(dockerHost: nil, contextName: "mystery", contextHost: nil))
    }

    func testContextFiles() {
        let config = Data(#"{"currentContext":"colima","auths":{}}"#.utf8)
        XCTAssertEqual(DockerParser.currentContext(envContext: nil, configJSON: config), "colima")
        XCTAssertEqual(DockerParser.currentContext(envContext: "other", configJSON: config), "other")
        XCTAssertNil(DockerParser.currentContext(envContext: nil, configJSON: Data("{}".utf8)))
        XCTAssertNil(DockerParser.currentContext(envContext: nil, configJSON: nil))
        let meta = Data(#"{"Name":"colima","Endpoints":{"docker":{"Host":"unix:///Users/me/.colima/default/docker.sock"}}}"#.utf8)
        XCTAssertEqual(DockerParser.contextHost(metaJSON: meta, wantedName: "colima"), "unix:///Users/me/.colima/default/docker.sock")
        XCTAssertNil(DockerParser.contextHost(metaJSON: meta, wantedName: "other"))
    }

    func testContainerIdsAreCheckedBeforeTheyReachTheCommand() {
        XCTAssertTrue(DockerParser.isContainerId("a1b2c3d4e5f6"))
        XCTAssertTrue(DockerParser.isContainerId(String(repeating: "a", count: 64)))
        XCTAssertFalse(DockerParser.isContainerId("--all"))
        XCTAssertFalse(DockerParser.isContainerId("a1b2c3d4e5f"))      // 11 characters
        XCTAssertFalse(DockerParser.isContainerId("A1B2C3D4E5F6"))     // upper case
        XCTAssertFalse(DockerParser.isContainerId("a1b2c3d4e5f6; rm"))
        XCTAssertFalse(DockerParser.isContainerId(""))
    }

    // MARK: the virtual machine

    func testVirtualMachineProcessNames() {
        for name in ["com.docker.virtualization", "com.docker.hyperkit", "qemu-system-aarch64", "qemu-system-x86_64",
                     "OrbStack Helper", "orbstack", "colima", "limactl", "lima"] {
            XCTAssertTrue(DockerParser.isVMProcess(name: name), name)
        }
        for name in ["Docker Desktop", "com.docker.backend", "Google Chrome", "node", "OrbStack Helper (Renderer)", "qemu-img"] {
            XCTAssertFalse(DockerParser.isVMProcess(name: name), name)
        }
    }

    func testReportSumsTheVirtualMachineFootprint() {
        func p(_ pid: Int32, _ name: String, mb: UInt64) -> ProcInfo {
            ProcInfo(pid: pid, ppid: 1, startSec: 100, name: name, path: "/x/" + name,
                     footprint: mb * 1_048_576, cpuPercent: 0, kind: .other, command: name)
        }
        let procs = [p(10, "com.docker.virtualization", mb: 3_072), p(11, "qemu-system-aarch64", mb: 1_024),
                     p(12, "node", mb: 500), p(13, "com.docker.backend", mb: 200)]
        let report = ReportBuilder.build(procs: procs, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(report.dockerVmBytes, 4_096 * 1_048_576)
        XCTAssertEqual(ReportBuilder.build(procs: [p(12, "node", mb: 5)], now: Date()).dockerVmBytes, 0)
    }

    private let vzPath = "/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine"

    func testAppleVirtualizationServiceIsRecognisedByPathOrCutName() {
        // The kernel keeps 31 characters of a process name, so the path is what matches.
        XCTAssertTrue(DockerParser.isAppleVirtualMachine(name: "com.apple.Virtualization.Virtua", path: vzPath))
        XCTAssertTrue(DockerParser.isAppleVirtualMachine(name: "something", path: vzPath))
        XCTAssertTrue(DockerParser.isAppleVirtualMachine(name: "com.apple.Virtualization.Virtua", path: ""))
        XCTAssertFalse(DockerParser.isAppleVirtualMachine(name: "node", path: "/usr/local/bin/node"))
    }

    func testVZControllers() {
        for name in ["com.docker.virtualization", "com.docker.backend", "limactl", "colima", "OrbStack Helper", "vfkit"] {
            XCTAssertTrue(DockerParser.isVZController(name: name), name)
        }
        for name in ["node", "Docker Desktop", "UTM", "tart"] {
            XCTAssertFalse(DockerParser.isVZController(name: name), name)
        }
    }

    func testVZServiceIsCountedOnlyWhileAContainerProgramRuns() {
        func p(_ pid: Int32, _ name: String, path: String, mb: UInt64) -> ProcInfo {
            ProcInfo(pid: pid, ppid: 1, startSec: 100, name: name, path: path,
                     footprint: mb * 1_048_576, cpuPercent: 0, kind: .other, command: name)
        }
        let vz = p(10, "com.apple.Virtualization.Virtua", path: vzPath, mb: 4_096)
        let backend = p(11, "com.docker.backend", path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend", mb: 200)
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(ReportBuilder.build(procs: [vz], now: now).dockerVmBytes, 0)
        XCTAssertEqual(ReportBuilder.build(procs: [vz, backend], now: now).dockerVmBytes, 4_096 * 1_048_576)
    }
}

final class DockerIdleTrackerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let hour: TimeInterval = 3_600

    private func container(_ id: String, cpu: Double?) -> DockerContainer {
        DockerContainer(id: id, name: "n" + id, image: "img", cpuPercent: cpu)
    }

    func testIdleOnlyAfterTheWholeThresholdOfQuietReadings() {
        var tracker = DockerIdleTracker()
        var out = tracker.update(containers: [container("a", cpu: 0.2)], idleThreshold: hour, now: t0)
        XCTAssertFalse(out[0].isIdle)
        out = tracker.update(containers: [container("a", cpu: 0.4)], idleThreshold: hour, now: t0.addingTimeInterval(1_800))
        XCTAssertFalse(out[0].isIdle)
        XCTAssertEqual(out[0].idleSeconds, 1_800)
        out = tracker.update(containers: [container("a", cpu: 0.9)], idleThreshold: hour, now: t0.addingTimeInterval(3_600))
        XCTAssertTrue(out[0].isIdle)
        XCTAssertEqual(out[0].idleSeconds, 3_600)
    }

    func testOneBusyReadingRestartsTheClock() {
        var tracker = DockerIdleTracker()
        _ = tracker.update(containers: [container("a", cpu: 0.1)], idleThreshold: hour, now: t0)
        var out = tracker.update(containers: [container("a", cpu: 1.0)], idleThreshold: hour, now: t0.addingTimeInterval(3_000))
        XCTAssertFalse(out[0].isIdle)
        XCTAssertEqual(out[0].idleSeconds, 0)
        out = tracker.update(containers: [container("a", cpu: 0.1)], idleThreshold: hour, now: t0.addingTimeInterval(3_600))
        XCTAssertFalse(out[0].isIdle, "the quiet stretch starts again from this reading")
        XCTAssertEqual(out[0].idleSeconds, 0)
    }

    func testNoNumbersMeansNotIdle() {
        var tracker = DockerIdleTracker()
        _ = tracker.update(containers: [container("a", cpu: 0.1)], idleThreshold: 60, now: t0)
        let out = tracker.update(containers: [container("a", cpu: nil)], idleThreshold: 60, now: t0.addingTimeInterval(600))
        XCTAssertFalse(out[0].isIdle)
        XCTAssertEqual(tracker.trackedCount, 0)
    }

    func testAFailedStatsReadingKeepsTheClock() {
        var tracker = DockerIdleTracker()
        _ = tracker.update(containers: [container("a", cpu: 0.1)], idleThreshold: hour, now: t0)
        // docker stats failed: no numbers. The quiet clock is not reset.
        var out = tracker.update(containers: [container("a", cpu: nil)], idleThreshold: hour,
                                 now: t0.addingTimeInterval(1_800), statsValid: false)
        XCTAssertFalse(out[0].isIdle)
        XCTAssertEqual(tracker.trackedCount, 1)
        out = tracker.update(containers: [container("a", cpu: 0.1)], idleThreshold: hour, now: t0.addingTimeInterval(3_600))
        XCTAssertTrue(out[0].isIdle)
        XCTAssertEqual(out[0].idleSeconds, 3_600)
    }

    func testAFailedStatsReadingStartsNoClockAndStillPrunes() {
        var tracker = DockerIdleTracker()
        let out = tracker.update(containers: [container("a", cpu: nil), container("b", cpu: nil)], idleThreshold: 60,
                                 now: t0, statsValid: false)
        XCTAssertTrue(out.allSatisfy { !$0.isIdle && $0.idleSeconds == 0 })
        XCTAssertEqual(tracker.trackedCount, 0)
        _ = tracker.update(containers: [container("a", cpu: 0.1)], idleThreshold: 60, now: t0)
        _ = tracker.update(containers: [], idleThreshold: 60, now: t0.addingTimeInterval(30), statsValid: false)
        XCTAssertEqual(tracker.trackedCount, 0)
    }

    func testSnapshotsAreCompleteByDefault() {
        XCTAssertTrue(DockerSnapshot(containers: [], hiddenCount: 0, fetchedAt: t0).statsComplete)
        XCTAssertFalse(DockerSnapshot(containers: [], hiddenCount: 0, fetchedAt: t0, statsComplete: false).statsComplete)
    }

    func testGoneContainersArePruned() {
        var tracker = DockerIdleTracker()
        _ = tracker.update(containers: [container("a", cpu: 0), container("b", cpu: 0)], idleThreshold: hour, now: t0)
        XCTAssertEqual(tracker.trackedCount, 2)
        _ = tracker.update(containers: [container("b", cpu: 0)], idleThreshold: hour, now: t0.addingTimeInterval(60))
        XCTAssertEqual(tracker.trackedCount, 1)
        _ = tracker.update(containers: [], idleThreshold: hour, now: t0.addingTimeInterval(120))
        XCTAssertEqual(tracker.trackedCount, 0)
    }
}

final class DockerServiceSafetyTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-docker-" + UUID().uuidString
        try? fm.createDirectory(atPath: home + "/.docker/contexts/meta/abc", withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    func testDockerHostDecidesBeforeAnythingRuns() {
        XCTAssertFalse(DockerService(home: home, environment: ["DOCKER_HOST": "tcp://10.0.0.5:2375"]).engineIsLocal())
        XCTAssertFalse(DockerService(home: home, environment: ["DOCKER_HOST": "ssh://me@server"]).engineIsLocal())
        XCTAssertTrue(DockerService(home: home, environment: ["DOCKER_HOST": "unix:///var/run/docker.sock"]).engineIsLocal())
        XCTAssertTrue(DockerService(home: home, environment: [:]).engineIsLocal())
    }

    func testTheActiveContextIsChecked() {
        fm.createFile(atPath: home + "/.docker/config.json", contents: Data(#"{"currentContext":"work"}"#.utf8))
        // The context is unknown: safest is to skip Docker.
        XCTAssertFalse(DockerService(home: home, environment: [:]).engineIsLocal())

        fm.createFile(atPath: home + "/.docker/contexts/meta/abc/meta.json",
                      contents: Data(#"{"Name":"work","Endpoints":{"docker":{"Host":"ssh://me@server"}}}"#.utf8))
        XCTAssertFalse(DockerService(home: home, environment: [:]).engineIsLocal())

        fm.createFile(atPath: home + "/.docker/contexts/meta/abc/meta.json",
                      contents: Data(#"{"Name":"work","Endpoints":{"docker":{"Host":"unix:///Users/me/.orbstack/run/docker.sock"}}}"#.utf8))
        XCTAssertTrue(DockerService(home: home, environment: [:]).engineIsLocal())

        // DOCKER_CONTEXT wins over config.json.
        XCTAssertTrue(DockerService(home: home, environment: ["DOCKER_CONTEXT": "default"]).engineIsLocal())
    }

    func testSocketPathFollowsDockerHostThenContextThenDefault() {
        XCTAssertEqual(DockerService(home: home, environment: [:]).localSocketPath(), "/var/run/docker.sock")
        XCTAssertEqual(DockerService(home: home, environment: ["DOCKER_HOST": "unix:///Users/me/.orbstack/run/docker.sock"]).localSocketPath(),
                       "/Users/me/.orbstack/run/docker.sock")
        XCTAssertNil(DockerService(home: home, environment: ["DOCKER_HOST": "tcp://10.0.0.5:2375"]).localSocketPath())
        XCTAssertNil(DockerService(home: home, environment: ["DOCKER_HOST": "unix://relative.sock"]).localSocketPath())

        fm.createFile(atPath: home + "/.docker/config.json", contents: Data(#"{"currentContext":"work"}"#.utf8))
        XCTAssertNil(DockerService(home: home, environment: [:]).localSocketPath(), "unknown context")
        fm.createFile(atPath: home + "/.docker/contexts/meta/abc/meta.json",
                      contents: Data(#"{"Name":"work","Endpoints":{"docker":{"Host":"unix:///Users/me/.docker/run/docker.sock"}}}"#.utf8))
        XCTAssertEqual(DockerService(home: home, environment: [:]).localSocketPath(), "/Users/me/.docker/run/docker.sock")
        XCTAssertEqual(DockerService(home: home, environment: ["DOCKER_CONTEXT": "default"]).localSocketPath(), "/var/run/docker.sock")
    }

    func testSocketPathFromUnixURL() {
        XCTAssertEqual(DockerParser.socketPath(fromUnixURL: "unix:///var/run/docker.sock"), "/var/run/docker.sock")
        XCTAssertNil(DockerParser.socketPath(fromUnixURL: "unix://"))
        XCTAssertNil(DockerParser.socketPath(fromUnixURL: "tcp://1.2.3.4:2375"))
    }

    func testNothingIsRunWithoutARunningEngine() {
        let service = DockerService(home: home, environment: [:])
        // The caller's process scan found no VM process: no command, whatever else is installed.
        XCTAssertEqual(service.fetch(now: Date(), vmRunning: false), .unavailable)
        // A socket that does not exist, or has no listener, is not an engine.
        XCTAssertFalse(DockerService.socketAccepts(home + "/no-such.sock"))
        XCTAssertFalse(DockerService.socketAccepts(""))
        XCTAssertFalse(DockerService.socketAccepts("/" + String(repeating: "a", count: 200)))
        // A plain file is not a listening socket either.
        let file = home + "/plain-file.sock"
        fm.createFile(atPath: file, contents: Data())
        XCTAssertFalse(DockerService.socketAccepts(file))
    }

    func testOrphanCheckNeverLooksInsideGuardedFolders() {
        XCTAssertTrue(DockerParser.isPrivacyGuarded("/Users/me/Documents/shop", home: "/Users/me"))
        XCTAssertTrue(DockerParser.isPrivacyGuarded("/Users/me/Desktop", home: "/Users/me"))
        XCTAssertTrue(DockerParser.isPrivacyGuarded("/Users/me/Library/Mobile Documents/com~apple~CloudDocs/x", home: "/Users/me"))
        XCTAssertTrue(DockerParser.isPrivacyGuarded("/Volumes/T7/x", home: "/Users/me"))
        XCTAssertFalse(DockerParser.isPrivacyGuarded("/Users/me/code/x", home: "/Users/me"))
        XCTAssertFalse(DockerParser.isPrivacyGuarded("/Users/me/Documents-old/x", home: "/Users/me"))
    }

    func testAFolderIsGoneOnlyWhenItsParentStillExists() {
        let parent = home + "/code"
        try? fm.createDirectory(atPath: parent + "/alive", withIntermediateDirectories: true)
        XCTAssertTrue(DockerService.mayExist(parent + "/alive", home: home))
        XCTAssertFalse(DockerService.mayExist(parent + "/deleted", home: home), "parent exists, folder does not")
        XCTAssertTrue(DockerService.mayExist(home + "/gone/deep/er", home: home), "parent is missing too: unknown")
        XCTAssertTrue(DockerService.mayExist("/Volumes/Unplugged/shop", home: home))
    }

    func testStopRefusesAnythingThatIsNotAContainerId() {
        let service = DockerService(home: home, environment: [:])
        XCTAssertEqual(service.stop(id: "--all", expectedName: "x"), .failed)
        XCTAssertEqual(service.stop(id: "web; rm -rf /", expectedName: "x"), .failed)
    }
}
