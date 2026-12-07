// AnalyticsEvent.swift
// Layer: KeelCore / Analytics / models (pure).
// THE canonical list of what Keel can send when someone opts in to anonymous usage stats. Nothing else can
// be sent: the only way to make an event is one of the factory functions at the bottom, and each one takes
// small enums, booleans, bucketed counts or the update's version number. There is no function that takes a
// free string, a path or a name. `AnalyticsRules.payload` drops any event name or property that is not
// listed here, so even a new call site cannot leak an extra field.
//
// Three things are generated from this file, so they can never drift from what is sent:
//   - Settings > Usage stats > "What's sent" (`AnalyticsText.sentList`, one line per event)
//   - docs/PRIVACY.md and docs/ANALYTICS.md (written from `AnalyticsEventName.propertyNames` and `summary`)
//   - the test that every property uses only allowed value types
//
// Names are snake_case, `object_action`. Counts are bucketed ("0", "1", "2-5", "6-20", "21+").
import Foundation

// MARK: - Values

/// A property value. Only these four shapes exist: a flag, a small number (a step, a percent level), a short
/// token from a fixed set (or a bucket, or a version number) and a list of such tokens.
public enum AnalyticsValue: Equatable {
    case bool(Bool)
    case int(Int)
    case text(String)
    case list([String])

    /// The value as JSON-ready Foundation data.
    public var json: Any {
        switch self {
        case .bool(let value): return value
        case .int(let value): return value
        case .text(let value): return value
        case .list(let value): return value
        }
    }
}

// MARK: - The fixed choices (property values)

public enum AnalyticsLaunchSource: String { case loginItem = "login_item", manual, url, unknown }
public enum AnalyticsPanelSource: String { case menuBar = "menu_bar", notification, url, onboarding, other }
public enum AnalyticsTab: String { case now, memory, workspace, library }
public enum AnalyticsTool: String { case claude, codex, shell }
public enum AnalyticsAgent: String { case claude, codex }
public enum AnalyticsHost: String { case terminal, iterm2, cursor, vscode, other }
public enum AnalyticsTerminalApp: String { case terminal, iterm2 }
/// Where a switch was made: the header pill or dropdown, Settings > Accounts, the menu bar's Account submenu, or elsewhere.
public enum AnalyticsAccountSource: String { case header, settings, menuBar = "menu_bar", other }
public enum AnalyticsScanTrigger: String { case manual, auto }
public enum AnalyticsCleanupKind: String { case worktree, nodeModules = "node_modules", protected, pruneRecords = "prune_records" }
public enum AnalyticsStopScope: String { case process, session, origin, allLeftovers = "all_leftovers", idle }
public enum AnalyticsPressure: String { case normal, elevated, critical }
public enum AnalyticsLimitWindow: String { case fiveHour = "five_hour", weekly }
public enum AnalyticsPauseReason: String { case fiveHour = "five_hour", weekly, budget }
/// What a permission request was about (Answer permission prompts in Keel). Never the command or the path.
public enum AnalyticsAskKind: String { case bash, edit, web, mcp, other }
/// How a permission request ended: you allowed it, denied it, chose the terminal (or answered there), or it timed out.
public enum AnalyticsAskAnswer: String { case allow, deny, terminal, timeout }
/// Where you answered: the panel or a notification button.
public enum AnalyticsAnswerPlace: String { case panel, notification }
/// How a memory pause ended: memory freed up, the person pressed Resume now, or it held for the longest allowed time.
public enum AnalyticsMemoryPauseEnd: String { case recovered, manual, cap }
/// Why frozen commands were continued: memory eased, the person pressed Resume now, the 90 second cap, the
/// setting was turned off, or Keel quit.
public enum AnalyticsFreezeEnd: String { case recovered, manual, cap, off, quit }
public enum AnalyticsToggleSource: String { case footer, settings, card, onboarding }
/// What macOS answered to the notification question.
public enum AnalyticsPermission: String { case granted, denied }
public enum AnalyticsAwakeEnd: String { case idle, battery, heat, timeLimit = "time_limit", manual, quit }
public enum AnalyticsLidResult: String { case approved, cancelled, failed }
public enum AnalyticsLidEnd: String {
    case settingOff = "setting_off", awakeOff = "awake_off", awakePaused = "awake_paused", hot
    case lowBattery = "low_battery", timeLimit = "time_limit", manual, quit
    /// The watchdog ended the run on its own (its deadline, battery, heat or 8 hours) or it stopped.
    case ended
}
public enum AnalyticsLoginItemStatus: String {
    case enabled, needsApproval = "needs_approval", launchAgent = "launch_agent", translocated, failed
}
/// The one support link Keel has: Star on GitHub (the last setup screen and Settings > Support Keel).
public enum AnalyticsSupportLink: String { case star }
public enum AnalyticsOptInSource: String { case onboarding, nowCard = "now_card", settings }

