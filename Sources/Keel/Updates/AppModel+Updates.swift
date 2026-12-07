// AppModel+Updates.swift
// Layer: Features. The "a new version is out" notice.
// If this build has an update address (KEEL_UPDATE_URL in Info.plist) and "Check for updates" is on,
// Keel fetches one small JSON file at most once a day (and at launch when the last check is more than a
// day old). If it names a newer version that this Mac can run, Settings shows "Keel 0.8.1 is out ·
// Download", the panel footer shows "Update available", and one notification is sent for that version.
// Keel never downloads or installs anything: Download opens the address in the browser.
// What is sent: a GET for the file. No body, no version, no identifier. With the switch off, nothing at all.
// The saved values (last check, the update found, the version already announced) are in UpdateStore.
//
// Threading: `availableUpdate` and `updateFetchInFlight` are main-thread state; the GET runs on
// `updateQueue` and the answer returns to main.
import Foundation
import KeelCore

extension AppModel {

    /// The Mac's macOS version, for the file's `minimumMacOS`.
    private static var macOSVersion: SemanticVersion {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return SemanticVersion(major: v.majorVersion, minor: v.minorVersion, patch: v.patchVersion)
    }

    /// Called once from `init`: shows the update found earlier, if it is still newer than this build.
    func loadUpdates() {
        guard config.checkForUpdates else { return }
        availableUpdate = UpdateRules.visible(rememberedUpdate(), current: AppModel.appVersion,
                                              macOS: AppModel.macOSVersion)
    }

    /// The update found earlier, only while its address is still one Download may open.
    private func rememberedUpdate() -> UpdateInfo? {
        guard let info = updateStore.loadAvailable(),
              UpdateRules.isAllowedDownload(info.url, updateURL: buildConfig.updateURL) else { return nil }
        return info
    }

    /// Called from `apply` on every refresh, but looks at the schedule at most once a minute: fetches the
    /// file when a day has passed.
    func updateTick(now: Date) {
        if abs(now.timeIntervalSince(lastUpdateTick)) < 60 { return }
        lastUpdateTick = now
        checkForUpdateNow(now: now)
    }

    /// Fetches the version file when checks are on, there is an address and the last check was a day ago.
    private func checkForUpdateNow(now: Date) {
        guard let url = buildConfig.updateURL, !updateFetchInFlight,
              UpdateRules.shouldCheck(enabled: config.checkForUpdates, hasURL: true,
                                      lastCheck: updateStore.loadLastCheck(), now: now) else { return }
        updateFetchInFlight = true
        // Written down before the request, so a failing network is still asked only once a day.
        updateStore.saveLastCheck(now)
        let client = UpdateClient(transport: updateTransport)
        updateQueue.async { [weak self] in
            let result = client.fetch(url)
            DispatchQueue.main.async { self?.updateFetchFinished(result) }
        }
    }

    private func updateFetchFinished(_ result: UpdateFetchResult) {
        updateFetchInFlight = false
        // Switched off while the request ran: forget the answer.
        guard config.checkForUpdates else { return }
        guard case .info(let info) = result else { return }   // nothing usable: keep what was known
        guard UpdateRules.isNewer(info, than: AppModel.appVersion, macOS: AppModel.macOSVersion) else {
            updateStore.saveAvailable(nil)
            if availableUpdate != nil { availableUpdate = nil }
            return
        }
        updateStore.saveAvailable(info)
        if availableUpdate != info {
            if availableUpdate?.version != info.version { track(.updateAvailableShown(version: info.version)) }
            availableUpdate = info
        }
        if UpdateRules.shouldNotify(info, notifiedVersion: updateStore.loadNotifiedVersion()) {
            updateStore.saveNotifiedVersion(info.version)
            let text = UpdateText.notice(info)
            // A Later notice (decision 5): silent, in the next summary, held in quiet hours, and taken back at the
            // next launch of that version (AppModel+NotificationsDelivery).
            notice(id: "update:" + info.version, title: text.title, body: text.body)
        }
    }

    // MARK: - Settings

    /// The "Check for updates" switch. Off: no request at all and the notice goes away.
    func setCheckForUpdates(_ on: Bool) {
        if on != config.checkForUpdates { trackFeature(.checkForUpdates, on: on, source: .settings) }
        updateConfig { $0.checkForUpdates = on }
        if on {
            checkForUpdateNow(now: Date())   // still at most once a day
            availableUpdate = UpdateRules.visible(rememberedUpdate(), current: AppModel.appVersion,
                                                  macOS: AppModel.macOSVersion)
        } else {
            availableUpdate = nil
        }
    }

    /// "Download": opens the address in the browser.
    func downloadUpdate() {
        // The address is checked again here: the remembered update comes from UserDefaults.
        guard let info = availableUpdate,
              UpdateRules.isAllowedDownload(info.url, updateURL: buildConfig.updateURL) else { return }
        track(.updateDownloadClicked(version: info.version))
        platform.openURL(info.url)
        platform.closePanel()
    }
}
