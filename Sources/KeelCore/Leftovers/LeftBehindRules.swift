// LeftBehindRules.swift
// Layer: KeelCore / Leftovers / rules (pure: values in, values out; no clock, no IO).
// "Which editor chats did the editor leave behind?" The Claude Code extension of Cursor and VS Code starts one
// `claude` per chat. A new chat, a closed tab, an archived chat or Reload Window can leave the old one running: it
// does nothing, holds 100 to 300 MB, and nothing can reach it (or only a tab nobody looks at). Fifty of them looked
// like fifty idle sessions on the Now tab, fifty groups under AI agents and fifty rows of "Quiet for a while".
//
// A session is LEFT BEHIND when it is an editor's chat (`SessionHost.isEditorChat`, or its program sits in an
// editor's extension folder) with no terminal, it is Idle (never Working, never Needs you), Keel does not hold it (a
// limit pause, the memory pause, frozen commands) and none of its subagents runs, and:
//   - CERTAIN (`.ownerGone`): the editor let go of it (`AgentSession.ownerGone`: parent pid 1, no terminal) and it has
//     been quiet for 10 minutes;
//   - LIKELY (`.likely`): the editor still holds it, it is 2 hours old, quiet for 2 hours, no hook event came for 2
//     hours (6 hours of quiet when no hook event is known: the folder is not connected, or Keel never saw one), and it
//     is NOT the most recently active chat of its editor and folder. That one is probably the tab that is open, so it
//     is always kept.
// A terminal session, a session whose app is not known, and an agent app's session (Conductor, Superconductor) are
// never left behind: only an editor's chat panel is known to leak like this.
//
// The result replaces the session's own lines: the Now tab folds them into one line per editor, the Memory tab moves
// them from "AI agents" to "Left running by agents" (one group per editor), and "Quiet for a while" leaves them out.
// Words are in LeftBehindText.swift.
import Foundation

/// How sure Keel is that nothing uses a chat any more.
public enum LeftBehindCertainty: String, Equatable {
    /// The editor let go of it (its parent is launchd): nothing can reach it.
    case ownerGone
    /// The editor still holds it, but it did nothing for hours and a newer chat of the same folder exists.
    case likely
}

/// One editor chat left behind.
public struct LeftBehindSession: Equatable, Identifiable {
    public var id: String { key }
    /// The session's identity (`AgentSession.sessionKey`, "pid:start").
    public var key: String
    public var pid: Int32
    public var startSec: UInt64
    public var kind: ProcKind
    /// The editor ("Cursor", "VS Code").
    public var host: String
    public var cwd: String?
    /// The folder's name ("dunder"), or the tool's name without a folder.
    public var folderName: String
    public var certainty: LeftBehindCertainty
    /// How long it has been quiet.
    public var quietSeconds: Int
    /// Its memory, the leftovers inside its tree left out (they are counted as leftovers already).
    public var bytes: UInt64
    /// Every stoppable process of its tree: the listed members plus the ones beyond the cap (like "Stop this session").
    public var targets: [StopTarget]

    public init(key: String, pid: Int32, startSec: UInt64, kind: ProcKind, host: String, cwd: String?,
                folderName: String, certainty: LeftBehindCertainty, quietSeconds: Int, bytes: UInt64,
                targets: [StopTarget]) {
        self.key = key
        self.pid = pid
        self.startSec = startSec
        self.kind = kind
        self.host = host
        self.cwd = cwd
        self.folderName = folderName
        self.certainty = certainty
        self.quietSeconds = quietSeconds
        self.bytes = bytes
        self.targets = targets
    }
}

/// The chats one editor left behind.
public struct LeftBehindGroup: Equatable, Identifiable {
    /// "editor:Cursor": the group's id on the Memory tab.
    public var id: String { LeftBehindGroup.id(forHost: host) }
    public var host: String
    /// Oldest first.
    public var sessions: [LeftBehindSession]

    public init(host: String, sessions: [LeftBehindSession]) {
        self.host = host
        self.sessions = sessions
    }

    /// "editor:<host>".
    public static func id(forHost host: String) -> String { "editor:" + host }

    public var count: Int { sessions.count }
    public var bytes: UInt64 { sessions.reduce(UInt64(0)) { $0 + $1.bytes } }
    /// True when at least one chat may still be open in a tab.
    public var hasLikely: Bool { sessions.contains { $0.certainty == .likely } }
    /// The shortest quiet time: every chat of the group has been quiet at least this long.
    public var shortestQuietSeconds: Int { sessions.map { $0.quietSeconds }.min() ?? 0 }
}

public enum LeftBehindRules {
    /// The editor let go of it: quiet this long (10 minutes) is enough.
    public static let ownerGoneQuietSeconds: TimeInterval = 10 * 60
    /// The editor still holds it: at least this old (2 hours) ...
    public static let likelyMinAgeSeconds: TimeInterval = 2 * 3600
    /// ... quiet this long (2 hours) ...
    public static let likelyQuietSeconds: TimeInterval = 2 * 3600
    /// ... with no hook event for this long (2 hours) ...
    public static let likelyEventSeconds: TimeInterval = 2 * 3600
    /// ... or, when no hook event is known at all, quiet this long (6 hours).
    public static let likelyQuietWithoutEventsSeconds: TimeInterval = 6 * 3600

    /// True for a session that runs in an editor's chat panel: no terminal, and either its program sits in an editor's
    /// extension folder, or the app is an editor that drives it through the SDK (`sdkDriven`). Never a terminal session
    /// (a `claude -p` started in an editor's own terminal is headless but not SDK-driven, so it stays out even after
    /// its terminal closed), never an unknown host, never an agent app.
    public static func isEditorChat(_ session: AgentSession) -> Bool {
        guard let host = session.hostInfo, !session.rootHasTTY, host.surface == .chatPanel else { return false }
        return host.fromExtension || (host.kind == .editor && session.sdkDriven)
    }

