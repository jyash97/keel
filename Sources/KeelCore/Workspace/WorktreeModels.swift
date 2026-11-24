// WorktreeModels.swift
// Layer: KeelCore / Workspace / models.
// Git worktree values: the raw parsed form, the fully analysed Worktree, and the scan report.
import Foundation

/// A worktree exactly as `git worktree list --porcelain` described it.
public struct RawWorktree: Equatable {
    public var path: String
    public var head: String
    public var branch: String?
    public var isDetached: Bool
    public var isLocked: Bool
    public var lockReason: String?
    public var isPrunable: Bool
    public var pruneReason: String?

    public init(path: String, head: String = "", branch: String? = nil, isDetached: Bool = false,
                isLocked: Bool = false, lockReason: String? = nil,
                isPrunable: Bool = false, pruneReason: String? = nil) {
        self.path = path
        self.head = head
        self.branch = branch
        self.isDetached = isDetached
        self.isLocked = isLocked
        self.lockReason = lockReason
        self.isPrunable = isPrunable
        self.pruneReason = pruneReason
    }
}

/// A linked worktree after Keel inspected it.
public struct Worktree: Equatable, Identifiable, Codable {
    public var id: String { path }
    public var path: String
    public var repoPath: String
    public var repoName: String
    public var branch: String?
    public var head: String
    public var isMerged: Bool
    public var isDirty: Bool
    public var isLocked: Bool
    public var isPrunable: Bool
    public var inUse: Bool
    /// Name of one process whose working directory is inside this worktree, when `inUse`.
    public var inUseBy: String?
    public var localOnlyCommits: Int
    /// Number of changed or untracked files (lines of `git status --porcelain`).
    public var dirtyFileCount: Int
    public var lastActivity: Date?
    /// Non-nil means Keel will never offer to delete this worktree.
    public var protectionReason: String?
    public var isStale: Bool
    /// Why it is stale, e.g. "merged · idle 9 d".
    public var staleReason: String?
    /// Allocated bytes on disk; nil until the size pass has reached this worktree.
    public var sizeBytes: UInt64?
    /// Part of `sizeBytes` that lives inside node_modules folders.
    public var nodeModulesBytes: UInt64?
    /// The repo's default branch as a full ref ("refs/remotes/origin/main"), nil when none was found.
    /// Used so Keel never deletes that branch (see `StaleRules.branchToDelete`).
    public var defaultBranch: String?
    /// The repo defines its own git filters (programs git would run on files), so Keel did not run
    /// `git status` or `git stash` here and never offers to remove this worktree (see GitFilterRules).
    public var repoHasOwnFilters: Bool
    /// The worktree has checked-out submodules. Keel never runs git inside a submodule (its config
    /// and attributes are not checked), and `git stash` ignores submodules, so such a worktree is
    /// protected and Keel does not remove it.
    public var hasSubmodules: Bool

    public init(path: String, repoPath: String, repoName: String, branch: String?, head: String,
                isMerged: Bool, isDirty: Bool, isLocked: Bool, isPrunable: Bool, inUse: Bool,
                localOnlyCommits: Int, lastActivity: Date?, protectionReason: String?,
                isStale: Bool, staleReason: String?,
                sizeBytes: UInt64? = nil, nodeModulesBytes: UInt64? = nil, dirtyFileCount: Int = 0, inUseBy: String? = nil,
                defaultBranch: String? = nil, repoHasOwnFilters: Bool = false, hasSubmodules: Bool = false) {
        self.defaultBranch = defaultBranch
        self.repoHasOwnFilters = repoHasOwnFilters
        self.hasSubmodules = hasSubmodules
        self.inUseBy = inUseBy
        self.dirtyFileCount = dirtyFileCount
        self.path = path
        self.repoPath = repoPath
        self.repoName = repoName
        self.branch = branch
        self.head = head
        self.isMerged = isMerged
        self.isDirty = isDirty
        self.isLocked = isLocked
        self.isPrunable = isPrunable
        self.inUse = inUse
        self.localOnlyCommits = localOnlyCommits
        self.lastActivity = lastActivity
        self.protectionReason = protectionReason
        self.isStale = isStale
        self.staleReason = staleReason
        self.sizeBytes = sizeBytes
        self.nodeModulesBytes = nodeModulesBytes
    }

    public var folderName: String { URL(fileURLWithPath: path).lastPathComponent }

    // MARK: - Saving to the workspace cache
    //
    // Tolerant on purpose: a cache written by an older or newer Keel still loads. Missing keys get
    // safe defaults (not merged, not stale, no size), and unknown keys are ignored, so adding a
    // field in a later version never throws the whole cache away.

