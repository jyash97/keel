// WorkspaceViewModel.swift
// Layer: Features (view model for the "Workspace" tab, called Cleanup on the tab bar).
// Holds the checkbox selection (UI state) and prepares the lists and button labels, in plain words
// ("4.2 GB in 6 old worktrees", "Merged and untouched for 14 days", "Delete 6 · 4.2 GB", or "Move 6 to Trash · 4.2 GB"
// when Settings says removed worktrees go to the Trash).
// The technical words (git stash, rescue branches, git filters) stay in the confirm cards' Details.
// Deleting always goes through AppModel.requestConfirm first.
import Foundation
import Combine
import KeelCore

struct WorktreeRowModel: Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var sizeText: String
    var isSelected: Bool
}

struct ProtectedRowModel: Identifiable {
    var id: String
    var title: String
    /// Why Keel keeps it: "Has changes you haven't saved — kept" (may wrap to two lines).
    var reason: String
    /// "dunder · 2.1 GB · edited 3 d ago".
    var meta: String
    var path: String
    /// False when something is running inside (the reason says "In use by node").
    var isSelectable: Bool
    var isSelected: Bool
    /// Why it cannot be ticked, when it cannot.
    var blockedText: String?
}

/// One card above the Cleanup results: a place macOS does not let Keel read ("macOS isn't letting Keel read
/// Desktop"). Several blocked scan folders in the same place share one card.
struct BlockedFolderCardModel: Identifiable {
    /// The place's path ("/Users/me/Desktop"), or the folder's for a folder that is not a protected place.
    var id: String
    var kind: ProtectedFolderKind
    var title: String
    var body: String
    /// "Ask again" is drawn (there is a privacy service to reset and Keel runs as an app).
    var canAskAgain: Bool
    /// The scan folders in this place, each with its own "Remove folder". Empty when the blocked folder was met
    /// under a wider scan folder (~/Desktop under ~): removing that one would drop far more than this place.
    var scanFolders: [FolderRowModel]
}

final class WorkspaceViewModel: ObservableObject {
    enum Phase {
        case noFolders
        case neverScanned
        case scanning
        case scanned
    }

    private let app: AppModel
    private var forwarder: ChangeForwarder?

    // The three pieces of selection state below live in `PanelUIState` (owned by AppModel), so
    // un-ticked worktrees and open lists survive the panel closing and opening again. Each setter
    // tells SwiftUI to re-render this screen.

    /// Worktrees the user un-ticked. Everything stale is selected by default, so we store the exceptions.
    private var deselected: Set<String> {
        get { app.panelUI.deselectedWorktrees }
        set {
            objectWillChange.send()
            app.panelUI.deselectedWorktrees = newValue
        }
    }

    /// Whether the "N protected worktrees" list is open. Collapsed by default so stale ones stay in focus.
    var protectedExpanded: Bool {
        get { app.panelUI.protectedExpanded }
        set {
            objectWillChange.send()
            app.panelUI.protectedExpanded = newValue
        }
    }

    /// Protected worktrees the user ticked. Empty by default and never touched by "Select all".
    private var protectedSelected: Set<String> {
        get { app.panelUI.protectedSelected }
        set {
            objectWillChange.send()
            app.panelUI.protectedSelected = newValue
        }
    }

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - State

    var phase: Phase {
        if app.scanRoots.isEmpty { return .noFolders }
        if !app.hasScannedWorktrees { return app.isScanningWorktrees ? .scanning : .neverScanned }
        return .scanned
    }

    /// True when the sticky action bar (removal choice, main button, Remove node_modules) is drawn: a finished scan
    /// found old worktrees. With nothing to remove the bar is hidden and the summary says "Nothing to clean up".
    /// Shown when there are old worktrees, or when kept-safe ones are ticked (their "Remove N anyway" lives here too,
    /// so it is never scrolled out of view).
    var showsActionBar: Bool { phase == .scanned && (hasStale || hasProtectedSelection) }