/// Why something failed, in a few words. Never the message: the text of an error can hold a path.
public enum AnalyticsFailure: String {
    case writeFailed = "write_failed", readFailed = "read_failed", unsupported, damaged, blocked, cancelled
    case commandFailed = "command_failed", nothingDone = "nothing_done", unknown
}

public enum AnalyticsErrorArea: String {
    case connect, workspace, loginItem = "login_item", library, lidMode = "lid_mode"
    case sessionLimits = "session_limits", config
}

/// One case per notification Keel sends.
public enum AnalyticsNotification: String {
    case needsYou = "needs_you", finished, memoryPressure = "memory_pressure", leak
    case idleProcesses = "idle_processes", limitReset = "limit_reset", update, macSlept = "mac_slept"
    case sleepStillOff = "sleep_still_off", awakePaused = "awake_paused", accountSwitch = "account_switch"
    case sessionPaused = "session_paused"
    case memoryPaused = "memory_paused"
    case ask
    case subagentStuck = "subagent_stuck"
    /// Work moved to usage credits past a limit, or stopped there (ids "credits:").
    case credits
    /// A session runs out the 5-hour limit within the hour at its pace (ids "burn:").
    case tokenBurn = "token_burn"
}

/// The settings that `feature_toggled` can name.
public enum AnalyticsFeature: String {
    case agentAwake = "agent_awake", lidMode = "lid_mode", sessionLimits = "session_limits"
    case openAtLogin = "open_at_login", checkForUpdates = "check_for_updates"
    case notifyFinished = "notify_finished", appsFollowSwitch = "apps_follow_switch"
    case memoryPause = "memory_pause"
    case freezeCommands = "freeze_commands"
    case answerPrompts = "answer_prompts"
    case notifyStuck = "notify_stuck"
    case notifyCredits = "notify_credits"
    case notifyTokenBurn = "notify_token_burn"
    case pauseBeforeCredits = "pause_before_credits"
}

// MARK: - The event names

public enum AnalyticsEventName: String, CaseIterable {
    // Lifecycle and retention
    case appLaunched = "app_launched"
    case appActive = "app_active"
    case appQuit = "app_quit"
    case panelOpened = "panel_opened"
    case tabViewed = "tab_viewed"
    case settingsOpened = "settings_opened"
    case notificationShown = "notification_shown"
    case notificationClicked = "notification_clicked"
    // Onboarding and activation
    case onboardingStarted = "onboarding_started"
    case onboardingStepViewed = "onboarding_step_viewed"
    case onboardingSkipped = "onboarding_skipped"
    case onboardingCompleted = "onboarding_completed"
    case onboardingGoalsChosen = "onboarding_goals_chosen"
    case onboardingApplied = "onboarding_applied"
    case notificationPermissionResult = "notification_permission_result"
    case accountConnectShown = "account_connect_shown"
    case accountConnected = "account_connected"
    case accountConnectFailed = "account_connect_failed"
    case accountDisconnected = "account_disconnected"
    case accountAdded = "account_added"
    case accountRemoved = "account_removed"
    case accountSwitched = "account_switched"
    case limitsFirstSeen = "limits_first_seen"
    case sessionJumped = "session_jumped"
    case terminalOpened = "terminal_opened"
    // Workspace funnel
    case workspaceScanStarted = "workspace_scan_started"
    case workspaceScanCompleted = "workspace_scan_completed"
    case cleanupConfirmShown = "cleanup_confirm_shown"
    case cleanupCancelled = "cleanup_cancelled"
    case cleanupCompleted = "cleanup_completed"
    // Memory funnel
    case memoryTabState = "memory_tab_state"
    case stopConfirmShown = "stop_confirm_shown"
    case stopCancelled = "stop_cancelled"
    case processesStopped = "processes_stopped"
    case dockerContainerStopped = "docker_container_stopped"
    case appQuitClicked = "app_quit_clicked"
    // Library funnel
    case libraryScanned = "library_scanned"
    case libraryExported = "library_exported"
    case libraryCompared = "library_compared"
    case globalSkillsCardShown = "global_skills_card_shown"
    case globalSkillsSynced = "global_skills_synced"
    // Usage limits
    case limitThresholdCrossed = "limit_threshold_crossed"
    case limitResetDetected = "limit_reset_detected"
    // Session limits funnel
    case sessionLimitsCardShown = "session_limits_card_shown"
    case sessionPaused = "session_paused"
    case sessionResumed = "session_resumed"
    // Answering permission prompts
    case askShown = "ask_shown"
    case askAnswered = "ask_answered"
    // Memory pause
    case memoryPauseStarted = "memory_pause_started"
    case memoryPauseLifted = "memory_pause_lifted"
    case commandsFrozen = "commands_frozen"
    case commandsThawed = "commands_thawed"
    // Agent Awake and lid-closed mode
    case featureToggled = "feature_toggled"
    case awakeEnded = "awake_ended"
    case lidModeWarningShown = "lid_mode_warning_shown"
    case lidRunStarted = "lid_run_started"
    case lidPasswordResult = "lid_password_result"
    case lidRunEnded = "lid_run_ended"
    case lidCheck = "lid_check"
    case macSleptWhileWorking = "mac_slept_while_working"
    case sleepRestoreClicked = "sleep_restore_clicked"
    // Updates, login item, support, errors
    case updateAvailableShown = "update_available_shown"
    case updateDownloadClicked = "update_download_clicked"
    case loginItemResult = "login_item_result"
    case supportClicked = "support_clicked"
    case errorShown = "error_shown"
    case analyticsOptedIn = "analytics_opted_in"

