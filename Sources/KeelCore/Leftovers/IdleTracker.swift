// IdleTracker.swift
// Layer: KeelCore / Leftovers / rules (pure).
// "Idle" means: the process's total CPU time has not changed for the idle threshold.
// This file holds the per-process bookkeeping as plain values: previous state + new sample -> new state.
// Also tracks "no established connection" time for servers, and converts socket port bytes.
import Foundation

/// What we remember about one process between scans.
public struct IdleState: Equatable {
    public var lastCpuNanos: UInt64
    /// When the CPU time last changed (or when we decided the process had been idle since start).
    public var lastChange: Date
    /// Last time the process used more than 1% CPU (used by the "busy parent" guard).
    public var lastBusy: Date?

    public init(lastCpuNanos: UInt64, lastChange: Date, lastBusy: Date? = nil) {
        self.lastCpuNanos = lastCpuNanos
        self.lastChange = lastChange
        self.lastBusy = lastBusy
    }
}

public enum IdleTracker {
    /// Under this much total CPU a process that never did anything counts as "idle since start".
    public static let negligibleCpuNanos: UInt64 = 1_000_000_000

    /// - Parameters:
    ///   - previous: state from the last scan (nil the first time we see the process)
    ///   - startDate: when the process started
    ///   - threshold: the idle threshold in seconds
    public static func update(previous: IdleState?, cpuNanos: UInt64, cpuPercent: Double,
                              startDate: Date, threshold: TimeInterval, now: Date) -> IdleState {
        let busy: Date? = cpuPercent > 1 ? now : previous?.lastBusy

        guard let prev = previous else {
            // First sight: we cannot know how long it was idle, so the clock starts now...
            // ...unless it is older than the threshold and has barely used any CPU at all.
            let oldAndQuiet = now.timeIntervalSince(startDate) > threshold && cpuNanos < negligibleCpuNanos
            return IdleState(lastCpuNanos: cpuNanos, lastChange: oldAndQuiet ? startDate : now, lastBusy: busy)
        }
        if cpuNanos != prev.lastCpuNanos {
            return IdleState(lastCpuNanos: cpuNanos, lastChange: now, lastBusy: busy)
        }
        return IdleState(lastCpuNanos: prev.lastCpuNanos, lastChange: prev.lastChange, lastBusy: busy)
    }

    public static func idleSeconds(_ state: IdleState, now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(state.lastChange))
    }

    public static func isIdle(_ state: IdleState, threshold: TimeInterval, now: Date) -> Bool {
        idleSeconds(state, now: now) >= threshold
    }

    /// "Live parent that's still busy": used more than 1% CPU in the last 2 minutes.
    public static func wasBusyRecently(_ state: IdleState?, now: Date) -> Bool {
        guard let busy = state?.lastBusy else { return false }
        return now.timeIntervalSince(busy) <= 120
    }
}

// MARK: - Sockets

/// What a socket check found for one process.
public struct SocketSnapshot: Equatable {
    /// Local port of the first TCP socket in LISTEN state, nil when it does not listen.
    public var listenPort: UInt16?
    /// Number of TCP sockets in ESTABLISHED state.
    public var established: Int
    /// ESTABLISHED sockets whose local port is one of this process's listening ports: a client (a browser
    /// tab) is connected to what it serves. Outbound connections (a database pool) are not counted.
    public var inbound: Int

    public init(listenPort: UInt16?, established: Int, inbound: Int = 0) {
        self.listenPort = listenPort
        self.established = established
        self.inbound = inbound
    }
}

/// Remembers when a listening process last had a client connected.
public struct ServerState: Equatable {
    public var port: UInt16?
    public var lastEstablished: Date

    public init(port: UInt16?, lastEstablished: Date) {
        self.port = port
        self.lastEstablished = lastEstablished
    }
}

public enum ServerActivity {
    /// - snapshot: nil when no socket check ran this scan (the previous state is kept).
    public static func update(previous: ServerState?, snapshot: SocketSnapshot?, now: Date) -> ServerState {
        guard let snap = snapshot else {
            return previous ?? ServerState(port: nil, lastEstablished: now)
        }
        if snap.established > 0 || previous == nil {
            return ServerState(port: snap.listenPort ?? previous?.port, lastEstablished: now)
        }
        return ServerState(port: snap.listenPort ?? previous?.port, lastEstablished: previous?.lastEstablished ?? now)
    }

    /// The port when this is a listening server with no connection for the whole threshold.
    public static func unusedPort(_ state: ServerState?, threshold: TimeInterval, now: Date) -> UInt16? {
        guard let state = state, let port = state.port else { return nil }
        return now.timeIntervalSince(state.lastEstablished) >= threshold ? port : nil
    }
}

public enum SocketMath {
    /// The kernel stores ports in network byte order (big endian) inside an Int32 field.
    /// Example: port 3000 = 0x0BB8 is stored as bytes B8 0B, i.e. the Int32 value 0x0000B80B on a
    /// little-endian CPU. Reading the low 16 bits and swapping them gives the real port.
    public static func port(fromNetworkOrder lport: Int32) -> UInt16 {
        UInt16(bigEndian: UInt16(truncatingIfNeeded: lport))
    }
}