    /// The one plain line under the top of the tab.
    var tabSubtitle: String { PanelTab.workspace.subtitle ?? "" }

    var isScanning: Bool { app.isScanningWorktrees }
    var isBusy: Bool { app.isWorkspaceBusy }
    /// "Removing 3 worktrees…" while an action runs in the background; the list is already updated.
    var actionNote: String? { app.workspaceActionNote }
    /// Old worktrees are deleted for good (a choice) rather than moved to the Trash (the default).
    private var deletesForGood: Bool { app.config.worktreeRemoval == .deleteNow }
    /// The quiet line under the buttons: what happens to the folders.
    var removalFootnote: String {
        deletesForGood
            ? "Old worktrees are deleted for good. node_modules folders go to the Trash."
            : "Folders go to the Trash. Empty the Trash to free the space."
    }
    /// True when the main button deletes for good: it is then drawn in the destructive colour.
    var removalIsDestructive: Bool { deletesForGood }
    /// The Delete | Trash choice is locked while a removal runs or waits for a scan, so the removal does what its
    /// card said.
    var removalChoiceLocked: Bool { app.isWorkspaceBusy || app.removalAfterScan != nil }
    /// "Move to Trash | Delete for good": the choice that used to live in Settings > Advanced, right above the button.
    /// The safe default comes first. "Delete for good" is the danger choice: red words, a red pill with a warning sign
    /// once chosen, and VoiceOver reads "Delete for good, permanent".
    var removalChoices: [ChoiceModel] {
        WorkspaceViewModel.removalChoices(selected: app.config.worktreeRemoval)
    }

    static func removalChoices(selected: WorktreeRemovalMode) -> [ChoiceModel] {
        [ChoiceModel(id: WorktreeRemovalMode.trash.rawValue, title: "Move to Trash", isSelected: selected == .trash),
         ChoiceModel(id: WorktreeRemovalMode.deleteNow.rawValue, title: "Delete for good", isSelected: selected == .deleteNow,
                     isDestructive: true, spoken: "Delete for good, permanent")]
    }
    func chooseRemoval(_ id: String) { if let m = WorktreeRemovalMode(rawValue: id) { app.setWorktreeRemoval(m) } }

    /// "Delete merged PR branches (git branch -d)": off by default, so removing a worktree only removes its folder.
    var deleteBranchesTitle: String { "Delete merged PR branches" }
    var deleteBranchesCommand: String { "git branch -d" }
    var deleteBranchesOn: Bool { app.config.deleteMergedBranches }
    var deleteBranchesHelp: String {
        "Also delete the branch of each removed worktree once it is fully merged (git branch -d, never -D). "
            + "Your main branch is never deleted. Off: every branch stays."
    }
    func toggleDeleteBranches() { app.setDeleteMergedBranches(!app.config.deleteMergedBranches) }
    /// The same choice as an item in the action bar's Options menu, with its git command.
    var deleteBranchesMenuTitle: String { "Delete merged PR branches (git branch -d)" }

    /// The one quiet line under the action bar's button: what it does with the choices in its Options menu, so none
    /// of them is hidden. Drawn in the destructive colour when it deletes for good.
    var removalSummary: String {
        WorkspaceViewModel.removalSummary(forGood: deletesForGood, deleteBranches: app.config.deleteMergedBranches)
    }

    static func removalSummary(forGood: Bool, deleteBranches: Bool) -> String {
        let what = forGood ? "Deletes for good" : "Moves to the Trash"
        let branches = deleteBranches ? "merged branches deleted" : "branches stay"
        return what + " \u{00B7} " + branches
    }

    // MARK: - Folders and age (the "Folders and age" disclosure; one home for what Settings > Advanced had)

