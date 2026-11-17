// DockerParser.swift
// Layer: KeelCore / Docker / rules (pure: text in, values out; no commands are run here and no clock is read).
// Turns the output of two Docker commands into DockerContainer values:
//   docker ps    --format '{{json .}}'            one JSON object per line: ID, Names, Image, RunningFor, Status, Labels, State
//   docker stats --no-stream --format '{{json .}}' one JSON object per line: ID, Name, MemUsage ("9.7MiB / 7.6GiB"), CPUPerc ("0.07%")
// It also holds the small rules around them: where the `docker` program may live, when Keel must
// NOT talk to an engine (a remote one), which processes are the Docker virtual machine, and the
// words shown on a row.
// The service that actually runs the commands is Services/DockerService.swift.
import Foundation

/// One line of `docker ps`, reduced to what Keel keeps. Labels are dropped except the two compose ones.
public struct DockerPSRow: Equatable {
    public var id: String
    public var name: String
    public var image: String
    public var runningFor: String
    public var status: String
    public var state: String
    public var composeProject: String?
    public var composeWorkingDir: String?

    public init(id: String, name: String, image: String, runningFor: String = "", status: String = "",
                state: String = "running", composeProject: String? = nil, composeWorkingDir: String? = nil) {
        self.id = id
        self.name = name
        self.image = image
        self.runningFor = runningFor
        self.status = status
        self.state = state
        self.composeProject = composeProject
        self.composeWorkingDir = composeWorkingDir
    }
}

/// One line of `docker stats`.
public struct DockerStatsRow: Equatable {
    public var id: String
    public var name: String
    public var memoryBytes: UInt64?
    public var cpuPercent: Double?

    public init(id: String, name: String, memoryBytes: UInt64?, cpuPercent: Double?) {
        self.id = id
        self.name = name
        self.memoryBytes = memoryBytes
        self.cpuPercent = cpuPercent
    }
}

public enum DockerParser {
    /// Most containers Keel keeps (the ones shown). The rest is only counted.
    public static let maxContainers = 50

    // MARK: - Where Docker is, and whether Keel may talk to it

    /// Places a `docker` command line tool may be, in the order Keel tries them: the usual
    /// Homebrew / manual installs, then Docker Desktop's own copy, then OrbStack's.
    public static func cliCandidates(home: String) -> [String] {
        ["/usr/local/bin/docker",
         "/opt/homebrew/bin/docker",
         home + "/.docker/bin/docker",
         "/Applications/Docker.app/Contents/Resources/bin/docker",
         home + "/.orbstack/bin/docker"]
    }

    /// True when talking to this engine stays on this Mac. Keel never touches a remote engine.
    /// - dockerHost: the DOCKER_HOST environment variable. Anything that is not `unix://...` is remote.
    /// - contextName: the active docker context (DOCKER_CONTEXT or `currentContext` in config.json).
    ///   nil, "" and "default" mean the built-in local one.
    /// - contextHost: the endpoint stored for that named context. Unknown means unsafe: skip.
    public static func isLocalEngine(dockerHost: String?, contextName: String?, contextHost: String?) -> Bool {
        if let host = dockerHost, !host.isEmpty, !host.hasPrefix("unix://") { return false }
        guard let name = contextName, !name.isEmpty, name != "default" else { return true }
        guard let host = contextHost else { return false }
        return host.hasPrefix("unix://")
    }

    /// The active context: the DOCKER_CONTEXT variable wins over `currentContext` in ~/.docker/config.json.
    public static func currentContext(envContext: String?, configJSON: Data?) -> String? {
        if let env = envContext, !env.isEmpty { return env }
        guard let data = configJSON,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return object["currentContext"] as? String
    }

    /// The file path inside a `unix:///path/to/docker.sock` endpoint; nil for anything else.
    public static func socketPath(fromUnixURL url: String) -> String? {
        guard url.hasPrefix("unix://") else { return nil }
        let path = String(url.dropFirst("unix://".count))
        return path.hasPrefix("/") ? path : nil
    }

    /// The docker endpoint of a context's meta.json (~/.docker/contexts/meta/<hash>/meta.json),
    /// or nil when the file is for another context.
    public static func contextHost(metaJSON: Data, wantedName: String) -> String? {
        guard let object = (try? JSONSerialization.jsonObject(with: metaJSON)) as? [String: Any],
              (object["Name"] as? String) == wantedName,
              let endpoints = object["Endpoints"] as? [String: Any],
              let docker = endpoints["docker"] as? [String: Any] else { return nil }
        return docker["Host"] as? String
    }

    /// A container id as `docker ps` prints it: 12 to 64 lowercase hex characters. Checked before an
    /// id is passed to `docker stop`, so nothing but an id can ever reach the command.
    public static func isContainerId(_ text: String) -> Bool {
        guard text.count >= 12, text.count <= 64 else { return false }
        return text.allSatisfy { $0.isASCII && $0.isHexDigit && !$0.isUppercase }
    }

