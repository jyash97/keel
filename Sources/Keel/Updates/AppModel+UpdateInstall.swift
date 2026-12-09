// AppModel+UpdateInstall.swift
// Layer: Features. "Update now" in Settings: Keel downloads the newer version, checks it (KeelCore
// UpdateInstallRules: the release's SHA-256, the same Team ID, Keel's bundle id, the offered version), puts it next to
// the app, quits, and a small script swaps the two copies and opens the new one. Agents keep running while Keel is
// away for those few seconds: the hooks step aside when Keel is not running.
// Offered only when this copy is Developer ID signed, installed (not on the disk image or translocated) and its folder
// can be written (`updateInstallBlocker`); otherwise Settings shows Download alone, as before.
// Threading: `updateInstallState` is main-thread state; the work runs on `updateQueue`.
import Foundation
import KeelCore

extension AppModel {

    /// Why "Update now" is not offered for the update shown; nil when it is (or when there is no update).
    var updateInstallBlocker: UpdateInstallRules.Blocker? {
        guard let info = availableUpdate else { return nil }
        let app = UpdateInstaller.appPath
        return UpdateInstallRules.blocker(teamID: updateTeamID, appPath: app,
                                          folderWritable: UpdateInstaller.folderWritable(appPath: app),
                                          downloadURL: info.url)
    }

    /// True when Settings shows "Update now".
    var canInstallUpdate: Bool { availableUpdate != nil && updateInstallBlocker == nil }

    /// "Update now". Does nothing while one runs.
    func installUpdate() {
        guard let info = availableUpdate, canInstallUpdate, let team = updateTeamID,
              !updateInstallState.isBusy,
              // The address is checked again here: the remembered update comes from UserDefaults.
              UpdateRules.isAllowedDownload(info.url, updateURL: buildConfig.updateURL) else { return }
        updateInstallState = .downloading(fraction: nil)
        let running = AppModel.appVersion
        updateQueue.async { [weak self] in
            var lastPercent = -1
            let result = UpdateInstaller.prepare(info, runningVersion: running, teamID: team) { state in
                // At most one main-thread update per whole percent (and one while the size is unknown).
                if case .downloading(let fraction) = state {
                    let percent = fraction.map { Int($0 * 100) } ?? -2
                    if percent == lastPercent { return }
                    lastPercent = percent
                }
                DispatchQueue.main.async { self?.updateInstallProgress(state) }
            }
            DispatchQueue.main.async { self?.updateInstallPrepared(result) }
        }
    }

    private func updateInstallProgress(_ state: UpdateInstallState) {
        guard updateInstallState.isBusy, updateInstallState != .restarting else { return }
        updateInstallState = state
    }

    private func updateInstallPrepared(_ result: Result<UpdateInstaller.Prepared, UpdateInstallFailure>) {
        switch result {
        case .failure(let failure):
            updateInstallState = .failed(failure)
        case .success(let prepared):
            updateInstallState = .restarting
            guard UpdateInstaller.finish(prepared) else {
                UpdateInstaller.discard(prepared)
                updateInstallState = .failed(.copy)
                return
            }
            // A moment for Settings to say "Restarting Keel…", then quit; the script waits for this process to end.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.quitApp() }
        }
    }

    /// At launch: deletes the staging folder of an update that never finished.
    func cleanUpdateLeftovers() {
        let app = UpdateInstaller.appPath
        guard UpdateInstallRules.isInstalledLocation(app) else { return }
        updateQueue.async { UpdateInstaller.removeLeftovers(appPath: app) }
    }
}
