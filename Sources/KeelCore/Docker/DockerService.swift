// DockerService.swift
// Layer: KeelCore / Docker / services (talks to the outside world: runs the `docker` command line tool).
// Reads the running containers of the LOCAL Docker engine and stops one when asked.
//
// Rules Keel follows here:
//  - It only runs `docker ps`, `docker stats --no-stream` and (after a confirm card)
//    `docker stop --time 10 <id>`. Never `rm`, `exec`, `logs` or `inspect`: Keel reads container
//    metadata only (names, images, memory, CPU, compose labels), never logs or environment.
//  - Through `Shell.run`: no shell, the arguments are an array, so nothing can be injected.
//    The container id is checked to be plain hex before it is passed on.
//  - Never a remote engine: if DOCKER_HOST (or the active docker context) points anywhere but a
//    local unix socket, Docker is treated as not available and nothing is run.
//  - Never starts or wakes an engine. Some `docker` commands (and OrbStack, Colima, Docker Desktop
//    in Resource Saver) start the virtual machine when they are asked something. So `docker` is
//    run only when BOTH are true: a VM process is already running (the caller's process scan says
//    so) and the engine's unix socket accepts a connection right now (a connect, no request).
//  - Every reading has a 4 second timeout. If Docker is slow, the last result stays on screen.
// The caller (AppModel) decides WHEN to read: only while the panel is open on the Memory tab,
// at most every 30 seconds.
import Foundation

public final class DockerService {
    /// Time allowed for `docker ps` and `docker stats`.
    public static let dataTimeout: TimeInterval = 4
    /// Time allowed for `docker stop --time 10` (10 s of grace for the container, plus a margin).
    public static let stopTimeout: TimeInterval = 30

    private let home: String
    private let environment: [String: String]
    private let fm = FileManager.default

    public init(home: String = NSHomeDirectory(),
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.home = home
        self.environment = environment
    }

    // MARK: - Finding Docker

