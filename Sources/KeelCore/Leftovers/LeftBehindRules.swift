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
//   - CERTAIN, quiet for 10 minutes, when
//       `.replaced`: another live chat of the same editor continues the same conversation
//         (`AgentSession.claudeSessionId`), the editor still holds it, and it started later. After an extension-host
//         restart the extension starts a new copy and the older one is left behind;
//       `.ownerGone`: the editor let go of it (`AgentSession.ownerGone`: parent pid 1, no terminal);
//       `.spareWorker`: the signature of a spare worker older extension builds started ahead of time and leaked
//         (`AgentSession.spareWorker`), with no hook event ever seen for it, and not the newest spare of its editor and
//         folder (the extension may still hand that one the next chat);
//   - LIKELY (`.likely`): the editor still holds it, it is 2 hours old, quiet for 2 hours, no hook event came for 2
//     hours (without its transcript: 6 hours of quiet when no hook event is known, because the folder is not connected
//     or Keel never saw one), and it is NOT the most recently active chat of its editor and folder. That one is
//     probably the tab that is open, so it is always kept.
// A terminal session, a session whose app is not known, and an agent app's session (Conductor, Superconductor) are
// never left behind: only an editor's chat panel is known to leak like this.
//
// How long a chat has been quiet. The quiet clocks start when Keel starts, so on their own a chat left behind hours
// before shows up only hours after a launch. When the chat's transcript is found (`TranscriptClock`: its modification
// time is the conversation's real last activity), quiet runs from the LATEST of: the process's start, its transcript's
// modification time, its last hook event, the hook's idle time and the last busy CPU reading Keel saw
// (`updateBusyMarks`). The two certain reasons whose transcript says nothing about this process (an older copy shares
// the newer copy's transcript; a spare worker has none) use the same evidence without the transcript. Every other chat
// keeps the quiet clock (`IdleReportRules.sessionIdleSeconds`).
//
// The result replaces the session's own lines: the Now tab folds them into one line per editor, the Memory tab moves
// them from "AI agents" to "Left running by agents" (one group per editor), and "Quiet for a while" leaves them out.
// Words are in LeftBehindText.swift.
import Foundation

/// How sure Keel is that nothing uses a chat any more.
public enum LeftBehindCertainty: String, Equatable {
    /// The editor let go of it (its parent is launchd): nothing can reach it.
    case ownerGone
    /// A newer live copy continues the same conversation: the editor talks to that one.
    case replaced
    /// A spare worker the extension started ahead of time and never used.
    case spareWorker
    /// The editor still holds it, but it did nothing for hours and a newer chat of the same folder exists.
    case likely

    /// True for the reasons Keel is sure about (everything but `.likely`).
    public var isCertain: Bool { self != .likely }

