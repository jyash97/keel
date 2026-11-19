// LockfileRules.swift
// Layer: KeelCore / Library (pure rules).
// The lockfile (`keel-lock.json`) is a plain list of everything installed with a SHA-256 hash of
// each item. Keep it with your dotfiles and you know exactly what to set up on a new Mac, and what
// changed since the last time you saved it.
//
//   { "lockVersion": 1, "createdAt": "2026-10-20T09:30:00Z", "appVersion": "0.3.0",
//     "items": [ { "kind": "skill", "agent": "claude", "profile": "Work", "profileKey": ".claude-work",
//                  "name": "pdf", "source": "user", "path": "~/.claude/skills/pdf", "hash": "sha256:…",
//                  "approximate": false, "description": "…" }, … ] }
//
// What is NOT in it: the machine name, your user name, absolute home paths (they are written as
// "~"), environment values and tokens (an MCP server lists only the NAMES of its variables, and
// its command line is masked; hooks never write their command line at all).
//
// Identity: an item is "the same thing" by kind + agent + profile KEY + source + name. The profile
// key is the profile folder ("~/.claude-work" gives ".claude-work"), not the label, because the
// label can be renamed in Settings and differs between Macs. A lockfile written before keys
// existed has no `profileKey`; it is matched by label until the next save.
//
// In React terms: this is `package-lock.json` for your agent setup, and `compare` is the diff.
import Foundation

/// One line of the lockfile. Strings (not enums) so a lockfile from a newer Keel still loads.
public struct LockItem: Codable, Equatable {
    public var kind: String
    public var agent: String
    public var profile: String
    /// The stable profile key; nil in a lockfile written before keys existed.
    public var profileKey: String?
    public var name: String
    public var source: String
    public var path: String
    public var hash: String
    public var approximate: Bool
    public var version: String?
    public var description: String?
    public var envKeys: [String]?
    public var command: String?

    public init(kind: String, agent: String, profile: String, name: String, source: String, path: String,
                hash: String, approximate: Bool = false, version: String? = nil, description: String? = nil,
                envKeys: [String]? = nil, command: String? = nil, profileKey: String? = nil) {
        self.kind = kind
        self.agent = agent
        self.profile = profile
        self.profileKey = profileKey
        self.name = name
        self.source = source
        self.path = path
        self.hash = hash
        self.approximate = approximate
        self.version = version
        self.description = description
        self.envKeys = envKeys
        self.command = command
    }

    /// `kind + agent + profile key + source + name`, the same key as `LibraryItem.id` (the label
    /// stands in for the key in a lockfile that has none).
    public var key: String {
        LibraryIdentity.key(kind: kind, agent: agent, profile: profileKey ?? profile, source: source, name: name)
    }

    private enum CodingKeys: String, CodingKey {
        case kind, agent, profile, profileKey, name, source, path, hash, approximate, version, description
        case envKeys, command
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        guard let kind = text(.kind), let agent = text(.agent), let name = text(.name) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "A lock item needs kind, agent and name"))
        }
        self.kind = kind
        self.agent = agent
        self.name = name
        self.profile = text(.profile) ?? ""
        self.profileKey = text(.profileKey)
        self.source = text(.source) ?? "user"
        self.path = text(.path) ?? ""
        self.hash = text(.hash) ?? ""
        let approx: Bool? = (try? c.decodeIfPresent(Bool.self, forKey: .approximate)) ?? nil
        self.approximate = approx ?? false
        self.version = text(.version)
        self.description = text(.description)
        self.envKeys = (try? c.decodeIfPresent([String].self, forKey: .envKeys)) ?? nil
        self.command = text(.command)
    }
}

public struct Lockfile: Codable, Equatable {
    public var lockVersion: Int
    /// ISO 8601, UTC ("2026-10-20T09:30:00Z").
    public var createdAt: String
    public var appVersion: String
    public var items: [LockItem]

    public init(lockVersion: Int = LockfileRules.currentVersion, createdAt: String, appVersion: String,
                items: [LockItem]) {
        self.lockVersion = lockVersion
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case lockVersion, createdAt, appVersion, items
    }

    /// The version key written before v0.9.0, when the app was called Tend. Only read, never written.
    private enum LegacyKeys: String, CodingKey {
        case tendVersion   // old name, kept so files from Tend still load
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A file without `items` is not a lockfile.
        guard c.contains(.items) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "No items"))
        }
        let version: Int? = (try? c.decodeIfPresent(Int.self, forKey: .lockVersion)) ?? nil
        let created: String? = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? nil
        let current: String? = (try? c.decodeIfPresent(String.self, forKey: .appVersion)) ?? nil
        // `appVersion` wins; the old key is used only when the new one is missing.
        var old: String? = nil
        if let legacy = try? decoder.container(keyedBy: LegacyKeys.self) {
            old = (try? legacy.decodeIfPresent(String.self, forKey: .tendVersion)) ?? nil   // old name, kept so files from Tend still load
        }
        let raw: [LossyDecodable<LockItem>]? = (try? c.decodeIfPresent([LossyDecodable<LockItem>].self, forKey: .items)) ?? nil
        self.lockVersion = version ?? 1
        self.createdAt = created ?? ""
        self.appVersion = current ?? old ?? ""
        self.items = (raw ?? []).compactMap { $0.value }
    }

    /// When the lockfile was written, if its date can be read.
    public var createdDate: Date? { LockfileRules.date(fromISO: createdAt) }
}