    /// The folders Keel looks in for worktrees.
    var folderRows: [FolderRowModel] {
        app.scanRoots.map { FolderRowModel(id: $0, display: ($0 as NSString).abbreviatingWithTildeInPath) }
    }
    var staleDaysText: String { "\(app.config.staleDays) d" }
    var canDecreaseStaleDays: Bool { app.config.staleDays > 1 }
    var canIncreaseStaleDays: Bool { app.config.staleDays < 60 }
    func stepStaleDays(_ direction: Int) { app.setStaleDays(app.config.staleDays + direction) }
    func addFolder() { app.addScanFolder() }
    func removeFolder(_ id: String) { app.removeScanFolder(id) }
    var foldersTitle: String { "Folders and age" }
    var staleDaysTitle: String { "Counts as old after" }
    var staleDaysCaption: String { "Days without changes before a worktree counts as old" }
    var addFolderLabel: String { "Add a folder\u{2026}" }
    var noFoldersSubtitle: String {
        "Choose the folders where you keep code. Keel never looks in Documents, Desktop or Downloads unless you add them."
    }
    /// Under the list and the node_modules button's tooltip: what those folders are and how they come back.
    var nodeModulesCaption: String { "node_modules folders hold installed packages; npm install brings them back." }
    var scanButtonLabel: String {
        if app.isScanningWorktrees { return "Looking…" }
        return app.hasScannedWorktrees ? "Check again" : "Find old copies"
    }

    private var staleWorktrees: [Worktree] { app.worktrees.stale }
    private var selectedWorktrees: [Worktree] { staleWorktrees.filter { !deselected.contains($0.id) } }

    // MARK: - Summary

    /// True while sizes of the ticked worktrees are still being measured.
    private var isMeasuringSelection: Bool {
        app.isSizingWorktrees && selectedWorktrees.contains(where: { $0.sizeBytes == nil })
    }

    /// True when the scan found old worktrees (the big number is then drawn; otherwise "Nothing to clean up").
    var hasStale: Bool { !staleWorktrees.isEmpty }
    /// The old worktrees' ids in list order. The tab animates when this changes (a row removed or put back), and only then.
    var staleIds: [String] { staleWorktrees.map { $0.id } }

    /// "4.2 GB", or "Measuring sizes…" while the sizes are still coming in.
    var bigNumber: String {
        if isMeasuringSelection { return "Measuring sizes…" }
        return Fmt.bytes(selectedWorktrees.compactMap { $0.sizeBytes }.reduce(UInt64(0), +))
    }

    /// " in 6 old worktrees" after the number ("4.2 GB in 6 old worktrees"); " in 4 of 6 old worktrees"
    /// when some are un-ticked. nil while measuring, so the screen never says "Measuring… in 6 old worktrees".
    var bigSuffix: String? {
        isMeasuringSelection ? nil
            : WorkspaceText.bigSuffix(selected: selectedWorktrees.count, total: staleWorktrees.count)
    }

    /// When nothing is old: the heading says so, and this says why in one sentence. With folders Keel could not
    /// read it does not claim "nothing": the cards above say what is missing.
    var nothingToCleanText: String {
        blockedCards.isEmpty ? "Nothing to clean up" : WorkspaceText.nothingFoundReadable
    }
    var nothingToCleanReason: String {
        blockedCards.isEmpty
            ? "Everything is in use, recent, or has work that is not saved elsewhere."
            : "Everything Keel could read is in use, recent, or has work that is not saved elsewhere."
    }

    // MARK: - Folders macOS does not let Keel read

