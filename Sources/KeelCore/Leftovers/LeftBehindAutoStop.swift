// LeftBehindAutoStop.swift
// Layer: KeelCore / Leftovers / rules (pure: values in, values out; no clock, no IO).
// "Stop chats editors left behind" (Settings > Memory, `Config.stopLeftBehindAutomatically`, off by default). With it
// on, the tick stops by itself the editor chats Keel is SURE about and that the switch names
// (`LeftBehindCertainty.stopsAutomatically`: the editor let go, or another copy took over) once they have been quiet
// for 10 minutes. Never a spare worker (listed as certain, but it waits for the person), never a likely one (it may
// still be open in a tab), and never anything `LeftBehindRules.judge` leaves out: a held session, a Working or
// Needs-you one, one with a running subagent, a terminal session, an agent app's. Each chat is tried at most once (by
// its key, "pid:start"), so one that ignores SIGTERM is not signalled again; it stays listed for the person.
// The stop itself is the confirm card's path (StopPlan, ProcessStopper: identity re-checked right before the signal).
// What was stopped is summed in `LeftBehindStopSummary` (memory only) for one line on the Memory tab.
import Foundation

public enum LeftBehindAutoStop {
    /// A certain chat must have been quiet at least this long (10 minutes) before Keel stops it by itself.
    public static let quietSeconds: TimeInterval = 10 * 60

    /// The chats to stop now: certain, quiet for 10 minutes, with something to stop, not tried before (`tried` holds
    /// the keys of the chats already signalled).
    public static func select(_ chats: [LeftBehindSession], tried: Set<String>) -> [LeftBehindSession] {
        chats.filter { chat in
            chat.certainty.stopsAutomatically && TimeInterval(chat.quietSeconds) >= quietSeconds && !chat.targets.isEmpty
                && !tried.contains(chat.key)
        }
    }

    /// The keys of `tried` that are still live (`liveKeys`): a chat that is gone is forgotten, one that ignored the
    /// signal is remembered (and never signalled again).
    public static func prune(tried: Set<String>, liveKeys: Set<String>) -> Set<String> {
        tried.intersection(liveKeys)
    }
}

/// What the automatic stop has stopped since Keel started (memory only): the line "Keel stopped 12 chats Cursor left
/// behind · 2.4 GB freed".
public struct LeftBehindStopSummary: Equatable {
    /// Chats whose agent process is gone after the stop.
    public var count: Int
    /// Memory of the processes that are gone.
    public var bytes: UInt64
    /// The editors they belonged to, by name.
    public var hosts: [String]

    public init(count: Int = 0, bytes: UInt64 = 0, hosts: [String] = []) {
        self.count = count
        self.bytes = bytes
        self.hosts = hosts
    }

    /// The summary with one more stop added (a stop that freed nothing and ended no chat changes nothing).
    public func adding(count more: Int, bytes freed: UInt64, hosts names: [String]) -> LeftBehindStopSummary {
        guard more > 0 || freed > 0 else { return self }
        let all = Set(hosts).union(names)
        return LeftBehindStopSummary(count: count + max(0, more), bytes: bytes + freed, hosts: all.sorted())
    }
}
