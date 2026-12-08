// ProcModels.swift
// Layer: KeelCore / Core / models.
// Value types that describe processes and what the process scan found:
// ProcKind, ProcInfo, AgentSession, AppUsage, LeakAlert, ProcessReport.
import Foundation

/// What a process is, as far as Keel can tell.
public enum ProcKind: String, Equatable {
    case claudeCode
    case codex
    case gemini
    case opencode
    case mcp
    /// The Codex background service (`codex app-server`). The Codex desktop app and the IDE extensions
    /// start one, and so does a plain terminal `codex` (the Codex CLI starts a shared daemon by default).
    /// It also covers the daemon's updater loop and the short `codex app-server daemon start|stop`
    /// commands (see `CodexServiceRole`). It is not a session: nobody types into it, so it never gets
    /// a status or "Needs you", and it belongs to no session's tree.
    case codexAppServer
    case other

    /// True for the AI coding agents (not MCP servers, not the Codex background service).
    public var isAgent: Bool {
        switch self {
        case .claudeCode, .codex, .gemini, .opencode: return true
        case .mcp, .codexAppServer, .other: return false
        }
    }

    /// Short tool name for the UI.
    public var label: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        case .opencode: return "opencode"
        case .mcp: return "MCP server"
        case .codexAppServer: return "Codex helper"
        case .other: return "Process"
        }
    }
}

/// Which part of the Codex background service a `.codexAppServer` process is.
public enum CodexServiceRole: Equatable {
    /// `codex app-server ...`: the long-lived server that runs the work of terminal sessions.
    case server
    /// `codex app-server daemon pid-update-loop`: the updater that runs beside the server.
    case updater
    /// `codex app-server daemon start|stop|version ...`: a short command, never a leftover and not listed.
    case lifecycle
}

