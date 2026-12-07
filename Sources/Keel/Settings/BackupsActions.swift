// BackupsActions.swift
// Layer: Features. Snapshot backups (see Sources/KeelCore/Core/BackupRules.swift for what goes in and why):
//   - `prepareBackups`, once at launch before `start()`: reads when the last backup was made, gives ClaudeIntegration
//     (settings.json), CodexHooksFile (hooks.json) and the automatic skills sync the snapshot each takes before a
//     change, and, when no backup exists yet, starts the first-launch one on the backup queue (see the ordering
//     note at `firstLaunchBackup`);
//   - `backUpFirst`: the snapshot before Add account, Use everywhere, Keep every account up to date and the shell
//     hook. When it cannot be made, the card "Go on without a backup?" says "Couldn't back up first: <reason>" and
//     nothing runs until the person says Go on;
//   - Settings > Backups: "Back up now" and "Show in Finder". There is no Restore button on purpose: restoring is
//     copying a file back by hand, and the README.txt in each backup says which file goes where;
//   - the setup's backup step ("Back up your settings first"): the same `backUpNow`, with the folders its list names
//     and its result shown on the step (AppModel+Onboarding, `startOnboardingBackup`).
// The file work is BackupService (KeelCore) on a queue of its own; results come back on the main thread.
import Foundation
import KeelCore

extension AppModel {
    /// The app's backups run here, one at a time, never on the action queue (a big skills folder takes a moment).
    private static let backupQueue = DispatchQueue(label: "app.keel.backups", qos: .userInitiated)

    /// The first-launch backup is the only copy from before Keel changed anything, so it must finish before Keel's
    /// first write to a settings file. It runs off the main thread (a large ~/.claude.json must not freeze Keel at
    /// launch), and the order is kept like this:
    ///   - `prepareBackups` enters this group on the main thread, before `start()` queues any work, and the backup
    ///     leaves it when it is done (made or failed);
    ///   - every write to a user's settings file is preceded by a snapshot: ClaudeIntegration and CodexHooksFile
    ///     call their `backupBeforeChange` (set below) and the automatic skills sync calls
    ///     `GlobalSkillsService.backupBeforeAutomaticLinks`. Each of those waits on this group first. They run on
    ///     the action, work and library queues, never on main, and the backup never waits for those queues, so
    ///     the wait cannot deadlock;
    ///   - the other changes (Add account, Use everywhere, the shell hook, Back up now) go through `backUpFirst` /
    ///     `backUpNow`, which run on `backupQueue`, the serial queue the first-launch backup was queued on first.
    /// With no first-launch backup to make, the group is never entered and the wait returns at once.
    private static let firstLaunchBackup = DispatchGroup()

    /// Blocks the calling queue until the first-launch backup is done. Never call it on the main thread.
    private static func waitForFirstLaunchBackup() {
        firstLaunchBackup.wait()
    }

    // Main thread only. Static because an extension cannot add stored properties, and there is one AppModel.
    // Changing them sends `objectWillChange` first, so Settings redraws.
    private static var lastBackupStore: Date?
    private static var backupBusyStore = false
    private static var backupProblemStore: String?

    /// When the newest backup was made (nil: none yet).
    var lastBackupDate: Date? { AppModel.lastBackupStore }
    /// True while "Back up now" runs.
    var backupBusy: Bool { AppModel.backupBusyStore }
    /// Why the last automatic backup did not finish, until the next one does.
    var backupProblem: String? { AppModel.backupProblemStore }

    var backupService: BackupService { BackupService(paths: paths, keelVersion: AppModel.appVersion) }

    // MARK: - Launch