    /// The properties this event may carry besides the ones every event has (`AnalyticsContext.propertyNames`).
    public var propertyNames: [String] {
        switch self {
        case .appLaunched: return ["launch_source", "first_launch"]
        case .appActive:
            return ["claude_connected", "codex_found", "agent_awake_on", "lid_mode_enabled", "session_limits_on",
                    "open_at_login", "check_for_updates", "notify_finished", "appearance", "menu_bar_mode"]
        case .appQuit: return ["uptime"]
        case .panelOpened: return ["source"]
        case .tabViewed: return ["tab"]
        case .notificationShown, .notificationClicked: return ["kind"]
        case .onboardingStepViewed: return ["step"]
        case .onboardingSkipped: return ["at_step"]
        case .onboardingCompleted: return ["stats_opt_in"]
        case .onboardingGoalsChosen: return ["goals"]
        case .onboardingApplied: return ["results"]
        case .notificationPermissionResult: return ["result"]
        case .accountConnectShown, .accountConnected, .accountDisconnected, .limitsFirstSeen: return ["tool"]
        case .accountConnectFailed: return ["tool", "code"]
        case .accountSwitched: return ["source"]
        case .sessionJumped: return ["agent", "host"]
        case .terminalOpened: return ["app"]
        case .workspaceScanStarted: return ["trigger"]
        case .workspaceScanCompleted: return ["worktrees", "stale", "protected", "repos", "duration"]
        case .cleanupConfirmShown: return ["kind", "count"]
        case .cleanupCancelled: return ["kind"]
        case .cleanupCompleted: return ["kind", "count", "skipped"]
        case .memoryTabState: return ["leftovers", "idle_processes", "docker_running", "pressure"]
        case .stopConfirmShown: return ["scope", "count"]
        case .stopCancelled: return ["scope"]
        case .processesStopped: return ["scope", "count", "force"]
        case .libraryScanned: return ["items", "skills", "mcp_servers", "plugins", "findings", "tools"]
        case .globalSkillsSynced: return ["linked"]
        case .limitThresholdCrossed: return ["tool", "window", "level"]
        case .limitResetDetected: return ["tool", "early"]
        case .sessionPaused: return ["tool", "reason"]
        case .sessionResumed: return ["tool"]
        case .askShown: return ["tool", "kind"]
        case .askAnswered: return ["answer", "where", "seconds"]
        case .memoryPauseStarted: return ["level"]
        case .memoryPauseLifted: return ["reason", "duration"]
        case .commandsFrozen: return ["count"]
        case .commandsThawed: return ["reason", "duration"]
        case .featureToggled: return ["feature", "on", "source"]
        case .awakeEnded: return ["reason"]
        case .lidPasswordResult: return ["result"]
        case .lidRunEnded: return ["reason"]
        case .lidCheck: return ["result", "duration"]
        case .updateAvailableShown, .updateDownloadClicked: return ["version"]
        case .loginItemResult: return ["status"]
        case .supportClicked: return ["link"]
        case .errorShown: return ["area", "code"]
        case .analyticsOptedIn: return ["source"]
        case .settingsOpened, .onboardingStarted, .accountAdded, .accountRemoved, .dockerContainerStopped,
             .appQuitClicked, .libraryExported, .libraryCompared, .globalSkillsCardShown,
             .sessionLimitsCardShown, .lidModeWarningShown, .lidRunStarted, .macSleptWhileWorking,
             .sleepRestoreClicked:
            return []
        }
    }