/// One process owned by the current user.
public struct ProcInfo: Equatable {
    public var pid: Int32
    public var ppid: Int32
    /// Process start time (seconds since 1970). Together with `pid` this identifies a process
    /// for its whole life, because pids get reused.
    public var startSec: UInt64
    public var name: String
    /// The name to show people. Same as `name`, except native Claude Code installs, whose kernel
    /// name is a version number ("2.0.14"): those show as "claude". Identity checks (stopping)
    /// always use `name`.
    public var displayName: String
    public var path: String {
        didSet { if path != oldValue { bundleName = ProcessClassifier.bundleName(fromPath: path) } }
    }
    /// "Cursor" for ".../Cursor.app/Contents/...", nil when not inside an app bundle. Worked out once from `path`
    /// (at init and whenever `path` changes), not on every use: the leftover and report rules ask for it several
    /// times per process on every tick.
    public private(set) var bundleName: String?
    /// "Physical footprint": the number Activity Monitor shows as "Memory".
    public var footprint: UInt64
    public var cpuPercent: Double
    public var kind: ProcKind
    /// Short label such as "context7-mcp" or "node".
    public var command: String
    /// Value of CLAUDE_CONFIG_DIR in the process environment, if any.
    public var configDir: String?
    /// Value of CODEX_HOME in the process environment, if any.
    public var codexHome: String?
    /// Current working directory (only read for agent processes).
    public var cwd: String?
    /// Arguments joined and cut to 160 characters, with secrets and agent prompts masked
    /// (see `ProcessClassifier.redactedCommandLine`). Only read for candidate processes, else "".
    public var commandLine: String
    /// Where the process says it was started from, read once from its environment
    /// ("Claude Code", "Terminal" ...). Used when the parent chain is already gone.
    public var envOrigin: String?
    /// "Dev server", "Headless Chrome" ... nil when this process can never be a leftover.
    public var leftoverKind: String?
    /// proc_bsdinfo status is SZOMB: the process exited but its parent has not collected it.
    public var isZombie: Bool
    /// The process has a controlling terminal (proc_bsdinfo e_tdev is not NODEV).
    public var hasTTY: Bool
    /// Which terminal: the device number of the controlling terminal (e_tdev), nil without one (or when a
    /// test sets only `hasTTY`). Every process of one terminal tab has the same one, which is how the leftover
    /// rules tell that a tab is still open (see `AbandonRules.terminalsInUse`).
    public var ttyDev: UInt32?
    /// The process leads its own session (proc_bsdinfo PROC_FLAG_SLEADER). launchd starts its jobs that
    /// way; a command started from a shell joins the shell's session instead.
    public var isSessionLeader: Bool
    /// Total CPU time (user + system) in nanoseconds. Drives idle tracking.
    public var cpuNanos: UInt64
    /// For a `.codexAppServer`: which part of the service it is. nil is read as `.server` (see `codexRole`).
    public var codexServiceRole: CodexServiceRole?
    /// The Codex server was started with `--remote-control`: another device can reach it, so it is
    /// always "in use".
    public var codexRemoteControl: Bool
    /// For a `.codex` session: the thread id after `resume` / `fork` in its arguments (UUID shaped), else nil.
    public var codexResumeId: String?
    /// For an agent: an app drives it through Claude Code's SDK (`--input-format stream-json` or
    /// `--output-format stream-json` in its arguments), as an editor's chat panel or an agent app does. Worked out
    /// from ALL the arguments (`commandLine` is cut to 160 characters). False for every other process.
    public var sdkDriven: Bool
    /// `__CFBundleIdentifier` from the environment: the app the process (or the shell it came from) was started
    /// by ("com.apple.Terminal"). Read once, with the other environment hints; nil when absent or not read.
    /// It is inherited, so it can name an app that has since let go of the process (see `HostRules`).
    public var envBundleId: String?
    /// `TERM_PROGRAM` from the environment ("iTerm.app", "vscode" ...); nil when absent or not read.
    public var envTermProgram: String?
    /// For a `.codexAppServer`: it listens on a Unix socket (`--listen unix://`), so it is the shared background
    /// daemon that terminal `codex` sessions talk to. False for a server an editor extension or an app started over
    /// stdio (it holds only that app's chats; see `CodexServiceRouting`) and for every other process.
    public var codexListensUnix: Bool
    /// For a Claude Code process: the conversation it continues (`--resume <id>`, or `--session-id`), read from ALL
    /// the arguments and checked to be shaped like an id (`EditorChatArgs.sessionId`). nil for a new chat and for every
    /// other process. Two live editor chats with the same id are two copies of one chat (see `LeftBehindRules`).
    public var claudeSessionId: String?
    /// For a Claude Code process: the signature of a spare worker an older editor extension started ahead of time
    /// (`--model default` with `--max-thinking-tokens 0`, no conversation id; `EditorChatArgs.isSpareWorker`).
    public var spareWorker: Bool

    public init(pid: Int32, ppid: Int32, startSec: UInt64, name: String, path: String,
                footprint: UInt64, cpuPercent: Double, kind: ProcKind, command: String,
                configDir: String? = nil, codexHome: String? = nil, cwd: String? = nil,
                commandLine: String = "", envOrigin: String? = nil, leftoverKind: String? = nil,
                isZombie: Bool = false, hasTTY: Bool = false, cpuNanos: UInt64 = 0,
                displayName: String? = nil, codexServiceRole: CodexServiceRole? = nil,
                codexRemoteControl: Bool = false, codexResumeId: String? = nil,
                ttyDev: UInt32? = nil, isSessionLeader: Bool = false, sdkDriven: Bool = false,
                envBundleId: String? = nil, envTermProgram: String? = nil, codexListensUnix: Bool = false,
                claudeSessionId: String? = nil, spareWorker: Bool = false) {
        self.codexListensUnix = codexListensUnix
        self.claudeSessionId = claudeSessionId
        self.spareWorker = spareWorker
        self.sdkDriven = sdkDriven
        self.envBundleId = envBundleId
        self.envTermProgram = envTermProgram
        self.codexServiceRole = codexServiceRole
        self.codexRemoteControl = codexRemoteControl
        self.codexResumeId = codexResumeId
        self.displayName = displayName ?? name
        self.commandLine = commandLine
        self.envOrigin = envOrigin
        self.leftoverKind = leftoverKind
        self.isZombie = isZombie
        self.hasTTY = hasTTY || ttyDev != nil
        self.ttyDev = ttyDev
        self.isSessionLeader = isSessionLeader
        self.cpuNanos = cpuNanos
        self.pid = pid
        self.ppid = ppid
        self.startSec = startSec
        self.name = name
        self.path = path
        self.bundleName = ProcessClassifier.bundleName(fromPath: path)   // didSet does not run in init
        self.footprint = footprint
        self.cpuPercent = cpuPercent
        self.kind = kind
        self.command = command
        self.configDir = configDir
        self.codexHome = codexHome
        self.cwd = cwd
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }

