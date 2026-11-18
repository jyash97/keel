// MemoryPauseRules.swift
// Layer: KeelCore / SessionLimits / rules (pure: no clock, no files).
// "Pause agents when memory is tight": while the polled memory pressure (the same Normal / Elevated /
// Critical the screen shows) is at or above the level the person chose, Keel holds the agents that are
// working. A held agent waits before its next step and carries on by itself when memory frees up; see
// `keel-guard.sh` (KeelScripts.guardScript) for the waiting and GuardFileRules for the "memory" file.
//
// The rule is a small state machine, one `step` per tick:
//   - Enter: pressure at or above the level for at least 10 seconds in a row (a flicker does not pause).
//   - Lift:  pressure below the level for at least 30 seconds in a row.
//   - Safety cap: a pause never holds for more than 30 minutes in one go. After that Keel lets go and does
//     not pause again until the pressure has been below the level once for 30 seconds.
//   - Resume now (the button): lifts at once and does not pause again until the pressure has been below the
//     level for 30 seconds once, so it cannot snap straight back.
//   - Off: nothing is held, and a pause in progress ends.
//
// Honest limit: holding an agent stops it from starting new work (builds, tests, servers, more tool calls),
// which stops it adding to memory use. It does not free what the agent already holds.
import Foundation

/// The "Pause agents when memory is tight" setting, stored in `Config.pauseOnMemory`.
public enum MemoryPauseSetting: String, Codable, Equatable, CaseIterable {
    /// Never pause for memory (the default).
    case off
    /// Pause at Critical ("Very tight").
    case veryTight
    /// Pause at Elevated or Critical ("Getting tight").
    case gettingTight

    /// The lowest pressure that pauses; nil when off.
    public var threshold: Pressure? {
        switch self {
        case .off: return nil
        case .veryTight: return .critical
        case .gettingTight: return .warning
        }
    }
}

/// Why a memory pause ended (for the analytics event and the text).
public enum MemoryPauseEnd: Equatable {
    /// Memory freed up.
    case recovered
    /// The person pressed Resume now.
    case manual
    /// It had held for the longest allowed time.
    case cap
    /// The setting was turned off.
    case settingOff
}

/// What the rule remembers between ticks. Memory only (never saved): after a launch nothing is paused.
public struct MemoryPauseState: Equatable {
    /// When the current pause began; nil when nothing is held.
    public var pausedSince: Date?
    /// Since when the pressure has been at or above the level without a break; nil while it is below.
    public var overSince: Date?
    /// Since when the pressure has been below the level without a break; nil while it is at or above.
    public var underSince: Date?
    /// True after "Resume now" or the safety cap: no new pause until the pressure was below the level for 30 s.
    public var suppressed: Bool

    public init(pausedSince: Date? = nil, overSince: Date? = nil, underSince: Date? = nil, suppressed: Bool = false) {
        self.pausedSince = pausedSince
        self.overSince = overSince
        self.underSince = underSince
        self.suppressed = suppressed
    }

    public var isPaused: Bool { pausedSince != nil }
}

/// The result of one step.
public struct MemoryPauseOutcome: Equatable {
    public var state: MemoryPauseState
    /// True when a pause began in this step.
    public var started: Bool
    /// Set when a pause ended in this step.
    public var ended: MemoryPauseEnd?
}

public enum MemoryPauseRules {
    /// Pressure at or above the level for this long before a pause begins.
    public static let enterSeconds: TimeInterval = 10
    /// Pressure below the level for this long before a pause lifts (and before a suppressed pause may begin again).
    public static let exitSeconds: TimeInterval = 30
    /// A pause never holds longer than this in one go.
    public static let maxHoldSeconds: TimeInterval = 30 * 60

    /// One reading in: the next state and whether a pause began or ended. Call once per tick.
    public static func step(state: MemoryPauseState, setting: MemoryPauseSetting, pressure: Pressure,
                            now: Date) -> MemoryPauseOutcome {
        guard let threshold = setting.threshold else {
            // Off: forget everything; a pause in progress ends.
            return MemoryPauseOutcome(state: MemoryPauseState(), started: false,
                                      ended: state.isPaused ? .settingOff : nil)
        }
        var next = state
        let high = pressure.severity >= threshold.severity
        if high {
            next.underSince = nil
            if next.overSince == nil { next.overSince = now }
        } else {
            next.overSince = nil
            if next.underSince == nil { next.underSince = now }
        }
        // A suppressed pause becomes allowed again once memory has been fine for a while.
        if next.suppressed, let under = next.underSince, now.timeIntervalSince(under) >= exitSeconds {
            next.suppressed = false
        }

        var started = false
        var ended: MemoryPauseEnd?
        if let since = next.pausedSince {
            if now.timeIntervalSince(since) >= maxHoldSeconds {
                next.pausedSince = nil
                next.suppressed = true
                ended = .cap
            } else if let under = next.underSince, now.timeIntervalSince(under) >= exitSeconds {
                next.pausedSince = nil
                ended = .recovered
            }
        } else if high, !next.suppressed, let over = next.overSince, now.timeIntervalSince(over) >= enterSeconds {
            next.pausedSince = now
            started = true
        }
        return MemoryPauseOutcome(state: next, started: started, ended: ended)
    }

