// OnboardingGoals.swift
// Layer: KeelCore / Onboarding / rules (pure: no IO, no clock).
// The five goals of the first-launch setup, what Keel found, which goals are ticked at first, what each
// ticked goal changes (the bullets of the "Here's what changes" screen), and the words of each result
// ("Limits on for Work and Personal", or the cause). Doing the work is the app's (`AppModel.applyOnboardingGoals`);
// everything that can be decided without touching the Mac is decided here, so it is tested.
import Foundation

// MARK: - The goals

/// One thing a person can ask Keel to do. The raw value is the id used in usage stats (`onboarding_goals_chosen`).
public enum OnboardingGoal: String, CaseIterable, Equatable, Hashable {
    case limits
    case needsYou = "needs_you"
    case memory
    case disk
    case awake

    public var id: String { rawValue }

    /// The row's title.
    public var title: String {
        switch self {
        case .limits: return "Don\u{2019}t run out of usage"
        case .needsYou: return "Know when an agent needs me"
        case .memory: return "Keep my Mac fast"
        case .disk: return "Free up disk space"
        case .awake: return "Keep the Mac awake on long runs"
        }
    }

    /// The row's quiet line. `batteryFloor` is the Agent Awake setting (25 unless the person changed it).
    public func caption(batteryFloor: Int = OnboardingGoals.defaultBatteryFloor) -> String {
        switch self {
        case .limits:
            return "See your limits in the menu bar. Agents pause at \(SessionLimitSettings.nearLimitPercent)% so work isn\u{2019}t cut off."
        case .needsYou: return "A notification when an agent waits or asks a question, with a jump to it."
        case .memory: return "Pause agents when memory is very tight."
        case .disk: return "Find old copies of projects agents made. Nothing is removed without you."
        case .awake: return "Only while an agent works. Stops at \(batteryFloor)% battery."
        }
    }

    /// Needs Claude Code or Codex on this Mac to mean anything (the other three goals work without).
    public var needsAgents: Bool { self == .limits || self == .needsYou }

    /// A goal that puts the pause check into the agents' files (Claude Code settings, Codex hooks).
    public var isPause: Bool { self == .limits || self == .memory }
}

// MARK: - What Keel found, and the facts the plan needs

/// What is on this Mac, in plain values.
public struct OnboardingFound: Equatable {
    /// The names of the Claude Code folders found (Work, Personal ...), in the order Keel lists accounts.
    public var claudeAccounts: [String]
    public var codex: Bool
    /// Claude Code and Codex sessions running right now.
    public var agentsRunning: Int

    public init(claudeAccounts: [String] = [], codex: Bool = false, agentsRunning: Int = 0) {
        self.claudeAccounts = claudeAccounts
        self.codex = codex
        self.agentsRunning = agentsRunning
    }

    public var hasClaude: Bool { !claudeAccounts.isEmpty }
    public var hasAny: Bool { hasClaude || codex }
}

/// Everything the plan reads from the app.
public struct OnboardingFacts: Equatable {
    public var found: OnboardingFound
    /// The names of Claude Code folders that "Show limits and status" is not on for yet.
    public var unconnectedClaude: [String]
    /// "Pause agents near a limit" is already on.
    public var limitsOn: Bool
    /// "Pause agents when memory is tight" already has a level.
    public var memoryPauseOn: Bool
    public var awakeOn: Bool
    /// The Agent Awake battery floor (25 by default).
    public var batteryFloor: Int

    public init(found: OnboardingFound = OnboardingFound(), unconnectedClaude: [String] = [], limitsOn: Bool = false,
                memoryPauseOn: Bool = false, awakeOn: Bool = false,
                batteryFloor: Int = OnboardingGoals.defaultBatteryFloor) {
        self.found = found
        self.unconnectedClaude = unconnectedClaude
        self.limitsOn = limitsOn
        self.memoryPauseOn = memoryPauseOn
        self.awakeOn = awakeOn
        self.batteryFloor = batteryFloor
    }
}