    /// The part of the Codex background service this process is, or nil when it is not a
    /// `.codexAppServer`. A service process without a recorded role counts as the server.
    public var codexRole: CodexServiceRole? {
        kind == .codexAppServer ? (codexServiceRole ?? .server) : nil
    }
}

/// One running AI agent (the root process plus everything it started).
public struct AgentSession: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var startSec: UInt64
    public var kind: ProcKind
    public var cwd: String?
    public var configDir: String?
    /// Memory of the root process alone.
    public var rootBytes: UInt64
    /// Memory of the root plus all descendants.
    public var totalBytes: UInt64
    /// Summed CPU of the whole tree, in percent of one core (shown in the UI).
    public var cpuPercent: Double
    /// CPU that says "the agent is working": the root plus young, non-MCP helpers. A polling MCP
    /// server or a long-running dev server in the tree is left out, so it cannot keep a session
    /// "Working" forever. Session status uses this; `cpuPercent` stays for display.
    public var workCpuPercent: Double
    /// CPU of the root plus ALL non-MCP descendants, whatever their age. Used only while the
    /// newest hook event says a turn is running: a single long tool (a training run, a long
    /// build) must not read as "idle" just because its process is older than 30 minutes.
    public var turnCpuPercent: Double
    public var mcpChildren: [ProcInfo]
    public var helperCount: Int
    public var helperBytes: UInt64
    /// Filled in later by `SessionAssembler` from hook events.
    public var status: SessionStatus
    /// When `status` comes from a hook event: that event's time. nil when it came from CPU.
    /// AppModel sends one "Needs you" notification per distinct value.
    public var statusSince: Date?
    /// Filled in later from the status line snapshot with the same cwd.
    public var contextPercent: Double?
    /// Root first, then by age; the 50 biggest processes at most (see `hiddenCount`). The order
    /// never depends on memory, so rows do not jump around between refreshes.
    public var members: [ProcMember]
    /// How many smaller processes are not in `members`.
    public var hiddenCount: Int
    /// Stop targets for the selectable processes beyond the `members` cap, so "Stop this session"
    /// reaches every process of the tree, not only the 50 shown. Identity fields only.
    public var hiddenTargets: [StopTarget]
    /// Memory of leftovers (idle, abandoned processes) that sit inside this session's tree. They
    /// are also counted in `totalBytes`; the overview subtracts them so nothing is counted twice.
    public var leftoverBytes: UInt64
    /// CODEX_HOME of the root process (Codex sessions only), for finding its rollout files.
    public var codexHome: String?
    /// The name of the app the session runs in ("Terminal", "iTerm2", "Cursor", "tmux"): `hostInfo?.name`, kept
    /// as a plain string for the screens and rules that only need the name. nil when nothing recognisable is found.
    public var host: String?
    /// Everything `HostRules` found about the app the session runs in (its kind, bundle id, and whether the session
    /// has a terminal or is driven from a chat panel). nil when no clue names an app. Filled in by `ReportBuilder`.
    public var hostInfo: SessionHost? = nil
    /// The root process's parent pid. 1 (launchd) means whoever started the agent let go of it.
    public var rootPpid: Int32 = 0
    /// The root process has a terminal device (a terminal tab, or an editor's own terminal).
    public var rootHasTTY: Bool = false
    /// The root is driven through Claude Code's SDK (`ProcInfo.sdkDriven`): an editor's chat panel or an agent app.
    public var sdkDriven: Bool = false
    /// The conversation the root continues (`ProcInfo.claudeSessionId`): names its transcript file, and two editor
    /// chats with the same one are two copies of one chat. nil for a new chat and for other tools.
    public var claudeSessionId: String? = nil
    /// The root carries the signature of a spare worker an older editor extension started ahead of time
    /// (`ProcInfo.spareWorker`).
    public var spareWorker: Bool = false
    /// A short extra line about the status ("Finished · your turn" for a Codex turn that ended).
    /// Filled in by `SessionAssembler`; nil for most sessions.
    public var statusNote: String?
    /// Names the event behind a Needs-you status that has no usable time (a Codex call id), so one
    /// notification is sent per event. nil when `statusSince` identifies the event.
    public var statusToken: String?
    /// How many processes below the root are neither MCP servers, nor other agent processes (a
    /// wrapper script and the program it starts are one agent), nor zombies: commands the agent
    /// started and that are running. Codex "Needs you" detection uses it (a command is running, so
    /// the agent is not waiting for approval).
    public var commandChildren: Int
    /// Set when the session is Idle because a turn just ended (a Claude Stop hook, or a Codex
    /// task_complete). The text names that turn so a "finished" notification is sent once per turn.
    public var finishedToken: String?
    /// Pids of the agent processes inside this session's tree, root excluded (an npm-installed Codex
    /// is a node wrapper, and the native `codex` it starts is the one that holds the log file open).
    /// Sorted by start time, then pid. Only used to look for open files.
    public var agentPids: [Int32]
    /// Start time (seconds) of the newest process the agent started that is not an agent and not a
    /// zombie (a command, or an MCP server the classifier mixed up with one), or nil when there is
    /// none. It is the fallback of Codex "Needs you" when the exact check by environment ids cannot be
    /// made: it tells a command started for the waiting call from a server that has been running for hours.
    public var newestCommandChildStart: UInt64?
    /// The model name the status line reported ("Opus 4.1"). Claude Code only; nil otherwise.
    public var model: String?
    /// The thread id the session was started with (`codex resume <id>` / `codex fork <id>`), or nil.
    public var codexResumeId: String?
    /// The live, non-agent processes below the root (the newest 256 at most), by identity only. The
    /// Codex command probe looks at their environment to tell which one runs a waiting call.
    public var commandKeys: [ProcKey]
    /// False when the row says Working but Agent Awake should not count it: a Codex call that Keel
    /// cannot classify has waited a long time (see `CodexVerdict.countsAsWork`). Filled in by
    /// `SessionAssembler`; true for every other session.
    public var countsAsWork: Bool = true
    /// True when the session is Needs you because the agent asked the person a question (Claude Code's
    /// AskUserQuestion, Codex's request_user_input), not for a permission. The notification then says
    /// "... is asking you a question". Filled in by `SessionAssembler`; false otherwise.
    public var asksQuestion: Bool = false
    /// The conversation this session is in, when Keel is sure which one: Claude Code's session id (from
    /// the status line), or a Codex thread id (lowercased) from a rollout that certainly belongs to the
    /// session. nil otherwise. Session limits names a per-conversation pause by it. Filled in by
    /// `SessionAssembler`.
    public var conversationId: String? = nil
    /// What the conversation has used so far: US dollars for Claude Code (`cost.total_cost_usd`), blended
    /// tokens for Codex (see CodexTokenUsage). nil when unknown. Filled in by `SessionAssembler`.
    public var conversationAmount: Double? = nil

    public init(pid: Int32, startSec: UInt64, kind: ProcKind, cwd: String?, configDir: String?,
                rootBytes: UInt64, totalBytes: UInt64, cpuPercent: Double,
                mcpChildren: [ProcInfo], helperCount: Int, helperBytes: UInt64,
                status: SessionStatus = .idle, contextPercent: Double? = nil,
                members: [ProcMember] = [], hiddenCount: Int = 0, host: String? = nil,
                workCpuPercent: Double? = nil, statusSince: Date? = nil, leftoverBytes: UInt64 = 0,
                codexHome: String? = nil, hiddenTargets: [StopTarget] = [], turnCpuPercent: Double? = nil,
                statusNote: String? = nil, statusToken: String? = nil, finishedToken: String? = nil,
                commandChildren: Int = 0, agentPids: [Int32] = [], newestCommandChildStart: UInt64? = nil,
                model: String? = nil, codexResumeId: String? = nil, commandKeys: [ProcKey] = []) {
        self.codexResumeId = codexResumeId
        self.commandKeys = commandKeys
        self.agentPids = agentPids
        self.newestCommandChildStart = newestCommandChildStart
        self.model = model
        self.commandChildren = commandChildren
        self.statusNote = statusNote
        self.statusToken = statusToken
        self.finishedToken = finishedToken
        self.workCpuPercent = workCpuPercent ?? cpuPercent
        self.turnCpuPercent = turnCpuPercent ?? workCpuPercent ?? cpuPercent
        self.statusSince = statusSince
        self.leftoverBytes = leftoverBytes
        self.codexHome = codexHome
        self.hiddenTargets = hiddenTargets
        self.host = host
        self.members = members
        self.hiddenCount = hiddenCount
        self.pid = pid
        self.startSec = startSec
        self.kind = kind
        self.cwd = cwd
        self.configDir = configDir
        self.rootBytes = rootBytes
        self.totalBytes = totalBytes
        self.cpuPercent = cpuPercent
        self.mcpChildren = mcpChildren
        self.helperCount = helperCount
        self.helperBytes = helperBytes
        self.status = status
        self.contextPercent = contextPercent
    }

    /// True when the app that started the session no longer holds it: the root was handed to launchd (parent pid 1)
    /// and has no terminal. An editor's chat after a reloaded window or a closed chat ends up like this. There is
    /// nothing to bring forward then, whatever the inherited environment says.
    public var ownerGone: Bool { rootPpid == 1 && !rootHasTTY }

    /// Folder name of the working directory, falling back to the tool name.
    public var folderName: String {
        guard let cwd = cwd, cwd != "/", !cwd.isEmpty else { return kind.label }
        return URL(fileURLWithPath: cwd).lastPathComponent
    }
}