public enum LibraryStatus: String, Equatable {
    /// Installed and the hash matches the lockfile.
    case same
    /// Installed, but its hash differs from the lockfile.
    case changed
    /// Installed, but not in the lockfile.
    case new
    /// In the lockfile, but not installed.
    case missing
}

/// The result of comparing what is installed with a lockfile.
public struct LockComparison: Equatable {
    /// Status of every installed item, by `LibraryItem.id`.
    public var statuses: [String: LibraryStatus]
    /// Lockfile items that are not installed, sorted by name and path.
    public var missing: [LockItem]
    public var sameCount: Int
    public var changedCount: Int
    public var newCount: Int

    public init(statuses: [String: LibraryStatus], missing: [LockItem], sameCount: Int, changedCount: Int,
                newCount: Int) {
        self.statuses = statuses
        self.missing = missing
        self.sameCount = sameCount
        self.changedCount = changedCount
        self.newCount = newCount
    }

    public var missingCount: Int { missing.count }
    public var hasDifferences: Bool { changedCount + newCount + missing.count > 0 }
}

public enum LockfileError: Error, Equatable {
    case unreadable
    case tooBig
    case invalid
    case newerFormat(Int)

    /// A calm sentence for the screen.
    public var message: String {
        switch self {
        case .unreadable: return "Could not read that file."
        case .tooBig: return "That file is too big to be a Keel snapshot."
        case .invalid: return "That file is not a Keel snapshot."
        case .newerFormat: return "That snapshot was written by a newer Keel. Update Keel to read it."
        }
    }
}

public enum LockfileRules {
    public static let currentVersion = 1
    /// A lockfile bigger than this is not read.
    public static let maxFileBytes = 8 * 1024 * 1024

    // MARK: - Build

    /// The lockfile for these items. Sorted by identity, one entry per identity, home written as "~".
    public static func build(items: [LibraryItem], now: Date, appVersion: String, home: String) -> Lockfile {
        func clean(_ text: String) -> String { LibraryPathRules.tildify(text, home: home) }

        var keyed: [(key: String, item: LibraryItem)] = []
        for item in items { keyed.append((key: item.id, item: item)) }
        keyed.sort { a, b in
            if a.key != b.key { return a.key.utf8.lexicographicallyPrecedes(b.key.utf8) }
            return a.item.path.utf8.lexicographicallyPrecedes(b.item.path.utf8)
        }

        var seen = Set<String>()
        var out: [LockItem] = []
        for entry in keyed {
            if seen.contains(entry.key) { continue }
            seen.insert(entry.key)
            let item = entry.item
            var envKeys: [String]? = nil
            if let keys = item.envKeys, !keys.isEmpty { envKeys = keys.sorted() }
            var description: String? = nil
            if let text = item.description, !text.isEmpty { description = LibraryText.shorten(clean(text)) }
            // The command line is written for MCP servers only. A hook's command can be a whole
            // script; it stays out of the lockfile (its hash still covers it).
            var command: String? = nil
            if item.kind == .mcp, let text = item.command, !text.isEmpty { command = clean(text) }
            out.append(LockItem(kind: item.kind.rawValue, agent: item.agent.rawValue, profile: item.profile,
                                name: item.name, source: clean(item.source), path: clean(item.path), hash: item.hash,
                                approximate: item.approximate, version: item.version, description: description,
                                envKeys: envKeys, command: command, profileKey: clean(item.profileKey)))
        }
        return Lockfile(lockVersion: currentVersion, createdAt: isoString(now), appVersion: appVersion, items: out)
    }

    // MARK: - Compare

    public static func compare(installed: [LibraryItem], lock: Lockfile) -> LockComparison {
        var lockByKey: [String: LockItem] = [:]
        for item in lock.items where lockByKey[item.key] == nil {
            lockByKey[item.key] = item
        }
        var statuses: [String: LibraryStatus] = [:]
        var matched = Set<String>()
        var same = 0
        var changed = 0
        var added = 0
        for item in installed {
            let key = item.id
            // The identity by profile key first; a lockfile from before keys existed is matched by label.
            var matchKey: String? = nil
            if lockByKey[key] != nil {
                matchKey = key
            } else if lockByKey[item.legacyId] != nil {
                matchKey = item.legacyId
            }
            if let found = matchKey, let locked = lockByKey[found] {
                matched.insert(found)
                if locked.hash == item.hash {
                    statuses[key] = .same
                    same += 1
                } else {
                    statuses[key] = .changed
                    changed += 1
                }
            } else {
                statuses[key] = .new
                added += 1
            }
        }
        var missing = lockByKey.values.filter { !matched.contains($0.key) }
        missing.sort { a, b in
            if a.name != b.name { return a.name.lowercased() < b.name.lowercased() }
            return a.path < b.path
        }
        return LockComparison(statuses: statuses, missing: missing, sameCount: same, changedCount: changed,
                              newCount: added)
    }

    // MARK: - JSON

    public static func encode(_ lock: Lockfile) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(lock)
    }

    public static func decode(_ data: Data) -> Result<Lockfile, LockfileError> {
        if data.count > maxFileBytes { return .failure(.tooBig) }
        guard let lock = try? JSONDecoder().decode(Lockfile.self, from: data) else { return .failure(.invalid) }
        if lock.lockVersion > currentVersion { return .failure(.newerFormat(lock.lockVersion)) }
        return .success(lock)
    }

    // MARK: - Dates

    public static func isoString(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    public static func date(fromISO text: String) -> Date? {
        isoFormatter.date(from: text)
    }

    /// Made once (a scan reads one date per lock entry); ISO8601DateFormatter is thread-safe and this one is
    /// never changed after it is made.
    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
