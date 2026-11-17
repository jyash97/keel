// LidCheckModels.swift
// Layer: KeelCore / Awake / models.
// The plain values of the lid check: what Keel notes while the lid is closed (samples and sleep events),
// and what it concludes when the lid opens (`LidCheckResult`). The decisions are in LidCheckRules, the
// words in LidCheckText, the recording in LidCheckRecorder and the saved copy in LidCheckStore.
import Foundation

/// How a lid-closed period ended up.
public enum LidCheckVerdict: String, Codable, Equatable {
    /// The Mac stayed awake for the whole period.
    case passed
    /// The Mac slept while the lid was closed.
    case failed
    /// Keel cannot tell (it was not running, or its readings were interrupted).
    case inconclusive
}

/// Why lid-closed mode was not holding at the moment the Mac slept. These are the real reasons
/// LidModeRules already knows (a block before a run, a stop during one) plus the password states.
public enum LidCheckCause: String, Codable, Equatable {
    /// "Keep running with the lid closed" was off.
    case settingOff
    /// The Agent Awake switch was off (lid-closed mode only runs with it on).
    case awakeOff
    /// No agent was working, so a run had not started.
    case noAgentWork
    /// A battery at or below the floor (the percent is kept next to it in the result).
    case lowBattery
    case hot
    /// The password prompt was open and not answered.
    case askingPassword
    /// The prompt was cancelled (once or twice).
    case passwordCancelled
    /// The run's time limit was reached.
    case timeLimit
    /// Everything allowed a run, but it had not started (yet), or it could not start.
    case notStarted
    /// A run had ended before the lid closed (agents idle for 10 minutes, or the watchdog ended it).
    case runEnded
    /// Lid-closed mode was running (or said so), yet macOS slept anyway.
    case ranButSlept
}

/// Why a result is "inconclusive".
public enum LidCheckDoubt: String, Codable, Equatable {
    /// Keel was not running for part of the period (it quit, crashed or the Mac was shut down).
    case keelNotRunning
    /// Keel's own readings stopped for a while, and nothing says the Mac slept.
    case checksPaused
    /// Keel took no reading while the lid was closed.
    case noReadings
}

/// One look at the Mac while Keel runs (every tick, and at every sleep and wake).
public struct LidSample: Equatable {
    public var at: Date
    /// IOKit `AppleClamshellState`; nil when it could not be read (and on a Mac without a lid).
    public var lidClosed: Bool?
    /// Lid-closed mode was active and `pmset` (when read recently) said sleep was off with a live watchdog.
    public var holding: Bool
    /// Why it was not holding; nil while holding.
    public var cause: LidCheckCause?
    public var batteryPercent: Int?
    /// This moment belongs to something worth checking: a lid-closed run was on, or an agent was working
    /// with Agent Awake (or the setting) on. A lid closed on an idle Mac is not checked at all.
    public var relevant: Bool
    /// "Claude Code in orbit": the working agents (folder names are already shown in the panel).
    /// Memory only: the saved result keeps a count, never these.
    public var agents: [String]

    public init(at: Date, lidClosed: Bool?, holding: Bool, cause: LidCheckCause?, batteryPercent: Int? = nil,
                relevant: Bool, agents: [String] = []) {
        self.at = at
        self.lidClosed = lidClosed
        self.holding = holding
        self.cause = cause
        self.batteryPercent = batteryPercent
        self.relevant = relevant
        self.agents = agents
    }
}

public enum LidSleepEventKind: Equatable {
    case willSleep
    case didWake
}

/// `NSWorkspace.willSleepNotification` or `didWakeNotification`, with the time Keel got it.
public struct LidSleepEvent: Equatable {
    public var at: Date
    public var kind: LidSleepEventKind

    public init(at: Date, kind: LidSleepEventKind) {
        self.at = at
        self.kind = kind
    }
}

/// A stretch in which the Mac slept (or Keel was suspended) while the lid was closed.
public struct LidSleepGap: Equatable, Codable {
    public var start: Date
    public var end: Date
    /// True when a willSleep notification said so; false when only a hole in Keel's readings showed it.
    public var confirmed: Bool

    public init(start: Date, end: Date, confirmed: Bool) {
        self.start = start
        self.end = end
        self.confirmed = confirmed
    }

    public var length: TimeInterval { end.timeIntervalSince(start) }
}

