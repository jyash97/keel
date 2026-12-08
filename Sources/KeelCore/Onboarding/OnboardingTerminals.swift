// OnboardingTerminals.swift
// Layer: KeelCore / Onboarding / rules (pure: words and small lists, no files, no clock).
// The setup's terminals step, "Should new terminals use the account you pick?": the setting Settings > Accounts calls
// "New terminals use the selected account" (the shell hook, ShellHookRules). It comes after the folders step and before
// the backup step, only when the person has (or is about to have, after the folders step's choices) two or more
// accounts, the shell is zsh, bash or fish, and the hook is not on yet (`SetupSteps.applies`). The owner's words:
// "The terminal setup should be part of onboarding."
//
// The step shows the exact lines Keel adds and the file they go in, so the press on "Turn on" is the consent: it runs
// the same connect path as Settings (a snapshot backup first, the block's own `.keel-backup`, the same errors), and
// nothing touches a shell file before that press. "Not now" (Esc) goes on without it and counts the step as seen.
// The step's state (`OnboardingTerminalsState`) lives in OnboardingFlowState; the view is TerminalsScreen in the app.
import Foundation

/// Where the setup's terminals step is. Memory only (OnboardingFlowState), like the rest of the setup.
public enum OnboardingTerminalsState: Equatable {
    /// Nothing pressed yet, or a card the step opened was closed (Cancel changes nothing).
    case notStarted
    /// "Turn on" was pressed: the environment check, the backup and the edit run off the main thread.
    case working
    /// Why it could not be turned on, in plain words (the same sentence Settings would show). The step stays.
    case failed(reason: String)
}

public enum OnboardingTerminals {

    // MARK: - Words

    public static let title = "Should new terminals use the account you pick?"
    public static let subtitle = "When this is on, every new terminal window starts as the account selected in Keel. "
        + "Terminals that are already open keep theirs. When it is off, terminals use whatever your shell files set, "
        + "and \u{201C}Open terminal as\u{201D} in Keel still opens one for any account."
    /// The primary button: the same word as Settings' switch card.
    public static let turnOnWord = AccountText.turnOn
    /// The primary button while the change runs (disabled).
    public static let workingWord = "Turning on\u{2026}"
    /// The secondary button (and Esc): on without it, the step counts as seen.
    public static let notNowWord = "Not now"
    /// Under the buttons when the cause has no words of its own (it always should).
    public static let unknownProblem = "Keel could not turn this on, so it changed nothing."

    /// The line above the block: which file Keel edits, or (fish) the file of its own it makes.
    public static func fileLine(shell: ShellKind, files: [String]) -> String {
        let shown = files.isEmpty ? AccountText.aFile : files.joined(separator: " and ")
        switch shell {
        case .fish: return "Keel adds a file of its own: \(shown)"
        case .zsh, .bash, .other: return "Keel adds these lines to \(shown):"
        }
    }

    /// The line under the block: the backup first, and how it comes out again.
    public static func undoLine(shell: ShellKind, fileCount: Int) -> String {
        switch shell {
        case .fish:
            return "Keel backs up your settings first and deletes this file again when you turn this off."
        case .zsh, .bash, .other:
            return fileCount > 1
                ? "Keel backs the files up first and takes the lines out again when you turn this off."
                : "Keel backs the file up first and takes these lines out again when you turn this off."
        }
    }

    /// The exact lines Keel adds, as the step's small mono block shows them: the marked block for zsh and bash
    /// (`ShellHookRules.insert`), the whole file for fish (`ShellHookRules.fishFileContent`).
    public static func blockLines(for shell: ShellKind) -> [String] {
        switch shell {
        case .fish:
            return ShellHookRules.fishFileContent().split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        case .zsh, .bash, .other:
            return [ShellHookRules.beginMarker, ShellHookRules.posixSourceLine, ShellHookRules.endMarker]
        }
    }

    /// What VoiceOver reads for the block (the lines themselves are long paths; the file line says where they go).
    public static func blockAccessibilityLabel(for shell: ShellKind) -> String {
        "The lines Keel adds: " + blockLines(for: shell).joined(separator: " ")
    }
}