/// Memory used by one app (or one group of same-named processes).
public struct AppUsage: Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var bytes: UInt64
    public var processCount: Int
    /// "/Applications/Cursor.app" when the group is an app bundle (used by "Quit <App>").
    public var bundlePath: String?
    /// The app's processes: the 50 biggest, in a steady order (see `hiddenCount`).
    public var members: [ProcMember]
    public var hiddenCount: Int
    /// Stop targets for the selectable processes beyond the cap (see `AgentSession.hiddenTargets`).
    public var hiddenTargets: [StopTarget]
    /// The pid of the group's main app process (the executable in `<bundle>/Contents/MacOS/`; the oldest
    /// when there are several). nil when the group is not an app bundle or has no such process, for
    /// example "MTLCompilerService". Quit is only ever offered when this is set (see `QuitRules`).
    public var mainAppPid: Int32?
    /// For the "Codex background service" group only: one tree per command or MCP server the service
    /// started, oldest first. Empty for every other group.
    public var trees: [CommandTree]
    /// Every process running the app's own executable (`<bundle>/Contents/MacOS/...`), oldest first, with its
    /// identity; not capped like `members`. Quit and Force quit act only on one of these.
    public var mainApps: [StopTarget]

    public init(name: String, bytes: UInt64, processCount: Int, bundlePath: String? = nil,
                members: [ProcMember] = [], hiddenCount: Int = 0, hiddenTargets: [StopTarget] = [],
                mainAppPid: Int32? = nil, trees: [CommandTree] = [], mainApps: [StopTarget] = []) {
        self.mainAppPid = mainAppPid
        self.trees = trees
        self.mainApps = mainApps
        self.hiddenTargets = hiddenTargets
        self.bundlePath = bundlePath
        self.members = members
        self.hiddenCount = hiddenCount
        self.name = name
        self.bytes = bytes
        self.processCount = processCount
    }
}