    /// One short plain line for "What's sent" in Settings and for the docs.
    public var summary: String {
        switch self {
        case .appLaunched: return "Keel started: how (login item, by hand, a link) and whether it is the first time."
        case .appActive: return "Once a day: which features are switched on (yes or no), the theme and the menu bar mode."
        case .appQuit: return "Keel quit, and how long it had been running (in ranges)."
        case .panelOpened: return "The panel was opened, and from where (menu bar, notification, link)."
        case .tabViewed: return "You switched to the Now, Memory, Workspace or Library tab."
        case .settingsOpened: return "Settings was opened."
        case .notificationShown: return "A notification was shown, and which kind. Never its text."
        case .notificationClicked: return "A notification was clicked, and which kind."
        case .onboardingStarted: return "The first-launch introduction began."
        case .onboardingStepViewed: return "A setup screen (1 to 5; 4 is the folders step, 5 the backup step) was shown, in the setup or as a step new after an update."
        case .onboardingSkipped: return "The setup was skipped, and at which screen."
        case .onboardingCompleted: return "The setup was finished with Open Keel, and whether stats were switched on there."
        case .onboardingGoalsChosen: return "Which setup goals you ticked (limits, needs_you, memory, disk, awake). Nothing else."
        case .onboardingApplied: return "What each ticked setup goal came to: ok or failed. No error text."
        case .notificationPermissionResult: return "What macOS answered when Keel asked to send notifications: granted or denied."
        case .accountConnectShown: return "The card that asks before connecting Claude Code or the shell was shown."
        case .accountConnected: return "Claude Code or the shell hook was connected."
        case .accountConnectFailed: return "Connecting failed, with a short reason code. Never the error text."
        case .accountDisconnected: return "Claude Code or the shell hook was disconnected."
        case .accountAdded: return "An account was added."
        case .accountRemoved: return "An account was removed."
        case .accountSwitched: return "The active account was switched, and from where."
        case .limitsFirstSeen: return "Once ever per tool: Keel showed usage limits for Claude or Codex for the first time."
        case .sessionJumped: return "You jumped to an agent session: which agent and what kind of app hosts it."
        case .terminalOpened: return "Keel opened Terminal or iTerm2 for an account."
        case .workspaceScanStarted: return "A worktree scan started, by you or automatically."
        case .workspaceScanCompleted: return "A scan finished: counts in ranges and how long it took in ranges."
        case .cleanupConfirmShown: return "The confirm card before a clean-up was shown: kind and how many (a range)."
        case .cleanupCancelled: return "You cancelled the clean-up card."
        case .cleanupCompleted: return "A clean-up ran: kind, how many were moved and how many skipped (ranges)."
        case .memoryTabState: return "At most once an hour while you view Memory: leftovers and idle counts (ranges), whether Docker runs, memory pressure."
        case .stopConfirmShown: return "The confirm card before stopping processes was shown: what kind of stop and how many (a range)."
        case .stopCancelled: return "You cancelled the stop card."
        case .processesStopped: return "Processes were stopped: what kind of stop, how many (a range) and whether it was a force quit."
        case .dockerContainerStopped: return "A Docker container was stopped from Keel. No name."
        case .appQuitClicked: return "You asked an app to quit from the Memory tab. Never which app."
        case .libraryScanned: return "A Library scan finished: counts in ranges and which tools (Claude, Codex, Gemini, Cursor) have items."
        case .libraryExported: return "A lockfile was exported."
        case .libraryCompared: return "A lockfile was compared."
        case .globalSkillsCardShown: return "The Make all skills global card was shown."
        case .globalSkillsSynced: return "Global skills were linked: how many (a range)."
        case .limitThresholdCrossed: return "A usage window reached 70, 90 or 100 percent: tool, window and level. Never the exact number."
        case .limitResetDetected: return "A usage limit reset was noticed, and whether it came early."
        case .sessionLimitsCardShown: return "The card that asks before turning on Session limits was shown."
        case .sessionPaused: return "Session limits paused an agent: which tool and which limit."
        case .sessionResumed: return "You resumed a paused agent."
        case .askShown: return "An agent asked for permission and Keel showed it: which tool and what kind of thing (command, edit, web, MCP). Never the command or the file."
        case .askAnswered: return "A permission request ended: allowed, denied, answered in the terminal or timed out, where you answered (panel or notification) and how long it took, in ranges."
        case .memoryPauseStarted: return "Keel held agents because memory was tight: the pressure level."
        case .memoryPauseLifted: return "A memory pause ended: why (memory freed up, you resumed, or the time limit) and how long it held, in ranges."
        case .commandsFrozen: return "Keel froze the commands agents had started because memory was very tight: how many (a range). No names."
        case .commandsThawed: return "Frozen commands carried on: why (memory freed up, you resumed, the time limit, the setting went off or Keel quit) and how long they were frozen, in ranges."
        case .featureToggled: return "A setting was switched on or off: which one, and where."
        case .awakeEnded: return "Agent Awake stopped holding the Mac awake, and why."
        case .lidModeWarningShown: return "The lid-closed mode warning card was shown."
        case .lidRunStarted: return "A lid-closed run started."
        case .lidPasswordResult: return "The password prompt for lid-closed mode: approved, cancelled or failed."
        case .lidRunEnded: return "A lid-closed run ended, and why."
        case .lidCheck: return "Keel checked a lid-closed period: passed, failed or inconclusive, and how long the lid was closed (in ranges). No names."
        case .macSleptWhileWorking: return "The Mac slept while an agent was working."
        case .sleepRestoreClicked: return "You pressed a button to restore normal sleep."
        case .updateAvailableShown: return "The update check found a newer version (its number)."
        case .updateDownloadClicked: return "You pressed Download for an update (its number)."
        case .loginItemResult: return "What macOS said after you turned on Open at login."
        case .supportClicked: return "You pressed Star on GitHub."
        case .errorShown: return "Keel showed an error: the area and a short code. Never the message."
        case .analyticsOptedIn: return "Sent once when you turn stats on, and where you did it."
        }
    }
}

