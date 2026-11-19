// LidCheckRules.swift
// Layer: KeelCore / Awake / rules (pure).
// The verdict on one lid-closed period: did the Mac stay awake while the lid was shut? It takes the
// readings Keel noted (lid state, sleep and wake notifications, whether lid-closed mode was holding,
// whether an agent worked) and returns passed, failed or inconclusive. No IO, no clock.
//
// How it decides, in this order:
//   1. Under 30 seconds closed, or nothing worth checking happened: no result (nil).
//   2. Keel was not running for part of it: inconclusive.
//   3. A willSleep notification arrived while the lid was closed: failed.
//   4. A hole between two readings longer than 3 ticks (at least 45 s) with no notification: the Mac
//      slept or Keel was suspended. If lid-closed mode was holding right before the hole, Keel cannot
//      tell (inconclusive); otherwise it slept (failed).
//   5. No readings at all while the lid was closed: inconclusive.
//   6. Otherwise: passed.
import Foundation

public enum LidCheckRules {
    /// A lid closed for less than this is ignored (a glance at the screen, a bag zip).
    public static let minClosedSeconds: TimeInterval = 30
    /// A hole between readings counts as "slept or suspended" above this many ticks.
    public static let gapFactor: Double = 3
    /// But never below this many seconds (a busy Mac can delay one tick).
    public static let minGapSeconds: TimeInterval = 45
    /// The slowest tick rhythm of the app while the panel is closed (AppModel's TickRhythm.closed).
    public static let slowestTick: TimeInterval = 15
    /// A period carried over from a run of Keel that quit is dropped when it is older than this.
    public static let maxRestoredSeconds: TimeInterval = 24 * 3600

    /// The hole length, in seconds, above which two readings are too far apart.
    public static func gapThreshold(expectedInterval: TimeInterval) -> TimeInterval {
        return max(minGapSeconds, gapFactor * expectedInterval)
    }

    // MARK: - The moment

    /// Whether a tick reads the lid at all (one IOKit registry read on the main thread). It does while a lid-closed
    /// run exists (any phase but `.off`), while Agent Awake or the lid-closed setting is on, while a closed period is
    /// open (to see the lid open again), and for the first reading after a launch that found a period marker.
    /// Otherwise `isRelevant` is false for every reading, so no period could ever get a verdict: the reading is
    /// skipped and the result is the same. Sleep and wake always read the lid (they are rare).
    public static func readsLidOnTick(phase: LidModePhase, awakeOn: Bool, settingOn: Bool,
                                      periodOpen: Bool, restoredPending: Bool) -> Bool {
        periodOpen || restoredPending || phase != .off || awakeOn || settingOn
    }

    /// Is this moment worth a check? A lid-closed run is on, or an agent works while Agent Awake or the
    /// lid-closed setting is on. A lid closed on an idle Mac is nobody's business.
    public static func isRelevant(phase: LidModePhase, agentWorking: Bool, awakeOn: Bool, settingOn: Bool) -> Bool {
        switch phase {
        case .active, .asking, .restoring:
            return true
        case .off, .waiting:
            return agentWorking && (awakeOn || settingOn)
        }
    }

    /// Why lid-closed mode is not holding right now, or nil while it is.
    /// - engage: `LidModeRules.engage` for the current inputs.
    /// - note: the sentence lid-closed mode shows after a stop or a cancelled prompt (`lidRuntime.note`).
    /// - guardStatus: the last `pmset -g` read, nil when there is none recent.
    public static func notHoldingCause(phase: LidModePhase, engage: LidModeVerdict, note: String?,
                                       guardStatus: SleepGuardStatus?) -> LidCheckCause? {
        switch phase {
        case .active:
            if let status = guardStatus, !(status.sleepDisabled && status.watchdogAlive) { return .ranButSlept }
            return nil
        case .asking:
            return .askingPassword
        case .off:
            return .settingOff
        case .waiting, .restoring:
            if let fromNote = cause(forNote: note) { return fromNote }
            if phase == .restoring { return .runEnded }
            switch engage {
            case .engage:
                return .notStarted
            case .blocked(let block):
                return cause(for: block)
            }
        }
    }

    /// The cause a block of `LidModeRules.engage` stands for.
    public static func cause(for block: LidModeBlock) -> LidCheckCause {
        switch block {
        case .settingOff: return .settingOff
        case .awakeOff: return .awakeOff
        case .hot: return .hot
        case .lowBattery: return .lowBattery
        case .noAgentWork: return .noAgentWork
        }
    }

