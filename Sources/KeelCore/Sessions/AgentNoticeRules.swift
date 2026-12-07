// AgentNoticeRules.swift
// Layer: KeelCore / Sessions / rules (pure).
// When does an agent session deserve a notification? Two cases, both decided here so they can be
// tested without a clock or a notification centre:
//
//   "Needs you": the session is waiting for the user. One notification per EVENT, not one per
//     refresh. Claude Code's event is named by the hook event's time; a Codex event is named by the
//     id of the call that waits for approval. A second prompt later is a new event and notifies again.
//     "Claude Code in orbit needs you"; a question (Claude's AskUserQuestion, Codex's request_user_input)
//     says so in the title: "Claude Code in orbit is asking you a question", with the agent's one-line
//     message as the body when it says something about the question. Sessions are named by
//     `NoticeNames.session` (KeelCore/Core/NoticeText.swift), as in every other notification.
//
//   "Finished" (a setting, off by default): the session is Idle because its turn ended (a Claude Stop
//     hook, or a Codex task_complete) and that turn has not been announced yet. A turn that began and
//     ended between two refreshes, or one that followed an approval, counts too: the rule does not
//     need to have seen the session Working. At most one per session every 2 minutes, and never
//     twice for the same turn.
import Foundation

public enum AgentNoticeRules {
    /// The least time between two "finished" notifications of one session.
    public static let finishedMinGap: TimeInterval = 120

    /// A name for the Needs-you event a session is in, or nil when it is not waiting for the user.
    public static func needsYouKey(_ session: AgentSession) -> String? {
        guard session.status.isNeedsYou else { return nil }
        if let call = session.statusToken { return "call:" + call }
        if let since = session.statusSince { return "at:" + String(since.timeIntervalSinceReferenceDate) }
        return nil
    }

    /// True when this Needs-you event has not been announced yet.
    public static func shouldAnnounceNeedsYou(_ session: AgentSession, lastAnnouncedKey: String?) -> Bool {
        guard let key = needsYouKey(session) else { return false }
        return key != lastAnnouncedKey
    }

    /// True when a "finished" notification should go out now.
    /// - previous: the status this session had on the previous refresh (nil: first time it is seen,
    ///   so a turn that ended before Keel started is never announced).
    /// - lastToken: the turn token last SEEN for this session, announced or not (the caller records
    ///   it on every refresh). A turn is therefore announced once, and only if it is new.
    /// - lastNotified: when a "finished" notification last went out for this session.
    public static func shouldAnnounceFinished(_ session: AgentSession, previous: SessionStatus?,
                                              lastToken: String?, lastNotified: Date?,
                                              enabled: Bool, now: Date) -> Bool {
        guard enabled, session.status == SessionStatus.idle, previous != nil,
              let token = session.finishedToken, token != lastToken else { return false }
        if let last = lastNotified, now.timeIntervalSince(last) < finishedMinGap { return false }
        return true
    }

    /// "Claude Code in dunder finished", the title of the notification. `name` is the session's name as its Now row
    /// shows it (its tab title), nil for the folder (`NoticeNames.session`). `account`: the account's name with two or
    /// more accounts ("Claude Code in dunder finished (Work)"), nil with one (`NoticeNames.withAccount`).
    public static func finishedTitle(_ session: AgentSession, name: String? = nil, account: String? = nil) -> String {
        NoticeNames.withAccount("\(NoticeNames.session(session, title: name)) finished", account: account)
    }

    public static let finishedBody = "It is waiting for your next message."

    /// True when the session waits on a permission prompt (Claude's "Claude needs your permission to use Bash",
    /// Codex's "Waiting for approval to run a command"): the only kind of wait "Answer permission prompts in Keel"
    /// can be asking about. A question, an MCP form ("elicitation") or any other wait is never one of Keel's requests,
    /// so its banner must never be held back for one (it would then never be sent).
    public static func isPermissionPrompt(_ session: AgentSession) -> Bool {
        guard case .needsYou(let text) = session.status, !session.asksQuestion else { return false }
        let lower = text.lowercased()
        return lower.contains("permission") || lower.contains("approval") || lower.contains("approve")
    }

    // MARK: - Needs you: the words

    /// The body of a question's notification when the agent's message says nothing better.
    public static let questionBody = "It is waiting for your answer."
    /// The longest one-line message Keel shows for a question.
    public static let questionMessageLimit = 160

    /// "Claude Code in orbit needs you", or for a question "Claude Code in orbit is asking you a question". The
    /// session is named as everywhere else (`NoticeNames.session`): `name` is its tab title when Keel has read one.
    /// `account`: with two or more accounts the session's account, so the person knows which one to go to ("Claude
    /// Code in orbit needs you (Work)"); nil with one account (`NoticeNames.withAccount`).
    public static func needsYouTitle(_ session: AgentSession, name: String? = nil, account: String? = nil) -> String {
        let who = NoticeNames.session(session, title: name)
        let line = session.asksQuestion ? "\(who) is asking you a question" : "\(who) needs you"
        return NoticeNames.withAccount(line, account: account)
    }

    /// The body: the status text; for a question the agent's one-line message, or `questionBody` when the
    /// row only has a stock line ("Asking you a question", Codex's "Waiting for your answer").
    public static func needsYouBody(_ session: AgentSession) -> String {
        guard case .needsYou(let text) = session.status else { return "" }
        guard session.asksQuestion else { return text }
        let line = oneLine(text, limit: questionMessageLimit)
        if line.isEmpty || line == SessionStateResolver.questionFallback || line == CodexTurnRules.answerNote {
            return questionBody
        }
        return line
    }

    /// The agent's notification text for a question, made safe to show: one line, at most
    /// `questionMessageLimit` characters (cut at a word). nil when it is empty or says nothing about the
    /// question: Claude Code 2.1 sends the generic "Claude needs your permission" for a question, and
    /// "Claude is waiting for your input" is its idle line.
    public static func questionMessage(_ raw: String?) -> String? {
        let line = oneLine(raw ?? "", limit: questionMessageLimit)
        if line.isEmpty { return nil }
        let lower = line.lowercased()
        if lower.contains("needs your permission") || lower.contains("waiting for your input") || lower == "waiting for you" {
            return nil
        }
        return line
    }

    /// `text` on one line: line breaks, tabs and other control characters become spaces, runs of spaces
    /// become one, and the ends are trimmed. Longer than `limit` characters: cut at the last space within
    /// it (or at `limit` when there is none) and ended with an ellipsis.
    public static func oneLine(_ text: String, limit: Int) -> String {
        var out = ""
        var lastWasSpace = true          // drops leading spaces
        for scalar in text.unicodeScalars {
            let isSpace = CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.controlCharacters.contains(scalar)
            if isSpace {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true
            } else {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        guard limit > 0, out.count > limit else { return out }
        var cut = String(out.prefix(limit))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            cut = String(cut[..<space])
        }
        while let last = cut.last, last == " " || last == "," || last == "." || last == ";" || last == ":" {
            cut.removeLast()
        }
        return cut + "\u{2026}"
    }
}
