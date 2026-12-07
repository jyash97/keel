// ClaudeLoginText.swift
// Layer: KeelCore / Accounts / rules (pure text: values in, words out).
// The words of signing an account in: the hint in an open row, the lines of the new-account card (what is left to
// do, and what can go wrong at the sign-in), the warning for a terminal Keel could not open, and the Update Claude
// Code line. Two facts shape every sentence here:
//   - A sign-in lands in the folder CLAUDE_CONFIG_DIR (or CODEX_HOME) names in that terminal. Only a terminal Keel
//     opens for the account is sure to name the right one, so the words never send anyone to "a terminal".
//   - The browser decides which Claude or ChatGPT account signs in: an existing session is reused and the email
//     field only pre-fills (anthropics/claude-code#87922). So the words say how to pick another one.
// Pure, like the rest of AccountText; the app passes labels, emails and states and draws what comes back.
import Foundation

/// How far one step of the new-account card is.
public enum SignInStepState: Equatable {
    case todo
    case checking
    case done
    /// Signed in, but not the way it should be (the same account as another one, or a key that wins over it).
    case problem
}

/// One line of the new-account card: "Claude: signed in as w@acme.com".
public struct SignInStep: Equatable {
    public var state: SignInStepState
    public var text: String

    public init(state: SignInStepState, text: String) {
        self.state = state
        self.text = text
    }
}

extension AccountText {

    // MARK: - Where to sign in

    /// In an open row while the account is not signed in (its Open terminal and Sign in buttons start the sign-in).
    public static func signInHint(label: String) -> String {
        "Open terminal (or Sign in) opens a terminal set to \(label) and starts the sign-in there. A terminal you opened"
            + " yourself may run as another account, and signing in there would change that account instead."
    }

    /// The new-account card, under its buttons.
    public static let signInCardNote = "Each button opens a terminal set to this account and starts the sign-in. It finishes in your browser."

    /// The new-account card: which Claude account signs in.
    public static let claudeBrowserNote = "Your browser decides which Claude account signs in. If it is signed in to another one, sign out of claude.ai there first, or open the sign-in page in a private window."

    /// The new-account card: which ChatGPT account Codex signs in with (Keel cannot see it afterwards).
    public static let codexBrowserNote = "Codex signs in with the ChatGPT account your browser uses, and Keel cannot see which one. Check the browser first."

    /// The new-account card: a keyless Console sign-in is kept outside the account's folder (docs, Authentication).
    public static let consoleSignInNote = "At the sign-in screen, pick your Claude subscription, or Console with an API key. A Console sign-in without an API key is shared by every account and signs the others out of claude.ai."

    /// The open row's line when `claude auth status` says "third_party" (`ClaudeAuthStatusParser.usesCloudProvider`).
    public static let claudeLoginCloudProvider = "Uses a cloud provider (Bedrock, Vertex or Foundry)"

    /// The new-account card's button when its Claude sign-in is the same account as another one.
    public static let signInAgainShort = "Sign in again"

    /// "Copy sign-in command": the ghost button for any terminal app, and its toast.
    public static let copySignInCommand = "Copy sign-in command"
    public static let copyCodexSignInCommand = "Copy Codex sign-in command"

    /// "Copied. Paste it into any terminal: it signs in Work, whatever account that terminal uses."
    public static func signInCommandCopied(label: String) -> String {
        "Copied. Paste it into any terminal: it signs in \(label), whatever account that terminal uses."
    }

    /// The line on the card while the version is too old for a sign-in per account (`ClaudeLoginRules.needsUpdate`).
    public static func updateClaudeFirst(label: String) -> String {
        "Update Claude Code first. This version keeps one sign-in for every account, so signing in to \(label) would replace the sign-in your other accounts use."
    }

    public static let updateClaudeButton = "Update Claude Code"
    /// The title of the terminal window that runs `claude update`.
    public static let updateClaudeTitle = "Update Claude Code"

