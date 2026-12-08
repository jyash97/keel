// OnboardingTabTitles.swift
// Layer: KeelCore / Onboarding / rules (pure: words and a small list, no files, no clock).
// The setup's tab titles step, "Name terminal tabs by account?": the setting Settings > Advanced calls "Show the
// account in terminal tab titles" (`Config.accountInTabTitles`, TabTitleRules). It comes after the terminals step and
// before the backup step, only when the person has (or is about to have, after the folders step's choices) two or more
// accounts and the setting is off (`SetupSteps.applies`). The owner's words: "on onboarding please say we update tab
// name on terminal and that is optional".
//
// The step says plainly that it is optional and off until the person turns it on. "Turn on" sets the setting (the same
// as Settings' switch: Keel writes only its own files, never a shell file of the person's) and goes on; "Not now" (Esc)
// goes on without it and counts the step as seen. Either way it can be changed later in Settings > Advanced.
// The view is TabTitlesScreen in the app.
import Foundation

public enum OnboardingTabTitles {

    // MARK: - Words

    public static let title = "Name terminal tabs by account?"
    /// Beside the title, so nobody reads the step as required.
    public static let optionalTag = "Optional"
    public static let subtitle = "Keel can name each terminal tab after the account Claude Code runs as and what it is "
        + "working on, so Personal and Work tabs are easy to tell apart."
    /// The lines under the drawn tabs.
    public static let lines: [String] = [
        "The name is the account, then the branch, worktree or the session\u{2019}s /rename title.",
        "While it is on, Claude Code\u{2019}s own tab title is turned off, so the two don\u{2019}t take turns.",
        "Keel writes only its own files. Your shell files stay as they are.",
    ]
    /// The quiet line above the buttons.
    public static let laterLine = "Off unless you turn it on. You can change it any time in Settings \u{203A} Advanced. "
        + "In Cursor and VS Code, set the terminal tab title to ${sequence} to see it."
    public static let turnOnWord = OnboardingModel.turnOnWord
    /// The secondary button (and Esc): on without it, the step counts as seen.
    public static let notNowWord = "Not now"

    // MARK: - The drawn tabs

    /// The headlines the drawn tabs use, one per tab.
    public static let sampleHeadlines = ["fix-login", "api"]

    /// The titles the step draws: the person's first two account names with a sample headline each,
    /// "Personal · fix-login" and "Work · api". Names are cleaned as a real title would be (`TabTitleRules.label`);
    /// an empty one is left out. With fewer than two names, "Personal" and "Work" fill in.
    public static func previewTitles(accountNames: [String]) -> [String] {
        var names = accountNames.map { TabTitleRules.label($0) }.filter { !$0.isEmpty }
        for fallback in ["Personal", "Work"] where names.count < 2 && !names.contains(fallback) {
            names.append(fallback)
        }
        return zip(names.prefix(2), sampleHeadlines).map { $0 + TabTitleRules.separator + $1 }
    }
}
