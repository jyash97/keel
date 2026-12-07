// GlobalSkillsModels.swift
// Layer: KeelCore / Library (models). Plain values for Global skills: where a skill lives (a source),
// what is in ~/.agents/skills, the status of one skill name, and the inventory of all of them.
// No files, no UI, no clock here. Read Sources/KeelCore/Library/README.md ("Global skills") first.
//
// The idea in one paragraph: a skill stays where it is (in a project, in a Claude account folder, in a
// Codex home). Making it "global" means Keel puts a LINK to it in ~/.agents/skills (Codex reads that
// folder by itself) and a link to that entry in every Claude account folder (`<claudeDir>/skills`).
// Nothing is moved, copied or deleted. Every link Keel makes is written to a ledger (see
// GlobalSkillsLedger.swift), and Keel only ever removes a link that is in the ledger.
//
// In React terms: these are the TypeScript `interface`s of the feature.
import Foundation

// MARK: - Where a skill lives

/// What kind of place a skill was found in.
public enum SkillSourceKind: String, Equatable {
    /// `<repo>/.claude/skills/<name>` or `<repo>/.agents/skills/<name>` of a repo Keel knows.
    case project
    /// `<claudeDir>/skills/<name>` of a Claude account folder.
    case account
    /// `<codexHome>/skills/<name>` of a Codex home.
    case codex
    /// `~/.agents/skills/<name>`.
    case global

    /// Stable order of the places a skill can be linked from: a project first (it is in git), then a
    /// Claude account, then a Codex home, then the global folder itself.
    public var order: Int {
        switch self {
        case .project: return 0
        case .account: return 1
        case .codex: return 2
        case .global: return 3
        }
    }
}

/// One place one skill lives in.
public struct SkillSource: Equatable, Identifiable {
    public var id: String { path }
    public var kind: SkillSourceKind
    /// "Project dunder", "Work · Claude", "Codex" or "Codex (Work)".
    public var label: String
    /// The absolute folder of the skill. For a project this is always the MAIN checkout of the repo,
    /// never a linked worktree (a worktree can be pruned).
    public var path: String
    /// What a link should point at: `path`, or its real folder when `path` is itself a link.
    public var linkTarget: String
    /// "sha256:<hex>" of the skill folder (from the Library scan).
    public var hash: String
    /// What the security scan noticed (empty when nothing).
    public var findings: [SecurityFinding]
    /// The main checkout of the repo, for a project source.
    public var repoPath: String?
    /// When the repo last changed (newest commit, checkout or pull), for the stable order. nil = unknown.
    public var lastCommit: Date?
    /// True when `path` is itself a symbolic link.
    public var isLink: Bool
    public var description: String?

    public init(kind: SkillSourceKind, label: String, path: String, linkTarget: String, hash: String,
                findings: [SecurityFinding] = [], repoPath: String? = nil, lastCommit: Date? = nil,
                isLink: Bool = false, description: String? = nil) {
        self.kind = kind
        self.label = label
        self.path = path
        self.linkTarget = linkTarget
        self.hash = hash
        self.findings = findings
        self.repoPath = repoPath
        self.lastCommit = lastCommit
        self.isLink = isLink
        self.description = description
    }

    /// True when the scan found something critical in this skill. Such a skill is never made global
    /// without an explicit confirm.
    public var isBlocked: Bool {
        findings.contains { $0.level == SecurityLevel.critical }
    }

    /// The reasons of the critical findings, without repeats, in the order the scan listed them.
    public var blockedReasons: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for finding in findings where finding.level == SecurityLevel.critical {
            if seen.insert(finding.reason).inserted { out.append(finding.reason) }
        }
        return out
    }
}

// MARK: - What is in ~/.agents/skills

/// One skill entry of ~/.agents/skills: a real folder the user put there, or a link.
public struct GlobalFolderEntry: Equatable, Identifiable {
    public var id: String { name }
    /// The folder name ("pdf").
    public var name: String
    /// `~/.agents/skills/<name>`, absolute.
    public var path: String
    public var isLink: Bool
    /// Where the link points, as written. nil for a real folder.
    public var linkTarget: String?
    /// The real folder behind it. nil when the link is broken.
    public var realPath: String?
    /// "sha256:<hex>" of the real content; nil when broken.
    public var hash: String?
    public var description: String?
    /// What the security scan noticed in its SKILL.md (empty when nothing, and in a light read).
    public var findings: [SecurityFinding]

    public init(name: String, path: String, isLink: Bool, linkTarget: String? = nil, realPath: String? = nil,
                hash: String? = nil, description: String? = nil, findings: [SecurityFinding] = []) {
        self.name = name
        self.path = path
        self.isLink = isLink
        self.linkTarget = linkTarget
        self.realPath = realPath
        self.hash = hash
        self.description = description
        self.findings = findings
    }

    /// A link whose target is gone.
    public var isBroken: Bool { realPath == nil }
}

/// What a path holds right now (a link is not followed).
public enum SkillPathState: Equatable {
    case missing
    case file
    case folder
    /// A symbolic link and where it points (nil when that cannot be read).
    case link(target: String?)
}

/// A linked worktree and the repo whose main checkout it belongs to (from the Workspace scan).
public struct SkillWorktreeRef: Equatable {
    public var path: String
    public var repoPath: String

    public init(path: String, repoPath: String) {
        self.path = path
        self.repoPath = repoPath
    }
}

/// A Claude account folder a skill can be linked into.
public struct SkillAccountRef: Equatable {
    public var label: String
    public var claudeDir: String

    public init(label: String, claudeDir: String) {
        self.label = label
        self.claudeDir = claudeDir
    }
}