    /// Call once, before `start()`, on the main thread. Never blocks: the first-launch backup runs on the backup
    /// queue, and every change to a settings file waits for it (see `firstLaunchBackup`).
    func prepareBackups() {
        let service = backupService
        AppModel.lastBackupStore = service.newestBackup()?.when
        // Every change Keel makes to a settings.json is preceded by a snapshot (reused when the newest backup already
        // holds that folder as it is). Runs on the queue of the change; never touches the app's state there.
        claude.backupBeforeChange = { [weak self] dir, reason in
            AppModel.waitForFirstLaunchBackup()
            let result = try service.backUp(reason: reason, claudeFolder: dir, folders: service.knownFolders())
            DispatchQueue.main.async { self?.noteBackup(result) }
        }
        // The same before every change to a Codex hooks.json (the guard, the ask entry, the subagent entries, the
        // rename from Tend), with that folder added to the ones Keel knows.
        codexHooks.backupBeforeChange = { [weak self] home, reason in
            AppModel.waitForFirstLaunchBackup()
            let result = try service.backUp(reason: reason, codexFolder: home, folders: service.knownFolders())
            DispatchQueue.main.async { self?.noteBackup(result) }
        }
        // Before "Keep every account up to date" links skills into Claude folders on its own (after a scan). It
        // runs whenever a Library refresh may link something, so it reuses the newest backup when that one already
        // holds each of those folders as they are (BackupRules.holdsUnchanged): a refresh that links nothing new
        // costs a few small reads, not a new backup. When it throws, that refresh links nothing (AppModel+GlobalSkills).
        GlobalSkillsService.backupBeforeAutomaticLinks = { [weak self] claudeDirs in
            AppModel.waitForFirstLaunchBackup()
            let folders = service.knownFolders(extraClaudeDirs: claudeDirs)
            // Only folders that exist: a missing one has nothing to back up, and is not in the newest backup, so
            // it would cost a new backup for nothing.
            let fm = FileManager.default
            let existing = claudeDirs.filter { (dir: String) -> Bool in
                var isFolder: ObjCBool = false
                return fm.fileExists(atPath: dir, isDirectory: &isFolder) && isFolder.boolValue
            }
            var made: BackupResult? = nil
            do {
                for dir in existing {
                    let result = try service.backUp(reason: .beforeUseEverywhere, claudeFolder: dir, folders: folders)
                    if !result.reused { made = result }
                }
            } catch {
                let reason = AppModel.backupFailureReason(error)
                DispatchQueue.main.async { self?.noteAutomaticBackupProblem(reason) }
                throw error
            }
            if let made = made {
                DispatchQueue.main.async { self?.noteBackup(made) }
            }
        }
        guard !service.hasAnyBackup else { return }
        // The first launch with backups: one backup of everything, before Keel writes anything (see above).
        let claudeDirs = backupClaudeDirs()
        let codexDirs = backupCodexDirs()
        let group = AppModel.firstLaunchBackup
        group.enter()
        AppModel.backupQueue.async { [weak self] in
            let outcome: Result<BackupResult, Error>
            do {
                let folders = service.knownFolders(extraClaudeDirs: claudeDirs, extraCodexDirs: codexDirs)
                outcome = .success(try service.backUp(reason: .firstLaunch, folders: folders))
            } catch {
                outcome = .failure(error)
            }
            // Before anything goes back to main: the edits waiting for it go on at once.
            group.leave()
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch outcome {
                case .success(let result):
                    self.noteBackup(result)
                case .failure(let error):
                    // Never in the way: Keel starts as usual, Settings > Backups says what happened.
                    self.noteAutomaticBackupProblem(AppModel.backupFailureReason(error))
                }
            }
        }
    }

    // MARK: - Before a change

    /// Takes a backup, then runs `proceed` (main thread). When no backup could be made, `onFailure` runs and the card
    /// asks first; Go on runs `proceed`, Cancel leaves everything as it was.
    /// - doing: what Keel was about to do, for the card ("add the account Work").
    func backUpFirst(_ reason: BackupReason, doing: String, onFailure: (() -> Void)? = nil,
                     then proceed: @escaping () -> Void) {
        let service = backupService
        let claudeDirs = backupClaudeDirs()
        let codexDirs = backupCodexDirs()
        AppModel.backupQueue.async { [weak self] in
            let outcome: Result<BackupResult, Error>
            do {
                let folders = service.knownFolders(extraClaudeDirs: claudeDirs, extraCodexDirs: codexDirs)
                outcome = .success(try service.backUp(reason: reason, folders: folders))
            } catch {
                outcome = .failure(error)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch outcome {
                case .success(let result):
                    self.noteBackup(result)
                    proceed()
                case .failure(let error):
                    onFailure?()
                    self.askToGoOnWithoutBackup(reason: AppModel.backupFailureReason(error), doing: doing, goOn: proceed)
                }
            }
        }
    }

    /// The card "Go on without a backup?" with "Couldn't back up first: <reason>." When another card is open, the
    /// change does not run and a toast says why.
    func askToGoOnWithoutBackup(reason: String, doing: String, goOn: @escaping () -> Void) {
        let shown = requestConfirm(ConfirmRequest(
            title: BackupText.goOnTitle,
            message: BackupText.couldNotBackUpFirst(reason),
            details: [BackupText.goOnDetail(doing: doing)],
            confirmLabel: BackupText.goOnConfirm,
            onConfirm: goOn))
        if !shown { showToast(BackupText.couldNotBackUpFirst(reason), isError: true) }
    }

    /// The plain reason of a failed backup.
    static func backupFailureReason(_ error: Error) -> String {
        (error as? BackupError)?.reason ?? error.localizedDescription
    }

    // MARK: - Settings > Backups

    /// "Back up now": a backup that is kept until you delete it. Runs on `backupQueue`, the serial queue the
    /// first-launch backup was queued on first, so it never runs beside it.
    /// - folders: nil from Settings > Backups (every folder Keel knows, a new backup each time). The setup's backup
    ///   step passes the folders its list names: exactly those are saved, and the newest backup is used again when it
    ///   already holds them unchanged (`BackupService.backUpUnlessHeld`; usually the first-launch one).
    /// - done: nil from Settings, which says how it went in a toast. The setup's step shows the result on its own
    ///   screen instead (main thread). Not called when a backup is already running (`backupBusy`).
    func backUpNow(folders listed: BackupFolders? = nil, done: ((Result<BackupResult, Error>) -> Void)? = nil) {
        guard !AppModel.backupBusyStore else { return }
        setBackupBusy(true)
        let service = backupService
        let claudeDirs = backupClaudeDirs()
        let codexDirs = backupCodexDirs()
        AppModel.backupQueue.async { [weak self] in
            let outcome: Result<BackupResult, Error>
            do {
                if let listed = listed {
                    outcome = .success(try service.backUpUnlessHeld(reason: .manual, folders: listed))
                } else {
                    let folders = service.knownFolders(extraClaudeDirs: claudeDirs, extraCodexDirs: codexDirs)
                    outcome = .success(try service.backUp(reason: .manual, folders: folders))
                }
            } catch {
                outcome = .failure(error)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.setBackupBusy(false)
                if case .success(let result) = outcome { self.noteBackup(result) }
                if let done = done {
                    done(outcome)
                    return
                }
                switch outcome {
                case .success(let result):
                    self.showToast(BackupText.done(result))
                case .failure(let error):
                    self.showToast(BackupText.manualFailed(AppModel.backupFailureReason(error)), isError: true)
                }
            }
        }
    }

    /// "Show in Finder": the newest backup, selected in the Backups folder (Keel's folder when there is none yet).
    func showBackupsInFinder() {
        if let newest = backupService.newestBackup() {
            revealInFinder(newest.path)
        } else {
            revealInFinder(paths.supportDir)
        }
    }

    // MARK: - Helpers (main thread)

    private func noteBackup(_ result: BackupResult) {
        objectWillChange.send()
        if let last = AppModel.lastBackupStore, last > result.when { return }
        AppModel.lastBackupStore = result.when
        AppModel.backupProblemStore = nil
    }

    /// Settings > Backups says "The last automatic backup did not finish: <reason>." until the next one does.
    private func noteAutomaticBackupProblem(_ reason: String) {
        objectWillChange.send()
        AppModel.backupProblemStore = BackupText.automaticFailed(reason)
    }

    private func setBackupBusy(_ busy: Bool) {
        objectWillChange.send()
        AppModel.backupBusyStore = busy
    }

    /// The Claude folders the app knows on top of what BackupService finds on disk: the accounts and the folders
    /// seen in running sessions.
    private func backupClaudeDirs() -> [String] {
        config.accounts.map { $0.claudeDir } + profiles.map { $0.dir }
    }

    private func backupCodexDirs() -> [String] {
        config.accounts.compactMap { $0.codexHome } + discoveredCodexHomes
    }
}
