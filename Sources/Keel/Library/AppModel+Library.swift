// AppModel+Library.swift
// Layer: Features. State and intents for the Library tab (the inventory of skills, MCP servers,
// plugins, commands, sub-agents and hooks, plus the lockfile).
// The stored state lives in AppModel.swift (an extension cannot add stored properties). This file
// holds the logic:
//   - the first time the Library tab is opened after launch or after the panel closed, load the saved
//     copy and the saved lockfile; when the copy is fresh (`libraryRestoreMaxAge`, 6 hours) that is
//     all, otherwise scan on `libraryQueue`; "Rescan" scans again; nothing runs on a timer
//   - releaseLibraryMemory(): when the panel closes, the Library state and the scanner's caches are dropped
//     (the saved copy on disk is what the next open starts from)
//   - Save a snapshot (the lockfile) / Export… / Compare with a file…
//   - after each scan, Global skills are read and (with "Keep every account up to date" on) linked into the
//     Claude accounts on the same queue; their intents are in AppModel+GlobalSkills.swift
//   - the "How skills work" box remembers that you collapsed it (UserDefaults, `skillsExplainerCollapsed.v1`)
// The scan is read-only: it never installs, edits or deletes anything in an agent folder, and it
// never uses the network. Results come back with DispatchQueue.main.async like every other service.
// Read Sources/Keel/Library/README.md first.
import Foundation
import KeelCore

/// How this Mac compares with a lockfile the user picked (Compare with a file…). Kept until closed.
struct LibraryCompareResult {
    /// The file's name ("keel-lock.json"), never its folder.
    var fileName: String
    /// When the lockfile was written, if it says.
    var createdAt: Date?
    var appVersion: String
    /// In the lockfile, not installed here.
    var missing: [LockItem]
    /// Installed here with a different hash.
    var changed: [LibraryItem]
    /// Installed here, not in the lockfile.
    var added: [LibraryItem]
    var sameCount: Int
}

extension AppModel {

    // MARK: - Starting

    /// Called whenever the selected tab changes (see `selectedTab` in AppModel.swift).
    func libraryTabChanged() {
        if selectedTab == .library { startLibraryIfNeeded() }
    }

    /// A saved inventory younger than this is shown as it is when the tab opens (no scan). Older ones are
    /// shown at once and then scanned again, like the first open of a launch always was.
    // Six hours: a re-open within a working session shows the saved scan at once (Rescan is one click);
    // only a stale copy costs a full scan, which re-hashes everything because the caches were dropped.
    static let libraryRestoreMaxAge: TimeInterval = 6 * 3600

    /// Called when the Library tab is selected, and when the panel opens on it. Does nothing while the
    /// Library state is loaded. After `releaseLibraryMemory()` (or at launch) it loads the saved copy.
    func startLibraryIfNeeded() {
        guard !libraryStarted else { return }
        libraryStarted = true
        runLibraryScan(loadSaved: true, mayRestoreOnly: true)
    }

    /// Intent: Rescan.
    func scanLibrary() {
        guard !isScanningLibrary else { return }
        libraryStarted = true
        runLibraryScan(loadSaved: false, mayRestoreOnly: false)
    }