/// Facts read from the disk, handed to the pure inventory rules (they do no file work).
public struct SkillFacts: Equatable {
    /// Absolute path of a skill folder -> its real path (no link left in it). A missing key means the
    /// path is unknown or broken.
    public var realPaths: [String: String]
    /// Skill folders that are themselves symbolic links.
    public var linkPaths: Set<String>
    /// Repo (main checkout) -> when it last changed.
    public var repoDates: [String: Date]

    public init(realPaths: [String: String] = [:], linkPaths: Set<String> = [], repoDates: [String: Date] = [:]) {
        self.realPaths = realPaths
        self.linkPaths = linkPaths
        self.repoDates = repoDates
    }

    public static let empty = SkillFacts()
}

// MARK: - Status and inventory

/// Where one skill name stands.
public enum GlobalSkillStatus: String, Equatable {
    /// A real folder or a link in ~/.agents/skills.
    case global
    /// Lives somewhere, not shared yet.
    case notGlobal
    /// Two or more places have this name with different content, and nothing is global yet. Never
    /// shared automatically: the user picks one.
    case conflict
    /// The global entry is a link whose target is gone.
    case brokenLink
    /// Not global yet, and the scan found something critical in it. Needs an explicit confirm.
    case blocked
}

/// One skill name, with every place it lives.
public struct GlobalSkillEntry: Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var description: String?
    public var status: GlobalSkillStatus
    /// Every place (one per real folder), in the stable order. The first is the one a link points at.
    public var sources: [SkillSource]
    /// The entry in ~/.agents/skills, when there is one.
    public var global: GlobalFolderEntry?
    /// True when the ledger says Keel made the global link and it still points where the ledger says.
    public var globalLinkMadeByKeel: Bool
    /// The place the global entry points at (a source), when that is known.
    public var linkedFrom: SkillSource?
    /// Other sources with the same content as the one that is linked (the same skill in two projects).
    public var sameElsewhere: [SkillSource]
    /// Sources with other content.
    public var differing: [SkillSource]
    /// "Codex", "Codex (Work)": Codex homes that also hold this name, so Codex loads it twice when it
    /// is global.
    public var alsoInCodex: [String]
    /// How many links Keel made into Claude accounts for it (that the ledger still lists).
    public var claudeLinkCount: Int
    /// The critical reasons of the GLOBAL entry (status `.global` only): the linked source's, else the
    /// scan of the SKILL.md in ~/.agents/skills. Empty for every other status.
    public var criticalReasons: [String]
    /// Labels of the Keel accounts whose Claude folder has nothing of this name yet (so "Link into Claude" can add
    /// it). An account with its own folder or link of the name is not listed: Keel never replaces it. The service
    /// fills it; the pure inventory leaves it empty.
    public var missingIn: [String]

    public init(name: String, description: String? = nil, status: GlobalSkillStatus, sources: [SkillSource],
                global: GlobalFolderEntry? = nil, globalLinkMadeByKeel: Bool = false, linkedFrom: SkillSource? = nil,
                sameElsewhere: [SkillSource] = [], differing: [SkillSource] = [], alsoInCodex: [String] = [],
                claudeLinkCount: Int = 0, criticalReasons: [String] = [], missingIn: [String] = []) {
        self.name = name
        self.description = description
        self.status = status
        self.sources = sources
        self.global = global
        self.globalLinkMadeByKeel = globalLinkMadeByKeel
        self.linkedFrom = linkedFrom
        self.sameElsewhere = sameElsewhere
        self.differing = differing
        self.alsoInCodex = alsoInCodex
        self.claudeLinkCount = claudeLinkCount
        self.criticalReasons = criticalReasons
        self.missingIn = missingIn
    }

    /// The source a new link would point at (the first in the stable order).
    public var primary: SkillSource? { sources.first }

    /// True when the global entry has a critical finding. Such an entry is never linked into more accounts
    /// on its own.
    public var hasCriticalFinding: Bool { !criticalReasons.isEmpty }
}

/// Whose a skill is, for the Make all card's ticks (see GlobalSkillsOwner.swift).
public enum SkillOwner: Equatable {
    /// The user's: in their own agent folder, last changed by their git email, or never committed.
    case you
    /// The newest commit that touched it has another author.
    case someoneElse
    /// Git could not say (no email, a local-only email, an error): the safe direction is unticked.
    case unknown
}

/// Every skill name Keel knows about, in name order.
public struct SkillInventory: Equatable {
    public var entries: [GlobalSkillEntry]

    public init(entries: [GlobalSkillEntry]) {
        self.entries = entries
    }

    public static let empty = SkillInventory(entries: [])

    /// The entry for a name, compared without case (APFS finds `deploy` when the folder is `Deploy`).
    public func entry(named name: String) -> GlobalSkillEntry? {
        let wanted = name.lowercased()
        return entries.first { $0.name.lowercased() == wanted }
    }

    /// The skills that are shared now (a broken link is not counted).
    public var globalCount: Int { entries.filter { $0.status == .global }.count }

    /// Global skills that are not in every Claude account of Keel (the service fills `missingIn`).
    public var missingCount: Int {
        entries.filter { $0.status == GlobalSkillStatus.global && !$0.missingIn.isEmpty }.count
    }

    /// Skills "Make all skills global" would link: not global, one version, nothing critical.
    public var readyToMake: [GlobalSkillEntry] { entries.filter { $0.status == .notGlobal } }
    public var conflicts: [GlobalSkillEntry] { entries.filter { $0.status == .conflict } }
    public var blocked: [GlobalSkillEntry] { entries.filter { $0.status == .blocked } }
    public var broken: [GlobalSkillEntry] { entries.filter { $0.status == .brokenLink } }
}
