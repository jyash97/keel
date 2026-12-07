// WorktreeActions.swift
// Layer: KeelCore / Workspace / services.
// The destructive workspace actions. The UI always asks for confirmation before calling these.
// Old (stale) worktrees are moved to the Trash by default (`.trash`) or deleted for good (`.deleteNow`, a choice
// on the Cleanup tab: rename to a hidden sibling, drop git's record, then `rm -rf` of the renamed folder, see
// DeletingFolders). Either way every safety re-check below runs first. node_modules folders and protected
// worktrees always go to the Trash. Branches stay unless the person ticked "Delete merged PR branches"
// (`Config.deleteMergedBranches`); then merged ones are removed only with `git branch -d` (which refuses to delete
// unmerged work), and never the repo's default branch (see StaleRules.branchToDelete).
// Blocking: run on a background queue.
import Foundation

/// What happens to the folder of an old worktree that passed every check (the Cleanup tab's choice).
public enum WorktreeRemovalMode: String, Codable, Equatable, CaseIterable {
    /// Rename to a hidden sibling at once, delete it with `rm -rf` in the background ("Delete for good").
    case deleteNow = "delete"
    /// Move to the Trash with `FileManager.trashItem`. The default ("Move to Trash").
    case trash
}

public struct TrashOutcome: Equatable {
    /// How many worktree folders left their place (deleted, or moved to the Trash). "Trashed" is the older name.
    public var trashed: Int
    public var skipped: [String]       // human-readable reasons, one per skipped item
    public var branchesDeleted: Int
    /// Paths of the worktrees that were actually removed from their place (for the "freed N GB" message).
    public var trashedPaths: [String]
    /// Of `trashedPaths`: those whose git record could not be removed (git refused). The folder is gone, so
    /// the scan would list them as "deleted folders still listed by git".
    public var keptRecordPaths: [String]
    /// `.deleteNow` only: the renamed folders still to delete. Hand them to `finishDeleting` (or
    /// `DeletingFolders.deleteInBackground`) once the screen has been updated.
    public var pendingDeletions: [PendingDeletion]

    public init(trashed: Int, skipped: [String], branchesDeleted: Int, trashedPaths: [String] = [],
                keptRecordPaths: [String] = [], pendingDeletions: [PendingDeletion] = []) {
        self.trashed = trashed
        self.skipped = skipped
        self.branchesDeleted = branchesDeleted
        self.trashedPaths = trashedPaths
        self.keptRecordPaths = keptRecordPaths
        self.pendingDeletions = pendingDeletions
    }
}

/// What "move node_modules to the Trash" really did.
public struct NodeModulesOutcome: Equatable {
    /// How many node_modules folders were moved.
    public var moved: Int
    /// Sum of `nodeModulesBytes` of the worktrees where at least one folder was moved.
    public var bytes: UInt64
    /// Paths of the worktrees where at least one folder was moved.
    public var movedPaths: [String]
    /// "<folder>: <why>" for each worktree that was left alone because it did not confirm it is a worktree of
    /// its repo (`WorktreeIdentity`).
    public var skipped: [String]

    public init(moved: Int, bytes: UInt64, movedPaths: [String] = [], skipped: [String] = []) {
        self.moved = moved
        self.bytes = bytes
        self.movedPaths = movedPaths
        self.skipped = skipped
    }
}

/// Nested worktrees: moving or deleting a folder takes everything inside it along, so a worktree (or repo)
/// that lives inside another one must stop the outer one from being removed. `liveList` reads git's list again
/// right before a removal, for the nesting check and for worktrees locked since the scan.
public enum WorktreeNesting {
    /// True when one of `known` (worktree and repo paths from the scan) is inside `path`.
    public static func containsOther(_ path: String, known: [String]) -> Bool {
        let prefix = path.hasSuffix("/") ? path : path + "/"
        return known.contains { $0 != path && $0.hasPrefix(prefix) }
    }

    /// The skip reason for a worktree that git now lists as locked although the scan saw it unlocked.
    public static let lockedSinceScanReason = "locked since the scan"
    /// The skip reason when git cannot list the repo's worktrees right before a removal.
    public static let listFailedReason = "could not ask git about its worktrees"

    /// What git lists for one repo right now, read right before a removal: a worktree may have been added
    /// (for example by an agent that started inside the folder) or locked since the scan.
    public struct LiveList: Equatable {
        /// Every listed worktree, the main checkout first.
        public var paths: [String]
        /// The listed worktrees that are locked (`git worktree lock`).
        public var lockedPaths: Set<String>
    }

    /// Runs `git worktree list --porcelain` in the repo. nil when git cannot answer.
    public static func liveList(repo: String) -> LiveList? {
        let list = Shell.git(repo, ["worktree", "list", "--porcelain"])
        return list.ok ? parseLiveList(list.stdout) : nil
    }

