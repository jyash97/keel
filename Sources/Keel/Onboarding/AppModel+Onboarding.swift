// AppModel+Onboarding.swift
// Layer: Store (extension of AppModel).
// The setup's state and intents: whether it shows (Config.onboardingDone, and the run in memory), where the person is in
// it (`onboardingFlow`), which steps it has (`onboardingSteps`), what Keel found, the plan the ticked goals make, the ONE
// batch intent that does the work (`applyOnboardingGoals`), Skip, Later and Open Keel, and "Run setup again" (Settings >
// Advanced, and the menu bar icon's right-click menu).
//
// Three kinds of run (KeelCore `SetupRun`, SetupSteps.swift):
//   first      until the first setup is finished or skipped: every step that applies; the panel opens by itself once
//   replay     Run setup again: every step that applies, nothing ticked, only what the person confirms is applied
//   newSteps   after an update: the steps not seen yet that apply (`Config.setupStepsSeen`), started when the person opens
//              the panel from the menu bar icon (`startNewSetupStepsIfDue`, never popped up), "New in Keel · 1 of 2",
//              Later in the header (back on the next launch). It ends with "You're set." only when that screen is one of
//              its steps; otherwise with the small "All set." line.
// Every run marks each step seen as the person gets past it (`markSetupSteps`), so a later version shows only what
// is new.
//
// The folders step (only when there is a Claude folder or an account besides ~/.claude): one row per folder with who it
// is signed in to (checked off the main thread; the row says "Checking..." meanwhile and the step never waits), its
// running sessions and a choice (Separate account, Part of <account>, Ignore; see KeelCore OnboardingFolders). A found
// folder's choice and ~/.claude's account name are applied when the setup moves on to the last screen
// (`applyOnboardingFolderChoices`, through `applyClaudeFolderChoice`), so Skip still writes nothing; in a run after an
// update, on Continue. An ignored folder gets no "Show limits and status". An account's row starts as what it is now
// (Separate account), or as "Part of <account>" when Keel thinks the two share a login (the reason on the row); a change
// to an account is applied on Continue behind one confirm card (`confirmOnboardingAccountChanges`: the same
// `removeAccount` as Settings' Count as part of and Remove; only Keel's list changes).
//
// The backup step ("Back up your settings first", always, after screen 1 and the folders step): "Back up now" runs the
// same `backUpNow` as Settings > Backups, off the main thread on the backup queue, for the folders its list names
// (`onboardingBackupFolders`), and the result shows on the step. Skip goes on without one. Neither writes anything
// outside Keel's Backups folder, and the consent screen comes after it, so the backup is made before any change.
//
// How the batch maps to the confirm cards that exist elsewhere (the cards are NOT shown here: screen 2 is the
// one consent for all of them, and pressing "Turn on" there, or "Set up N things" when no goal edits a file,
// is the confirmation). Each goal calls the same "do it" code the card's onConfirm closure calls:
//
//   Don't run out of usage    Show limits and status  -> connectProfile(_:toast:completion:)   (card: requestToggleClaudeConnection)
//                             Pause agents at 90%     -> config.sessionLimits.enabled + applyNearLimitPreset() + reconcileGuards
//                                                        (card: requestSessionLimits(on:applyingPreset:) -> turnOnSessionLimits)
//   Know when an agent needs me  Show limits and status (above, needed for Claude's "needs you") + the macOS
//                             notification question  -> platform.requestNotificationPermission
//   Keep my Mac fast          config.pauseOnMemory = .veryTight + warnAt = .critical + reconcileGuards
//                             (card: requestMemoryPause -> turnOnMemoryPause)
//   Free up disk space        scanWorkspace(trigger: .auto)                                    (the Cleanup scan)
//   Keep the Mac awake        setAwake(true, source: .onboarding)                              (the footer switch)
//
// Order: Keel's own settings first (so the guard knows what to install), then ONE reconcileGuards (the pause check
// into every connected Claude Code folder and every Codex hooks.json), then each Claude Code folder's connect (its
// guard goes in with it because the settings are already on), then the notification question, Agent Awake and
// the scan. The file edits run on `actionQueue` one after another (the functions queue themselves there); a
// DispatchGroup waits for all of them and the results land in `onboardingFlow.results`, one per goal.
import Foundation
import KeelCore

/// The status line step's failures while its connects run, one per account in the order they came; main thread only.
/// A class so the connects' completions can all add to it.
private final class OnboardingStatusLineFailures {
    var order: [String] = []
    var byAccount: [String: String] = [:]
}

/// What went wrong while a batch ran; main thread only. A class so the closures of the file edits can all add to it.
private final class OnboardingRun {
    /// The first failure of each goal: what failed (may be nil) and why.
    var failures: [OnboardingGoal: (subject: String?, cause: String)] = [:]
    /// What macOS answered, when the notification question was asked.
    var notifications: NotificationPermission?

    func fail(_ goals: [OnboardingGoal], subject: String?, cause: String) {
        for goal in goals where failures[goal] == nil { failures[goal] = (subject: subject, cause: cause) }
    }
}

extension AppModel {
    /// True while the setup is the panel's content: the first time (until Skip or Open Keel), Run setup again, or the
    /// steps that are new after an update. The last two are kept in memory only (`onboardingFlow.run`), so quitting Keel
    /// during a replay opens the normal panel next time, not a first-run setup with its defaults ticked and Open at
    /// login on.
    var showsOnboarding: Bool { !config.onboardingDone || onboardingFlow.run != .first }

    // MARK: - The steps of this run

    /// What decides whether a step applies on this Mac now (`SetupSteps.applies`).
    func onboardingStepFacts() -> SetupStepFacts {
        let folders = onboardingFolders()
        // nil until the shell files were read once: `.notConnected` is also the value right after launch.
        let hookOn: Bool? = shellHookChecked ? (shellHookState != .notConnected || shellHookFollows) : nil
        return SetupStepFacts(hasFoldersToChoose: OnboardingFolders.showsStep(folders),
                              accounts: onboardingAccountsAfterChoices(folders),
                              shell: currentShell(),
                              terminalsHookOn: hookOn,
                              firstSetup: !config.onboardingDone,
                              statusLineAccountsToFix: onboardingStatusLineRows().count,
                              tabTitlesOn: config.accountInTabTitles)
    }

    /// How many accounts there are once the folders step's choices are applied (`SetupSteps.accountsAfterChoices`):
    /// the rows that are accounts now (~/.claude's always), less the accounts set to Part of or Ignore, plus the found
    /// folders whose choice is Separate account (what is ticked at first until the person picks).
    func onboardingAccountsAfterChoices(_ folders: [OnboardingFolder]? = nil) -> Int {
        let rows = folders ?? onboardingFolders()
        let found = rows.filter { $0.isFound }.map { onboardingFolderChoice($0) }
        return SetupSteps.accountsAfterChoices(accounts: rows.filter { $0.isAccount }.count,
                                               accountsLeaving: onboardingAccountChanges().count,
                                               foundChoices: found)
    }

