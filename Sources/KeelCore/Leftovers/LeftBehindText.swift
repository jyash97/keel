// LeftBehindText.swift
// Layer: KeelCore / Leftovers / words (pure).
// The words for editor chats left behind (LeftBehindRules.swift), shared by the Memory tab (one group per editor, its
// rows and its confirm card), the Now tab (one folded line per editor, the "Worth a look" line) and the opt-in
// automatic stop (its Settings row and the one line about what it stopped). Plain and calm: the amount leads a summary,
// a certain chat says what happened ("Cursor reloaded or closed its window", "Another copy of this chat took over"), a
// likely one says what Keel does not know ("may still be open in a tab").
import Foundation

public enum LeftBehindText {

    // MARK: - Pieces

    /// "45 min", "12 h", "2 d": a quiet time without the word "quiet" (the shape of `IdleReportRules.idleText`).
    public static func span(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 3_600 { return "\(max(total / 60, 1)) min" }
        if total < 86_400 { return "\(total / 3_600) h" }
        return "\(total / 86_400) d"
    }

    /// "1 chat", "49 chats".
    public static func chats(_ count: Int) -> String {
        count == 1 ? "1 chat" : "\(count) chats"
    }

    /// "49 Claude Code chats", "1 Claude Code chat"; "3 chats" when the tools differ.
    public static func toolChats(_ sessions: [LeftBehindSession]) -> String {
        let count = sessions.count
        let noun = count == 1 ? "chat" : "chats"
        let kinds = Set(sessions.map { $0.kind.label })
        if kinds.count == 1, let tool = kinds.first { return "\(count) \(tool) \(noun)" }
        return "\(count) \(noun)"
    }

    // MARK: - Memory tab

    /// "Left behind by Cursor".
    public static func groupTitle(host: String) -> String {
        "Left behind by \(host)"
    }

    /// "49 Claude Code chats · quiet 12 h" (the shortest quiet time: every chat has been quiet at least that long).
    public static func groupSubtitle(_ group: LeftBehindGroup) -> String {
        toolChats(group.sessions) + " \u{00B7} quiet " + span(group.shortestQuietSeconds)
    }

    /// The pill on a chat's row: "Left behind" when Keel is sure, "Quiet" when it may still be open.
    public static func tag(_ certainty: LeftBehindCertainty) -> String {
        switch certainty {
        case .ownerGone, .replaced, .spareWorker: return "Left behind"
        case .likely: return "Quiet"
        }
    }

    /// Line 2 of a chat's row: "Cursor reloaded or closed its window · quiet 12 h", "Another copy of this chat took
    /// over · quiet 12 h", "A spare worker the extension never used · quiet 12 h", or "No activity for 12 h · may still
    /// be open in a tab".
    public static func rowLine(_ session: LeftBehindSession) -> String {
        let quiet = "quiet " + span(session.quietSeconds)
        switch session.certainty {
        case .ownerGone:
            return "\(session.host) reloaded or closed its window \u{00B7} " + quiet
        case .replaced:
            return "Another copy of this chat took over \u{00B7} " + quiet
        case .spareWorker:
            return "A spare worker the extension never used \u{00B7} " + quiet
        case .likely:
            return "No activity for \(span(session.quietSeconds)) \u{00B7} may still be open in a tab"
        }
    }

    /// The tooltip of a chat's stop icon: "Stop the chat in dunder".
    public static func rowStopHelp(_ session: LeftBehindSession) -> String {
        "Stop the chat in \(session.folderName)"
    }

    /// The tooltip of a group's stop icon: "Stop 49 chats · 9.8 GB".
    public static func groupStopHelp(_ group: LeftBehindGroup) -> String {
        "Stop \(chats(group.count)) \u{00B7} \(Fmt.bytes(group.bytes))"
    }

    // MARK: - Confirm card

    /// "Stop 12 Claude Code chats left behind by Cursor?"
    public static func confirmTitle(_ sessions: [LeftBehindSession], host: String) -> String {
        "Stop \(toolChats(sessions)) left behind by \(host)?"
    }

