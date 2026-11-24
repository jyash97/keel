// WorktreeService.swift
// Layer: KeelCore / Workspace / services.
// Scans the configured folders for git repos, lists their linked worktrees and inspects each one
// (merged? dirty? unpushed commits? last activity? in use?). The decisions themselves are made by
// the pure StaleRules; this class only gathers facts by running read-only git commands.
// One exception to "only reads": a scan also deletes the hidden `.<name>.keel-deleting-<8 hex>` folders that an
// interrupted delete left in the folders it walks (and next to the worktrees it lists), on a queue of its own.
// Folders it could not read for lack of permission come back in `WorktreeReport.blocked` (see RepoDiscovery).
// Blocking: run it on a background queue.
import Foundation

public protocol WorktreeScanning {
    func scan(roots: [String], staleDays: Int, now: Date) -> WorktreeReport
}

public final class WorktreeService: WorktreeScanning {
    public init() {}

    public func scan(roots: [String], staleDays: Int, now: Date) -> WorktreeReport {
        let (repos, leftovers, blocked) = RepoDiscovery.discover(roots: roots)
        DeletingFolders.deleteInBackground(leftovers)
        // One pass over all processes tells us which folders are currently open somewhere.
        let cwds = ProcessScanner.userCwdOwners()

        var all: [Worktree] = []
        for repo in repos {
            all.append(contentsOf: inspectRepo(repo, staleDays: staleDays, now: now, cwds: cwds))
        }
        all.sort { ($0.repoName, $0.path) < ($1.repoName, $1.path) }
        return WorktreeReport(worktrees: all, repoCount: repos.count, repoPaths: repos, scannedAt: now,
                              blocked: blocked)
    }

    // MARK: - One repository

    private func inspectRepo(_ repo: String, staleDays: Int, now: Date, cwds: [(path: String, name: String)]) -> [Worktree] {
        let list = Shell.git(repo, ["worktree", "list", "--porcelain"])
        guard list.ok else { return [] }
        // A folder named like Keel's half-deleted ones is never listed as a worktree.
        let raws = WorktreePorcelainParser.parse(list.stdout).filter {
            !DeletingFolders.isLeftoverName(($0.path as NSString).lastPathComponent)
        }
        if raws.isEmpty { return [] }
        // Worktrees often live in one folder (`repo/.claude/worktrees/`): a delete that was cut short left its
        // hidden folder there. Those folders are swept like the ones the discovery walk met.
        let parents = Set(raws.filter { $0.path != repo }.map { ($0.path as NSString).deletingLastPathComponent })
        for parent in parents {
            DeletingFolders.deleteInBackground(DeletingFolders.leftovers(in: parent))
        }

        let defaultRef = findDefaultRef(repo)
        let repoName = URL(fileURLWithPath: repo).lastPathComponent
        // Only for worktrees whose folder is gone (git cannot run there): the main checkout's answer.
        // Every other worktree is asked inside its own folder (see `inspect`).
        let repoFilters = repoDefinesOwnFilters(repo)
        return raws.map { inspect($0, repo: repo, repoName: repoName, defaultRef: defaultRef,
                                  repoFilters: repoFilters, staleDays: staleDays, now: now, cwds: cwds) }
    }

    /// Reads (never runs) the `filter.*` settings that apply in `dir` and checks which scope each
    /// one comes from. Asked inside each worktree so that its `config.worktree` is included.
    /// If git cannot answer, the answer is "yes, it has its own filters": the cautious one.
    private func repoDefinesOwnFilters(_ dir: String) -> Bool {
        let result = Shell.git(dir, GitFilterRules.listFiltersArguments)
        // Exit code 1 with no output means "no setting matches": nothing defined.
        if result.exitCode == 1 && !result.timedOut && result.trimmed.isEmpty { return false }
        if !result.ok { return true }
        return GitFilterRules.definesOwnFilters(configOutput: result.stdout)
    }

    /// True when the worktree has a checked-out submodule. Reads `.gitmodules` (never runs anything).
    /// If git cannot read it, the answer is "yes": the cautious one.
    private func populatedSubmodules(_ path: String) -> Bool {
        if !FileManager.default.fileExists(atPath: path + "/.gitmodules") { return false }
        let result = Shell.git(path, GitFilterRules.submodulePathsArguments)
        if result.exitCode == 1 && !result.timedOut && result.trimmed.isEmpty { return false }
        if !result.ok { return true }
        let folders = GitFilterRules.submodulePaths(configOutput: result.stdout)
        return folders.contains { FileManager.default.fileExists(atPath: path + "/" + $0 + "/.git") }
    }

    /// origin/HEAD if set, otherwise the first of main/master (local, then remote) that exists.
    private func findDefaultRef(_ repo: String) -> String? {
        let symbolic = Shell.git(repo, ["symbolic-ref", "-q", "refs/remotes/origin/HEAD"])
        if symbolic.ok, !symbolic.trimmed.isEmpty { return symbolic.trimmed }
        let candidates = ["refs/heads/main", "refs/heads/master", "refs/remotes/origin/main", "refs/remotes/origin/master"]
        for ref in candidates where Shell.git(repo, ["rev-parse", "--verify", "--quiet", ref]).ok {
            return ref
        }
        return nil
    }

    // MARK: - One worktree