    /// The steps of the run on screen, in order. A run after an update has the steps it started with. The first setup
    /// and a replay follow what applies while the person is on screen 1 (a Claude folder found a moment after the panel
    /// opened adds the folders step) and keep the list they had when they left it (`settleOnboardingSteps`).
    /// The terminals step depends on the folders step's choices (a found folder chosen "Separate account" makes the
    /// second account), so in every kind of run it follows what applies while the person is on screen 1 or the folders
    /// step, and is settled with the rest when they go on past the folders step (`goOnboarding(from:)`). A step seen
    /// before is never added to a run after an update.
    var onboardingSteps: [OnboardingModel.Screen] {
        let flow = onboardingFlow
        let steps: [OnboardingModel.Screen]
        let facts = onboardingStepFacts()
        if flow.isNewSteps || (flow.stepsSettled && flow.screen != .goals) {
            steps = flow.steps
        } else {
            steps = OnboardingModel.setupOrder.filter { step in
                SetupSteps.applies(step, facts: facts) || (flow.stepsSettled && flow.steps.contains(step))
            }
        }
        guard flow.screen == .goals || flow.screen == .folders else { return steps }
        // The terminals and tab titles steps both follow the account count the folders step's choices make.
        let followsChoices: Set<OnboardingModel.Screen> = [.terminals, .tabtitles]
        return OnboardingModel.setupOrder.filter { step in
            guard followsChoices.contains(step) else { return steps.contains(step) }
            let seenBefore = flow.isNewSteps && config.setupStepsSeen.contains(step.id)
            return SetupSteps.applies(step, facts: facts) && !seenBefore
        }
    }

    /// "2 of 5", or "New in Keel · 1 of 2" in a run after an update.
    func onboardingEyebrow(_ screen: OnboardingModel.Screen) -> String {
        let steps = onboardingSteps
        return onboardingFlow.isNewSteps ? SetupSteps.newEyebrow(screen, steps: steps)
                                         : OnboardingModel.eyebrow(screen, steps: steps)
    }

    /// Adds to `Config.setupStepsSeen` what this way out of a step counts as seen (`SetupSteps.seen(after:)`: each id
    /// once, ids Keel does not know kept). Written only when the list changes.
    func markSetupSteps(_ end: SetupStepEnd) {
        let steps = onboardingSteps
        let seen = SetupSteps.seen(after: end, steps: steps, seen: config.setupStepsSeen)
        guard seen != config.setupStepsSeen else { return }
        updateConfig { $0.setupStepsSeen = SetupSteps.seen(after: end, steps: steps, seen: $0.setupStepsSeen) }
    }

    /// The steps that are new after an update, when the person opens the panel from the menu bar icon (StatusItemController
    /// calls this before it builds the panel, so the setup shows in place of the Now tab with no flash). Never while
    /// another run or a card is up, never while Settings is what the person asked for, never twice in a launch after
    /// Later, and only once Keel has read the logins (the folders step ticks "Part of" from them). Nothing to show: the
    /// panel opens as usual.
    func startNewSetupStepsIfDue() {
        guard config.onboardingDone, onboardingFlow.run == .first, !setupStepsLater, !showingSettings,
              accountIdentitiesLoaded, confirm == nil else { return }
        let steps = SetupSteps.stepsToShow(seen: config.setupStepsSeen,
                                           applying: SetupSteps.applying(facts: onboardingStepFacts()))
        guard !steps.isEmpty else { return }
        analyticsOnboardingSteps = []
        onboardingStatsOptIn = config.analyticsConsent == true
        onboardingFlow = OnboardingFlowState(run: .newSteps, steps: steps)
    }

    /// Settles the steps of the first setup or a replay as the person leaves screen 1 (see `onboardingSteps`).
    private func settleOnboardingSteps() {
        guard !onboardingFlow.isNewSteps else { return }
        let steps = onboardingSteps
        var flow = onboardingFlow
        flow.steps = steps
        flow.stepsSettled = true
        onboardingFlow = flow
    }

    // MARK: - What Keel found, and the plan

    /// Claude Code folders (every one found, connected or not), Codex, and the agents running now.
    func onboardingFound() -> OnboardingFound {
        let codex = !discoveredCodexHomes.isEmpty || codexLimits != nil || config.accounts.contains { $0.codexHome != nil }
        let running = sessions.filter { session in
            switch session.kind {
            case .claudeCode, .codex: return true
            case .gemini, .opencode, .mcp, .codexAppServer, .other: return false
            }
        }.count
        // Each folder by the account it belongs to, once (one login is one account; ~/.claude is never "Default").
        var names: [String] = []
        for profile in profiles {
            let name = onboardingFolderName(profile.dir)
            if !names.contains(name) { names.append(name) }
        }
        return OnboardingFound(claudeAccounts: names, codex: codex, agentsRunning: running)
    }

    func onboardingFacts() -> OnboardingFacts {
        // Named by account, each once: two folders of one login are one account in the bullet.
        var unconnected: [String] = []
        for profile in onboardingFoldersToConnect() {
            let name = onboardingFolderName(profile.dir)
            if !unconnected.contains(name) { unconnected.append(name) }
        }
        return OnboardingFacts(found: onboardingFound(),
                               unconnectedClaude: unconnected,
                               limitsOn: config.sessionLimits.enabled,
                               memoryPauseOn: config.pauseOnMemory != .off,
                               awakeOn: awakeEnabled,
                               batteryFloor: config.awakeBatteryFloor)
    }

    /// The ticked goals now: the defaults for this Mac (memory size), changed by what the person did.
    func onboardingSelection() -> Set<OnboardingGoal> {
        onboardingFlow.selection(found: onboardingFound(), physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)
    }

    func onboardingPlan() -> OnboardingPlan {
        OnboardingGoals.plan(goals: onboardingSelection(), facts: onboardingFacts())
    }

    /// The exact files, for the Details fold of screen 2. Built from the same lines the confirm cards show:
    /// `AccountText.connectClaudeDetails` for each Claude Code folder that gets "Show limits and status", and
    /// `guardInstallDetails()` (the Pause agents near a limit card's list) for the pause check, plus the same
    /// "two hooks" line for the folders that are about to be connected (they are not connected yet, so the
    /// card's own list would call them "not watched").
    func onboardingConsentDetails(for plan: OnboardingPlan) -> [OnboardingDetailGroup] {
        var groups = [OnboardingDetailGroup(title: "", lines: ["Nothing is sent anywhere."])]
        let toConnect = plan.connects.isEmpty ? [] : onboardingFoldersToConnect()
        for profile in toConnect {
            let file = accountDisplayPath(profile.dir) + "/settings.json"
            let lines = AccountText.connectClaudeDetails(file: file).filter { $0 != "Nothing is sent anywhere." }
            groups.append(OnboardingDetailGroup(title: "Show limits and status \u{00B7} \(onboardingFolderName(profile.dir))",
                                                lines: lines))
        }
        if plan.installsGuard {
            var lines = guardInstallDetails().filter { !$0.hasPrefix("Not watched until") }
            let extra = toConnect.map {
                "Claude Code, \(onboardingFolderName($0.dir)): adds two hooks to \(accountDisplayPath($0.dir))/settings.json. Your other hooks stay."
            }
            lines.insert(contentsOf: extra, at: min(1, lines.count))
            groups.append(OnboardingDetailGroup(title: "Pause check", lines: lines))
        }
        return groups
    }

    // MARK: - Moving through the screens

    func toggleOnboardingGoal(_ goal: OnboardingGoal) {
        var flow = onboardingFlow
        flow.toggle(goal, found: onboardingFound(), physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)
        onboardingFlow = flow
    }

    /// The primary button of screen 1. The ticks are recorded (their ids only), the run's steps are settled, then the
    /// next step comes: the folders step when there is something to choose for, else the backup step.
    func continueOnboardingFromGoals() {
        let plan = onboardingPlan()
        track(.onboardingGoalsChosen(plan.goals))
        settleOnboardingSteps()
        goOnboarding(from: .goals)
    }

