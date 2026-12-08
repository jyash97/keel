// AppModel+Settings.swift
// Layer: Features. Intent methods used by the Settings screen: appearance, scan folders, thresholds,
// "Show limits and status" (the Connect / Disconnect of the Claude hooks), Star on GitHub (Support Keel). (Open at login is in AppModel+LoginItem.swift; accounts,
// terminals and profile names live in Accounts/AppModel+Accounts.swift.)
import Foundation
import Combine
import KeelCore

extension AppModel {

    // MARK: - Scan folders

    func addScanFolder() {
        platform.chooseFolder { [weak self] path in
            guard let self = self, let path = path else { return }
            self.updateConfig { config in
                var roots = config.scanRoots ?? Config.defaultScanRoots(home: self.paths.home)
                if !roots.contains(path) { roots.append(path) }
                config.scanRoots = roots
            }
            // Look in the new folder at once, like "Check again" (a scan that is running is followed by one more).
            self.scanWorkspace(remeasure: false, trigger: .manual)
        }
    }

    func removeScanFolder(_ path: String) {
        updateConfig { config in
            var roots = config.scanRoots ?? Config.defaultScanRoots(home: self.paths.home)
            roots.removeAll { $0 == path }
            config.scanRoots = roots
        }
        // The folder's worktrees leave the Cleanup list at once, not only after "Check again" (unless another scan
        // folder still holds them). A scan that is running read the old folders, so it is followed by one more.
        let remaining = scanRoots
        func isInside(_ repo: String, _ root: String) -> Bool {
            repo == root || WorktreeNesting.containsOther(root, known: [repo])
        }
        func isDropped(_ repo: String) -> Bool {
            isInside(repo, path) && !remaining.contains { isInside(repo, $0) }
        }
        if isScanningWorktrees { scanWorkspace() }
        var report = worktrees
        report.worktrees.removeAll { isDropped($0.repoPath) }
        report.repoPaths.removeAll { isDropped($0) }
        guard report != worktrees else { return }
        worktrees = report
        panelUI.prune(toWorktreeIds: Set(report.worktrees.map { $0.id }))
        saveWorkspaceCache()
    }

    // MARK: - Thresholds

    func setStaleDays(_ days: Int) {
        updateConfig { $0.staleDays = min(max(days, 1), 60) }
    }

    /// The Cleanup tab's "Move to Trash | Delete for good". Picking either one marks it as chosen, so it is kept
    /// from then on (a mode nobody chose decodes as the Trash, see `Config.worktreeRemovalChosen`).
    func setWorktreeRemoval(_ mode: WorktreeRemovalMode) {
        updateConfig {
            $0.worktreeRemoval = mode
            $0.worktreeRemovalChosen = true
        }
    }

    /// The Cleanup tab's "Delete merged PR branches (git branch -d)" tick box (off by default).
    func setDeleteMergedBranches(_ on: Bool) {
        updateConfig { $0.deleteMergedBranches = on }
    }

    /// "Something grows fast": the notification only. The Memory tab's card and the menu bar mark stay.
    func setNotifyLeak(_ on: Bool) {
        updateConfig { $0.notifyLeak = on }
    }

    func setLeakThresholdGB(_ gigabytes: Int) {
        updateConfig { $0.leakThresholdGB = min(max(gigabytes, 1), 8) }
    }

    func setAwakeBatteryFloor(_ percent: Int) {
        updateConfig { $0.awakeBatteryFloor = min(max(percent, 10), 80) }
    }

    /// Idle threshold for leftovers: 30, 60 or 120 minutes.
    func setIdleMinutes(_ minutes: Int) {
        updateConfig { $0.idleMinutes = Config.nearestIdleChoice(minutes) }
    }

    /// "Processes sit idle": the batched idle notification.
    func setNotifyIdle(_ on: Bool) {
        updateConfig { $0.notifyIdle = on }
    }

