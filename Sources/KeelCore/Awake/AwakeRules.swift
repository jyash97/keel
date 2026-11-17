// AwakeRules.swift
// Layer: KeelCore / Awake / rules (pure).
// Decides whether "Agent Awake" should currently keep the Mac awake, what the footer says about it,
// whether a closed lid could keep the Mac running (clamshell mode), and what to tell the user after
// the Mac slept while an agent was working.
// Agent Awake holds an assertion against IDLE sleep only. Closing the lid of a MacBook still sleeps
// it, except in clamshell mode (power adapter, external display, and an external keyboard or mouse).
// Nothing here changes any system sleep setting. (The optional lid-closed mode is separate: see
// LidModeRules and LidModeCommand.)
// The rules are checked in a fixed order; the first one that applies wins.
import Foundation

/// What to tell the user after the Mac slept while an agent was working.
public struct SleepInterruptedNotice: Equatable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public enum AwakeRules {
    /// The longest Agent Awake stays on by itself: 4 hours, or the lid-closed hours when that setting
    /// is on and asks for more (see `decide(... maxHours:)`).
    public static let defaultMaxHours = 4
    public static let maxDuration: TimeInterval = TimeInterval(defaultMaxHours) * 3600
    public static let idleGrace: TimeInterval = 10 * 60

    /// The footer line while the switch is off.
    public static let offLine = "Agent Awake is off"
    /// The footer line while the switch is on and the Mac is being kept awake. The floor is the battery
    /// level at which Keel lets go (never below 10).
    public static func holdingLine(floor: Int) -> String {
        "Keeping your Mac awake while agents work \u{00B7} stops at \(floor)% battery"
    }
    /// The start of the holding line when the battery floor is left out (clamshell: on power).
    public static let holdingStart = "Keeping your Mac awake while agents work"
    /// Added to the Waiting line, and used in place of the battery tail of the holding line, when a
    /// closed lid would not sleep the Mac (see `clamshellPossible`).
    public static let clamshellHint = " \u{00B7} lid can close"
    /// The tooltip of the footer: what Agent Awake does and the lid, in full (the line itself stays short).
    public static let footerHelp = "Agent Awake stops your Mac from going to sleep on its own while an agent works. Closing the lid still puts a MacBook to sleep, unless lid-closed mode is on, or it is on power with an external display and keyboard or mouse."
    /// The tooltip when Agent Awake is on, lid-closed mode is off and the Mac is a laptop: the footer has no second
    /// line for the lid any more, so the tooltip says it and where to turn lid-closed mode on.
    public static let footerHelpLaptop = footerHelp + " Lid-closed mode (Settings > Mac) keeps agents running with the lid closed."
    /// The older second footer line and its text button (the button label is still used on the Now tab).
    public static let lidNote = "Closing the lid still sleeps the Mac"
    public static let lidButton = "Lid-closed mode\u{2026}"
    /// The body of the "Your Mac slept ..." notice (the notification and the card on the Now tab).
    public static let sleepNoticeBody = "Closing the lid sleeps a MacBook even with Agent Awake on. To keep agents running with the lid closed, turn on lid-closed mode, or use clamshell mode: power adapter, external display and keyboard or mouse."

    /// - thermal: 0 nominal, 1 fair, 2 serious, 3 critical (ProcessInfo.ThermalState raw values).
    /// - clamshell: true when `clamshellPossible` says a closed lid is fine; the footer then shows a hint.
    /// - maxHours: the time limit in hours (4 unless lid-closed mode is on and asks for more).
    public static func decide(enabled: Bool, lastAgentWork: Date?, onAC: Bool, batteryPercent: Int?,
                              floor: Int, thermal: Int, enabledAt: Date?, now: Date,
                              clamshell: Bool = false, maxHours: Int = 4) -> AwakeDecision {
        guard enabled else {
            return AwakeDecision(hold: false, line: offLine)
        }
        let hint = clamshell ? clamshellHint : ""

        let safeFloor = max(floor, 10)
        let started = enabledAt ?? now
        let elapsed = now.timeIntervalSince(started)
        let limitHours = max(maxHours, 1)
        if elapsed > TimeInterval(limitHours) * 3600 {
            return AwakeDecision(hold: false, line: "Agent Awake paused \u{00B7} \(limitHours)-hour limit reached",
                                 safetyReason: "the \(limitHours)-hour limit was reached", autoDisable: true)
        }
        if thermal >= 2 {
            return AwakeDecision(hold: false, line: "Agent Awake paused \u{00B7} Mac is hot", safetyReason: "the Mac is hot")
        }
        if !onAC, let percent = batteryPercent, percent <= safeFloor {
            return AwakeDecision(hold: false, line: "Agent Awake paused \u{00B7} battery at \(percent)%",
                                 safetyReason: "the battery is at \(percent)%")
        }
        guard let last = lastAgentWork, now.timeIntervalSince(last) <= idleGrace else {
            return AwakeDecision(hold: false, line: "Agent Awake is on \u{00B7} no agent is working" + hint)
        }
        // With the clamshell hint, the battery tail is replaced (not added to): on power there is no
        // battery level to stop at, and the line stays one short sentence.
        // The battery stop is named only when it can happen: on battery power, on a Mac that has one.
        if clamshell { return AwakeDecision(hold: true, line: holdingStart + clamshellHint) }
        if onAC || batteryPercent == nil { return AwakeDecision(hold: true, line: holdingStart) }
        return AwakeDecision(hold: true, line: holdingLine(floor: safeFloor))
    }

    /// True when closing the lid would not sleep the Mac: it is on the power adapter and an external
    /// display is online. (macOS also wants an external keyboard or mouse; Keel cannot see that, so
    /// the hint only says the lid *can* close.)
    public static func clamshellPossible(onAC: Bool, hasExternalDisplay: Bool) -> Bool {
        return onAC && hasExternalDisplay
    }

    /// The notice to show when the Mac wakes, or nil when there is nothing to say. It is only for a
    /// Mac that slept while Agent Awake was on and a session was working.
    /// - workingName: a short name for the first working session ("dunder · Claude Code"), or nil
    ///   when no session was working at the moment the Mac went to sleep.
    public static func sleepInterruptedWork(wasOn: Bool, workingName: String?) -> SleepInterruptedNotice? {
        guard wasOn, let name = workingName, !name.isEmpty else { return nil }
        return SleepInterruptedNotice(title: "Your Mac slept while \(name) was working", body: sleepNoticeBody)
    }
}