    /// Pure: the `LiveList` in the output of `git worktree list --porcelain`.
    public static func parseLiveList(_ porcelain: String) -> LiveList {
        let paths = porcelain.components(separatedBy: "\n")
            .filter { $0.hasPrefix("worktree ") }
            .map { String($0.dropFirst("worktree ".count)) }
        // The parser drops the main checkout, which git never lets anyone lock.
        let locked = WorktreePorcelainParser.parse(porcelain).filter { $0.isLocked }.map { $0.path }
        return LiveList(paths: paths, lockedPaths: Set(locked))
    }
}

/// Proof that a folder really is a linked worktree of the repo, asked right before anything is removed.
/// `git worktree list` takes each path from `.git/worktrees/<name>/gitdir` without checking that the folder
/// points back. A stale or crafted gitdir file (a repo restored from a backup, a project unpacked from a
/// zip with its `.git`) can name ANY other repo, or a subfolder of the main checkout, and the "clean, same
/// commit" checks would then pass for that other folder. So the folder itself must answer: its top level
/// is exactly this path, its git folder is one of this repo's `worktrees/` folders, and its common git
/// folder is this repo's.
public enum WorktreeIdentity {
    /// Run inside the worktree folder: top level, git folder, common git folder (one per line, absolute).
    /// A git older than 2.31 does not know `--path-format` and the answer cannot match: nothing is removed.
    public static let folderArguments = ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-dir",
                                         "--git-common-dir"]
    /// The skip reason when the folder does not confirm it.
    public static let notConfirmedReason = "not confirmed as a worktree of this repo"
    /// Run in the main repo: its common git folder.
    public static let repoArguments = ["rev-parse", "--path-format=absolute", "--git-common-dir"]

    /// Pure: true when the answers say `path` is the top of a linked worktree of the repo whose common git
    /// folder is `repoCommonDir`. `resolve` makes paths comparable (symbolic links, `/private`).
    public static func isLinkedWorktree(path: String, folderAnswer: String, repoCommonDir: String,
                                        resolve: (String) -> String = WorktreeIdentity.resolve) -> Bool {
        let lines = folderAnswer.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            .filter { !$0.isEmpty }
        guard lines.count == 3, lines.allSatisfy({ $0.hasPrefix("/") }),
              path.hasPrefix("/"), repoCommonDir.hasPrefix("/") else { return false }
        let top = resolve(lines[0]), gitDir = resolve(lines[1]), common = resolve(lines[2])
        let wanted = resolve(repoCommonDir)
        guard top == resolve(path), common == wanted else { return false }
        // A linked worktree's git folder is <common>/worktrees/<one name>; the main checkout's is <common>.
        let prefix = common + "/worktrees/"
        guard gitDir.hasPrefix(prefix) else { return false }
        let name = gitDir.dropFirst(prefix.count)
        return !name.isEmpty && !name.contains("/")
    }

    /// Asks git (in the folder and in the repo). False when either cannot answer.
    public static func verify(_ wt: Worktree) -> Bool {
        let repo = Shell.git(wt.repoPath, repoArguments)
        let folder = Shell.git(wt.path, folderArguments)
        guard repo.ok, folder.ok else { return false }
        return isLinkedWorktree(path: wt.path, folderAnswer: folder.stdout, repoCommonDir: repo.trimmed)
    }

    public static func resolve(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
}

public final class WorktreeActions {
    public init() {}

    /// Moves worktree folders to the Trash (the older behaviour; see `removeWorktrees` for the setting).
    public func trashWorktrees(_ worktrees: [Worktree], knownPaths: [String] = [],
                               deleteMergedBranches: Bool = false) -> TrashOutcome {
        removeWorktrees(worktrees, knownPaths: knownPaths, mode: .trash, deleteMergedBranches: deleteMergedBranches)
    }

