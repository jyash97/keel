// LidCheckRecorder.swift
// Layer: KeelCore / Awake / models (pure state machine).
// Follows the lid through the readings the app takes: a reading that sees the lid closed starts a period,
// readings and sleep notifications add to it, and the first reading that sees the lid open ends it and asks
// LidCheckRules for the verdict. It also says when the small "a closed period is open" marker on disk must
// be written or cleared, so a Keel that quits mid-period can say "inconclusive" at its next launch.
// No IO, no clock: the caller passes the time of every reading.
import Foundation

public struct LidCheckRecorder: Equatable {
    /// What to do with the saved marker after a reading.
    public enum PendingChange: Equatable {
        case none
        /// Write the marker: a worth-checking period has been open since this time.
        case set(Date)
        case clear
    }

    public struct Step: Equatable {
        /// The verdict, when this reading closed a period that has one.
        public var result: LidCheckResult?
        public var pending: PendingChange

        public init(result: LidCheckResult? = nil, pending: PendingChange = .none) {
            self.result = result
            self.pending = pending
        }
    }

    private var period: LidClosedPeriod?
    /// The marker found at launch: a period that was open when the last Keel quit. Used by the first reading.
    private var restoredClosedAt: Date?
    private var markerWritten = false

    /// - restoredClosedAt: the saved marker's time, when the last Keel quit with a worth-checking period open.
    public init(restoredClosedAt: Date? = nil) {
        self.restoredClosedAt = restoredClosedAt
        self.markerWritten = restoredClosedAt != nil
    }

    /// True while the lid is closed (and Keel has seen it).
    public var inProgress: Bool { return period != nil }

    /// Adds one reading. `expectedInterval` is how far apart readings should be right now.
    public mutating func observe(_ sample: LidSample, expectedInterval: TimeInterval) -> Step {
        var step = Step()

        if let restored = restoredClosedAt {
            restoredClosedAt = nil
            switch sample.lidClosed {
            case .some(true):
                // Keel started with the lid still closed: the period goes on, but Keel missed part of it.
                period = LidClosedPeriod(closedAt: restored, openedAt: sample.at, samples: [sample], events: [],
                                         expectedInterval: expectedInterval, keelGap: true, relevant: true)
                return step
            case .some(false):
                let old = LidClosedPeriod(closedAt: restored, openedAt: sample.at, samples: [sample], events: [],
                                          expectedInterval: expectedInterval, keelGap: true, relevant: true)
                step.result = LidCheckRules.evaluate(old)
                step.pending = .clear
                markerWritten = false
                return step
            case .none:
                step.pending = .clear
                markerWritten = false
                return step
            }
        }

        guard let closed = sample.lidClosed else {
            // Not readable: the reading still counts for the gap rule, but it changes nothing else.
            if period != nil { period?.samples.append(sample) }
            return step
        }

        if closed {
            if var current = period {
                current.samples.append(sample)
                current.expectedInterval = max(current.expectedInterval, expectedInterval)
                if sample.relevant && !current.relevant {
                    current.relevant = true
                    step.pending = .set(current.closedAt)
                    markerWritten = true
                }
                period = current
            } else {
                period = LidClosedPeriod(closedAt: sample.at, openedAt: sample.at, samples: [sample], events: [],
                                         expectedInterval: expectedInterval, keelGap: false, relevant: sample.relevant)
                if sample.relevant {
                    step.pending = .set(sample.at)
                    markerWritten = true
                }
            }
        } else if var finished = period {
            finished.samples.append(sample)
            finished.openedAt = sample.at
            period = nil
            step.result = LidCheckRules.evaluate(finished)
            if markerWritten {
                step.pending = .clear
                markerWritten = false
            }
        }
        return step
    }

    /// A sleep or wake notification. Only counts while a period is open (the app takes a reading at the
    /// moment of a willSleep first, so a lid closed by the sleep itself has a period by then).
    public mutating func note(_ event: LidSleepEvent) {
        if period != nil { period?.events.append(event) }
    }
}