    /// - mayRestoreOnly: with a fresh saved copy, publish it and stop (no scan). Only the open of the tab
    ///   asks for it; Rescan never does.
    private func runLibraryScan(loadSaved: Bool, mayRestoreOnly: Bool) {
        isScanningLibrary = true
        let context = libraryContext()
        let scanner = libraryScanner
        let cache = libraryCache
        let store = lockfileStore
        let skillsService = globalSkillsService
        let skillsInput = globalSkillsInput()
        libraryQueue.async { [weak self] in
            var savedCopy: LibrarySnapshot? = nil
            if loadSaved {
                // The saved lockfile and the last inventory, so the tab has something to show at
                // once; the scan below then refreshes it.
                let baseline = store.loadBaseline()
                let saved = cache.load()
                savedCopy = saved
                if mayRestoreOnly, let fresh = saved,
                   abs(Date().timeIntervalSince(fresh.scannedAt)) < AppModel.libraryRestoreMaxAge {
                    // A scan from the last few minutes is on disk: show it and read the shared skills against
                    // it, without hashing everything again.
                    let skills = skillsService.refresh(snapshot: fresh, input: skillsInput)
                    DispatchQueue.main.async {
                        self?.finishLibraryRestore(baseline: baseline, snapshot: fresh, skills: skills)
                    }
                    LibraryScanner.returnFreedMemoryToSystem()
                    return
                }
                DispatchQueue.main.async { self?.applySavedLibrary(baseline: baseline, snapshot: saved) }
            }
            var scanContext = context
            if scanContext.previous == nil, let saved = savedCopy { scanContext.previous = saved }
            let snapshot = scanner.scan(context: scanContext)
            cache.save(snapshot)
            // Global skills: read ~/.agents/skills and the ledger, group the skills by name, and (when
            // "Keep every account up to date" is on) link the global ones into every Claude account. Links only.
            let skills = skillsService.refresh(snapshot: snapshot, input: skillsInput)
            DispatchQueue.main.async { self?.finishLibraryScan(snapshot, skills: skills) }
            // The scan's temporary buffers are freed: give those pages back to macOS (once, on this queue).
            LibraryScanner.returnFreedMemoryToSystem()
        }
    }

    /// Called when a Workspace scan finishes. The Library tab lists the repos that scan found, so if
    /// the Library has been opened this session and the repos are not the ones its last scan used,
    /// it is scanned again. Nothing happens when the tab was never opened.
    func workspaceReposMayHaveChanged() {
        guard libraryStarted, !isScanningLibrary, panelOpen else { return }
        if libraryRepoPaths().joined(separator: "\n") != libraryRepoKey {
            scanLibrary()
        }
    }

    /// Every repo the Workspace scan found (a repo with only its main checkout has no extra
    /// worktree rows, so the repo list itself comes first), then any repo a worktree names.
    private func libraryRepoPaths() -> [String] {
        var repos: [String] = []
        var seen = Set<String>()
        for path in worktrees.repoPaths where !path.isEmpty {
            if seen.insert(path).inserted { repos.append(path) }
        }
        for worktree in worktrees.worktrees where !worktree.repoPath.isEmpty {
            if seen.insert(worktree.repoPath).inserted { repos.append(worktree.repoPath) }
        }
        return repos
    }

    /// The Claude folders the Skills tab lists, named as on every other screen: a folder the person chose to Ignore is
    /// left out (Keel leaves it alone, so its old copies never count as "two versions" or as a link target; fresh-5
    /// bug 3); an account's own folder is called by the account's name; a folder that is part of an account says both
    /// ("Personal · .claude-max"), so its items stay apart from the account's own.
    var libraryClaudeProfiles: [ClaudeProfile] {
        profiles.compactMap { profile -> ClaudeProfile? in
            var named = profile
            switch folderRole(profile.dir) {
            case .ignored:
                return nil
            case .account(let account):
                named.label = AccountText.displayName(account)
            case .partOf(let account):
                named.label = AccountText.displayName(account) + " \u{00B7} "
                    + ProfileDiscovery.defaultLabel(forDir: ProfileDiscovery.normalize(profile.dir), home: paths.home)
            case .unchosen:
                break
            }
            return named
        }
    }