    private func inspect(_ raw: RawWorktree, repo: String, repoName: String, defaultRef: String?,
                         repoFilters: Bool, staleDays: Int, now: Date,
                         cwds: [(path: String, name: String)]) -> Worktree {
        // The folder is gone: skip all git commands, only "prune records" applies.
        if raw.isPrunable {
            // A worktree on a drive that is not plugged in looks "deleted" to git. It is not: Keel
            // says so and never offers to remove its record.
            let unplugged = WorktreeRecords.driveNotConnected(raw.path)
            let reason: String? = unplugged ? WorktreeRecords.driveNotConnectedText : (raw.isLocked ? "locked" : nil)
            return Worktree(path: raw.path, repoPath: repo, repoName: repoName, branch: raw.branch, head: raw.head,
                            isMerged: false, isDirty: false, isLocked: raw.isLocked, isPrunable: true,
                            inUse: false, localOnlyCommits: 0, lastActivity: nil,
                            protectionReason: reason,
                            isStale: false,
                            staleReason: unplugged ? WorktreeRecords.driveNotConnectedText : "folder already deleted",
                            defaultBranch: defaultRef, repoHasOwnFilters: repoFilters)
        }

        // Does this worktree (its repo config, its config.worktree) define git filters of its own?
        // Does it have checked-out submodules? Both are decided before any `status` runs.
        let ownFilters = repoDefinesOwnFilters(raw.path)
        let hasSubs = !ownFilters && populatedSubmodules(raw.path)

        var checksFailed = false

        // Merged: is the worktree's HEAD already contained in the default branch?
        var merged = false
        if let ref = defaultRef, !raw.head.isEmpty {
            merged = Shell.git(repo, ["merge-base", "--is-ancestor", raw.head, ref]).exitCode == 0
        }

        // Dirty: any output from `status --porcelain` (untracked files count). `status` can run the
        // repo's clean filters, so it is skipped when the repo defines its own. It never looks
        // inside submodules (`--ignore-submodules=all`).
        // A failing or timed-out `status` is NOT reported as "uncommitted changes" (we do not know);
        // it makes the worktree "could not inspect", which is protected just the same.
        var statusOutput = ""
        var dirty = false
        var statusTimedOut = false
        if !ownFilters {
            let status = Shell.git(raw.path, GitFilterRules.statusArguments)
            if status.ok {
                statusOutput = status.stdout
                dirty = !status.stdout.isEmpty
            } else {
                checksFailed = true
                statusTimedOut = status.timedOut
            }
        }

        // Commits that exist only in this worktree's history (not on any remote).
        var localOnly = 0
        let count = Shell.git(raw.path, ["rev-list", "--count", "HEAD", "--not", "--remotes"])
        if count.ok, let n = Int(count.trimmed) { localOnly = n } else { checksFailed = true }

        let lastActivity = findLastActivity(raw.path)
        let owner = cwds.first { $0.path == raw.path || $0.path.hasPrefix(raw.path + "/") }
        let inUse = owner != nil

        let dirtyFiles = StaleRules.countPorcelainLines(statusOutput)
        var protection = StaleRules.protectionReason(dirty: dirty, locked: raw.isLocked,
                                                     merged: merged, localOnlyCommits: localOnly,
                                                     dirtyFiles: dirtyFiles)
        if protection == nil && ownFilters {
            protection = "\(StaleRules.couldNotInspect) (repo defines git filters)"
        } else if protection == nil && hasSubs {
            protection = "\(StaleRules.couldNotInspect) (has submodules)"
        } else if protection == nil && checksFailed {
            protection = statusTimedOut ? "\(StaleRules.couldNotInspect) (git timed out)" : StaleRules.couldNotInspect
        }

        let idle = StaleRules.idleDays(lastActivity: lastActivity, now: now)
        let stale = StaleRules.isStale(merged: merged, isProtected: protection != nil, inUse: inUse,
                                       prunable: false, idleDays: idle, staleDays: staleDays)
        return Worktree(path: raw.path, repoPath: repo, repoName: repoName, branch: raw.branch, head: raw.head,
                        isMerged: merged, isDirty: dirty, isLocked: raw.isLocked, isPrunable: false,
                        inUse: inUse, localOnlyCommits: localOnly, lastActivity: lastActivity,
                        protectionReason: protection, isStale: stale,
                        staleReason: stale ? StaleRules.staleReason(merged: merged, idleDays: idle) : nil,
                        dirtyFileCount: dirtyFiles, inUseBy: owner?.name,
                        defaultBranch: defaultRef, repoHasOwnFilters: ownFilters, hasSubmodules: hasSubs)
    }

    /// Newest of: last commit time, and the modification time of the worktree's private git
    /// files `index` and `HEAD` (they change when you commit, checkout or stage).
    private func findLastActivity(_ path: String) -> Date? {
        var dates: [Date] = []

        let log = Shell.git(path, ["log", "-1", "--format=%ct"])
        if log.ok, let seconds = TimeInterval(log.trimmed) {
            dates.append(Date(timeIntervalSince1970: seconds))
        }

        // In a linked worktree, ".git" is a file containing "gitdir: <path to admin folder>".
        if let text = try? String(contentsOfFile: path + "/.git", encoding: .utf8),
           text.hasPrefix("gitdir:") {
            let adminDir = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
            for name in ["index", "HEAD"] {
                let attrs = try? FileManager.default.attributesOfItem(atPath: adminDir + "/" + name)
                if let modified = attrs?[.modificationDate] as? Date { dates.append(modified) }
            }
        }
        return dates.max()
    }
}
