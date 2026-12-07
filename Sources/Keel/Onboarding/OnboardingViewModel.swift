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

/// A button on a row of the folders review: "Count Personal as part of Default" (`id` is the account's).
struct OnboardingRowAction: Equatable {
    let id: String
    let title: String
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
    /// Already an account (a replay): one quiet line instead of choices.
    let fixedNote: String?
    /// Separate account, Same as <Default>, Ignore; empty for the Default row and accounts.
    let choices: [ChoiceModel]
    /// What the chosen one means.
    let caption: String?
    /// "Your terminals use this folder today (CLAUDE_CONFIG_DIR in ~/.zshrc).", or that it looks like a copy.
    var note: String? = nil
    /// The folders review: "Count <account> as part of <account>" (a confirm card first).
    var action: OnboardingRowAction? = nil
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
    /// "2 of 4" ("3 of 5" on the backup step after the folders step); none on the folders review (it is one screen).
    var eyebrow: String { isReview ? "" : OnboardingModel.eyebrow(screen, showsFolders: app.onboardingCountsFolders) }

    /// The one-time folders review for people upgrading from Keel 1.0.0: the folders step alone, with Done.
    var isReview: Bool { app.onboardingFlow.isReview }

    /// Skip is in the header of the first two screens; on the last one the setup is done, so Open Keel is the way out.
    /// The review has no Skip: Done leaves everything not counted as one as it is.
    var showsSkip: Bool { screen != .done && !isReview }

    /// Read when a screen appears: Reduce motion shows the boat as a still picture.
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Has VoiceOver say the title of the screen that just appeared (nothing while VoiceOver is off).
    func announce(_ text: String) { app.platform.announce(text) }

    /// The title of a screen, for VoiceOver.
    func title(of screen: OnboardingModel.Screen) -> String {
        switch screen {
        case .goals: return OnboardingModel.goalsTitle
        case .folders: return foldersTitle
        case .backup: return OnboardingBackup.title
        case .changes: return OnboardingModel.changesTitle
        case .done: return OnboardingModel.doneTitle
        }
    }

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

    var foldersTitle: String { isReview ? OnboardingFolders.reviewTitle : OnboardingFolders.title }
    var foldersSubtitle: String { isReview ? OnboardingFolders.reviewSubtitle : OnboardingFolders.subtitle }

    /// The review's rows: ~/.claude's name first, then each account on a shared login with "Count ... as part of ...",
    /// or what it is now once the person chose.
    private var reviewRows: [OnboardingFolderRowModel] {
        let defaultDir = app.paths.defaultClaudeDir
        var rows = [OnboardingFolderRowModel(id: defaultDir, title: app.onboardingDefaultName,
                                             path: app.accountDisplayPath(defaultDir), detail: "",
                                             defaultName: defaultNameModel(exists: true), fixedNote: nil, choices: [],
                                             caption: nil)]
        let merges = app.partOfSuggestions()
        for dir in app.onboardingReviewFolders() {
            let path = app.accountDisplayPath(dir)
            switch app.folderRole(dir) {
            case .account(let account):
                let name = AccountText.displayName(account)
                if let merge = merges.first(where: { $0.account.id == account.id }) {
                    let into = AccountText.displayName(merge.into)
                    rows.append(OnboardingFolderRowModel(
                        id: dir, title: name, path: path, detail: OnboardingFolders.sameLoginLine(as: into),
                        defaultName: nil, fixedNote: nil, choices: [], caption: nil,
                        action: OnboardingRowAction(id: account.id,
                                                    title: AccountText.countAsPartOfButton(label: name, into: into))))
                } else {
                    rows.append(OnboardingFolderRowModel(id: dir, title: name, path: path, detail: "", defaultName: nil,
                                                         fixedNote: OnboardingFolders.keptSeparateLine, choices: [],
                                                         caption: nil))
                }
            case .partOf(let owner):
                rows.append(OnboardingFolderRowModel(
                    id: dir, title: app.folderDisplayName(dir), path: path, detail: "", defaultName: nil,
                    fixedNote: OnboardingFolders.countedLine(into: AccountText.displayName(owner)), choices: [],
                    caption: nil))
            case .ignored, .unchosen:
                continue
            }
        }
        return rows
    }

    /// A row's button on the review: the confirm card of "Count ... as part of ...".
    func rowAction(_ id: String) { app.requestCountAsPartOf(accountId: id) }