    /// What to look at, from state the app already has: the Claude profiles, the Codex homes seen
    /// on running processes, each account's Codex folder, the folders found on disk and the repos the
    /// Workspace tab knows. Nothing new is crawled.
    private func libraryContext() -> LibraryScanContext {
        var codexHomes: [String] = []
        for agent in report.agents where agent.kind == .codex {
            if let home = agent.codexHome, !home.isEmpty, !codexHomes.contains(home) {
                codexHomes.append(home)
            }
        }
        // Then every account's Codex folder, and every folder found on disk, so what Codex has
        // there is listed whether or not Codex is running right now. Fixed order (accounts as
        // listed, then the folders found, sorted), so the same scan gives the same inventory.
        var knownHomes = Set<String>()
        for home in codexHomes { knownHomes.insert(ProfileDiscovery.normalize(home)) }
        var extraHomes: [String] = config.accounts.compactMap { $0.codexHome }
        extraHomes.append(contentsOf: discoveredCodexHomes.sorted())
        for home in extraHomes where !home.isEmpty {
            if knownHomes.insert(ProfileDiscovery.normalize(home)).inserted { codexHomes.append(home) }
        }
        let repos = libraryRepoPaths()
        libraryRepoKey = repos.joined(separator: "\n")
        // What the tab shows now: used if ~/.claude.json cannot be read while Claude Code saves it.
        let previous: LibrarySnapshot? = hasLibrarySnapshot ? librarySnapshot : nil
        return LibraryScanContext(claudeProfiles: libraryClaudeProfiles, codexHomes: codexHomes, repoPaths: repos,
                                  previous: previous)
    }

    // MARK: - Results (main thread)

    private func applySavedLibrary(baseline: Lockfile?, snapshot: LibrarySnapshot?) {
        dispatchPrecondition(condition: .onQueue(.main))
        libraryBaseline = baseline
        if let saved = snapshot, !hasLibrarySnapshot {
            librarySnapshot = saved
            hasLibrarySnapshot = true
        }
        refreshLibraryComparison()
    }

    /// The saved copy was fresh, so it is the result: no scan ran (so no `libraryScanned` event).
    private func finishLibraryRestore(baseline: Lockfile?, snapshot: LibrarySnapshot, skills: GlobalSkillsState) {
        applySavedLibrary(baseline: baseline, snapshot: snapshot)
        isScanningLibrary = false
        applyGlobalSkillsRefresh(skills)
        releaseLibraryMemoryIfPanelClosed()
    }

    /// Publishes the Global skills read that followed a scan or a restore. When sync linked something on its
    /// own (only what the user already approved), says so once.
    private func applyGlobalSkillsRefresh(_ skills: GlobalSkillsState) {
        globalSkills = skills
        hasGlobalSkills = true
        if let auto = skills.autoSync {
            trackGlobalSkillsLinked(auto)
            showToast(GlobalSkillReport.sentence(auto))
        }
    }

    // MARK: - Dropping the Library state

    /// Called from `panelDidClose()`. A closed panel keeps no Library state: the snapshot, the lockfile
    /// baseline and its comparison, the compare result, the shared-skills state and the open card are
    /// emptied, and the scanner's caches (file hashes, `~/.claude.json` servers, findings) are dropped. The
    /// next open of the tab loads the saved copy from `LibraryCacheStore` again (see `startLibraryIfNeeded`).
    /// Safe when nothing was ever loaded (it returns at once) and while a scan or a change runs (it leaves
    /// everything alone; the finishing code calls it again when the panel is closed by then).
    func releaseLibraryMemory() {
        guard libraryStarted || hasLibrarySnapshot || hasGlobalSkills else { return }
        guard !isScanningLibrary, !isChangingGlobalSkills else { return }
        if hasLibrarySnapshot {
            librarySnapshot = LibrarySnapshot.empty
            hasLibrarySnapshot = false
        }
        if libraryBaseline != nil { libraryBaseline = nil }
        if libraryComparison != nil { libraryComparison = nil }
        if libraryCompare != nil { libraryCompare = nil }
        if hasGlobalSkills {
            globalSkills = GlobalSkillsState.empty
            hasGlobalSkills = false
        }
        if globalSkillsDraft != nil { globalSkillsDraft = nil }
        if globalSkillsShowAll { globalSkillsShowAll = false }
        libraryStarted = false
        let scanner = libraryScanner
        let skills = globalSkillsService
        // On the library queue, so it never runs in the middle of a scan.
        libraryQueue.async {
            scanner.dropCaches()
            skills.dropCaches()
        }
    }

    /// For the code that finishes a scan or a change: if the panel was closed meanwhile, drop the state now.
    func releaseLibraryMemoryIfPanelClosed() {
        if !panelOpen { releaseLibraryMemory() }
    }