    // MARK: - The virtual machine

    /// True for the processes that ARE the Docker virtual machine: Docker Desktop's
    /// `com.docker.virtualization` / `com.docker.hyperkit`, `qemu-system-*`, OrbStack's helper, and
    /// Colima / Lima. Their footprints are added up for the "Docker VM" row. (Matching is by the
    /// process name only, so it works whether or not the program sits inside an .app.)
    public static func isVMProcess(name: String) -> Bool {
        let n = name.lowercased()
        if n.hasPrefix("com.docker.virtualization") || n.hasPrefix("com.docker.hyperkit") { return true }
        if n.hasPrefix("qemu-system-") { return true }
        return n == "orbstack" || n == "orbstack helper" || n == "colima" || n == "limactl" || n == "lima"
    }

    /// Apple's Virtualization framework runs each VM in this XPC service, and the guest's memory is
    /// counted there, not in the program that started it. The kernel cuts process names to 31
    /// characters ("com.apple.Virtualization.Virtua"), so the path decides.
    public static func isAppleVirtualMachine(name: String, path: String) -> Bool {
        path.hasSuffix("/com.apple.Virtualization.VirtualMachine")
            || name.lowercased().hasPrefix("com.apple.virtualization.virtua")
    }

    /// Programs that run a container VM through Apple's Virtualization framework (Docker Desktop,
    /// Colima / Lima with `vmType: vz`, OrbStack, Podman via vfkit). When one of them is running,
    /// the Virtualization VM services on the Mac are counted as the Docker VM.
    public static func isVZController(name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("com.docker.virtualization") || n == "com.docker.backend" || n == "limactl"
            || n == "colima" || n == "orbstack helper" || n == "vfkit"
    }

    // MARK: - Reading the output