/// An agent whose memory grew a lot in a short time.
public struct LeakAlert: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var name: String
    public var growthBytes: UInt64
    public var currentBytes: UInt64
    /// Which tool it is, so the advice names the right way to pick up the conversation again.
    public var kind: ProcKind

    public init(pid: Int32, name: String, growthBytes: UInt64, currentBytes: UInt64, kind: ProcKind = .other) {
        self.kind = kind
        self.pid = pid
        self.name = name
        self.growthBytes = growthBytes
        self.currentBytes = currentBytes
    }
}

/// One Codex background service (a server, its updater and everything the server started). It is not
/// part of any session. The Codex tab logic uses it to find the rollout files of daemon sessions.
public struct CodexServiceUsage: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var startSec: UInt64
    /// Memory of the server, its updater and everything below the server.
    public var bytes: UInt64
    /// How many processes the server started that are still alive (MCP servers, commands).
    public var childCount: Int
    public var mcpCount: Int
    public var remoteControl: Bool
    /// CODEX_HOME of the server's environment, nil when it did not have one.
    public var codexHome: String?
    /// True when the leftover rules found the service in use (a session, an app, a live parent, an open thread).
    public var inUse: Bool
    /// Open conversations (rollout files, sub-agents not counted) from the previous look at the service.
    public var openThreads: Int
    /// Live processes below the server that are not zombies (the newest 256 at most), by identity only.
    public var commandKeys: [ProcKey]
    /// The server is the shared background daemon (`--listen unix://`, `ProcInfo.codexListensUnix`) that terminal
    /// `codex` sessions talk to. False for one an editor extension or an app started for its own chats.
    public var isDaemon: Bool

    public init(pid: Int32, startSec: UInt64, bytes: UInt64, childCount: Int, mcpCount: Int,
                remoteControl: Bool, codexHome: String?, inUse: Bool = false, openThreads: Int = 0,
                commandKeys: [ProcKey] = [], isDaemon: Bool = false) {
        self.isDaemon = isDaemon
        self.pid = pid
        self.startSec = startSec
        self.bytes = bytes
        self.childCount = childCount
        self.mcpCount = mcpCount
        self.remoteControl = remoteControl
        self.codexHome = codexHome
        self.inUse = inUse
        self.openThreads = openThreads
        self.commandKeys = commandKeys
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }
}

