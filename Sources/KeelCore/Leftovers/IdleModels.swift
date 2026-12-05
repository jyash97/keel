// IdleModels.swift
// Layer: KeelCore / Leftovers / models (plain data, no behaviour beyond small labels).
// Values for the "Quiet for a while" report (idle in code): things that are NOT leftovers (their parent is alive,
// somebody may still want them) but have done nothing for a long time and hold a lot of memory.
//
// For a React developer: these are like TypeScript interfaces. A Swift `struct` is a value type, so
// passing one around copies it, the way spreading an object does.
//
// Three shapes live here:
//   - IdleKind: what sort of thing it is ("Dev server", "Session" ...), in a fixed display order;
//   - QuietProcess: what the process scan hands over about a quiet candidate (before any rule is
//     applied to its memory or its idle time);
//   - IdleItem: one row of the report, ready for the screen and for the stop confirm card.
import Foundation

/// What an idle thing is. The order of the cases is the order of the rows.
public enum IdleKind: String, Equatable, CaseIterable {
    case session
    case devServer
    case languageServer
    case buildDaemon
    case mcpServer
    case script
    case browser
    case testRunner

    /// The word in the pill on the row.
    public var word: String {
        switch self {
        case .session: return "Session"
        case .devServer: return "Dev server"
        case .languageServer: return "Language server"
        case .buildDaemon: return "Build daemon"
        case .mcpServer: return "MCP server"
        case .script: return "Script"
        case .browser: return "Headless Chrome"
        case .testRunner: return "Test runner"
        }
    }

    /// Position in the list (kind first, then name, then pid; never size or idle time).
    public var order: Int {
        switch self {
        case .session: return 0
        case .devServer: return 1
        case .languageServer: return 2
        case .buildDaemon: return 3
        case .mcpServer: return 4
        case .script: return 5
        case .browser: return 6
        case .testRunner: return 7
        }
    }

    /// The idle kind for a LeftoverClassifier label, or nil for labels the report does not cover
    /// (type checker, debugger, agent CLI).
    public static func from(leftoverKind label: String) -> IdleKind? {
        switch label {
        case LeftoverClassifier.devServer: return .devServer
        case LeftoverClassifier.languageServer: return .languageServer
        case LeftoverClassifier.buildDaemon: return .buildDaemon
        case LeftoverClassifier.mcpServer: return .mcpServer
        case LeftoverClassifier.nodeScript, LeftoverClassifier.pythonScript, LeftoverClassifier.packageInstall:
            return .script
        case LeftoverClassifier.headlessChrome: return .browser
        case LeftoverClassifier.jestWorker: return .testRunner
        default: return nil
        }
    }
}

/// A process the scan thinks has been quiet for the whole idle threshold. It is a candidate only:
/// `IdleReportRules` still checks the memory floor and the agent sessions are handled separately.
public struct QuietProcess: Equatable, Identifiable {
    public var id: Int32 { pid }
    public var pid: Int32
    public var startSec: UInt64
    /// The kernel's name (identity checks use it).
    public var name: String
    /// The name for the screen.
    public var displayName: String
    public var kind: IdleKind
    /// "Terminal", "Cursor", "Unknown origin" ... where it was started from.
    public var origin: String
    /// How long nothing has changed (CPU time, and for a server, connections).
    public var idleSeconds: Int
    /// This process plus everything it started.
    public var treeBytes: UInt64
    /// Stop targets: the process first, then its descendants (50 at most), as the stop flow needs.
    public var targets: [StopTarget]
    /// The listening port, when it is a server.
    public var port: UInt16?

    public init(pid: Int32, startSec: UInt64, name: String, displayName: String? = nil, kind: IdleKind,
                origin: String, idleSeconds: Int, treeBytes: UInt64, targets: [StopTarget],
                port: UInt16? = nil) {
        self.pid = pid
        self.startSec = startSec
        self.name = name
        self.displayName = displayName ?? name
        self.kind = kind
        self.origin = origin
        self.idleSeconds = idleSeconds
        self.treeBytes = treeBytes
        self.targets = targets
        self.port = port
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }
}

/// One row of "Quiet for a while".
public struct IdleItem: Equatable, Identifiable {
    /// "session:<pid>:<start>" or "proc:<pid>:<start>". Stable for the life of the process, which
    /// is also what the notification bookkeeping keys on.
    public var id: String
    public var pid: Int32
    public var startSec: UInt64
    public var kind: IdleKind
    /// Folder name for a session, program name for a process.
    public var name: String
    /// "dunder · Claude Code" for a session, "Terminal" / "Claude Code · dunder" for a process.
    public var place: String
    public var idleSeconds: Int
    /// Memory including everything it started.
    public var bytes: UInt64
    /// What the stop confirm card will list.
    public var targets: [StopTarget]
    /// A line for the confirm card ("You can resume it later with claude --continue."), or nil.
    public var note: String?

    public init(id: String, pid: Int32, startSec: UInt64, kind: IdleKind, name: String, place: String,
                idleSeconds: Int, bytes: UInt64, targets: [StopTarget], note: String? = nil) {
        self.id = id
        self.pid = pid
        self.startSec = startSec
        self.kind = kind
        self.name = name
        self.place = place
        self.idleSeconds = idleSeconds
        self.bytes = bytes
        self.targets = targets
        self.note = note
    }
}

/// What the Now tab says about idle things: the report items plus idle Docker containers, which
/// are only counted here (they are stopped from their own section).
public struct IdleSummary: Equatable {
    public var count: Int
    public var bytes: UInt64
    /// Of `count` / `bytes`, the Docker containers.
    public var containerCount: Int
    public var containerBytes: UInt64

    public init(count: Int, bytes: UInt64, containerCount: Int = 0, containerBytes: UInt64 = 0) {
        self.count = count
        self.bytes = bytes
        self.containerCount = containerCount
        self.containerBytes = containerBytes
    }

    public static let none = IdleSummary(count: 0, bytes: 0)
}

/// The one batched notification: what it says and which items it covers.
public struct IdleNotice: Equatable {
    public var title: String
    public var body: String
    /// Ids of the items it announces (they are not announced again).
    public var itemIds: [String]

    public init(title: String, body: String, itemIds: [String]) {
        self.title = title
        self.body = body
        self.itemIds = itemIds
    }
}
