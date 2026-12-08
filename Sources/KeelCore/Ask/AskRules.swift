// AskRules.swift
// Layer: KeelCore / Ask / rules (pure: no files, no clock, no processes; pass `now` and `pidAlive` in).
// Everything Keel decides about permission requests:
//   - reading one request file (tolerant: a file Keel cannot understand is simply not a request);
//   - which requests are still live (not older than their wait cap, the agent still running);
//   - which running session a request belongs to, and the folder name to show;
//   - how an unanswered request ended (the person answered in the terminal, or it timed out);
//   - whether Allow may be offered at all (only for what Keel can show whole: a shell command or a web search, not
//     cut, not more lines than it shows, no hidden characters; never a file edit, a web fetch or a tool whose input
//     Keel does not show), and what the notification says and which buttons it gets;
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
        if !request.pids.isEmpty, let found = candidates.first(where: { $0.treeContains(anyOf: request.pids) }) {
            return found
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

    /// True when a Claude Code request was answered somewhere else (in the terminal, in Cursor's panel): its session's
    /// turn ended after the request was made (a Stop event sets Idle with that event's time). The hook keeps running
    /// until its own wait ends, so without this Keel would show a decided request, with Allow, for up to two minutes.
    /// Never for Codex: there the request holds Codex's own prompt back, so it is the only place to answer.
    public static func answeredElsewhere(_ item: AskPending, sessions: [AgentSession]) -> Bool {
        guard item.request.agent == .claude, let pid = item.sessionPid,
              let session = sessions.first(where: { $0.pid == pid }),
              session.status == .idle, let since = session.statusSince else { return false }
        return since > item.request.time.addingTimeInterval(1)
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

    // MARK: - May Allow be offered?

    /// The most lines of a command the panel shows with Allow (it shows them all then, unclipped). A command with more
    /// lines could push a part out of sight, so it is treated as cut.
    public static let maxLinesInKeel = 8

    /// How much of a request's shown detail is really on screen, judged from the text alone (the Now row has only
    /// that): a hidden-character marker ("<U+202E>") means hidden; an ending ellipsis (a command cut at 300
    /// characters) or more than `maxLinesInKeel` lines means cut. Text that only looks like a marker or ends in
    /// an ellipsis of its own counts too: Allow is then not offered, which is the safe side.
    public static func visibility(detail: String) -> AskVisibility {
        if AskSummariser.containsMarker(detail) { return .hidden }
        if detail.hasSuffix(AskSummariser.ellipsis) { return .cut }
        if detail.components(separatedBy: "\n").count > maxLinesInKeel { return .cut }
        return .whole
    }

    /// The same for a summary: what the summariser knows (it cut the text, found hidden characters, perhaps past
    /// the cut, or shows only part of the request) and what the text shows. Never `whole` when
    /// `visibility(detail:)` is not. The row of a request uses this one: the text alone cannot tell a file edit
    /// (`partial`) from a command.
    public static func visibility(of summary: AskSummary) -> AskVisibility {
        if summary.hiddenCharacters { return .hidden }
        if summary.cut { return .cut }
        let shown = visibility(detail: summary.detail)
        if shown != .whole { return shown }
        return summary.partial ? .partial : .whole
    }

    /// True when Keel may offer Allow for this request at all (the panel, and the notification when it also fits
    /// there): everything it would allow is on screen. Otherwise only Deny and "Answer in terminal". Keel never
    /// answers by itself either way.
    public static func canAllowInKeel(summary: AskSummary) -> Bool {
        summary.kind != .question && visibility(of: summary) == .whole
    }

    /// True when Allow may be given from this place: `canAllowInKeel`, and from a notification only when the
    /// whole summary is in its body (`AskSummary.fitsNotification`). `answerAsk` checks this before it writes Allow.
    public static func mayAllow(summary: AskSummary, fromNotification: Bool) -> Bool {
        canAllowInKeel(summary: summary) && (!fromNotification || summary.fitsNotification)
    }

    /// The line under a request Keel cannot show whole, which says why there is no Allow; nil for `whole`.
    /// - isCommand: a shell command (the words say "command"; otherwise "request").
    public static func caption(for visibility: AskVisibility, isCommand: Bool) -> String? {
        switch visibility {
        case .whole: return nil
        case .cut: return isCommand ? AskText.cutCaption : AskText.cutCaptionRequest
        case .hidden: return isCommand ? AskText.hiddenCaption : AskText.hiddenCaptionRequest
        case .partial: return AskText.partialCaption
        }
    }

    /// The same line for a summary, worded for its kind when Keel shows only part of it ("Keel shows the file, not
    /// the change ..."); nil when Allow is offered.
    public static func caption(for summary: AskSummary) -> String? {
        let shown = visibility(of: summary)
        guard shown == .partial else { return caption(for: shown, isCommand: summary.kind == .run) }
        switch summary.kind {
        case .edit: return AskText.partialCaptionEdit
        case .web: return AskText.partialCaptionFetch
        case .mcp, .other: return AskText.partialCaptionTool
        case .run, .question: return AskText.partialCaption
        }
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
    /// when the whole summary is in the body (`AskSummary.fitsNotification`) and Keel can show all of it
    /// (`mayAllow`). A request Keel cannot show whole (cut, too many lines, hidden characters) gets the reason and
    /// the way out (the terminal) instead of "Review it in Keel"; so does one Keel shows only part of (a file edit,
    /// a web fetch, a tool's input).
    public static func notice(for pending: AskPending) -> Notice {
        let summary = pending.request.summary
        let canAllow = mayAllow(summary: summary, fromNotification: true)
        let body: String
        if summary.detail.isEmpty {
            body = canAllowInKeel(summary: summary) ? AskText.reviewHint : (caption(for: summary) ?? AskText.reviewHint)
        } else if canAllow {
            body = summary.detail
        } else {
            // Too long, several lines, or hidden characters: the start of it, and where to answer it.
            let first = summary.detail.components(separatedBy: "\n").first ?? summary.detail
            let cut = first.count > 100 ? String(first.prefix(100)) + "\u{2026}" : first
            let hint = caption(for: summary) ?? AskText.reviewHint
            body = cut + "\n" + hint
        }
        return Notice(id: notificationId(for: pending.id),
                      title: "\(pending.agentLabel) in \(pending.folder) \(summary.action)",
                      body: body, canAllow: canAllow)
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
