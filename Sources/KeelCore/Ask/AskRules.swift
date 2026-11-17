// AskRules.swift
// Layer: KeelCore / Ask / rules (pure: no files, no clock, no processes; pass `now` and `pidAlive` in).
// Everything Keel decides about permission requests:
//   - reading one request file (tolerant: a file Keel cannot understand is simply not a request);
//   - which requests are still live (not older than their wait cap, the agent still running);
//   - which running session a request belongs to, and the folder name to show;
//   - how an unanswered request ended (the person answered in the terminal, or it timed out);
//   - what the notification says and which buttons it gets;
//   - whether the plain "needs you" notification of a session is left out because Keel asks instead.
// The request file is written by `keel-ask.sh`:
//   {"t": <unix seconds>, "id": "<hex>", "tool": "claude"|"codex", "pid": <parent>, "gpid": <grandparent>,
//    "cap": <seconds>, "payload": <the agent's hook JSON, as it came on stdin>}
import Foundation

public enum AskRules {

    /// The longest a request is waited for when the file does not say (and the script's default).
    public static let defaultCapSeconds = 120
    /// The script's own limits (`keel-ask.sh` clamps its third argument to 1 ... 540).
    public static let capRange = 1...540
    /// A request older than its cap plus this many seconds is gone for sure (the script ended or was killed).
    public static let graceSeconds: TimeInterval = 5
    /// An answer file nobody picked up is removed after this many seconds.
    public static let answerLifetimeSeconds: TimeInterval = 60
    /// The heartbeat is fresh for this many seconds (the script uses the same number: `keel-ask.sh`).
    public static let heartbeatFreshSeconds = 45

    // MARK: - Ids

