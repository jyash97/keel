// UpdatesViewModel.swift
// Layer: Features (view model for the update notice).
// The values and intents for Settings > Updates (the "Keel 0.8.1 is out" line, Download and the "Check for
// updates" switch) and the quiet "Update available" line in the panel footer. All words come from KeelCore
// (UpdateText); this class only picks which ones to show. Views never see AppModel or the update rules.
import Foundation
import Combine
import KeelCore

final class UpdatesViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Settings > Updates

    /// "Keel 0.8.1 is out", nil when there is no newer version.
    var updateHeadline: String? { app.availableUpdate.map { UpdateText.headline($0) } }
    /// The one line of release notes, nil when the file had none.
    var updateNotes: String? { app.availableUpdate?.notes }
    func downloadUpdate() { app.downloadUpdate() }

    /// The switch is shown only in a build that has an update address (without one it could never check).
    var showsCheckSection: Bool { app.buildConfig.updateURL != nil }
    var checkForUpdatesOn: Bool { app.config.checkForUpdates }
    func setCheckForUpdates(_ on: Bool) { app.setCheckForUpdates(on) }
    /// The line under "Check now", nil before the first click.
    var checkStatusLine: String? { UpdateText.checkStatus(app.updateCheckStatus) }
    var checkStatusIsProblem: Bool {
        app.updateCheckStatus == .unreachable || app.updateCheckStatus == .unreadable
    }
    var isCheckingByHand: Bool { app.updateCheckStatus == .checking }
    func checkNow() { app.checkForUpdatesByHand() }
    /// "Version 1.0.1" next to Check now.
    var currentVersionCaption: String { "Version \(AppModel.appVersion)" }

    /// The caption under the switch.
    var checkForUpdatesCaption: String {
        if app.buildConfig.updateURL == nil { return "This build has no update address, so it never checks." }
        return "Once a day Keel fetches one small file that names the newest version. Nothing is sent but the request. Keel never downloads or installs anything."
    }

    // MARK: - The quiet line in the panel footer

    /// "Update available" for the footer, nil when there is none.
    var updateFooter: String? { app.availableUpdate == nil ? nil : UpdateText.footerLine }
    /// The footer's "Update available": Settings, scrolled to the top where the update line is (the panel scrolls a
    /// new screen to its top, PanelView).
    func openSettingsForUpdate() { app.showingSettings = true }
}
