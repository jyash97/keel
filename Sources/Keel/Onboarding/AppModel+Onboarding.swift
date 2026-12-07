// AppModel+Onboarding.swift
// Layer: Store (extension of AppModel).
// The first-launch setup's state and intents: whether it is done (Config.onboardingDone), where the person is
// in it (`onboardingFlow`), what Keel found, the plan the ticked goals make, the ONE batch intent that does
// the work (`applyOnboardingGoals`), Skip and Open Keel, and "Play introduction" (Settings > Advanced).
//
// The folders step (only when Keel found Claude folders besides ~/.claude): one row per folder with who it is
// signed in to (checked off the main thread; the row says "Checking..." meanwhile and the step never waits), its
// running sessions and a choice (Separate account, Same as Default, Ignore; see KeelCore OnboardingFolders). The
// choices and the Default account's name are applied when the setup moves on to the last screen
// (`applyOnboardingFolderChoices`, through `applyClaudeFolderChoice`), so Skip still writes nothing. An ignored
// folder gets no "Show limits and status".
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
    /// True while the setup is the panel's content.
    var showsOnboarding: Bool { !config.onboardingDone }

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
        return OnboardingFound(claudeAccounts: profiles.map { $0.label }, codex: codex, agentsRunning: running)
    }

    func onboardingFacts() -> OnboardingFacts {
        OnboardingFacts(found: onboardingFound(),
                        unconnectedClaude: onboardingFoldersToConnect().map { $0.label },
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
            groups.append(OnboardingDetailGroup(title: "Show limits and status \u{00B7} \(profile.label)", lines: lines))
        }
        if plan.installsGuard {
            var lines = guardInstallDetails().filter { !$0.hasPrefix("Not watched until") }
            let extra = toConnect.map {
                "Claude Code, \($0.label): adds two hooks to \(accountDisplayPath($0.dir))/settings.json. Your other hooks stay."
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

    /// The primary button of screen 1. The ticks are recorded (their ids only), then: nothing ticked goes to the
    /// last screen; goals that edit a file go to the consent screen; anything else is done at once, because
    /// pressing "Set up N things" is the confirmation of a change to Keel's own settings.
    /// With Claude folders to ask about, the folders step comes first (`continueOnboardingFromFolders` goes on).
    func continueOnboardingFromGoals() {
        let plan = onboardingPlan()
        track(.onboardingGoalsChosen(plan.goals))
        if showsOnboardingFolderStep {
            var flow = onboardingFlow
            flow.screen = .folders
            flow.foldersShown = true
            onboardingFlow = flow
            checkOnboardingFolders()
            return
        }
        continueOnboardingPastFolders()
    }

    /// "Continue" on the folders step: on to the consent screen, or straight to the last one (see above).
    func continueOnboardingFromFolders() {
        continueOnboardingPastFolders()
    }

    /// What screen 1's button did before the folders step existed. The plan is made after the folder choices, so an
    /// ignored folder is not connected and the consent screen is skipped when nothing is left that edits a file.
    private func continueOnboardingPastFolders() {
        let plan = onboardingPlan()
        if plan.goals.isEmpty {
            applyOnboardingFolderChoices()
            onboardingFlow.screen = .done
        } else if OnboardingModel.skipsChangesScreen(editsFiles: plan.editsFiles) {
            applyOnboardingFolderChoices()
            onboardingFlow.screen = .done
            applyOnboardingGoals(Set(plan.goals))
        } else {
            onboardingFlow.screen = .changes
        }
    }

    /// "Back" on the consent screen (to the folders step when it was shown) or on the folders step. Nothing was
    /// written yet.
    func backOnboardingToGoals() {
        onboardingFlow.screen = onboardingFlow.screen == .changes && onboardingFlow.foldersShown ? .folders : .goals
    }

    /// "Turn on" on the consent screen: the person has seen every change, so now they are made. The folder choices
    /// go first, so the accounts exist when the results name them.
    func turnOnOnboardingChanges() {
        let plan = onboardingPlan()
        applyOnboardingFolderChoices()
        onboardingFlow.screen = .done
        applyOnboardingGoals(Set(plan.goals))
    }

    // MARK: - The folders step

    /// One row per Claude folder: ~/.claude first (always the Default account, even before Claude Code made the
    /// folder), then every other folder Keel found, with its running Claude Code sessions.
    func onboardingFolders() -> [OnboardingFolder] {
        let defaultDir = paths.defaultClaudeDir
        let defaultKey = ProfileDiscovery.matchKey(defaultDir)
        var running: [String: Int] = [:]
        for session in sessions where session.kind == .claudeCode {
            let dir = (session.configDir ?? "").isEmpty ? defaultDir : (session.configDir ?? defaultDir)
            running[ProfileDiscovery.matchKey(dir), default: 0] += 1
        }
        let accountKeys = Set(config.accounts.map { ProfileDiscovery.matchKey($0.claudeDir) })
        var list = [OnboardingFolder(dir: defaultDir, label: linkTargetAccount?.label ?? "Default", isDefault: true,
                                     isAccount: true, sessions: running[defaultKey] ?? 0)]
        for profile in profiles {
            let key = ProfileDiscovery.matchKey(profile.dir)
            if key == defaultKey { continue }
            list.append(OnboardingFolder(dir: profile.dir, label: profile.label, isDefault: false,
                                         isAccount: accountKeys.contains(key), sessions: running[key] ?? 0))
        }
        return list
    }

    /// True while some folder besides ~/.claude is not an account yet (`OnboardingFolders.showsStep`).
    var showsOnboardingFolderStep: Bool { OnboardingFolders.showsStep(onboardingFolders()) }

    /// The eyebrows count the folders step once it was shown, or while it is still ahead (screen 1).
    var onboardingCountsFolders: Bool {
        onboardingFlow.foldersShown || (onboardingFlow.screen == .goals && showsOnboardingFolderStep)
    }

    /// The choice of one row now: picked by the person, else the default for what Keel knows about its login.
    func onboardingFolderChoice(_ folder: OnboardingFolder) -> ClaudeFolderChoice {
        if folder.isAccount { return .separate }
        let linked = claudeFolderChoice(dir: folder.dir) == .sameAsDefault
        return onboardingFlow.folderChoice(folder, defaultDir: paths.defaultClaudeDir, linked: linked)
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
    /// and the folders the person saw on the folders step with "Separate account" or "Same as" chosen. Never an
    /// ignored folder, and never one the person did not see: a folder found after the step, or a hand-made copy such
    /// as ~/.claude-backup (it starts as Ignore), never gets Keel's status line and hooks written into it.
    func onboardingSetUpFolders() -> Set<String> {
        let shown = onboardingFlow.foldersShown
        let folders = onboardingFolders().filter { folder in
            if !folder.hasChoice { return true }
            return shown && onboardingFolderChoice(folder) != .ignore
        }
        return Set(folders.map { ProfileDiscovery.matchKey($0.dir) })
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
        let main = linkTargetAccount
        let jobs = todo.map { (folder: OnboardingFolder) -> (dir: String, isDefault: Bool, env: AccountEnvironment) in
            if folder.isDefault {
                let env = main.map { AccountRules.environment(for: $0, home: home, keepDefaultConfigDir: keep) }
                    ?? AccountEnvironment(claudeConfigDir: nil, codexHome: nil, label: folder.label)
                return (dir: folder.dir, isDefault: true, env: env)
            }
            return (dir: folder.dir, isDefault: false,
                    env: AccountEnvironment(claudeConfigDir: folder.dir, codexHome: nil, label: folder.label))
        }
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
            for job in jobs {
                let identity = reader.identity(forClaudeDir: job.dir, isDefault: job.isDefault, force: true)
                let hasLogin = reader.hasLogin(forClaudeDir: job.dir, isDefault: job.isDefault)
                let status = checker.status(environment: job.env)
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

    /// The Default account's name as the setup shows it: what the person typed or picked, else its name now.
    var onboardingDefaultName: String {
        onboardingFlow.defaultName ?? linkTargetAccount?.label ?? "Default"
    }

    /// Name chips for the Default account: Work, Personal, the organisation of its email, its name now. A name another
    /// account has is left out.
    func onboardingDefaultNameChips() -> [String] {
        guard let main = linkTargetAccount else { return [] }
        let email = onboardingFlow.login(for: paths.defaultClaudeDir).email
        return AccountRules.nameSuggestions(email: email, currentLabel: main.label)
            .filter { !AccountRules.labelIsTaken($0, accounts: config.accounts, exceptId: main.id) }
    }

    /// Applies the folders step and the Default account's name (Keel's own list only; no folder is touched). Runs
    /// once the setup moves on to the last screen: Skip, before that, writes nothing.
    func applyOnboardingFolderChoices() {
        if let typed = onboardingFlow.defaultName, let main = linkTargetAccount {
            let clean = AccountRules.cleanLabel(typed)
            if !clean.isEmpty && clean != main.label { _ = renameAccount(main.id, to: clean) }
        }
        guard onboardingFlow.foldersShown else { return }
        for folder in onboardingFolders() where folder.hasChoice {
            applyClaudeFolderChoice(dir: folder.dir, choice: onboardingFolderChoice(folder), announce: false)
        }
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
                if let problem = problem { run.fail(needsHooks, subject: "Claude Code, \(profile.label)", cause: problem) }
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
        // The results name the folders Keel set up (`onboardingSetUpFolders`), not every one found.
        let setUp = onboardingSetUpFolders()
        let setUpNames = profiles.filter { setUp.contains(ProfileDiscovery.matchKey($0.dir)) }.map { $0.label }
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
        if wantsLogin != config.openAtLogin {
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
    /// - skippedAtStep: the screen (1 to 3) Skip was pressed on; nil for Open Keel. Skip writes nothing.
    func completeOnboarding(statsOn: Bool? = nil, skippedAtStep: Int? = nil) {
        if hasAnalytics {
            // Recorded before the answer is applied: while undecided it is held, so a yes sends it with the
            // opt-in flush right away and a no drops it with everything else.
            if let step = skippedAtStep {
                track(.onboardingSkipped(atStep: step))
            } else {
                track(.onboardingCompleted(statsOptIn: statsOn == true))
            }
            let decided = AnalyticsRules.consentAfterOnboarding(current: config.analyticsConsent, statsOn: statsOn)
            if let decided = decided, decided != config.analyticsConsent {
                setAnalyticsConsent(decided, source: .onboarding)
            }
        }
        updateConfig { $0.onboardingDone = true }
        onboardingFlow = OnboardingFlowState()
        showingSettings = false
        showMigrationNoticeIfDue()
    }

    /// Settings > Advanced > "Play introduction": the three screens again. Only the screens: nothing is ticked, and
    /// nothing is applied until the person ticks goals and presses the button themselves.
    func restartOnboarding() {
        analyticsOnboardingStarted = false
        analyticsOnboardingSteps = []
        onboardingStatsOptIn = config.analyticsConsent == true
        onboardingFlow = OnboardingFlowState(isReplay: true)
        updateConfig { $0.onboardingDone = false }
        showingSettings = false
    }

    /// The quiet notice after a migration from Tend: shown as a toast once the introduction is out of the
    /// way (it is held back while the introduction is the panel's content). The "pending" and "shown"
    /// flags live in UserDefaults (MigrationRules), so a notice that was held back is still due on the
    /// next open, and it is shown exactly once. The Codex line ("run /hooks once") joins it, or comes
    /// alone when the guard in Codex's hooks.json was rewritten after the main notice was shown.
    func showMigrationNoticeIfDue() {
        guard config.onboardingDone else { return }
        let notice = LegacyMigration.takeNotice()
        let retrust = LegacyMigration.takeCodexRetrustNotice()
        if let text = MigrationRules.noticeText(migration: notice, codexRetrust: retrust) { showToast(text) }
    }
}