// MARK: - The plan (the consent screen)

/// One bullet of "Here's what changes".
public struct OnboardingChange: Equatable {
    public let text: String
    /// True when doing it edits a file of Claude Code or Codex (so it needs the consent screen).
    public let editsFiles: Bool
    /// The goals that need it.
    public let goals: [OnboardingGoal]

    public init(text: String, editsFiles: Bool, goals: [OnboardingGoal]) {
        self.text = text
        self.editsFiles = editsFiles
        self.goals = goals
    }
}

/// A group of lines under "Details": a heading (empty for none) and the exact lines.
public struct OnboardingDetailGroup: Equatable {
    public let title: String
    public let lines: [String]

    public init(title: String, lines: [String]) {
        self.title = title
        self.lines = lines
    }
}

public struct OnboardingPlan: Equatable {
    /// The goals that count: ticked and offered, in the fixed order.
    public var goals: [OnboardingGoal]
    public var changes: [OnboardingChange]
    /// The Claude Code folders that get "Show limits and status".
    public var connects: [String]
    /// The pause check goes into the agents' files.
    public var installsGuard: Bool
    /// The Codex trust step to do on the last screen, when it applies.
    public var codexTrustNote: String?

    /// True when any change edits a file: then the "Here's what changes" screen is shown.
    public var editsFiles: Bool { changes.contains { $0.editsFiles } }
}

// MARK: - The rules

public enum OnboardingGoals {
    /// A Mac with this much memory or less gets "Keep my Mac fast" ticked at first (16 GB).
    public static let lowMemoryBytes: UInt64 = 16 * 1_073_741_824
    public static let defaultBatteryFloor = 25

    public static let notFoundLine = "Keel didn\u{2019}t find Claude Code or Codex yet. They\u{2019}ll show up when you start one."
    public static let codexTrustWords = "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel."
    public static let notificationsOffWords = "Notifications are off for Keel. Turn them on in System Settings > Notifications."

    // MARK: Found, offered, ticked

    /// "Found Claude Code (Work, Personal) and Codex \u{00B7} 2 agents running". Account names only when there are
    /// several (they tell the folders apart); "agents running" only when some are.
    public static func foundLine(_ found: OnboardingFound) -> String {
        guard found.hasAny else { return notFoundLine }
        var tools: [String] = []
        if found.hasClaude {
            let names = found.claudeAccounts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            tools.append(names.count > 1 ? "Claude Code (\(names.joined(separator: ", ")))" : "Claude Code")
        }
        if found.codex { tools.append("Codex") }
        var line = "Found " + tools.joined(separator: " and ")
        if found.agentsRunning > 0 {
            line += " \u{00B7} \(found.agentsRunning) agent\(found.agentsRunning == 1 ? "" : "s") running"
        }
        return line
    }

    /// The goals shown: all five, or only memory, disk and awake while neither agent was found.
    public static func offered(found: OnboardingFound) -> [OnboardingGoal] {
        OnboardingGoal.allCases.filter { found.hasAny || !$0.needsAgents }
    }

    /// Ticked at first on a new install: the two that need agents (when offered), and "Keep my Mac fast" on a Mac
    /// with 16 GB or less.
    public static func defaultSelection(found: OnboardingFound, physicalMemoryBytes: UInt64) -> Set<OnboardingGoal> {
        var picked: Set<OnboardingGoal> = [.limits, .needsYou]
        if physicalMemoryBytes <= lowMemoryBytes { picked.insert(.memory) }
        return picked.intersection(offered(found: found))
    }