    /// One card per place (Desktop, Documents, a volume, or a folder), in the order the scan met them.
    var blockedCards: [BlockedFolderCardModel] {
        let home = app.paths.home
        var cards: [BlockedFolderCardModel] = []
        for folder in app.blockedScanFolders {
            let key = folder.kind.location(of: folder.path, home: home) ?? folder.path
            let root: FolderRowModel? = folder.isScanRoot
                ? FolderRowModel(id: folder.root, display: (folder.root as NSString).abbreviatingWithTildeInPath)
                : nil
            if let index = cards.firstIndex(where: { $0.id == key }) {
                if let root = root, !cards[index].scanFolders.contains(where: { $0.id == root.id }) {
                    cards[index].scanFolders.append(root)
                }
                continue
            }
            let canAsk = app.canAskFolderAccessAgain(folder.kind)
            cards.append(BlockedFolderCardModel(
                id: key, kind: folder.kind,
                title: WorkspaceText.blockedTitle(name: WorkspaceText.blockedName(folder, home: home)),
                body: WorkspaceText.blockedBody(kind: folder.kind, canAskAgain: canAsk),
                canAskAgain: canAsk,
                scanFolders: root.map { [$0] } ?? []))
        }
        return cards
    }

    /// Greyed while tccutil runs or a scan is already reading the folders again.
    var canAskAgain: Bool { !app.isResettingFolderAccess && !app.isScanningWorktrees }
    func askAgain(_ card: BlockedFolderCardModel) { app.askFolderAccessAgain(kind: card.kind) }
    func openFolderSettings() { app.openFilesAndFoldersSettings() }
    func removeBlockedFolder(_ id: String) { app.removeBlockedScanFolder(id) }

    /// "6 worktrees in 3 repos · scanned 2 min ago".
    var subtitle: String {
        let report = app.worktrees
        let worktreeCount = report.worktrees.count
        let worktreeNoun = worktreeCount == 1 ? "worktree" : "worktrees"
        let repoNoun = report.repoCount == 1 ? "repo" : "repos"
        let when = Fmt.relative(from: report.scannedAt, now: Date())
        return "\(worktreeCount) \(worktreeNoun) in \(report.repoCount) \(repoNoun) \u{00B7} scanned \(when)"
    }

    // MARK: - Lists

    var staleRows: [WorktreeRowModel] {
        staleWorktrees.map { wt -> WorktreeRowModel in
            // The reason is worked out from the dates, not read from the saved scan, so an older cache
            // shows the same plain words as a fresh one.
            var subtitle = wt.repoName
            if wt.lastActivity != nil {
                let days = StaleRules.idleDays(lastActivity: wt.lastActivity, now: Date())
                subtitle += " \u{00B7} " + StaleRules.staleReason(merged: wt.isMerged, idleDays: days)
            } else if let reason = wt.staleReason {
                subtitle += " \u{00B7} \(reason)"
            }
            let size = wt.sizeBytes.map { Fmt.bytes($0) } ?? (app.isSizingWorktrees ? "…" : "")
            return WorktreeRowModel(id: wt.id, title: wt.branch ?? wt.folderName, subtitle: subtitle,
                                    sizeText: size, isSelected: !deselected.contains(wt.id))
        }
    }

    var protectedRows: [ProtectedRowModel] {
        let now = Date()
        return app.worktrees.worktrees.compactMap { wt -> ProtectedRowModel? in
            if wt.isPrunable { return nil }
            guard wt.protectionReason != nil || wt.inUse else { return nil }
            let reason = WorkspaceText.keptReason(wt)
            // "repo · size · edited N d ago": the size shows "…" while it is measured.
            var parts = [wt.repoName]
            if let bytes = wt.sizeBytes {
                parts.append(Fmt.bytes(bytes))
            } else if app.isSizingWorktrees {
                parts.append("…")
            }
            if let age = StaleRules.activityText(lastActivity: wt.lastActivity, now: now) { parts.append(age) }
            let blocked = ProtectedRemovalPlan.blockedReason(wt)
            return ProtectedRowModel(id: wt.id, title: wt.branch ?? wt.folderName,
                                     reason: reason, meta: parts.joined(separator: " \u{00B7} "), path: wt.path,
                                     isSelectable: blocked == nil, isSelected: protectedSelected.contains(wt.id),
                                     blockedText: blocked)
        }
    }

