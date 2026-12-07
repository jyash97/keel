// AskModels.swift
// Layer: KeelCore / Ask / models (plain values).
// The values of "Answer permission prompts in Keel": one permission request an agent made, what it is in
// plain words, and the answers Keel can give. No files, no UI here.
import Foundation

/// Which agent asked.
public enum AskAgent: String, Equatable {
    case claude
    case codex

    /// "Claude Code" or "Codex": the same words the session rows use.
    public var label: String { self == .claude ? "Claude Code" : "Codex" }
}

/// What Keel writes into `<id>.answer`. The script reads exactly these words; `terminal` means "do not decide:
/// let the agent ask in its terminal as usual".
public enum AskAnswer: String, Equatable {
    case allow
    case deny
    case terminal
}

/// What kind of thing the agent wants to do.
public enum AskKind: Equatable {
    /// A shell command (Claude's Bash, Codex's shell).
    case run
    /// An edit or a new file (Edit, Write, MultiEdit, NotebookEdit, apply_patch).
    case edit
    /// A web request (WebFetch, WebSearch).
    case web
    /// A tool of an MCP server (`mcp__<server>__<tool>`).
    case mcp
    /// Anything else, named by its tool name.
    case other
    /// The agent is asking the person a question (AskUserQuestion). Never answerable from Keel.
    case question
}

/// A permission request in plain words, built from the tool name and its input.
public struct AskSummary: Equatable {
    public var kind: AskKind
    /// The verb phrase after "<agent> in <folder>": "wants to run", "wants to edit Package.swift",
    /// "wants to fetch", "wants to use".
    public var action: String
    /// What it is about: the command (cut to 300 characters), the path, the host, "server: tool". May be empty.
    /// A character that does not show on screen is in it as a marker such as "<U+202E>".
    public var detail: String
    /// True for a command: it is shown in a monospaced font.
    public var monospaced: Bool
    /// True when the WHOLE of `detail` fits in a notification body: not empty, at most 120 characters, no line
    /// break and nothing cut off. Only then does a notification offer Allow: nobody approves what they could not read.
    public var fitsNotification: Bool
    /// True when `detail` was cut (a command longer than 300 characters ends in "\u{2026}"): Keel cannot show all of it,
    /// so Allow is never offered (`AskRules.canAllowInKeel`).
    public var cut: Bool
    /// True when the text had characters that do not show on screen (control characters, ANSI escapes, zero-width
    /// or text-direction characters ...), now marked in `detail`: Allow is never offered.
    public var hiddenCharacters: Bool
    /// True when `detail` names only part of what would be allowed: the file of an edit but not the change, the site
    /// of a web fetch but not the whole address, an MCP tool or another tool but not what it is given. Allow is never
    /// offered then (`AskRules.canAllowInKeel`): the person answers in the terminal, which shows all of it.
    public var partial: Bool

    public init(kind: AskKind, action: String, detail: String, monospaced: Bool, fitsNotification: Bool,
                cut: Bool = false, hiddenCharacters: Bool = false, partial: Bool = false) {
        self.kind = kind
        self.action = action
        self.detail = detail
        self.monospaced = monospaced
        self.fitsNotification = fitsNotification
        self.cut = cut
        self.hiddenCharacters = hiddenCharacters
        self.partial = partial
    }
}

/// How much of a request Keel can show. Allow is offered (in the panel or a notification) only for `whole`: nobody
/// approves what they could not read. See `AskRules.visibility`.
public enum AskVisibility: Equatable {
    /// Everything is on screen.
    case whole
    /// Cut off: longer than Keel shows (300 characters) or more lines than it shows (`AskRules.maxLinesInKeel`).
    case cut
    /// It has characters that do not show on screen; Keel shows each as a marker such as "<U+202E>".
    case hidden
    /// Keel shows only part of the request (`AskSummary.partial`): the file, not the change; the site, not the
    /// address; the tool, not what it is given.
    case partial
}

/// One request file, read.
public struct AskRequest: Equatable, Identifiable {
    /// The file's name without `.json`: lowercase hex or digits only (see `AskRules.isValidId`).
    public var id: String
    public var agent: AskAgent
    public var sessionId: String
    public var cwd: String?
    public var toolName: String
    public var summary: AskSummary
    /// The script's parent and grandparent pids (one of them is the agent process); empty when unknown.
    public var pids: [Int32]
    /// When the script wrote the request.
    public var time: Date
    /// How long the script waits at most, in seconds.
    public var capSeconds: Int

    public init(id: String, agent: AskAgent, sessionId: String, cwd: String?, toolName: String, summary: AskSummary,
                pids: [Int32], time: Date, capSeconds: Int) {
        self.id = id
        self.agent = agent
        self.sessionId = sessionId
        self.cwd = cwd
        self.toolName = toolName
        self.summary = summary
        self.pids = pids
        self.time = time
        self.capSeconds = capSeconds
    }
}

/// A request joined with the session it belongs to, for the Now tab and the notification.
public struct AskPending: Equatable, Identifiable {
    public var request: AskRequest
    /// The pid of the matched session (the Jump target); nil when no running session could be matched.
    public var sessionPid: Int32?
    /// The folder's name ("api"), from the session or the request's working folder.
    public var folder: String

    public var id: String { request.id }
    public var agentLabel: String { request.agent.label }

    public init(request: AskRequest, sessionPid: Int32?, folder: String) {
        self.request = request
        self.sessionPid = sessionPid
        self.folder = folder
    }
}