    private enum CodingKeys: String, CodingKey {
        case path, repoPath, repoName, branch, head, isMerged, isDirty, isLocked, isPrunable, inUse
        case inUseBy, localOnlyCommits, dirtyFileCount, lastActivity, protectionReason, isStale
        case staleReason, sizeBytes, nodeModulesBytes, defaultBranch, repoHasOwnFilters, hasSubmodules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys) -> Bool { ((try? c.decodeIfPresent(Bool.self, forKey: key)) ?? nil) ?? false }
        func text(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        func bytes(_ key: CodingKeys) -> UInt64? { (try? c.decodeIfPresent(UInt64.self, forKey: key)) ?? nil }
        func count(_ key: CodingKeys) -> Int { ((try? c.decodeIfPresent(Int.self, forKey: key)) ?? nil) ?? 0 }
        // path and repoPath identify the worktree; without them the entry is useless.
        let path = try c.decode(String.self, forKey: .path)
        let repoPath = try c.decode(String.self, forKey: .repoPath)
        self.init(path: path, repoPath: repoPath,
                  repoName: text(.repoName) ?? URL(fileURLWithPath: repoPath).lastPathComponent,
                  branch: text(.branch), head: text(.head) ?? "",
                  isMerged: flag(.isMerged), isDirty: flag(.isDirty), isLocked: flag(.isLocked),
                  isPrunable: flag(.isPrunable), inUse: flag(.inUse),
                  localOnlyCommits: count(.localOnlyCommits),
                  lastActivity: (try? c.decodeIfPresent(Date.self, forKey: .lastActivity)) ?? nil,
                  protectionReason: text(.protectionReason), isStale: flag(.isStale),
                  staleReason: text(.staleReason), sizeBytes: bytes(.sizeBytes),
                  nodeModulesBytes: bytes(.nodeModulesBytes), dirtyFileCount: count(.dirtyFileCount),
                  inUseBy: text(.inUseBy), defaultBranch: text(.defaultBranch),
                  // Missing in a cache from an older build: assume the cautious answer until the rescan.
                  repoHasOwnFilters: ((try? c.decodeIfPresent(Bool.self, forKey: .repoHasOwnFilters)) ?? nil) ?? true,
                  hasSubmodules: ((try? c.decodeIfPresent(Bool.self, forKey: .hasSubmodules)) ?? nil) ?? true)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(path, forKey: .path)
        try c.encode(repoPath, forKey: .repoPath)
        try c.encode(repoName, forKey: .repoName)
        try c.encodeIfPresent(branch, forKey: .branch)
        try c.encode(head, forKey: .head)
        try c.encode(isMerged, forKey: .isMerged)
        try c.encode(isDirty, forKey: .isDirty)
        try c.encode(isLocked, forKey: .isLocked)
        try c.encode(isPrunable, forKey: .isPrunable)
        try c.encode(inUse, forKey: .inUse)
        try c.encodeIfPresent(inUseBy, forKey: .inUseBy)
        try c.encode(localOnlyCommits, forKey: .localOnlyCommits)
        try c.encode(dirtyFileCount, forKey: .dirtyFileCount)
        try c.encodeIfPresent(lastActivity, forKey: .lastActivity)
        try c.encodeIfPresent(protectionReason, forKey: .protectionReason)
        try c.encode(isStale, forKey: .isStale)
        try c.encodeIfPresent(staleReason, forKey: .staleReason)
        try c.encodeIfPresent(sizeBytes, forKey: .sizeBytes)
        try c.encodeIfPresent(nodeModulesBytes, forKey: .nodeModulesBytes)
        try c.encodeIfPresent(defaultBranch, forKey: .defaultBranch)
        try c.encode(repoHasOwnFilters, forKey: .repoHasOwnFilters)
        try c.encode(hasSubmodules, forKey: .hasSubmodules)
    }
}

/// The result of one workspace scan.
public struct WorktreeReport: Equatable, Codable {
    public var worktrees: [Worktree]
    public var repoCount: Int
    /// Every repo the scan found under the scan roots, including those without a linked worktree
    /// (the main checkout is not listed in `worktrees`). The Library tab reads its repo files from
    /// these; nothing is crawled again for it.
    public var repoPaths: [String]
    public var scannedAt: Date
    /// Scan folders (or protected places met on the way, like ~/Desktop) the scan could not read because
    /// permission was denied. Anything in them is missing from `worktrees`; the Cleanup tab says so.
    /// Not saved in the workspace cache: whether macOS lets Keel read a folder can change at any time (System
    /// Settings, Ask again), so only a scan of this run says it. A report loaded from the cache has none.
    public var blocked: [BlockedFolder]

    public init(worktrees: [Worktree], repoCount: Int, repoPaths: [String] = [], scannedAt: Date,
                blocked: [BlockedFolder] = []) {
        self.worktrees = worktrees
        self.repoCount = repoCount
        self.repoPaths = repoPaths
        self.scannedAt = scannedAt
        self.blocked = blocked
    }

    public static let empty = WorktreeReport(worktrees: [], repoCount: 0, repoPaths: [],
                                             scannedAt: Date(timeIntervalSince1970: 0))

    // MARK: - Saving to the workspace cache
    //
    // A cache written before `repoPaths` existed still loads (the list is then empty until the next
    // scan); otherwise the Workspace tab would come up empty after the update.
    // `blocked` is neither written nor read (see its comment); `encode(to:)` is spelled out so that stays so.

    private enum CodingKeys: String, CodingKey {
        case worktrees, repoCount, repoPaths, scannedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list = try c.decode([Worktree].self, forKey: .worktrees)
        let count = try c.decode(Int.self, forKey: .repoCount)
        let paths: [String]? = try c.decodeIfPresent([String].self, forKey: .repoPaths)
        let when = try c.decode(Date.self, forKey: .scannedAt)
        self.init(worktrees: list, repoCount: count, repoPaths: paths ?? [], scannedAt: when)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(worktrees, forKey: .worktrees)
        try c.encode(repoCount, forKey: .repoCount)
        try c.encode(repoPaths, forKey: .repoPaths)
        try c.encode(scannedAt, forKey: .scannedAt)
    }

    public var stale: [Worktree] { worktrees.filter { $0.isStale } }
    public var protected: [Worktree] { worktrees.filter { $0.protectionReason != nil } }
}
