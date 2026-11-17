// SubagentText.swift
// Layer: KeelCore / Sessions / rules (pure copy).
// The words about subagents: the line on a session row ("2 subagents working", "1 subagent may be stuck · 14 min"),
// one line per subagent for the details, the notification and the Settings lines. Plain English, short sentences.
// A command is shown with anything that looks like a secret masked (LibraryRedaction) and never longer than 80
// characters (the script already cut it).
import Foundation

public enum SubagentText {
    /// The notification id of one stuck subagent: "stuck:<pid>:<startSec>:<agentId>". The pid and start time name
    /// the parent session (like "needs:<pid>:<start>"), so a click can open its terminal. The agent id is made of
    /// letters, digits, "_" and "-" only (`SubagentParser.isSafeId`), so the id never ends in "#e<digits>", which is
    /// reserved for the Notifier's fresh-id suffix.
    public static let notificationPrefix = "stuck:"

    public static func notificationId(for report: SubagentReport) -> String {
        "\(notificationPrefix)\(report.sessionPid):\(report.sessionStartSec):\(report.activity.agentId)"
    }

    /// The parent session of a "stuck:<pid>:<startSec>:<agentId>" id; nil for any other shape.
    public static func session(fromNotificationId id: String) -> (pid: Int32, startSec: UInt64)? {
        guard id.hasPrefix(notificationPrefix) else { return nil }
        let parts = id.components(separatedBy: ":")
        guard parts.count == 4, let pid = Int32(parts[1]), let start = UInt64(parts[2]),
              SubagentParser.isSafeId(parts[3]) else { return nil }
        return (pid, start)
    }

    public static let notificationTitle = "A subagent may be stuck"

    /// "general-purpose in api · no progress for 14 min · running `pnpm test --watch`". The folder is a name, not a
    /// path. Each part is left out when it is not known.
    public static func notificationBody(_ report: SubagentReport) -> String {
        var first = subagentName(report.activity)
        if let folder = report.activity.folderName { first += " in " + folder }
        var parts = [first, "no progress for " + minutes(report.noProgressSeconds)]
        if let step = currentStep(report.activity, quoted: true) { parts.append("running " + step) }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "general-purpose" (the type), or "Subagent" when the type is not known.
    public static func subagentName(_ activity: SubagentActivity) -> String {
        activity.agentType.isEmpty ? "Subagent" : activity.agentType
    }

    /// What it is doing: the masked command of a Bash tool (in backticks when `quoted`), else the tool's name; nil when no
    /// tool is running.
    public static func currentStep(_ activity: SubagentActivity, quoted: Bool) -> String? {
        guard let tool = activity.toolName else { return nil }
        if tool == SubagentRules.commandTool, let raw = activity.commandPreview, !raw.isEmpty {
            let command = LibraryRedaction.maskTokens(raw)
            return quoted ? "`" + command + "`" : command
        }
        return tool
    }

    /// "1 subagent working" / "2 subagents working"; with a stuck one: "1 subagent may be stuck \u{00B7} 14 min" (the
    /// count of the stuck ones and the longest silence). nil when the session has no subagent.
    public static func rowLine(_ reports: [SubagentReport]) -> String? {
        guard !reports.isEmpty else { return nil }
        let stuck = reports.filter { $0.status.isStuck }
        if stuck.isEmpty {
            return "\(reports.count) \(count(reports.count)) working"
        }
        let longest = stuck.map { $0.noProgressSeconds }.max() ?? 0
        return "\(stuck.count) \(count(stuck.count)) may be stuck \u{00B7} \(minutes(longest))"
    }

    /// One line per subagent: "general-purpose \u{00B7} running 12 min \u{00B7} last step 3 min ago \u{00B7} Bash: pnpm test".
    public static func detailLine(_ report: SubagentReport, now: Date) -> String {
        var parts = [subagentName(report.activity), "running " + minutes(report.runningSeconds)]
        parts.append(report.noProgressSeconds < 60 ? "last step just now"
                     : "last step " + minutes(report.noProgressSeconds) + " ago")
        if let step = currentStep(report.activity, quoted: false) {
            if report.activity.toolName == SubagentRules.commandTool, step != SubagentRules.commandTool {
                parts.append(SubagentRules.commandTool + ": " + step)
            } else {
                parts.append(step)
            }
        }
        if report.status.isStuck { parts.append("may be stuck") }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The lines under a session's tooltip or details: one per subagent.
    public static func detailLines(_ reports: [SubagentReport], now: Date) -> [String] {
        reports.map { detailLine($0, now: now) }
    }

    /// "subagent" / "subagents".
    static func count(_ n: Int) -> String { n == 1 ? "subagent" : "subagents" }

    /// "14 min", "1 h 5 min", "2 h". Under a minute still says "1 min", the smallest number the screen shows.
    public static func minutes(_ seconds: Int) -> String {
        let total = max(0, seconds) / 60
        if total < 60 { return "\(max(total, 1)) min" }
        let hours = total / 60
        let rest = total % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    // MARK: - Settings

    public static let settingTitle = "Tell me when a subagent may be stuck"
    public static let settingCaption = "When a helper agent has made no progress for a while. The Now tab shows it either way."
    public static let thresholdTitle = "Counts as stuck after"
    public static let thresholdCaption = "No progress for this long, with no tool running."

    /// "5 min", "10 min", "20 min", "30 min".
    public static func thresholdLabel(_ minutes: Int) -> String { "\(minutes) min" }
}
