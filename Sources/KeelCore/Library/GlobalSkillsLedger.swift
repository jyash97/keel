// GlobalSkillsLedger.swift
// Layer: KeelCore / Library (model + service for one small file).
// The ledger is the list of every link Keel made for Global skills, kept at
// ~/Library/Application Support/Keel/skill-links.json (0600): where the link is, what it points at,
// and when it was made. It is how Keel knows which links are its own:
//   - Keel only ever removes or repairs a link that is in the ledger AND still points where the
//     ledger says. A link the user made, or one the user changed, is never touched.
//   - It also keeps the "Keep every account up to date" choice. nil means "not chosen": the switch is on as soon
//     as the user has made a skill global (a global link is in the ledger), off before that.
//
// Tolerant on purpose: a missing or damaged file is an empty ledger (Keel then owns no link, which is
// the safe direction), one broken entry is dropped alone, and unknown keys are ignored.
import Foundation

/// What a ledger link is for.
public enum SkillLinkRole: String, Codable, Equatable {
    /// `~/.agents/skills/<name>`, pointing at where the skill lives.
    case global
    /// `<claudeDir>/skills/<name>`, pointing at `~/.agents/skills/<name>`.
    case claude
}

/// One link Keel made.
public struct SkillLink: Codable, Equatable {
    /// The link itself, absolute.
    public var path: String
    /// What it points at, absolute, exactly as Keel wrote it.
    public var target: String
    /// The skill's folder name.
    public var name: String
    public var role: SkillLinkRole
    public var created: Date
    /// Global links only: the hash of the skill when it was linked, so "Find it" can recognise the
    /// same skill after its project moved.
    public var hash: String?

    public init(path: String, target: String, name: String, role: SkillLinkRole, created: Date, hash: String? = nil) {
        self.path = path
        self.target = target
        self.name = name
        self.role = role
        self.created = created
        self.hash = hash
    }

    private enum CodingKeys: String, CodingKey {
        case path, target, name, role, created, hash
    }

    /// An entry needs a path, a target and a name; the rest falls back.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawPath = (try? c.decodeIfPresent(String.self, forKey: .path)) ?? nil
        let rawTarget = (try? c.decodeIfPresent(String.self, forKey: .target)) ?? nil
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil
        guard let linkPath = rawPath, !linkPath.isEmpty, let linkTarget = rawTarget, !linkTarget.isEmpty,
              let linkName = rawName, !linkName.isEmpty else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "A ledger link needs a path, a target and a name"))
        }
        let rawRole = (try? c.decodeIfPresent(String.self, forKey: .role)) ?? nil
        let when = (try? c.decodeIfPresent(Date.self, forKey: .created)) ?? nil
        let fingerprint = (try? c.decodeIfPresent(String.self, forKey: .hash)) ?? nil
        path = linkPath
        target = linkTarget
        name = linkName
        role = SkillLinkRole(rawValue: rawRole ?? "") ?? SkillLinkRole.claude
        created = when ?? Date(timeIntervalSince1970: 0)
        hash = fingerprint
    }
}

/// The links Keel made, and the sync choice.
public struct SkillLedger: Equatable {
    public var links: [SkillLink]
    /// The user's choice for "Keep every account up to date"; nil = not chosen (see `syncIsOn`).
    public var keepInSync: Bool?

    public init(links: [SkillLink] = [], keepInSync: Bool? = nil) {
        self.links = links
        self.keepInSync = keepInSync
    }

    public static let empty = SkillLedger()

    /// The ledger entry for a link path, if Keel made that link.
    public func link(at path: String) -> SkillLink? {
        links.first { $0.path == path }
    }

    /// The global link Keel made for a skill name (names are compared without case, like APFS does).
    public func globalLink(named name: String) -> SkillLink? {
        let wanted = name.lowercased()
        return links.first { $0.role == SkillLinkRole.global && $0.name.lowercased() == wanted }
    }

    /// The links Keel made into Claude accounts for a skill name, in the order they were recorded.
    public func claudeLinks(named name: String) -> [SkillLink] {
        let wanted = name.lowercased()
        return links.filter { $0.role == SkillLinkRole.claude && $0.name.lowercased() == wanted }
    }

    /// Sync may link this global entry into Claude accounts on its own: Keel made its global link (and it
    /// still points where the ledger says), or Keel already linked it into a Claude account once, which only
    /// happens after the user confirmed it.
    public func isApprovedForSync(_ entry: GlobalFolderEntry) -> Bool {
        if let recorded = globalLink(named: entry.name), entry.isLink, entry.linkTarget == recorded.target { return true }
        return !claudeLinks(named: entry.name).isEmpty
    }

    /// Keeps the hash of a global link current (so "Find it" still knows the skill after it was edited).
    public mutating func setHash(path: String, hash: String) {
        guard let index = links.firstIndex(where: { $0.path == path }) else { return }
        links[index].hash = hash
    }

    /// True once the user has made a skill global through Keel.
    public var hasGlobalLinks: Bool {
        links.contains { $0.role == SkillLinkRole.global }
    }

    /// Whether each Library scan links the global skills into the Claude accounts: what the user chose,
    /// else on once a global link of Keel's exists.
    public var syncIsOn: Bool {
        if let chosen = keepInSync { return chosen }
        return hasGlobalLinks
    }

    /// Adds a link, replacing an older entry for the same path.
    public mutating func add(_ link: SkillLink) {
        links.removeAll { $0.path == link.path }
        links.append(link)
    }

    public mutating func remove(path: String) {
        links.removeAll { $0.path == path }
    }
}

extension SkillLedger: Codable {
    private enum CodingKeys: String, CodingKey {
        case version, keepInSync, links
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw: [LossyDecodable<SkillLink>]? = (try? c.decodeIfPresent([LossyDecodable<SkillLink>].self, forKey: .links)) ?? nil
        let chosen = (try? c.decodeIfPresent(Bool.self, forKey: .keepInSync)) ?? nil
        self.init(links: (raw ?? []).compactMap { $0.value }, keepInSync: chosen)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(1, forKey: .version)
        try c.encodeIfPresent(keepInSync, forKey: .keepInSync)
        try c.encode(links, forKey: .links)
    }
}

/// Reads and writes the ledger file. Call it from the Library queue (one writer at a time).
public struct SkillLedgerStore {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// The saved ledger; an empty one when there is none or it cannot be read.
    public func load() -> SkillLedger {
        guard let data = FileManager.default.contents(atPath: paths.skillLinksFile), data.count <= 8 * 1024 * 1024 else {
            return SkillLedger.empty
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(SkillLedger.self, from: data)) ?? SkillLedger.empty
    }

    /// Writes the ledger (owner-only, atomic, links sorted by path so the file is stable). False when it
    /// could not be written.
    @discardableResult
    public func save(_ ledger: SkillLedger) -> Bool {
        do {
            try paths.ensureSupportDirs()
            var sorted = ledger
            sorted.links.sort { $0.path < $1.path }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(sorted)
            try data.write(to: URL(fileURLWithPath: paths.skillLinksFile), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.skillLinksFile)
            return true
        } catch {
            return false
        }
    }
}
