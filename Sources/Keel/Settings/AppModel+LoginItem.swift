// AppModel+LoginItem.swift
// Layer: Features. Open at login: the switch in Settings, the repair at launch, and the buttons next to it.
// The user's choice is kept in Config (`openAtLogin`, `loginItemPath`) apart from what macOS says, so a
// login item that macOS lost, or that points at an old copy or build of the app, is put right at the next launch
// (an ad-hoc build is moved to the launch agent then; see LoginItem).
// The calls into ServiceManagement run on the action queue, never on the main thread; the answer comes
// back to the main thread. The decisions are in KeelCore/Core/LoginItemRules.
import Foundation
import KeelCore

extension AppModel {

    /// Where the running app lives (decides whether Settings shows the "move Keel" note). Only a path under
    /// /Volumes asks the volume whether it is read-only (a disk image is; an external disk usually is not).
    var appLocation: LoginItemLocation {
        let url = Bundle.main.bundleURL
        let readOnly: Bool? = url.path.hasPrefix("/Volumes/")
            ? (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly : nil
        return LoginItemRules.location(bundlePath: url.path, home: paths.home, volumeIsReadOnly: readOnly)
    }

    /// The switch. Turning it on sets it up and then shows what the system really says. `done` gets the answer on
    /// the main thread (Settings shows a failure right under the switch); without it, a failure goes to
    /// `settingsError` (the setup's last screen passes no `done`). A copy that cannot open at login (translocated, on
    /// a disk image) is answered at once, without waiting behind other work on the action queue.
    func setLoginItem(_ enabled: Bool, done: ((LoginItemResult) -> Void)? = nil) {
        if done == nil { settingsError = nil }
        if settingsRuntime.loginRepairProblem != nil { changeSettingsRuntime { $0.loginRepairProblem = nil } }
        if enabled, let text = LoginItemText.cannotTurnOn(for: appLocation) {
            finishLoginItemChange(LoginItemResult(status: loginItemStatus, error: text), wanted: true, done: done)
            return
        }
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let result = self.platform.setLoginItem(enabled: enabled)
            DispatchQueue.main.async { self.finishLoginItemChange(result, wanted: enabled, done: done) }
        }
    }

    /// Main thread. The stored choice follows what happened: after On, on when macOS or the launch agent
    /// took it (or macOS waits for approval); after Off, on only when macOS kept it on (so the next launch
    /// does not treat a failed Off as an old record and register it again). The path is stored only when
    /// the item was made from this copy: a translocated copy never registers, and its path dies at restart.
    private func finishLoginItemChange(_ result: LoginItemResult, wanted: Bool, done: ((LoginItemResult) -> Void)?) {
        if wanted != config.openAtLogin { trackFeature(.openAtLogin, on: wanted, source: .settings) }
        if wanted { track(.loginItemResult(analyticsLoginItemStatus(result))) }
        loginItemStatus = result.status
        if let text = result.error, done == nil { settingsError = text }
        let on = wanted ? result.status != .off : result.status.isOn
        let path: String? = on && LoginItemRules.canRegister(appLocation) ? Bundle.main.bundleURL.path : nil
        let stamp: String? = path == nil ? nil : platform.loginItemBuildStamp
        updateConfig {
            $0.openAtLogin = on
            $0.loginItemPath = path
            $0.loginItemStamp = stamp
        }
        done?(result)
    }

    /// What macOS said after turning Open at login on, as a usage-stats value.
    private func analyticsLoginItemStatus(_ result: LoginItemResult) -> AnalyticsLoginItemStatus {
        switch result.status {
        case .enabled: return .enabled
        case .needsApproval: return .needsApproval
        case .launchAgent: return .launchAgent
        case .off:
            if appLocation == .translocated { return .translocated }
            trackError(.loginItem, .unknown)
            return .failed
        }
    }

    /// At every launch: if the user wanted Open at login, make sure it still works (see
    /// `LoginItemRules.selfHeal`). A translocated copy or one on a disk image is left alone. Stays quiet unless something
    /// fails; then Settings says why right under the Open at login switch (`loginItemRepairProblem`), not in a note at
    /// the top of Settings.
    /// The repair only acts when the user wanted it on (or v0.9.0 had it on), so the choice is stored as on
    /// even when the repair failed: the next launch tries again. The path and build stamp are stored only after it worked.
    func healLoginItem() {
        let wants = config.openAtLogin
        let stored = config.loginItemPath
        let storedStamp = config.loginItemStamp
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            guard let result = self.platform.healLoginItem(wantsOpenAtLogin: wants, storedPath: stored,
                                                           storedStamp: storedStamp) else { return }
            let stamp = self.platform.loginItemBuildStamp
            DispatchQueue.main.async {
                self.loginItemStatus = result.status
                if let text = result.error { self.changeSettingsRuntime { $0.loginRepairProblem = text } }
                let path = Bundle.main.bundleURL.path
                self.updateConfig {
                    $0.openAtLogin = true
                    if result.status != .off {
                        $0.loginItemPath = path
                        $0.loginItemStamp = stamp
                    }
                }
            }
        }
    }

    // MARK: - The buttons next to the switch

    /// The launch-time repair of Open at login failed (nil once the switch was used or macOS says it is on).
    var loginItemRepairProblem: String? {
        loginItemStatus.isOn ? nil : settingsRuntime.loginRepairProblem
    }

    /// "Show in Finder": selects Keel.app, the copy the person opened. For a temporary copy macOS made (translocated),
    /// that is the original (often in Downloads), never the hidden read-only copy that runs. The panel closes, as for
    /// every hand-off.
    func revealAppInFinder() {
        revealInFinder(appOriginalPath ?? Bundle.main.bundleURL.path)
    }

    func openApplicationsFolder() {
        platform.openFolder(path: "/Applications")
        platform.closePanel()
    }

    func openLoginItemsSettings() {
        platform.openLoginItemsSettings()
        platform.closePanel()
    }
}
