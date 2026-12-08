// IdleReportRules.swift
// Layer: KeelCore / Leftovers / rules (pure: values in, values out; no clock, no IO).
// The rules behind "Quiet for a while" (idle in code): things that are not leftovers (their parent is alive and
// somebody may still want them) but have done nothing for the user's idle threshold and hold a lot
// of memory. A leftover is "idle AND abandoned"; this list is "idle, not abandoned".
//
// A thing is listed when ALL of these hold:
//   - it is not a leftover, not guarded (tmux / screen / zellij, supervisors, macOS, Keel) and not
//     inside an agent session (a session counts its whole tree itself);
//   - it has been idle for the idle threshold (30 / 60 / 120 minutes). For a process that comes
//     from the leftover engine's clocks (CPU time did not change, and a server had no client). For
//     an agent session: its tree's CPU stayed quiet AND, with Connect Claude Code, its status is
//     Idle and has been since the threshold (the hook event's time);
//   - its memory, including everything it started, is at least 200 MB.
// Docker containers are only counted in the summary (they are stopped from their own section).
//
// The list is ordered by kind, then name, then pid. Never by size or idle time: those change every
// refresh and made rows swap places.
//
// Notification bookkeeping (each item announced once, one batched notice, a 6 hour pause) is here
// too, as plain functions, so it can be tested without a clock.
import Foundation

public enum IdleReportRules {
    /// Smaller things are not worth a line (200 MB).
    public static let minimumBytes: UInt64 = 200 * 1024 * 1024
    /// After one idle notification, the next waits at least this long (6 hours).
    public static let noticeCooldown: TimeInterval = 6 * 3600
    /// A session whose own work (the agent and its young helpers) uses more CPU than this (percent
    /// of one core) is not quiet.
    public static let busyPercent: Double = 1
    /// Helpers and servers older than 30 minutes are not "work" CPU. They only keep a session off the
    /// list when together they use more than this: a long build or a training run is use, a language
    /// server that ticks at 1 to 3 % is not.
    public static let oldHelperBusyPercent: Double = 10

    private static let multiplexerHosts: Set<String> = ["tmux", "screen", "zellij"]

    // MARK: - Agent sessions: the quiet clock

    /// For every live session, since when it has been quiet: its work CPU under `busyPercent` and its
    /// older helpers under `oldHelperBusyPercent` together. A busy reading moves the clock to `now`.
    /// The first time a session is seen the clock starts at the moment a hook said it was idle (so a
    /// session that had been idle for hours before Keel started is not forgotten), or at `now`.
    /// Sessions that are gone are dropped.
    public static func updateQuietClocks(previous: [String: Date], sessions: [AgentSession],
                                         now: Date) -> [String: Date] {
        var next: [String: Date] = [:]
        for session in sessions {
            let key = SessionActivity.key(pid: session.pid, startSec: session.startSec)
            if isBusy(session) {
                next[key] = now
            } else if let last = previous[key] {
                next[key] = last
            } else {
                var seed = now
                if session.status == SessionStatus.idle, let since = session.statusSince {
                    let started = Date(timeIntervalSince1970: TimeInterval(session.startSec))
                    seed = min(now, max(since, started))
                }
                next[key] = seed
            }
        }
        return next
    }

    /// Work CPU above 1 %, or helpers older than 30 minutes (`turnCpuPercent` minus `workCpuPercent`)
    /// above 10 %.
    static func isBusy(_ session: AgentSession) -> Bool {
        session.workCpuPercent > busyPercent
            || (session.turnCpuPercent - session.workCpuPercent) > oldHelperBusyPercent
    }

    /// How long a session has been idle, or nil when it is not idle at all (working, waiting for
    /// the user, or no clock yet). The later of the CPU clock and the hook's idle time.
    public static func sessionIdleSeconds(_ session: AgentSession, clock: Date?, now: Date) -> Int? {
        guard session.status == SessionStatus.idle, let clock = clock else { return nil }
        var since = clock
        if let statusSince = session.statusSince { since = max(since, statusSince) }
        return max(0, Int(now.timeIntervalSince(since)))
    }

    // MARK: - The list

    /// - sessions: from the tick, with status filled in.
    /// - quietClocks: from `updateQuietClocks`.
    /// - quiet: the leftover engine's quiet processes.
    /// - excluding: session keys (`AgentSession.sessionKey`) listed elsewhere: the editor chats left behind
    ///   (LeftBehindRules) have one group per editor, so they are not listed here one by one as well.
    public static func items(sessions: [AgentSession], quietClocks: [String: Date], quiet: [QuietProcess],
                             thresholdSeconds: TimeInterval, now: Date, excluding: Set<String> = []) -> [IdleItem] {
        var out: [IdleItem] = []

        for session in sessions where session.pid > 1 {
            let key = SessionActivity.key(pid: session.pid, startSec: session.startSec)
            if excluding.contains(key) { continue }
            guard let idle = sessionIdleSeconds(session, clock: quietClocks[key], now: now),
                  TimeInterval(idle) >= thresholdSeconds else { continue }
            if let host = session.host, multiplexerHosts.contains(host.lowercased()) { continue }
            // Leftovers inside the tree are shown as leftovers, so they are not counted again.
            let bytes = session.totalBytes > session.leftoverBytes ? session.totalBytes - session.leftoverBytes : 0
            guard bytes >= minimumBytes else { continue }
            let selectable = session.members.filter { $0.isSelectable }
            let targets = selectable.map { StopTarget($0, detail: $0.tag.label) } + session.hiddenTargets
            var place = session.kind.label
            if let host = session.host { place += " · " + host }
            out.append(IdleItem(id: "session:\(session.pid):\(session.startSec)", pid: session.pid,
                                startSec: session.startSec, kind: .session, name: session.folderName,
                                place: place, idleSeconds: idle, bytes: bytes, targets: targets,
                                note: sessionNote(session)))
        }

        for process in quiet where process.pid > 1 {
            guard TimeInterval(process.idleSeconds) >= thresholdSeconds,
                  process.treeBytes >= minimumBytes else { continue }
            var name = process.displayName
            if let port = process.port { name += " :\(port)" }
            out.append(IdleItem(id: "proc:\(process.pid):\(process.startSec)", pid: process.pid,
                                startSec: process.startSec, kind: process.kind, name: name,
                                place: process.origin, idleSeconds: process.idleSeconds,
                                bytes: process.treeBytes, targets: process.targets, note: nil))
        }

        return out.sorted { a, b in
            if a.kind.order != b.kind.order { return a.kind.order < b.kind.order }
            let na = a.name.lowercased()
            let nb = b.name.lowercased()
            if na != nb { return na < nb }
            return a.pid < b.pid
        }
    }

