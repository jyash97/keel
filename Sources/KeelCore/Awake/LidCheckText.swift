// LidCheckText.swift
// Layer: KeelCore / Awake / rules (pure).
// The words of the lid check: the one plain sentence of a result, the reason and fix after a failure, the
// Settings line, and the notification. Calm, sentence case, no exclamation marks. Times are the 12-hour ("2:30 am")
// clock that lid-closed mode already uses (`LidModeRules.clockText`).
import Foundation

public enum LidCheckText {

    // MARK: - Fixed words

    public static let cardTitle = "Lid check"
    /// Under "Last lid-closed run" in Settings while lid-closed mode is on.
    public static let hint = "To test it: start an agent, close the lid for a minute, then open it. Keel checks it."
    public static let settingsButton = "Lid-closed mode\u{2026}"
    public static let notificationTitle = "Your Mac slept with the lid closed"

    /// The word next to the dot on the card.
    public static func word(_ verdict: LidCheckVerdict) -> String {
        switch verdict {
        case .passed: return "Passed"
        case .failed: return "Didn't hold"
        case .inconclusive: return "Couldn't tell"
        }
    }

    // MARK: - Sentences

    /// "1 h 12 min", "20 min", "45 s".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total) s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// "Claude Code in orbit"; just the tool when the session has no folder name of its own.
    public static func agentName(tool: String, folder: String) -> String {
        if folder.isEmpty || folder == tool { return tool }
        return "\(tool) in \(folder)"
    }

    /// "Claude Code in orbit", "Claude Code in orbit and Codex in api", "3 agents", "an agent".
    static func agentsPhrase(_ result: LidCheckResult) -> String {
        let names = result.agentNames
        if names.count == 1 { return names[0] }
        if names.count == 2 { return "\(names[0]) and \(names[1])" }
        let count = max(result.agentCount, names.count)
        if count <= 1 { return "an agent" }
        return "\(count) agents"
    }

    /// The one plain sentence (two for a pass).
    public static func summary(_ result: LidCheckResult) -> String {
        let closed = "Lid closed \(duration(result.duration))."
        switch result.verdict {
        case .passed:
            if result.agentsWorked {
                return "\(closed) Your Mac stayed awake and \(agentsPhrase(result)) kept working."
            }
            return "\(closed) Your Mac stayed awake; no agent was working."
        case .failed:
            return failedSentence(result)
        case .inconclusive:
            switch result.doubt ?? .noReadings {
            case .keelNotRunning:
                return "Keel wasn't running for part of this lid-closed period, so it can't tell if your Mac stayed awake."
            case .checksPaused:
                return "\(closed) Keel's checks were interrupted for a while, so it can't tell if your Mac stayed awake."
            case .noReadings:
                return "\(closed) Keel took no readings, so it can't tell if your Mac stayed awake."
            }
        }
    }

    private static func failedSentence(_ result: LidCheckResult) -> String {
        guard let first = result.sleepGaps.first else {
            return "Your Mac slept while the lid was closed."
        }
        let start = LidModeRules.clockText(first.start)
        let end = LidModeRules.clockText(first.end)
        if result.sleepGaps.count > 1 {
            return "Your Mac slept \(result.sleepGaps.count) times while the lid was closed, first at \(start)."
        }
        let after = first.start.timeIntervalSince(result.closedAt)
        if after < 20 {
            return "Your Mac slept as soon as the lid closed (\(start) to \(end))."
        }
        return "Your Mac slept \(duration(after)) after the lid closed (\(start) to \(end))."
    }

    /// Why lid-closed mode was not holding, as one short sentence.
    public static func reason(_ cause: LidCheckCause, batteryPercent: Int? = nil) -> String {
        switch cause {
        case .settingOff:
            return "Lid-closed mode was off."
        case .awakeOff:
            return "Agent Awake was off, and lid-closed mode only runs while it is on."
        case .noAgentWork:
            return "No agent was working at that moment, so a lid-closed run had not started."
        case .lowBattery:
            if let percent = batteryPercent { return "The battery was at \(percent)%, so Keel let the Mac sleep." }
            return "The battery was low, so Keel let the Mac sleep."
        case .hot:
            return "The Mac was hot, so Keel let it sleep."
        case .askingPassword:
            return "Keel was still waiting for your password."
        case .passwordCancelled:
            return "The password prompt was cancelled."
        case .timeLimit:
            return "The time limit of that run was reached."
        case .notStarted:
            return "A lid-closed run had not started yet."
        case .runEnded:
            return "The lid-closed run had already ended."
        case .ranButSlept:
            return "Lid-closed mode was running, but your Mac slept anyway."
        }
    }

