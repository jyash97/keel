// OnboardingFlowState.swift
// Layer: KeelCore / Onboarding / models (pure).
// Where the person is in the setup (which screen, and which kind of run: the first setup, Run setup again, or the steps
// that are new after an update), what they ticked, what is being set up and what came back. A plain value kept by the
// app (`AppModel.onboardingFlow`, not by the views), because the panel's views are thrown away whenever the panel
// closes: clicking "Allow" on the macOS notification question can close it, and the person must find the setup where
// they left it.
import Foundation

/// Which kind of setup is running. Memory only: none of it is saved, so quitting Keel during a replay or a run after an
/// update opens the normal panel next time (a run after an update comes back, because its steps are still not seen).
public enum SetupRun: Equatable {
    /// The first setup (`Config.onboardingDone` false): every step that applies; the panel opens by itself once.
    case first
    /// "Run setup again" (Settings > Advanced, the menu bar icon's menu): every step that applies, nothing ticked at
    /// first, and "Open at login" shows what it is now, so replaying never turns anything on by itself.
    case replay
    /// After an update: only the steps not seen yet that apply (`SetupSteps.stepsToShow`), shown when the person opens
    /// the panel, with "New in Keel · 1 of 2" and Later.
    case newSteps
}

public struct OnboardingFlowState: Equatable {
    public var screen: OnboardingModel.Screen
    /// The first setup, a replay or the steps that are new after an update.
    public var run: SetupRun
    /// The steps of this run in order. The first setup and a replay start with every step and leave out the ones that do
    /// not apply (`SetupSteps.applies`) while the person is on the first screen; leaving it settles the list
    /// (`stepsSettled`), so the count does not jump later. A run after an update gets its steps when it starts.
    public var steps: [OnboardingModel.Screen]
    /// True once `steps` is the run's final list (see `steps`).
    public var stepsSettled: Bool
    /// What the person ticked or unticked by hand. A goal not in here follows the default.
    public var choices: [OnboardingGoal: Bool]
    /// The goals being set up right now (their rows say "Setting up...").
    public var applying: Set<OnboardingGoal>
    /// What came back, one per goal that was set up, in the fixed goal order.
    public var results: [OnboardingGoalResult]
    /// The "Open at login" switch as the person left it; nil = not touched yet.
    public var openAtLogin: Bool?
    /// The folders step: what the person picked for each folder or account (keyed by its path). A row not in here
    /// follows `OnboardingFolders.defaultChoice` (a found folder) or `OnboardingFolders.accountRows` (an account). A
    /// found folder's choice is applied when the setup moves on to the last screen (on Continue in a run after an
    /// update); an account's change is applied on Continue, behind its confirm card.
    public var folderChoices: [String: ClaudeFolderChoice]
    /// Who each folder is signed in to, as the check comes back (keyed by path). Memory only.
    public var folderLogins: [String: OnboardingFolderLogin]
    /// The name typed or picked for the Default account (~/.claude); nil = not touched. Applied with the folder
    /// choices, so Skip still writes nothing.
    public var defaultName: String?
    /// The folder the person's shell sets CLAUDE_CONFIG_DIR to, once the shell files were read (nil: none, or not
    /// read yet). That folder starts as "Separate account".
    public var shellFolder: OnboardingShellFolder?
    /// The found folders (as `ProfileDiscovery.matchKey`) that had a row with a choice on the folders step when the
    /// person pressed Continue. Only these get their choice applied and "Show limits and status": a folder Keel found
    /// after that was never seen, so nothing is written for it (it waits under Settings > Accounts > Found on this Mac).
    public var foldersSeen: Set<String>
    /// The folders step or the Default name changed Keel's account list (an account added, renamed, counted as part of
    /// another or taken off the list, a folder linked), so the last screen does not say "Nothing was changed".
    public var accountsChanged: Bool
    /// The backup step: not pressed yet, running, done (the backup that holds the settings) or failed (why). Memory
    /// only; nothing waits for it (Skip goes on, and Keel backs up by itself before its first change to a file).
    public var backup: OnboardingBackupState
    /// The terminals step: not pressed yet, working (the check, the backup and the edit run off the main thread), or
    /// failed (why; the step stays). Memory only. Success moves on to the next step, so it has no state of its own.
    public var terminals: OnboardingTerminalsState
    /// The status line step: not pressed yet, working (the folders are being connected), or failed (one line per
    /// account; the step stays). Memory only.
    public var statusLine: OnboardingStatusLineState

    /// The first setup, or a replay.
    public init(isReplay: Bool = false) {
        self.init(run: isReplay ? .replay : .first)
    }

    /// - steps: the steps of a run after an update (`SetupSteps.stepsToShow`); the first setup and a replay start with
    ///   every step (`OnboardingModel.setupOrder`) and settle them on the way.
    public init(run: SetupRun, steps: [OnboardingModel.Screen]? = nil) {
        let list = steps ?? OnboardingModel.setupOrder
        self.screen = list.first ?? .goals
        self.run = run
        self.steps = list
        self.stepsSettled = steps != nil
        self.choices = [:]
        self.applying = []
        self.results = []
        self.openAtLogin = nil
        self.folderChoices = [:]
        self.folderLogins = [:]
        self.defaultName = nil
        self.shellFolder = nil
        self.foldersSeen = []
        self.accountsChanged = false
        self.backup = .notStarted
        self.terminals = .notStarted
        self.statusLine = .notStarted
    }

    /// "Run setup again": nothing is ticked at first and nothing is added by itself.
    public var isReplay: Bool { run == .replay }

    /// A run after an update ("New in Keel").
    public var isNewSteps: Bool { run == .newSteps }

    // MARK: - The folders step

    /// What Keel knows about a folder's login now (checking until the answer is in).
    public func login(for dir: String) -> OnboardingFolderLogin {
        folderLogins[dir] ?? .checking
    }

    /// True when the folder's row was on the folders step when the person pressed Continue (`foldersSeen`).
    public func sawFolder(_ dir: String) -> Bool {
        foldersSeen.contains(ProfileDiscovery.matchKey(dir))
    }

    /// The choice of one row: what the person picked, else the default for what Keel knows (see
    /// `OnboardingFolders.defaultChoice`). `defaultDir` is ~/.claude, whose login the others are compared with.
    /// `linked`: the folder is already "Part of" an account in Config (a replay).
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
    /// among the goals offered. None at all in a run without screen 1 (a run after an update that has only new steps):
    /// a goal is never set up that the person did not see.
    public func selection(found: OnboardingFound, physicalMemoryBytes: UInt64) -> Set<OnboardingGoal> {
        guard steps.contains(.goals) else { return [] }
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

    /// The "Open at login" switch: on at first in the first setup, what it is now on a replay and in a run after an
    /// update (neither turns anything on by itself).
    public func openAtLoginOn(current: Bool) -> Bool {
        openAtLogin ?? (run == .first ? true : current)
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
