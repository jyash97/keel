// FreezeSchedule.swift
// Layer: KeelCore / Memory / rules (pure: no clock, no files, no processes).
// The timing of "Also freeze running commands", one `step` per tick:
//   - Begin: the setting is on, a memory hold is active AND the polled pressure is Critical (Very tight),
//     whatever level the hold was chosen at, and the last stretch is at least 30 s over.
//   - Keep: while frozen, the next tick freezes commands that started since (until the stretch ends).
//   - Thaw, in this order of checks: the setting turned off, the hold lifted, 90 s frozen (the cap; then
//     30 s of rest before another stretch), or the pressure below Critical for 10 s in a row.
//   - Resume now and quit thaw at once (`manualThaw`, `shutdown`).
// Nothing is saved: after a launch nothing is frozen (ProcessFreezer continues what a crash left behind).
import Foundation

/// Why frozen commands were continued (the stats call them recovered, manual, cap, off and quit).
public enum FreezeThawReason: Equatable {
    /// Memory eased (below Very tight for 10 s) or the hold lifted.
    case recovered
    /// The person pressed Resume now.
    case manual
    /// Frozen for the longest allowed time (90 s).
    case cap
    /// The setting (or the memory pause itself) was turned off.
    case off
    /// Keel quit.
    case quit
}

/// What the schedule remembers between ticks. Memory only.
public struct FreezeState: Equatable {
    /// When the current freeze stretch began; nil when nothing is frozen.
    public var frozenSince: Date?
    /// Since when the pressure has been below Critical during the stretch; nil while it is Critical.
    public var belowSince: Date?
    /// When the last stretch ended at the cap: no new stretch for 30 s. nil when no rest is due.
    public var restingSince: Date?

    public init(frozenSince: Date? = nil, belowSince: Date? = nil, restingSince: Date? = nil) {
        self.frozenSince = frozenSince
        self.belowSince = belowSince
        self.restingSince = restingSince
    }

    public var isFrozen: Bool { frozenSince != nil }
}

/// What the caller does after a step.
public enum FreezeAction: Equatable {
    /// Nothing frozen, nothing to start.
    case none
    /// A stretch begins now: freeze the commands.
    case begin
    /// Still frozen: freeze commands that started since (the identities already frozen are skipped).
    case keep
    /// Continue every frozen command now.
    case thaw(FreezeThawReason)
}

public struct FreezeOutcome: Equatable {
    public var state: FreezeState
    public var action: FreezeAction
}

public enum FreezeSchedule {
    /// A stretch never lasts longer than this.
    public static let maxFreezeSeconds: TimeInterval = 90
    /// After a stretch ended at the cap, no new one for this long.
    public static let minRestSeconds: TimeInterval = 30
    /// The pressure must stay below Critical this long before the commands continue.
    public static let recoverSeconds: TimeInterval = 10
    /// The watchdog (a detached `sleep; kill -CONT`) fires this long after a stretch began: a Keel that
    /// crashed mid-stretch still continues everything. A little above the cap, so a normal thaw comes first.
    public static let watchdogSeconds = 100

    /// One reading in. Call once per tick, after the memory pause rule ran.
    /// - settingOn: freezing is on and the memory pause is on (and enforceable).
    /// - holdActive: a memory hold is active after this tick's pause step.
    /// - critical: the polled pressure is Critical.
    public static func step(state: FreezeState, settingOn: Bool, holdActive: Bool, critical: Bool,
                            now: Date) -> FreezeOutcome {
        var next = state
        if let since = state.frozenSince {
            if !settingOn {
                return thawed(next, .off, now: now)
            }
            if !holdActive {
                return thawed(next, .recovered, now: now)
            }
            if now.timeIntervalSince(since) >= maxFreezeSeconds {
                var outcome = thawed(next, .cap, now: now)
                outcome.state.restingSince = now
                return outcome
            }
            if critical {
                next.belowSince = nil
            } else {
                if next.belowSince == nil { next.belowSince = now }
                if let below = next.belowSince, now.timeIntervalSince(below) >= recoverSeconds {
                    return thawed(next, .recovered, now: now)
                }
            }
            return FreezeOutcome(state: next, action: .keep)
        }

        // Not frozen.
        if !settingOn {
            next.restingSince = nil
            return FreezeOutcome(state: next, action: .none)
        }
        let rested = next.restingSince.map { now.timeIntervalSince($0) >= minRestSeconds } ?? true
        if rested { next.restingSince = nil }
        if holdActive, critical, rested {
            next.frozenSince = now
            next.belowSince = nil
            return FreezeOutcome(state: next, action: .begin)
        }
        return FreezeOutcome(state: next, action: .none)
    }

    /// "Resume now": continue at once. `action` is `.none` when nothing was frozen.
    public static func manualThaw(state: FreezeState, now: Date) -> FreezeOutcome {
        guard state.isFrozen else { return FreezeOutcome(state: state, action: .none) }
        return thawed(state, .manual, now: now)
    }

    /// Keel quits: continue at once. `action` is `.none` when nothing was frozen.
    public static func shutdown(state: FreezeState, now: Date) -> FreezeOutcome {
        guard state.isFrozen else { return FreezeOutcome(state: state, action: .none) }
        return thawed(state, .quit, now: now)
    }

    /// How long the current stretch has lasted, in whole seconds (0 when nothing is frozen).
    public static func elapsedSeconds(state: FreezeState, now: Date) -> Int {
        guard let since = state.frozenSince else { return 0 }
        return max(0, Int(now.timeIntervalSince(since)))
    }

    /// Seconds the watchdog for a batch frozen `secondsIntoStretch` after the stretch began should sleep: it
    /// ends at the same moment as the first one (`watchdogSeconds` after the stretch began), at least 10 s
    /// from now.
    public static func watchdogDelay(secondsIntoStretch: Int) -> Int {
        max(10, watchdogSeconds - max(0, secondsIntoStretch))
    }

    private static func thawed(_ state: FreezeState, _ reason: FreezeThawReason, now: Date) -> FreezeOutcome {
        var next = state
        next.frozenSince = nil
        next.belowSince = nil
        return FreezeOutcome(state: next, action: .thaw(reason))
    }
}
