// OnboardingFlowState.swift
// Layer: KeelCore / Onboarding / models (pure).
// Where the person is in the setup (which screen), what they ticked, what is being set up and what came
// back. A plain value kept by the app (`AppModel.onboardingFlow`, not by the views), because the panel's
// views are thrown away whenever the panel closes: clicking "Allow" on the macOS notification question can
// close it, and the person must find the setup where they left it.
import Foundation

public struct OnboardingFlowState: Equatable {
    public var screen: OnboardingModel.Screen
    /// "Play introduction" from Settings: the screens again. Nothing is ticked at first, and "Open at login"
    /// shows what it is now, so replaying never turns anything on by itself.
    public var isReplay: Bool
    /// What the person ticked or unticked by hand. A goal not in here follows the default.
    public var choices: [OnboardingGoal: Bool]
    /// The goals being set up right now (their rows say "Setting up...").
    public var applying: Set<OnboardingGoal>
    /// What came back, one per goal that was set up, in the fixed goal order.
    public var results: [OnboardingGoalResult]
    /// The "Open at login" switch as the person left it; nil = not touched yet.
    public var openAtLogin: Bool?

    public init(isReplay: Bool = false) {
        self.screen = .goals
        self.isReplay = isReplay
        self.choices = [:]
        self.applying = []
        self.results = []
        self.openAtLogin = nil
    }

    // MARK: - Screen 1

    /// The goals that are ticked: the defaults (none on a replay), changed by what the person did, and only
    /// among the goals offered.
    public func selection(found: OnboardingFound, physicalMemoryBytes: UInt64) -> Set<OnboardingGoal> {
        var picked = isReplay ? Set<OnboardingGoal>()
                              : OnboardingGoals.defaultSelection(found: found, physicalMemoryBytes: physicalMemoryBytes)
        for (goal, on) in choices {
            if on { picked.insert(goal) } else { picked.remove(goal) }
        }
        return picked.intersection(OnboardingGoals.offered(found: found))
    }

    /// Tick or untick one goal.
    public mutating func toggle(_ goal: OnboardingGoal, found: OnboardingFound, physicalMemoryBytes: UInt64) {
        let now = selection(found: found, physicalMemoryBytes: physicalMemoryBytes).contains(goal)
        choices[goal] = !now
    }

    // MARK: - Screen 3

    /// The "Open at login" switch: on at first on a new install, what it is now on a replay.
    public func openAtLoginOn(current: Bool) -> Bool {
        openAtLogin ?? (isReplay ? current : true)
    }

    public func result(for goal: OnboardingGoal) -> OnboardingGoalResult? {
        results.first { $0.goal == goal }
    }

    /// Puts `new` results in place of the earlier ones of the same goals ("Try again"), keeping the goal order.
    public mutating func merge(_ new: [OnboardingGoalResult]) {
        var byGoal: [OnboardingGoal: OnboardingGoalResult] = [:]
        for result in results { byGoal[result.goal] = result }
        for result in new { byGoal[result.goal] = result }
        results = OnboardingGoal.allCases.compactMap { byGoal[$0] }
    }

    /// The goals shown on the last screen: the ones set up (or being set up), in the fixed order.
    public var shownGoals: [OnboardingGoal] {
        OnboardingGoal.allCases.filter { goal in applying.contains(goal) || results.contains { $0.goal == goal } }
    }
}