    /// "An agent finishes": a notification when a Claude Code or Codex turn ends.
    func setNotifyFinished(_ on: Bool) {
        let changed = config.notifyFinished != on
        updateConfig { $0.notifyFinished = on }
        if changed { trackFeature(.notifyFinished, on: on, source: .settings) }
    }

    /// "Tell me when a subagent may be stuck": the notification only. The Now-tab line and the menu bar stay.
    func setNotifyStuck(_ on: Bool) {
        let changed = config.notifyStuck != on
        updateConfig { $0.notifyStuck = on }
        if changed { trackFeature(.notifyStuck, on: on, source: .settings) }
    }

    /// "after N min of no progress": 5, 10, 20 or 30 (anything else snaps to the nearest).
    func setStuckAfterMinutes(_ minutes: Int) {
        updateConfig { $0.stuckAfterMinutes = SubagentRules.nearestThreshold(minutes) }
    }

    func setMenuBarMode(_ mode: MenuBarMode) {
        updateConfig { $0.menuBarMode = mode }
        updateMenuBar(now: Date())
    }

    func setWarnAt(_ level: WarnLevel) {
        updateConfig { $0.warnAt = level }
    }

    /// Dark, Light or Match system. The App layer (StatusItemController) watches `config` and
    /// applies it to the popover straight away; nothing else has to happen here.
    func setAppearance(_ mode: AppearanceMode) {
        updateConfig { $0.appearance = mode }
    }

    // MARK: - Claude hooks per profile ("Show limits and status")
    // Names, colours and the terminal for a profile now belong to its account (Accounts/AppModel+Accounts.swift).

    /// Edits the profile's settings.json (after the confirm card). Errors are shown in Settings.
    /// With Session limits on, the guard hooks go in as well (Connect is what makes a profile watchable).
    /// - toast: false when a caller says the result itself (the first-launch setup lists it on its last screen).
    /// - completion: called on the main thread when the edit is done: nil on success, else the error's words.
    /// - skipBackup: the person saw "Couldn't back up first" and chose Go on (the snapshot of Connect is skipped).
    func connectProfile(_ profile: ClaudeProfile, toast: Bool = true, skipBackup: Bool = false,
                        completion: ((String?) -> Void)? = nil) {
        settingsError = nil
        let withGuard = guardWanted
        let allowWait = config.pauseOnMemory != .off
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            do {
                try self.claude.connect(profileDir: profile.dir, skipBackup: skipBackup)
                if withGuard { try self.claude.addGuard(profileDir: profile.dir, allowWait: allowWait) }
                DispatchQueue.main.async {
                    if withGuard {
                        // Remembered, so turning Session limits off (or removing the account) can clean it.
                        self.guardInstalled.insert(PauseTarget.claudeProfile(GuardFileRules.withoutTrailingSlashes(profile.dir)).id)
                        self.sessionLimitStore.saveGuarded(self.guardInstalled)
                    }
                    if toast {
                        self.showToast("Showing limits and status for \(profile.label). Limits appear after Claude's next reply in a terminal, or when you open Account & usage in the Claude Code extension.")
                    }
                    self.track(.accountConnected(.claude))
                    self.markProfilesDirty()
                    completion?(nil)
                }
            } catch let error as BackupError where completion == nil && !skipBackup {
                // The snapshot before the change could not be made, so nothing was written. The card asks; Go on
                // connects without it, Cancel leaves the file as it is. Asked once: a second failure (the guard's own
                // snapshot on the retry) is shown as an error below, so the card never comes back in a loop. The
                // first-launch setup passes a completion and gets the words, as for any other error.
                DispatchQueue.main.async {
                    self.askToGoOnWithoutBackup(reason: error.reason,
                                                doing: "show limits and status for \(profile.label)") { [weak self] in
                        self?.connectProfile(profile, toast: toast, skipBackup: true)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.settingsError = error.localizedDescription
                    self.track(.accountConnectFailed(.claude, code: .writeFailed))
                    self.trackError(.connect, .writeFailed)
                    completion?(error.localizedDescription)
                }
            }
        }
    }

