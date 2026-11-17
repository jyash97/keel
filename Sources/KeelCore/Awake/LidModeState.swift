// LidModeState.swift
// Layer: KeelCore / Awake / models.
// The plain values of lid-closed mode: where it is in its life, and what the system says about sleep.
import Foundation

/// Where lid-closed mode is.
public enum LidModePhase: Equatable {
    /// The setting is off. Nothing runs.
    case off
    /// The setting is on and Keel is waiting for its conditions (or for the next agent turn).
    case waiting
    /// The macOS admin password prompt is open.
    case asking
    /// Sleep is switched off and the root watchdog is running.
    case active
    /// The request was withdrawn; waiting for macOS to report that sleep is back.
    case restoring
}

/// What the footer and Settings need to know about lid-closed mode.
public struct LidModeState: Equatable {
    public var phase: LidModePhase
    /// When the run ends (the deadline given to the watchdog), while active or asking.
    public var until: Date?
    /// The battery floor the watchdog was started with.
    public var floor: Int
    /// While waiting: the one calm sentence that says why.
    public var reason: String?

    public init(phase: LidModePhase, until: Date? = nil, floor: Int = 25, reason: String? = nil) {
        self.phase = phase
        self.until = until
        self.floor = floor
        self.reason = reason
    }

    public static let off = LidModeState(phase: .off)
}

/// What `pmset -g` and the pid file say right now. Read without admin rights.
public struct SleepGuardStatus: Equatable {
    /// `pmset -g` reports SleepDisabled 1.
    public var sleepDisabled: Bool
    /// /var/run/keel-lid-awake.pid names a live process that is a Keel watchdog.
    public var watchdogAlive: Bool

    public init(sleepDisabled: Bool, watchdogAlive: Bool) {
        self.sleepDisabled = sleepDisabled
        self.watchdogAlive = watchdogAlive
    }
}
