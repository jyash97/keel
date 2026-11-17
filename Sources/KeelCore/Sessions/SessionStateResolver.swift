// SessionStateResolver.swift
// Layer: KeelCore / Sessions / rules (pure).
// Works out whether an agent session is working, idle or waiting for the user.
//
// Two sources, best first:
//   1. The latest Claude Code hook event for this exact session (needs "Connect Claude Code").
//      Hooks say precisely when a turn starts, when a tool runs and when Claude stops.
//      A Notification event is only "Needs you" for a real prompt (permission, a question).
//      Claude Code also sends one about a minute after it finished and sat idle ("Claude is
//      waiting for your input"); that one means Idle, not "Needs you".
//   2. Without hooks, or when a working event is older than `turnQuietLimit`: CPU. A working agent
//      spends long stretches near 0% CPU while it waits for the model, so a single quiet sample
//      proves nothing. The session therefore stays "working" until it has been quiet for
//      `quietHold` seconds (see SessionActivity). Without this hold the status flipped
//      working/idle every couple of seconds.
import Foundation

public enum SessionStateResolver {
    /// How long a Codex turn that has been quiet still counts as working (see CodexTurnRules).
    public static let workingWindow: TimeInterval = 15 * 60
    /// A working event (prompt / tool) younger than this proves the agent is busy. After it, the
    /// session stays Working only while its turn CPU (every non-MCP process of the tree) was above
    /// the threshold within this long: a 20 minute test run still counts, an interrupted turn
    /// (Esc fires no Stop hook) does not.
    public static let turnQuietLimit: TimeInterval = 5 * 60
    /// An approved command starts a child process this long after the prompt at the earliest (the
    /// prompt's own hook and status line scripts start at or just before the event).
    public static let approvalMargin: TimeInterval = 2
    /// CPU above this (percent of one core, the session's "work" CPU) counts as activity.
    public static let cpuWorkingThreshold: Double = 2
    /// Without hooks, a session counts as working until it has been quiet this long.
    public static let quietHold: TimeInterval = 60

    /// Notification kinds that only say "Claude is idle / signed in", not "Claude needs you".
    static let idleNotificationTypes: Set<String> = ["idle_prompt", "auth_success"]

    /// - lastBusy: the last time this session's CPU was above `cpuWorkingThreshold`
    ///   (from `SessionActivity`). nil when never seen busy.
    /// - toolStartedAfterPrompt: see `resolveDetailed`.
    public static func resolve(event: SessionEvent?, processStart: Date, cpuPercent: Double,
                               lastBusy: Date? = nil, toolStartedAfterPrompt: Bool = false,
                               now: Date) -> SessionStatus {
        resolveDetailed(event: event, processStart: processStart, cpuPercent: cpuPercent,
                        lastBusy: lastBusy, toolStartedAfterPrompt: toolStartedAfterPrompt, now: now).status
    }

    /// Like `resolve`, and also says since when the status holds when it came from a hook event
    /// (the event's time). nil means the status came from CPU. AppModel uses `since` to send one
    /// notification per "Needs you" event instead of one every few minutes.
    /// - toolStartedAfterPrompt: true when the newest event is a "Needs you" prompt and the session
    ///   has since started something (the approved command's process, or busy CPU after the prompt).
    ///   Claude Code sends no hook when the user approves, so this is the only sign the prompt was
    ///   answered. The status is then Working (from CPU, so `since` is nil) until PostToolUse arrives.
    public static func resolveDetailed(event: SessionEvent?, processStart: Date, cpuPercent: Double,
                                       lastBusy: Date? = nil, toolStartedAfterPrompt: Bool = false,
                                       now: Date) -> (status: SessionStatus, since: Date?) {
        // Only trust events that happened after this process started; older ones belong
        // to a previous session in the same folder.
        if let event = event, event.time >= processStart {
            switch event.name {
            case "Notification":
                if isIdleNotification(event) { return (.idle, event.time) }
                if toolStartedAfterPrompt { return (.working, nil) }
                let text = (event.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return (.needsYou(text.isEmpty ? "Waiting for you" : text), event.time)
            case "UserPromptSubmit", "PreToolUse", "PostToolUse":
                if now.timeIntervalSince(event.time) <= turnQuietLimit { return (.working, event.time) }
                // An older event proves nothing on its own (a turn that was interrupted with Esc fires
                // no Stop hook). It still counts while the turn's CPU showed life within the limit.
                if let busy = lastBusy, now.timeIntervalSince(busy) <= turnQuietLimit { return (.working, event.time) }
                // Otherwise ask the CPU rule below.
                break
            case "Stop", "SessionEnd", "SessionStart":
                return (.idle, event.time)
            default:
                break // unknown event: fall through to the CPU heuristic
            }
        }
        if cpuPercent > cpuWorkingThreshold { return (.working, nil) }
        if let busy = lastBusy, now.timeIntervalSince(busy) <= quietHold { return (.working, nil) }
        return (.idle, nil)
    }

    /// True for the "Claude is waiting for your input" notification (idle prompt). Newer Claude
    /// Code versions say so with `notification_type`; older ones only have the message text.
    static func isIdleNotification(_ event: SessionEvent) -> Bool {
        if let kind = event.notificationType, !kind.isEmpty {
            return idleNotificationTypes.contains(kind)
        }
        let text = (event.message ?? "").lowercased()
        return text.contains("waiting for your input")
    }
}