    private func finishLibraryScan(_ snapshot: LibrarySnapshot, skills: GlobalSkillsState) {
        librarySnapshot = snapshot
        hasLibrarySnapshot = true
        isScanningLibrary = false
        track(.libraryScanned(
            items: snapshot.items.count,
            skills: snapshot.items.filter { $0.kind == .skill }.count,
            mcpServers: snapshot.items.filter { $0.kind == .mcp }.count,
            plugins: snapshot.items.filter { $0.kind == .plugin }.count,
            findings: snapshot.findings.count,
            tools: snapshot.items.map { $0.agent }))
        applyGlobalSkillsRefresh(skills)
        refreshLibraryComparison()
        // The panel closed while the scan ran: nothing is looking at the result, so drop it again.
        if !panelOpen {
            releaseLibraryMemory()
            return
        }
        // A Workspace scan may have finished while this one ran; look again at the repos.
        workspaceReposMayHaveChanged()
    }

    /// Compares the installed items with the saved lockfile. Cheap (one pass over the items), so
    /// it runs on the main thread right after a scan or a save.
    private func refreshLibraryComparison() {
        guard hasLibrarySnapshot, let lock = libraryBaseline else {
            if libraryComparison != nil { libraryComparison = nil }
            return
        }
        libraryComparison = LockfileRules.compare(installed: librarySnapshot.items, lock: lock)
    }

    // MARK: - Save lockfile

    /// Intent: Save a snapshot (the lockfile). Replacing one that differs asks first, because the old one is
    /// the baseline "changed / new / missing" is measured against.
    func requestSaveLockfile() {
        // An empty inventory can be saved only over an existing lockfile: that is how a user clears
        // a baseline after removing everything. With no baseline there is nothing worth saving.
        guard hasLibrarySnapshot, !isScanningLibrary,
              !librarySnapshot.items.isEmpty || libraryBaseline != nil else { return }
        if libraryBaseline != nil, let comparison = libraryComparison, comparison.hasDifferences {
            var details: [String] = []
            if comparison.changedCount > 0 { details.append("\(comparison.changedCount) changed since the saved snapshot") }
            if comparison.newCount > 0 { details.append("\(comparison.newCount) new, to be added") }
            if comparison.missingCount > 0 { details.append("\(comparison.missingCount) missing, to be dropped from the snapshot") }
            requestConfirm(ConfirmRequest(
                title: "Replace your saved snapshot?",
                message: "Your saved snapshot becomes what is installed now. Nothing in your agent folders is touched.",
                details: details,
                confirmLabel: "Save a snapshot",
                onConfirm: { [weak self] in self?.saveLockfile() }))
        } else {
            saveLockfile()
        }
    }

    private func saveLockfile() {
        let items = librarySnapshot.items
        let home = paths.home
        let store = lockfileStore
        let version = AppModel.appVersion
        libraryQueue.async { [weak self] in
            let lock = LockfileRules.build(items: items, now: Date(), appVersion: version, home: home)
            let saved = store.saveBaseline(lock)
            DispatchQueue.main.async { self?.finishSaveLockfile(lock, saved: saved) }
        }
    }

    private func finishSaveLockfile(_ lock: Lockfile, saved: Bool) {
        guard saved else {
            trackError(.library, .writeFailed)
            showToast("Could not save the snapshot.", isError: true)
            return
        }
        libraryBaseline = lock
        refreshLibraryComparison()
        showToast("Snapshot saved.")
    }

    // MARK: - Export…

    /// Intent: Export…, a copy of the lockfile in a place the user chooses (a dotfiles repo, say).
    func exportLockfile() {
        guard hasLibrarySnapshot, !isScanningLibrary, !librarySnapshot.items.isEmpty else { return }
        // Taken now: if the panel closes while the Save panel is open, the Library state is released.
        let items = librarySnapshot.items
        platform.chooseSaveLocation(suggestedName: "keel-lock.json") { [weak self] url in
            guard let self = self, let url = url else { return }
            self.writeLockfile(items, to: url)
        }
    }

