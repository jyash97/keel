// DockerIdleTracker.swift
// Layer: KeelCore / Docker / rules (pure; a value type that remembers a little between readings).
// "Idle" for a container means: its CPU was under 1 % in EVERY reading Keel took, for as long as
// the user's idle threshold. The tracker keeps one date per container id: the first reading of the
// current quiet stretch. A busy reading (1 % or more) or a missing reading clears it. Ids that are
// no longer running are dropped on every update, so the map never outgrows the container list.
//
// Honest limit: Keel reads Docker only while the panel is open on the Memory tab, so "every
// reading" means the readings it took, not the minutes in between.
import Foundation

public struct DockerIdleTracker {
    /// CPU under this many percent counts as quiet.
    public static let cpuLimit = 1.0

    private var firstQuiet: [String: Date] = [:]

    public init() {}

    /// Number of containers being tracked (tests use it to check pruning).
    public var trackedCount: Int { firstQuiet.count }

    /// Takes one reading of every running container and returns the same containers with
    /// `idleSeconds` and `isIdle` filled in.
    /// - statsValid: false when `docker stats` failed in this reading, so the CPU numbers are
    ///   missing. A missing number then says nothing: a container that was quiet keeps its clock.
    public mutating func update(containers: [DockerContainer], idleThreshold: TimeInterval, now: Date,
                                statsValid: Bool = true) -> [DockerContainer] {
        var kept: [String: Date] = [:]
        var result: [DockerContainer] = []
        for container in containers {
            var c = container
            if !statsValid {
                if let since = firstQuiet[container.id] {
                    kept[container.id] = since
                    c.idleSeconds = max(0, Int(now.timeIntervalSince(since)))
                    c.isIdle = TimeInterval(c.idleSeconds) >= idleThreshold
                } else {
                    c.idleSeconds = 0
                    c.isIdle = false
                }
            } else if let cpu = container.cpuPercent, cpu < Self.cpuLimit {
                let since = firstQuiet[container.id] ?? now
                kept[container.id] = since
                c.idleSeconds = max(0, Int(now.timeIntervalSince(since)))
                c.isIdle = TimeInterval(c.idleSeconds) >= idleThreshold
            } else {
                c.idleSeconds = 0
                c.isIdle = false
            }
            result.append(c)
        }
        firstQuiet = kept
        return result
    }
}