    /// The reason "Stop chats editors left behind" may act on alone: the editor let go, so nothing can reach the chat.
    /// An older copy (`.replaced`) waits for the person: the same chat can be open in two windows, and Keel cannot tell
    /// which copy is in use. A spare worker waits too: its signature comes from old public reports.
    public var stopsAutomatically: Bool { self == .ownerGone }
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
    /// A certain reason (another copy took over, the editor let go of it, a spare worker): quiet this long (10 minutes)
    /// is enough.
    public static let certainQuietSeconds: TimeInterval = 10 * 60
    /// The editor let go of it: quiet this long (10 minutes) is enough.
    public static let ownerGoneQuietSeconds: TimeInterval = certainQuietSeconds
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
    ///   (AppModel passes `IdleReportRules.sessionIdleSeconds` over the quiet clocks). nil always means "not judged".
    /// - lastEventAt: the time of the newest hook event of the session, nil when none is known (`lastEventTimes`).
    /// - held: keys of the sessions Keel holds (a limit pause, the memory pause, frozen commands). Never judged: a held
    ///   agent is quiet because Keel told it to wait.
    /// - withSubagents: keys of the sessions with a running subagent. Never judged.
    /// - transcriptModifiedAt: the modification time of the chat's transcript (`TranscriptClock`), nil when unknown.
    /// - lastBusyAt: the last time Keel saw the chat busy (`updateBusyMarks`), nil when never.
    public static func judge(sessions: [AgentSession], quietSeconds: (AgentSession) -> TimeInterval?,
                             lastEventAt: (AgentSession) -> Date?, now: Date, held: Set<String>,
                             withSubagents: Set<String> = [],
                             transcriptModifiedAt: (AgentSession) -> Date? = { _ in nil },
                             lastBusyAt: (AgentSession) -> Date? = { _ in nil }) -> [LeftBehindSession] {
        let chats = sessions.filter { $0.pid > 1 && isEditorChat($0) }
        guard !chats.isEmpty else { return [] }

        // Older copies of a conversation another live chat continues.
        let replaced = olderCopies(chats)
        // What is known about each chat: its last hook event, whether it is an unused spare worker, its transcript's
        // time, and how long it has been quiet (see the top of the file).
        var events: [String: Date] = [:]
        var spares = Set<String>()
        var withTranscript = Set<String>()
        var quietByKey: [String: TimeInterval] = [:]
        for chat in chats {
            let key = chat.sessionKey
            let event = lastEventAt(chat)
            if let event = event { events[key] = event }
            if isUnusedSpare(chat, lastEvent: event) { spares.insert(key) }
            guard let clockQuiet = quietSeconds(chat) else { continue }
            let evidenceOnly = replaced.contains(key) || spares.contains(key)
            let transcript = evidenceOnly ? nil : transcriptModifiedAt(chat)
            if transcript != nil { withTranscript.insert(key) }
            if evidenceOnly || transcript != nil {
                let since = lastActivity(chat, event: event, busy: lastBusyAt(chat), transcript: transcript)
                quietByKey[key] = max(0, now.timeIntervalSince(since))
            } else {
                quietByKey[key] = clockQuiet
            }
        }
        // The newest unused spare worker of each editor and folder that the editor still holds: kept.
        let keptSpares = newestByPlace(chats.filter { spares.contains($0.sessionKey) && !$0.ownerGone })

        // The most recently active chat of each editor and folder that the editor still holds: probably the open tab.
        // Its last activity: the newest of its start, its last hook event and the start of its quiet time; a chat that
        // is not idle (or has no quiet clock yet) counts as active now, so it is the one kept. Older copies and spare
        // workers are not tabs.
        var newest: [String: (key: String, at: Date, startSec: UInt64, pid: Int32)] = [:]
        for chat in chats where !chat.ownerGone {
            let key = chat.sessionKey
            if replaced.contains(key) || spares.contains(key) { continue }
            let place = placeKey(chat)
            var at = Date(timeIntervalSince1970: TimeInterval(chat.startSec))
            if let event = events[key], event > at { at = event }
            if let quiet = quietByKey[key] {
                let since = now.addingTimeInterval(-max(0, quiet))
                if since > at { at = since }
            } else {
                at = now
            }
            if let best = newest[place] {
                let isNewer = (at, chat.startSec, chat.pid) > (best.at, best.startSec, best.pid)
                if !isNewer { continue }
            }
            newest[place] = (key: key, at: at, startSec: chat.startSec, pid: chat.pid)
        }

        var out: [LeftBehindSession] = []
        for chat in chats {
            let key = chat.sessionKey
            guard chat.status == SessionStatus.idle, !held.contains(key), !withSubagents.contains(key),
                  let quiet = quietByKey[key], let host = chat.hostInfo?.name else { continue }
            let certainty: LeftBehindCertainty
            if replaced.contains(key) {
                guard quiet >= certainQuietSeconds else { continue }
                certainty = .replaced
            } else if chat.ownerGone {
                guard quiet >= ownerGoneQuietSeconds else { continue }
                certainty = .ownerGone
            } else if spares.contains(key) {
                guard !keptSpares.contains(key), quiet >= certainQuietSeconds else { continue }
                certainty = .spareWorker
            } else {
                let age = now.timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(chat.startSec)))
                guard age >= likelyMinAgeSeconds, quiet >= likelyQuietSeconds else { continue }
                if let event = events[key] {
                    guard now.timeIntervalSince(event) >= likelyEventSeconds else { continue }
                } else if !withTranscript.contains(key) {
                    // No hook event and no transcript: nothing but the CPU says it is unused, so wait longer.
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

    /// The keys of every editor chat but one of each conversation that two or more chats of the same editor continue
    /// (`AgentSession.claudeSessionId`, compared without case). The one kept is the newest (by start time, then pid)
    /// that the editor still holds: that is the copy the editor talks to. A newer copy the editor let go of (its window
    /// closed) never makes an older one it still holds a leftover; with no held copy at all, none is "replaced" (the
    /// ones the editor let go of are `.ownerGone`).
    static func olderCopies(_ chats: [AgentSession]) -> Set<String> {
        var byId: [String: [AgentSession]] = [:]
        for chat in chats {
            guard let id = chat.claudeSessionId, !id.isEmpty else { continue }
            byId[(chat.hostInfo?.name ?? "") + "\u{0}" + id.lowercased(), default: []].append(chat)
        }
        var out = Set<String>()
        for copies in byId.values where copies.count > 1 {
            let held = copies.filter { !$0.ownerGone }
            guard let kept = held.max(by: { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }) else { continue }
            for copy in copies where copy.sessionKey != kept.sessionKey { out.insert(copy.sessionKey) }
        }
        return out
    }

    /// A spare worker that, as far as Keel can tell, was never used: the signature, no conversation id, and no hook
    /// event ever seen for it (a used one would have sent some, in a connected folder).
    static func isUnusedSpare(_ chat: AgentSession, lastEvent: Date?) -> Bool {
        chat.spareWorker && chat.claudeSessionId == nil && lastEvent == nil && chat.statusSince == nil
    }

    /// The key of the newest session (start time, then pid) of each editor and folder.
    static func newestByPlace(_ chats: [AgentSession]) -> Set<String> {
        var best: [String: AgentSession] = [:]
        for chat in chats {
            let place = placeKey(chat)
            if let current = best[place], (current.startSec, current.pid) >= (chat.startSec, chat.pid) { continue }
            best[place] = chat
        }
        return Set(best.values.map { $0.sessionKey })
    }

    /// The latest sign of life Keel knows of: the process's start, its last hook event, the hook's idle time, the last
    /// busy CPU reading and (when given) its transcript's modification time.
    static func lastActivity(_ chat: AgentSession, event: Date?, busy: Date?, transcript: Date?) -> Date {
        var at = Date(timeIntervalSince1970: TimeInterval(chat.startSec))
        for case let date? in [event, chat.statusSince, busy, transcript] where date > at { at = date }
        return at
    }

    /// The editor chats' busy marks for the next tick: `now` for a chat that uses CPU (`IdleReportRules.isBusy`) or is
    /// not Idle, the earlier mark otherwise. Only editor chats are kept, and only live ones. Unlike the quiet clock, a
    /// chat Keel never saw busy has no mark: the time Keel started is no sign of life.
    public static func updateBusyMarks(previous: [String: Date], sessions: [AgentSession],
                                       now: Date) -> [String: Date] {
        var next: [String: Date] = [:]
        for session in sessions where isEditorChat(session) {
            let key = session.sessionKey
            if IdleReportRules.isBusy(session) || session.status != SessionStatus.idle {
                next[key] = now
            } else if let last = previous[key] {
                next[key] = last
            }
        }
        return next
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