    /// "Kept safe: 3 — they have unsaved work": the collapsed group says why they are not offered.
    var protectedDisclosureTitle: String {
        var withWork = 0
        var inUseOnly = 0
        var other = 0
        for wt in app.worktrees.worktrees where !wt.isPrunable {
            if wt.protectionReason == nil {
                if wt.inUse { inUseOnly += 1 }
            } else if wt.isDirty || wt.localOnlyCommits > 0 {
                withWork += 1          // uncommitted changes or commits not pushed
            } else {
                other += 1             // locked, own git filters, submodules, could not be checked
            }
        }
        return WorkspaceText.keptTitle(withWork: withWork, inUseOnly: inUseOnly, other: other)
    }

    // MARK: - Removing protected worktrees (explicit opt-in)

    private var selectedProtected: [Worktree] {
        app.worktrees.worktrees.filter { protectedSelected.contains($0.id) && ProtectedRemovalPlan.isSelectable($0) }
    }

    var hasProtectedSelection: Bool { !selectedProtected.isEmpty }

    /// "Remove 2 protected · 3.1 GB"
    var removeProtectedLabel: String {
        let list = selectedProtected
        let bytes = list.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        let size = (app.isSizingWorktrees && list.contains { $0.sizeBytes == nil }) ? "…" : Fmt.bytes(bytes)
        return ProtectedRemovalPlan.buttonLabel(count: list.count, sizeText: size)
    }

    var canRemoveProtected: Bool { hasProtectedSelection && !app.isWorkspaceBusy && !app.isScanningWorktrees }

    func toggleProtected(_ id: String) {
        guard let wt = app.worktrees.worktrees.first(where: { $0.id == id }),
              ProtectedRemovalPlan.isSelectable(wt) else { return }
        if protectedSelected.contains(id) { protectedSelected.remove(id) } else { protectedSelected.insert(id) }
    }

    /// Confirm card: one question with the count and the amount, one sentence, and under Details every
    /// worktree with exactly what is at stake and how the work stays recoverable.
    func requestRemoveProtected() {
        let items = ProtectedRemovalPlan.plan(for: selectedProtected, now: Date())
        guard !items.isEmpty else { return }
        // Name a size only when every item was measured (see requestTrash).
        let total = items.compactMap { $0.worktree.sizeBytes }.reduce(UInt64(0), +)
        let measuring = items.contains { $0.worktree.sizeBytes == nil }
        let lines = items.map { item -> String in
            var line = ProtectedRemovalPlan.confirmLine(item)
            if item.worktree.sizeBytes == nil { line += " · measuring size" }
            return line
        }
        let noun = items.count == 1 ? "worktree" : "worktrees"
        let using = measuring ? "" : ", using \(Fmt.bytes(total))"
        app.requestConfirm(ConfirmRequest(
            title: "Remove \(items.count) \(noun) with unsaved work\(using)?",
            message: ProtectedRemovalPlan.confirmMessage,
            // Never folded: what happens to each one (stash, rescue branch) must be read before removing.
            details: lines + ProtectedRemovalPlan.explanations(for: items),
            confirmLabel: ProtectedRemovalPlan.buttonLabel(count: items.count,
                                                           sizeText: measuring ? "measuring" : Fmt.bytes(total)),
            onConfirm: { [app = self.app] in app.removeProtectedWorktrees(items) },
            isDestructive: true,
            shownEvent: .cleanupConfirmShown(kind: .protected, count: items.count),
            cancelEvent: .cleanupCancelled(kind: .protected)))
    }

    /// The records "Prune" would remove: the folder is gone, and the record is neither locked nor
    /// on a drive that is not connected (those carry a protection reason and are never touched).
    private var removableRecords: [Worktree] {
        app.worktrees.worktrees.filter { $0.isPrunable && $0.protectionReason == nil }
    }