    /// - skipBackup: the person saw "Couldn't back up first" and chose Go on.
    func disconnectProfile(_ profile: ClaudeProfile, skipBackup: Bool = false) {
        settingsError = nil
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            do {
                try self.claude.disconnect(profileDir: profile.dir, skipBackup: skipBackup)
                DispatchQueue.main.async {
                    self.showToast("Stopped showing limits for \(profile.label). Your settings were restored.")
                    self.track(.accountDisconnected(.claude))
                    self.markProfilesDirty()
                }
            } catch let error as BackupError where !skipBackup {
                // Nothing was written. Go on disconnects without the snapshot; Cancel changes nothing.
                DispatchQueue.main.async {
                    self.askToGoOnWithoutBackup(reason: error.reason,
                                                doing: "stop showing limits for \(profile.label)") { [weak self] in
                        self?.disconnectProfile(profile, skipBackup: true)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.settingsError = error.localizedDescription
                    self.trackError(.connect, .writeFailed)
                }
            }
        }
    }

    // MARK: - Notification permission and the system status

    /// Asks the system once and stores the answer. Called at launch and when the panel opens, so Settings only reads
    /// the stored value. The login item read is a call into ServiceManagement (a round trip to a system service that
    /// can be slow), so it runs on the action queue like every other login item call, never on the main thread; the
    /// queue is serial, so it never overtakes a switch change queued before it.
    func refreshSystemStatus() {
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            let status = self.platform.loginItemStatus
            DispatchQueue.main.async {
                if self.loginItemStatus != status { self.loginItemStatus = status }
            }
        }
        refreshNotificationStatus()
    }

    /// What macOS said about Keel's notifications the last time it was asked (nil before the first answer). The
    /// first row of Settings > Alerts and prompts. The platform layer keeps it; `refreshNotificationStatus` reads it
    /// again and redraws when it changed.
    var notificationStatus: NotificationStatus? { platform.lastNotificationStatus }

    /// Reads the notification status again (main thread): at launch, when the panel or Settings opens, when Keel
    /// becomes the active app (back from System Settings) and after a permission answer.
    func refreshNotificationStatus() {
        let before = platform.lastNotificationStatus
        platform.notificationStatus { [weak self] now in
            guard let self = self else { return }
            let denied = now == .off
            if self.notificationsDenied != denied {
                self.notificationsDenied = denied           // a published change: the screens redraw
            } else if before != now {
                self.objectWillChange.send()                // not asked -> on, banners off -> on, ...
            }
        }
    }

    /// The status row's button (Settings > Alerts and prompts).
    func performNotificationStatusAction(_ action: NotificationStatusAction) {
        switch action {
        case .openSystemSettings:
            platform.openNotificationSettings()
            platform.closePanel()
        case .allow:
            // The same question as the setup's goal; the answer is counted by the platform layer's callback.
            platform.requestNotificationPermission { [weak self] answer in
                guard let self = self else { return }
                let denied = answer == .denied
                if self.notificationsDenied != denied { self.notificationsDenied = denied }
                self.refreshNotificationStatus()
            }
        }
    }

    /// "Send a test notification": one real banner through the normal path. `completion` (main thread) gets the
    /// result; the status row is read again afterwards (the test may have asked macOS for the first time).
    func sendTestNotification(completion: @escaping (NotificationTestResult) -> Void) {
        platform.sendTestNotification { [weak self] result in
            completion(result)
            self?.refreshNotificationStatus()
        }
    }

    // MARK: - Support Keel

    /// "Star on GitHub": opens the repository in the browser and closes the panel (the address came from
    /// Info.plist and is https only; the button is hidden without one).
    /// - closesPanel: false on the last setup screen, so the person comes back to "Open Keel".
    func openSupportPage(_ url: URL?, link: AnalyticsSupportLink, closesPanel: Bool = true) {
        guard let url = url else { return }
        track(.supportClicked(link: link))
        platform.openURL(url)
        if closesPanel { platform.closePanel() }
    }
}