// MARK: - An event

public struct AnalyticsEvent: Equatable {
    public let name: AnalyticsEventName
    public let properties: [String: AnalyticsValue]

    fileprivate init(_ name: AnalyticsEventName, _ properties: [String: AnalyticsValue] = [:]) {
        self.name = name
        self.properties = properties
    }
}

// MARK: - The only ways to make one

public extension AnalyticsEvent {
    private static func bucket(_ count: Int) -> AnalyticsValue { .text(AnalyticsRules.bucket(count)) }

    // Lifecycle and retention

    static func appLaunched(source: AnalyticsLaunchSource, firstLaunch: Bool) -> AnalyticsEvent {
        AnalyticsEvent(.appLaunched, ["launch_source": .text(source.rawValue), "first_launch": .bool(firstLaunch)])
    }

    static func appActive(claudeConnected: Bool, codexFound: Bool, agentAwakeOn: Bool, lidModeEnabled: Bool,
                          sessionLimitsOn: Bool, openAtLogin: Bool, checkForUpdates: Bool, notifyFinished: Bool,
                          appearance: AppearanceMode, menuBarMode: MenuBarMode) -> AnalyticsEvent {
        AnalyticsEvent(.appActive, [
            "claude_connected": .bool(claudeConnected), "codex_found": .bool(codexFound),
            "agent_awake_on": .bool(agentAwakeOn), "lid_mode_enabled": .bool(lidModeEnabled),
            "session_limits_on": .bool(sessionLimitsOn), "open_at_login": .bool(openAtLogin),
            "check_for_updates": .bool(checkForUpdates), "notify_finished": .bool(notifyFinished),
            "appearance": .text(appearance.rawValue), "menu_bar_mode": .text(menuBarMode.rawValue)])
    }

    /// `seconds` is how long Keel ran; only the range is kept.
    static func appQuit(uptimeSeconds seconds: TimeInterval) -> AnalyticsEvent {
        AnalyticsEvent(.appQuit, ["uptime": .text(AnalyticsRules.uptimeBucket(seconds))])
    }

    static func panelOpened(source: AnalyticsPanelSource) -> AnalyticsEvent {
        AnalyticsEvent(.panelOpened, ["source": .text(source.rawValue)])
    }

    static func tabViewed(_ tab: AnalyticsTab) -> AnalyticsEvent {
        AnalyticsEvent(.tabViewed, ["tab": .text(tab.rawValue)])
    }

    static var settingsOpened: AnalyticsEvent { AnalyticsEvent(.settingsOpened) }

    static func notificationShown(_ kind: AnalyticsNotification) -> AnalyticsEvent {
        AnalyticsEvent(.notificationShown, ["kind": .text(kind.rawValue)])
    }

    static func notificationClicked(_ kind: AnalyticsNotification) -> AnalyticsEvent {
        AnalyticsEvent(.notificationClicked, ["kind": .text(kind.rawValue)])
    }

    // Onboarding and activation

    static var onboardingStarted: AnalyticsEvent { AnalyticsEvent(.onboardingStarted) }

    /// The highest setup screen number sent: 6 (the old tour had six steps), or more once the setup has more steps
    /// (`OnboardingModel.number`), so a step added later is counted under its own number.
    static var highestOnboardingStep: Int { max(6, OnboardingModel.Screen.allCases.count) }