    /// A request id is what the script made: 1 to 40 characters of 0-9 and a-f. Anything else is never turned into a
    /// path, so a file name can never point outside the ask folder.
    public static func isValidId(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 40 else { return false }
        return id.unicodeScalars.allSatisfy { ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x61 && $0.value <= 0x66) }
    }

    // MARK: - Reading a request

    /// The request in a file, or nil when it is not one (not JSON, no tool name, a question, an unknown agent).
    /// - fileId: the file's name without ".json"; it is the id (the "id" inside the file is not trusted).
    /// - now: used only when the file has no "t".
    public static func parse(data: Data, fileId: String, now: Date) -> AskRequest? {
        guard isValidId(fileId), let root = ClaudeStatusParser.jsonObject(data) else { return nil }
        guard let tool = (root["tool"] as? String).flatMap({ AskAgent(rawValue: $0) }) else { return nil }
        guard let payload = root["payload"] as? [String: Any] else { return nil }
        // A payload that names another event is not a permission request.
        if let event = payload["hook_event_name"] as? String, !event.isEmpty, event != "PermissionRequest" { return nil }
        guard let toolName = payload["tool_name"] as? String, !toolName.isEmpty else { return nil }
        // Answering a question the agent asks is not supported: it is never offered.
        if toolName == "AskUserQuestion" { return nil }
        let input = (payload["tool_input"] as? [String: Any]) ?? [:]
        let cwd = (payload["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let time: Date
        if let t = ClaudeStatusParser.number(root["t"]), let plausible = ClaudeStatusParser.plausibleDate(Date(timeIntervalSince1970: t)) {
            time = plausible
        } else {
            time = now
        }
        var cap = defaultCapSeconds
        if let n = ClaudeStatusParser.number(root["cap"]), n >= Double(capRange.lowerBound), n <= Double(capRange.upperBound) {
            cap = Int(n)
        }
        return AskRequest(id: fileId, agent: tool, sessionId: (payload["session_id"] as? String) ?? "", cwd: cwd,
                          toolName: toolName,
                          summary: AskSummariser.summary(toolName: toolName, toolInput: input, cwd: cwd),
                          pids: HookEventParser.scriptPids(root), time: time, capSeconds: cap)
    }

    // MARK: - Which requests are live

    /// True while the request can still be answered: not older than its cap (plus a short grace), not from the
    /// future by more than a minute (a clock that moved), and at least one of its pids still runs (a request with no
    /// pid is judged by its age alone).
    public static func isLive(_ request: AskRequest, now: Date, pidAlive: (Int32) -> Bool) -> Bool {
        let age = now.timeIntervalSince(request.time)
        if age > Double(request.capSeconds) + graceSeconds || age < -60 { return false }
        if request.pids.isEmpty { return true }
        return request.pids.contains(where: pidAlive)
    }

    /// The live requests, oldest first (ties by id), so rows keep their place between refreshes.
    public static func live(_ requests: [AskRequest], now: Date, pidAlive: (Int32) -> Bool) -> [AskRequest] {
        requests.filter { isLive($0, now: now, pidAlive: pidAlive) }.sorted { ($0.time, $0.id) < ($1.time, $1.id) }
    }

    // MARK: - Which session

    /// The session a request belongs to: the one whose process tree holds one of the request's pids; failing
    /// that the Claude Code session whose conversation id is the request's session id (Claude's status line
    /// records it); failing that, the only session of that agent in the request's working folder. nil when none.
    public static func match(_ request: AskRequest, sessions: [AgentSession]) -> AgentSession? {
        let kind: ProcKind = request.agent == .claude ? .claudeCode : .codex
        let candidates = sessions.filter { $0.kind == kind }
        if !request.pids.isEmpty {
            let byPid = candidates.first { session in
                let tree = Set(session.members.map { $0.pid } + [session.pid] + session.agentPids)
                return request.pids.contains(where: { tree.contains($0) })
            }
            if let found = byPid { return found }
        }
        if !request.sessionId.isEmpty,
           let byId = candidates.first(where: { ($0.conversationId ?? "").lowercased() == request.sessionId.lowercased() }) {
            return byId
        }
        if let cwd = request.cwd {
            let sameFolder = candidates.filter { $0.cwd == cwd }
            if sameFolder.count == 1 { return sameFolder[0] }
        }
        return nil
    }

    /// The requests joined with their sessions. The folder is the session's folder name, else the last part of the
    /// request's working folder, else the agent's name.
    public static func pending(_ requests: [AskRequest], sessions: [AgentSession]) -> [AskPending] {
        requests.map { request in
            let session = match(request, sessions: sessions)
            var folder = ""
            if let found = session, let cwd = found.cwd, !cwd.isEmpty, cwd != "/" {
                folder = found.folderName
            } else if let cwd = request.cwd, !cwd.isEmpty, cwd != "/" {
                folder = URL(fileURLWithPath: cwd).lastPathComponent
            }
            if folder.isEmpty { folder = request.agent.label }
            return AskPending(request: request, sessionPid: session?.pid, folder: folder)
        }
    }

    // MARK: - How an unanswered request ended

    /// What a request that vanished without Keel's answer is called in the stats: `timeout` when it lasted about
    /// its whole cap (the script gave up), otherwise `terminal` (it was answered in the terminal, or the agent
    /// ended). An approximation: Keel cannot see which.
    public static func vanishedOutcome(_ request: AskRequest, now: Date) -> AnalyticsAskAnswer {
        now.timeIntervalSince(request.time) >= Double(request.capSeconds) - 3 ? .timeout : .terminal
    }

    // MARK: - Notifications

    /// The id of a request's notification, "ask:<id>".
    public static let notificationPrefix = "ask:"
    public static func notificationId(for requestId: String) -> String { notificationPrefix + requestId }

    /// The request id inside a notification id, or nil when it is not an ask notification.
    public static func requestId(fromNotificationId id: String) -> String? {
        guard id.hasPrefix(notificationPrefix) else { return nil }
        let rest = String(id.dropFirst(notificationPrefix.count))
        return isValidId(rest) ? rest : nil
    }

    /// The answer as the stats name it.
    public static func analyticsAnswer(_ answer: AskAnswer) -> AnalyticsAskAnswer {
        switch answer {
        case .allow: return .allow
        case .deny: return .deny
        case .terminal: return .terminal
        }
    }

    public struct Notice: Equatable {
        public var id: String
        public var title: String
        public var body: String
        /// True when the notification may carry Allow (and Deny); false: Deny only, and the body opens the panel.
        public var canAllow: Bool
    }

    /// The notification of a new request: "Claude Code in api wants to run" over the command. Allow is offered only
    /// when the whole summary is in the body (`AskSummary.fitsNotification`).
    public static func notice(for pending: AskPending) -> Notice {
        let summary = pending.request.summary
        let body: String
        if summary.detail.isEmpty {
            body = AskText.reviewHint
        } else if summary.fitsNotification {
            body = summary.detail
        } else {
            // Too long, or several lines: the start of it, and the way to read it all.
            let first = summary.detail.components(separatedBy: "\n").first ?? summary.detail
            let cut = first.count > 100 ? String(first.prefix(100)) + "\u{2026}" : first
            body = cut + "\n" + AskText.reviewHint
        }
        return Notice(id: notificationId(for: pending.id),
                      title: "\(pending.agentLabel) in \(pending.folder) \(summary.action)",
                      body: body, canAllow: summary.fitsNotification)
    }

    /// True when the plain "needs you" notification of this session is left out: Keel is asking about it instead
    /// (the setting is on and a request belongs to the session). Never for a question the agent asks
    /// (`isQuestion`): Keel never shows those as a request, so its own banner is the only one there is.
    public static func suppressesNeedsYou(sessionPid: Int32, settingOn: Bool, pending: [AskPending],
                                          isQuestion: Bool = false) -> Bool {
        !isQuestion && settingOn && pending.contains { $0.sessionPid == sessionPid }
    }

    /// A "needs you" banner that was held back because Keel was asking about the session itself goes out later
    /// when the same prompt still waits (`currentKey` is the held one), Keel's request for the session ran out
    /// its whole wait without an answer (`released`: the script gave up, so the agent asks in its terminal and
    /// Keel's own banner is gone), and no other request of the session is waiting (`stillAsking`). A request
    /// answered in Keel, or in the terminal, never releases it.
    public static func sendsHeldNeedsYou(heldKey: String, currentKey: String?, released: Bool,
                                         stillAsking: Bool) -> Bool {
        currentKey == heldKey && released && !stillAsking
    }
}
