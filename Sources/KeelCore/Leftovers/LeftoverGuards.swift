// LeftoverGuards.swift
// Layer: KeelCore / Leftovers / rules (pure).
// Guards decide that a process must NEVER be stale or stoppable, and say why in a few words.
// The first matching guard wins. Used for leftovers and for every row in an expanded group.
import Foundation

public enum LeftoverGuards {
    private static let multiplexers = ["tmux", "screen", "zellij"]
    private static let supervisorNames = ["pm2", "nodemon", "supervisord", "foreman", "overmind", "forever"]
    private static let supervisorCommandWords = ["pm2", "pm2-runtime", "nodemon", "supervisord", "foreman", "overmind"]
    private static let dockerWords = ["com.docker", "docker", "vpnkit", "qemu"]
    private static let serviceNames = ["postgres", "redis-server", "mysqld", "mongod", "nginx", "httpd",
                                       "ollama", "memcached", "elasticsearch"]
    private static let systemPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]

    /// True for a path inside macOS itself (/System, /usr/libexec, ...). Used by the guard below and
    /// by the Memory tab, which offers no Quit button for apps like Finder or the Dock.
    public static func isSystemPath(_ path: String) -> Bool {
        systemPrefixes.contains(where: { path.hasPrefix($0) })
    }

    /// The words for a Codex background service (or its updater) that something still uses.
    public static let codexServiceInUse = "Codex helper in use"

    /// - ancestors: the parent chain, nearest parent first (as far as the scan could see it).
    /// - inUseCodexService: pids of the Codex servers and updaters that are in use (see
    ///   `LeftoverEngine.inUseCodexService`). One of them is shared by every Codex session of the
    ///   terminal and the editors: stopping it ends their running turns, so it is never offered.
    /// - Returns: nil when no guard applies.
    public static func reason(for proc: ProcInfo, ancestors: [ProcInfo], ownPid: Int32,
                              inUseCodexService: Set<Int32> = []) -> String? {
        // Keel itself and the kernel / launchd.
        if proc.pid == ownPid { return "Keel itself" }
        if proc.pid <= 1 { return "macOS process" }

        // The Codex background service while a session, an app, a live parent or an open thread uses it.
        if inUseCodexService.contains(proc.pid) { return codexServiceInUse }

        // Terminal multiplexers: a detached tmux session is on purpose.
        for ancestor in ancestors {
            let n = ancestor.name.lowercased()
            if let hit = multiplexers.first(where: { n == $0 || n.hasPrefix($0 + "-") || n.hasPrefix($0 + " ") }) {
                return "Running in \(hit)"
            }
        }

        // Supervisors restart what they manage, so stopping the child is pointless or harmful.
        for candidate in [proc] + ancestors {
            if let hit = supervisor(in: candidate) { return "Managed by \(hit)" }
        }

        // Docker Desktop and its helpers: stop the container, not the VM.
        let nameAndPath = (proc.name + " " + proc.path).lowercased()
        if dockerWords.contains(where: { nameAndPath.contains($0) }) || proc.path.contains("Docker.app") {
            return "Docker: stop the container instead"
        }

        // Well-known background services.
        let lowerName = proc.name.lowercased()
        if serviceNames.contains(where: { lowerName == $0 || lowerName.hasPrefix($0) }) {
            return "Background service"
        }

        // launchd-managed services (checked after Docker and the known services, whose names
        // also look like reverse-DNS labels).
        for candidate in [proc] + ancestors where isLaunchdManaged(candidate) { return "Managed by launchd" }

        // Anything that ships with macOS.
        if isSystemPath(proc.path) { return "macOS process" }
        return nil
    }

    /// "pm2", "nodemon" ... when this process is itself a supervisor.
    static func supervisor(in proc: ProcInfo) -> String? {
        let name = proc.name.lowercased()
        let cmd = proc.commandLine.lowercased()
        for s in supervisorNames where name.hasPrefix(s) { return s }
        for s in supervisorCommandWords where LeftoverClassifier.containsWord(cmd, s) { return s }
        return nil
    }

    /// Heuristic: launchd service labels are reverse-DNS names ("com.example.agent"), and
    /// LaunchAgents live under ~/Library/LaunchAgents or /Library/LaunchDaemons.
    static func isLaunchdManaged(_ proc: ProcInfo) -> Bool {
        let name = proc.name.lowercased()
        if name.hasPrefix("com.") && name.contains(".") { return true }
        return proc.path.contains("/Library/LaunchAgents/") || proc.path.contains("/Library/LaunchDaemons/")
    }
}
