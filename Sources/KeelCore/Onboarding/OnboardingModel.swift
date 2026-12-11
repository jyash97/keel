// OnboardingModel.swift
// Layer: KeelCore / Onboarding / rules (pure: words and small numbers, no drawing, no clock).
// The first-launch setup is four screens the person moves through at their own pace (nothing advances by
// itself), and a fifth, the folders step, only when there is a Claude folder or an account besides ~/.claude:
//
//   1 goals    "What do you want Keel to do?"  what Keel found, then five goals to tick
//  (2 folders  "Keel found more Claude folders" how to use each one: Separate account, Part of <account>, Ignore;
//              ("Your Claude folders" when every   for an account: stays separate, counted as part of another, or taken
//               other folder is an account)        off Keel's list)
//  (  terminals "Should new terminals use the     only with two or more accounts, zsh/bash/fish and the shell hook off:
//              account you pick?"                  the exact lines and file, Turn on (the Settings path) / Not now)
//   2 backup   "Back up your settings first"  one backup before Keel changes anything (Recommended; Skip goes on)
//  (  statusline "Turn on Keel's status line"   not in the first setup; an account's status line off or lost: one row
//                                              each, the drawn status line, Turn on (the connect path) / Not now)
//   3 changes  "Here's what changes"           one consent screen listing every change (skipped when no goal edits a file)
//   4 done     "You're set."                   the real result of each goal, Open at login, usage stats, Open Keel
//
// Each step has a fixed id ("goals", "folders", "backup", "changes", "done", "terminals",
// "statusline", "tabtitles") and Keel remembers which ones the person
// has been through (`Config.setupStepsSeen`, SetupSteps.swift), so an update that adds a step shows only that step.
//
// This file holds the screen list and its order, the fixed words of the screens and the boat's timing (the boat
// settles once; the app's other motion is in Sources/Keel/DesignSystem/Motion.swift). The goals, the plan and the
// result words are in OnboardingGoals.swift; the backup step's words and list in OnboardingBackup.swift; the state of
// the flow is in OnboardingFlowState.swift. The views are in Sources/Keel/Onboarding/ (read that README).
import Foundation

public enum OnboardingModel {

    // MARK: - The screens

    /// One step of the setup. The raw value is the step's fixed analytics number minus one (`number`): the folders step
    /// and the backup step came later, so they are 3 and 4 (analytics steps 4 and 5) and the first three keep 0 to 2.
    /// A new step is added at the END of this list, so its number is the next one and no other number moves.
    ///
    /// Adding a step (the whole recipe, also in README.md): this case and its `id` below, its place in `setupOrder`, its
    /// rule in `SetupSteps.applies`, and its view (a screen in Sources/Keel/Onboarding/OnboardingScenes.swift, its line in
    /// OnboardingView's switch and its Esc in `escape`). Remembering it (`Config.setupStepsSeen`), showing it once to
    /// people who update ("New in Keel · 1 of 1"), Later, Run setup again and the analytics number all follow.
    public enum Screen: Int, CaseIterable, Equatable {
        case goals = 0
        case changes
        case done
        /// Shown only while there is a Claude folder or an account besides ~/.claude to choose for
        /// (`OnboardingFolders.showsStep`).
        case folders
        /// "Back up your settings first": always, after screen 1 and the folders step, before the consent screen.
        case backup
        /// "Should new terminals use the account you pick?": after the folders step, before the backup step, only with
        /// two or more accounts, zsh, bash or fish, and the shell hook not on yet (OnboardingTerminals.swift).
        case terminals
        /// "Turn on Keel's status line": after the backup step, before the consent screen, only in a run after an update
        /// or Run setup again, when an account's status line is off or lost (OnboardingStatusLine.swift).
        case statusline
        /// "Name terminal tabs by account?": after the terminals step, before the backup step, only with two or more
        /// accounts and "Show the account in terminal tab titles" off (OnboardingTabTitles.swift). Optional.
        case tabtitles

        /// The step's id in config.json (`Config.setupStepsSeen`). Fixed forever: a saved id must keep meaning this
        /// step, so an id is never renamed or reused.
        public var id: String {
            switch self {
            case .goals: return "goals"
            case .changes: return "changes"
            case .done: return "done"
            case .folders: return "folders"
            case .backup: return "backup"
            case .terminals: return "terminals"
            case .statusline: return "statusline"
            case .tabtitles: return "tabtitles"
            }
        }

        /// The step with this id; nil for an id this version does not know (it is kept in the file as it is).
        public init?(id: String) {
            guard let step = Screen.allCases.first(where: { $0.id == id }) else { return nil }
            self = step
        }
    }

