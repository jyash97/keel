// LidModeRules.swift
// Layer: KeelCore / Awake / rules (pure).
// The decision table of lid-closed mode: when Keel may ask for the admin password, when it must
// withdraw its request, and the sentences the footer and Settings show. No IO, no clock (the caller
// passes `now`). The root watchdog repeats the safety checks on its own; see LidModeCommand.
import Foundation

/// Everything the decisions need, gathered by the caller.
public struct LidModeInputs: Equatable {
    /// Settings: "Keep running with the lid closed".
    public var settingOn: Bool
    /// The Agent Awake switch.
    public var awakeOn: Bool
    /// `AwakeRules.decide(...).hold`: false once no agent worked for the 10-minute grace, or on heat,
    /// low battery or the time limit.
    public var awakeHolding: Bool
    /// A session is Working and counts as work right now (the same `countsAsWork` rule as Agent Awake).
    public var agentWorking: Bool
    public var onAC: Bool
    public var batteryPercent: Int?
    public var floor: Int
    /// 0 nominal, 1 fair, 2 serious, 3 critical.
    public var thermal: Int
    public var now: Date
    /// When the running lid-closed run ends; nil when none is running.
    public var deadline: Date?

    public init(settingOn: Bool, awakeOn: Bool, awakeHolding: Bool, agentWorking: Bool, onAC: Bool,
                batteryPercent: Int?, floor: Int, thermal: Int, now: Date, deadline: Date?) {
        self.settingOn = settingOn
        self.awakeOn = awakeOn
        self.awakeHolding = awakeHolding
        self.agentWorking = agentWorking
        self.onAC = onAC
        self.batteryPercent = batteryPercent
        self.floor = floor
        self.thermal = thermal
        self.now = now
        self.deadline = deadline
    }
}

/// Why lid-closed mode may not start yet.
public enum LidModeBlock: Equatable {
    case settingOff
    case awakeOff
    case hot
    /// On battery and at or below the floor; nil percent means the battery could not be read.
    case lowBattery(Int?)
    case noAgentWork
}

/// The answer to "may Keel ask for the password now?"
public enum LidModeVerdict: Equatable {
    case engage
    case blocked(LidModeBlock)
}

/// Why a running lid-closed mode must be withdrawn.
public enum LidModeStop: Equatable {
    case settingOff
    case awakeOff
    /// Agent Awake itself let go: no agent worked for 10 minutes, or heat, battery or its time limit.
    case awakePaused
    case hot
    case lowBattery
    case timeLimit
}

public enum LidModeRules {
    public static let minHours = 1
    public static let maxHours = 8
    public static let defaultHours = 4

    /// Snaps the stepper value into 1 through 8 hours.
    public static func clampHours(_ hours: Int) -> Int {
        return min(max(hours, minHours), maxHours)
    }

    // MARK: - Decisions

    /// May Keel show the admin prompt now? Every condition must hold, checked in this order:
    /// setting on, Agent Awake on, Mac not hot, power (AC, or a battery above the floor), an agent working.
    public static func engage(_ i: LidModeInputs) -> LidModeVerdict {
        guard i.settingOn else { return .blocked(.settingOff) }
        guard i.awakeOn else { return .blocked(.awakeOff) }
        if i.thermal >= 2 { return .blocked(.hot) }
        if !i.onAC {
            guard let percent = i.batteryPercent else { return .blocked(.lowBattery(nil)) }
            if percent <= max(i.floor, 10) { return .blocked(.lowBattery(percent)) }
        }
        guard i.agentWorking else { return .blocked(.noAgentWork) }
        return .engage
    }

    /// Must a running lid-closed mode be withdrawn (the request file deleted)? nil means keep going.
    /// The battery stop is "at or below the floor": the same as starting, as Agent Awake's own pause and
    /// as the watchdog. The time limit is checked before "Agent Awake off", because Agent Awake turns
    /// itself off at its own limit and the run should then end with the time-limit sentence.
    public static func stop(_ i: LidModeInputs) -> LidModeStop? {
        if !i.settingOn { return .settingOff }
        if let deadline = i.deadline, i.now >= deadline { return .timeLimit }
        if !i.awakeOn { return .awakeOff }
        if i.thermal >= 2 { return .hot }
        if !i.onAC {
            guard let percent = i.batteryPercent else { return .lowBattery }
            if percent <= max(i.floor, 10) { return .lowBattery }
        }
        if !i.awakeHolding { return .awakePaused }
        return nil
    }

    /// Sleep is switched off, and no Keel watchdog is looking after it.
    public static func isLeftover(_ status: SleepGuardStatus) -> Bool {
        return status.sleepDisabled && !status.watchdogAlive
    }

    // MARK: - Words

    /// The footer sentence while waiting, for a block.
    public static func line(for block: LidModeBlock) -> String {
        switch block {
        case .settingOff:
            return ""
        case .awakeOff:
            return "Lid-closed mode starts when Agent Awake is on"
        case .hot:
            return "Lid-closed mode waits until the Mac cools down"
        case .lowBattery(let percent):
            if let percent = percent { return "Lid-closed mode waits: battery at \(percent)%" }
            return "Lid-closed mode waits for power or a charged battery"
        case .noAgentWork:
            return "Lid-closed mode can start once an agent works"
        }
    }

    /// Shown after a stop for safety, until agents have been idle for 10 minutes. Nil for stops that need no sentence.
    public static func stopNote(_ stop: LidModeStop) -> String? {
        switch stop {
        case .settingOff, .awakeOff, .awakePaused:
            return nil
        case .hot:
            return "Lid-closed mode stopped: the Mac is hot. Normal sleep is back."
        case .lowBattery:
            return "Lid-closed mode stopped: the battery is low. Normal sleep is back."
        case .timeLimit:
            return "Lid-closed mode stopped: time limit reached. Normal sleep is back."
        }
    }

