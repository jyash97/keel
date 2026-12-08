// OnboardingSignIn.swift
// Layer: KeelCore / Onboarding / rules (pure: states in, words out).
// The setup's folder rows say plainly when a folder has no sign-in yet. The owner's words: "If a Personal account
// hasn't logged in to Claude or anything, show on the screen itself that you are not logged in."
//
// Only what Keel already knows is used, and only when it is known: Claude from the folder's login check on the folders
// step (`OnboardingFolderLogin`: the `.claude.json` account, and `claude auth status` only where
// `OnboardingFolders.mayAskClaude` allows it); Codex from the state Keel already keeps for each account's Codex folder
// (`codex login status`, or the existence of its sign-in file, which is never opened). Unknown says nothing: Keel never
// guesses that someone is signed out (a Codex login kept in the Keychain leaves no file, so a missing file proves
// nothing and counts as unknown).
import Foundation

public enum OnboardingSignIn {
    /// The folder's login line when Claude says it is signed out (`OnboardingFolders.loginLine`).
    public static let claudeNotSignedIn = "Not signed in to Claude yet"
    /// Added to the row when Codex is on this Mac and the account's Codex folder is known to be signed out.
    public static let codexNotSignedIn = "Codex: not signed in yet"
    /// One quiet line under a row with either of the two.
    public static let laterHint = "You can sign in after setup: Settings \u{203A} Accounts, or the account\u{2019}s checklist."

    /// "Codex: not signed in yet" only when Codex is on this Mac and the state Keel already has says so; nil otherwise
    /// (signed in, unknown, not checked, or a folder with no Codex folder of its own).
    public static func codexLine(codexOnMac: Bool, state: CodexLoginState?) -> String? {
        guard codexOnMac, state == .notLoggedIn else { return nil }
        return codexNotSignedIn
    }

    /// The login a folder's row says. The setup's own check, except where it could not tell (`.unknown`) and Keel
    /// already knows the folder's account has no login (`SignInRules.claudeSignedOut`, the rule behind the Now tab and
    /// the account dropdown, e.g. no `.claude.json` on a Claude Code that keeps one sign-in per folder): then the row
    /// says "Not signed in to Claude yet" (and gets the hint), as those places do. Words only: the choice a folder starts
    /// on still goes by the check itself (`OnboardingFlowState.folderLogins`).
    public static func rowLogin(_ checked: OnboardingFolderLogin, accountSignedOut: Bool) -> OnboardingFolderLogin {
        checked == .unknown && accountSignedOut ? .notSignedIn : checked
    }

    /// The quiet line under a row: only when Keel knows that Claude or Codex is not signed in there.
    public static func hint(claude: OnboardingFolderLogin, codexLine: String?) -> String? {
        claude == .notSignedIn || codexLine != nil ? laterHint : nil
    }
}