    static func onboardingStepViewed(step: Int) -> AnalyticsEvent {
        AnalyticsEvent(.onboardingStepViewed, ["step": .int(min(max(step, 1), highestOnboardingStep))])
    }

    static func onboardingSkipped(atStep step: Int) -> AnalyticsEvent {
        AnalyticsEvent(.onboardingSkipped, ["at_step": .int(min(max(step, 1), highestOnboardingStep))])
    }

    static func onboardingCompleted(statsOptIn: Bool) -> AnalyticsEvent {
        AnalyticsEvent(.onboardingCompleted, ["stats_opt_in": .bool(statsOptIn)])
    }

    /// The goals ticked when the person pressed "Set up N things" (or "Skip setup", with none): their fixed ids,
    /// once each, in the fixed order.
    static func onboardingGoalsChosen(_ goals: [OnboardingGoal]) -> AnalyticsEvent {
        let chosen = OnboardingGoal.allCases.filter { goals.contains($0) }.map { $0.rawValue }
        return AnalyticsEvent(.onboardingGoalsChosen, ["goals": .list(chosen)])
    }

    /// One token per goal that was set up, "limits:ok" or "needs_you:failed". Never an error text.
    static func onboardingApplied(_ results: [OnboardingGoalResult]) -> AnalyticsEvent {
        let sorted = results.sorted { lhs, rhs in
            (OnboardingGoal.allCases.firstIndex(of: lhs.goal) ?? 0) < (OnboardingGoal.allCases.firstIndex(of: rhs.goal) ?? 0)
        }
        return AnalyticsEvent(.onboardingApplied, ["results": .list(sorted.map { $0.analyticsToken })])
    }

    static func notificationPermissionResult(_ result: AnalyticsPermission) -> AnalyticsEvent {
        AnalyticsEvent(.notificationPermissionResult, ["result": .text(result.rawValue)])
    }

    static func accountConnectShown(_ tool: AnalyticsTool) -> AnalyticsEvent {
        AnalyticsEvent(.accountConnectShown, ["tool": .text(tool.rawValue)])
    }

    static func accountConnected(_ tool: AnalyticsTool) -> AnalyticsEvent {
        AnalyticsEvent(.accountConnected, ["tool": .text(tool.rawValue)])
    }

    static func accountConnectFailed(_ tool: AnalyticsTool, code: AnalyticsFailure) -> AnalyticsEvent {
        AnalyticsEvent(.accountConnectFailed, ["tool": .text(tool.rawValue), "code": .text(code.rawValue)])
    }

    static func accountDisconnected(_ tool: AnalyticsTool) -> AnalyticsEvent {
        AnalyticsEvent(.accountDisconnected, ["tool": .text(tool.rawValue)])
    }

    static var accountAdded: AnalyticsEvent { AnalyticsEvent(.accountAdded) }
    static var accountRemoved: AnalyticsEvent { AnalyticsEvent(.accountRemoved) }

    static func accountSwitched(source: AnalyticsAccountSource) -> AnalyticsEvent {
        AnalyticsEvent(.accountSwitched, ["source": .text(source.rawValue)])
    }

    static func limitsFirstSeen(_ tool: AnalyticsAgent) -> AnalyticsEvent {
        AnalyticsEvent(.limitsFirstSeen, ["tool": .text(tool.rawValue)])
    }

    static func sessionJumped(agent: AnalyticsAgent, host: AnalyticsHost) -> AnalyticsEvent {
        AnalyticsEvent(.sessionJumped, ["agent": .text(agent.rawValue), "host": .text(host.rawValue)])
    }

    static func terminalOpened(app: AnalyticsTerminalApp) -> AnalyticsEvent {
        AnalyticsEvent(.terminalOpened, ["app": .text(app.rawValue)])
    }

    // Workspace funnel

    static func workspaceScanStarted(trigger: AnalyticsScanTrigger) -> AnalyticsEvent {
        AnalyticsEvent(.workspaceScanStarted, ["trigger": .text(trigger.rawValue)])
    }

    static func workspaceScanCompleted(worktrees: Int, stale: Int, protected: Int, repos: Int,
                                       durationSeconds: TimeInterval) -> AnalyticsEvent {
        AnalyticsEvent(.workspaceScanCompleted, [
            "worktrees": bucket(worktrees), "stale": bucket(stale), "protected": bucket(protected),
            "repos": bucket(repos), "duration": .text(AnalyticsRules.scanDurationBucket(durationSeconds))])
    }

    static func cleanupConfirmShown(kind: AnalyticsCleanupKind, count: Int) -> AnalyticsEvent {
        AnalyticsEvent(.cleanupConfirmShown, ["kind": .text(kind.rawValue), "count": bucket(count)])
    }

