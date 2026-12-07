// AppModel+Migration.swift
// Layer: Store (extension of AppModel).
// Keel was called Tend before v0.9.0. The first half of the migration (the Application Support folder,
// the saved values) runs at the top of `AppModel.init`, before any store reads them. This file is the
// rest, in three parts:
//   1. on the work queue, every Claude Code settings.json and Codex hooks.json that still runs the old
//      tend-*.sh scripts is rewritten to run keel-*.sh, and the old scripts are dealt with (it waits
//      while the folder migration is unsettled, and while the old Tend app is running);
//   2. on the tick, a Claude folder seen for the first time is looked at too (a new terminal that uses a
//      config folder Keel did not know at launch);
//   3. the old Tend app itself: Tend 0.8 and Keel share one folder and undo each other's settings, so
//      Keel offers to quit it and move it to the Trash.
// The rules are KeelCore's MigrationRules; the file work is LegacyMigration (see
// Sources/KeelCore/Migration/README.md).
import Foundation
import KeelCore

extension AppModel {

    // MARK: - 1. Settings files and old scripts

    /// Called once from `start()` (and again when the old Tend app quits or is moved to the Trash): the old
    /// entries move to the new scripts first, then Keel's scripts are brought up to date. Safe to run on
    /// every launch: with nothing old left it looks at a few file names and does nothing.
    func migrateIntegrationsThenRefreshScripts() {
        let migration = LegacyMigration(paths: paths)
        let integration = claude
        let codex = codexHooks
        let profileFinder = profileDiscovery
        let folderFinder = accountDiscovery
        let guardStore = sessionLimitStore
        let snapshot = config
        let home = paths
        // While the old Tend app runs, its own commands in the settings files must stay as they are: it
        // would show every profile as "Not connected" and Connect again otherwise. Keel's scripts are
        // still brought up to date (that only touches Keel's bin folder).
        let deferred = legacyAppRunning
        workQueue.async {
            if deferred {
                if let kept = integration.refreshScriptsIfInstalled() { self.tellEditedStatusLineKept(kept) }
                return
            }
            // Every Claude Code profile Keel knows of: the default, ~/.claude-* folders, the accounts', the
            // folders its status files came from, the named ones and the ones Session limits guarded.
            var extra = snapshot.accounts.map { $0.claudeDir }
            extra.append(contentsOf: integration.readState().statuses.map { $0.configDir }.filter { !$0.isEmpty })
            extra.append(contentsOf: snapshot.profileLabels.keys)
            let guarded = guardStore.loadGuarded()
            for id in guarded where id.hasPrefix("claude:") { extra.append(String(id.dropFirst("claude:".count))) }
            let claudeDirs = profileFinder.discover(extraDirs: extra, config: snapshot, isConnected: { _ in false })
                .map { $0.dir }

            // Every Codex home: ~/.codex, ~/.codex-* folders, the accounts', the one the environment names,
            // and the ones Session limits guarded.
            var codexHomes = folderFinder.codexFolders()
            codexHomes.append(home.defaultCodexDir)
            codexHomes.append(home.codexHome)
            codexHomes.append(contentsOf: snapshot.accounts.compactMap { $0.codexHome })
            for id in guarded where id.hasPrefix("codex:") { codexHomes.append(String(id.dropFirst("codex:".count))) }
            let homes = codexHomes.map { ProfileDiscovery.normalize($0) }.filter { !$0.isEmpty }

            let report = migration.migrateIntegrations(claudeDirs: claudeDirs, codexHomes: homes,
                                                       claude: integration, codexHooks: codex)
            if !report.skipped {
                self.legacyCheckedDirs = Set(claudeDirs)
                self.legacyWatchOpen = migration.oldScriptsRemain()
            }
            if !report.rewrittenFiles.isEmpty {
                NSLog("Keel: moved \(report.rewrittenFiles.count) settings file(s) from the Tend scripts to Keel's")
                // A rewrite counts as a migration even when the folder had moved on an earlier launch. The
                // notice itself is shown when the panel next opens (UserDefaults is safe to write here).
                LegacyMigration.markNoticePending()
                // Codex only runs hooks the person trusted, and the guard command changed name.
                if report.rewrittenFiles.contains(where: { $0.hasSuffix("/hooks.json") }) {
                    LegacyMigration.markCodexRetrustPending()
                }
            }
            // Bring Keel's Claude scripts up to date if they were installed by an older version. A status line
            // script the person had edited is kept as a copy first; they are told once where it is.
            if let kept = integration.refreshScriptsIfInstalled() { self.tellEditedStatusLineKept(kept) }
            // ... and the hook entries of the Connected profiles (the question entry, PreToolUse with the
            // matcher AskUserQuestion, came with a later version). Only Keel's own missing entries are added.
            // A file Keel cannot read stays as it is, and is never silent: without the question entry a question is
            // seen only ~6 s later, through Claude's own notification (AppModel.questionHookProblems; the Now tab says so).
            for dir in claudeDirs {
                do {
                    _ = try integration.refreshHooks(profileDir: dir)
                    self.noteQuestionHook(profileDir: dir, problem: nil)
                } catch {
                    self.noteQuestionHook(profileDir: dir, problem: error.localizedDescription)
                }
            }
            // Codex folders Keel already manages (guard or ask entry) get the two subagent entries too. A folder
            // or file that Keel does not manage is never created or changed.
            for home in homes { _ = try? codex.syncSubagent(codexHome: home) }
        }
    }

