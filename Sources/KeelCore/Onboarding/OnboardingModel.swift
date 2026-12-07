// OnboardingModel.swift
// Layer: KeelCore / Onboarding / rules (pure: words and small numbers, no drawing, no clock).
// The first-launch setup is four screens the person moves through at their own pace (nothing advances by
// itself), and a fifth, the folders step, only when Keel found Claude folders besides ~/.claude:
//
//   1 goals    "What do you want Keel to do?"  what Keel found, then five goals to tick
//  (2 folders  "Keel found more Claude folders" how to use each one: Separate account, Part of <account>, Ignore)
//   2 backup   "Back up your settings first"  one backup before Keel changes anything (Recommended; Skip goes on)
//   3 changes  "Here's what changes"           one consent screen listing every change (skipped when no goal edits a file)
//   4 done     "You're set."                   the real result of each goal, Open at login, usage stats, Open Keel
//
// This file holds the screen list and its order, the fixed words of the screens and the boat's timing (the boat
// settles once; the app's other motion is in Sources/Keel/DesignSystem/Motion.swift). The goals, the plan and the
// result words are in OnboardingGoals.swift; the backup step's words and list in OnboardingBackup.swift; the state of
// the flow is in OnboardingFlowState.swift. The views are in Sources/Keel/Onboarding/ (read that README).
import Foundation

public enum OnboardingModel {

    // MARK: - The screens

    /// The raw value is the screen's fixed analytics id minus one: the folders step and the backup step came later,
    /// so they are 3 and 4 (analytics steps 4 and 5) and the first three screens keep 1 to 3. The order on screen is
    /// `order(showsFolders:)`: goals, folders, backup, changes, done.
    public enum Screen: Int, CaseIterable, Equatable {
        case goals = 0
        case changes
        case done
        /// Shown only when Keel found Claude folders besides ~/.claude (OnboardingFolders.showsStep).
        case folders
        /// "Back up your settings first": always, after screen 1 and the folders step, before the consent screen.
        case backup
    }

    /// The screens every setup has: "of 4", also when the consent screen was skipped (so the last screen reads
    /// "4 of 4"). The folders step, when shown, makes it "of 5".
    public static let screenCount = 4

    /// The screens in the order the person meets them. The consent screen keeps its place in the count also when it
    /// is skipped.
    public static func order(showsFolders: Bool = false) -> [Screen] {
        showsFolders ? [.goals, .folders, .backup, .changes, .done] : [.goals, .backup, .changes, .done]
    }

    /// Where a screen is in the setup the person sees: goals 1, folders 2, then backup, changes and done.
    public static func position(_ screen: Screen, showsFolders: Bool = false) -> Int {
        if let index = order(showsFolders: showsFolders).firstIndex(of: screen) { return index + 1 }
        // The folders step counted without itself (never on screen): its place is still 2.
        return 2
    }

    /// "1 of 4", "2 of 4" on the backup step, or "3 of 5" there after the folders step.
    public static func eyebrow(_ screen: Screen, showsFolders: Bool = false) -> String {
        "\(position(screen, showsFolders: showsFolders)) of \(order(showsFolders: showsFolders).count)"
    }

    /// Where Back goes. The consent screen goes back to the choices (the folders step when it was shown, else screen
    /// 1), past the backup step: that step holds no choice and has no Back of its own (its ways on are Back up now and
    /// Skip), so landing on it would leave no way back to the goals. The folders step goes back to screen 1.
    public static func screen(before screen: Screen, foldersShown: Bool) -> Screen {
        switch screen {
        case .goals, .folders: return .goals
        case .backup, .changes: return foldersShown ? .folders : .goals
        case .done: return .done
        }
    }

    /// The analytics number of a screen (`onboarding_step_viewed`, `onboarding_skipped`): 1 to 3, 4 for the
    /// folders step and 5 for the backup step. Fixed per screen, so the numbers mean the same with or without the
    /// folders step.
    public static func number(_ screen: Screen) -> Int { screen.rawValue + 1 }

    // MARK: - Words

    public static let skipWord = "Skip for now"
    public static let backWord = "Back"
    public static let turnOnWord = "Turn on"
    public static let openKeelWord = "Open Keel"
    public static let tryAgainWord = "Try again"
    public static let detailsWord = "Details"

    public static let goalsTitle = "What do you want Keel to do?"
    public static let goalsSubtitle = "Pick what helps. You can change any of it later."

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