    static func cleanupCancelled(kind: AnalyticsCleanupKind) -> AnalyticsEvent {
        AnalyticsEvent(.cleanupCancelled, ["kind": .text(kind.rawValue)])
    }

    static func cleanupCompleted(kind: AnalyticsCleanupKind, count: Int, skipped: Int) -> AnalyticsEvent {
        AnalyticsEvent(.cleanupCompleted, ["kind": .text(kind.rawValue), "count": bucket(count),
                                           "skipped": bucket(skipped)])
    }

    // Memory funnel

    static func memoryTabState(leftovers: Int, idleProcesses: Int, dockerRunning: Bool,
                               pressure: AnalyticsPressure) -> AnalyticsEvent {
        AnalyticsEvent(.memoryTabState, ["leftovers": bucket(leftovers), "idle_processes": bucket(idleProcesses),
                                         "docker_running": .bool(dockerRunning), "pressure": .text(pressure.rawValue)])
    }

    static func stopConfirmShown(scope: AnalyticsStopScope, count: Int) -> AnalyticsEvent {
        AnalyticsEvent(.stopConfirmShown, ["scope": .text(scope.rawValue), "count": bucket(count)])
    }

    static func stopCancelled(scope: AnalyticsStopScope) -> AnalyticsEvent {
        AnalyticsEvent(.stopCancelled, ["scope": .text(scope.rawValue)])
    }

    static func processesStopped(scope: AnalyticsStopScope, count: Int, force: Bool) -> AnalyticsEvent {
        AnalyticsEvent(.processesStopped, ["scope": .text(scope.rawValue), "count": bucket(count),
                                           "force": .bool(force)])
    }

    static var dockerContainerStopped: AnalyticsEvent { AnalyticsEvent(.dockerContainerStopped) }
    static var appQuitClicked: AnalyticsEvent { AnalyticsEvent(.appQuitClicked) }

    // Library funnel

    static func libraryScanned(items: Int, skills: Int, mcpServers: Int, plugins: Int, findings: Int,
                               tools: [LibraryAgent]) -> AnalyticsEvent {
        let names = Array(Set(tools.map { $0.rawValue })).sorted()
        return AnalyticsEvent(.libraryScanned, [
            "items": bucket(items), "skills": bucket(skills), "mcp_servers": bucket(mcpServers),
            "plugins": bucket(plugins), "findings": bucket(findings), "tools": .list(names)])
    }

    static var libraryExported: AnalyticsEvent { AnalyticsEvent(.libraryExported) }
    static var libraryCompared: AnalyticsEvent { AnalyticsEvent(.libraryCompared) }
    static var globalSkillsCardShown: AnalyticsEvent { AnalyticsEvent(.globalSkillsCardShown) }

    static func globalSkillsSynced(linked: Int) -> AnalyticsEvent {
        AnalyticsEvent(.globalSkillsSynced, ["linked": bucket(linked)])
    }

    // Usage limits

    static func limitThresholdCrossed(tool: AnalyticsAgent, window: AnalyticsLimitWindow, level: Int) -> AnalyticsEvent {
        AnalyticsEvent(.limitThresholdCrossed, ["tool": .text(tool.rawValue), "window": .text(window.rawValue),
                                                "level": .int(level)])
    }

    static func limitResetDetected(tool: AnalyticsAgent, early: Bool) -> AnalyticsEvent {
        AnalyticsEvent(.limitResetDetected, ["tool": .text(tool.rawValue), "early": .bool(early)])
    }

    // Session limits funnel

    static var sessionLimitsCardShown: AnalyticsEvent { AnalyticsEvent(.sessionLimitsCardShown) }

    static func sessionPaused(tool: AnalyticsAgent, reason: AnalyticsPauseReason) -> AnalyticsEvent {
        AnalyticsEvent(.sessionPaused, ["tool": .text(tool.rawValue), "reason": .text(reason.rawValue)])
    }

    static func sessionResumed(tool: AnalyticsAgent) -> AnalyticsEvent {
        AnalyticsEvent(.sessionResumed, ["tool": .text(tool.rawValue)])
    }

    // Answering permission prompts

    static func askShown(tool: AnalyticsAgent, kind: AnalyticsAskKind) -> AnalyticsEvent {
        AnalyticsEvent(.askShown, ["tool": .text(tool.rawValue), "kind": .text(kind.rawValue)])
    }

    /// `seconds` is how long the request waited; only the range is kept.
    static func askAnswered(answer: AnalyticsAskAnswer, place: AnalyticsAnswerPlace,
                            seconds: TimeInterval) -> AnalyticsEvent {
        AnalyticsEvent(.askAnswered, ["answer": .text(answer.rawValue), "where": .text(place.rawValue),
                                      "seconds": .text(AnalyticsRules.askWaitBucket(seconds))])
    }

