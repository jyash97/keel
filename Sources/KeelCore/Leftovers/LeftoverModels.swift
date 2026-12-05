// LeftoverModels.swift
// Layer: KeelCore / Leftovers / models.
// Values for "leftovers" (processes that are idle AND abandoned) and for the per-group process
// lists shown when a group is expanded: ProcKey, MemberTag, ProcMember, Leftover, StopTarget.
import Foundation

/// Identity of a process for its whole life. A pid alone is not enough: macOS reuses pids.
public struct ProcKey: Hashable {
    public var pid: Int32
    public var startSec: UInt64

    public init(pid: Int32, startSec: UInt64) {
        self.pid = pid
        self.startSec = startSec
    }
}

/// The small coloured pill shown on a process row.
public enum MemberTag: String, Equatable {
    case agent
    case mcp
    case helper
    case leftover
    case zombie
    case protected
    case mainApp
    /// A plain command-line process in a name-grouped list.
    case process

    public var label: String {
        switch self {
        case .agent: return "Session"
        case .mcp: return "Connected tool"
        case .helper: return "Helper"
        case .leftover: return "Left running"
        case .zombie: return "Finished"
        case .protected: return "Kept safe"
        case .mainApp: return "Main app"
        case .process: return "Process"
        }
    }
}

/// One process inside an expanded group. Kept small on purpose (a group holds at most 50).
public struct ProcMember: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var ppid: Int32
    public var parentName: String
    public var startSec: UInt64
    public var name: String
    /// Name for the screen (see `ProcInfo.displayName`). Identity checks use `name`.
    public var displayName: String
    /// Command line shortened to 160 characters, secrets masked. Empty when it was never read.
    public var shortCommand: String
    public var footprint: UInt64
    public var cpuPercent: Double
    public var uptimeSeconds: Int
    public var tag: MemberTag
    /// Non-nil means Keel never offers to stop this process (and says why).
    public var protectedReason: String?
    public var isZombie: Bool
    /// True for the root process of an agent session.
    public var isSessionRoot: Bool
    /// What the process is, in the words of `LeftoverClassifier.memberWord` ("Dev server", "Package
    /// install", "Test runner" ...). nil when the classifier has no kind for it. The Memory tab shows it
    /// in place of "Process" on the rows of name-grouped command-line processes.
    public var kindWord: String?

    public init(pid: Int32, ppid: Int32, parentName: String, startSec: UInt64, name: String,
                shortCommand: String, footprint: UInt64, cpuPercent: Double, uptimeSeconds: Int,
                tag: MemberTag, protectedReason: String? = nil, isZombie: Bool = false,
                isSessionRoot: Bool = false, displayName: String? = nil, kindWord: String? = nil) {
        self.kindWord = kindWord
        self.displayName = displayName ?? name
        self.pid = pid
        self.ppid = ppid
        self.parentName = parentName
        self.startSec = startSec
        self.name = name
        self.shortCommand = shortCommand
        self.footprint = footprint
        self.cpuPercent = cpuPercent
        self.uptimeSeconds = uptimeSeconds
        self.tag = tag
        self.protectedReason = protectedReason
        self.isZombie = isZombie
        self.isSessionRoot = isSessionRoot
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }

    /// Can the user tick this row? Never zombies, protected processes or an app's main process.
    public var isSelectable: Bool {
        !isZombie && protectedReason == nil && tag != .mainApp && pid > 1
    }
}

/// A process that is Idle AND Abandoned (stale), a zombie, or an abandoned process that is not
/// idle yet ("recently orphaned").
public struct Leftover: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var ppid: Int32
    public var parentName: String
    public var startSec: UInt64
    public var name: String
    /// Name for the screen (see `ProcInfo.displayName`). Identity checks use `name`.
    public var displayName: String
    /// "Dev server", "Headless Chrome" ...
    public var kindLabel: String
    /// "Claude Code · dunder", "Cursor", "Unknown origin"
    public var origin: String
    /// "Its agent has closed · quiet for 1h 36m"
    public var reasonText: String
    public var idleSeconds: Int
    public var footprint: UInt64
    public var cpuPercent: Double
    public var uptimeSeconds: Int
    public var isZombie: Bool
    /// True when idle for the whole threshold: its own CPU, its clients and what it started (see
    /// LeftoverEngine). These are the ones the bulk stop button stops.
    public var isIdle: Bool
    public var port: UInt16?
    public var shortCommand: String
    public init(pid: Int32, ppid: Int32, parentName: String, startSec: UInt64, name: String,
                kindLabel: String, origin: String, reasonText: String, idleSeconds: Int,
                footprint: UInt64, cpuPercent: Double, uptimeSeconds: Int, isZombie: Bool,
                isIdle: Bool, port: UInt16?, shortCommand: String,
                displayName: String? = nil) {
        self.displayName = displayName ?? name
        self.pid = pid
        self.ppid = ppid
        self.parentName = parentName
        self.startSec = startSec
        self.name = name
        self.kindLabel = kindLabel
        self.origin = origin
        self.reasonText = reasonText
        self.idleSeconds = idleSeconds
        self.footprint = footprint
        self.cpuPercent = cpuPercent
        self.uptimeSeconds = uptimeSeconds
        self.isZombie = isZombie
        self.isIdle = isIdle
        self.port = port
        self.shortCommand = shortCommand
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }
    /// Stale = idle and abandoned, and something Keel can stop in bulk. (An unused dev server whose
    /// parent is alive on a terminal is never a leftover at all: it is somebody's running work and a
    /// candidate for "Quiet for a while" instead, see LeftoverEngine.)
    public var isStoppableStale: Bool { isIdle && !isZombie }
}

/// A process the user may ask Keel to stop. Identity (pid + start time + name) is re-checked
/// right before every signal.
public struct StopTarget: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var startSec: UInt64
    /// The kernel's name for the process. The identity re-check compares this, so it never changes.
    public var name: String
    /// Name for the confirm card (see `ProcInfo.displayName`).
    public var displayName: String
    public var footprint: UInt64
    /// One line for the confirm card, e.g. "Its agent has closed · quiet for 1h 36m".
    public var detail: String
    public var isZombie: Bool
    public var protectedReason: String?

    public init(pid: Int32, startSec: UInt64, name: String, footprint: UInt64, detail: String,
                isZombie: Bool = false, protectedReason: String? = nil, displayName: String? = nil) {
        self.pid = pid
        self.startSec = startSec
        self.name = name
        self.displayName = displayName ?? name
        self.footprint = footprint
        self.detail = detail
        self.isZombie = isZombie
        self.protectedReason = protectedReason
    }

    public init(_ member: ProcMember, detail: String) {
        self.init(pid: member.pid, startSec: member.startSec, name: member.name,
                  footprint: member.footprint, detail: detail, isZombie: member.isZombie,
                  protectedReason: member.protectedReason, displayName: member.displayName)
    }

    public init(_ leftover: Leftover) {
        self.init(pid: leftover.pid, startSec: leftover.startSec, name: leftover.name,
                  footprint: leftover.footprint, detail: leftover.reasonText, isZombie: leftover.isZombie,
                  displayName: leftover.displayName)
    }
}
