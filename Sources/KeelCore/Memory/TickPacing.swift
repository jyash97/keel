// TickPacing.swift
// Layer: KeelCore / Memory / rules (pure: no clock, no queue) plus one tiny lock-guarded flag.
// How the sampling tick behaves when the Mac is short on memory (Very tight = the kernel's Critical level, heavy
// swap, a slow disk), so Keel stays responsive and does its essential work (pressure reading, the memory hold,
// frozen commands, the notifications) on time:
//
//   1. No pile-up. `refreshSoon` (a pressure event, a setting, an action) queues at most ONE extra tick
//      (`PendingFlag`), however often it is asked while a tick is slow. The timer itself never queues more than one
//      fire (a DispatchSource merges the fires that come due while its handler runs), and a merged fire that arrives
//      right after a slow tick is skipped (`timerFireShouldRun`), so a slow tick is followed by a rest instead of an
//      immediate second slow tick.
//   2. Optional reads wait. While the pressure is Critical, Keel's own disk use (a folder walk) is not measured (the
//      last value stays on screen), profile discovery runs every 60 s instead of every 10 s (at once when something
//      changed), and Docker is read every 120 s instead of every 30 s (only while the Memory tab is open anyway).
//      None of these is needed for the hold, the freeze or the alert.
//
// The rhythm itself (2 s with the panel open, 5 s closed under pressure, 15 s closed) and the timer's leeway live here
// too, so a test can check them against the rule that assumes them (SessionAssembler.cpuSampleWindow).
//
// See docs/flows/tick.md ("When memory is very tight").
import Foundation

public enum TickPacing {
    // MARK: - The timer's rhythm (AppModel.TickRhythm reads these)

    /// The panel is open: the screen is live.
    public static let openInterval: TimeInterval = 2
    /// The panel is closed and memory pressure is Elevated or Critical: alerts and the menu bar stay fresh.
    public static let pressureInterval: TimeInterval = 5
    /// The panel is closed and memory is Normal: the slow rhythm.
    public static let closedInterval: TimeInterval = 15
    /// How late macOS may run a fire while the panel is open, so it can batch Keel's wake-up with other work.
    public static let openLeewayMillis = 500
    /// The same for the closed rhythms. Not more: SessionAssembler's `cpuSampleWindow` (17 s) assumes a CPU sample
    /// reaches back at most the closed rhythm plus this leeway.
    public static let closedLeewayMillis = 2_000

    /// The leeway for a timer that repeats every `interval` seconds, in milliseconds: never zero (a zero leeway stops
    /// macOS from coalescing the wake-up with other work, which costs energy).
    public static func leewayMillis(forInterval interval: TimeInterval) -> Int {
        interval > openInterval ? closedLeewayMillis : openLeewayMillis
    }

    /// Keel's own disk use: at most this often (a folder walk).
    public static let selfStorageEvery: TimeInterval = 60
    /// Claude profiles: at most this often when memory is fine...
    public static let profilesEvery: TimeInterval = 10
    /// ...and this often while it is very tight.
    public static let profilesEveryWhenVeryTight: TimeInterval = 60
    /// Docker (Memory tab open) while memory is very tight. `docker stats` starts a process and wakes the engine's VM.
    public static let dockerEveryWhenVeryTight: TimeInterval = 120
    /// A timer fire that comes less than this long after the previous tick ended is skipped (see `timerFireShouldRun`).
    public static let minRestBetweenTicks: TimeInterval = 1

    /// True when optional work should wait: the polled pressure is Critical ("very tight").
    public static func isVeryTight(_ pressure: Pressure) -> Bool {
        pressure == .critical
    }

    /// Measure Keel's own disk use now? Once a minute, and never while memory is very tight.
    public static func selfStorageDue(last: Date, now: Date, pressure: Pressure) -> Bool {
        if isVeryTight(pressure) { return false }
        return now.timeIntervalSince(last) >= selfStorageEvery
    }

    /// Look for Claude profiles now? At once when something changed (`dirty`), otherwise every 10 s, or every 60 s
    /// while memory is very tight.
    public static func profilesDue(last: Date, now: Date, dirty: Bool, pressure: Pressure) -> Bool {
        if dirty { return true }
        let every = isVeryTight(pressure) ? profilesEveryWhenVeryTight : profilesEvery
        return now.timeIntervalSince(last) >= every
    }

    /// Seconds between two Docker readings: `normal` (30 s), or 120 s while memory is very tight.
    public static func dockerInterval(normal: TimeInterval, pressure: Pressure) -> TimeInterval {
        isVeryTight(pressure) ? max(normal, dockerEveryWhenVeryTight) : normal
    }

    /// Should a TIMER fire run a tick? No when the previous tick ended less than `minRestBetweenTicks` ago: that fire
    /// is the one the timer merged while a slow tick ran, and running it at once would keep the work queue busy
    /// without a break. The next regular fire runs. Times are seconds on a monotonic clock (system uptime), so a
    /// change of the wall clock cannot stop the ticks. An extra tick asked for with `refreshSoon` is never skipped.
    /// - lastTickEnded: when the previous tick finished; nil before the first one.
    public static func timerFireShouldRun(lastTickEnded: TimeInterval?, now: TimeInterval) -> Bool {
        guard let ended = lastTickEnded else { return true }
        // A clock that went backwards (it should not, it is monotonic): run rather than stall.
        if now < ended { return true }
        return now - ended >= minRestBetweenTicks
    }
}

/// At most one queued request: `claim()` is true for the first ask while none is pending, false for the others,
/// until `clear()`. Thread safe (any queue may ask; the work queue clears it right before the tick it queued runs,
/// so a change made during that tick still gets a tick of its own).
public final class PendingFlag {
    private let lock = NSLock()
    private var pending = false

    public init() {}

    /// True when the caller should queue the work (nothing was pending); the flag is then set.
    public func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if pending { return false }
        pending = true
        return true
    }

    /// The queued work is about to run: the next ask may queue again.
    public func clear() {
        lock.lock()
        pending = false
        lock.unlock()
    }

    /// For tests.
    public var isPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending
    }
}