    // Memory pause

    static func memoryPauseStarted(level: AnalyticsPressure) -> AnalyticsEvent {
        AnalyticsEvent(.memoryPauseStarted, ["level": .text(level.rawValue)])
    }

    /// `durationSeconds` is how long the pause held; only the range is kept.
    static func memoryPauseLifted(reason: AnalyticsMemoryPauseEnd, durationSeconds: TimeInterval) -> AnalyticsEvent {
        AnalyticsEvent(.memoryPauseLifted, ["reason": .text(reason.rawValue),
                                            "duration": .text(AnalyticsRules.holdDurationBucket(durationSeconds))])
    }

    // Freezing running commands (part of the memory pause)

    /// `count` is how many commands were frozen at the start of a stretch; only the range is kept.
    static func commandsFrozen(count: Int) -> AnalyticsEvent {
        AnalyticsEvent(.commandsFrozen, ["count": bucket(count)])
    }

    /// `durationSeconds` is how long the commands were frozen; only the range is kept.
    static func commandsThawed(reason: AnalyticsFreezeEnd, durationSeconds: TimeInterval) -> AnalyticsEvent {
        AnalyticsEvent(.commandsThawed, ["reason": .text(reason.rawValue),
                                         "duration": .text(AnalyticsRules.freezeDurationBucket(durationSeconds))])
    }

    // Agent Awake and lid-closed mode

    static func featureToggled(_ feature: AnalyticsFeature, on: Bool, source: AnalyticsToggleSource) -> AnalyticsEvent {
        AnalyticsEvent(.featureToggled, ["feature": .text(feature.rawValue), "on": .bool(on),
                                         "source": .text(source.rawValue)])
    }

    static func awakeEnded(reason: AnalyticsAwakeEnd) -> AnalyticsEvent {
        AnalyticsEvent(.awakeEnded, ["reason": .text(reason.rawValue)])
    }

    static var lidModeWarningShown: AnalyticsEvent { AnalyticsEvent(.lidModeWarningShown) }
    static var lidRunStarted: AnalyticsEvent { AnalyticsEvent(.lidRunStarted) }

    static func lidPasswordResult(_ result: AnalyticsLidResult) -> AnalyticsEvent {
        AnalyticsEvent(.lidPasswordResult, ["result": .text(result.rawValue)])
    }

    static func lidRunEnded(reason: AnalyticsLidEnd) -> AnalyticsEvent {
        AnalyticsEvent(.lidRunEnded, ["reason": .text(reason.rawValue)])
    }

    /// `durationSeconds` is how long the lid was closed; only the range is kept.
    static func lidCheck(result: LidCheckVerdict, durationSeconds: TimeInterval) -> AnalyticsEvent {
        AnalyticsEvent(.lidCheck, ["result": .text(result.rawValue),
                                   "duration": .text(AnalyticsRules.holdDurationBucket(durationSeconds))])
    }

    static var macSleptWhileWorking: AnalyticsEvent { AnalyticsEvent(.macSleptWhileWorking) }
    static var sleepRestoreClicked: AnalyticsEvent { AnalyticsEvent(.sleepRestoreClicked) }

    // Updates, login item, support, errors

    /// `version` is the offered version from the public version file ("0.11.0"); anything that is not a
    /// plain version number (digits, dots, a short suffix) is replaced by "unknown".
    static func updateAvailableShown(version: String) -> AnalyticsEvent {
        AnalyticsEvent(.updateAvailableShown, ["version": .text(AnalyticsRules.cleanVersion(version))])
    }

    static func updateDownloadClicked(version: String) -> AnalyticsEvent {
        AnalyticsEvent(.updateDownloadClicked, ["version": .text(AnalyticsRules.cleanVersion(version))])
    }

    static func loginItemResult(_ status: AnalyticsLoginItemStatus) -> AnalyticsEvent {
        AnalyticsEvent(.loginItemResult, ["status": .text(status.rawValue)])
    }

    static func supportClicked(link: AnalyticsSupportLink) -> AnalyticsEvent {
        AnalyticsEvent(.supportClicked, ["link": .text(link.rawValue)])
    }

    static func errorShown(area: AnalyticsErrorArea, code: AnalyticsFailure) -> AnalyticsEvent {
        AnalyticsEvent(.errorShown, ["area": .text(area.rawValue), "code": .text(code.rawValue)])
    }

    static func analyticsOptedIn(source: AnalyticsOptInSource) -> AnalyticsEvent {
        AnalyticsEvent(.analyticsOptedIn, ["source": .text(source.rawValue)])
    }
}