    /// The line on the confirm card for a session: it ends, and how to pick the conversation up.
    public static func sessionNote(_ session: AgentSession) -> String {
        var line = "This ends the \(session.kind.label) session in \(session.folderName)."
        switch session.kind {
        case .claudeCode: line += " You can resume it later with claude --continue."
        case .codex: line += " You can resume it later with codex resume."
        case .gemini, .opencode, .mcp, .codexAppServer, .other: break
        }
        return line
    }

    // MARK: - Summary for the Now tab

    /// Docker readings older than this are not counted (the tab is only read while it is open).
    public static let dockerFreshSeconds: TimeInterval = 600

    /// The count and memory of everything idle: the list plus idle Docker containers.
    public static func summary(items: [IdleItem], docker: DockerSnapshot?, now: Date) -> IdleSummary {
        var containerCount = 0
        var containerBytes: UInt64 = 0
        if let snapshot = docker, now.timeIntervalSince(snapshot.fetchedAt) <= dockerFreshSeconds {
            for container in snapshot.containers where container.isIdle {
                let bytes = container.memoryBytes ?? 0
                if bytes >= minimumBytes {
                    containerCount += 1
                    containerBytes += bytes
                }
            }
        }
        let bytes = items.reduce(UInt64(0)) { $0 + $1.bytes } + containerBytes
        return IdleSummary(count: items.count + containerCount, bytes: bytes,
                           containerCount: containerCount, containerBytes: containerBytes)
    }

    // MARK: - Words

    /// "30 min", "1 h", "2 h": for the Now tab line.
    public static func thresholdShort(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(max(minutes, 1)) min" }
        return "\(minutes / 60) h"
    }

    /// "30 minutes", "an hour", "2 hours": for the notification.
    public static func thresholdLong(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(max(minutes, 1)) minutes" }
        let hours = minutes / 60
        return hours == 1 ? "an hour" : "\(hours) hours"
    }

    /// "quiet 45 min", "quiet 3 h", "quiet 2 d" (a process nobody uses is quiet; only an agent session is idle).
    public static func idleText(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 3_600 { return "quiet \(max(total / 60, 1)) min" }
        if total < 86_400 { return "quiet \(total / 3_600) h" }
        return "quiet \(total / 86_400) d"
    }

    /// "2.4 GB · 3 things quiet for over 1 h" (the amount leads), or nil when nothing is quiet.
    public static func summaryLine(_ summary: IdleSummary, thresholdSeconds: TimeInterval) -> String? {
        guard summary.count > 0 else { return nil }
        let noun = summary.count == 1 ? "thing" : "things"
        return "\(Fmt.bytes(summary.bytes)) \u{00B7} \(summary.count) \(noun) quiet for over \(thresholdShort(thresholdSeconds))"
    }

    // MARK: - Notification

    /// The one batched notification, or nil. Items never announced before are "new"; they are
    /// announced together, unless the last notice was less than `noticeCooldown` ago (they wait for
    /// the next chance and stay new).
    public static func notice(items: [IdleItem], notified: [String: Date], lastNotice: Date?,
                              thresholdSeconds: TimeInterval, now: Date) -> IdleNotice? {
        let fresh = items.filter { notified[$0.id] == nil }
        guard !fresh.isEmpty else { return nil }
        if let last = lastNotice, now.timeIntervalSince(last) < noticeCooldown { return nil }
        let bytes = fresh.reduce(UInt64(0)) { $0 + $1.bytes }
        let count = fresh.count
        let noun = count == 1 ? "process" : "processes"
        let verb = count == 1 ? "is" : "are"
        let body = "\(count) \(noun) quiet for over \(thresholdLong(thresholdSeconds)) \(verb) using \(Fmt.bytes(bytes))"
        return IdleNotice(title: "Quiet for a while", body: body, itemIds: fresh.map { $0.id })
    }

    /// How long an announced id is remembered after the item left the list. A process that went
    /// busy for a moment and is idle again must not be announced a second time.
    public static let notifiedMemory: TimeInterval = 7 * 24 * 3600

    /// The announced ids after a notice was sent (and old ones forgotten, see `prune`).
    public static func markNotified(_ notified: [String: Date], itemIds: [String], items: [IdleItem],
                                    now: Date) -> [String: Date] {
        var next = notified
        for id in itemIds { next[id] = now }
        return prune(next, items: items, now: now)
    }

    /// Keeps the ids of items that are still listed, and the ones announced less than a week ago, so
    /// the map stays small. Call every tick, even when nothing is sent.
    public static func prune(_ notified: [String: Date], items: [IdleItem], now: Date) -> [String: Date] {
        if notified.isEmpty { return notified }
        let live = Set(items.map { $0.id })
        return notified.filter { live.contains($0.key) || now.timeIntervalSince($0.value) < notifiedMemory }
    }
}