    /// Done on the review.
    func finishReview() { app.finishFoldersReview() }

    /// One row per Claude folder: ~/.claude first (its name), then the others with their three choices.
    var folderRows: [OnboardingFolderRowModel] {
        if isReview { return reviewRows }
        let folders = app.onboardingFolders()
        // "Part of Work" as soon as the person names ~/.claude's row Work (the name is saved on the way to the end).
        let typed = AccountRules.cleanLabel(app.onboardingDefaultName)
        let defaultLabel = typed.isEmpty ? AccountRules.fallbackDefaultName : typed
        let existing = Set(app.profiles.map { ProfileDiscovery.matchKey($0.dir) })
        return folders.map { folder -> OnboardingFolderRowModel in
            let login = app.onboardingFlow.login(for: folder.dir)
            let detail = OnboardingFolders.loginLine(login) + " \u{00B7} " + OnboardingFolders.sessionsLine(folder.sessions)
            let path = app.accountDisplayPath(folder.dir)
            if folder.isDefault {
                let exists = existing.contains(ProfileDiscovery.matchKey(folder.dir))
                return OnboardingFolderRowModel(id: folder.dir, title: app.onboardingDefaultName, path: path,
                                                detail: detail, defaultName: defaultNameModel(exists: exists),
                                                fixedNote: nil, choices: [], caption: nil)
            }
            if folder.isAccount {
                return OnboardingFolderRowModel(id: folder.dir, title: folder.label, path: path, detail: detail,
                                                defaultName: nil, fixedNote: OnboardingFolders.alreadyAccountLine,
                                                choices: [], caption: nil)
            }
            let chosen = app.onboardingFolderChoice(folder)
            let choices = ClaudeFolderChoice.allCases.map { choice in
                ChoiceModel(id: choice.rawValue,
                            title: OnboardingFolders.choiceTitle(choice, defaultLabel: defaultLabel),
                            isSelected: choice == chosen)
            }
            return OnboardingFolderRowModel(
                id: folder.dir, title: folder.label, path: path, detail: detail, defaultName: nil, fixedNote: nil,
                choices: choices,
                caption: OnboardingFolders.choiceCaption(chosen, label: folder.label, defaultLabel: defaultLabel),
                note: OnboardingFolders.rowNote(dir: folder.dir, shell: app.onboardingFlow.shellFolder))
        }
    }

    func chooseFolder(_ dir: String, choiceId: String) {
        guard let choice = ClaudeFolderChoice(rawValue: choiceId) else { return }
        app.setOnboardingFolderChoice(dir: dir, choice: choice)
    }

    /// Starts the login check for folders not checked yet (it never blocks the step). Not on the review: its rows are
    /// accounts whose logins Keel already knows.
    func checkFolders() {
        if !isReview { app.checkOnboardingFolders() }
    }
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
    /// "Play introduction") counts as running: the step's own waits for it to finish.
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

    /// "Skip" (and Esc): on without a backup.
    func skipBackup() { app.continueOnboardingFromBackup() }
    func showBackupInFinder() { app.showOnboardingBackupInFinder() }

    // MARK: - Screen 2: what changes

    /// One plain line per change.
    var changeBullets: [String] { app.onboardingPlan().changes.map { $0.text } }

    /// The exact files, behind "Details".
    var detailGroups: [OnboardingDetailGroup] { app.onboardingConsentDetails(for: app.onboardingPlan()) }

    /// Back on the consent screen (to the folders step when it was shown) and on the folders step (to screen 1).
    func back() { app.backOnboardingToGoals() }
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

    /// "Skip for now": writes nothing, marks the setup seen, leaves the stats consent undecided. (On the review there is
    /// no Skip; a stray call closes it like Done.)
    func skip() {
        if isReview {
            app.finishFoldersReview()
            return
        }
        app.completeOnboarding(statsOn: nil, skippedAtStep: OnboardingModel.number(screen))
    }

    // MARK: - Usage stats

    /// The setup appeared, and a screen is on screen. Each is sent once per showing.
    /// The login check of the folders starts here too, so the answers are usually in before the folders step.
    /// Not for the review: it is not the setup, so it sends no setup events.
    func appeared() {
        if isReview { return }
        app.analyticsOnboardingAppeared()
        app.checkOnboardingFolders()
    }
    func screenShown(_ screen: OnboardingModel.Screen) {
        if isReview { return }
        app.analyticsOnboardingStep(index: screen.rawValue)
    }
}
