// LeakDetector.swift
// Layer: KeelCore / Memory / rules (pure state machine, no system calls).
// Keeps a short memory history per agent and reports agents that grew by more than a
// threshold within the history window (11 minutes).
import Foundation

public struct LeakSample: Equatable {
    public var pid: Int32
    public var name: String
    /// The memory that restarting the session would free: the agent process plus its MCP servers.
    /// Not the whole tree: a build or test run that grows by 2 GB under the agent ends with that
    /// tool and is not a leak in the session.
    public var totalBytes: UInt64
    public var kind: ProcKind

    public init(pid: Int32, name: String, totalBytes: UInt64, kind: ProcKind = .other) {
        self.pid = pid
        self.name = name
        self.totalBytes = totalBytes
        self.kind = kind
    }
}

/// What to tell the user to do about a growing session, depending on the tool. Pure text.
public struct LeakAdvice: Equatable {
    /// Text before the command, the command (shown in a monospaced font; empty when there is none)
    /// and the text after it.
    public var before: String
    public var command: String
    public var after: String

    /// The whole sentence on one line, for notifications.
    public var sentence: String { before + command + after }

    public static func forKind(_ kind: ProcKind) -> LeakAdvice {
        switch kind {
        case .claudeCode:
            return LeakAdvice(before: "Quit it and run ", command: "claude --continue",
                              after: " in the same folder to pick up the conversation.")
        case .codex:
            return LeakAdvice(before: "Quit it and run ", command: "codex resume",
                              after: " to pick up the conversation.")
        default:
            return LeakAdvice(before: "Quit and restart it to free the memory.", command: "", after: "")
        }
    }
}

public struct LeakDetector {
    public static let windowSeconds: TimeInterval = 11 * 60

    /// The window in whole minutes, for the words that say how long a growth took.
    public static var windowMinutes: Int { Int(windowSeconds / 60) }

    /// "about 11 minutes": how the notice and the Memory card say over how long the memory grew.
    public static var windowPhrase: String { "about \(windowMinutes) minutes" }

    private struct Point {
        var date: Date
        var bytes: UInt64
    }

    public var thresholdBytes: UInt64
    private var history: [Int32: [Point]] = [:]

    public init(thresholdBytes: UInt64 = 2 * 1_073_741_824) {
        self.thresholdBytes = thresholdBytes
    }

    /// Records one sample per agent and returns the agents currently over the threshold.
    /// Agents that are no longer present are forgotten, so history never grows without bound.
    public mutating func update(samples: [LeakSample], now: Date) -> [LeakAlert] {
        var alerts: [LeakAlert] = []
        var alivePids = Set<Int32>()

        for sample in samples {
            alivePids.insert(sample.pid)
            var points = history[sample.pid] ?? []
            points.append(Point(date: now, bytes: sample.totalBytes))
            // Drop points older than the window.
            points.removeAll { now.timeIntervalSince($0.date) > LeakDetector.windowSeconds }
            history[sample.pid] = points

            if let lowest = points.map({ $0.bytes }).min(), sample.totalBytes > lowest {
                let growth = sample.totalBytes - lowest
                if growth >= thresholdBytes {
                    alerts.append(LeakAlert(pid: sample.pid, name: sample.name,
                                            growthBytes: growth, currentBytes: sample.totalBytes,
                                            kind: sample.kind))
                }
            }
        }
        history = history.filter { alivePids.contains($0.key) }
        return alerts
    }
}