/// Everything noted between a lid closing and opening again. The input of `LidCheckRules.evaluate`.
public struct LidClosedPeriod: Equatable {
    /// The first reading that saw the lid closed (or the moment the Mac went to sleep with the lid closed).
    public var closedAt: Date
    /// The first reading that saw the lid open again.
    public var openedAt: Date
    /// In order. Includes the opening reading as the last one.
    public var samples: [LidSample]
    public var events: [LidSleepEvent]
    /// How far apart the readings should be (seconds), for the gap rule.
    public var expectedInterval: TimeInterval
    /// Keel was not running for part of the period (it was started with the lid already closed).
    public var keelGap: Bool
    /// Some moment of the period was worth checking (see `LidSample.relevant`).
    public var relevant: Bool

    public init(closedAt: Date, openedAt: Date, samples: [LidSample], events: [LidSleepEvent],
                expectedInterval: TimeInterval, keelGap: Bool = false, relevant: Bool) {
        self.closedAt = closedAt
        self.openedAt = openedAt
        self.samples = samples
        self.events = events
        self.expectedInterval = expectedInterval
        self.keelGap = keelGap
        self.relevant = relevant
    }
}

/// The verdict on one lid-closed period. Saved as small JSON (see LidCheckStore). The sentences are
/// built from these fields by LidCheckText, so the file holds no text and no names.
public struct LidCheckResult: Equatable, Codable {
    public var verdict: LidCheckVerdict
    public var closedAt: Date
    public var openedAt: Date
    public var sleepGaps: [LidSleepGap]
    /// Lid-closed mode was holding at some reading while the lid was closed.
    public var modeWasActive: Bool
    /// An agent was working at some reading while the lid was closed.
    public var agentsWorked: Bool
    public var agentCount: Int
    /// For a failed check: why lid-closed mode was not holding when the Mac slept.
    public var cause: LidCheckCause?
    public var batteryPercent: Int?
    /// For an inconclusive check: why.
    public var doubt: LidCheckDoubt?
    /// Memory only (never saved): the names of the agents that worked, for the sentence on the card.
    public var agentNames: [String] = []

    public init(verdict: LidCheckVerdict, closedAt: Date, openedAt: Date, sleepGaps: [LidSleepGap] = [],
                modeWasActive: Bool = false, agentsWorked: Bool = false, agentCount: Int = 0,
                cause: LidCheckCause? = nil, batteryPercent: Int? = nil, doubt: LidCheckDoubt? = nil,
                agentNames: [String] = []) {
        self.verdict = verdict
        self.closedAt = closedAt
        self.openedAt = openedAt
        self.sleepGaps = sleepGaps
        self.modeWasActive = modeWasActive
        self.agentsWorked = agentsWorked
        self.agentCount = agentCount
        self.cause = cause
        self.batteryPercent = batteryPercent
        self.doubt = doubt
        self.agentNames = agentNames
    }

    /// How long the lid was closed, in seconds.
    public var duration: TimeInterval { openedAt.timeIntervalSince(closedAt) }

    enum CodingKeys: String, CodingKey {
        case verdict, closedAt, openedAt, sleepGaps, modeWasActive, agentsWorked, agentCount, cause, batteryPercent, doubt
    }

    /// Tolerant: a missing or unknown optional value falls back to a default, so an older or newer file
    /// never blocks reading. Only the two times are required.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawVerdict = (try? c.decode(String.self, forKey: .verdict)) ?? ""
        verdict = LidCheckVerdict(rawValue: rawVerdict) ?? .inconclusive
        closedAt = try c.decode(Date.self, forKey: .closedAt)
        openedAt = try c.decode(Date.self, forKey: .openedAt)
        sleepGaps = (try? c.decode([LidSleepGap].self, forKey: .sleepGaps)) ?? []
        modeWasActive = (try? c.decode(Bool.self, forKey: .modeWasActive)) ?? false
        agentsWorked = (try? c.decode(Bool.self, forKey: .agentsWorked)) ?? false
        agentCount = (try? c.decode(Int.self, forKey: .agentCount)) ?? 0
        let rawCause = try? c.decode(String.self, forKey: .cause)
        cause = rawCause.flatMap { LidCheckCause(rawValue: $0) }
        batteryPercent = try? c.decode(Int.self, forKey: .batteryPercent)
        let rawDoubt = try? c.decode(String.self, forKey: .doubt)
        doubt = rawDoubt.flatMap { LidCheckDoubt(rawValue: $0) }
        agentNames = []
    }
}
