// LeftoverEngine+ServiceActivity.swift
// Layer: KeelCore / Leftovers / rules (pure; part of LeftoverEngine).
// The clocks of what runs below a Codex background service. Those processes are not judged by the
// leftover rules (the service's command trees report them, see the Codex README), but each gets an
// activity clock here: how long it has used no CPU, and how long its connections have not changed.
// The listening ports are remembered too. `ReportBuilder` turns both into the command trees' idle
// time and port. The clocks survive a Keel relaunch (`activityRecords` / `restoreActivity`).
// The stored properties (`serviceActivity`, `listenPorts`, `activityClocks`, `savedClocks`) are in
// LeftoverEngine.swift, because an extension cannot add any.
import Foundation

extension LeftoverEngine {
    /// The clocks behind `serviceActivity`.
    struct ActivityClock: Equatable {
        /// The last time the process used CPU (or the first time it was seen).
        var lastActive: Date
        /// Established TCP connections at the last socket check, nil before the first one.
        var established: Int?
        /// The last time that number changed (or the first time it was read).
        var lastConnChange: Date
        /// The process's total CPU time at the last scan, saved with the clock (see `activityRecords`).
        var cpuNanos: UInt64
    }

    /// A clock saved by an earlier run of Keel (see `restoreActivity`).
    struct SavedClock: Equatable {
        var lastActive: Date
        var cpuNanos: UInt64
    }

    /// A process using at least this much CPU counts as busy. A little CPU time that trickles in (a file
    /// watcher, a timer) is below it, so it does not keep a dev server awake for ever.
    static let activeCpuPercent = 1.0

    /// The pids of the processes that sit below a Codex server (children, grandchildren ...). The server
    /// itself and its updater are not in the set.
    static func serviceDescendantPids(procs: [ProcInfo], byPid: [Int32: ProcInfo]) -> Set<Int32> {
        guard procs.contains(where: { $0.codexRole == .server && !$0.isZombie }) else { return [] }
        var out = Set<Int32>()
        for p in procs where p.codexRole == nil && !p.isZombie {
            var current = p
            var steps = 0
            while steps < 40, let parent = byPid[current.ppid] {
                if parent.codexRole == .server {
                    out.insert(p.pid)
                    break
                }
                current = parent
                steps += 1
            }
        }
        return out
    }

    /// Keeps the activity clocks of what runs below a Codex server: one for CPU, one for connections.
    /// Called at the end of every `update`.
    mutating func updateServiceActivity(procs: [ProcInfo], byPid: [Int32: ProcInfo],
                                        sockets: [Int32: SocketSnapshot],
                                        idleThreshold: TimeInterval, now: Date) {
        let below = Self.serviceDescendantPids(procs: procs, byPid: byPid)
        var clocks: [ProcKey: ActivityClock] = [:]
        var result: [ProcKey: ProcessActivity] = [:]
        var ports = listenPorts
        for p in procs where below.contains(p.pid) {
            let key = p.key
            var clock: ActivityClock
            if let before = activityClocks[key] {
                clock = before
                if p.cpuPercent >= Self.activeCpuPercent { clock.lastActive = now }
                clock.cpuNanos = p.cpuNanos
            } else if let saved = savedClocks[key], p.cpuNanos >= saved.cpuNanos,
                      p.cpuNanos - saved.cpuNanos < IdleTracker.negligibleCpuNanos,
                      p.cpuPercent < Self.activeCpuPercent {
                // Keel was relaunched: the process did (almost) nothing since the clock was saved, so the
                // saved time still holds. Any real CPU use since then starts the clock now, below.
                clock = ActivityClock(lastActive: saved.lastActive, established: nil, lastConnChange: now,
                                      cpuNanos: p.cpuNanos)
            } else {
                // First sight: how long it was quiet before is unknown, so the clock starts now, unless
                // the process is older than the threshold and has hardly used any CPU at all.
                let start = Date(timeIntervalSince1970: TimeInterval(p.startSec))
                let oldAndQuiet = now.timeIntervalSince(start) > idleThreshold
                    && p.cpuNanos < IdleTracker.negligibleCpuNanos && p.cpuPercent < Self.activeCpuPercent
                clock = ActivityClock(lastActive: oldAndQuiet ? start : now, established: nil, lastConnChange: now,
                                      cpuNanos: p.cpuNanos)
            }
            if let snap = sockets[p.pid] {
                if let port = snap.listenPort { ports[key] = port }
                // A client (a browser tab) connected to the port it serves counts as use.
                if snap.inbound > 0 { clock.lastActive = now }
                if let was = clock.established, was != snap.established { clock.lastConnChange = now }
                clock.established = snap.established
            }
            clocks[key] = clock
            let idleSecs = Int(max(0, now.timeIntervalSince(clock.lastActive)))
            var quietSecs: Int?
            if clock.established != nil { quietSecs = Int(max(0, now.timeIntervalSince(clock.lastConnChange))) }
            result[key] = ProcessActivity(idleSeconds: idleSecs, networkQuietSeconds: quietSecs)
        }
        activityClocks = clocks
        serviceActivity = result
        listenPorts = ports.filter { clocks[$0.key] != nil }
        // Saved clocks are used at the first scan only.
        savedClocks = [:]
    }

    /// The CPU clocks of what runs below a Codex server, for saving: "pid:start" -> [lastActive, cpuNanos].
    /// Only pids, start times and two numbers: nothing about what the process does.
    public func activityRecords() -> [String: [Double]] {
        var out: [String: [Double]] = [:]
        for (key, clock) in activityClocks {
            out["\(key.pid):\(key.startSec)"] = [clock.lastActive.timeIntervalSince1970, Double(clock.cpuNanos)]
        }
        return out
    }

    /// Clocks saved by an earlier run of Keel. Used once, at the first scan.
    public mutating func restoreActivity(_ records: [String: [Double]]) {
        var saved: [ProcKey: SavedClock] = [:]
        for (text, values) in records {
            let parts = text.split(separator: ":")
            guard parts.count == 2, values.count == 2, let pid = Int32(parts[0]), let start = UInt64(parts[1]),
                  values[0].isFinite, values[1].isFinite, values[1] >= 0, values[1] < 1.0e18 else { continue }
            saved[ProcKey(pid: pid, startSec: start)] = SavedClock(
                lastActive: Date(timeIntervalSince1970: values[0]), cpuNanos: UInt64(values[1]))
        }
        savedClocks = saved
    }
}
