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
    /// True once the folders step was on screen: the eyebrows count it ("of 4") and Back on screen 2 goes to it.
    public var foldersShown: Bool
    /// The folders step: what the person picked for each folder (keyed by its path). A folder not in here follows
    /// `OnboardingFolders.defaultChoice`. Applied only when the setup moves on to the last screen.
    public var folderChoices: [String: ClaudeFolderChoice]
    /// Who each folder is signed in to, as the check comes back (keyed by path). Memory only.
    public var folderLogins: [String: OnboardingFolderLogin]
    /// The name typed or picked for the Default account (~/.claude); nil = not touched. Applied with the folder
    /// choices, so Skip still writes nothing.
    public var defaultName: String?
    /// The folder the person's shell sets CLAUDE_CONFIG_DIR to, once the shell files were read (nil: none, or not
    /// read yet). That folder starts as "Separate account".
    public var shellFolder: OnboardingShellFolder?

    public init(isReplay: Bool = false) {
        self.screen = .goals
        self.isReplay = isReplay
        self.choices = [:]
        self.applying = []
        self.results = []
        self.openAtLogin = nil
        self.foldersShown = false
        self.folderChoices = [:]
        self.folderLogins = [:]
        self.defaultName = nil
        self.shellFolder = nil
    }

    // MARK: - The folders step

    /// What Keel knows about a folder's login now (checking until the answer is in).
    public func login(for dir: String) -> OnboardingFolderLogin {
        folderLogins[dir] ?? .checking
    }

    /// The choice of one row: what the person picked, else the default for what Keel knows (see
    /// `OnboardingFolders.defaultChoice`). `defaultDir` is ~/.claude, whose login the others are compared with.
    /// `linked`: the folder is already "Same as" in Config (a replay).
    public func folderChoice(_ folder: OnboardingFolder, defaultDir: String, linked: Bool) -> ClaudeFolderChoice {
        if let picked = folderChoices[folder.dir] { return picked }
        let usedByShell = shellFolder.map { ProfileDiscovery.matchKey($0.dir) == ProfileDiscovery.matchKey(folder.dir) }
            ?? false
        return OnboardingFolders.defaultChoice(login: login(for: folder.dir), defaultLogin: login(for: defaultDir),
                                               linked: linked, isReplay: isReplay, usedByShell: usedByShell,
                                               looksLikeCopy: OnboardingFolders.looksLikeCopy(folder.dir))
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
