// AppModel+LoginItem.swift
// Layer: Features. Open at login: the switch in Settings, the repair at launch, and the buttons next to it.
// The user's choice is kept in Config (`openAtLogin`, `loginItemPath`) apart from what macOS says, so a
// login item that macOS lost, or that points at an old copy of the app, is put right at the next launch.
// The calls into ServiceManagement run on the action queue, never on the main thread; the answer comes
// back to the main thread. The decisions are in KeelCore/Core/LoginItemRules.
import Foundation
import KeelCore

extension AppModel {

    /// Where the running app lives (decides whether Settings shows the "move Keel" note).
    var appLocation: LoginItemLocation {
        LoginItemRules.location(bundlePath: Bundle.main.bundleURL.path, home: paths.home)
    }

    /// The switch. Turning it on registers and then shows what the system really says.
    func setLoginItem(_ enabled: Bool) {
        settingsError = nil
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let result = self.platform.setLoginItem(enabled: enabled)
            DispatchQueue.main.async { self.finishLoginItemChange(result, wanted: enabled) }
        }
    }

    /// Main thread. The stored choice follows what happened: after On, on when macOS or the launch agent
    /// took it (or macOS waits for approval); after Off, on only when macOS kept it on (so the next launch
    /// does not treat a failed Off as an old record and register it again). The path is stored only when
    /// the item was made from this copy: a translocated copy never registers, and its path dies at restart.
    private func finishLoginItemChange(_ result: LoginItemResult, wanted: Bool) {
        if wanted != config.openAtLogin { trackFeature(.openAtLogin, on: wanted, source: .settings) }
        if wanted { track(.loginItemResult(analyticsLoginItemStatus(result))) }
        loginItemStatus = result.status
        if let text = result.error { settingsError = text }
        let on = wanted ? result.status != .off : result.status.isOn
        let path: String? = on && LoginItemRules.canRegister(appLocation) ? Bundle.main.bundleURL.path : nil
        let stamp: String? = path == nil ? nil : platform.loginItemBuildStamp
        updateConfig {
            $0.openAtLogin = on
            $0.loginItemPath = path
            $0.loginItemStamp = stamp
        }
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
    /// `LoginItemRules.selfHeal`). A translocated app is left alone. Stays quiet unless something fails.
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
                if let text = result.error { self.settingsError = text }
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

    /// "Show in Finder": selects Keel.app. The panel closes, as for every hand-off.
    func revealAppInFinder() {
        revealInFinder(Bundle.main.bundleURL.path)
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