    /// The first `docker` program that exists, in the order of `DockerParser.cliCandidates`.
    func locateCLI() -> String? {
        for path in DockerParser.cliCandidates(home: home) where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// False when DOCKER_HOST or the active docker context points at a remote engine (or at
    /// something Keel cannot read). In that case Keel runs nothing at all.
    func engineIsLocal() -> Bool {
        localSocketPath() != nil
    }

    /// The unix socket of the engine `docker` would talk to, or nil when that engine is remote or
    /// unknown. DOCKER_HOST wins, then the active context's endpoint, then the default socket.
    func localSocketPath() -> String? {
        let configDir: String
        if let custom = environment["DOCKER_CONFIG"], !custom.isEmpty {
            configDir = custom
        } else {
            configDir = home + "/.docker"
        }
        let config = fm.contents(atPath: configDir + "/config.json")
        let context = DockerParser.currentContext(envContext: environment["DOCKER_CONTEXT"], configJSON: config)
        var contextHost: String?
        if let name = context, !name.isEmpty, name != "default" {
            contextHost = hostOfContext(named: name, configDir: configDir)
        }
        guard DockerParser.isLocalEngine(dockerHost: environment["DOCKER_HOST"], contextName: context,
                                         contextHost: contextHost) else { return nil }
        if let host = environment["DOCKER_HOST"], !host.isEmpty {
            return DockerParser.socketPath(fromUnixURL: host)
        }
        if let host = contextHost { return DockerParser.socketPath(fromUnixURL: host) }
        return "/var/run/docker.sock"
    }

    /// True when something is listening on this unix socket right now. It only connects (the
    /// connection is closed at once, nothing is sent), so it can never start an engine that is not
    /// running. A missing file (ENOENT) or a stale one (ECONNREFUSED) means false.
    static func socketAccepts(_ path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard !bytes.isEmpty, bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutableBytes(of: &addr.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        var failure: Int32 = 0
        let result: Int32 = withUnsafePointer(to: &addr) { (pointer: UnsafePointer<sockaddr_un>) -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { (generic: UnsafePointer<sockaddr>) -> Int32 in
                let rc = connect(fd, generic, socklen_t(MemoryLayout<sockaddr_un>.size))
                failure = errno
                return rc
            }
        }
        return result == 0 || failure == EINPROGRESS || failure == EAGAIN
    }

    /// False only when the folder is known to be gone: `stat` says "no such file" and its parent
    /// folder exists. Folders macOS guards with a privacy prompt, and anything uncertain, count as
    /// "may exist" (see `DockerParser.isPrivacyGuarded`).
    static func mayExist(_ path: String, home: String) -> Bool {
        if DockerParser.isPrivacyGuarded(path, home: home) { return true }
        var info = stat()
        if stat(path, &info) == 0 { return true }
        guard errno == ENOENT else { return true }          // no access and the like: unknown
        var parentInfo = stat()
        let parent = (path as NSString).deletingLastPathComponent
        return stat(parent, &parentInfo) != 0               // parent missing too: unknown
    }

    /// Looks the named context up in ~/.docker/contexts/meta/<hash>/meta.json.
    private func hostOfContext(named name: String, configDir: String) -> String? {
        let root = configDir + "/contexts/meta"
        guard let folders = try? fm.contentsOfDirectory(atPath: root) else { return nil }
        for folder in folders {
            guard let data = fm.contents(atPath: root + "/" + folder + "/meta.json") else { continue }
            if let host = DockerParser.contextHost(metaJSON: data, wantedName: name) { return host }
        }
        return nil
    }

    // MARK: - Reading

    /// Runs `docker ps` and (when there are containers) `docker stats`. Call it from a background queue.
    /// - vmRunning: the caller's process scan found a container VM process. When false, nothing is
    ///   run: Keel never starts an engine.
    public func fetch(now: Date = Date(), vmRunning: Bool = true) -> DockerFetchResult {
        guard vmRunning, let cli = locateCLI(), let socketPath = localSocketPath(),
              DockerService.socketAccepts(socketPath) else { return .unavailable }

        let ps = Shell.run(executable: cli, args: ["ps", "--format", "{{json .}}"],
                           timeout: DockerService.dataTimeout)
        if ps.timedOut { return .timedOut }
        // A failing `docker ps` means the engine is not running (or not reachable): no Docker section.
        guard ps.ok else { return .unavailable }
        let rows = DockerParser.parsePS(ps.stdout)

        // Memory and CPU. If this one is slow or fails, the rows simply show no numbers, and the
        // idle clocks keep what they had (statsComplete is false).
        var stats: [DockerStatsRow] = []
        var statsComplete = true
        if !rows.isEmpty {
            let result = Shell.run(executable: cli, args: ["stats", "--no-stream", "--format", "{{json .}}"],
                                   timeout: DockerService.dataTimeout)
            if result.ok { stats = DockerParser.parseStats(result.stdout) } else { statsComplete = false }
        }

        let homeDir = home
        let built = DockerParser.containers(ps: rows, stats: stats) { DockerService.mayExist($0, home: homeDir) }
        return .ok(DockerSnapshot(containers: built.containers, hiddenCount: built.hidden, fetchedAt: now,
                                  statsComplete: statsComplete))
    }

    // MARK: - Stopping

    /// Stops one container the user confirmed. Before stopping it re-checks that the id is still
    /// running under the same name (a container can be removed and its name reused).
    /// The container is stopped, not removed: `docker start <name>` brings it back.
    public func stop(id: String, expectedName: String) -> DockerStopResult {
        guard DockerParser.isContainerId(id), let cli = locateCLI(), engineIsLocal() else { return .failed }
        // Same rule as reading: never wake an engine. If the engine stopped since the last reading,
        // its containers are not running anyway, so there is nothing to stop.
        guard let socketPath = localSocketPath(), DockerService.socketAccepts(socketPath) else { return .changed }

        let check = Shell.run(executable: cli, args: ["ps", "--filter", "id=" + id, "--format", "{{json .}}"],
                              timeout: DockerService.dataTimeout)
        guard check.ok else { return .failed }
        let sameContainer = DockerParser.parsePS(check.stdout).contains { row in
            (row.id.hasPrefix(id) || id.hasPrefix(row.id)) && row.name == expectedName
                && row.state.lowercased() == "running"
        }
        guard sameContainer else { return .changed }

        let stop = Shell.run(executable: cli, args: ["stop", "--time", "10", id],
                             timeout: DockerService.stopTimeout)
        return stop.ok ? .stopped : .failed
    }
}
