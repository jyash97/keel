// PressureAlertRules.swift
// Layer: KeelCore / Memory / rules (pure: no clock, no notification centre).
// Decides when the "Memory is getting tight" / "Memory is very tight" notification goes out.
//
// It works from the same polled reading the screen shows (`MemorySnapshot.pressure`, the kernel's
// `kern.memorystatus_vm_pressure_level` read every tick), NOT from the kernel's pressure event. The event is
// not reliable: it never arrives for a pressure level that was already there when Keel started, and it may
// not be delivered at all. A level the screen calls Elevated or Critical must therefore always be able to
// alert.
//
// The rules:
//   - An alert goes out when the level RISES into an alerting level: Normal to Elevated (only when "Warn me
//     at" is Elevated), and anything to Critical.
//   - The first reading after launch counts as a rise when it is already alerting.
//   - Elevated to Critical always alerts. Each level has its own cooldown (10 minutes by default), so an
//     Elevated alert never hides a later Critical one.
//   - The same level does not alert again within its cooldown, and staying at a level never repeats.
//   - After memory went back to Normal for about a minute, a new rise may alert again (still respecting the
//     cooldown). A dip to Normal that is shorter than that does not count, so a level that flaps around the
//     edge does not send an alert on every swing; only a rise to a level above every alert of that episode
//     (Elevated, a short dip, then Critical) still alerts.
import Foundation

/// What to tell the person. The words are in the Keel target (`notifyPressure`).
public enum PressureAlert: Hashable {
    /// Elevated: "Memory is getting tight".
    case gettingTight
    /// Critical: "Memory is very tight".
    case veryTight
}

extension Pressure {
    /// 0 normal, 1 elevated, 2 critical: for comparing levels.
    public var severity: Int {
        switch self {
        case .normal: return 0
        case .warning: return 1
        case .critical: return 2
        }
    }
}

/// What the rule remembers between ticks. Memory only (never saved): a new launch starts empty, which is
/// what makes "already tight at launch" alert once.
public struct PressureAlertState: Equatable {
    /// The level at the previous reading; nil before the first one of this launch.
    public var previous: Pressure?
    /// True when a rise from Normal may alert: at launch, and again after a full calm minute.
    public var armed: Bool
    /// Since when the level has been Normal without a break; nil while it is not Normal.
    public var normalSince: Date?
    /// When each kind of alert was last sent.
    public var lastSent: [PressureAlert: Date]
    /// The highest level (`Pressure.severity`) alerted since the last calm minute; 0 when none. A rise from a short
    /// dip to Normal still alerts when it goes above it, so an Elevated alert never hides a later Critical one.
    public var alertedSeverity: Int

    public init(previous: Pressure? = nil, armed: Bool = true, normalSince: Date? = nil,
                lastSent: [PressureAlert: Date] = [:], alertedSeverity: Int = 0) {
        self.previous = previous
        self.armed = armed
        self.normalSince = normalSince
        self.lastSent = lastSent
        self.alertedSeverity = alertedSeverity
    }
}

public enum PressureAlertRules {
    /// The same kind of alert is not sent twice within this time (10 minutes, as before). The app passes
    /// cooldown 0 to the Notifier: this rule is the only place that limits these alerts.
    public static let cooldown: TimeInterval = 10 * 60
    /// Normal for this long makes the next rise count as new.
    public static let calmSeconds: TimeInterval = 60

    /// One reading in, the next state and what to send (nil = nothing) out. Call once per tick.
    public static func step(state: PressureAlertState, level: Pressure, warnAt: WarnLevel, now: Date,
                            cooldown: TimeInterval = PressureAlertRules.cooldown)
        -> (state: PressureAlertState, alert: PressureAlert?) {
        var next = state
        next.previous = level

        // Calm clock: how long memory has been Normal without a break.
        if level == .normal {
            if next.normalSince == nil { next.normalSince = now }
            if let since = next.normalSince, now.timeIntervalSince(since) >= calmSeconds {
                next.armed = true
                next.alertedSeverity = 0
            }
        } else {
            next.normalSince = nil
        }

        // Off never alerts. The state above is still kept up to date, so turning it on later behaves normally.
        let alerting = warnAt != .off && (level == .critical || (level == .warning && warnAt == .elevated))
        guard alerting else { return (next, nil) }

        // Did it rise into this level? (`state` is the situation before this reading.)
        let rose: Bool
        if let before = state.previous {
            if before.severity >= level.severity {
                rose = false                    // same level or falling: nothing new
            } else if before == .normal {
                // From Normal: after a calm minute (or at launch), or above everything this episode alerted.
                rose = state.armed || level.severity > state.alertedSeverity
            } else {
                rose = true                     // Elevated to Critical
            }
        } else {
            rose = true                         // the first reading after launch
        }
        guard rose else { return (next, nil) }

        let alert: PressureAlert = level == .critical ? .veryTight : .gettingTight
        if let last = state.lastSent[alert], now.timeIntervalSince(last) < cooldown { return (next, nil) }
        next.lastSent[alert] = now
        next.armed = false
        next.alertedSeverity = max(state.alertedSeverity, level.severity)
        return (next, alert)
    }
}