    /// "Continue" on the folders step. A change to an account (Part of, Ignore) asks first, on one confirm card
    /// (`confirmOnboardingAccountChanges`); without one, or once it is confirmed, the setup goes on.
    func continueOnboardingFromFolders() {
        let changes = onboardingAccountChanges()
        if changes.isEmpty {
            passOnboardingFolders()
        } else {
            confirmOnboardingAccountChanges(changes)
        }
    }

    /// On from the folders step. The found folders on screen now are the ones the person saw (`foldersSeen`); a folder
    /// found later is left alone. In a run after an update their choices are applied now (there may be no last screen,
    /// and Later must not lose what Continue confirmed); otherwise when the setup moves on to the last screen.
    private func passOnboardingFolders() {
        onboardingFlow.foldersSeen = Set(onboardingFolders().filter { $0.isFound }
            .map { ProfileDiscovery.matchKey($0.dir) })
        if onboardingFlow.isNewSteps { applyOnboardingFolderChoices() }
        goOnboarding(from: .folders)
    }

    /// "Continue" (after the backup) or "Skip" (without one) on the backup step. Skip does not wait for a backup still
    /// running: its result lands on the step if the person comes back to it, and Keel backs up by itself before its
    /// first change to a file.
    func continueOnboardingFromBackup() {
        goOnboarding(from: .backup)
    }

    /// The step's own Skip (Esc on the backup step, "Not now" on the terminals and status line steps): on without it,
    /// and it counts as seen. Not while such a step's Turn on is still running (its outcome would land on no step).
    func skipOnboardingStep() {
        if onboardingFlow.screen == .terminals && onboardingFlow.terminals == .working { return }
        if onboardingFlow.screen == .statusline && onboardingFlow.statusLine == .working { return }
        goOnboarding(from: onboardingFlow.screen)
    }

    /// On from `screen` to the next step of the run. The step (and the consent screen when it is passed over, because no
    /// ticked goal edits a file) is marked seen. Going to the last screen applies the folder choices and sets up the
    /// ticked goals (the person saw every change on the consent screen, or nothing edits a file and pressing the button
    /// was the confirmation). With no step left (a run after an update without "You're set.") the run ends with
    /// "All set.".
    private func goOnboarding(from screen: OnboardingModel.Screen) {
        let plan = onboardingPlan()
        let steps = onboardingSteps
        let skipping: Set<OnboardingModel.Screen> = plan.editsFiles ? [] : [.changes]
        let next = OnboardingModel.next(after: screen, in: steps, skipping: skipping)
        // Past screen 1 and the folders step the run's list is final (the terminals step included): its place no
        // longer follows the folders step's choices, and turning the hook on does not take the step off the count.
        if next != .folders && next != .goals && (onboardingFlow.steps != steps || !onboardingFlow.stepsSettled) {
            onboardingFlow.steps = steps
            onboardingFlow.stepsSettled = true
        }
        markSetupSteps(.passed(screen, next: next))
        guard let target = next else {
            endOnboardingWithoutLastScreen(plan: plan)
            return
        }
        switch target {
        case .done:
            applyOnboardingFolderChoices()
            onboardingFlow.screen = .done
            if !plan.goals.isEmpty { applyOnboardingGoals(Set(plan.goals)) }
        case .folders:
            onboardingFlow.screen = .folders
            checkOnboardingFolders()
        default:
            // Screen 1, the backup step, the consent screen, and any step added later: it only shows.
            onboardingFlow.screen = target
        }
    }

    /// The end of a run that has no "You're set." among its steps (a run after an update with only new steps): what
    /// was chosen is applied (on Continue already; again is a no-op), the normal panel shows, and one small line says
    /// the steps are done.
    private func endOnboardingWithoutLastScreen(plan: OnboardingPlan) {
        applyOnboardingFolderChoices()
        if !plan.goals.isEmpty { applyOnboardingGoals(Set(plan.goals)) }
        let changed = onboardingFlow.accountsChanged
        closeOnboarding()
        showToast(SetupSteps.allSetLine(accountsChanged: changed))
    }

    /// True when the step on screen has a Back (not the first step of its run, and not the last screen).
    var onboardingCanGoBack: Bool {
        OnboardingModel.previous(before: onboardingFlow.screen, in: onboardingSteps) != nil
    }

    /// "Back" on the consent screen (to the folders step when it is in the run, past the backup step:
    /// `OnboardingModel.previous`) or on the folders step. Nothing was written yet (a backup made on the way is only in
    /// Keel's Backups folder; an account change confirmed on its card stays, as in Settings).
    func backOnboarding() {
        guard let target = OnboardingModel.previous(before: onboardingFlow.screen, in: onboardingSteps) else { return }
        onboardingFlow.screen = target
    }

    /// "Turn on" on the consent screen: the person has seen every change, so now they are made. The folder choices
    /// go first, so the accounts exist when the results name them.
    func turnOnOnboardingChanges() {
        goOnboarding(from: .changes)
    }

    /// Esc on a step (StatusItemController), as `OnboardingModel.escape` says: leave the setup, Back (or leave when the
    /// step has no Back), or the step's own Skip. Returns false when the screen itself takes Esc (the last screen).
    func escapeOnboarding() -> Bool {
        switch OnboardingModel.escape(onboardingFlow.screen) {
        case .leave:
            leaveOnboarding()
        case .back:
            if onboardingCanGoBack { backOnboarding() } else { leaveOnboarding() }
        case .skipStep:
            skipOnboardingStep()
        case .screen:
            return false
        }
        return true
    }

    // MARK: - The backup step

