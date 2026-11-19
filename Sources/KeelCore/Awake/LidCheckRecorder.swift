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

    /// True until the first reading after a launch that found a period marker (that reading settles it).
    public var awaitsRestoredReading: Bool { return restoredClosedAt != nil }

    /// How many readings the open period holds (0 when none is open). For tests: a long closed lid stays compact.
    public var sampleCount: Int { return period?.samples.count ?? 0 }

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
            if var current = period {
                period = nil   // so the samples array is not shared, and the append below does not copy it
                LidCheckRecorder.add(sample, to: &current.samples, expectedInterval: current.expectedInterval)
                period = current
            }
            return step
        }

        if closed {
            if var current = period {
                period = nil   // so the samples array is not shared, and the append below does not copy it
                current.expectedInterval = max(current.expectedInterval, expectedInterval)
                LidCheckRecorder.add(sample, to: &current.samples, expectedInterval: current.expectedInterval)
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

    /// Adds a reading to an open period without letting it grow by one entry per tick for as long as the lid stays
    /// closed (a weekend at 5 s ticks was tens of thousands of readings, each with the agents' names). When the
    /// last two readings and this one say the same thing (only the time differs), and dropping the middle one
    /// leaves no hole longer than the gap threshold, the middle one carries nothing and this one takes its place.
    /// The verdict (LidCheckRules.evaluate) is unchanged: it reads the holes between readings (none is made or
    /// removed: a hole is only ever longer than the threshold, and the merged span is not), the agents' names,
    /// `holding`, and the cause and battery of the last reading before a sleep (the kept neighbour says the same).
    /// The threshold only grows during a period (`expectedInterval` is a running maximum), so a merge stays valid.
    /// What is left: about one reading per threshold (45 s) plus one per change.
    static func add(_ sample: LidSample, to samples: inout [LidSample], expectedInterval: TimeInterval) {
        let count = samples.count
        if count >= 2 {
            let first = samples[count - 2]
            let middle = samples[count - 1]
            if first.at <= middle.at, middle.at <= sample.at,
               sameReading(first, middle), sameReading(middle, sample),
               sample.at.timeIntervalSince(first.at) <= LidCheckRules.gapThreshold(expectedInterval: expectedInterval) {
                samples[count - 1] = sample
                return
            }
        }
        samples.append(sample)
    }

    /// Two readings that differ at most in their time.
    private static func sameReading(_ a: LidSample, _ b: LidSample) -> Bool {
        var moved = a
        moved.at = b.at
        return moved == b
    }
}
