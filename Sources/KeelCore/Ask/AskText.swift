// AskText.swift
// Layer: KeelCore / Ask / rules (the fixed words of "Answer permission prompts in Keel").
// Screen copy lives here and in the view models, never inside a view body.
import Foundation

public enum AskText {

    // MARK: Settings > Alerts and prompts

    public static let settingTitle = "Answer permission prompts in Keel"
    public static let settingCaption = "Allow or deny what an agent wants to run from Keel or its notification. Without an answer, the agent asks in its terminal as usual."
    /// Under the switch while it is on and Keel cannot reach any agent yet.
    public static let settingNoTarget = "No agent has the check yet. It needs Show limits and status for Claude Code."
    /// The one-time Codex step. Worded so it stays true once the person did it (Keel cannot see Codex's trust; it
    /// hides the line once a Codex request reached it: `AppModel.showsCodexTrustHint`).
    public static let codexTrustHint = "If Codex still asks in its terminal: in a Codex session, type /hooks and choose Trust for Keel."
    /// The same step on the confirm card, before anything is added.
    public static let codexTrustCardLine = "Codex runs the check only once you trust it: in a Codex session, type /hooks and choose Trust for Keel."
    /// The line under the setting's Details.
    public static let settingDetail = "Keel only passes your answer on. It never allows anything by itself, and a prompt nobody answers is asked in the terminal after \(AskRules.defaultCapSeconds / 60) minutes. KEEL_ASK_OFF=1 skips it for one run."

    // MARK: The confirm card

    public static let cardTitle = "Answer permission prompts in Keel?"
    public static let cardMessage = "Keel will add a small check to Claude Code and Codex so you can allow or deny what they ask to run, from the panel or a notification."
    public static let cardLines = [
        "Nothing is sent anywhere.",
        "When an agent asks for permission, Keel shows it on the Now tab and in a notification. You choose Allow or Deny, or Answer in terminal.",
        "Keel never allows anything by itself. With no answer within \(AskRules.defaultCapSeconds / 60) minutes, or while Keel is not running, the agent asks in its terminal as usual.",
        "Allow is offered only for what Keel can show in full: a shell command or a web search. A file edit, a web fetch or a tool of an MCP server is answered in the terminal, where you see all of it. So is a command that is too long or has hidden characters.",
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

    // MARK: No Allow (Keel cannot show all of it)

    /// Under a command Keel shows cut off (over 300 characters, or more lines than the panel shows), in the panel and
    /// the notification. There is no Allow then: only Deny and Answer in terminal.
    public static let cutCaption = "This command is longer than Keel shows. Answer it in the terminal to read all of it."
    public static let cutCaptionRequest = "This request is longer than Keel shows. Answer it in the terminal to read all of it."
    /// Under a command with characters that do not show on screen (control characters, ANSI escapes, zero-width or
    /// text-direction characters ...), which Keel shows as markers such as <U+202E>. There is no Allow then.
    public static let hiddenCaption = "This command has hidden characters, shown as <U+\u{2026}>. Answer it in the terminal."
    public static let hiddenCaptionRequest = "This request has hidden characters, shown as <U+\u{2026}>. Answer it in the terminal."
    /// Under a request Keel shows only part of (AskSummary.partial). There is no Allow then: only Deny and Answer in
    /// terminal. One line per kind, and a plain one for the rest.
    public static let partialCaption = "Keel shows only part of this request. Answer it in the terminal to see all of it."
    public static let partialCaptionEdit = "Keel shows the file, not the change. Answer it in the terminal to see the change."
    public static let partialCaptionFetch = "Keel shows the site, not the whole address. Answer it in the terminal to see all of it."
    public static let partialCaptionTool = "Keel shows the tool, not what it is given. Answer it in the terminal to see all of it."

    // MARK: Cards and toasts

    public static let needsConnectToast = "Turn on Show limits and status for Claude Code first, or add a Codex folder."
}