    /// The primary button on screen 1: "Set up 3 things", or "Skip setup" with nothing ticked. (The app always passes
    /// `foldersNext: true` now: the backup step always comes next.) With nothing ticked and
    /// the folders step next (`foldersNext`) it is "Continue": that step still asks how to use the folders.
    public static func primaryTitle(count: Int, foldersNext: Bool = false) -> String {
        switch count {
        case ..<1: return foldersNext ? OnboardingFolders.continueWord : "Skip setup"
        case 1: return "Set up 1 thing"
        default: return "Set up \(count) things"
        }
    }

    // MARK: The plan

    /// "Work", "Work and Personal", "Work, Personal and Home".
    public static func listNames(_ names: [String]) -> String {
        let clean = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        switch clean.count {
        case 0: return ""
        case 1: return clean[0]
        default: return clean.dropLast().joined(separator: ", ") + " and " + clean[clean.count - 1]
        }
    }

    /// What the ticked goals change. Goals not offered are ignored; a goal that is already on changes nothing.
    public static func plan(goals: Set<OnboardingGoal>, facts: OnboardingFacts) -> OnboardingPlan {
        let offered = Set(self.offered(found: facts.found))
        let chosen = OnboardingGoal.allCases.filter { goals.contains($0) && offered.contains($0) }
        let newLimits = chosen.contains(.limits) && !facts.limitsOn
        let newMemory = chosen.contains(.memory) && !facts.memoryPauseOn
        // Limits, "needs you" (Claude Code tells Keel through its hooks) and the memory pause (the pause check lives in
        // the connected settings file) all need "Show limits and status" on every Claude Code folder. Limits want it
        // even when the pause is already on: the numbers come through the status line.
        let hooksWanted = chosen.contains(.limits) || chosen.contains(.needsYou) || newMemory
        let connects = hooksWanted ? facts.unconnectedClaude : []

        var changes: [OnboardingChange] = []
        if !connects.isEmpty {
            let several = facts.found.claudeAccounts.count > 1
            let who = several ? " for \(listNames(connects))" : ""
            changes.append(OnboardingChange(
                text: "Adds a status line and hooks to Claude Code\(who) (a backup is kept)",
                editsFiles: true,
                goals: chosen.filter { $0 == .limits || $0 == .needsYou || $0 == .memory }))
        }
        if newLimits {
            changes.append(OnboardingChange(text: "Pauses agents at \(SessionLimitSettings.nearLimitPercent)% of a limit",
                                            editsFiles: facts.found.hasAny, goals: [.limits]))
        }
        if newMemory {
            changes.append(OnboardingChange(text: "Pauses agents when memory is very tight, and alerts you only then",
                                            editsFiles: facts.found.hasAny, goals: [.memory]))
        }
        if chosen.contains(.needsYou) {
            changes.append(OnboardingChange(text: "Asks macOS to allow notifications", editsFiles: false, goals: [.needsYou]))
        }
        if chosen.contains(.disk) {
            changes.append(OnboardingChange(text: "Looks for old copies of projects agents made, in the background",
                                            editsFiles: false, goals: [.disk]))
        }
        if chosen.contains(.awake) && !facts.awakeOn {
            changes.append(OnboardingChange(
                text: "Keeps the Mac awake only while an agent works, and stops at \(facts.batteryFloor)% battery",
                editsFiles: false, goals: [.awake]))
        }
        return OnboardingPlan(goals: chosen, changes: changes, connects: connects,
                              installsGuard: (newLimits || newMemory) && facts.found.hasAny,
                              codexTrustNote: codexTrustNote(codexFound: facts.found.codex, goals: Set(chosen)))
    }

    /// "One more step for Codex ..." when Codex was found and a pause goal (limits or memory) is chosen: Codex runs
    /// a hook only after the person trusts it with /hooks.
    public static func codexTrustNote(codexFound: Bool, goals: Set<OnboardingGoal>) -> String? {
        codexFound && goals.contains(where: { $0.isPause }) ? codexTrustWords : nil
    }

    // MARK: Results (screen 3)