/// Everything one process scan produced.
public struct ProcessReport: Equatable {
    public var agents: [AgentSession]
    /// MCP servers whose session has closed (their parent is launchd, pid 1).
    public var orphans: [ProcInfo]
    public var aiApps: [AppUsage]
    public var otherApps: [AppUsage]
    public var scannedAt: Date
    /// Idle + abandoned processes, zombies, and recently orphaned ones (see `Leftover.isIdle`).
    public var leftovers: [Leftover]
    /// Memory of the processes that are the Docker virtual machine (Docker Desktop, OrbStack,
    /// Colima / Lima, QEMU), added up. 0 when there are none. Shown as the "Docker VM" row.
    public var dockerVmBytes: UInt64
    /// Processes with a live parent that have been quiet for the whole idle threshold (candidates
    /// for the "Idle for a while" list; see `IdleReportRules`). Not leftovers.
    public var quiet: [QuietProcess]
    /// The Codex background services that run (one per `codex app-server`), oldest first.
    public var codexServices: [CodexServiceUsage]

    public init(agents: [AgentSession], orphans: [ProcInfo], aiApps: [AppUsage],
                otherApps: [AppUsage], scannedAt: Date, leftovers: [Leftover] = [], dockerVmBytes: UInt64 = 0,
                quiet: [QuietProcess] = [], codexServices: [CodexServiceUsage] = []) {
        self.codexServices = codexServices
        self.quiet = quiet
        self.dockerVmBytes = dockerVmBytes
        self.leftovers = leftovers
        self.agents = agents
        self.orphans = orphans
        self.aiApps = aiApps
        self.otherApps = otherApps
        self.scannedAt = scannedAt
    }

    public static let empty = ProcessReport(agents: [], orphans: [], aiApps: [], otherApps: [], scannedAt: Date(timeIntervalSince1970: 0))

    public var orphanBytes: UInt64 { orphans.reduce(0) { $0 + $1.footprint } }

    /// Memory Keel can free with "Clean up all": stale leftovers that are not zombies.
    public var staleLeftovers: [Leftover] { leftovers.filter { $0.isStoppableStale } }
    public var staleLeftoverBytes: UInt64 { staleLeftovers.reduce(0) { $0 + $1.footprint } }
    /// Abandoned but not idle for the whole threshold yet (zombies are not counted here).
    public var recentlyOrphaned: [Leftover] { leftovers.filter { !$0.isIdle && !$0.isZombie } }
}