    /// Records git lists as gone that Keel leaves alone (locked, or on a drive that is not connected).
    private var heldBackRecordCount: Int {
        app.worktrees.worktrees.filter { $0.isPrunable && $0.protectionReason != nil }.count
    }

    /// Shown under the "Tidy up" row title.
    var pruneExplanation: String {
        var text = "Git still lists copies whose folders you deleted. Tidying up removes only those entries; no files are touched."
        let held = heldBackRecordCount
        if held > 0 {
            text += " \(held) more \(held == 1 ? "is" : "are") left alone (locked, or on a drive that is not connected)."
        }
        return text
    }

    var prunableCount: Int { removableRecords.count }

    /// "2 deleted copies are still listed by git"
    var prunableTitle: String {
        let n = prunableCount
        return n == 1 ? "1 deleted copy is still listed by git" : "\(n) deleted copies are still listed by git"
    }

    /// Every stale worktree is ticked. Counted from the list itself, so an id left in `deselected` by a
    /// worktree that is gone since does not count.
    var allSelected: Bool { selectedWorktrees.count == staleWorktrees.count }
    /// Some, not all, are ticked: the "Select all" box shows a dash.
    var someSelected: Bool { !selectedWorktrees.isEmpty && !allSelected }
    /// "9 of 12 selected" next to "Select all".
    var selectionCountText: String { "\(selectedWorktrees.count) of \(staleWorktrees.count) selected" }

    // MARK: - Buttons

    var trashButtonLabel: String {
        let selected = selectedWorktrees
        if selected.isEmpty { return "Select old worktrees first" }
        let bytes = selected.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        let size = (app.isSizingWorktrees && selected.contains { $0.sizeBytes == nil }) ? "…" : Fmt.bytes(bytes)
        return deletesForGood ? "Delete \(selected.count) \u{00B7} \(size)" : "Move \(selected.count) to Trash \u{00B7} \(size)"
    }

    /// The selected worktrees that have a node_modules folder (or may have: not measured yet).
    private var nodeModulesTargets: [Worktree] {
        selectedWorktrees.filter { ($0.nodeModulesBytes ?? 1) > 0 }
    }

    private var isMeasuringNodeModules: Bool {
        app.isSizingWorktrees && nodeModulesTargets.contains { $0.nodeModulesBytes == nil }
    }

    /// "Remove node_modules · 1.1 GB": says what it does and how much. (The folders go to the Trash; the
    /// confirm card says so.)
    var nodeModulesButtonLabel: String {
        let targets = nodeModulesTargets
        guard !targets.isEmpty else { return "Remove node_modules" }
        let label = "Remove node_modules"
        if isMeasuringNodeModules { return label + " · …" }
        let bytes = targets.compactMap { $0.nodeModulesBytes }.reduce(UInt64(0), +)
        return bytes > 0 ? label + " · " + Fmt.bytes(bytes) : label
    }

    // Allowed while a scan runs: the rows go at once and the removal waits for the scan (AppModel.trashWorktrees).
    // Only one removal at a time.
    /// True when old worktrees are ticked. With none ticked and kept-safe ones ticked, "Remove N anyway" takes the
    /// main button's place in the sticky bar instead of sitting beside a disabled "Select old worktrees first".
    var hasStaleSelection: Bool { !selectedWorktrees.isEmpty }
    var protectedBarSummary: String { ProtectedRemovalPlan.barSummary }

    var canTrash: Bool { !selectedWorktrees.isEmpty && !app.isWorkspaceBusy && app.removalAfterScan == nil }
    var canTrashNodeModules: Bool { !nodeModulesTargets.isEmpty && !app.isWorkspaceBusy && !app.isScanningWorktrees }

    /// "Tidy up": removes git's entries for copies whose folders are gone.
    var pruneButtonLabel: String { "Tidy up" }

    // MARK: - Intents

    /// The user's own Rescan: measure every size again, too.
    func scan() { app.scanWorkspace(remeasure: true, trigger: .manual) }

