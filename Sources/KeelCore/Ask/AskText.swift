// AskText.swift
// Layer: KeelCore / Ask / rules (the fixed words of "Answer permission prompts in Keel").
// Screen copy lives here and in the view models, never inside a view body.
import Foundation

public enum AskText {

    // MARK: Settings > Notifications

    public static let settingTitle = "Answer permission prompts in Keel"
    public static let settingCaption = "Allow or deny what an agent wants to run from Keel or its notification. Without an answer, the agent asks in its terminal as usual."
    /// Under the switch while it is on and Keel cannot reach any agent yet.
    public static let settingNoTarget = "No agent has the check yet. It needs Show limits and status for Claude Code."
    /// The one-time Codex step, as it is worded for the pause features too.
    public static let codexTrustHint = "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel. Until then Codex asks in its terminal."
    /// The line under the setting's Details.
    public static let settingDetail = "Keel only passes your answer on. It never allows anything by itself, and a prompt nobody answers is asked in the terminal after \(AskRules.defaultCapSeconds / 60) minutes. KEEL_ASK_OFF=1 skips it for one run."

    // MARK: The confirm card

    public static let cardTitle = "Answer permission prompts in Keel?"
    public static let cardMessage = "Keel will add a small check to Claude Code and Codex so you can allow or deny what they ask to run, from the panel or a notification."
    public static let cardLines = [
        "Nothing is sent anywhere.",
        "When an agent asks for permission, Keel shows it on the Now tab and in a notification. You choose Allow or Deny, or Answer in terminal.",
        "Keel never allows anything by itself. With no answer within \(AskRules.defaultCapSeconds / 60) minutes, or while Keel is not running, the agent asks in its terminal as usual.",
        "Commands and file names wait in a private folder of Keel until they are answered, then they are deleted. They are never logged or sent.",
        "Questions an agent asks you (not permissions) are not answered from Keel."
    ]

    // MARK: The Now tab block

    public static let blockTitle = "Waiting for you"
    public static let allow = "Allow"
    public static let deny = "Deny"
    public static let answerInTerminal = "Answer in terminal"
    /// Under the block.
    public static let blockHint = "Allow lets the agent do exactly this once. Without an answer the agent asks in its terminal."
    /// The session row of a session whose request is in the block.
    public static let rowPointer = "Waiting for your answer, above."

    // MARK: Notifications

    /// Added under the command when it is too long or has several lines to be approved from a notification.
    public static let reviewHint = "Review it in Keel to allow it."
    public static let notificationActionAllow = "Allow"
    public static let notificationActionDeny = "Deny"

    // MARK: Cards and toasts

    public static let needsConnectToast = "Turn on Show limits and status for Claude Code first, or add a Codex folder."
}