    /// "Resume now": lifts the pause and holds off a new one until memory has been fine for 30 seconds once.
    /// `ended` is nil when nothing was paused.
    public static func manualResume(state: MemoryPauseState, now: Date) -> MemoryPauseOutcome {
        guard state.isPaused else { return MemoryPauseOutcome(state: state, started: false, ended: nil) }
        var next = state
        next.pausedSince = nil
        next.suppressed = true
        return MemoryPauseOutcome(state: next, started: false, ended: .manual)
    }

    /// How long a pause has held, in whole seconds (0 when nothing is paused).
    public static func heldSeconds(state: MemoryPauseState, now: Date) -> Int {
        guard let since = state.pausedSince else { return 0 }
        return max(0, Int(now.timeIntervalSince(since)))
    }
}

/// What the Now tab and the notification need to know about a memory pause, built on the work queue and
/// handed to the main thread with the tick.
public struct MemoryPauseStatus: Equatable {
    /// True while the pressure is at Critical (the words say "very tight"); false at Elevated ("getting tight").
    public var isCritical: Bool

    public init(isCritical: Bool) {
        self.isCritical = isCritical
    }
}

/// The fixed English sentences of a memory pause.
public enum MemoryPauseText {
    /// The heading of the block on the Now tab: "Agents paused". Short, so it fits on one line beside Resume now at
    /// the panel's width; how tight memory is goes in the line under it (and in the header's memory dot).
    public static let title = "Agents paused"

    /// The line under the heading: "Memory is very tight. They carry on by themselves when memory frees up."
    public static func detail(_ status: MemoryPauseStatus) -> String {
        "Memory is \(status.isCritical ? "very" : "getting") tight. They carry on by themselves when memory frees up."
    }

    /// The line about how many sessions are held ("1 working session is on hold."), nil when none.
    public static func held(count: Int) -> String? {
        if count <= 0 { return nil }
        return count == 1 ? "1 working session is on hold." : "\(count) working sessions are on hold."
    }

    /// "3 commands frozen." for the Now tab while commands are frozen (see FreezeRules), nil when none.
    public static func frozen(count: Int) -> String? {
        if count <= 0 { return nil }
        return count == 1 ? "1 command frozen." : "\(count) commands frozen."
    }

    /// The honest limit, one line, for the caption in Settings and the block.
    public static let limitNote = "This stops agents starting new work. It does not free memory they already use."

    /// The notification when a pause begins.
    public static let notificationTitle = MemoryPauseText.title
    public static func notificationBody(_ status: MemoryPauseStatus) -> String {
        "Memory is \(status.isCritical ? "very" : "getting") tight. They'll carry on when memory frees up."
    }

    /// The sentence written into the memory guard file (an agent that waits does not print it, but a
    /// hook that cannot wait could).
    public static func reason(_ status: MemoryPauseStatus) -> String {
        "Keel is holding agents while memory is \(status.isCritical ? "very" : "getting") tight. They continue when memory frees up."
    }

    // Settings

    public static let settingTitle = "Pause agents when memory is tight"
    public static let settingCaption = "Agents wait before their next step and carry on when memory frees up."
    public static let settingScope = "Only agents that are working are held, and only a memory pause resumes by itself. A pause near a limit still waits for Resume."
    public static let settingNoGuard = "No agent has the check yet. It needs Show limits and status."

    /// The switch under the choice: freeze what the agents started while memory is very tight.
    public static let freezeTitle = "Also freeze running commands"
    public static let freezeCaption = "When memory is very tight, builds and servers your agents started pause for up to 90 s at a time."
    /// Under the Details of the memory pause setting: what a freeze does beyond the caption.
    public static let freezeDetail = "Frozen commands carry on where they stopped. An agent may stop and retry a command that was frozen past its time limit."

    public static func choiceTitle(_ setting: MemoryPauseSetting) -> String {
        switch setting {
        case .off: return "Off"
        case .veryTight: return "When very tight"
        case .gettingTight: return "As soon as it gets tight"
        }
    }
}
