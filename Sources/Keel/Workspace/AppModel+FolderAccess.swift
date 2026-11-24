// AppModel+FolderAccess.swift
// Layer: Features. The Cleanup tab's card for folders macOS does not let Keel read (WorktreeReport.blocked):
// "Ask again", "Open System Settings" and "Remove folder".
//
// Ask again: `tccutil reset <service> <Keel's bundle id>` (PlatformActions.resetFolderAccess, off the main thread),
// then a scan at once. The scan's first read of the folder brings up macOS's own prompt again ("Keel would like to
// access files in your Desktop folder"); Allow, and that scan already finds the repos there. If the reset fails, a
// toast says why and System Settings > Files and Folders opens instead.
// Open System Settings: that same page; when Keel becomes the active app again, the workspace is scanned once more.
// Keel runs `tccutil` only from here, only when the person presses Ask again, and only for its own bundle id.
import Foundation
import KeelCore

extension AppModel {

    /// The blocked folders worth a card: only those found under a scan folder that is still in the list
    /// (one removed since the scan no longer counts).
    var blockedScanFolders: [BlockedFolder] {
        let roots = Set(scanRoots)
        return worktrees.blocked.filter { roots.contains($0.root) }
    }

    /// True when "Ask again" can work for this place: it has a privacy service and Keel runs as an app.
    func canAskFolderAccessAgain(_ kind: ProtectedFolderKind) -> Bool {
        FolderAccessRules.canAskAgain(kind: kind, bundleId: platform.ownBundleIdentifier)
    }

    /// Intent: the card's "Ask again".
    func askFolderAccessAgain(kind: ProtectedFolderKind) {
        guard !isResettingFolderAccess else { return }
        guard let service = kind.tccService, canAskFolderAccessAgain(kind) else {
            openFilesAndFoldersSettings()
            return
        }
        isResettingFolderAccess = true
        platform.resetFolderAccess(service: service) { [weak self] failure in
            guard let self = self else { return }
            self.isResettingFolderAccess = false
            if let failure = failure {
                self.showToast("Keel couldn't ask macOS again: \(failure). Turn Keel on in System Settings instead.",
                               isError: true)
                // A moment later, so the toast is on screen before System Settings comes forward.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.openFilesAndFoldersSettings()
                }
                return
            }
            self.rescanForFolderAccess()
        }
    }

    /// Intent: the card's "Open System Settings" (Privacy & Security > Files and Folders).
    func openFilesAndFoldersSettings() {
        rescanWhenActiveAgain = true
        platform.openFilesAndFoldersSettings()
        platform.closePanel()
    }

    /// Keel became the active app (AppDelegate). Back from System Settings: scan once, so a folder turned on
    /// there is read and its card goes away.
    func rescanIfFolderAccessMayHaveChanged() {
        guard rescanWhenActiveAgain else { return }
        rescanWhenActiveAgain = false
        rescanForFolderAccess()
    }

    /// Intent: the card's "Remove folder". The same as Remove in "Folders and age"; the card goes at once.
    func removeBlockedScanFolder(_ path: String) {
        removeScanFolder(path)
        worktrees.blocked.removeAll { $0.root == path }
    }

    /// A scan now, or right after the clean-up action that is running (finishWorkspaceAction scans then).
    private func rescanForFolderAccess() {
        if isWorkspaceBusy {
            rescanAfterCurrentScan = true
            return
        }
        scanWorkspace(remeasure: false, trigger: .manual)
    }
}
