// CodexThreadMatcher.swift
// Layer: KeelCore / Codex / rules (pure).
// Which conversation (rollout file) belongs to which terminal Codex session, when the work is done by
// the Codex background service.
//
// Why this is needed: a plain terminal `codex` connects to the shared background service
// (`codex app-server --listen unix://`). The service runs the thread, holds the rollout file open
// and starts the commands; the terminal process holds no rollout and starts nothing. So the file
// cannot be found by asking the session which files it has open. It is found by asking the SERVICE
// which rollouts it has open (CodexServiceIndex), and then deciding which of them is whose.
//
// The ways to decide, from most to least certain (the first that applies wins, for each session):
//   1. kept     the session already had a conversation and the service still holds it open;
//   2. /new     the session is the only one of this service in its folder and a newer conversation
//               appeared there: the session moved on. With two sessions in one folder nobody can say
//               who typed /new, so the sessions keep the conversation they had;
//   3. exact    `codex resume <id>` / `codex fork <id>` names the conversation;
//   4. anchored the conversation was created within 5 seconds before to 300 seconds after the session
//               started, in the session's folder (Codex starts a conversation right after launch);
//   5. guessed  one session without a conversation and one unclaimed conversation in a folder, written
//               to since the session started (a conversation picked from the resume list).
// Every conversation goes to at most one session. A conversation the service holds for a sub-agent, or
// one that another session holds in its own process (Codex without the service), is never offered.
// How sure the match is stays with the assignment: the rules treat a guess as "cannot tell".
import Foundation

/// How sure a match between a session and a conversation is.
public enum CodexMatchConfidence: Int, Equatable {
    case guessed = 0
    case anchored = 1
    case exact = 2
}

/// A terminal Codex session that waits for a conversation.
public struct CodexClient: Equatable {
    public var key: ProcKey
    public var cwd: String?
    /// The thread id of `codex resume <id>` / `codex fork <id>`, or nil.
    public var resumeId: String?

    public init(key: ProcKey, cwd: String?, resumeId: String? = nil) {
        self.key = key
        self.cwd = cwd
        self.resumeId = resumeId
    }
}

/// One conversation the service holds open.
public struct CodexThreadFile: Equatable {
    public var path: String
    public var threadId: String
    public var cwd: String?
    public var startedAt: Date
    /// When the file last changed, as of the last look at the service.
    public var modified: Date
    public var isSubAgent: Bool
    public var forkedFrom: String?

    public init(path: String, threadId: String, cwd: String?, startedAt: Date, modified: Date,
                isSubAgent: Bool = false, forkedFrom: String? = nil) {
        self.path = path
        self.threadId = threadId
        self.cwd = cwd
        self.startedAt = startedAt
        self.modified = modified
        self.isSubAgent = isSubAgent
        self.forkedFrom = forkedFrom
    }
}

/// The conversation a session was matched to.
public struct CodexAssignment: Equatable {
    public var path: String
    public var threadId: String
    public var confidence: CodexMatchConfidence

    public init(path: String, threadId: String, confidence: CodexMatchConfidence) {
        self.path = path
        self.threadId = threadId
        self.confidence = confidence
    }
}

public enum CodexThreadMatcher {
    /// A conversation counts as the session's startup conversation when it was created from this
    /// long before the session started ...
    public static let anchorBeforeSeconds: TimeInterval = 5
    /// ... to this long after.
    public static let anchorAfterSeconds: TimeInterval = 300