    /// Lines that are JSON objects; anything else (warnings, blank lines) is skipped.
    static func jsonLines(_ text: String) -> [[String: Any]] {
        var result: [[String: Any]] = []
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            guard line.first == "{", let data = String(line).data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            result.append(object)
        }
        return result
    }

    public static func parsePS(_ output: String) -> [DockerPSRow] {
        jsonLines(output).compactMap { object -> DockerPSRow? in
            guard let id = object["ID"] as? String, !id.isEmpty else { return nil }
            // A container linked under several names prints "web,app/web"; the first is its own.
            let names = (object["Names"] as? String) ?? ""
            let name = names.split(separator: ",").first.map { String($0) } ?? id
            let labels = (object["Labels"] as? String) ?? ""
            return DockerPSRow(id: id, name: name,
                               image: (object["Image"] as? String) ?? "",
                               runningFor: (object["RunningFor"] as? String) ?? "",
                               status: (object["Status"] as? String) ?? "",
                               state: (object["State"] as? String) ?? "running",
                               composeProject: labelValue(labels, key: "com.docker.compose.project"),
                               composeWorkingDir: labelValue(labels, key: "com.docker.compose.project.working_dir"))
        }
    }

    public static func parseStats(_ output: String) -> [DockerStatsRow] {
        jsonLines(output).compactMap { object -> DockerStatsRow? in
            let id = (object["ID"] as? String) ?? (object["Container"] as? String) ?? ""
            let name = (object["Name"] as? String) ?? ""
            guard !id.isEmpty || !name.isEmpty else { return nil }
            // "9.7MiB / 7.667GiB": the first number is what the container uses.
            let usage = (object["MemUsage"] as? String) ?? ""
            let used = usage.split(separator: "/").first.map { String($0) } ?? ""
            return DockerStatsRow(id: id, name: name, memoryBytes: parseBytes(used),
                                  cpuPercent: parsePercent((object["CPUPerc"] as? String) ?? ""))
        }
    }

    /// "9.7MiB" -> bytes. Binary units (KiB, MiB, GiB, TiB) and decimal ones (kB, MB, GB, TB) are understood.
    public static func parseBytes(_ text: String) -> UInt64? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let letter = t.firstIndex(where: { $0.isLetter }) else { return nil }
        let number = t[t.startIndex..<letter].trimmingCharacters(in: .whitespaces)
        guard let value = Double(number), value >= 0, value.isFinite else { return nil }
        let factor: Double
        switch t[letter...].lowercased() {
        case "b": factor = 1
        case "kib": factor = 1_024
        case "mib": factor = 1_048_576
        case "gib": factor = 1_073_741_824
        case "tib": factor = 1_099_511_627_776
        case "kb": factor = 1_000
        case "mb": factor = 1_000_000
        case "gb": factor = 1_000_000_000
        case "tb": factor = 1_000_000_000_000
        default: return nil
        }
        return UInt64(min(value * factor, 1e15))
    }

    /// "0.07%" -> 0.07. "--" (no data) -> nil.
    public static func parsePercent(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")
        guard let value = Double(t), value >= 0, value.isFinite else { return nil }
        return value
    }

    /// The value of one label in the comma separated "key=value,key2=value2" text of `docker ps`.
    /// A value may itself contain commas; it ends at the next ",name=" (a comma followed by
    /// something that looks like a label name and an equals sign).
    public static func labelValue(_ labels: String, key: String) -> String? {
        let needle = key + "="
        var from = labels.startIndex
        while let range = labels.range(of: needle, range: from..<labels.endIndex) {
            let atStart = range.lowerBound == labels.startIndex
            let afterComma = !atStart && labels[labels.index(before: range.lowerBound)] == ","
            if atStart || afterComma {
                let rest = labels[range.upperBound...]
                var value = String(rest)
                if let end = rest.range(of: ",[A-Za-z0-9_./-]+=", options: .regularExpression) {
                    value = String(rest[rest.startIndex..<end.lowerBound])
                }
                return value.isEmpty ? nil : value
            }
            from = range.upperBound
        }
        return nil
    }

    /// "3 hours ago" (RunningFor) -> "up 3 hours". Falls back to Status ("Up 3 hours (healthy)").
    public static func uptimeText(runningFor: String, status: String) -> String {
        var text = runningFor.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix(" ago") { text = String(text.dropLast(4)) }
        if text.isEmpty {
            var s = status.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("Up ") { s = String(s.dropFirst(3)) }
            if let paren = s.firstIndex(of: "(") { s = String(s[s.startIndex..<paren]) }
            text = s.trimmingCharacters(in: .whitespaces)
        }
        guard !text.isEmpty else { return "" }
        return "up " + text.prefix(1).lowercased() + String(text.dropFirst())
    }

    // MARK: - Putting it together

    /// The compose folder is gone: the label points at an absolute path that does not exist.
    public static func isOrphaned(workingDir: String?, directoryExists: (String) -> Bool) -> Bool {
        guard let dir = workingDir, dir.hasPrefix("/") else { return false }
        return !directoryExists(dir)
    }

    /// Folders macOS guards with a privacy prompt, or that may simply be unmounted (removable and
    /// network volumes). Keel never looks inside them to decide "orphaned": unknown counts as
    /// "still there", so asking never raises a permission prompt and an unplugged drive does not
    /// make containers look abandoned.
    public static func isPrivacyGuarded(_ path: String, home: String) -> Bool {
        if path.hasPrefix("/Volumes/") { return true }
        let guarded = ["/Desktop", "/Documents", "/Downloads", "/Library/Mobile Documents",
                       "/Library/CloudStorage"].map { home + $0 }
        return guarded.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Joins `docker ps` with `docker stats` (by id, or by name), keeps running containers, puts
    /// them in a steady order (compose projects first by name, then standalone ones, each by
    /// name) and keeps the first `maxContainers`.
    public static func containers(ps: [DockerPSRow], stats: [DockerStatsRow],
                                  directoryExists: (String) -> Bool) -> (containers: [DockerContainer], hidden: Int) {
        var list: [DockerContainer] = []
        for row in ps where row.state.lowercased() == "running" {
            let stat = stats.first { s in
                if !s.id.isEmpty && (row.id.hasPrefix(s.id) || s.id.hasPrefix(row.id)) { return true }
                return !s.name.isEmpty && s.name == row.name
            }
            list.append(DockerContainer(
                id: row.id, name: row.name, image: row.image,
                uptimeText: uptimeText(runningFor: row.runningFor, status: row.status),
                composeProject: row.composeProject, composeWorkingDir: row.composeWorkingDir,
                memoryBytes: stat?.memoryBytes, cpuPercent: stat?.cpuPercent,
                isOrphaned: isOrphaned(workingDir: row.composeWorkingDir, directoryExists: directoryExists)))
        }
        list.sort { a, b in
            (a.composeProject == nil ? 1 : 0, a.composeProject ?? "", a.name)
                < (b.composeProject == nil ? 1 : 0, b.composeProject ?? "", b.name)
        }
        let hidden = max(0, list.count - maxContainers)
        return (Array(list.prefix(maxContainers)), hidden)
    }

    // MARK: - Words on a row

    /// "Doing nothing · CPU under 1% for 1h 12m"
    public static func idleReason(seconds: Int) -> String {
        "Doing nothing \u{00B7} CPU under 1% for \(LeftoverReason.duration(TimeInterval(seconds)))"
    }

    /// "Its project folder is gone (old-app)"
    public static func orphanReason(workingDir: String?) -> String {
        guard let dir = workingDir, !dir.isEmpty else { return "Its project folder is gone" }
        let folder = URL(fileURLWithPath: dir).lastPathComponent
        return "Its project folder is gone (\(folder))"
    }
}