    /// Every step in the order the person meets them. A step that does not apply (`SetupSteps.applies`) is left out of
    /// a run; the consent screen keeps its place in the count also when it is skipped.
    public static let setupOrder: [Screen] = [.goals, .folders, .terminals, .tabtitles, .backup, .statusline, .changes,
                                              .done]

    /// The screens every setup has: "of 4", also when the consent screen was skipped (so the last screen reads
    /// "4 of 4"). The folders step, when shown, makes it "of 5"; the terminals step, the tab titles step and the status
    /// line step one more each.
    public static var screenCount: Int { order().count }

    /// The steps of the full setup in order (the first run and Run setup again), with the folders step, the
    /// terminals step, the tab titles step and the status line step only when they are shown.
    public static func order(showsFolders: Bool = false, showsTerminals: Bool = false,
                             showsStatusLine: Bool = false, showsTabTitles: Bool = false) -> [Screen] {
        setupOrder.filter { step in
            switch step {
            case .folders: return showsFolders
            case .terminals: return showsTerminals
            case .statusline: return showsStatusLine
            case .tabtitles: return showsTabTitles
            case .goals, .backup, .changes, .done: return true
            }
        }
    }

    /// Where a screen is in the setup the person sees: goals 1, folders 2, then backup, changes and done.
    public static func position(_ screen: Screen, showsFolders: Bool = false) -> Int {
        position(screen, in: order(showsFolders: showsFolders))
    }

    /// Where a step is in a run's steps, from 1. A step not in them (the folders step counted without itself) takes the
    /// place it would have: the number of the run's steps before it in `setupOrder`, plus one.
    public static func position(_ screen: Screen, in steps: [Screen]) -> Int {
        if let index = steps.firstIndex(of: screen) { return index + 1 }
        let before = setupOrder.prefix(while: { $0 != screen })
        return steps.filter { before.contains($0) }.count + 1
    }

    /// "1 of 4", "2 of 4" on the backup step, or "3 of 5" there after the folders step.
    public static func eyebrow(_ screen: Screen, showsFolders: Bool = false) -> String {
        eyebrow(screen, steps: order(showsFolders: showsFolders))
    }

    /// "2 of 5" for a step of a run with these steps.
    public static func eyebrow(_ screen: Screen, steps: [Screen]) -> String {
        "\(position(screen, in: steps)) of \(steps.count)"
    }

    /// Where Back goes. The consent screen goes back to the choices (the folders step when it was shown, else screen
    /// 1), past the backup step: that step holds no choice and has no Back of its own (its ways on are Back up now and
    /// Skip), so landing on it would leave no way back to the goals. The folders step goes back to screen 1.
    public static func screen(before screen: Screen, foldersShown: Bool) -> Screen {
        previous(before: screen, in: order(showsFolders: foldersShown)) ?? screen
    }

    /// The step Back goes to in a run with these steps, or nil when there is none (the first step of the run, or the
    /// last screen, which has no Back). The backup, terminals and status line steps are passed over (see
    /// `screen(before:foldersShown:)`): none holds a choice for the screens after it, and each has its own way on
    /// (Back up now / Skip, Turn on / Not now) instead of a Back.
    public static func previous(before screen: Screen, in steps: [Screen]) -> Screen? {
        guard screen != .done, let index = steps.firstIndex(of: screen) else { return nil }
        return steps[..<index].last(where: { !passedOverByBack.contains($0) })
    }

    /// The steps Back never lands on (see `previous(before:in:)`).
    public static let passedOverByBack: Set<Screen> = [.backup, .terminals, .statusline, .tabtitles]

    /// The step after `screen` in a run with these steps (passing over the ones in `skipping`), or nil when the run
    /// ends after it.
    public static func next(after screen: Screen, in steps: [Screen], skipping: Set<Screen> = []) -> Screen? {
        guard let index = steps.firstIndex(of: screen) else { return nil }
        return steps[(index + 1)...].first(where: { !skipping.contains($0) })
    }

    /// The analytics number of a screen (`onboarding_step_viewed`, `onboarding_skipped`): 1 to 3, 4 for the
    /// folders step, 5 for the backup step, 6 for the terminals step, 7 for the status line step and 8 for the tab titles step. Fixed per screen, so the numbers mean the same with or without the
    /// folders step, in the first setup and in a run after an update.
    public static func number(_ screen: Screen) -> Int { screen.rawValue + 1 }