    public static let cancelledNote = "Lid-closed mode not started (password cancelled)"
    public static let failedNote = "Lid-closed mode could not start. Normal sleep is unchanged."
    public static let endedNote = "Lid-closed mode ended. Normal sleep is back."
    public static let restoredNote = "Normal sleep restored. Lid-closed mode can be started again once agents have been idle for 10 minutes."
    /// The footer line while lid-closed mode is on, Agent Awake is on and no agent is working yet: the one short
    /// "armed" state (it replaces the Agent Awake line, which would only say that no agent is working). A run never
    /// starts by itself: the person presses Start (`offerButton`) once an agent works (UX review 5, N4).
    public static let armedLine = "Lid-closed mode is on \u{00B7} start it when an agent works"
    public static let nextTurnLine = "Lid-closed mode can be started again once agents have been idle for 10 minutes"

    // MARK: - The offer (the password prompt opens only from a click)

    /// The quiet line under the Agent Awake line while a run could start: agents work and every condition holds.
    public static let offerLine = "Agents are working. Start lid-closed mode before you close the lid."
    /// The button next to it (and in Settings). Only this click opens the macOS password prompt.
    public static let offerButton = "Start lid-closed mode"
    /// One Later notification per burst of work (no new one until agents have been idle for 10 minutes).
    public static let offerNoticeTitle = "Keep running with the lid closed?"
    public static let offerNoticeBody = "Agents are working. Open Keel and press Start lid-closed mode before you close the lid. macOS asks for your password."
    public static let askingLine = "Lid-closed mode · waiting for your password"
    public static let restoringLine = "Restoring normal sleep…"
    public static let leftoverLine = "Sleep is turned off and Keel is not managing it"
    public static let leftoverButton = "Restore normal sleep"
    public static let undoByHand = "To undo it by hand, run in Terminal: sudo pmset -a disablesleep 0 && sudo rm -f /Library/LaunchDaemons/app.keel.lid-restore.plist /Library/LaunchDaemons/app.tend.lid-restore.plist"   // old name, kept so files from Tend still load

    /// The card when a Keel run did not end normally (a crash, a restart, a killed watchdog). Sleep
    /// stays off until someone turns it on, so the card cannot be dismissed.
    public static let leftoverFirmMessage = "Lid-closed mode didn't end normally. Sleep is still off: this Mac won't sleep with the lid closed or on low battery."
    /// The card when sleep is off, no Keel watchdog is running and no unfinished Keel run is remembered
    /// (it may have been the user or another tool). It can be dismissed.
    public static let leftoverSoftMessage = "Sleep is turned off on this Mac, and no Keel run is managing it."
    /// The notification for the firm case.
    public static let leftoverNoticeTitle = "Sleep is still turned off"
    public static let leftoverNoticeBody = "Lid-closed mode didn't end normally, so this Mac won't sleep, even with the lid closed or on low battery. Open Keel to turn normal sleep back on."

    /// The soft card when normal sleep is on but the startup file of an earlier run is still there (a crash and a
    /// restart: the file did its job at startup, and only the next normal run would remove it). Harmless, but listed
    /// under "Allow in the Background" (fresh review 6).
    public static let startupFileMessage = "Keel's startup file from an earlier lid-closed run is still in /Library/LaunchDaemons. Sleep is normal; the file only turns normal sleep back on at startup. Removing it asks for your password once."
    public static let startupFileButton = "Remove it"

    /// A password prompt was cancelled again. The prompt only ever opens from a click, so nothing is held back: the
    /// Start button stays (no new notification until agents have been idle for 10 minutes). Kept as its own sentence
    /// for the lid check (`LidCheckRules.cause(forNote:)`).
    public static let cancelledTwiceNote = "Lid-closed mode not started. Start it from the Agent Awake row when you need it."
    /// Waiting for a watchdog from the last run to end before a new run may start.
    public static let previousRunLine = "Lid-closed mode waits for the last run to end"
    /// A run would end almost at once because Agent Awake ends soon.
    public static let awakeEndsSoonLine = "Lid-closed mode waits: Agent Awake ends soon"
    /// The shortest run worth a password prompt, in seconds.
    public static let minRunSeconds = 600

    /// "Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery"
    public static func activeLine(untilText: String, floor: Int) -> String {
        return "Keeping your Mac awake with the lid closed until \(untilText) \u{00B7} stops at \(floor)% battery"
    }

    /// The confirm card text shown the first time the setting is turned on. It says what Keel asks for,
    /// what it adds to the Mac for the length of a run, and when normal sleep comes back.
    public static func warningText(floor: Int, hours: Int) -> String {
        let unit = hours == 1 ? "hour" : "hours"
        return "While agents work with the lid closed, your Mac stays fully on, and the Apple menu cannot put it to sleep either. Use this only on a desk with airflow, never in a bag. "
            + "Keel asks for your password when a run starts. The same prompt adds one small file, /Library/LaunchDaemons/app.keel.lid-restore.plist, "
            + "that turns normal sleep back on at the next startup if a run is cut short (a crash or a power loss); a normal end removes it. "
            + "Keel turns normal sleep back on when agents have been idle for 10 minutes, the battery reaches \(floor)%, the Mac gets hot, Keel quits, or after \(hours) \(unit)."
    }

    /// "2:30 am", "11:05 pm": the app's 12-hour clock (lower-case am and pm), local time zone.
    public static func clockText(_ date: Date) -> String {
        return clockFormatter.string(from: date)
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        return f
    }()
}