    private func writeLockfile(_ items: [LibraryItem], to url: URL) {
        let home = paths.home
        let store = lockfileStore
        let version = AppModel.appVersion
        let path = url.path
        let name = url.lastPathComponent
        libraryQueue.async { [weak self] in
            let lock = LockfileRules.build(items: items, now: Date(), appVersion: version, home: home)
            let written = store.write(lock, toPath: path)
            DispatchQueue.main.async {
                if written { self?.track(.libraryExported) } else { self?.trackError(.library, .writeFailed) }
                self?.showToast(written ? "Exported to \(name)." : "Could not write that file.", isError: !written)
            }
        }
    }

    // MARK: - Compare…

    /// Intent: Compare with a file…, against any lockfile (for example one made on another Mac).
    func compareLockfile() {
        guard hasLibrarySnapshot, !isScanningLibrary else { return }
        let items = librarySnapshot.items   // taken now, as for Export…
        platform.chooseFile(allowedExtensions: ["json"]) { [weak self] url in
            guard let self = self, let url = url else { return }
            self.readLockfileToCompare(url, items: items)
        }
    }

    private func readLockfileToCompare(_ url: URL, items: [LibraryItem]) {
        let store = lockfileStore
        let path = url.path
        let name = url.lastPathComponent
        libraryQueue.async { [weak self] in
            let result = store.load(fromPath: path)
            DispatchQueue.main.async { self?.finishCompare(result, fileName: name, items: items) }
        }
    }

    private func finishCompare(_ result: Result<Lockfile, LockfileError>, fileName: String, items: [LibraryItem]) {
        switch result {
        case .failure(let error):
            trackError(.library, .readFailed)
            showToast(error.message, isError: true)
        case .success(let lock):
            track(.libraryCompared)
            let comparison = LockfileRules.compare(installed: items, lock: lock)
            let changed = items.filter { comparison.statuses[$0.id] == LibraryStatus.changed }
            let added = items.filter { comparison.statuses[$0.id] == LibraryStatus.new }
            // Missing items are named under the profile's current name, like the main list.
            let labels = LibraryContentBuilder.currentLabels(items: items)
            let missing: [LockItem] = comparison.missing.map { entry in
                var relabelled = entry
                relabelled.profile = LibraryContentBuilder.currentLabel(of: entry, labels: labels)
                return relabelled
            }
            libraryCompare = LibraryCompareResult(fileName: fileName, createdAt: lock.createdDate,
                                                  appVersion: lock.appVersion, missing: missing,
                                                  changed: changed, added: added,
                                                  sameCount: comparison.sameCount)
        }
    }

    /// Intent: Close on the compare card.
    func dismissLibraryCompare() {
        libraryCompare = nil
    }

    // MARK: - "How skills work"

    /// The UserDefaults key of "the person closed the explainer". Absent = still open (the first visit).
    static let skillsExplainerCollapsedKey = "skillsExplainerCollapsed.v1"

    /// True when the person collapsed the "How skills work" box. UserDefaults has no failure to catch: a missing
    /// key, a wrong type or an unreadable store all read as false, which shows the box open (the safe side).
    var skillsExplainerCollapsed: Bool {
        UserDefaults.standard.bool(forKey: AppModel.skillsExplainerCollapsedKey)
    }

    /// Remembers the choice. Opening it again removes the key, so nothing stays behind for the default state.
    func setSkillsExplainerCollapsed(_ collapsed: Bool) {
        if collapsed {
            UserDefaults.standard.set(true, forKey: AppModel.skillsExplainerCollapsedKey)
        } else {
            UserDefaults.standard.removeObject(forKey: AppModel.skillsExplainerCollapsedKey)
        }
    }

    // MARK: - Version

    /// "0.10.0" from the app bundle, or the built-in number for a dev build (`swift run`). The one app version
    /// for Updates, Analytics, the Library lockfile and Settings.
    static var appVersion: String {
        BuildConfig.appVersion(info: Bundle.main.infoDictionary)
    }

    /// True when the bundle has no version (a dev build), so Settings says so instead of showing the fallback.
    static var isDevBuild: Bool {
        BuildConfig.bundleVersion(info: Bundle.main.infoDictionary) == nil
    }
}
