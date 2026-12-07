// OnboardingViewModel.swift
// Layer: Features (view model for the first-launch setup).
// What the screens show (what Keel found, the five goal rows with their ticks, the folders step's rows, the Default
// account's name, the backup step's lists and result, the plan's bullets and exact files, the result of each goal, the
// switches of the last screen) and
// the intents behind their buttons. The state
// itself (`onboardingFlow`) lives in AppModel, because the panel's views, and this view model with them, are thrown
// away whenever the panel closes. The words are KeelCore's (OnboardingModel, OnboardingGoals); views never see AppModel.
import Foundation
import AppKit
import Combine
import KeelCore

/// One goal row on screen 1.
struct OnboardingGoalRow: Identifiable, Equatable {
    let goal: OnboardingGoal
    let title: String
    let caption: String
    let isOn: Bool

    var id: String { goal.id }
    /// What VoiceOver reads: the title and the caption (the tick is its value).
    var accessibilityLabel: String { "\(title). \(caption)" }
}

/// One goal row on screen 3.
struct OnboardingDoneRow: Identifiable, Equatable {
    enum State: Equatable {
        /// Being set up (the macOS notification question can take a while).
        case working
        case done
        case failed
    }

    let goal: OnboardingGoal
    let title: String
    let state: State
    /// The result's words (or "Setting up..."): what is on, or the cause.
    let text: String
    let canRetry: Bool

    var id: String { goal.id }
    var accessibilityLabel: String {
        switch state {
        case .working: return "\(title). \(text)"
        case .done: return "\(title). Done. \(text)"
        case .failed: return "\(title). Problem. \(text)"
        }
    }
}

/// The Default account's name block: on the folders step's first row, or on screen 1 when ~/.claude is the only
/// Claude folder. "Keel found your Claude Code folder: ~/.claude", name chips, the name field and why it stays.
struct OnboardingDefaultNameModel: Equatable {
    let foundLine: String
    let name: String
    let chips: [String]
    let staysLine: String
}

/// One row of the folders step.
struct OnboardingFolderRowModel: Identifiable {
    let id: String
    let title: String
    /// "~/.claude-personal".
    let path: String
    /// "Signed in as me@work.com \u{00B7} 1 session running".
    let detail: String
    /// The Default row: its name block instead of choices.
    let defaultName: OnboardingDefaultNameModel?
    /// Separate account, Part of <account>, Ignore; empty for the Default row.
    let choices: [ChoiceModel]
    /// What the chosen one means.
    let caption: String?
    /// "Your terminals use this folder today (CLAUDE_CONFIG_DIR in ~/.zshrc).", that it looks like a copy, or (an
    /// account) "Signed in as the same login as Work".
    var note: String? = nil
}