    func toggle(_ id: String) {
        if deselected.contains(id) { deselected.remove(id) } else { deselected.insert(id) }
    }

    func toggleAll() {
        if allSelected {
            deselected = Set(staleWorktrees.map { $0.id })
        } else {
            deselected = []
        }
    }

    func reveal(path: String) { app.revealInFinder(path) }
    func openInTerminal(path: String) { app.openFolderInTerminal(path) }
    func toggleProtectedExpanded() { protectedExpanded.toggle() }

    func requestTrash() {
        let list = selectedWorktrees
        guard !list.isEmpty else { return }
        // A size is only named when every item has been measured; a partial sum (or "0 KB" when
        // nothing is measured yet) would understate what is being moved.
        let total = list.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        let measuring = list.contains { $0.sizeBytes == nil }
        let sizeText = measuring ? "measuring" : Fmt.bytes(total)
        let noun = list.count == 1 ? "worktree" : "worktrees"
        // Branches are deleted only when "Delete merged PR branches" is ticked; the choice is captured here, so the
        // card and the removal always agree.
        let deleteBranches = app.config.deleteMergedBranches
        var branches = 0
        if deleteBranches {
            branches = list.filter {
                StaleRules.branchToDelete(branch: $0.branch, isMerged: $0.isMerged, defaultRef: $0.defaultBranch) != nil
            }.count
        }
        let forGood = deletesForGood
        let branchNote: String
        if !deleteBranches {
            branchNote = " Every branch stays; only the folders leave this Mac."
        } else if branches == 0 {
            branchNote = forGood ? " Their branches stay." : ""
        } else {
            branchNote = (branches == 1 ? " Its merged branch is deleted too." : " \(branches) merged branches are deleted too.")
                + (forGood && branches < list.count ? " Other branches stay." : "")
        }
        let sentence: String
        if forGood {
            // Files git ignores (.env, build output) are not in any commit: they are gone with the folder.
            sentence = (measuring ? "Sizes are still being measured. " : "They use \(Fmt.bytes(total)). ")
                + "Deleted for good, with files git ignores, like .env or build output." + branchNote
        } else {
            sentence = (measuring
                ? "You can put them back until you empty the Trash. Sizes are still being measured."
                : "They use \(Fmt.bytes(total)), and you can put them back until you empty the Trash.") + branchNote
        }
        // The one sentence the card always shows about branches; the full explanation (and the git command) is in
        // the folded details.
        let branchRule = branches > 0 ? " Branches are deleted only if fully merged; your main branch never is." : ""
        let branchTail = deleteBranches
            ? " and deletes branches that are fully merged (git branch -d, never -D). The default branch is never deleted."
            : ". Branches are kept: tick Delete merged PR branches to have merged ones deleted with git branch -d."
        let longTail = forGood
            ? "Keel checks each one again first (nothing open in it, no unsaved changes, no unpushed commits), then removes git's records for them" + branchTail + " This cannot be undone."
            : "Keel then removes git's records for them" + branchTail + " Disk space is only freed when you empty the Trash."
        app.requestConfirm(ConfirmRequest(
            title: forGood ? "Delete \(list.count) old \(noun) permanently?" : "Move \(list.count) old \(noun) to the Trash?",
            message: sentence + branchRule,
            // Deleting for good cannot be undone, so its list is always open: every worktree and branch the card
            // deletes is visible before the button is pressed ("nothing is deleted that the card does not list").
            // Moving to the Trash can be undone: up to five stay open, more sit behind Details (the message
            // above already names the count).
            details: forGood
                ? list.map { detailLine($0, deleteBranches: deleteBranches) } + [longTail]
                : ConfirmRequest.listDetails(list.map { detailLine($0, deleteBranches: deleteBranches) }, extra: [longTail]),
            confirmLabel: forGood ? "Delete \(list.count) \u{00B7} \(sizeText)" : "Move \(list.count) to Trash \u{00B7} \(sizeText)",
            // Capture the long-lived AppModel, not this view model: the panel (and this view
            // model) may be closed and recreated while the confirm card is still pending.
            onConfirm: { [app = self.app] in
                app.trashWorktrees(list, mode: forGood ? .deleteNow : .trash, deleteBranches: deleteBranches)
            },
            isDestructive: forGood,
            isPermanent: forGood,
            shownEvent: .cleanupConfirmShown(kind: .worktree, count: list.count),
            cancelEvent: .cleanupCancelled(kind: .worktree)))
    }

