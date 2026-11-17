// AppModel+Onboarding.swift
// Layer: Store (extension of AppModel).
// The first-launch setup's state and intents: whether it is done (Config.onboardingDone), where the person is
// in it (`onboardingFlow`), what Keel found, the plan the ticked goals make, the ONE batch intent that does
// the work (`applyOnboardingGoals`), Skip and Open Keel, and "Play introduction" (Settings > Advanced).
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
                        unconnectedClaude: profiles.filter { !$0.isConnected }.map { $0.label },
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
        let toConnect = plan.connects.isEmpty ? [] : profiles.filter { !$0.isConnected }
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
    func continueOnboardingFromGoals() {
        let plan = onboardingPlan()
        track(.onboardingGoalsChosen(plan.goals))
        if plan.goals.isEmpty {
            onboardingFlow.screen = .done
        } else if OnboardingModel.skipsChangesScreen(editsFiles: plan.editsFiles) {
            onboardingFlow.screen = .done
            applyOnboardingGoals(Set(plan.goals))
        } else {
            onboardingFlow.screen = .changes
        }
    }

    /// "Back" on the consent screen. Nothing was written yet.
    func backOnboardingToGoals() {
        onboardingFlow.screen = .goals
    }

    /// "Turn on" on the consent screen: the person has seen every change, so now they are made.
    func turnOnOnboardingChanges() {
        let plan = onboardingPlan()
        onboardingFlow.screen = .done
        applyOnboardingGoals(Set(plan.goals))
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
        let toConnect = plan.connects.isEmpty ? [] : profiles.filter { !$0.isConnected }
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
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            var results: [OnboardingGoalResult] = []
            func context(alreadyOn: Bool) -> OnboardingGoals.ResultContext {
                OnboardingGoals.ResultContext(claudeAccounts: facts.found.claudeAccounts, codex: facts.found.codex,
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

    // MARK: - Usage stats

    /// macOS was really asked (it had not been asked before) and answered. Sent for the setup's question and for
    /// the first-notification question alike.
    func analyticsNotificationPermission(_ answer: NotificationPermission) {
        track(.notificationPermissionResult(answer == .granted ? .granted : .denied))
    }

    // MARK: - Leaving

    /// "Open Keel" (last screen): the switches as the person left them are applied, then the normal panel shows.
    /// - statsOn: the "Share anonymous usage stats" switch (nil in a build without one).
    func finishOnboarding(statsOn: Bool?) {
        let wantsLogin = onboardingFlow.openAtLoginOn(current: config.openAtLogin)
        if wantsLogin != config.openAtLogin { setLoginItem(wantsLogin) }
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
