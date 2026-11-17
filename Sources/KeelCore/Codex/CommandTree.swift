// CommandTree.swift
// Layer: KeelCore / Codex / models (plain data).
// What the Memory tab shows INSIDE the "Codex background service" group. The service starts commands
// for Codex tasks (a dev server, an install, a test run) and MCP servers. Each of them is a small
// tree of processes: `npm run dev` -> node -> next-server. The report groups every tree under the
// direct child of the service, so the screen can show one row per tree ("Dev server · :3241", the
// folder, "3.3 GB · 3 processes") instead of a flat list of rows that all say "Process".
//
// For a React developer: these are the props of the tree row. The builder is `ReportBuilder.commandTrees`
// (CommandTreeBuilder.swift), the rules about them (idle, stuck, what a bulk stop may include, the
// words) are in CommandTreeRules.swift.
import Foundation

/// What one process did lately, for the processes below a Codex background service. Produced by
/// `LeftoverEngine` on every scan; a missing entry means "not known".
public struct ProcessActivity: Equatable {
    /// Seconds since the process last used 1 % of a core or had a client connected to its port (0: it does
    /// now, or the clock just started).
    public var idleSeconds: Int
    /// Seconds since the number of its established TCP connections last changed. nil: its sockets were
    /// never looked at (only package installs are). Keel cannot read byte counts, so "no network" is
    /// "no connection was opened or closed".
    public var networkQuietSeconds: Int?

    public init(idleSeconds: Int, networkQuietSeconds: Int? = nil) {
        self.idleSeconds = idleSeconds
        self.networkQuietSeconds = networkQuietSeconds
    }
}

/// One command the Codex background service started, with everything that command started.
public struct CommandTree: Equatable, Identifiable {
    public var id: Int32 { rootPid }
    /// The direct child of the service that roots the tree.
    public var rootPid: Int32
    public var rootStartSec: UInt64
    /// The name of the root process for the screen ("node", "zsh").
    public var rootName: String
    /// The Codex server this tree sits under.
    public var servicePid: Int32
    /// The LeftoverClassifier kind of the whole tree ("Dev server", "Package install", "Jest worker",
    /// "MCP server" ...). "" when no process of the tree was classified.
    public var kindLabel: String
    /// The word for the screen: "Dev server", "Package install", "Test runner", "MCP server" ... or
    /// "Command" when nothing was classified.
    public var kindWord: String
    public var isMcp: Bool
    /// The first TCP port a process of the tree listens on, when a socket check found one.
    public var port: UInt16?
    /// Memory of every process in the tree.
    public var bytes: UInt64
    public var processCount: Int
    public var cpuPercent: Double
    /// Seconds since ANY process of the tree last used CPU (the smallest of their clocks). nil when
    /// that is not known for every process.
    public var idleSeconds: Int?
    /// Seconds since a connection of the tree last opened or closed; the smallest of the processes
    /// that were looked at. nil when none was.
    public var networkQuietSeconds: Int?
    /// The processes of the tree as rows (50 at most), root first, then oldest first.
    public var members: [ProcMember]
    public var hiddenCount: Int
    /// Stop targets for the stoppable processes beyond the 50 rows.
    public var hiddenTargets: [StopTarget]
    /// Every live process of the tree (a leftover inside it is not in this list).
    public var processPids: [Int32]

    // Facts read from the root command's environment (CodexCommandProbe: CODEX_THREAD_ID and
    // CODEX_TOOL_CALL_ID, and its folder). Filled in later by `CommandTreeRules.applyFacts`.
    /// The conversation that started the command (lowercased), nil when unknown.
    public var threadId: String?
    public var toolCallId: String?
    /// The folder the command was started in.
    public var folder: String?
    /// True when a Codex tool call that has no output yet carries this tree's tool call id: a task is
    /// waiting for this command right now.
    public var runsCall: Bool
    /// True once the root's environment was read (CodexCommandProbe readOK). Without it, the two ids above
    /// being nil means "not known", not "absent".
    public var factsRead: Bool

    public init(rootPid: Int32, rootStartSec: UInt64, rootName: String, servicePid: Int32, kindLabel: String,
                kindWord: String, isMcp: Bool, port: UInt16?, bytes: UInt64, processCount: Int,
                cpuPercent: Double, idleSeconds: Int?, networkQuietSeconds: Int?, members: [ProcMember],
                hiddenCount: Int, hiddenTargets: [StopTarget], processPids: [Int32],
                threadId: String? = nil, toolCallId: String? = nil, folder: String? = nil,
                runsCall: Bool = false, factsRead: Bool = false) {
        self.rootPid = rootPid
        self.rootStartSec = rootStartSec
        self.rootName = rootName
        self.servicePid = servicePid
        self.kindLabel = kindLabel
        self.kindWord = kindWord
        self.isMcp = isMcp
        self.port = port
        self.bytes = bytes
        self.processCount = processCount
        self.cpuPercent = cpuPercent
        self.idleSeconds = idleSeconds
        self.networkQuietSeconds = networkQuietSeconds
        self.members = members
        self.hiddenCount = hiddenCount
        self.hiddenTargets = hiddenTargets
        self.processPids = processPids
        self.threadId = threadId
        self.toolCallId = toolCallId
        self.folder = folder
        self.runsCall = runsCall
        self.factsRead = factsRead
    }

    /// Started by the Codex service itself, not by a Codex task: an MCP server, or a root whose environment
    /// was read and holds neither CODEX_THREAD_ID nor CODEX_TOOL_CALL_ID (MCP servers from the config, the
    /// code-mode host). Codex starts MCP servers with a cleared environment, so they never carry those two.
    public var isServiceOwned: Bool { isMcp || (factsRead && toolCallId == nil && threadId == nil) }

    /// Started by a Codex tool call (`exec_command`): CODEX_TOOL_CALL_ID was read from the root.
    public var isToolCommand: Bool { factsRead && toolCallId != nil }

    public var key: ProcKey { ProcKey(pid: rootPid, startSec: rootStartSec) }

    /// "tree:<pid>:<start>": names the tree for the open/closed state of the Memory tab. A pid used
    /// again later has another start time, so it never opens already expanded.
    public var viewId: String { "tree:\(rootPid):\(rootStartSec)" }

    /// Everything Keel may be asked to stop for this tree: the stoppable rows plus the ones beyond the cap.
    /// Protected processes and zombies are not in it. The caller still runs `StopPlan.stoppable` and the
    /// stopper re-checks every identity right before the signal.
    public var stopTargets: [StopTarget] {
        var targets: [StopTarget] = []
        for member in members where member.isSelectable {
            targets.append(StopTarget(member, detail: member.kindWord ?? member.tag.label))
        }
        return targets + hiddenTargets
    }
}
