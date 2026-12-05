// SessionActivity.swift
// Layer: KeelCore / Sessions / rules (pure).
// Remembers, per agent session, the last moment its CPU showed activity. SessionStateResolver
// uses it to keep a session "working" through the quiet gaps while it waits for the model.
// The caller (AppModel) keeps the returned dictionary between ticks; nothing else is stored.
import Foundation

public enum SessionActivity {
    /// Identifies one process lifetime (a reused pid gets a new key because the start time differs).
    public static func key(pid: Int32, startSec: UInt64) -> String { "\(pid):\(startSec)" }

    /// Returns the updated "last busy" map. Sessions that no longer exist are dropped, so the
    /// map never grows beyond the number of live sessions.
    /// - cpu: which CPU number counts as activity. Default: the session's "work" CPU. AppModel
    ///   also keeps a second map built from `turnCpuPercent` (used while a hook says a turn runs).
    public static func update(previous: [String: Date], agents: [AgentSession], now: Date,
                              cpu: (AgentSession) -> Double = { $0.workCpuPercent }) -> [String: Date] {
        var next: [String: Date] = [:]
        for agent in agents {
            let k = agent.sessionKey
            if cpu(agent) > SessionStateResolver.cpuWorkingThreshold {
                next[k] = now
            } else if let last = previous[k] {
                next[k] = last
            }
        }
        return next
    }
}

extension AgentSession {
    /// This session's identity, `SessionActivity.key` ("pid:startSec"): the key of every per-session map.
    public var sessionKey: String { SessionActivity.key(pid: pid, startSec: startSec) }

    /// True when one of `pids` is in this session's process tree: the root, a member, or one of its agent
    /// processes (`agentPids`). How a permission request or a subagent is tied to exactly one session, so two
    /// sessions in one folder stay apart.
    public func treeContains(anyOf pids: [Int32]) -> Bool {
        var tree = Set(members.map { $0.pid } + agentPids)
        tree.insert(pid)
        return pids.contains(where: { tree.contains($0) })
    }
}
