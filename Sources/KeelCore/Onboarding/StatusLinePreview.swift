// StatusLinePreview.swift
// Layer: KeelCore / Onboarding / rules (pure: words only).
// The small drawn terminal in the setup (the consent screen, beside "Show limits and status", and the status line
// step): a Claude Code prompt line and, under it, the status line Keel's script prints when the person has no status
// line of their own. The owner's words: "show in onboarding how the terminal would look".
//
// The sample MUST match the output format of Keel's own status line in `KeelScripts.statusLine`
// (Sources/KeelCore/Sessions/KeelScripts.swift): the parts joined by " · ", in this order: the account (from
// $KEEL_ACCOUNT), the model, "Worktree: <name>", "5-hour: N%" (", resets 4:10 pm" only from 70%, so not here),
// "Week: N%", "Context used: N%"; a part without a value is left out. Change both together (StatusLinePreviewTests
// pins this string).
import Foundation

public enum StatusLinePreview {
    /// The prompt line above the status line, as Claude Code draws its input box.
    public static let promptLine = "> Fix the login redirect"

    /// "Personal · Opus 4.5 · Worktree: fix-login · 5-hour: 38% · Week: 12% · Context used: 41%". The account is shown
    /// only when given (the app passes the name of ~/.claude's account when there are two or more accounts, since
    /// Keel sets $KEEL_ACCOUNT only then in practice); an empty name is left out like any part without a value.
    public static func sample(account: String?) -> String {
        var parts: [String] = []
        if let name = account?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { parts.append(name) }
        parts += ["Opus 4.5", "Worktree: fix-login", "5-hour: 38%", "Week: 12%", "Context used: 41%"]
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The caption under the drawn terminal.
    public static let caption = "Claude Code shows this line under your prompt. If you already have your own status "
        + "line, yours stays and Keel reads the limits behind it."

    /// What VoiceOver reads for the picture: the caption is read as itself; the picture reads as the sample line.
    public static func accessibilityLabel(account: String?) -> String {
        "Example status line: " + sample(account: account)
    }
}