    /// What a credential variable (or an apiKeyHelper) does to this sign-in, for the card and the sign-in terminal.
    /// Names and files only, never a value. apiKeyHelper of another account is left out.
    public static func signInOverrideLines(_ overrides: [CredentialOverride], accountId: String,
                                           label: String) -> [String] {
        var lines: [String] = []
        for item in overrides {
            if let owner = item.accountId, owner != accountId { continue }
            switch item.name {
            case "ANTHROPIC_API_KEY":
                lines.append("ANTHROPIC_API_KEY is set in \(item.source). When Claude Code asks whether to use it, choose No to use \(label)'s own sign-in.")
            case "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_AUTH_TOKEN":
                lines.append("\(item.name) is set in \(item.source), so new sessions use that token, not this sign-in.")
            case "apiKeyHelper":
                lines.append("\(item.source) has an apiKeyHelper, so \(label) uses the key it gives, not this sign-in.")
            default:
                lines.append("\(item.name) is set in \(item.source). While it is set, it decides who Claude Code bills, not this sign-in.")
            }
        }
        return lines
    }

    // MARK: - A terminal Keel could not open

    /// The notification title: "Keel could not open Terminal".
    public static func terminalOpenFailedTitle(app: String) -> String {
        "Keel could not open \(app)"
    }

    /// Its body. `signIn`: the window was for a sign-in, so the copy button is named as the way round it.
    public static func terminalOpenFailedBody(app: String, signIn: Bool) -> String {
        let allow = "Allow Keel to control \(app) under System Settings > Privacy & Security > Automation, then try again."
        guard signIn else { return allow }
        return allow + " Or use Copy sign-in command in Settings > Accounts, which works in any terminal."
    }

    // MARK: - The new-account card

    /// "Next: sign in to Work", or "Work is ready" once Claude is signed in.
    public static func newAccountTitle(label: String, claudeDone: Bool) -> String {
        claudeDone ? "\(label) is ready" : "Next: sign in to \(label)"
    }

    /// Claude's line on the card.
    /// - login: what `claude auth status` said (unknown: not asked, nothing to ask yet, or no answer).
    /// - email: the email Claude Code or `.claude.json` names for the folder, nil when none.
    /// - sameAccountAs: the account that is signed in to the same Claude account, nil when none.
    public static func claudeSignInStep(login: ClaudeLoginState, email: String?, sameAccountAs: String?) -> SignInStep {
        if let other = sameAccountAs {
            return SignInStep(state: .problem,
                              text: "Claude: same account as \(other). Sign out of claude.ai in your browser, then Sign in again.")
        }
        switch login {
        case .signedIn:
            return SignInStep(state: .done, text: email.map { "Claude: signed in as \($0)" } ?? "Claude: signed in")
        case .notSignedIn:
            return SignInStep(state: .todo, text: "Claude: not signed in yet")
        case .apiKey, .token:
            return SignInStep(state: .problem,
                              text: "Claude: a key or token set outside Keel is used instead of a sign-in (see the note below the accounts).")
        case .unknown:
            // Not asked yet: `.claude.json` (written by the sign-in) stands in, as in the row.
            guard let found = email else { return SignInStep(state: .todo, text: "Claude: not signed in yet") }
            return SignInStep(state: .done, text: "Claude: signed in as \(found)")
        }
    }

    /// Codex's line on the card; nil when the account has no Codex folder of its own.
    public static func codexSignInStep(_ status: CodexStatus) -> SignInStep? {
        switch status {
        case .noFolder: return nil
        case .checking: return SignInStep(state: .checking, text: "Codex: checking")
        case .signedIn: return SignInStep(state: .done, text: "Codex: signed in")
        case .notSignedIn: return SignInStep(state: .todo, text: "Codex: not signed in yet")
        case .unknown: return SignInStep(state: .todo, text: "Codex: status unknown (is Codex installed?)")
        }
    }
}
