// AgentNoticeRules.swift
// Layer: KeelCore / Sessions / rules (pure).
// When does an agent session deserve a notification? Two cases, both decided here so they can be
// tested without a clock or a notification centre:
//
//   "Needs you": the session is waiting for the user. One notification per EVENT, not one per
//     refresh. Claude Code's event is named by the hook event's time; a Codex event is named by the
//     id of the call that waits for approval. A second prompt later is a new event and notifies again.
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

    /// "dunder · Claude Code finished", the title of the notification.
    public static func finishedTitle(_ session: AgentSession) -> String {
        "\(session.folderName) · \(session.kind.label) finished"
    }

    public static let finishedBody = "It is waiting for your next message."
}