    /// The cause a remembered sentence stands for (the stop sentences and the password sentences of
    /// `LidModeRules`). nil for a sentence that explains nothing about sleep.
    public static func cause(forNote note: String?) -> LidCheckCause? {
        guard let note = note else { return nil }
        if note == LidModeRules.stopNote(.timeLimit) { return .timeLimit }
        if note == LidModeRules.stopNote(.hot) { return .hot }
        if note == LidModeRules.stopNote(.lowBattery) { return .lowBattery }
        if note == LidModeRules.cancelledNote || note == LidModeRules.cancelledTwiceNote { return .passwordCancelled }
        if note == LidModeRules.failedNote { return .notStarted }
        if note == LidModeRules.endedNote || note == LidModeRules.restoredNote { return .runEnded }
        return nil
    }

    // MARK: - The verdict

    /// The result for one closed period, or nil when there is nothing to say (too short, or nothing worth
    /// checking happened).
    public static func evaluate(_ period: LidClosedPeriod) -> LidCheckResult? {
        let duration = period.openedAt.timeIntervalSince(period.closedAt)
        guard duration >= minClosedSeconds else { return nil }
        guard period.relevant else { return nil }
        if period.keelGap && duration > maxRestoredSeconds { return nil }

        let samples = period.samples.sorted { $0.at < $1.at }
        let closedSamples = samples.filter { $0.lidClosed == true }
        let gaps = sleepGaps(period)
        let confirmed = gaps.filter { $0.confirmed }
        let unconfirmed = gaps.filter { !$0.confirmed }

        var names: [String] = []
        for sample in closedSamples {
            for name in sample.agents where !names.contains(name) { names.append(name) }
        }
        let agentsWorked = closedSamples.contains { !$0.agents.isEmpty }
        let modeWasActive = closedSamples.contains { $0.holding }

        func result(_ verdict: LidCheckVerdict, cause: LidCheckCause? = nil, battery: Int? = nil,
                    doubt: LidCheckDoubt? = nil) -> LidCheckResult {
            return LidCheckResult(verdict: verdict, closedAt: period.closedAt, openedAt: period.openedAt,
                                  sleepGaps: gaps, modeWasActive: modeWasActive, agentsWorked: agentsWorked,
                                  agentCount: names.count, cause: cause, batteryPercent: battery,
                                  doubt: doubt, agentNames: names)
        }

        if period.keelGap {
            return result(.inconclusive, doubt: .keelNotRunning)
        }
        if !confirmed.isEmpty {
            let why = failureCause(gap: confirmed[0], samples: samples)
            return result(.failed, cause: why.cause, battery: why.battery)
        }
        if !unconfirmed.isEmpty {
            // A hole with nothing said about sleep. If lid-closed mode was holding right before every hole,
            // the Mac most likely stayed awake and Keel was only held up: do not call that a failure.
            let allHeld = unconfirmed.allSatisfy { gap in
                let before = samples.last(where: { $0.at <= gap.start })
                return before?.holding == true
            }
            if allHeld { return result(.inconclusive, doubt: .checksPaused) }
            let why = failureCause(gap: unconfirmed[0], samples: samples)
            return result(.failed, cause: why.cause, battery: why.battery)
        }
        if closedSamples.isEmpty {
            return result(.inconclusive, doubt: .noReadings)
        }
        return result(.passed)
    }

    /// Why a failed period failed: read from the last reading at or before the first sleep.
    private static func failureCause(gap: LidSleepGap, samples: [LidSample]) -> (cause: LidCheckCause, battery: Int?) {
        let before = samples.last(where: { $0.at <= gap.start }) ?? samples.first
        var cause: LidCheckCause = .notStarted
        if let sample = before {
            if let reason = sample.cause {
                cause = reason
            } else if sample.holding {
                cause = .ranButSlept
            }
        }
        return (cause, before?.batteryPercent)
    }

    /// The sleeps in a period: each willSleep up to the next didWake (confirmed), and every hole between
    /// two readings longer than the threshold that no notification covers (not confirmed).
    public static func sleepGaps(_ period: LidClosedPeriod) -> [LidSleepGap] {
        var gaps: [LidSleepGap] = []
        var openStart: Date? = nil
        for event in period.events.sorted(by: { $0.at < $1.at }) {
            switch event.kind {
            case .willSleep:
                if openStart == nil { openStart = event.at }
            case .didWake:
                if let start = openStart {
                    gaps.append(LidSleepGap(start: start, end: max(event.at, start), confirmed: true))
                    openStart = nil
                }
            }
        }
        if let start = openStart {
            gaps.append(LidSleepGap(start: start, end: max(period.openedAt, start), confirmed: true))
        }

        let threshold = gapThreshold(expectedInterval: period.expectedInterval)
        let confirmedGaps = gaps
        var previous: LidSample? = nil
        for sample in period.samples.sorted(by: { $0.at < $1.at }) {
            if let before = previous, sample.at.timeIntervalSince(before.at) > threshold {
                let covered = confirmedGaps.contains { $0.start < sample.at && $0.end > before.at }
                if !covered {
                    gaps.append(LidSleepGap(start: before.at, end: sample.at, confirmed: false))
                }
            }
            previous = sample
        }
        return gaps.sorted { $0.start < $1.start }
    }
}