    /// - clients: the terminal sessions of ONE service (same CODEX_HOME), in any order.
    /// - threads: what that service holds open.
    /// - previous: last tick's result, for the "kept" and "/new" rules.
    /// - claimed: rollout paths another process holds open itself (Codex without the service).
    /// - Returns: the matches; a session without one is not in the map.
    public static func match(clients: [CodexClient], threads: [CodexThreadFile],
                             previous: [ProcKey: CodexAssignment], claimed: Set<String>) -> [ProcKey: CodexAssignment] {
        let usable = threads.filter { !$0.isSubAgent && !claimed.contains($0.path) }
            .sorted { ($0.startedAt, $0.path) < ($1.startedAt, $1.path) }
        let ordered = clients.sorted { ($0.key.startSec, $0.key.pid) < ($1.key.startSec, $1.key.pid) }

        var result: [ProcKey: CodexAssignment] = [:]
        var used = Set<String>()

        func assign(_ client: CodexClient, _ thread: CodexThreadFile, _ confidence: CodexMatchConfidence) {
            result[client.key] = CodexAssignment(path: thread.path, threadId: thread.threadId, confidence: confidence)
            used.insert(thread.path)
        }

        // 1. Kept: the conversation the session had, while the service still holds it open.
        var current: [ProcKey: CodexThreadFile] = [:]
        for client in ordered {
            guard let before = previous[client.key],
                  let thread = usable.first(where: { $0.path == before.path }),
                  !used.contains(thread.path) else { continue }
            assign(client, thread, before.confidence)
            current[client.key] = thread
        }

        // 2. /new: the only session of this service in a folder follows a newer conversation there.
        for client in ordered {
            guard let thread = current[client.key], let before = previous[client.key] else { continue }
            let peers = ordered.filter { sameFolder($0.cwd, client.cwd) }
            guard peers.count == 1 else { continue }
            let newer = usable.filter { candidate in
                !used.contains(candidate.path) && sameFolder(candidate.cwd, client.cwd)
                    && candidate.startedAt > thread.startedAt
            }
            if let next = newer.max(by: { ($0.startedAt, $0.path) < ($1.startedAt, $1.path) }) {
                used.remove(thread.path)
                assign(client, next, before.confidence)
            }
        }

        // 3. Exact: `codex resume <id>` names the conversation; `codex fork <id>` names its parent.
        for client in ordered where result[client.key] == nil {
            guard let wanted = client.resumeId?.lowercased(), !wanted.isEmpty else { continue }
            let free = usable.filter { !used.contains($0.path) }
            if let same = free.first(where: { $0.threadId.lowercased() == wanted }) {
                assign(client, same, .exact)
                continue
            }
            let earliest = startDate(client).addingTimeInterval(-anchorBeforeSeconds)
            let forks = free.filter { $0.forkedFrom?.lowercased() == wanted && $0.startedAt >= earliest }
            if let fork = forks.max(by: { ($0.startedAt, $0.path) < ($1.startedAt, $1.path) }) {
                assign(client, fork, .exact)
            }
        }

        // 4. Anchored: created right after the session started, in its folder. The closest pairs first.
        var pairs: [(client: CodexClient, thread: CodexThreadFile, gap: TimeInterval)] = []
        for client in ordered where result[client.key] == nil {
            let start = startDate(client)
            for thread in usable where !used.contains(thread.path) && sameFolder(thread.cwd, client.cwd) {
                let gap = thread.startedAt.timeIntervalSince(start)
                if gap >= -anchorBeforeSeconds && gap <= anchorAfterSeconds {
                    pairs.append((client: client, thread: thread, gap: abs(gap)))
                }
            }
        }
        pairs.sort { a, b in
            if a.gap != b.gap { return a.gap < b.gap }
            if a.client.key.pid != b.client.key.pid { return a.client.key.pid < b.client.key.pid }
            return a.thread.path < b.thread.path
        }
        for pair in pairs where result[pair.client.key] == nil && !used.contains(pair.thread.path) {
            assign(pair.client, pair.thread, .anchored)
        }

        // 5. Guessed: one waiting session and one unclaimed conversation in a folder, written to since
        //    the session started (a conversation picked from the resume list is older than the session).
        let waiting = ordered.filter { result[$0.key] == nil }
        for client in waiting {
            guard client.cwd != nil else { continue }
            guard waiting.filter({ sameFolder($0.cwd, client.cwd) }).count == 1 else { continue }
            let start = startDate(client)
            let candidates = usable.filter { thread in
                !used.contains(thread.path) && sameFolder(thread.cwd, client.cwd) && thread.modified >= start
            }
            if candidates.count == 1, let only = candidates.first {
                assign(client, only, .guessed)
            }
        }
        return result
    }

    // MARK: - Helpers

    private static func startDate(_ client: CodexClient) -> Date {
        Date(timeIntervalSince1970: TimeInterval(client.key.startSec))
    }

    /// Two folder paths are the same folder: trailing slashes and macOS's /private prefix do not count.
    static func sameFolder(_ a: String?, _ b: String?) -> Bool {
        guard let left = a, let right = b else { return false }
        return normalized(left) == normalized(right)
    }

    private static func normalized(_ path: String) -> String {
        var text = path
        while text.count > 1 && text.hasSuffix("/") { text.removeLast() }
        if text.hasPrefix("/private/") { text = String(text.dropFirst("/private".count)) }
        return text
    }
}