    /// Removes old worktree folders, then git's records of exactly those folders, then, only when
    /// `deleteMergedBranches` is true (the person ticked "Delete merged PR branches"), their merged branches.
    /// With it false (the default) every branch stays: the worktree only leaves this Mac's disk.
    /// `knownPaths` are every worktree and repo path from the scan: a worktree that contains one of them is
    /// skipped, since removing it would take the inner one along.
    /// With `.deleteNow` a folder is only RENAMED here (instant); the outcome lists the renamed folders in
    /// `pendingDeletions` and the caller deletes them afterwards (`finishDeleting`), so the screen need not wait.
    public func removeWorktrees(_ worktrees: [Worktree], knownPaths: [String] = [],
                                mode: WorktreeRemovalMode, deleteMergedBranches: Bool = false) -> TrashOutcome {
        var removed: [Worktree] = []
        var pending: [PendingDeletion] = []
        var skipped: [String] = []
        let cwds = ProcessScanner.userCwds()

        for wt in worktrees {
            // Only stale, unprotected linked worktrees whose folder exists are ever removed.
            guard isEligible(wt) else {
                skipped.append("\(wt.folderName): protected")
                continue
            }
            // Re-check right before deleting: the scan may be minutes old.
            if isInUse(wt.path, cwds: cwds) {
                skipped.append("\(wt.folderName): open in a terminal or editor")
                continue
            }
            // The folder must itself say it is a linked worktree of this repo (see WorktreeIdentity).
            if !WorktreeIdentity.verify(wt) {
                skipped.append("\(wt.folderName): \(WorktreeIdentity.notConfirmedReason)")
                continue
            }
            // Same commit as at scan time (no new commits) and no uncommitted or untracked changes.
            let head = Shell.git(wt.path, ["rev-parse", "HEAD"])
            let status = Shell.git(wt.path, GitFilterRules.statusArguments)
            if !head.ok || head.trimmed != wt.head || !status.ok || !status.stdout.isEmpty {
                skipped.append("\(wt.folderName): changed since the scan")
                continue
            }
            // Commits that exist only here (a remote branch may have been deleted since the scan).
            if !wt.isMerged {
                let unpushed = Shell.git(wt.path, ["rev-list", "--count", "HEAD", "--not", "--remotes"])
                if !unpushed.ok || Int(unpushed.trimmed) != 0 {
                    skipped.append("\(wt.folderName): changed since the scan")
                    continue
                }
            }
            // What git lists now: a worktree locked since the scan is left alone (git would also refuse to drop
            // its record, so the folder would go and the record stay), and so is one with another inside it.
            guard let live = WorktreeNesting.liveList(repo: wt.repoPath) else {
                skipped.append("\(wt.folderName): \(WorktreeNesting.listFailedReason)")
                continue
            }
            if live.lockedPaths.contains(wt.path) {
                skipped.append("\(wt.folderName): \(WorktreeNesting.lockedSinceScanReason)")
                continue
            }
            if WorktreeNesting.containsOther(wt.path, known: knownPaths + live.paths) {
                skipped.append("\(wt.folderName): another worktree or repo is inside it")
                continue
            }
            switch mode {
            case .trash:
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: wt.path), resultingItemURL: nil)
                    removed.append(wt)
                } catch {
                    skipped.append("\(wt.folderName): \(error.localizedDescription)")
                }
            case .deleteNow:
                switch hideForDeletion(wt.path) {
                case .success(let item):
                    removed.append(wt)
                    pending.append(item)
                case .failure(let problem):
                    skipped.append("\(wt.folderName): \(problem.reason)")
                }
            }
        }

        // git still has a record of each folder that left its place. Remove exactly those records (never
        // the repo-wide `git worktree prune`, which would also drop records the user did not confirm).
        // This comes before the branch step: `git branch -d` refuses while a record still has the
        // branch checked out. If git refuses, the record stays and shows up as prunable next scan.
        var keptRecords: [String] = []
        for wt in removed {
            if !WorktreeRecords.remove(wt) { keptRecords.append(wt.path) }
        }

        // Only when the person ticked "Delete merged PR branches": delete the branch of each merged worktree.
        // -d (never -D) refuses if it is not merged. `--` keeps a
        // name from a (possibly crafted) record from ever being read as an option.
        // `branchToDelete` also refuses the repo's default branch (and main / master / develop ...):
        // a worktree sitting on `main` counts as "merged", but that branch must stay.
        var branchesDeleted = 0
        for wt in removed where deleteMergedBranches {
            if let branch = StaleRules.branchToDelete(branch: wt.branch, isMerged: wt.isMerged, defaultRef: wt.defaultBranch),
               Shell.git(wt.repoPath, ["branch", "-d", "--", branch]).ok {
                branchesDeleted += 1
            }
        }
        return TrashOutcome(trashed: removed.count, skipped: skipped, branchesDeleted: branchesDeleted,
                            trashedPaths: removed.map { $0.path }, keptRecordPaths: keptRecords,
                            pendingDeletions: pending)
    }

    /// Deletes the folders `removeWorktrees(..., mode: .deleteNow)` renamed, one after the other, and returns how
    /// many are gone. Blocking: run it on a background queue (the app uses `DeletingFolders.deleteInBackground`).
    @discardableResult
    public func finishDeleting(_ outcome: TrashOutcome, home: String = NSHomeDirectory()) -> Int {
        outcome.pendingDeletions.filter {
            DeletingFolders.delete($0.path, expectedParent: $0.parent, home: home)
        }.count
    }

    /// Why a folder could not be renamed for deletion.
    struct HideProblem: Error {
        var reason: String
    }

    /// Renames the worktree folder to `.<name>.keel-deleting-<8 hex>` in the same parent folder. One rename on
    /// one volume: atomic and instant, whatever the size. Refuses a symbolic link and never replaces a thing.
    func hideForDeletion(_ path: String) -> Result<PendingDeletion, HideProblem> {
        let fm = FileManager.default
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        guard let attributes = try? fm.attributesOfItem(atPath: path) else {
            return .failure(HideProblem(reason: "folder not found"))
        }
        if (attributes[.type] as? FileAttributeType) == .typeSymbolicLink {
            return .failure(HideProblem(reason: "it is a link, not a folder"))
        }
        for _ in 0..<3 {
            let target = parent + "/" + DeletingFolders.hiddenName(for: name)
            if fm.fileExists(atPath: target) { continue }
            do {
                try fm.moveItem(atPath: path, toPath: target)
                return .success(PendingDeletion(path: target, parent: parent))
            } catch {
                return .failure(HideProblem(reason: error.localizedDescription))
            }
        }
        return .failure(HideProblem(reason: "could not pick a free name"))
    }

    /// Moves every outermost node_modules folder inside the given worktrees to the Trash.
    /// Reports how many folders were moved and how many bytes they held (as measured by the scan).
    /// The same identity check as removal runs first: the folder must itself say it is a linked worktree of its
    /// repo (`WorktreeIdentity`), else it is skipped. Each node_modules must be a real folder below that worktree,
    /// reached through no link (`ownNodeModulesPath`), checked right before it moves.
    public func trashNodeModules(in worktrees: [Worktree]) -> NodeModulesOutcome {
        var moved = 0
        var bytes: UInt64 = 0
        var movedPaths: [String] = []
        var skipped: [String] = []
        let cwds = ProcessScanner.userCwds()
        for wt in worktrees where isEligible(wt) && !isInUse(wt.path, cwds: cwds) {
            if !WorktreeIdentity.verify(wt) {
                skipped.append("\(wt.folderName): \(WorktreeIdentity.notConfirmedReason)")
                continue
            }
            var movedHere = 0
            for relative in findNodeModules(in: wt.path) {
                guard let path = WorktreeActions.ownNodeModulesPath(relative, in: wt.path) else { continue }
                let url = URL(fileURLWithPath: path, isDirectory: true)
                if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { movedHere += 1 }
            }
            if movedHere > 0 {
                moved += movedHere
                bytes += wt.nodeModulesBytes ?? 0
                movedPaths.append(wt.path)
            }
        }
        return NodeModulesOutcome(moved: moved, bytes: bytes, movedPaths: movedPaths, skipped: skipped)
    }

    /// The full path of the node_modules folder at `relative` inside the worktree at `root`, or nil unless it is a
    /// real folder named node_modules (by `lstat`: a link is refused), below the worktree, and reached through no
    /// link on the way: resolving every link in the full path gives exactly the resolved worktree plus `relative`.
    static func ownNodeModulesPath(_ relative: String, in root: String) -> String? {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard root.hasPrefix("/"), parts.last == "node_modules",
              !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        let path = (root.hasSuffix("/") ? root : root + "/") + relative
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              (attributes[.type] as? FileAttributeType) == .typeDirectory else { return nil }
        guard WorktreeIdentity.resolve(path) == WorktreeIdentity.resolve(root) + "/" + relative else { return nil }
        return path
    }

    /// Removes exactly these records of deleted folders (the ones the confirm card listed), one
    /// by one. Records on a drive that is not connected, locked records and folders that came back
    /// are skipped. A detached worktree keeps its commits on a `keel-rescue/...` branch.
    public func pruneRecords(_ records: [Worktree], now: Date = Date()) -> PruneOutcome {
        WorktreeRecords.prune(records, now: now)
    }

    // MARK: - Helpers

    /// Defensive filter: the UI only offers stale worktrees, but never act on anything else.
    private func isEligible(_ wt: Worktree) -> Bool {
        wt.isStale && wt.protectionReason == nil && !wt.isPrunable && !wt.inUse && wt.path != wt.repoPath
    }

    /// True when some process of the user has its working directory inside the folder.
    private func isInUse(_ path: String, cwds: [String]) -> Bool {
        cwds.contains { $0 == path || $0.hasPrefix(path + "/") }
    }

    /// node_modules folders (paths relative to `path`), without descending into them (nested ones go with their
    /// parent) and without looking inside .git. The path enumerator never follows a link, and its attributes
    /// describe the item itself, so a link named node_modules (or a link to a folder that holds one) is not listed.
    private func findNodeModules(in path: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: path) else { return [] }
        var found: [String] = []
        while let relative = enumerator.nextObject() as? String {
            guard (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeDirectory else { continue }
            let name = (relative as NSString).lastPathComponent
            if name == ".git" {
                enumerator.skipDescendants()
            } else if name == "node_modules" {
                found.append(relative)
                enumerator.skipDescendants()
            }
        }
        return found
    }
}