    /// Any queue. keel-statusline.sh had been edited, so Keel kept that version at `copyPath` before putting its own
    /// back. Said once: a toast now when the panel is open, else when it next opens (`configNotice`, which
    /// `panelDidOpen` shows once). At launch the panel is almost always closed, and a toast then would be missed.
    func tellEditedStatusLineKept(_ copyPath: String) {
        let text = ClaudeIntegration.editedStatusLineNotice(copyPath: copyPath)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.panelOpen {
                self.showToast(text)
            } else {
                self.configNotice = self.configNotice.map { $0 + " " + text } ?? text
            }
        }
    }

    // MARK: - 2. A profile first seen later

    /// Work queue (called from the tick). While an old script or forwarder is still in the bin folder, a
    /// Claude folder that was not in the launch list is looked at once, so its settings.json cannot keep
    /// running a script that Keel would otherwise clean up. Only the rewrite: the scripts are left to the
    /// full run, because a partial list cannot prove that nothing points at them.
    func migrateNewlySeenProfiles(_ dirs: [String]) {
        dispatchPrecondition(condition: .onQueue(workQueue))
        guard legacyWatchOpen else { return }
        let fresh = dirs.filter { legacyCheckedDirs.insert($0).inserted }
        guard !fresh.isEmpty else { return }
        let report = LegacyMigration(paths: paths).migrateIntegrations(claudeDirs: fresh, codexHomes: [],
                                                                       claude: claude, codexHooks: codexHooks,
                                                                       tidyScripts: false)
        if report.skipped {
            // Not settled: look again when the list is next built.
            for dir in fresh { legacyCheckedDirs.remove(dir) }
            return
        }
        if !report.rewrittenFiles.isEmpty { LegacyMigration.markNoticePending() }
    }

    // MARK: - 3. The old Tend app

    /// Called once from `start()`: notes whether the old app is running, watches it start and quit, then
    /// runs the migration (which waits while it runs).
    func startLegacyAppWatchAndMigrate() {
        legacyAppRunning = !platform.legacyAppInstances().running.isEmpty
        platform.startLegacyAppWatch { [weak self] running in
            self?.legacyAppChanged(running: running)
        }
        migrateIntegrationsThenRefreshScripts()
    }

    /// The old app started (true) or quit (false). Main thread.
    private func legacyAppChanged(running: Bool) {
        // The notification arrives a moment before the process is gone from the list: ask the system.
        let stillThere = !platform.legacyAppInstances().running.isEmpty
        if running {
            legacyAppRunning = true
            if panelOpen { offerToRemoveLegacyApp() }
        } else if legacyAppRunning && !stillThere {
            legacyAppRunning = false
            migrateIntegrationsThenRefreshScripts()
        }
    }

    /// Asks (with the usual confirm card) whether to quit the old Tend app and move it to the Trash.
    /// - Running: asked at most once per launch, whenever the panel is open and no other question is.
    /// - Only installed: asked once, ever (`legacyAppOffered.v1`).
    /// It runs at every panel open, on the main thread, so it returns before the LaunchServices query when nothing can
    /// be asked (fresh-7 B4): once it asked this launch, or once the installed-only offer was made and the old app is
    /// not running (the launch/quit watch keeps `legacyAppRunning` current).
    func offerToRemoveLegacyApp() {
        guard confirm == nil else { return }
        let defaults = UserDefaults.standard
        let offeredKey = "legacyAppOffered.v1"
        if legacyAppAskedThisLaunch || (!legacyAppRunning && defaults.bool(forKey: offeredKey)) { return }
        let found = platform.legacyAppInstances()
        guard let plan = MigrationRules.legacyAppPlan(running: found.running, installed: found.installed,
                                                      ownBundlePath: Bundle.main.bundlePath) else { return }
        if plan.quit.isEmpty {
            guard !defaults.bool(forKey: offeredKey) else { return }
        } else {
            guard !legacyAppAskedThisLaunch else { return }
        }
        legacyAppAskedThisLaunch = true
        defaults.set(true, forKey: offeredKey)

        var details: [String] = []
        for instance in plan.quit { details.append("Quits Tend (PID \(instance.pid)) the normal way, like \u{2318}Q.") }
        for path in plan.trash { details.append("Moves \(path) to the Trash.") }
        // The status Keel last read off the main thread (`refreshSystemStatus`), not a ServiceManagement call here.
        if !loginItemStatus.isOn {
            details.append("Open at login belongs to Tend's app id. Turn it on for Keel in Settings if you want it.")
        }
        requestConfirm(ConfirmRequest(
            title: "Remove the old Tend app?",
            message: "Keel is the new name of Tend. While both are open they undo each other's settings. "
                + "Your settings are already in Keel; the app goes to the Trash, where you can get it back.",
            details: details,
            confirmLabel: plan.quit.isEmpty ? "Move to Trash" : "Quit and Move to Trash",
            onConfirm: { [weak self] in self?.removeLegacyApp(plan) }))
    }

    private func removeLegacyApp(_ plan: MigrationRules.LegacyAppPlan) {
        let targets = plan.quit.map { AppQuitTarget(bundlePath: $0.bundlePath, bundleId: MigrationRules.legacyBundleId,
                                                    mainPid: $0.pid) }
        for target in targets { _ = platform.askToQuit(target) }
        waitForLegacyApp(targets: targets, plan: plan, deadline: Date().addingTimeInterval(10))
    }

    /// Polls every half second (up to ten) until the copies Keel asked have quit, then moves the app to the Trash.
    private func waitForLegacyApp(targets: [AppQuitTarget], plan: MigrationRules.LegacyAppPlan, deadline: Date) {
        let stillRunning = targets.contains { platform.isRunning($0) }
        if !stillRunning {
            trashLegacyApp(plan)
            return
        }
        if Date() >= deadline {
            showToast("Tend did not quit. Quit it from its menu bar icon, then open Keel's panel again.", isError: true)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.waitForLegacyApp(targets: targets, plan: plan, deadline: deadline)
        }
    }

    private func trashLegacyApp(_ plan: MigrationRules.LegacyAppPlan) {
        var failed: [String] = []
        for path in plan.trash {
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            } catch {
                failed.append(path)
            }
        }
        legacyAppRunning = !platform.legacyAppInstances().running.isEmpty
        if !legacyAppRunning { migrateIntegrationsThenRefreshScripts() }
        if failed.isEmpty {
            var text = "Tend is in the Trash."
            if !loginItemStatus.isOn { text += " Turn on Open at login for Keel in Settings if you want it." }
            showToast(text)
        } else {
            showToast("Could not move \(failed.joined(separator: ", ")) to the Trash. Delete it by hand.", isError: true)
        }
    }
}