    /// What is known when a goal's result is worded.
    public struct ResultContext: Equatable {
        /// The Claude Code folders that were set up (all found ones).
        public var claudeAccounts: [String]
        public var codex: Bool
        /// Nothing had to change: it was already on.
        public var alreadyOn: Bool
        public var batteryFloor: Int
        /// The Cleanup scan had a folder to look in.
        public var scanHadFolders: Bool

        public init(claudeAccounts: [String] = [], codex: Bool = false, alreadyOn: Bool = false,
                    batteryFloor: Int = OnboardingGoals.defaultBatteryFloor, scanHadFolders: Bool = true) {
            self.claudeAccounts = claudeAccounts
            self.codex = codex
            self.alreadyOn = alreadyOn
            self.batteryFloor = batteryFloor
            self.scanHadFolders = scanHadFolders
        }
    }

    /// The check and its words for a goal that worked.
    public static func success(_ goal: OnboardingGoal, _ context: ResultContext) -> OnboardingGoalResult {
        OnboardingGoalResult(goal: goal, ok: true, text: successText(goal, context), canRetry: false)
    }

    /// The cause and "Try again" for a goal that did not work. `subject` names what failed ("Work", "Codex"), if known.
    public static func failure(_ goal: OnboardingGoal, subject: String? = nil, cause: String,
                               canRetry: Bool = true) -> OnboardingGoalResult {
        OnboardingGoalResult(goal: goal, ok: false, text: failureText(subject: subject, cause: cause), canRetry: canRetry)
    }

    /// The person said no to macOS: no retry (macOS does not ask twice), and where to turn it on.
    public static func notificationsOff() -> OnboardingGoalResult {
        OnboardingGoalResult(goal: .needsYou, ok: false, text: notificationsOffWords, canRetry: false)
    }

    public static func successText(_ goal: OnboardingGoal, _ context: ResultContext) -> String {
        let dot = " \u{00B7} "
        switch goal {
        case .limits:
            if context.claudeAccounts.isEmpty {
                return "Pausing Codex at \(SessionLimitSettings.nearLimitPercent)% of a limit"
            }
            let who = context.claudeAccounts.count == 1 ? "Claude Code" : listNames(context.claudeAccounts)
            let head = context.alreadyOn ? "Limits were already on for \(who)" : "Limits on for \(who)"
            return head + dot + "numbers appear after Claude\u{2019}s next reply"
        case .needsYou:
            return "Notifications on" + dot + "Keel tells you when an agent waits or asks"
        case .memory:
            return context.alreadyOn ? "Agents already pause when memory is tight" : "Agents pause when memory is very tight"
        case .disk:
            return context.scanHadFolders
                ? "Looking for old copies in the background" + dot + "see the Cleanup tab"
                : "No project folders found yet" + dot + "add one on the Cleanup tab"
        case .awake:
            return (context.alreadyOn ? "Agent Awake was already on" : "Agent Awake is on")
                + dot + "stops at \(context.batteryFloor)% battery"
        }
    }

    public static func failureText(subject: String?, cause: String) -> String {
        let reason = cause.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = subject?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let base = name.isEmpty ? "Couldn\u{2019}t finish" : "Couldn\u{2019}t change \(name)"
        return reason.isEmpty ? base + "." : base + ": " + reason
    }
}

// MARK: - A result

public struct OnboardingGoalResult: Equatable, Identifiable {
    public let goal: OnboardingGoal
    public let ok: Bool
    /// The words of the row: what is on now, or the cause.
    public let text: String
    /// "Try again" is offered.
    public let canRetry: Bool

    public var id: String { goal.id }

    public init(goal: OnboardingGoal, ok: Bool, text: String, canRetry: Bool) {
        self.goal = goal
        self.ok = ok
        self.text = text
        self.canRetry = canRetry
    }

    /// For usage stats: "limits:ok", "needs_you:failed". The goal's id and one word.
    public var analyticsToken: String { "\(goal.rawValue):\(ok ? "ok" : "failed")" }
}