    /// "1.2 GB · repo / folder · deletes branch feature-x" for the confirm card's Details: the amount leads.
    /// Every branch that will be deleted is named here; nothing is deleted that the card does not list.
    private func detailLine(_ wt: Worktree, deleteBranches: Bool) -> String {
        var line = (wt.sizeBytes.map { Fmt.bytes($0) } ?? "measuring size")
        line += " \u{00B7} \(wt.repoName) / \(wt.folderName)"
        if deleteBranches,
           let branch = StaleRules.branchToDelete(branch: wt.branch, isMerged: wt.isMerged, defaultRef: wt.defaultBranch) {
            line += " \u{00B7} deletes branch \(branch)"
        }
        return line
    }

    func requestTrashNodeModules() {
        let list = nodeModulesTargets
        guard !list.isEmpty else { return }
        let total = list.compactMap { $0.nodeModulesBytes }.reduce(UInt64(0), +)
        let measuring = list.contains { $0.nodeModulesBytes == nil }
        let sizeText = measuring ? "measuring" : Fmt.bytes(total)
        let noun = list.count == 1 ? "worktree" : "worktrees"
        let sentence = measuring
            ? "Only the node_modules folders go to the Trash; your code stays."
            : "Only the node_modules folders go to the Trash (\(Fmt.bytes(total))); your code stays."
        app.requestConfirm(ConfirmRequest(
            title: "Remove node_modules from \(list.count) \(noun)?",
            message: sentence,
            details: ConfirmRequest.listDetails(
                list.map { (wt: Worktree) -> String in
                    (wt.nodeModulesBytes.map { Fmt.bytes($0) } ?? "measuring size") + " \u{00B7} \(wt.repoName) / \(wt.folderName)"
                },
                extra: ["Run your package manager's install to bring them back."]),
            confirmLabel: "Remove node_modules \u{00B7} \(sizeText)",
            onConfirm: { [app = self.app] in
                app.trashNodeModules(in: list)
            },
            shownEvent: .cleanupConfirmShown(kind: .nodeModules, count: list.count),
            cancelEvent: .cleanupCancelled(kind: .nodeModules)))
    }

    func requestPrune() {
        let records = removableRecords
        guard !records.isEmpty else { return }
        let n = records.count
        app.requestConfirm(ConfirmRequest(
            title: "Tidy up \(n) deleted \(n == 1 ? "copy" : "copies")?",
            message: "Git still lists these copies, but their folders are gone. Tidying up removes only git's entry for each; no files are deleted.",
            details: ConfirmRequest.listDetails(records.map { pruneLine($0) }),
            confirmLabel: pruneButtonLabel,
            // The records are captured now, so the action removes exactly what this card lists.
            onConfirm: { [app = self.app] in
                app.pruneWorktreeRecords(records)
            },
            shownEvent: .cleanupConfirmShown(kind: .pruneRecords, count: records.count),
            cancelEvent: .cleanupCancelled(kind: .pruneRecords)))
    }

    /// "repo / folder", plus a note for a worktree with no branch (its commits get a branch first).
    private func pruneLine(_ wt: Worktree) -> String {
        var line = "\(wt.repoName) / \(wt.folderName)"
        if wt.branch == nil {
            line += " \u{00B7} no branch: its latest commit is kept on a keel-rescue/ branch unless it is already merged"
        }
        return line
    }
}