    /// The folders the backup step names and saves: the Claude folders the setup will use (`onboardingSetUpFolders`:
    /// ~/.claude, the accounts, and the folders seen on the folders step and not ignored) and every Codex folder Keel
    /// knows, each once and only when it exists. The list on the step and the backup are made from this one value,
    /// so the step never names a folder it does not save. A few `stat`s, cheap enough for a view.
    func onboardingBackupFolders() -> BackupFolders {
        let fm = FileManager.default
        func isFolder(_ dir: String) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: dir, isDirectory: &isDir) && isDir.boolValue
        }
        let setUp = onboardingSetUpFolders()
        let accountDirs = config.accounts.map { $0.claudeDir }
        let accountKeys = Set(accountDirs.map { ProfileDiscovery.matchKey($0) })
        let claude = ([paths.defaultClaudeDir] + profiles.map { $0.dir } + accountDirs).filter { dir in
            let key = ProfileDiscovery.matchKey(dir)
            return setUp.contains(key) || accountKeys.contains(key)
        }
        let codex = config.accounts.compactMap { $0.codexHome } + discoveredCodexHomes + [paths.codexHome]
        return BackupFolders(claudeDirs: BackupRules.uniqueFolders(claude).filter(isFolder),
                             codexDirs: BackupRules.uniqueFolders(codex).filter(isFolder))
    }

    /// "What's in the backup": a line per Claude folder (its account's name and path), ~/.claude.json, and a line per
    /// Codex folder (none when Codex is not on this Mac).
    func onboardingBackupLines() -> [String] {
        let folders = onboardingBackupFolders()
        let claude = folders.claudeDirs.map {
            OnboardingBackupFolder(name: onboardingFolderName($0), path: accountDisplayPath($0))
        }
        return OnboardingBackup.inItLines(claude: claude, codexPaths: folders.codexDirs.map { accountDisplayPath($0) })
    }

    /// "Back up now" on the backup step: the backup of `onboardingBackupFolders`, kept until the person deletes it (the
    /// newest backup when it already holds those files unchanged). Off the main thread on the backup queue; the step
    /// says "Backing up..." meanwhile and shows the result. A result that comes back after the setup was closed or
    /// started again is dropped (the step is not running any more).
    func startOnboardingBackup() {
        guard onboardingFlow.backup != .running, !backupBusy else { return }
        onboardingFlow.backup = .running
        backUpNow(folders: onboardingBackupFolders()) { [weak self] outcome in
            guard let self = self, self.showsOnboarding, self.onboardingFlow.backup == .running else { return }
            // VoiceOver hears the result as it appears under the buttons.
            switch outcome {
            case .success(let result):
                self.onboardingFlow.backup = .done(folder: result.folder, when: result.when, fileCount: result.fileCount)
                self.platform.announce(OnboardingBackup.backedUpLine(fileCount: result.fileCount, when: result.when,
                                                                     now: Date()))
            case .failure(let error):
                let reason = AppModel.backupFailureReason(error)
                self.onboardingFlow.backup = .failed(reason: reason)
                self.platform.announce(OnboardingBackup.failedLine(reason))
            }
        }
    }

    /// "Show in Finder" after the backup: that backup's folder, selected. The setup stays open (the flow is kept), so
    /// the person can come back to it.
    func showOnboardingBackupInFinder() {
        guard case .done(let folder, _, _) = onboardingFlow.backup else { return }
        platform.revealInFinder(path: folder)
    }

    // MARK: - The terminals step

    /// The files the terminals step names (as shown, "~/.zshrc"): the ones Settings' Connect edits for this shell.
    func onboardingTerminalsFiles() -> [String] {
        shellHookInstaller.targets(for: currentShell()).map { accountDisplayPath($0) }
    }

    /// "Turn on" on the terminals step: the same path as Settings' switch (`connectShellHookFromSetup`: the checks, a
    /// snapshot backup, the block with its own `.keel-backup`). This press is the only way the setup edits a shell file.
    /// The step says "Turning on..." until the outcome; success goes on to the next step, a problem stays on the step.
    func turnOnOnboardingTerminals() {
        guard onboardingFlow.screen == .terminals, onboardingFlow.terminals != .working else { return }
        onboardingFlow.terminals = .working
        connectShellHookFromSetup()
    }

    /// The outcome of the step's Turn on (main thread): nil goes on to the next step (marked seen); a problem shows
    /// under the buttons and the step stays (Not now still goes on). Dropped when the setup moved on or closed meanwhile.
    func finishOnboardingTerminals(problem: String?) {
        guard showsOnboarding, onboardingFlow.screen == .terminals else { return }
        if let problem = problem {
            onboardingFlow.terminals = .failed(reason: problem)
            platform.announce(problem)
            return
        }
        onboardingFlow.terminals = .notStarted
        goOnboarding(from: .terminals)
    }

    /// The edit is under way (after the check, and again after "Go on without a backup?").
    func onboardingTerminalsWorking() {
        guard showsOnboarding, onboardingFlow.screen == .terminals else { return }
        if onboardingFlow.terminals != .working { onboardingFlow.terminals = .working }
    }

    /// A card asks first (a warning about the person's own CLAUDE_CONFIG_DIR, or "Go on without a backup?"): the step's
    /// button is ready again, since Cancel on the card changes nothing and says nothing back.
    func onboardingTerminalsWaiting() {
        guard showsOnboarding, onboardingFlow.screen == .terminals, onboardingFlow.terminals == .working else { return }
        onboardingFlow.terminals = .notStarted
    }

    // MARK: - The tab titles step

    /// The account names the tab titles step draws its tabs with ("Personal · fix-login"), in Keel's order.
    func onboardingTabTitleNames() -> [String] {
        config.accounts.map { TabTitleRules.label(for: $0) }
    }

    /// "Turn on" on the tab titles step: the same setting as Settings' switch ("Show the account in terminal tab
    /// titles"; AppModel+TabTitles writes Keel's own files), then on to the next step. No toast: the setup is the
    /// confirmation.
    func turnOnOnboardingTabTitles() {
        guard showsOnboarding, onboardingFlow.screen == .tabtitles else { return }
        if !config.accountInTabTitles { updateConfig { $0.accountInTabTitles = true } }
        goOnboarding(from: .tabtitles)
    }

    // MARK: - The status line step

    /// Every Claude folder of every account (its own and the ones counted as part of it), only those Keel found on
    /// this Mac, with whether "Show limits and status" is on and what the status line check found there. An ignored
    /// folder belongs to no account, so it is never here.
    func onboardingStatusLineFolders() -> [OnboardingStatusLineFolder] {
        let found = Set(profiles.map { ProfileDiscovery.matchKey($0.dir) })
        var seen = Set<String>()
        var folders: [OnboardingStatusLineFolder] = []
        for account in config.accounts {
            let name = AccountText.displayName(account)
            for profile in claudeProfiles(of: account) {
                let key = ProfileDiscovery.matchKey(profile.dir)
                guard found.contains(key), seen.insert(key).inserted else { continue }
                folders.append(OnboardingStatusLineFolder(dir: profile.dir, account: name, connected: profile.isConnected,
                                                          problem: statusLineProblem(forClaudeDir: profile.dir)))
            }
        }
        return folders
    }

    /// The step's rows: one per account whose Keel status line is off, replaced or missing its script.
    func onboardingStatusLineRows() -> [OnboardingStatusLineRow] {
        OnboardingStatusLine.rows(onboardingStatusLineFolders())
    }

    /// "Turn on for 2 accounts" on the status line step: the usual "Show limits and status" card, once for every folder
    /// it fixes (the same title, words and exact file list as Settings' switch), then the usual connect path for each
    /// (`connectProfile`: a backup first, Keel's smallest edit, a person's own status line kept running through Keel's;
    /// a folder whose script is missing gets Keel's scripts written back). Cancel on the card changes nothing. With
    /// every account on already (fixed meanwhile), the button goes on.
    func turnOnOnboardingStatusLine() {
        guard onboardingFlow.screen == .statusline, onboardingFlow.statusLine != .working else { return }
        let rows = onboardingStatusLineRows()
        var jobs: [(account: String, profile: ClaudeProfile)] = []
        for row in rows {
            for dir in row.dirs {
                let key = ProfileDiscovery.matchKey(dir)
                if let profile = profiles.first(where: { ProfileDiscovery.matchKey($0.dir) == key }) {
                    jobs.append((account: row.account, profile: profile))
                }
            }
        }
        guard !jobs.isEmpty else {
            goOnboarding(from: .statusline)
            return
        }
        let label = OnboardingStatusLine.names(rows.map { $0.account })
        let files = jobs.map { accountDisplayPath($0.profile.dir) + "/settings.json" }.joined(separator: ", ")
        requestConfirm(ConfirmRequest(
            title: AccountText.connectClaudeTitle(label: label),
            message: AccountText.connectClaudeMessage(label: label),
            details: ConfirmCard.folded(AccountText.connectClaudeDetails(file: files)),
            confirmLabel: AccountText.turnOn,
            onConfirm: { [weak self] in self?.connectOnboardingStatusLine(jobs) },
            shownEvent: .accountConnectShown(.claude)))
    }

    /// The confirmed connects, one per folder, on the usual path (it queues itself on `actionQueue`). When all are back:
    /// every one worked -> on to the next step (marked seen); otherwise one line per account that failed, and the step
    /// stays (its rows show what is still off).
    private func connectOnboardingStatusLine(_ jobs: [(account: String, profile: ClaudeProfile)]) {
        guard showsOnboarding, onboardingFlow.screen == .statusline else { return }
        onboardingFlow.statusLine = .working
        let failures = OnboardingStatusLineFailures()
        let group = DispatchGroup()
        for job in jobs {
            group.enter()
            connectProfile(job.profile, toast: false) { problem in
                if let problem = problem, failures.byAccount[job.account] == nil {
                    failures.order.append(job.account)
                    failures.byAccount[job.account] = problem
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self, self.showsOnboarding, self.onboardingFlow.screen == .statusline else { return }
            self.refreshSoon()
            if failures.order.isEmpty {
                self.onboardingFlow.statusLine = .notStarted
                self.goOnboarding(from: .statusline)
                return
            }
            let lines = failures.order.map {
                OnboardingStatusLine.failureLine(account: $0, reason: failures.byAccount[$0] ?? "")
            }
            self.onboardingFlow.statusLine = .failed(lines: lines)
            self.platform.announce(lines.joined(separator: " "))
        }
    }

    // MARK: - The folders step

    /// One row per Claude folder Keel knows: ~/.claude first (always the Default account, even before Claude Code made
    /// the folder), then every other account in the order of Keel's list, then every other folder Keel found, each once,
    /// with its running Claude Code sessions.
    func onboardingFolders() -> [OnboardingFolder] {
        let defaultDir = paths.defaultClaudeDir
        let defaultKey = ProfileDiscovery.matchKey(defaultDir)
        var running: [String: Int] = [:]
        for session in sessions where session.kind == .claudeCode {
            let dir = (session.configDir ?? "").isEmpty ? defaultDir : (session.configDir ?? defaultDir)
            running[ProfileDiscovery.matchKey(dir), default: 0] += 1
        }
        var list = [OnboardingFolder(dir: defaultDir, label: onboardingDefaultName, isDefault: true,
                                     isAccount: true, sessions: running[defaultKey] ?? 0)]
        var keys: Set<String> = [defaultKey]
        for account in config.accounts where !account.isDefault {
            let key = ProfileDiscovery.matchKey(account.claudeDir)
            guard keys.insert(key).inserted else { continue }
            list.append(OnboardingFolder(dir: account.claudeDir, label: AccountText.displayName(account),
                                         isDefault: false, isAccount: true, sessions: running[key] ?? 0))
        }
        for profile in profiles {
            let key = ProfileDiscovery.matchKey(profile.dir)
            guard keys.insert(key).inserted else { continue }
            list.append(OnboardingFolder(dir: profile.dir, label: profile.label, isDefault: false,
                                         isAccount: false, sessions: running[key] ?? 0))
        }
        return list
    }

    /// True while there is a folder or an account besides ~/.claude to choose for (`OnboardingFolders.showsStep`): the
    /// folders step's rule in `SetupSteps.applies`.
    var showsOnboardingFolderStep: Bool { OnboardingFolders.showsStep(onboardingFolders()) }

    /// The rows of the accounts besides ~/.claude's: their choice now, the account "Part of" means and why Keel ticked
    /// it (`OnboardingFolders.accountRows`, from Keel's guesses of one login, `partOfSuggestions`).
    func onboardingAccountRows() -> [OnboardingAccountRow] {
        OnboardingFolders.accountRows(accounts: config.accounts, merges: partOfSuggestions(),
                                      picks: onboardingFlow.folderChoices)
    }

    /// What Continue would do to the accounts (none while every account stays as it is).
    func onboardingAccountChanges() -> [OnboardingAccountChange] {
        OnboardingFolders.accountChanges(onboardingAccountRows())
    }

    /// The choice of one row now: an account's (what it is now unless the person picked, or "Part of" on a shared
    /// login), or a found folder's (picked by the person, else the choice made before, else the default for what Keel
    /// knows about its login).
    func onboardingFolderChoice(_ folder: OnboardingFolder) -> ClaudeFolderChoice {
        if folder.isDefault { return .separate }
        if folder.isAccount {
            let key = ProfileDiscovery.matchKey(folder.dir)
            return onboardingAccountRows().first { ProfileDiscovery.matchKey($0.account.claudeDir) == key }?.choice
                ?? .separate
        }
        let current = claudeFolderChoice(dir: folder.dir)
        // A choice made before (in Settings, or an earlier setup) stays as it is until the person picks another one:
        // the setup never changes a folder's role by itself.
        if onboardingFlow.folderChoices[folder.dir] == nil, let made = current, made != .separate { return made }
        return onboardingFlow.folderChoice(folder, defaultDir: paths.defaultClaudeDir, linked: current == .partOf)
    }

    /// The account a found folder's "Part of" means: the one it is linked to now, else ~/.claude's (by the name typed
    /// on the step).
    func onboardingPartOfName(_ folder: OnboardingFolder) -> String {
        if case .partOf(let owner) = folderRole(folder.dir), !owner.isDefault { return AccountText.displayName(owner) }
        let typed = AccountRules.cleanLabel(onboardingDefaultName)
        return typed.isEmpty ? AccountRules.fallbackDefaultName : typed
    }

    func setOnboardingFolderChoice(dir: String, choice: ClaudeFolderChoice) {
        onboardingFlow.folderChoices[dir] = choice
    }

    /// The Claude folders that "Show limits and status" would be turned on for: found, not on yet, and not ignored
    /// on the folders step.
    func onboardingFoldersToConnect() -> [ClaudeProfile] {
        let setUp = onboardingSetUpFolders()
        return profiles.filter { !$0.isConnected && setUp.contains(ProfileDiscovery.matchKey($0.dir)) }
    }

    /// The folders the setup may set up (as `ProfileDiscovery.matchKey`): ~/.claude, the folders that are accounts,
    /// and the found folders the person saw on the folders step with "Separate account" or "Part of" chosen. Never an
    /// ignored folder, and never one the person did not see: a folder found after the step, or a hand-made copy such
    /// as ~/.claude-backup (it starts as Ignore), never gets Keel's status line and hooks written into it.
    func onboardingSetUpFolders() -> Set<String> {
        let folders = onboardingFolders().filter { folder in
            if !folder.isFound { return true }
            return onboardingFlow.sawFolder(folder.dir) && onboardingFolderChoice(folder) != .ignore
        }
        return Set(folders.map { ProfileDiscovery.matchKey($0.dir) })
    }

    // MARK: - Account changes on the folders step

    /// The confirm card of the account changes Continue would make. One change uses the words of its own card in
    /// Settings ("Count Personal as part of Work?", "Remove Old from Keel?"); several share one card with a line each.
    /// Confirm applies them and goes on; Cancel stays on the step with nothing changed.
    private func confirmOnboardingAccountChanges(_ changes: [OnboardingAccountChange]) {
        let merges = partOfSuggestions()
        func name(_ id: String) -> String {
            config.accounts.first { $0.id == id }.map { AccountText.displayName($0) } ?? ""
        }
        let activeId = config.activeAccount?.id
        let onConfirm: () -> Void = { [weak self] in
            guard let self = self, self.showsOnboarding, self.onboardingFlow.screen == .folders else { return }
            self.applyOnboardingAccountChanges(changes)
            self.passOnboardingFolders()
        }
        let request: ConfirmRequest
        if changes.count == 1, let change = changes.first {
            let label = AccountText.displayName(change.account)
            switch change.kind {
            case .partOf(let intoId):
                let into = name(intoId)
                let shared = merges.contains { $0.account.id == change.account.id && $0.into.id == intoId }
                request = ConfirmRequest(
                    title: AccountText.countAsPartOfTitle(label: label, into: into),
                    message: shared ? AccountText.countAsPartOfMessage(label: label, into: into)
                                    : OnboardingFolders.accountChangesMessage,
                    details: AccountText.countAsPartOfDetails(label: label, into: into,
                                                              claudePath: accountDisplayPath(change.account.claudeDir),
                                                              switches: activeId == change.account.id),
                    confirmLabel: AccountText.countAsPartOfConfirm,
                    onConfirm: onConfirm)
            case .remove:
                request = ConfirmRequest(
                    title: AccountText.removeTitle(label: label),
                    message: AccountText.removeMessage,
                    details: ConfirmCard.folded(removeAccountDetails(change.account)),
                    confirmLabel: AccountText.removeConfirm,
                    onConfirm: onConfirm)
            }
        } else {
            var details = changes.map { change -> String in
                let label = AccountText.displayName(change.account)
                switch change.kind {
                case .partOf(let intoId): return OnboardingFolders.accountChangeLine(label: label, into: name(intoId))
                case .remove: return OnboardingFolders.accountChangeLine(label: label, into: nil)
                }
            }
            details.append("Folders, sign-ins and settings are not touched. You can undo each one in Settings > Accounts.")
            if let change = changes.first(where: { $0.account.id == activeId }) {
                let label = AccountText.displayName(change.account)
                let removedIds = Set(changes.map { $0.account.id })
                let next: String?
                switch change.kind {
                case .partOf(let intoId): next = name(intoId)
                case .remove:
                    next = AccountRules.active(accounts: config.accounts.filter { !removedIds.contains($0.id) },
                                               activeId: nil).map { AccountText.displayName($0) }
                }
                if let next = next { details.append("\(label) is the selected account, so Keel selects \(next).") }
            }
            request = ConfirmRequest(
                title: OnboardingFolders.accountChangesTitle(count: changes.count),
                message: OnboardingFolders.accountChangesMessage,
                details: details,
                confirmLabel: OnboardingFolders.accountChangesConfirm,
                onConfirm: onConfirm)
        }
        requestConfirm(request)
    }

    /// Applies the confirmed account changes through Settings' own path (`removeAccount`): "Part of" counts the account
    /// as part of another, "Ignore" takes it off Keel's list and leaves its folder alone from then on
    /// (`Config.ignoredFolders`, so it is not asked about again). Only Keel's list changes; no folder is touched.
    private func applyOnboardingAccountChanges(_ changes: [OnboardingAccountChange]) {
        let before = config.accounts
        for change in changes {
            switch change.kind {
            case .partOf(let intoId):
                removeAccount(change.account.id, partOf: intoId)
            case .remove:
                removeAccount(change.account.id)
                if !config.accounts.contains(where: { $0.id == change.account.id }) {
                    applyClaudeFolderChoice(dir: change.account.claudeDir, choice: .ignore, announce: false)
                }
            }
        }
        if config.accounts != before { onboardingFlow.accountsChanged = true }
    }

    /// Reads who each folder is signed in to, for the folders that were not checked yet in this setup: the email in
    /// its `.claude.json` (AccountIdentityReader) and `claude auth status` with CLAUDE_CONFIG_DIR set to it (unset for
    /// ~/.claude, exactly as the Default account runs; ClaudeLoginChecker asks only where `.claude.json` exists). Off
    /// the main thread on `accountCheckQueue`; each row gets its answer when it is in. Nothing is stored on disk.
    func checkOnboardingFolders() {
        let todo = onboardingFolders().filter { onboardingFlow.folderLogins[$0.dir] == nil }
        if todo.isEmpty { return }
        var flow = onboardingFlow
        for folder in todo { flow.folderLogins[folder.dir] = .checking }
        onboardingFlow = flow
        let home = paths.home
        let keep = config.defaultConfigDirToKeep
        let main = mainAccount
        let jobs = todo.map { (folder: OnboardingFolder) -> (dir: String, isDefault: Bool, env: AccountEnvironment) in
            if folder.isDefault {
                let env = main.map { AccountRules.environment(for: $0, home: home, keepDefaultConfigDir: keep) }
                    ?? AccountEnvironment(claudeConfigDir: nil, codexHome: nil, label: folder.label)
                return (dir: folder.dir, isDefault: true, env: env)
            }
            return (dir: folder.dir, isDefault: false,
                    env: AccountEnvironment(claudeConfigDir: folder.dir, codexHome: nil, label: folder.label))
        }
        // `claude auth status` only where it cannot sign anyone out (OnboardingFolders.mayAskClaude): not in a folder
        // with a Claude Code session running, and only on a Claude Code known to be recent enough. Elsewhere the email
        // in `.claude.json` stands in, which is what the choice ticked at first compares anyway.
        let running = Dictionary(todo.map { ($0.dir, $0.sessions) }, uniquingKeysWith: { first, _ in first })
        let knownVersion = claudeVersionOutput
        let reader = identityReader
        let checker = claudeLogin
        let scanFiles = AccountEnvironmentRules.scanFiles(for: currentShell(), home: home,
                                                          exists: { FileManager.default.fileExists(atPath: $0) })
        accountCheckQueue.async { [weak self] in
            // The folder the person's own shell files set CLAUDE_CONFIG_DIR to: that row starts as "Separate account"
            // and says so. Only the variable's folder path is kept from these files.
            var files: [(path: String, text: String)] = []
            for path in scanFiles {
                let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
                // UserFileGuard.read: a bounded, non-blocking read, so a named pipe or a huge file cannot hang the scan.
                guard case .file(let data, _) = UserFileGuard.read(real), data.count < 1_048_576,
                      let text = String(data: data, encoding: .utf8) else { continue }
                let shown = path.hasPrefix(home + "/") ? "~" + String(path.dropFirst(home.count)) : path
                files.append((path: shown, text: text))
            }
            let shellFolder = OnboardingFolders.shellConfigDir(files: files, home: home)
            DispatchQueue.main.async { self?.setOnboardingShellFolder(shellFolder) }
            // `claude --version` is harmless (it touches no sign-in); asked only when some folder could be checked.
            let idle = jobs.contains { (running[$0.dir] ?? 0) <= 0 }
            let version = knownVersion ?? (idle ? checker.versionOutput() : nil)
            for job in jobs {
                let identity = reader.identity(forClaudeDir: job.dir, isDefault: job.isDefault, force: true)
                let hasLogin = reader.hasLogin(forClaudeDir: job.dir, isDefault: job.isDefault)
                let mayAsk = OnboardingFolders.mayAskClaude(versionOutput: version, sessionsRunning: running[job.dir] ?? 0)
                let status = mayAsk ? checker.status(environment: job.env) : nil
                let login = OnboardingFolders.login(authLoggedIn: status?.loggedIn, email: identity?.emailAddress,
                                                    hasLogin: hasLogin)
                let dir = job.dir
                DispatchQueue.main.async { self?.setOnboardingFolderLogin(dir, login) }
            }
        }
    }

    /// The shell's CLAUDE_CONFIG_DIR folder, once read (only while the setup is open).
    private func setOnboardingShellFolder(_ folder: OnboardingShellFolder?) {
        guard showsOnboarding, onboardingFlow.shellFolder != folder else { return }
        onboardingFlow.shellFolder = folder
    }

    /// One folder's answer. Dropped when the setup was closed or started again meanwhile (its row is not checking).
    private func setOnboardingFolderLogin(_ dir: String, _ login: OnboardingFolderLogin) {
        guard onboardingFlow.folderLogins[dir] == .checking else { return }
        onboardingFlow.folderLogins[dir] = login
    }

    /// ~/.claude's account name as the setup shows it: what the person typed or picked, else its name now (named from
    /// its login, never "Default").
    var onboardingDefaultName: String {
        onboardingFlow.defaultName ?? mainAccount.map { AccountText.displayName($0) } ?? AccountRules.fallbackDefaultName
    }

    /// A folder's name in the setup: ~/.claude's as typed on the folders step, a "Part of" folder's by its account, any
    /// other by its own label. One lookup, so a typed name shows at once in the bullets, the details and the results.
    func onboardingFolderName(_ dir: String) -> String {
        let key = ProfileDiscovery.matchKey(dir)
        if key == ProfileDiscovery.matchKey(paths.defaultClaudeDir) { return onboardingDefaultName }
        if case .partOf(let owner) = folderRole(dir), owner.isDefault { return onboardingDefaultName }
        // "Part of" picked on the folders step and not applied yet: it is ~/.claude's account already in the words.
        if let folder = onboardingFolders().first(where: { ProfileDiscovery.matchKey($0.dir) == key }),
           folder.isFound, onboardingFolderChoice(folder) == .partOf {
            return onboardingPartOfName(folder)
        }
        return folderDisplayName(dir)
    }

    /// Name chips for ~/.claude's account: Work, Personal, the organisation of its email, its name now. A name another
    /// account has is left out.
    func onboardingDefaultNameChips() -> [String] {
        guard let main = mainAccount else { return [] }
        let email = onboardingFlow.login(for: paths.defaultClaudeDir).email
        return AccountRules.nameSuggestions(email: email, currentLabel: AccountText.displayName(main))
            .filter { !AccountRules.labelIsTaken($0, accounts: config.accounts, exceptId: main.id) }
    }

    /// Applies the found folders' choices on the folders step and the Default account's name (Keel's own list only; no
    /// folder is touched). Runs once the setup moves on to the last screen (Skip, before that, writes nothing), or on
    /// Continue in a run after an update. Only the rows the person saw are applied (`foldersSeen`).
    func applyOnboardingFolderChoices() {
        let before = (accounts: config.accounts, linked: config.linkedFolders)
        if let typed = onboardingFlow.defaultName, let main = mainAccount {
            let clean = AccountRules.cleanLabel(typed)
            if !clean.isEmpty && clean != main.label { _ = renameAccount(main.id, to: clean) }
        }
        for folder in onboardingFolders() where folder.isFound && onboardingFlow.sawFolder(folder.dir) {
            let choice = onboardingFolderChoice(folder)
            // Already so (a link or an Ignore made before, or applied on Continue): nothing to write.
            if choice == claudeFolderChoice(dir: folder.dir) { continue }
            applyClaudeFolderChoice(dir: folder.dir, choice: choice, announce: false)
        }
        if config.accounts != before.accounts || config.linkedFolders != before.linked {
            onboardingFlow.accountsChanged = true
        }
    }

    /// The names the results give the folders that were set up: each folder as the account it belongs to, once (a
    /// "Part of" folder is its account, so one login is never named twice), in the order Keel lists folders.
    func onboardingAccountNames(of folders: Set<String>) -> [String] {
        var names: [String] = []
        for profile in profiles {
            guard folders.contains(ProfileDiscovery.matchKey(profile.dir)) else { continue }
            let name = folderDisplayName(profile.dir)
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// "Try again" on a goal that failed.
    func retryOnboardingGoal(_ goal: OnboardingGoal) {
        applyOnboardingGoals([goal], retry: true)
    }

    // MARK: - The batch

    /// Does the work of the given goals (see the file header for what each one calls). Main thread. The rows on the
    /// last screen say "Setting up..." until the whole batch has come back; then each has its result in
    /// `onboardingFlow.results`. Goals that are not offered (no agent found) are ignored; a goal that is already on
    /// is left alone and reported as such.
    /// - retry: "Try again" on a pause goal whose setting the first attempt already turned on: the pause check is put
    ///   into the files again (the part that failed), instead of reporting "already on".
    func applyOnboardingGoals(_ goals: Set<OnboardingGoal>, retry: Bool = false) {
        dispatchPrecondition(condition: .onQueue(.main))
        let facts = onboardingFacts()
        let plan = OnboardingGoals.plan(goals: goals, facts: facts)
        let chosen = plan.goals
        guard !chosen.isEmpty else { return }
        let run = OnboardingRun()
        onboardingFlow.applying.formUnion(chosen)

        // 1. Keel's own settings, written first so everything after sees them (connectProfile adds the guard
        //    only when `guardWanted`).
        let newLimits = chosen.contains(.limits) && !facts.limitsOn
        let newMemory = chosen.contains(.memory) && !facts.memoryPauseOn
        if newLimits || newMemory {
            settingsError = nil
            updateConfig { config in
                if newLimits {
                    config.sessionLimits.enabled = true
                    config.sessionLimits.applyNearLimitPreset()
                }
                if newMemory {
                    config.pauseOnMemory = .veryTight
                    // The alert follows the pause: only when memory is very tight. An alert the person turned off stays off.
                    if config.warnAt != .off { config.warnAt = .critical }
                }
            }
            if newLimits { trackFeature(.sessionLimits, on: true, source: .onboarding) }
            if newMemory { trackFeature(.memoryPause, on: true, source: .onboarding) }
        }

        let group = DispatchGroup()

        // 2. The pause check into the files that are already connected and every Codex folder (one pass for both goals).
        //    On "Try again" it runs again for a pause goal whose setting is on (the first attempt turned it on).
        let retryLimits = retry && chosen.contains(.limits) && config.sessionLimits.enabled
        let retryMemory = retry && chosen.contains(.memory) && config.pauseOnMemory != .off
        if newLimits || newMemory || retryLimits || retryMemory {
            let blamed = chosen.filter {
                ($0 == .limits && (newLimits || retryLimits)) || ($0 == .memory && (newMemory || retryMemory))
            }
            group.enter()
            reconcileGuards { problem in
                if let problem = problem { run.fail(blamed, subject: nil, cause: problem) }
                group.leave()
            }
        }

        // 3. "Show limits and status" for every Claude Code folder found that does not have it yet.
        let needsHooks = chosen.filter { $0 == .limits || $0 == .needsYou || $0 == .memory }
        let toConnect = plan.connects.isEmpty ? [] : onboardingFoldersToConnect()
        for profile in toConnect {
            group.enter()
            connectProfile(profile, toast: false) { problem in
                if let problem = problem {
                    run.fail(needsHooks, subject: "Claude Code, \(self.folderDisplayName(profile.dir))", cause: problem)
                }
                group.leave()
            }
        }

        // 4. macOS's notification question (it can wait for the person; the panel may close meanwhile, the flow lives here).
        if chosen.contains(.needsYou) {
            group.enter()
            platform.requestNotificationPermission { [weak self] answer in
                run.notifications = answer
                let denied = answer == .denied
                if let self = self, self.notificationsDenied != denied { self.notificationsDenied = denied }
                group.leave()
            }
        }

        // 5. Agent Awake: the same switch as the footer.
        if chosen.contains(.awake) && !facts.awakeOn { setAwake(true, source: .onboarding) }

        // 6. The first worktree scan, in the background (scanWorkspace queues itself on the worktree queue).
        var scanHadFolders = true
        if chosen.contains(.disk) {
            scanHadFolders = !scanRoots.isEmpty
            scanWorkspace(trigger: .auto)
        }

        let hadFolders = scanHadFolders
        let connectsNothing = toConnect.isEmpty
        // The results name the accounts of the folders Keel set up (`onboardingSetUpFolders`), not every folder found.
        let setUpNames = onboardingAccountNames(of: onboardingSetUpFolders())
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            var results: [OnboardingGoalResult] = []
            func context(alreadyOn: Bool) -> OnboardingGoals.ResultContext {
                OnboardingGoals.ResultContext(claudeAccounts: setUpNames, codex: facts.found.codex,
                                              alreadyOn: alreadyOn, batteryFloor: facts.batteryFloor,
                                              scanHadFolders: hadFolders)
            }
            for goal in chosen {
                if let failure = run.failures[goal] {
                    results.append(OnboardingGoals.failure(goal, subject: failure.subject, cause: failure.cause))
                    continue
                }
                switch goal {
                case .limits:
                    results.append(OnboardingGoals.success(.limits,
                                                           context(alreadyOn: !newLimits && !retry && connectsNothing)))
                case .needsYou:
                    if run.notifications == .denied {
                        results.append(OnboardingGoals.notificationsOff())
                    } else {
                        results.append(OnboardingGoals.success(.needsYou, context(alreadyOn: false)))
                    }
                case .memory:
                    results.append(OnboardingGoals.success(.memory,
                                                           context(alreadyOn: !newMemory && !retry && connectsNothing)))
                case .disk:
                    results.append(OnboardingGoals.success(.disk, context(alreadyOn: false)))
                case .awake:
                    results.append(OnboardingGoals.success(.awake, context(alreadyOn: facts.awakeOn)))
                }
            }
            var flow = self.onboardingFlow
            flow.applying.subtract(chosen)
            flow.merge(results)
            self.onboardingFlow = flow
            self.track(.onboardingApplied(results))
            self.refreshSoon()
        }
    }

    // MARK: - Leaving

    /// "Open Keel" (last screen): the switches as the person left them are applied, then the normal panel shows.
    /// - statsOn: the "Share anonymous usage stats" switch (nil in a build without one).
    func finishOnboarding(statsOn: Bool?) {
        let wantsLogin = onboardingFlow.openAtLoginOn(current: config.openAtLogin)
        // Where Open at login cannot work (a disk image, a copy macOS moved) the setup's switch is off and disabled:
        // nothing is changed here either, so the setup never turns on something macOS will refuse, nor turns off a
        // login item another copy of Keel made.
        let loginCanApply = LoginItemText.cannotTurnOn(for: appLocation) == nil
        if loginCanApply && wantsLogin != config.openAtLogin {
            // The answer comes after the setup has closed: a failure is the first toast, never silent. On but still
            // off with no error of its own means this copy cannot open at login from where it is (the place note).
            setLoginItem(wantsLogin, done: { [weak self] result in
                guard let self = self else { return }
                var text = result.error
                if text == nil && wantsLogin && result.status == .off {
                    text = LoginItemText.placeNote(for: self.appLocation)
                }
                if let text = text { self.showToast(text) }
            })
        }
        completeOnboarding(statsOn: statsOn)
    }

    /// Skip or Open Keel: remember it, show the normal panel, then say what migrated (if anything) once.
    /// - statsOn: the "Share anonymous usage stats" switch when Open Keel was pressed; nil for Skip, which leaves
    ///   the consent as it was (undecided stays undecided: the Now tab asks later).
    /// - skippedAtStep: the screen (`OnboardingModel.number`: 1 to 5) Skip was pressed on; nil for Open Keel. Skip
    ///   writes nothing but the list of steps seen: "Skip for now" skips the whole setup, so every step of it counts as
    ///   seen and none comes back as "New in Keel".
    func completeOnboarding(statsOn: Bool? = nil, skippedAtStep: Int? = nil) {
        if hasAnalytics {
            // Recorded before the answer is applied: while undecided it is held, so a yes sends it with the
            // opt-in flush right away and a no drops it with everything else. A run after an update is not the
            // setup's funnel: it sends only the screens it showed.
            if !onboardingFlow.isNewSteps {
                if let step = skippedAtStep {
                    track(.onboardingSkipped(atStep: step))
                } else {
                    track(.onboardingCompleted(statsOptIn: statsOn == true))
                }
            }
            let decided = AnalyticsRules.consentAfterOnboarding(current: config.analyticsConsent, statsOn: statsOn)
            if let decided = decided, decided != config.analyticsConsent {
                setAnalyticsConsent(decided, source: .onboarding)
            }
        }
        markSetupSteps(skippedAtStep == nil ? .passed(onboardingFlow.screen, next: nil) : .skipSetup)
        closeOnboarding()
    }

    /// "Skip for now" (or Esc on screen 1), or "Later" in a run after an update.
    func leaveOnboarding() {
        if onboardingFlow.isNewSteps {
            postponeOnboarding()
        } else {
            completeOnboarding(statsOn: nil, skippedAtStep: OnboardingModel.number(onboardingFlow.screen))
        }
    }

    /// "Later" in a run after an update: the normal panel shows and nothing is marked, so the steps still ahead come back
    /// on the next launch (`setupStepsLater` keeps them away until then). What Continue already confirmed stays.
    func postponeOnboarding() {
        markSetupSteps(.later)
        setupStepsLater = true
        onboardingFlow = OnboardingFlowState()
        showingSettings = false
        showMigrationNoticeIfDue()
    }

    /// The setup is over: the first setup counts as done (`Config.onboardingDone`), the run is dropped and the normal
    /// panel shows, then what migrated (if anything) is said once.
    private func closeOnboarding() {
        if !config.onboardingDone { updateConfig { $0.onboardingDone = true } }
        onboardingFlow = OnboardingFlowState()
        showingSettings = false
        showMigrationNoticeIfDue()
    }

    /// "Run setup again" (Settings > Advanced, and the menu bar icon's right-click menu): every step that applies, the
    /// backup step too. Nothing is ticked, and nothing is applied until the person confirms it (ticks goals and presses
    /// the button, picks a folder's choice, confirms an account's card). Each step it gets past counts as seen.
    func restartOnboarding() {
        analyticsOnboardingStarted = false
        analyticsOnboardingSteps = []
        onboardingStatsOptIn = config.analyticsConsent == true
        // Memory only: `Config.onboardingDone` stays as it is (see `showsOnboarding`).
        onboardingFlow = OnboardingFlowState(isReplay: true)
        showingSettings = false
    }

    /// The quiet notice after a migration from Tend: shown as a toast once the introduction is out of the
    /// way (it is held back while the introduction is the panel's content). The "pending" and "shown"
    /// flags live in UserDefaults (MigrationRules), so a notice that was held back is still due on the
    /// next open, and it is shown exactly once. The Codex line ("run /hooks once") joins it, or comes
    /// alone when the guard in Codex's hooks.json was rewritten after the main notice was shown.
    func showMigrationNoticeIfDue() {
        guard !showsOnboarding else { return }
        let notice = LegacyMigration.takeNotice()
        let retrust = LegacyMigration.takeCodexRetrustNotice()
        if let text = MigrationRules.noticeText(migration: notice, codexRetrust: retrust) { showToast(text) }
    }
}
