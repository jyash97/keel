// SubagentModels.swift
// Layer: KeelCore / Sessions / models and parser (pure).
// What Keel knows about one subagent (a helper agent that Claude Code or Codex starts from a session), read from
// the small file `keel-subagent.sh` keeps for it, plus how that file is parsed. No prompt, output or transcript
// text is ever part of it; the transcript path is only used to ask when the file last changed.
//
// The state file is one line of JSON, written by `KeelScripts.subagentScript`:
//   {"v":1,"src":"claude","sid":"<parent session id>","aid":"<agent id>","type":"general-purpose",
//    "cwd":"<folder>","tfile":"<path of the subagent's own log>","pid":<n>,"gpid":<n>,
//    "started":<unix s>,"last":<unix s>,"tool":"Bash","tid":"<tool_use_id>","since":<unix s>,"cmd":"pnpm test"}
// "tool", "tid" and "cmd" are empty and "since" is 0 while no tool is running.
import Foundation

/// One running subagent, as its state file says (and the log file's modification time, which the reader fills in).
public struct SubagentActivity: Equatable, Identifiable {
    /// "claude" or "codex".
    public var source: String
    /// The parent's session id (Claude Code's `session_id`; for Codex the session's own id).
    public var sessionId: String
    public var agentId: String
    /// "general-purpose", "Explore" ... A word, never user text; "" when unknown.
    public var agentType: String
    /// The folder the parent session works in (shown as its last component only).
    public var cwd: String?
    /// Where the subagent's own log is. Never opened: only its modification time is read.
    public var transcriptPath: String?
    /// The hook script's parent and grandparent pids. One of them is the agent process of the parent session.
    public var pids: [Int32]
    public var startedAt: Date
    /// When the last hook event of this subagent came.
    public var lastEventAt: Date
    /// The tool the subagent is in right now (a name such as "Bash" or "mcp__server__tool"), with its id and start.
    public var toolName: String?
    public var toolUseId: String?
    public var toolStartedAt: Date?
    /// For a Bash tool: the first 80 characters of the command, on one line.
    public var commandPreview: String?
    /// When the subagent's own log file last changed (a stat, filled in by `SubagentFiles`). nil when unknown.
    public var transcriptModifiedAt: Date?

    public var id: String { sessionId + ":" + agentId }

    /// The latest REAL sign of life: the last hook event, the log's last change or the start of the tool in flight.
    /// A wake from sleep or a hold by Keel is never part of it: those only put the judgement off, so they must not
    /// make a still-hung subagent look like a new stall (`SubagentEpisodes`). Not held back to `now`, so it stays
    /// the same from tick to tick while nothing happens.
    public var lastRealProgress: Date {
        var latest = lastEventAt
        if let modified = transcriptModifiedAt { latest = max(latest, modified) }
        if let toolStart = toolStartedAt { latest = max(latest, toolStart) }
        return latest
    }

    public init(source: String = "claude", sessionId: String, agentId: String, agentType: String = "",
                cwd: String? = nil, transcriptPath: String? = nil, pids: [Int32] = [],
                startedAt: Date, lastEventAt: Date, toolName: String? = nil, toolUseId: String? = nil,
                toolStartedAt: Date? = nil, commandPreview: String? = nil, transcriptModifiedAt: Date? = nil) {
        self.source = source
        self.sessionId = sessionId
        self.agentId = agentId
        self.agentType = agentType
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.pids = pids
        self.startedAt = startedAt
        self.lastEventAt = lastEventAt
        self.toolName = toolName
        self.toolUseId = toolUseId
        self.toolStartedAt = toolStartedAt
        self.commandPreview = commandPreview
        self.transcriptModifiedAt = transcriptModifiedAt
    }

    /// The folder's last component ("api"), or nil when the folder is unknown.
    public var folderName: String? {
        guard let cwd = cwd, !cwd.isEmpty, cwd != "/" else { return nil }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? nil : name
    }
}

public enum SubagentParser {
    /// Letters, digits, `_` and `-` only, at most 64 characters: the shape of an agent or session id. Anything else
    /// is refused, because the id ends up in a notification id ("stuck:<pid>:<start>:<agent id>") and a file name.
    public static func isSafeId(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= 64 else { return false }
        return text.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x5F || byte == 0x2D
        }
    }

    /// The largest state file that is read (the script writes well under 4 KB).
    public static let maxFileBytes = 16_384

    /// One state file's contents; nil when it is not JSON or has no usable session id, agent id and times.
    /// - now: used only for a start or last time that is missing.
    public static func parse(data: Data, now: Date = Date()) -> SubagentActivity? {
        guard data.count <= maxFileBytes, let root = ClaudeStatusParser.jsonObject(data) else { return nil }
        guard let session = root["sid"] as? String, isSafeId(session),
              let agent = root["aid"] as? String, isSafeId(agent) else { return nil }
        func time(_ key: String) -> Date? {
            guard let seconds = ClaudeStatusParser.number(root[key]), seconds > 0 else { return nil }
            return ClaudeStatusParser.plausibleDate(Date(timeIntervalSince1970: seconds))
        }
        func text(_ key: String) -> String? {
            guard let value = root[key] as? String, !value.isEmpty else { return nil }
            return value
        }
        let last = time("last") ?? time("started") ?? now
        let started = time("started") ?? last
        var tool = text("tool")
        // A tool with no start time cannot be aged: it is treated as no tool in flight.
        let toolStart = time("since")
        if toolStart == nil { tool = nil }
        let source = (root["src"] as? String) == "codex" ? "codex" : "claude"
        return SubagentActivity(source: source, sessionId: session, agentId: agent,
                                agentType: text("type") ?? "", cwd: text("cwd"),
                                transcriptPath: usableLogPath(text("tfile")),
                                pids: HookEventParser.scriptPids(root),
                                startedAt: started, lastEventAt: max(last, started),
                                toolName: tool, toolUseId: tool == nil ? nil : text("tid"),
                                toolStartedAt: tool == nil ? nil : toolStart,
                                commandPreview: tool == nil ? nil : text("cmd"))
    }

    /// Only an absolute path to a `.jsonl` file is ever looked at (one stat); anything else is ignored.
    static func usableLogPath(_ path: String?) -> String? {
        guard let path = path, path.hasPrefix("/"), path.hasSuffix(".jsonl"), path.utf8.count <= 1000 else { return nil }
        return path
    }
}
