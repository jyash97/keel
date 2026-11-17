// LibraryModels.swift
// Layer: KeelCore / Library (models).
// The plain values the Library feature passes around: one installed thing (`LibraryItem`), a
// security finding, an instruction file, a suggestion, and the whole inventory (`LibrarySnapshot`).
// No IO and no UI here. Read Sources/KeelCore/Library/README.md first.
//
// In React terms: these are the TypeScript `interface`s of the feature.
import Foundation

/// Which AI tool an item belongs to.
public enum LibraryAgent: String, Codable, CaseIterable, Equatable {
    case claude
    case codex
    case gemini
    case cursor

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        case .cursor: return "Cursor"
        }
    }

    /// Stable order for lists: Claude Code, Codex, Gemini CLI, Cursor.
    public var order: Int {
        switch self {
        case .claude: return 0
        case .codex: return 1
        case .gemini: return 2
        case .cursor: return 3
        }
    }
}

/// What kind of thing an item is.
public enum LibraryKind: String, Codable, CaseIterable, Equatable {
    case skill
    case mcp
    case plugin
    case command
    case agent
    case hook

    public var order: Int {
        switch self {
        case .skill: return 0
        case .mcp: return 1
        case .plugin: return 2
        case .command: return 3
        case .agent: return 4
        case .hook: return 5
        }
    }

    /// "skill" / "skills", "connected tool" / "connected tools" (an MCP server), ...
    public func noun(_ count: Int) -> String {
        let one = count == 1
        switch self {
        case .skill: return one ? "skill" : "skills"
        case .mcp: return one ? "connected tool" : "connected tools"
        case .plugin: return one ? "plugin" : "plugins"
        case .command: return one ? "command" : "commands"
        case .agent: return one ? "sub-agent" : "sub-agents"
        case .hook: return one ? "hook" : "hooks"
        }
    }
}

/// The identity of an item: `kind + agent + profile key + source + name`. Two items with the same
/// identity are "the same thing" when a lockfile is compared with what is installed. The profile
/// part is the profile KEY (".claude-work"), not the label the user can rename ("Work").
public enum LibraryIdentity {
    /// Unit separator: cannot appear in a name or path by accident.
    private static let separator = "\u{1F}"

    public static func key(kind: String, agent: String, profile: String, source: String, name: String) -> String {
        [kind, agent, profile, source, name].joined(separator: separator)
    }
}

/// Small text helpers shared by the readers.
public enum LibraryText {
    /// Collapses all whitespace (including newlines) to single spaces and cuts to `limit`
    /// characters, ending with an ellipsis when it was longer. Descriptions are kept to 200.
    public static func shorten(_ text: String, limit: Int = 200) -> String {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" })
        let joined = words.joined(separator: " ")
        if joined.count <= limit { return joined }
        return String(joined.prefix(max(limit - 1, 1))) + "…"
    }
}

/// One installed thing: a skill, an MCP server, a plugin, a command, a sub-agent or a hook.
public struct LibraryItem: Equatable, Codable, Identifiable {
    public var kind: LibraryKind
    public var agent: LibraryAgent
    /// Profile label ("Default", "Work"), or "Projects" for items that live inside a repo. It is
    /// what the screen shows and can be renamed in Settings, so it is NOT part of the identity.
    public var profile: String
    /// The stable profile key (".claude", ".claude-work", ".codex", "projects"). Part of the identity.
    public var profileKey: String
    public var name: String
    /// "user", "plugin:<name>@<marketplace>" or "project:<~path>".
    public var source: String
    /// Where it lives, with the home folder written as "~". Never an absolute home path.
    public var path: String
    /// "sha256:<64 hex characters>".
    public var hash: String
    /// True when some file was too big to read (or too many files): the hash is a best effort.
    public var approximate: Bool
    public var version: String?
    /// At most 200 characters, one line.
    public var description: String?
    /// MCP servers only: the NAMES of the environment variables. Values are never kept.
    public var envKeys: [String]?
    /// MCP servers and hooks only: the command line with secrets masked and query strings removed.
    public var command: String?
    /// Plugins only: from `enabledPlugins` in settings.json, when it says anything.
    public var enabled: Bool?
    /// True for the hooks Keel itself installs (Connect in Settings).
    public var isTend: Bool