    /// The editor chats left behind, sorted by editor, then oldest first.
    /// - quietSeconds: how long a session has been quiet, nil when it is not idle or no clock is known yet
    ///   (AppModel passes `IdleReportRules.sessionIdleSeconds` over the quiet clocks).
    /// - lastEventAt: the time of the newest hook event of the session, nil when none is known (`lastEventTimes`).
    /// - held: keys of the sessions Keel holds (a limit pause, the memory pause, frozen commands). Never judged: a held
    ///   agent is quiet because Keel told it to wait.
    /// - withSubagents: keys of the sessions with a running subagent. Never judged.
    public static func judge(sessions: [AgentSession], quietSeconds: (AgentSession) -> TimeInterval?,
                             lastEventAt: (AgentSession) -> Date?, now: Date, held: Set<String>,
                             withSubagents: Set<String> = []) -> [LeftBehindSession] {
        let chats = sessions.filter { $0.pid > 1 && isEditorChat($0) }
        guard !chats.isEmpty else { return [] }

        // The most recently active chat of each editor and folder that the editor still holds: probably the open tab.
        // Its last activity: the newest of its start, its last hook event and the start of its quiet time; a chat that
        // is not idle (or has no quiet clock yet) counts as active now, so it is the one kept.
        var newest: [String: (key: String, at: Date, startSec: UInt64, pid: Int32)] = [:]
        for chat in chats where !chat.ownerGone {
            let place = placeKey(chat)
            var at = Date(timeIntervalSince1970: TimeInterval(chat.startSec))
            if let event = lastEventAt(chat), event > at { at = event }
            if let quiet = quietSeconds(chat) {
                let since = now.addingTimeInterval(-max(0, quiet))
                if since > at { at = since }
            } else {
                at = now
            }
            if let best = newest[place] {
                let isNewer = (at, chat.startSec, chat.pid) > (best.at, best.startSec, best.pid)
                if !isNewer { continue }
            }
            newest[place] = (key: chat.sessionKey, at: at, startSec: chat.startSec, pid: chat.pid)
        }

        var out: [LeftBehindSession] = []
        for chat in chats {
            let key = chat.sessionKey
            guard chat.status == SessionStatus.idle, !held.contains(key), !withSubagents.contains(key),
                  let quiet = quietSeconds(chat), let host = chat.hostInfo?.name else { continue }
            let certainty: LeftBehindCertainty
            if chat.ownerGone {
                guard quiet >= ownerGoneQuietSeconds else { continue }
                certainty = .ownerGone
            } else {
                let age = now.timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(chat.startSec)))
                guard age >= likelyMinAgeSeconds, quiet >= likelyQuietSeconds else { continue }
                if let event = lastEventAt(chat) {
                    guard now.timeIntervalSince(event) >= likelyEventSeconds else { continue }
                } else {
                    guard quiet >= likelyQuietWithoutEventsSeconds else { continue }
                }
                guard newest[placeKey(chat)]?.key != key else { continue }
                certainty = .likely
            }
            let targets = chat.members.filter { $0.isSelectable }.map { StopTarget($0, detail: $0.tag.label) }
                + chat.hiddenTargets
            guard !targets.isEmpty else { continue }
            let bytes = chat.totalBytes > chat.leftoverBytes ? chat.totalBytes - chat.leftoverBytes : 0
            out.append(LeftBehindSession(key: key, pid: chat.pid, startSec: chat.startSec, kind: chat.kind, host: host,
                                         cwd: chat.cwd, folderName: chat.folderName, certainty: certainty,
                                         quietSeconds: Int(quiet), bytes: bytes, targets: targets))
        }
        return out.sorted { a, b in
            if a.host != b.host { return a.host < b.host }
            return (a.startSec, a.pid) < (b.startSec, b.pid)
        }
    }

    /// One group per editor, by name; each group's chats oldest first.
    public static func groups(_ sessions: [LeftBehindSession]) -> [LeftBehindGroup] {
        var byHost: [String: [LeftBehindSession]] = [:]
        for session in sessions { byHost[session.host, default: []].append(session) }
        return byHost.keys.sorted().map { host in
            let list = (byHost[host] ?? []).sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
            return LeftBehindGroup(host: host, sessions: list)
        }
    }

    /// The newest hook event of each session (keyed by `AgentSession.sessionKey`): an event whose pids are in the
    /// session's tree, or whose conversation id is the session's. Only events from after the session started count (an
    /// older one belongs to an earlier process in the same folder). Events without pids and with no known conversation
    /// are left out: for these rules "no event known" is the careful side (6 hours of quiet instead of 2).
    public static func lastEventTimes(sessions: [AgentSession], events: [SessionEvent]) -> [String: Date] {
        guard !events.isEmpty else { return [:] }
        var out: [String: Date] = [:]
        for session in sessions where session.kind == .claudeCode {
            let started = Date(timeIntervalSince1970: TimeInterval(session.startSec))
            var latest: Date?
            for event in events where event.time >= started {
                let byPid = !event.pids.isEmpty && session.treeContains(anyOf: event.pids)
                let byConversation = session.conversationId.map { !$0.isEmpty && $0 == event.sessionId } ?? false
                guard byPid || byConversation else { continue }
                if latest.map({ event.time > $0 }) ?? true { latest = event.time }
            }
            if let time = latest { out[session.sessionKey] = time }
        }
        return out
    }

    /// The editor and folder a chat belongs to, for "the most recently active chat of its folder".
    static func placeKey(_ session: AgentSession) -> String {
        (session.hostInfo?.name ?? "") + "\u{0}" + (session.cwd ?? "")
    }
}
