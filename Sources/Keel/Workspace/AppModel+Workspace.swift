// AppModel+Workspace.swift
// Layer: Features. Worktree scanning, size measuring and the workspace clean-up actions.
// Scans and actions run on background queues; results are published on the main thread. Actions update the
// list at once (optimistically) and never run a full scan afterwards.
import Foundation
import KeelCore

extension AppModel {

    /// The folders that are scanned: the user's list, or the default folders that exist.
    var scanRoots: [String] {
        config.scanRoots ?? Config.defaultScanRoots(home: paths.home)
    }

    // MARK: - Remembered scan (survives relaunches and updates)

    /// At launch: show the last scan at once (with its sizes), then refresh it in the background.
    /// Only git runs again; worktrees still at the same commit keep their measured size.
    func restoreWorkspaceFromCache() {
        let cache = workspaceCache
        worktreeQueue.async { [weak self] in
            guard let saved = cache.load() else { return }
            DispatchQueue.main.async {
                guard let self = self, !self.hasScannedWorktrees, !self.isScanningWorktrees else { return }
                for wt in saved.worktrees {
                    if let total = wt.sizeBytes {
                        self.worktreeSizeCache[wt.path] = (head: wt.head,
                                                           size: FolderSize(total: total, nodeModules: wt.nodeModulesBytes ?? 0))
                    }
                }
                self.worktrees = saved
                self.hasScannedWorktrees = true
                // Refresh a few seconds after launch, off the main thread, without re-measuring.
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.launchRefreshScan()
                }
            }
        }
    }

    /// The automatic refresh after launch. Not while a scan runs already (that would queue a needless second scan).
    /// While memory is very tight it waits (looked at again every minute): git in every repo on a Mac that is
    /// swapping only makes it worse, and the saved list stays on screen meanwhile. "Check again" still scans at once.
    private func launchRefreshScan() {
        guard !isScanningWorktrees else { return }
        if TickPacing.isVeryTight(memory.pressure) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.launchRefreshScan() }
            return
        }
        scanWorkspace(remeasure: false)
    }

    /// Writes the current scan to disk (off the main thread).
    func saveWorkspaceCache() {
        let report = worktrees
        let cache = workspaceCache
        worktreeQueue.async { cache.save(report) }
    }

    // MARK: - Scan

    /// Intent: scan the scan folders for worktrees (on demand only).
    /// - remeasure: true for the user's own "Rescan": forget the remembered folder sizes and measure
    ///   everything again. When something else asks (launch, the Now tab) it stays false: only git runs
    ///   again and worktrees at the same commit keep the size measured before. Cleanup actions do not scan.
    func scanWorkspace(remeasure: Bool = false, trigger: AnalyticsScanTrigger = .auto) {
        // A scan is already running and another caller asks for a fresh one: that scan may have read the
        // folders before something changed, so run one more when it ends.
        if isScanningWorktrees {
            rescanAfterCurrentScan = true
            return
        }
        guard !isWorkspaceBusy else { return }
        let roots = scanRoots
        guard !roots.isEmpty else { return }

        if remeasure { worktreeSizeCache.removeAll() }
        isScanningWorktrees = true
        sizingToken?.cancel()
        let staleDays = config.staleDays
        let started = Date()
        track(.workspaceScanStarted(trigger: trigger), at: started)

        worktreeQueue.async { [weak self] in
            guard let self = self else { return }
            let report = self.worktreeService.scan(roots: roots, staleDays: staleDays, now: Date())
            DispatchQueue.main.async { self.finishScan(report, startedAt: started) }
        }
    }

    private func finishScan(_ scanned: WorktreeReport, startedAt started: Date) {
        var report = scanned
        // Rows confirmed for removal while this scan ran stay off the list; their removal starts below. They
        // keep the data the person confirmed (the re-checks compare against it, so anything that changed since
        // is skipped); one this scan no longer finds is dropped, not removed.
        var waitingRows: [Worktree] = []
        if let waiting = removalAfterScan {
            let gone = Set(waiting.rows.map { $0.path })
            let found = Set(scanned.worktrees.map { $0.path })
            waitingRows = waiting.rows.filter { found.contains($0.path) }
            report.worktrees.removeAll { gone.contains($0.path) }
        }
        track(.workspaceScanCompleted(
            worktrees: report.worktrees.count,
            stale: report.worktrees.filter { $0.isStale }.count,
            protected: report.worktrees.filter { $0.protectionReason != nil }.count,
            repos: report.repoCount,
            durationSeconds: Date().timeIntervalSince(started)))
        // Keep the user's ticks across rescans, but drop ids of worktrees that are gone.
        panelUI.prune(toWorktreeIds: Set(report.worktrees.map { $0.id }))

        // Reuse sizes measured earlier for the same folder at the same commit, so a scan after an
        // action shows sizes at once and only the new or changed worktrees are walked again.
        for index in report.worktrees.indices {
            let wt = report.worktrees[index]
            if !wt.isPrunable, let cached = worktreeSizeCache[wt.path], cached.head == wt.head {
                report.worktrees[index].sizeBytes = cached.size.total
                report.worktrees[index].nodeModulesBytes = cached.size.nodeModules
            }
        }
        let livePaths = Set(report.worktrees.map { $0.path })
        worktreeSizeCache = worktreeSizeCache.filter { livePaths.contains($0.key) }

        worktrees = report
        hasScannedWorktrees = true
        isScanningWorktrees = false
        saveWorkspaceCache()
        startSizing(report)
        // The person confirmed a removal while this scan ran: start it now (it no longer waits for anything).
        if let waiting = removalAfterScan {
            removalAfterScan = nil
            if waitingRows.isEmpty { workspaceActionNote = nil }
            trashWorktrees(waitingRows, untickedEarlier: waiting.unticked, mode: waiting.mode,
                           deleteBranches: waiting.deleteBranches)
        }
        // A scan was asked for while this one ran: scan again so it is not missed. The flag
        // is cleared first and only an explicit scanWorkspace() call sets it again, so this cannot loop.
        // While the removal started above runs, the flag stays set and finishWorkspaceAction scans.
        if rescanAfterCurrentScan && !isWorkspaceBusy {
            rescanAfterCurrentScan = false
            scanWorkspace()
        }
        // The Library lists the repos this scan found; if it has been opened and the repos changed
        // since its last scan, scan it again (cheap: unchanged files are not read twice).
        workspaceReposMayHaveChanged()
    }

    // MARK: - Sizes (one worktree at a time, published progressively)

    private func startSizing(_ report: WorktreeReport) {
        let token = CancelToken()
        sizingToken = token
        // Only worktrees without a size yet (the others were filled in from the cache).
        let targets = report.worktrees.filter {
            ($0.isStale || $0.protectionReason != nil || $0.inUse) && !$0.isPrunable && $0.sizeBytes == nil
        }
        guard !targets.isEmpty else {
            isSizingWorktrees = false
            return
        }
        isSizingWorktrees = true

        sizeQueue.async { [weak self] in
            for worktree in targets {
                if token.isCancelled { return }
                let size = WorktreeSizer.measure(path: worktree.path)
                DispatchQueue.main.async { self?.applySize(path: worktree.path, size: size, token: token) }
            }
            DispatchQueue.main.async {
                guard !token.isCancelled else { return }
                self?.isSizingWorktrees = false
                self?.saveWorkspaceCache()   // keep the measured sizes for the next launch
            }
        }
    }

    private func applySize(path: String, size: FolderSize, token: CancelToken) {
        guard !token.isCancelled,
              let index = worktrees.worktrees.firstIndex(where: { $0.path == path }) else { return }
        worktrees.worktrees[index].sizeBytes = size.total
        worktrees.worktrees[index].nodeModulesBytes = size.nodeModules
        worktreeSizeCache[path] = (head: worktrees.worktrees[index].head, size: size)
    }

    // MARK: - Finder and Terminal

    func openFolderInTerminal(_ path: String) {
        if platform.openFolderInTerminal(path: path) {
            platform.closePanel()
        } else {
            showToast("Could not open Terminal.", isError: true)
        }
    }

    // MARK: - Actions (the view model asks for confirmation first)

    /// The rule for every action below that changes folders or records: not while a scan runs (the scan
    /// would list folders that are about to move) and not while another action runs. WorkspaceViewModel
    /// also greys the buttons, but the rule is enforced here too so no other caller can skip it.
    /// While a scan runs the person is told why; while another action runs the tap is dropped quietly.
    private func canStartWorkspaceAction() -> Bool {
        if isScanningWorktrees {
            showToast("Wait for the scan to finish.")
            return false
        }
        return !isWorkspaceBusy
    }

    // MARK: - Optimistic list updates
    //
    // Every action below changes the list on the main thread BEFORE the disk work starts, so the rows are
    // gone at once, and there is no full scan afterwards. When the background work ends, only what did not
    // happen is put back (the worktrees a safety re-check skipped, with their old data), and the cache is saved.
    // "Check again" still scans everything.

    /// Takes these worktrees out of the list and clears their ticks. Returns which of them the person had
    /// un-ticked, so a worktree that is put back later keeps that.
    private func removeRowsNow(_ rows: [Worktree]) -> Set<String> {
        let ids = Set(rows.map { $0.id })
        let unticked = panelUI.deselectedWorktrees.intersection(ids)
        worktrees.worktrees.removeAll { ids.contains($0.id) }
        panelUI.prune(toWorktreeIds: Set(worktrees.worktrees.map { $0.id }))
        return unticked
    }

    /// Puts rows back (the ones an action skipped), in the order a scan lists them, with their old ticks.
    private func putBack(_ rows: [Worktree], unticked: Set<String>) {
        guard !rows.isEmpty else { return }
        let have = Set(worktrees.worktrees.map { $0.id })
        let missing = rows.filter { !have.contains($0.id) }
        worktrees.worktrees.append(contentsOf: missing)
        worktrees.worktrees.sort { ($0.repoName, $0.path) < ($1.repoName, $1.path) }
        panelUI.deselectedWorktrees.formUnion(unticked.intersection(Set(missing.map { $0.id })))
    }

    /// A removed worktree whose git record stayed (git refused to drop it), as a scan would list it now: a deleted
    /// copy still listed by git, which "Tidy up" offers (no protection reason, no size, not old, not in use).
    /// Its folder already left (an earlier unlock, if any, stays undone), so it is not locked either.
    private static func deletedCopy(_ old: Worktree) -> Worktree {
        var wt = old
        wt.isPrunable = true
        wt.isStale = false
        wt.staleReason = "folder already deleted"
        wt.protectionReason = nil
        wt.isDirty = false
        wt.isLocked = false
        wt.inUse = false
        wt.sizeBytes = nil
        wt.nodeModulesBytes = nil
        return wt
    }

    /// The end of every action: the tab is usable again, the list is saved, and sizes that were never
    /// measured (sizing was stopped when the action began) are measured now.
    private func finishWorkspaceAction(resumeSizing: Bool) {
        isWorkspaceBusy = false
        workspaceActionNote = nil
        saveWorkspaceCache()
        if resumeSizing { startSizing(worktrees) }
        // A scan asked for during the scan that started a waiting removal (see finishScan) runs now.
        if rescanAfterCurrentScan {
            rescanAfterCurrentScan = false
            scanWorkspace()
        }
    }

    /// Intent: remove the confirmed old worktrees. Per `config.worktreeRemoval` the folders are deleted right
    /// away (renamed at once, `rm -rf` afterwards on a queue of its own) or moved to the Trash.
    /// The rows disappear immediately; see "Optimistic list updates".
    /// - untickedEarlier: rows the person had un-ticked, for a removal that waited for a scan (see below).
    /// - mode: what the confirmed card said (delete for good, or the Trash). It travels with the removal, so changing
    ///   the choice afterwards, for example while the removal waits for a scan, never changes what happens.
    /// - deleteBranches: whether "Delete merged PR branches" was ticked when the card was confirmed (travels with the
    ///   removal like `mode`). Off: every branch stays.
    func trashWorktrees(_ list: [Worktree], untickedEarlier: Set<String> = [], mode requested: WorktreeRemovalMode? = nil,
                        deleteBranches requestedBranches: Bool? = nil) {
        guard !list.isEmpty else { return }
        let mode = requested ?? config.worktreeRemoval
        let deleteBranches = requestedBranches ?? config.deleteMergedBranches
        // A scan is running (for example the one that starts a few seconds after the tab opens): the person does
        // not wait for it. The rows go now and the removal starts when the scan ends (finishScan). The safety
        // re-checks run then, so nothing that changed meanwhile is removed.
        if isScanningWorktrees {
            guard removalAfterScan == nil, !isWorkspaceBusy else { return }
            let noun = list.count == 1 ? "worktree" : "worktrees"
            workspaceActionNote = "Removing \(list.count) \(noun)\u{2026}"
            removalAfterScan = (rows: list, unticked: removeRowsNow(list), mode: mode, deleteBranches: deleteBranches)
            return
        }
        guard canStartWorkspaceAction() else { return }
        isWorkspaceBusy = true
        sizingToken?.cancel()
        let listNoun = list.count == 1 ? "worktree" : "worktrees"
        workspaceActionNote = "Removing \(list.count) \(listNoun)\u{2026}"

        // The nesting check needs every path of the scan, so it is read before the rows are removed.
        // The rows themselves too: a removal that waited for a scan has them off the list already.
        let known = worktrees.worktrees.map { $0.path } + list.map { $0.path } + worktrees.repoPaths
        let unticked = removeRowsNow(list).union(untickedEarlier)
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let outcome = self.worktreeActions.removeWorktrees(list, knownPaths: known, mode: mode,
                                                               deleteMergedBranches: deleteBranches)
            DispatchQueue.main.async {
                let removedPaths = Set(outcome.trashedPaths)
                // Only what was really removed counts: skipped worktrees free nothing and come back.
                let moved = list.filter { removedPaths.contains($0.path) }
                self.putBack(list.filter { !removedPaths.contains($0.path) }, unticked: unticked)
                // git refused to drop a record: the folder is gone, so it is listed like a scan would list it.
                let keptRecords = Set(outcome.keptRecordPaths)
                self.putBack(moved.filter { keptRecords.contains($0.path) }.map(Self.deletedCopy), unticked: [])
                for wt in moved { self.worktreeSizeCache[wt.path] = nil }
                self.finishWorkspaceAction(resumeSizing: true)

                self.track(.cleanupCompleted(kind: .worktree, count: outcome.trashed, skipped: outcome.skipped.count))
                if outcome.trashed == 0 && !outcome.skipped.isEmpty { self.trackError(.workspace, .nothingDone) }
                // The size is only named when every removed worktree was measured.
                let sizes = moved.compactMap { $0.sizeBytes }
                let freed = sizes.count == moved.count ? Fmt.bytes(sizes.reduce(UInt64(0), +)) : nil
                let freedText = freed ?? "the space"
                let noun = outcome.trashed == 1 ? "worktree" : "worktrees"
                var message: String
                switch mode {
                case .deleteNow:
                    // "Deleted 3 worktrees · 4.2 GB freed."
                    message = outcome.trashed == 0
                        ? "No worktrees were deleted."
                        : "Deleted \(outcome.trashed) \(noun)" + (freed.map { " \u{00B7} \($0) freed" } ?? "") + "."
                case .trash:
                    message = outcome.trashed == 0
                        ? "No worktrees were moved."
                        : "Moved \(outcome.trashed) \(noun) to the Trash. Empty the Trash to free \(freedText)."
                }
                if outcome.branchesDeleted > 0 {
                    message += outcome.branchesDeleted == 1
                        ? " Deleted 1 merged branch." : " Deleted \(outcome.branchesDeleted) merged branches."
                }
                if let first = outcome.skipped.first {
                    message += " \(outcome.skipped.count) skipped: \(first)."
                }
                self.showToast(message, isError: outcome.trashed == 0 && !outcome.skipped.isEmpty)
            }
            // The screen is already up to date: the renamed folders are deleted now, on their own queue,
            // so neither the action queue nor the main queue waits for `rm`.
            DeletingFolders.deleteInBackground(outcome.pendingDeletions)
        }
    }

    /// Removes protected ("kept safe") worktrees the user explicitly ticked: rescue steps first (rescue
    /// branch for a detached HEAD, unlock, stash), then the Trash. No branch is ever deleted. See ProtectedRemovalPlan.
    func removeProtectedWorktrees(_ items: [ProtectedRemovalItem]) {
        guard !items.isEmpty, canStartWorkspaceAction() else { return }
        isWorkspaceBusy = true
        sizingToken?.cancel()
        let rows = items.map { $0.worktree }
        workspaceActionNote = "Removing \(rows.count) \(rows.count == 1 ? "worktree" : "worktrees")\u{2026}"
        let known = worktrees.worktrees.map { $0.path } + worktrees.repoPaths
        let unticked = removeRowsNow(rows)
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let outcome = self.protectedRemover.remove(items, knownPaths: known)
            DispatchQueue.main.async {
                // Skipped ones come back as the scan showed them (a stash made on the way is not reflected
                // until the next scan). The person's tick for them is not restored: this is an opt-in.
                let removedPaths = Set(outcome.removedPaths)
                self.putBack(rows.filter { !removedPaths.contains($0.path) }, unticked: unticked)
                // git refused to drop a record: the folder is in the Trash, so it is listed as a deleted copy.
                let keptRecords = Set(outcome.keptRecordPaths)
                self.putBack(rows.filter { keptRecords.contains($0.path) }.map(Self.deletedCopy), unticked: [])
                for wt in rows where removedPaths.contains(wt.path) { self.worktreeSizeCache[wt.path] = nil }
                self.finishWorkspaceAction(resumeSizing: true)
                self.track(.cleanupCompleted(kind: .protected, count: outcome.removed, skipped: outcome.skipped.count))
                if outcome.removed == 0 && !outcome.skipped.isEmpty { self.trackError(.workspace, .nothingDone) }
                var message = ProtectedRemovalPlan.resultText(removed: outcome.removed, stashed: outcome.stashed,
                                                              skipped: outcome.skipped.count,
                                                              freedText: Fmt.bytes(outcome.freedBytes),
                                                              rescueBranches: outcome.rescueBranches)
                if let first = outcome.skipped.first { message += " \(first)." }
                self.showToast(message, isError: outcome.removed == 0 && !outcome.skipped.isEmpty)
            }
        }
    }

    func trashNodeModules(in list: [Worktree]) {
        guard !list.isEmpty, canStartWorkspaceAction() else { return }
        isWorkspaceBusy = true
        sizingToken?.cancel()
        workspaceActionNote = "Removing node_modules\u{2026}"

        // The rows show no node_modules (and a smaller size) at once; a worktree the action leaves alone
        // gets its old numbers back when it ends. These folders always go to the Trash.
        for wt in list { showWithoutNodeModules(wt) }
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let outcome = self.worktreeActions.trashNodeModules(in: list)
            DispatchQueue.main.async {
                let movedPaths = Set(outcome.movedPaths)
                for wt in list {
                    if movedPaths.contains(wt.path) {
                        // Remember the new size (the commit is unchanged) so no scan has to walk it again.
                        if let index = self.worktrees.worktrees.firstIndex(where: { $0.id == wt.id }),
                           let total = self.worktrees.worktrees[index].sizeBytes {
                            self.worktreeSizeCache[wt.path] = (head: wt.head, size: FolderSize(total: total, nodeModules: 0))
                        } else {
                            self.worktreeSizeCache[wt.path] = nil
                        }
                    } else if let index = self.worktrees.worktrees.firstIndex(where: { $0.id == wt.id }) {
                        self.worktrees.worktrees[index].sizeBytes = wt.sizeBytes
                        self.worktrees.worktrees[index].nodeModulesBytes = wt.nodeModulesBytes
                    }
                }
                self.finishWorkspaceAction(resumeSizing: true)
                self.track(.cleanupCompleted(kind: .nodeModules, count: outcome.moved,
                                             skipped: max(0, list.count - outcome.moved)))
                if outcome.moved == 0 {
                    self.showToast("No node_modules folders were moved.", isError: true)
                } else {
                    let noun = outcome.moved == 1 ? "folder" : "folders"
                    let freed = outcome.bytes > 0 ? Fmt.bytes(outcome.bytes) : "the space"
                    self.showToast("Moved \(outcome.moved) node_modules \(noun) to the Trash. Empty the Trash to free \(freed).")
                }
            }
        }
    }

    /// Shows one worktree as if its node_modules folders were already gone: no node_modules size, and the
    /// total reduced by it (only when both were measured).
    private func showWithoutNodeModules(_ wt: Worktree) {
        guard let index = worktrees.worktrees.firstIndex(where: { $0.id == wt.id }) else { return }
        if let total = wt.sizeBytes, let modules = wt.nodeModulesBytes {
            worktrees.worktrees[index].sizeBytes = total >= modules ? total - modules : 0
        }
        worktrees.worktrees[index].nodeModulesBytes = 0
    }

    /// Removes exactly the records the confirm card listed (no repo-wide `git worktree prune`).
    func pruneWorktreeRecords(_ records: [Worktree]) {
        guard !records.isEmpty, canStartWorkspaceAction() else { return }
        isWorkspaceBusy = true
        workspaceActionNote = "Tidying up\u{2026}"

        let unticked = removeRowsNow(records)
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let outcome = self.worktreeActions.pruneRecords(records)
            DispatchQueue.main.async {
                // Records git kept (locked, folder back, drive unplugged) are listed again as before.
                let removedPaths = Set(outcome.removedPaths)
                self.putBack(records.filter { !removedPaths.contains($0.path) }, unticked: unticked)
                for wt in records where removedPaths.contains(wt.path) { self.worktreeSizeCache[wt.path] = nil }
                self.finishWorkspaceAction(resumeSizing: false)
                self.track(.cleanupCompleted(kind: .pruneRecords, count: outcome.removed, skipped: outcome.skipped.count))
                var message = outcome.removed == 0
                    ? "Nothing needed tidying up."
                    : "Tidied up \(outcome.removed) deleted \(outcome.removed == 1 ? "copy" : "copies")."
                if outcome.rescueBranches.count == 1 {
                    message += " Its commits are kept on branch \(outcome.rescueBranches[0])."
                } else if outcome.rescueBranches.count > 1 {
                    message += " Commits of \(outcome.rescueBranches.count) worktrees that had no branch are kept on keel-rescue/ branches."
                }
                if let first = outcome.skipped.first {
                    message += " \(outcome.skipped.count) left alone: \(first)."
                }
                self.showToast(message)
            }
        }
    }
}