    public init(kind: LibraryKind, agent: LibraryAgent, profile: String, name: String, source: String,
                path: String, hash: String, approximate: Bool = false, version: String? = nil,
                description: String? = nil, envKeys: [String]? = nil, command: String? = nil,
                enabled: Bool? = nil, isTend: Bool = false, profileKey: String? = nil) {
        self.kind = kind
        self.agent = agent
        self.profile = profile
        self.profileKey = profileKey ?? profile
        self.name = name
        self.source = source
        self.path = path
        self.hash = hash
        self.approximate = approximate
        self.version = version
        self.description = description
        self.envKeys = envKeys
        self.command = command
        self.enabled = enabled
        self.isTend = isTend
    }

    public var id: String {
        LibraryIdentity.key(kind: kind.rawValue, agent: agent.rawValue, profile: profileKey, source: source, name: name)
    }

    /// The identity a lockfile written before profile keys existed would have used (the label).
    public var legacyId: String {
        LibraryIdentity.key(kind: kind.rawValue, agent: agent.rawValue, profile: profile, source: source, name: name)
    }

    /// The first 8 hex characters of the hash ("a1b2c3d4").
    public var shortHash: String { LibraryHasher.short(hash) }

    // MARK: - Tolerant Codable (the saved inventory may come from an older or newer Keel)

    private enum CodingKeys: String, CodingKey {
        case kind, agent, profile, profileKey, name, source, path, hash, approximate, version, description
        case envKeys, command, enabled, isTend
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        func flag(_ key: CodingKeys) -> Bool? { (try? c.decodeIfPresent(Bool.self, forKey: key)) ?? nil }
        guard let kind = LibraryKind(rawValue: text(.kind) ?? ""),
              let agent = LibraryAgent(rawValue: text(.agent) ?? ""),
              let name = text(.name) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "Unknown kind, agent or name"))
        }
        self.kind = kind
        self.agent = agent
        self.name = name
        let label = text(.profile) ?? ""
        self.profile = label
        // A saved inventory from before profile keys existed: the label is the key, which is
        // self-consistent until the next scan.
        self.profileKey = text(.profileKey) ?? label
        self.source = text(.source) ?? "user"
        self.path = text(.path) ?? ""
        self.hash = text(.hash) ?? ""
        self.approximate = flag(.approximate) ?? false
        self.version = text(.version)
        self.description = text(.description)
        self.envKeys = (try? c.decodeIfPresent([String].self, forKey: .envKeys)) ?? nil
        self.command = text(.command)
        self.enabled = flag(.enabled)
        self.isTend = flag(.isTend) ?? false
    }
}

// MARK: - Security findings

/// How serious a finding is. Shown as a word ("Critical", "Warning", "Note"), never as colour alone.
public enum SecurityLevel: Int, Codable, Equatable, Comparable {
    case info = 0
    case warning = 1
    case critical = 2