    /// What Esc does on a step. Kept here, next to the steps, so a new step cannot be added without deciding it.
    public enum Escape: Equatable {
        /// "Skip for now" (in a run after an update: Later).
        case leave
        /// Back, as the step's Back button (or Later when the step is the first of its run).
        case back
        /// The step's own Skip (on without it, marked as seen).
        case skipStep
        /// Nothing here: the screen's own Esc (the last screen's hidden twin of Open Keel) takes it.
        case screen
    }

    public static func escape(_ screen: Screen) -> Escape {
        switch screen {
        case .goals: return .leave
        case .folders, .changes: return .back
        case .backup, .terminals, .statusline, .tabtitles: return .skipStep
        case .done: return .screen
        }
    }

    // MARK: - Words

    public static let skipWord = "Skip for now"
    public static let backWord = "Back"
    public static let turnOnWord = "Turn on"
    public static let openKeelWord = "Open Keel"
    public static let tryAgainWord = "Try again"
    public static let detailsWord = "Details"

    public static let goalsTitle = "What do you want Keel to do?"
    public static let goalsSubtitle = "Pick what helps. You can change any of it later."
    /// A quiet note under the goals, so the macOS folder question that can come up while Keel starts is expected.
    /// macOS asks before Keel reads inside Desktop, Documents, Downloads or iCloud Drive: the branch name of a chat that
    /// runs there (GitBranchReader), and the repos and skills of a Cleanup scan folder there.
    public static let folderPromptTitle = "macOS may ask about your folders"
    public static let folderPromptLine = "If a chat runs in Desktop, Documents, Downloads or iCloud Drive, macOS asks before Keel looks there. Keel only reads branch names, repos and skills. Don\u{2019}t Allow is fine: limits and sessions keep working."

    public static let changesTitle = "Here\u{2019}s what changes"
    public static let changesSubtitle = "Keel does only what is listed here. You can undo each change in Settings."
    /// The line above the exact files, in the Details fold.
    public static let changesDetailsNote = "The exact files Keel edits. Each gets a backup first."

    public static let doneTitle = "You\u{2019}re set."
    public static let doneSubtitleSomething = "Here is what happened."
    public static let doneSubtitleNothing = "Nothing was changed. You can turn any of it on later in Settings."
    /// No goal was set up, but the folders step or the Default name changed Keel's account list.
    public static let doneSubtitleAccountsOnly = "Keel\u{2019}s account list is updated. Nothing else was changed."

    /// The last screen's subtitle: what happened, never "Nothing was changed" after an account was added, linked or
    /// renamed on the way.
    public static func doneSubtitle(goalsShown: Bool, accountsChanged: Bool) -> String {
        if goalsShown { return doneSubtitleSomething }
        return accountsChanged ? doneSubtitleAccountsOnly : doneSubtitleNothing
    }

    /// While a goal is still being set up (the macOS notification question can take a moment).
    public static let workingWord = "Setting up\u{2026}"

    /// Small, on the last screen.
    public static let freeLine = "Keel is free and needs no sign-up."

    public static let openAtLoginTitle = "Open at login"
    public static let openAtLoginCaption = "Keel starts when you log in, so limits are always in view."

    /// One line of tab hints under the switches.
    public static let tabHints = "Now: limits and sessions \u{00B7} Memory: what uses RAM \u{00B7} Cleanup: old worktrees \u{00B7} Skills: what agents can use"

    /// The usage stats switch (when this build has one) is on the last screen only.
    public static func showsStatsSwitch(screen: Screen, hasAnalytics: Bool) -> Bool {
        hasAnalytics && screen == .done
    }

    /// The second screen is skipped when no chosen goal edits a file.
    public static func skipsChangesScreen(editsFiles: Bool) -> Bool { !editsFiles }

    // MARK: - The boat settles once

    /// The boat on screens 1 and 3 rocks for this long and comes to rest. There is no loop: after this many
    /// seconds the picture is still, and with Reduce motion it is still from the start.
    public static let boatSettleSeconds: TimeInterval = 3

    /// How far the boat is from rest `t` seconds after the screen appeared: down in points, tilted in degrees.
    /// A damped rock: it starts 2.6 pt low and settles; the swing shrinks to exactly zero at
    /// `boatSettleSeconds` and stays zero after it.
    public static func boatSettle(at t: TimeInterval) -> (dy: Double, degrees: Double) {
        guard t < boatSettleSeconds else { return (0, 0) }
        let time = max(t, 0)
        let left = 1 - time / boatSettleSeconds
        let envelope = left * left
        let phase = 2 * Double.pi * time / 1.4
        return (2.6 * envelope * cos(phase), 1.2 * envelope * sin(phase))
    }
}