    /// The one sentence under the title. Only chats the editor let go of: "They use 2.4 GB. Cursor reloaded or closed
    /// the window that started them, so nothing can reach them now. Their conversations stay saved." With any chat that
    /// may still be open: "They use 9.8 GB and have done nothing for at least 2 hours. If one is still open in a Cursor
    /// tab, that tab stops answering: reopen the conversation from its history, or with /resume."
    public static func confirmBody(_ sessions: [LeftBehindSession], host: String) -> String {
        let bytes = Fmt.bytes(sessions.reduce(UInt64(0)) { $0 + $1.bytes })
        let one = sessions.count == 1
        let hasLikely = sessions.contains { $0.certainty == .likely }
        guard hasLikely else {
            let reasons = Set(sessions.map { $0.certainty })
            if reasons == [.ownerGone] {
                if one {
                    return "It uses \(bytes). \(host) reloaded or closed the window that started it, so nothing can "
                        + "reach it now. Its conversation stays saved."
                }
                return "They use \(bytes). \(host) reloaded or closed the window that started them, so nothing can "
                    + "reach them now. Their conversations stay saved."
            }
            if reasons == [.replaced] {
                if one {
                    return "It uses \(bytes). Another copy of the same chat took over, so nothing talks to this one now. "
                        + "Its conversation stays saved."
                }
                return "They use \(bytes). Another copy of each chat took over, so nothing talks to these now. Their "
                    + "conversations stay saved."
            }
            if reasons == [.spareWorker] {
                if one {
                    return "It uses \(bytes). The extension started it as a spare and never used it, so no conversation "
                        + "is lost."
                }
                return "They use \(bytes). The extension started them as spares and never used them, so no "
                    + "conversation is lost."
            }
            if one {
                return "It uses \(bytes), and nothing can reach it now. Its conversation stays saved."
            }
            return "They use \(bytes), and nothing can reach them now: \(host) closed their window, another copy took "
                + "over, or the extension never used them. Their conversations stay saved."
        }
        // The rule's 2 hours, or less when a chat the editor let go of has been quiet for less: always true.
        let shortest = sessions.map { $0.quietSeconds }.min() ?? 0
        let quiet = IdleReportRules.thresholdLong(min(TimeInterval(shortest), LeftBehindRules.likelyQuietSeconds))
        let resume = "reopen the conversation from its history, or with /resume."
        if one {
            return "It uses \(bytes) and has done nothing for at least \(quiet). If it is still open in a \(host) tab, "
                + "that tab stops answering: " + resume
        }
        return "They use \(bytes) and have done nothing for at least \(quiet). If one is still open in a \(host) tab, "
            + "that tab stops answering: " + resume
    }

    /// "Stop 49 chats", "Stop 1 chat".
    public static func confirmLabel(count: Int) -> String {
        "Stop \(chats(count))"
    }

    /// One line of the card's list: "412 MB · dunder · quiet 12 h" (the amount leads, like the other stop cards).
    public static func detailLine(_ session: LeftBehindSession) -> String {
        "\(Fmt.bytes(session.bytes)) \u{00B7} \(session.folderName) \u{00B7} quiet \(span(session.quietSeconds))"
    }

    // MARK: - Now tab

    /// The folded line per editor: "49 chats left behind by Cursor · 9.8 GB".
    public static func nowLine(_ group: LeftBehindGroup) -> String {
        "\(chats(group.count)) left behind by \(group.host) \u{00B7} \(Fmt.bytes(group.bytes))"
    }

    /// The "Worth a look" title, amount first: "9.8 GB · 49 chats left behind by Cursor" ("by Cursor and VS Code" for
    /// two editors, "by your editors" for more). nil when nothing is left behind.
    public static func worthALookTitle(_ groups: [LeftBehindGroup]) -> String? {
        let count = groups.reduce(0) { $0 + $1.count }
        guard count > 0 else { return nil }
        let bytes = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        let hosts = groups.map { $0.host }
        let who: String
        switch hosts.count {
        case 1: who = hosts[0]
        case 2: who = hosts[0] + " and " + hosts[1]
        default: who = "your editors"
        }
        return "\(Fmt.bytes(bytes)) \u{00B7} \(chats(count)) left behind by \(who)"
    }

    /// The line under the "Worth a look" title.
    public static let worthALookSubtitle = "Editor chats that are doing nothing"

    // MARK: - Stopped automatically (opt-in)

    /// Settings > Memory: the switch.
    public static let autoStopSettingTitle = "Stop chats editors left behind"
    /// Settings > Memory: the caption under it.
    public static let autoStopSettingCaption = "Only chats whose editor window is gone, so nothing can reach them. Keel "
        + "stops them after 10 quiet minutes and lists what it stopped. Everything else, including chats that may "
        + "still be open in a tab, waits for you."

    /// The Memory tab's line after an automatic stop: "Keel stopped 12 chats Cursor left behind · 2.4 GB freed"
    /// ("Cursor and VS Code" for two editors, "your editors" for more). nil when nothing was stopped.
    public static func autoStopLine(_ summary: LeftBehindStopSummary) -> String? {
        guard summary.count > 0 else { return nil }
        let hosts = summary.hosts
        let who: String
        switch hosts.count {
        case 0: who = "your editors"
        case 1: who = hosts[0]
        case 2: who = hosts[0] + " and " + hosts[1]
        default: who = "your editors"
        }
        return "Keel stopped \(chats(summary.count)) \(who) left behind \u{00B7} \(Fmt.bytes(summary.bytes)) freed"
    }

    /// The line under the Memory tab's "Left running by agents" buttons. With the automatic stop on it says what is
    /// stopped without a confirm; otherwise the usual promise.
    public static func stopPromise(autoStopOn: Bool) -> String {
        autoStopOn
            ? "Keel stops chats editors left behind when it is sure. Nothing else is stopped until you confirm."
            : "Nothing is stopped until you confirm."
    }
}