    public static func < (lhs: SecurityLevel, rhs: SecurityLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var word: String {
        switch self {
        case .info: return "Note"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }
}

/// One thing the static scan noticed. The scan only reads text; it never runs anything.
public struct SecurityFinding: Equatable, Codable, Identifiable {
    public var level: SecurityLevel
    /// `LibraryItem.id` of the item it belongs to.
    public var itemId: String
    /// File name relative to the item's folder (or the item's file name).
    public var file: String
    /// 1-based line number, or 0 when the finding is about the whole file or a setting.
    public var line: Int
    /// A short, calm sentence: "Pipes a download straight into a shell".
    public var reason: String

    public init(level: SecurityLevel, itemId: String, file: String, line: Int, reason: String) {
        self.level = level
        self.itemId = itemId
        self.file = file
        self.line = line
        self.reason = reason
    }

    public var id: String { itemId + "\u{1F}" + file + ":" + String(line) + "\u{1F}" + reason }

    /// "SKILL.md:12 · Pipes a download straight into a shell" (no line number when it is 0).
    public var displayLine: String {
        let place = line > 0 ? "\(file):\(line)" : file
        return place + " · " + reason
    }
}

// MARK: - Instruction files

/// One CLAUDE.md / AGENTS.md / GEMINI.md file, described without keeping its text.
public struct InstructionFile: Equatable, Codable {
    /// "CLAUDE.md", ".claude/CLAUDE.md", "AGENTS.md", "GEMINI.md".
    public var name: String
    public var path: String
    public var size: UInt64
    public var modified: Date?
    /// "sha256:<hex>" of the content (files over 1 MB are described by size and date instead).
    public var contentHash: String
    public var isSymlink: Bool
    public var linkTarget: String?
    /// Lower-case file names of other .md files this one imports (`@AGENTS.md`) or links to.
    public var references: [String]
    /// Whose file it is: claude (CLAUDE.md), codex (AGENTS.md), gemini (GEMINI.md).
    public var agent: LibraryAgent

    public init(name: String, path: String, size: UInt64, modified: Date?, contentHash: String,
                isSymlink: Bool = false, linkTarget: String? = nil, references: [String] = [],
                agent: LibraryAgent) {
        self.name = name
        self.path = path
        self.size = size
        self.modified = modified
        self.contentHash = contentHash
        self.isSymlink = isSymlink
        self.linkTarget = linkTarget
        self.references = references
        self.agent = agent
    }

    /// The last path component in lower case ("claude.md" for ".claude/CLAUDE.md").
    public var baseNameLower: String {
        let last = name.split(separator: "/").last.map(String.init) ?? name
        return last.lowercased()
    }
}

/// Whether the instruction files of one place agree with each other.
public enum InstructionDrift: String, Codable, Equatable {
    /// Same content, or one imports or links the other.
    case inSync
    /// The files read by different agents have different content and do not point at each other.
    case different
    /// Only one agent's file exists here.
    case onlyOne
}

/// The instruction files of one place: the global files, or one repo.
public struct InstructionGroup: Equatable, Codable, Identifiable {
    public var id: String
    /// "Global", "Claude Code · Work" or a repo name.
    public var title: String
    public var isGlobal: Bool
    public var files: [InstructionFile]
    public var drift: InstructionDrift
    /// Which tools read these files ("Claude Code", "Codex", ...).
    public var readers: [String]

    public init(id: String, title: String, isGlobal: Bool, files: [InstructionFile],
                drift: InstructionDrift, readers: [String]) {
        self.id = id
        self.title = title
        self.isGlobal = isGlobal
        self.files = files
        self.drift = drift
        self.readers = readers
    }
}

// MARK: - Suggestions and the whole inventory

/// A short, local, text-only hint. Keel never changes agent files because of one.
public struct LibrarySuggestion: Equatable, Codable, Identifiable {
    public var id: String
    public var text: String
    /// Lower is more useful; the list is cut to the best 8.
    public var priority: Int

    public init(id: String, text: String, priority: Int) {
        self.id = id
        self.text = text
        self.priority = priority
    }
}

/// Wraps a value so one broken element in a saved list is skipped instead of failing the whole file.
struct LossyDecodable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// The result of one scan: everything installed, what the security scan noticed, the instruction
/// files and the suggestions. File text is never part of it.
public struct LibrarySnapshot: Equatable, Codable {
    public var items: [LibraryItem]
    public var findings: [SecurityFinding]
    public var instructions: [InstructionGroup]
    public var suggestions: [LibrarySuggestion]
    /// Quiet one-line remarks ("~/.claude.json is larger than 64 MB, so it was skipped").
    public var notes: [String]
    public var scannedAt: Date

    public init(items: [LibraryItem], findings: [SecurityFinding], instructions: [InstructionGroup],
                suggestions: [LibrarySuggestion], notes: [String], scannedAt: Date) {
        self.items = items
        self.findings = findings
        self.instructions = instructions
        self.suggestions = suggestions
        self.notes = notes
        self.scannedAt = scannedAt
    }

    public static let empty = LibrarySnapshot(items: [], findings: [], instructions: [], suggestions: [],
                                              notes: [], scannedAt: Date(timeIntervalSince1970: 0))

    private enum CodingKeys: String, CodingKey {
        case items, findings, instructions, suggestions, notes, scannedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list<T: Decodable>(_ key: CodingKeys, _ type: T.Type) -> [T] {
            let raw: [LossyDecodable<T>]? = (try? c.decodeIfPresent([LossyDecodable<T>].self, forKey: key)) ?? nil
            return (raw ?? []).compactMap { $0.value }
        }
        items = list(.items, LibraryItem.self)
        findings = list(.findings, SecurityFinding.self)
        instructions = list(.instructions, InstructionGroup.self)
        suggestions = list(.suggestions, LibrarySuggestion.self)
        let noteList: [String]? = (try? c.decodeIfPresent([String].self, forKey: .notes)) ?? nil
        notes = noteList ?? []
        let when: Date? = (try? c.decodeIfPresent(Date.self, forKey: .scannedAt)) ?? nil
        scannedAt = when ?? Date(timeIntervalSince1970: 0)
    }
}