    /// What to do about it, as one short sentence.
    public static func fix(_ cause: LidCheckCause) -> String {
        switch cause {
        case .settingOff:
            return "Turn on \u{201C}Keep running with the lid closed\u{201D} in Settings."
        case .awakeOff:
            return "Turn on Agent Awake in the panel footer before you close the lid."
        case .noAgentWork:
            return "Start it once an agent works (the Agent Awake row), then close the lid."
        case .lowBattery:
            return "Plug in, or lower \u{201C}Agent Awake stops below\u{201D} in Settings > Mac."
        case .hot:
            return "Give it airflow and try again once it has cooled down."
        case .askingPassword:
            return "Answer the password prompt before you close the lid."
        case .passwordCancelled:
            return "Turn lid-closed mode off and on in Settings to be asked again."
        case .timeLimit:
            return "Raise \u{201C}Longest run\u{201D} in Settings if you need more time."
        case .notStarted:
            return "Press Start lid-closed mode in the Agent Awake row and wait for it to say it is running, then close the lid."
        case .runEnded:
            return "It starts again once an agent works after 10 idle minutes."
        case .ranButSlept:
            return "If it happens again, turn lid-closed mode off and on in Settings."
        }
    }

    /// True when the fix is in Settings (the card then offers the "Lid-closed mode…" link).
    public static func fixIsInSettings(_ cause: LidCheckCause) -> Bool {
        switch cause {
        case .settingOff, .lowBattery, .passwordCancelled, .timeLimit, .ranButSlept:
            return true
        case .awakeOff, .noAgentWork, .hot, .askingPassword, .notStarted, .runEnded:
            return false
        }
    }

    /// The reason and fix of a failed result (nil for the others, or when the cause is unknown).
    public static func detail(_ result: LidCheckResult) -> String? {
        guard result.verdict == .failed, let cause = result.cause else { return nil }
        return reason(cause, batteryPercent: result.batteryPercent) + " " + fix(cause)
    }

    /// True for a failed result whose fix is in Settings.
    public static func offersSettings(_ result: LidCheckResult) -> Bool {
        guard result.verdict == .failed, let cause = result.cause else { return false }
        return fixIsInSettings(cause)
    }

    // MARK: - Settings and notification

    /// "Last lid-closed run: passed today 14:20 \u{00B7} 1 h 12 min", or the failed reason in its place.
    public static func settingsLine(_ result: LidCheckResult, now: Date, calendar: Calendar = Calendar.current) -> String {
        let when = "\(dayWord(result.openedAt, now: now, calendar: calendar)) \(LidModeRules.clockText(result.openedAt))"
        let lead = "Last lid-closed run: "
        switch result.verdict {
        case .passed:
            return lead + "passed \(when) \u{00B7} \(duration(result.duration))"
        case .failed:
            var line = lead + "failed \(when)"
            if let first = result.sleepGaps.first { line += " \u{00B7} slept at \(LidModeRules.clockText(first.start))" }
            if let cause = result.cause { line += " \u{00B7} " + reason(cause, batteryPercent: result.batteryPercent) }
            return line
        case .inconclusive:
            if result.doubt == .keelNotRunning { return lead + "inconclusive \(when)" }
            return lead + "inconclusive \(when) \u{00B7} \(duration(result.duration))"
        }
    }

    /// The body of the failed-check notification: when it slept, and why. No names.
    public static func notificationBody(_ result: LidCheckResult) -> String {
        var text = "Your Mac slept"
        if let first = result.sleepGaps.first { text += " at \(LidModeRules.clockText(first.start))" }
        text += "."
        if let cause = result.cause { text += " " + reason(cause, batteryPercent: result.batteryPercent) }
        return text
    }

    /// "today", "yesterday" or "12 Nov".
    public static func dayWord(_ date: Date, now: Date, calendar: Calendar = Calendar.current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday"
        }
        // Kept per calendar and time zone (`FixedDateFormatters`), not made on every call.
        return FixedDateFormatters.formatter(pattern: "d MMM", timeZone: calendar.timeZone, calendar: calendar)
            .string(from: date)
    }
}
