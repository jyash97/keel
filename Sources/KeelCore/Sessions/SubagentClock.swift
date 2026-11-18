// SubagentClock.swift
// Layer: KeelCore / Sessions / rules (pure: the caller passes every clock reading in; no clock is read here).
// The times that put off the "may be stuck" judgement of a subagent, kept from one tick to the next (the app keeps
// one on its work queue):
//
//   last wake      the Mac woke from sleep. Two ways to know: the wake notification (`noteWake`), and the tick
//                  itself (`noteTick`): between two ticks the wall clock moved more than 30 s further than the
//                  system uptime, which stands still while the Mac sleeps. The tick that was due before the sleep
//                  can run before the wake notification arrives; without the second way it would count the whole
//                  sleep as silence and send a false "may be stuck".
//   held, all      the last tick at which Keel held every agent (the memory pause or frozen commands).
//   held, session  per parent session (`SessionActivity.key`): the last tick at which a limit pause applied to
//                  THAT session (its profile, Codex folder or conversation). A pause on one account never holds
//                  the subagents of another.
//
// Each of these counts like time asleep: silence and a tool's age start again from it (`resume(forSessionKey:)`).
// None of them is progress: an episode that was announced stays the same episode (`SubagentEpisodes`).
import Foundation

public struct SubagentClock: Equatable {
    /// How much further the wall clock may move than the system uptime between two ticks before the Mac is taken to
    /// have slept in between (a tick that runs late moves both alike; a small clock correction stays under this).
    public static let sleepGap: TimeInterval = 30

    /// The last wake from sleep, nil when none since launch.
    public private(set) var lastWake: Date?
    /// The last tick at which Keel held every agent.
    public private(set) var lastHeldAll: Date?
    /// Session key -> the last tick at which a limit pause held that session. Only live sessions are kept.
    public private(set) var heldSessions: [String: Date] = [:]
    /// The previous tick's wall clock and system uptime (seconds), for `noteTick`.
    public private(set) var lastWall: Date?
    public private(set) var lastUptime: TimeInterval?

    public init() {}

    /// True when the Mac slept between two readings: the wall clock moved more than `sleepGap` further than the
    /// system uptime. False for the first reading (nothing to compare with).
    public static func slept(previousWall: Date?, previousUptime: TimeInterval?, wall: Date,
                             uptime: TimeInterval) -> Bool {
        guard let beforeWall = previousWall, let beforeUptime = previousUptime else { return false }
        let wallMoved = wall.timeIntervalSince(beforeWall)
        let uptimeMoved = uptime - beforeUptime
        return wallMoved - uptimeMoved > sleepGap
    }

    /// The wake notification (or a sleep the tick found). An earlier time never replaces a later one, so the wake
    /// notification that arrives after the tick already noticed the sleep changes nothing.
    public mutating func noteWake(at date: Date) {
        if let known = lastWake, known >= date { return }
        lastWake = date
    }

    /// One tick's reading of the wall clock and the system uptime, taken together. Returns true when the Mac slept
    /// since the previous reading; the wake is then recorded at `wall`.
    @discardableResult
    public mutating func noteTick(wall: Date, uptime: TimeInterval) -> Bool {
        let didSleep = Self.slept(previousWall: lastWall, previousUptime: lastUptime, wall: wall, uptime: uptime)
        lastWall = wall
        lastUptime = uptime
        if didSleep { noteWake(at: wall) }
        return didSleep
    }

    /// Who Keel holds at this tick.
    /// - all: the memory pause or frozen commands hold every agent.
    /// - sessionKeys: the sessions a limit pause applies to (`SubagentRules.limitHeldSessionKeys`).
    /// - liveKeys: every running session; the others are forgotten.
    public mutating func noteHolds(all: Bool, sessionKeys: Set<String>, liveKeys: Set<String>, now: Date) {
        if all { lastHeldAll = now }
        var kept = heldSessions.filter { liveKeys.contains($0.key) }
        for key in sessionKeys { kept[key] = now }
        heldSessions = kept
    }

    /// The latest of the last wake and the last tick that held every agent: the same for every session.
    public var lastResume: Date? {
        [lastWake, lastHeldAll].compactMap { $0 }.max()
    }

    /// The latest time from which a subagent of this session is judged again: the last wake, the last tick that
    /// held every agent, or the last tick that held this session. nil when there was none.
    public func resume(forSessionKey key: String) -> Date? {
        [lastResume, heldSessions[key]].compactMap { $0 }.max()
    }
}