final class OnboardingViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Where the person is

    var screen: OnboardingModel.Screen { app.onboardingFlow.screen }
    /// "2 of 4" ("3 of 5" on the backup step after the folders step), or "New in Keel · 1 of 2" in a run after an update.
    var eyebrow: String { app.onboardingEyebrow(screen) }

    /// The steps that are new after an update ("New in Keel"): the header's way out is Later instead of Skip for now.
    var isNewSteps: Bool { app.onboardingFlow.isNewSteps }

    /// The header's text button is on every screen but the last one (there, Open Keel is the way out): "Skip for now",
    /// or "Later" in a run after an update.
    var showsLeave: Bool { screen != .done }
    var leaveTitle: String { isNewSteps ? SetupSteps.laterWord : OnboardingModel.skipWord }
    var leaveHint: String {
        isNewSteps ? "Shows these steps again the next time Keel starts" : "Closes the setup without changing anything"
    }

    /// Read when a screen appears: Reduce motion shows the boat as a still picture.
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Has VoiceOver say the title of the screen that just appeared (nothing while VoiceOver is off).
    func announce(_ text: String) { app.platform.announce(text) }

    // MARK: - Screen 1: goals

    private var found: OnboardingFound { app.onboardingFound() }

    /// "Found Claude Code (Work, Personal) and Codex, 2 agents running", or the not-found sentence.
    var foundLine: String { OnboardingGoals.foundLine(found) }

    /// The goals offered (only memory, disk and awake while no agent was found), each with its tick.
    var goalRows: [OnboardingGoalRow] {
        let picked = app.onboardingSelection()
        let floor = app.config.awakeBatteryFloor
        return OnboardingGoals.offered(found: found).map { goal in
            OnboardingGoalRow(goal: goal, title: goal.title, caption: goal.caption(batteryFloor: floor),
                              isOn: picked.contains(goal))
        }
    }

    /// "Set up 3 things", or "Continue" with nothing ticked: a step always comes next now (the backup step, or the
    /// folders step before it), so the button never says "Skip setup" (the header's "Skip for now" does that).
    var primaryTitle: String {
        OnboardingGoals.primaryTitle(count: app.onboardingPlan().goals.count, foldersNext: true)
    }

    /// The Default account's name on screen 1, when ~/.claude exists and is the only Claude folder (with more, the
    /// folders step names it). nil otherwise.
    var goalsDefaultName: OnboardingDefaultNameModel? {
        let dir = app.paths.defaultClaudeDir
        guard !app.showsOnboardingFolderStep,
              app.profiles.contains(where: { ProfileDiscovery.matchKey($0.dir) == ProfileDiscovery.matchKey(dir) })
        else { return nil }
        return defaultNameModel(exists: true)
    }

    func toggle(_ goal: OnboardingGoal) { app.toggleOnboardingGoal(goal) }
    func continueFromGoals() { app.continueOnboardingFromGoals() }

    // MARK: - The Default account's name (screen 1 or the folders step)

    private func defaultNameModel(exists: Bool) -> OnboardingDefaultNameModel {
        let path = app.accountDisplayPath(app.paths.defaultClaudeDir)
        return OnboardingDefaultNameModel(
            foundLine: exists ? OnboardingFolders.defaultFoundLine(path: path) : OnboardingFolders.defaultNotYetLine(path: path),
            name: app.onboardingDefaultName,
            chips: app.onboardingDefaultNameChips(),
            staysLine: OnboardingFolders.defaultStaysLine)
    }

    /// The name field and the chips write here; the name is applied when the setup moves on to the last screen.
    func setDefaultName(_ name: String) { app.onboardingFlow.defaultName = name }

    // MARK: - The folders step

    var foldersTitle: String { OnboardingFolders.stepTitle(for: app.onboardingFolders()) }
    var foldersSubtitle: String { OnboardingFolders.subtitle }

    /// Back on the folders step and the consent screen: only when the run has a step before it (in a run after an
    /// update the folders step can be the first; Esc is Later there).
    var canGoBack: Bool { app.onboardingCanGoBack }

    /// One row per Claude folder: ~/.claude first (its name), then the other accounts and the folders Keel found, each
    /// with its three choices.
    var folderRows: [OnboardingFolderRowModel] {
        let folders = app.onboardingFolders()
        let accountRows = app.onboardingAccountRows()
        let existing = Set(app.profiles.map { ProfileDiscovery.matchKey($0.dir) })
        return folders.map { folder -> OnboardingFolderRowModel in
            let login = app.onboardingFlow.login(for: folder.dir)
            let detail = OnboardingFolders.loginLine(login) + " \u{00B7} " + OnboardingFolders.sessionsLine(folder.sessions)
            let path = app.accountDisplayPath(folder.dir)
            if folder.isDefault {
                let exists = existing.contains(ProfileDiscovery.matchKey(folder.dir))
                return OnboardingFolderRowModel(id: folder.dir, title: app.onboardingDefaultName, path: path,
                                                detail: detail, defaultName: defaultNameModel(exists: exists),
                                                choices: [], caption: nil)
            }
            if folder.isAccount {
                let key = ProfileDiscovery.matchKey(folder.dir)
                let row = accountRows.first { ProfileDiscovery.matchKey($0.account.claudeDir) == key }
                let chosen = row?.choice ?? .separate
                let into = row?.into.map { AccountText.displayName($0) } ?? app.onboardingDefaultName
                return OnboardingFolderRowModel(
                    id: folder.dir, title: folder.label, path: path, detail: detail, defaultName: nil,
                    choices: choiceModels(chosen: chosen, partOfLabel: into),
                    caption: OnboardingFolders.accountCaption(chosen, label: folder.label, into: into),
                    note: row?.reason)
            }
            let chosen = app.onboardingFolderChoice(folder)
            // "Part of Work" as soon as the person names ~/.claude's row Work (the name is saved on the way to the end).
            let into = app.onboardingPartOfName(folder)
            return OnboardingFolderRowModel(
                id: folder.dir, title: folder.label, path: path, detail: detail, defaultName: nil,
                choices: choiceModels(chosen: chosen, partOfLabel: into),
                caption: OnboardingFolders.choiceCaption(chosen, label: folder.label, defaultLabel: into),
                note: OnboardingFolders.rowNote(dir: folder.dir, shell: app.onboardingFlow.shellFolder))
        }
    }

    private func choiceModels(chosen: ClaudeFolderChoice, partOfLabel: String) -> [ChoiceModel] {
        ClaudeFolderChoice.allCases.map { choice in
            ChoiceModel(id: choice.rawValue,
                        title: OnboardingFolders.choiceTitle(choice, defaultLabel: partOfLabel),
                        isSelected: choice == chosen)
        }
    }

    func chooseFolder(_ dir: String, choiceId: String) {
        guard let choice = ClaudeFolderChoice(rawValue: choiceId) else { return }
        app.setOnboardingFolderChoice(dir: dir, choice: choice)
    }

    /// Starts the login check for folders not checked yet (it never blocks the step).
    func checkFolders() { app.checkOnboardingFolders() }
    func continueFromFolders() { app.continueOnboardingFromFolders() }

    // MARK: - The backup step

    var backupState: OnboardingBackupState { app.onboardingFlow.backup }

    /// "What's in the backup": one line per Claude folder, ~/.claude.json, one line per Codex folder.
    var backupInItLines: [String] { app.onboardingBackupLines() }
    var backupNeverLines: [String] { OnboardingBackup.neverLines }

    /// "Saved in ~/Library/Application Support/Keel/Backups. It stays on this Mac: ..."
    var backupWhereLine: String {
        OnboardingBackup.whereLine(backupsPath: BackupRules.displayPath(app.paths.backupsDir, home: app.paths.home))
    }

    /// "Back up now", "Backing up..." (disabled) or "Continue". A backup started a moment earlier from Settings (before
    /// "Run setup again") counts as running: the step's own waits for it to finish.
    var backupPrimaryTitle: String { OnboardingBackup.primaryTitle(shownBackupState) }
    var backupPrimaryEnabled: Bool { OnboardingBackup.primaryEnabled(shownBackupState) }

    private var shownBackupState: OnboardingBackupState {
        if app.backupBusy && !backupIsDone { return .running }
        return backupState
    }

    /// True once the backup is done: the picture's box closes.
    var backupIsDone: Bool {
        if case .done = backupState { return true }
        return false
    }

    /// "Backed up: 12 files · 3:40 pm" once it is done.
    var backupDoneLine: String? {
        guard case .done(_, let when, let count) = backupState else { return nil }
        return OnboardingBackup.backedUpLine(fileCount: count, when: when, now: Date())
    }

    /// "Couldn't back up: <reason>." after a failure (the primary button tries again).
    var backupFailedLine: String? {
        guard case .failed(let reason) = backupState else { return nil }
        return OnboardingBackup.failedLine(reason)
    }

    /// The primary button: the backup, or on once it is done.
    func backupPrimary() {
        if backupIsDone {
            app.continueOnboardingFromBackup()
        } else {
            app.startOnboardingBackup()
        }
    }

    /// "Skip" (and Esc): on without a backup. The step counts as seen.
    func skipBackup() { app.skipOnboardingStep() }
    func showBackupInFinder() { app.showOnboardingBackupInFinder() }

    // MARK: - Screen 2: what changes

    /// One plain line per change.
    var changeBullets: [String] { app.onboardingPlan().changes.map { $0.text } }

    /// The exact files, behind "Details".
    var detailGroups: [OnboardingDetailGroup] { app.onboardingConsentDetails(for: app.onboardingPlan()) }

    /// Back on the consent screen (to the folders step when it was shown) and on the folders step (to screen 1).
    func back() { app.backOnboarding() }
    func turnOn() { app.turnOnOnboardingChanges() }

    // MARK: - Screen 3: you're set

    /// One row per goal that was set up, with its real result (or "Setting up...").
    var doneRows: [OnboardingDoneRow] {
        let flow = app.onboardingFlow
        return flow.shownGoals.map { goal -> OnboardingDoneRow in
            if flow.applying.contains(goal) {
                return OnboardingDoneRow(goal: goal, title: goal.title, state: .working,
                                         text: OnboardingModel.workingWord, canRetry: false)
            }
            let result = flow.result(for: goal)
            return OnboardingDoneRow(goal: goal, title: goal.title, state: result?.ok == true ? .done : .failed,
                                     text: result?.text ?? "", canRetry: result?.canRetry ?? false)
        }
    }

    var doneSubtitle: String {
        OnboardingModel.doneSubtitle(goalsShown: !doneRows.isEmpty, accountsChanged: app.onboardingFlow.accountsChanged)
    }

    /// "One more step for Codex ..." once a pause goal that worked is on screen and Codex was found.
    var codexNote: String? {
        let flow = app.onboardingFlow
        guard flow.applying.isEmpty else { return nil }
        let worked = Set(flow.results.filter { $0.ok }.map { $0.goal })
        return OnboardingGoals.codexTrustNote(codexFound: found.codex, goals: worked)
    }

    func tryAgain(_ goal: OnboardingGoal) { app.retryOnboardingGoal(goal) }

    // Open at login: on at first (a replay shows what it is now), applied when Open Keel is pressed. Where it cannot
    // work (a disk image, a copy macOS moved, no Keel.app) the switch is off and disabled, and the place note under it
    // says what to do (ux-1 #2): an On switch there would promise something macOS will not do.

    /// False on a disk image, a translocated copy or without Keel.app (`LoginItemText.cannotTurnOn`).
    var openAtLoginCanApply: Bool { LoginItemText.cannotTurnOn(for: app.appLocation) == nil }
    var openAtLoginOn: Bool {
        openAtLoginCanApply && app.onboardingFlow.openAtLoginOn(current: app.config.openAtLogin)
    }
    func setOpenAtLogin(_ on: Bool) {
        guard openAtLoginCanApply else { return }
        app.onboardingFlow.openAtLogin = on
    }

    /// "Keel is not in your Applications folder ..." (or the temporary-location note), nil when the app is in place.
    var openAtLoginNote: String? { LoginItemText.placeNote(for: app.appLocation) }

    // Usage stats (opt-in): the switch, only in a build with a PostHog key.

    var showsStatsSwitch: Bool { OnboardingModel.showsStatsSwitch(screen: screen, hasAnalytics: app.hasAnalytics) }
    var statsSwitchTitle: String { AnalyticsText.switchTitle }
    var statsSwitchCaption: String { AnalyticsText.onboardingCaption }
    var statsSwitchOn: Bool { app.onboardingStatsOptIn }
    func setStatsSwitch(_ on: Bool) { app.onboardingStatsOptIn = on }

    // Star on GitHub: a quiet ask at the end of the last screen. It opens the browser and leaves the setup open.

    var supportLine: String { SupportText.starLine }
    var starTitle: String { SupportText.starTitle }
    var showsStar: Bool { app.buildConfig.repoURL != nil }
    func openStar() { app.openSupportPage(app.buildConfig.repoURL, link: .star, closesPanel: false) }

    // MARK: - Leaving

    /// "Open Keel": Open at login and the stats switch are applied as shown, and the normal panel shows. The stats switch
    /// (when this build has one) decides the consent: on = opted in, off = declined.
    func openKeel() {
        app.finishOnboarding(statsOn: app.hasAnalytics ? app.onboardingStatsOptIn : nil)
    }

    /// "Skip for now": writes nothing but the steps seen, marks the setup done, leaves the stats consent undecided.
    /// "Later" in a run after an update: nothing is marked, the steps come back on the next launch.
    func leave() { app.leaveOnboarding() }

    // MARK: - Usage stats

    /// The setup appeared, and a screen is on screen. Each is sent once per showing.
    /// The login check of the folders starts here too, so the answers are usually in before the folders step.
    /// A run after an update sends only the screens it shows (`onboarding_step_viewed`), not the setup's start.
    func appeared() {
        if !isNewSteps { app.analyticsOnboardingAppeared() }
        app.checkOnboardingFolders()
    }
    func screenShown(_ screen: OnboardingModel.Screen) {
        app.analyticsOnboardingStep(index: screen.rawValue)
    }
}
