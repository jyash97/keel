// AppModel+SessionLimits.swift
// Layer: Features. Session limits: stop an agent before its next step when a usage limit or a
// per-conversation budget is reached, and let the user Resume it. The decisions are KeelCore's
// (SessionLimitRules); this file connects them to the tick, the guard files, the notifications, the
// confirm card and the files of Claude Code and Codex.
//
// How a pause works, end to end:
//   1. Every tick (work queue) builds the inputs (each account's usage windows, each live
//      conversation's cost or tokens), asks SessionLimitRules which targets should be paused, and has
//      GuardFiles write one tiny file per pause (and remove the files of pauses that ended).
//   2. Claude Code and Codex run `keel-guard.sh` before every tool call and every prompt. If a live file
//      names the agent, the script answers "stop" and the agent prints why. Nothing else is touched.
//   3. The main thread shows the pauses on the Now tab (Resume button) and sends one notification per
//      new pause.
//   4. Resume (main -> work queue): the choice is saved, the decision is made again at once and the
//      file is removed, so the next prompt or tool call is allowed again. The agent had already ended its
//      turn, so the user sends it a message to continue (the words say so).
//
// Safety rails, all in one place:
//   - Off by default. Turning it on shows a confirm card: one plain sentence, and a closed "Details" with
//     every file that will be edited.
//   - Guard files are deleted at launch, at quit, when the feature is turned off, and expire by
//     themselves after at most 10 minutes (refreshed while a pause holds), so a crash cannot leave an
//     agent stuck.
//   - Claude Code profiles need "Show limits and status" on first (that is what supplies limits and cost). Codex folders
//     get a hooks.json entry that Codex only runs after the user trusts it with /hooks.
//   - A pause is only made for a folder whose settings file really has the guard (`workGuarded`), and the
//     guard is kept in step with the accounts (`maintainGuards`): added where a new account or paired Codex
//     folder appears, removed where one went away (the folders are remembered in `guardInstalled`).
//
// The same guard hooks also carry "Pause agents when memory is tight" (AppModel+MemoryPause.swift) and "Pause agents
// instead of using credits" (`Config.pauseBeforeCredits`: a window at 100% pauses its account, see
// SessionLimitRules.creditsThreshold), so the hooks are kept in the files while ANY of the three is on (`guardWanted`).
// Turning one off leaves the hooks in place for the others. The credits pause is an ordinary limit pause: the same
// guard files, Resume, expiry, notification and the card's Paused state.
//
// Threading: `limitPauses`, `guardFolders`, `guardBusy`, `limitNotified`, `guardInstalled`,
// `guardReconcileKey` are main thread. The `work*` state (resumes, last inputs, `workGuarded`,
// `workShuttingDown`) and `guardFiles` are work queue only. File edits run on `actionQueue`.
import Foundation
import KeelCore

// MARK: - Values

/// What the decision engine was given at the last tick (kept so Resume can decide again at once).
struct SessionLimitInputs {
    var limits: [AccountLimitInput] = []
    var conversations: [ConversationInput] = []
}

/// One folder in Settings > Pause agents and whether the guard is in its hooks.
struct GuardFolderRow: Equatable, Identifiable {
    enum Tool: Equatable {
        case claude
        case codex
    }

    enum State: Equatable {
        /// The guard hooks are in the file.
        case on
        /// A Claude Code profile that is not Connected: it supplies no limits or cost, so it is not watched.
        case needsConnect
        /// A Codex folder that does not exist (Keel never creates it).
        case missing
        /// Not in the file (yet).
        case off
    }

    var tool: Tool
    var name: String
    var path: String
    var state: State

    var id: String { (tool == .claude ? "claude:" : "codex:") + path }
}

extension AppModel {

    // MARK: - Launch and quit

    /// Called once from `init`: what the user resumed and which pauses were announced.
    func loadSessionLimits() {
        workResumes = sessionLimitStore.loadResumes()
        limitNotified = sessionLimitStore.loadNotified()
        guardInstalled = sessionLimitStore.loadGuarded()
    }

    /// Called from `start()`: every guard file left by an earlier run is deleted before the first tick, so
    /// a crash or a force quit never leaves an agent stopped.
    func startSessionLimits() {
        let files = guardFiles
        workQueue.async { files.removeAll() }
        // Every pause is off but the guard is still remembered in some file: taking it out failed earlier (a read-only
        // file, another copy of Keel holding the edit lock, Keel quit in the middle). Tried again once per launch, so
        // turning everything off really leaves the files without it. A file without the guard is only read.
        if !guardWanted && !guardInstalled.isEmpty { removeGuards() }
    }

    /// Called from `shutdown()` (quit): no pause may outlive Keel. Waits for the work queue (a tick
    /// that is running finishes first) and then switches the feature off for good, so a tick that was
    /// already queued cannot write a file after this.
    func shutdownSessionLimits() {
        let files = guardFiles
        workQueue.sync {
            self.workShuttingDown = true
            files.removeAll()
        }
    }

    // MARK: - Every tick (work queue)

    /// Decides which targets are paused now and brings the guard files in line. Returns the pauses for
    /// the main thread. With the feature off it does nothing (except removing files once, right after it
    /// was turned off).
    /// - codexCredits: Codex's `credits` for the folder of `codexLimits` (nil when unknown): an account that cannot go
    ///   on with credits is not paused before credits.
    /// - moreCodex: other Codex folders' readings (the active account's own folder while `codexLimits` is another
    ///   folder's, see AppModel.tick), each with its own credits. A folder already given is not counted twice.
    func evaluateSessionLimits(claudeLimits: [ProfileLimits], codexLimits: ProfileLimits?,
                               codexCredits: CodexCredits? = nil, moreCodex: [CodexUsageReading] = [],
                               sessions: [AgentSession], config cfg: Config, now: Date) -> [LimitPause] {
        dispatchPrecondition(condition: .onQueue(workQueue))
        if workShuttingDown { return [] }
        let settings = cfg.sessionLimits
        // Off in Settings (near a limit, and pause before credits): no pauses and no guard files. The hooks stay in
        // the settings files (they do nothing without a guard file).
        guard settings.enabled || cfg.pauseBeforeCredits else {
            if workLimitsActive {
                workLimitsActive = false
                // The hooks stay (and so does what is known about them) while a memory pause level is chosen.
                if cfg.pauseOnMemory == .off { workGuarded = [] }
                workLimitInputs = SessionLimitInputs()
                guardFiles.removeEverything()
            }
            return []
        }
        workLimitsActive = true
        var codexReadings: [(limits: ProfileLimits, credits: CodexCredits?)] = []
        if let codex = codexLimits { codexReadings.append((codex, codexCredits)) }
        for reading in moreCodex { codexReadings.append((reading.limits, reading.credits)) }
        let inputs = makeLimitInputs(claudeLimits: claudeLimits, codexReadings: codexReadings,
                                     sessions: sessions, config: cfg)
        workLimitInputs = inputs

        // Forget resumes that no longer matter; save only when the state really changed.
        let pruned = SessionLimitRules.pruned(workResumes, settings: settings, limits: inputs.limits,
                                              conversations: inputs.conversations, now: now)
        if pruned != workResumes {
            workResumes = pruned
            sessionLimitStore.saveResumes(pruned)
        }
        return decideAndSyncPauses(inputs, config: cfg, now: now)
    }

    /// The one decision step the tick and Resume share (work queue): the engine's pauses for these inputs and the
    /// saved resumes, plus a copy for every other guarded folder of the same account (its own folder and the folders
    /// counted as part of it share one limit; a copy is announced once with its original), and the guard files brought
    /// in line. Never another account's folder: each account pauses from its own numbers.
    private func decideAndSyncPauses(_ inputs: SessionLimitInputs, config cfg: Config, now: Date) -> [LimitPause] {
        let decided = SessionLimitRules.evaluate(settings: cfg.sessionLimits, limits: inputs.limits,
                                                 conversations: inputs.conversations, resumes: workResumes, now: now,
                                                 pauseBeforeCredits: cfg.pauseBeforeCredits)
        let groups = FolderRoles.folderGroups(accounts: cfg.accounts, linked: cfg.linkedFolders)
        let pauses = SessionLimitRules.expandingAccountFolders(decided, groups: groups, guarded: workGuarded)
        guardFiles.sync(pauses, now: now)
        return pauses
    }

    /// The readings the engine needs, in its own types. Claude Code: each profile with usage numbers (from
    /// its status line) and each live session with a cost. Codex: each folder whose numbers Keel reads (the one a
    /// session runs in, and the active account's own), with its credits, and each session whose conversation is certain.
    private func makeLimitInputs(claudeLimits: [ProfileLimits],
                                 codexReadings: [(limits: ProfileLimits, credits: CodexCredits?)],
                                 sessions: [AgentSession], config cfg: Config) -> SessionLimitInputs {
        var inputs = SessionLimitInputs()
        let defaultClaude = GuardFileRules.withoutTrailingSlashes(paths.defaultClaudeDir)
        // A name is only spoken when it tells accounts apart.
        let severalProfiles = workProfiles.count > 1
        for limits in claudeLimits {
            var folder = GuardFileRules.withoutTrailingSlashes(limits.profileDir)
            if folder.isEmpty { folder = defaultClaude }
            // Numbers from a profile that has since been disconnected would show a pause nothing enforces.
            let folderKey = ProfileDiscovery.matchKey(folder)
            if let known = workProfiles.first(where: { ProfileDiscovery.matchKey($0.dir) == folderKey }),
               !known.isConnected { continue }
            // Nor is a pause made where the guard is not in the settings file (a failed edit, a folder Keel
            // never asked about): it could not stop anything.
            if !workGuarded.contains(PauseTarget.claudeProfile(folder).id) { continue }
            var label = ""
            if severalProfiles {
                // The folder's account (its own or "part of", `FolderRoles`: the rule AppModel.owningAccount asks, here
                // on this queue's config copy), named by the one rule (`NoticeNames.accountName`): no name for a folder
                // of the only account (its own folder and one that is part of it are one account, decision 2), the
                // account's name with two or more, the folder's own name for a folder no account owns.
                let owner = FolderRoles.role(of: folder, accounts: cfg.accounts, linked: cfg.linkedFolders,
                                             ignored: cfg.ignoredFolders, defaultClaudeDir: paths.defaultClaudeDir).owner
                let profile = workProfiles.first(where: { ProfileDiscovery.matchKey($0.dir) == folderKey })
                label = NoticeNames.accountName(owner: owner, showsAccountUI: cfg.accounts.count > 1, folderName: {
                    profile?.label ?? ProfileDiscovery.defaultLabel(forDir: folder, home: paths.home)
                }) ?? ""
            }
            inputs.limits.append(AccountLimitInput(provider: .claude, folder: folder, label: label,
                                                   fiveHour: limits.fiveHour, weekly: limits.weekly,
                                                   asOf: limits.asOf))
        }
        var codexFolders = Set<String>()
        for (codex, codexCredits) in codexReadings {
            let folder = GuardFileRules.withoutTrailingSlashes(codex.profileDir)
            // One folder is one input, even when two readings name it in two spellings.
            guard codexFolders.insert(AccountRules.codexMatchKey(folder)).inserted else { continue }
            // As for Claude: no pause where the guard is not in the folder's hooks.json.
            if workGuarded.contains(PauseTarget.codexHome(folder).id) {
                var label = ""
                if cfg.accounts.count > 1 {
                    label = AccountRules.account(forCodexHome: folder, accounts: cfg.accounts,
                                                 defaultCodexHome: paths.defaultCodexDir)
                        .map { AccountText.displayName($0) } ?? ""
                }
                inputs.limits.append(AccountLimitInput(provider: .codex, folder: folder, label: label,
                                                       fiveHour: codex.fiveHour, weekly: codex.weekly,
                                                       asOf: codex.asOf, canContinueOnCredits: codexCredits?.canContinue))
            }
        }
        for session in sessions {
            guard let id = session.conversationId, !id.isEmpty, let amount = session.conversationAmount else { continue }
            // Only conversations of a guarded folder: its hook is what would stop them.
            let wanted = SessionLimitRules.targets(for: session, defaultClaudeDir: paths.defaultClaudeDir,
                                                   defaultCodexHome: paths.defaultCodexDir)
            guard let folderTarget = wanted.first, workGuarded.contains(folderTarget.id) else { continue }
            let provider: LimitProvider
            switch session.kind {
            case .claudeCode: provider = .claude
            case .codex: provider = .codex
            case .gemini, .opencode, .mcp, .codexAppServer, .other: continue
            }
            inputs.conversations.append(ConversationInput(provider: provider, sessionId: id,
                                                          label: session.folderName, amount: amount))
        }
        return inputs
    }

    // MARK: - Main thread: showing and announcing

    /// Called from `apply` with the pauses of the tick (or of a Resume): publishes them and announces the
    /// new ones.
    func applySessionLimits(_ pauses: [LimitPause], now: Date) {
        // A tick that started before the switch was turned off can still deliver pauses afterwards.
        let visible = limitPausesWanted ? pauses : []
        if limitPauses != visible { limitPauses = visible }

        let fresh = SessionLimitNotices.fresh(visible, announced: limitNotified)
        if !fresh.isEmpty {
            for pause in fresh {
                track(.sessionPaused(tool: AnalyticsRules.agent(pause.provider),
                                     reason: AnalyticsRules.pauseReason(pause.kind)))
                // Right away (an agent stopped), through the one sending path so it is taken back when the pause ends.
                notice(id: SessionLimitNotices.notificationId(for: pause), title: limitPauseTitle(pause),
                       body: SessionLimitNotices.body(for: pause), category: .limitPause)
            }
            limitNotified = SessionLimitNotices.marking(limitNotified, pauses: fresh, active: visible, now: now)
            sessionLimitStore.saveNotified(limitNotified)
        }
    }

    /// "Claude · Work paused by Keel" / "Keel asked Codex to pause": the pause's notification and the menu bar's tooltip
    /// line. The account is named by the one rule (`claudeAccountName` / `codexAccountLabel`): never with one account,
    /// always for a folder no account owns.
    func limitPauseTitle(_ pause: LimitPause) -> String {
        let name: String?
        switch pause.target {
        case .claudeProfile(let dir): name = claudeAccountName(forFolder: dir)
        case .codexHome(let home): name = codexAccountLabel(forFolder: ProfileDiscovery.normalize(home))
        case .conversation: name = nil
        }
        // `SessionLimitNotices.title` says a name only with `accountCount` > 1; the rule above already decided.
        return SessionLimitNotices.title(for: pause, accountLabel: name, accountCount: name == nil ? 1 : 2)
    }

    /// Keeps the guard in the settings files in step with the accounts while the feature is on. Called from
    /// `apply` on every tick; it does work only when the set of Connected Claude Code profiles or of Codex
    /// folders changed (this includes the first tick after a launch, so a settings file that was rewritten
    /// meanwhile gets the hooks back). Not called on the Resume path.
    func maintainGuards(profiles: [ClaudeProfile]) {
        guard guardWanted, !guardBusy else { return }
        let key = desiredGuardKey(profiles: profiles)
        if key != guardReconcileKey { reconcileGuards() }
    }

    /// What the guard should be in: connected profiles and existing Codex folders.
    private func desiredGuardKey(profiles: [ClaudeProfile]) -> String {
        let claude = profiles.filter { $0.isConnected }.map { GuardFileRules.withoutTrailingSlashes($0.dir) }
        let codex = codexGuardFolders().filter { folderExists($0) }
        // The memory pause option changes what the entries must look like (a long timeout), so it is part of the key.
        let wait = config.pauseOnMemory != .off ? ["w"] : []
        return (claude.sorted().map { "c:" + $0 } + codex.sorted().map { "x:" + $0 } + wait).joined(separator: "|")
    }

    /// The check (the guard hooks) is wanted while the limits switch is on, a memory pause level is chosen, or agents
    /// pause before credits.
    var guardWanted: Bool { config.sessionLimits.enabled || config.pauseOnMemory != .off || config.pauseBeforeCredits }

    /// Limit pauses can exist: near a limit, or pause before credits.
    var limitPausesWanted: Bool { config.sessionLimits.enabled || config.pauseBeforeCredits }

    // MARK: - Resume

    /// The Resume button. The card goes away at once; the choice is saved and the work queue decides again
    /// and removes the file, so the next prompt or tool call is allowed again (the agent already ended its
    /// turn: the user sends it a message to continue).
    func resumeLimitPause(id: String) {
        guard let shown = limitPauses.first(where: { $0.id == id }) else { return }
        // A copy made for another folder of the same account resumes the pause it came from (one limit), and with it
        // every copy of that pause.
        let all = limitPauses
        let pause = SessionLimitRules.resumeSource(for: shown, in: all)
        limitPauses.removeAll { $0.id == id || $0.id == pause.id || $0.sharedFrom == pause.target }
        track(.sessionResumed(tool: AnalyticsRules.agent(pause.provider)))
        let now = Date()
        workQueue.async { [weak self] in
            guard let self = self, !self.workShuttingDown else { return }
            // Another folder of the same account that is over the line on its own is the same limit: it is resumed
            // too (from the work queue's config copy; the next apply redraws the card). Another account is not.
            let cfg = self.workConfig
            let groups = FolderRoles.folderGroups(accounts: cfg.accounts, linked: cfg.linkedFolders)
            for source in SessionLimitRules.resumeSources(for: shown, in: all, groups: groups) {
                self.workResumes = self.workResumes.resuming(source, now: now)
            }
            self.sessionLimitStore.saveResumes(self.workResumes)
            let pauses = self.decideAndSyncPauses(self.workLimitInputs, config: self.workConfig, now: now)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.applySessionLimits(pauses, now: now)
            }
        }
    }

    // MARK: - Settings: the switch and the choices

    /// Settings > Pause agents > Near a limit: Off, At 90% or Custom. Turning it on asks first (the confirm card has every file
    /// under "Details"); turning it off takes the guard out again at once.
    /// - applyingPreset: "At 90%" was chosen while the feature was off: once the card is accepted, the 5-hour
    ///   and weekly triggers are 90 and the budgets are off. Cancel leaves every value as it was.
    /// - applying: more values to set once the card is accepted (the Now tab's pause level and budget menus use
    ///   it, so the one thing the person chose is the only trigger that turns on). Cancel leaves every value as it was.
    func requestSessionLimits(on: Bool, applyingPreset: Bool = false,
                              applying change: ((inout SessionLimitSettings) -> Void)? = nil) {
        guard !guardBusy else { return }
        if on == config.sessionLimits.enabled { return }
        if !on {
            turnOffSessionLimits()
            return
        }
        var details: [String] = [
            "Nothing is sent anywhere.",
            "Before each step the agent checks a small guard. It finishes the step it is on, then stops and says why.",
            "You can Resume from Keel at any time. If Keel is not running, a pause lifts by itself within 10 minutes."
        ]
        details += guardInstallDetails()
        requestConfirm(ConfirmRequest(
            title: "Pause agents near a limit?",
            message: "Keel will add a small check to Claude Code and Codex so it can pause them before their next step.",
            details: ConfirmCard.folded(details),
            confirmLabel: "Turn on",
            onConfirm: { [weak self] in self?.turnOnSessionLimits(applyingPreset: applyingPreset, applying: change) },
            shownEvent: .sessionLimitsCardShown))
    }

    /// The "Details" lines every card that installs the guard shares: the script, each file that is edited, the
    /// backups, the accounts that are not watched, the Codex trust step and the escape hatch.
    func guardInstallDetails() -> [String] {
        let connected = profiles.filter { $0.isConnected }
        let folders = codexGuardFolders()
        var details: [String] = ["Installs the guard script: \(accountDisplayPath(paths.guardScript))"]
        for profile in connected {
            details.append("Claude Code, \(folderDisplayName(profile.dir)): adds two hooks to \(accountDisplayPath(profile.dir))/settings.json. Your other hooks stay.")
        }
        for folder in folders {
            if folderExists(folder) {
                details.append("Codex: adds two hooks to \(accountDisplayPath(folder))/hooks.json (the file is created if it is missing).")
            }
        }
        details.append("Backups are kept next to each file as .keel-backup, or in Keel's folder when the file is reached through a link.")
        // A folder the person chose to Ignore is not listed: Keel leaves it alone on purpose.
        let unconnected = profiles.filter { !$0.isConnected && folderRole($0.dir) != .ignored }
            .map { folderDisplayName($0.dir) }
        if !unconnected.isEmpty {
            details.append("Not watched until you turn on Show limits and status for: \(unconnected.joined(separator: ", ")).")
        }
        if !folders.isEmpty {
            details.append("Codex runs a hook only after you trust it: run /hooks in Codex once.")
        }
        details.append("To skip the guard for one run, start the agent with KEEL_GUARD_OFF=1.")
        return details
    }

    private func turnOnSessionLimits(applyingPreset: Bool, applying change: ((inout SessionLimitSettings) -> Void)?) {
        settingsError = nil
        updateConfig { config in
            config.sessionLimits.enabled = true
            if applyingPreset { config.sessionLimits.applyNearLimitPreset() }
            change?(&config.sessionLimits)
        }
        trackFeature(.sessionLimits, on: true, source: .settings)
        reconcileGuards()
        refreshSoon()
    }

    private func turnOffSessionLimits() {
        settingsError = nil
        updateConfig { $0.sessionLimits.enabled = false }
        trackFeature(.sessionLimits, on: false, source: .settings)
        limitPauses = []
        let files = guardFiles
        // The hooks (and what is known about them) stay while a memory pause level is chosen or agents pause before
        // credits; with the credits pause on, its resumes stay too (the next tick decides again and writes its files).
        let keepGuarded = guardWanted
        let keepResumes = config.pauseBeforeCredits
        workQueue.async { [weak self] in
            files.removeEverything()
            if !keepGuarded { self?.workGuarded = [] }
            if !keepResumes {
                self?.workResumes = ResumeState()
                self?.sessionLimitStore.saveResumes(ResumeState())
            }
        }
        // The hooks also carry the memory pause and the credits pause: they stay while either is on.
        if !guardWanted {
            removeGuards()
        } else {
            refreshGuardStatus()
        }
        refreshSoon()
    }

    // MARK: - Settings: pause before credits

    /// Settings > Pause agents > "Pause agents instead of using credits". On asks first when the guard is not in the
    /// agents' files yet (one sentence, the files under "Details"); while another pause already keeps the guard there
    /// it is on at once. Off is at once; the guard comes out when nothing else needs it.
    func requestPauseBeforeCredits(on: Bool) {
        guard !guardBusy, on != config.pauseBeforeCredits else { return }
        if !on {
            settingsError = nil
            updateConfig { $0.pauseBeforeCredits = false }
            trackFeature(.pauseBeforeCredits, on: false, source: .settings)
            if !limitPausesWanted { limitPauses = [] }
            if !guardWanted { removeGuards() } else { refreshGuardStatus() }
            refreshSoon()
            return
        }
        if guardWanted {
            turnOnPauseBeforeCredits(install: false)
            return
        }
        var details: [String] = [
            "Nothing is sent anywhere.",
            "When the 5-hour or weekly limit is used up, the agent finishes the step it is on, then stops and says why.",
            "Resume in Keel to keep going on credits. If Keel is not running, a pause lifts by itself within 10 minutes."
        ]
        details += guardInstallDetails()
        requestConfirm(ConfirmRequest(
            title: "Pause agents instead of using credits?",
            message: "Keel will add a small check to Claude Code and Codex so it can pause them when a limit is used up.",
            details: ConfirmCard.folded(details),
            confirmLabel: "Turn on",
            onConfirm: { [weak self] in self?.turnOnPauseBeforeCredits(install: true) }))
    }

    private func turnOnPauseBeforeCredits(install: Bool) {
        settingsError = nil
        updateConfig { $0.pauseBeforeCredits = true }
        trackFeature(.pauseBeforeCredits, on: true, source: .settings)
        if install { reconcileGuards() } else { refreshGuardStatus() }
        refreshSoon()
    }

    /// "At 90%" while the feature is already on: 5-hour and weekly at 90, no budgets. The feature stays on.
    func applyNearLimitPreset() {
        updateConfig { $0.sessionLimits.applyNearLimitPreset() }
        refreshSoon()
    }

    /// 5-hour or weekly threshold: 0 = off, else one of 80, 85, 90, 95.
    func setSessionLimitPercent(window: LimitWindowKind, percent: Int) {
        let snapped = SessionLimitSettings.snap(percent, to: SessionLimitSettings.percentChoices)
        updateConfig { config in
            switch window {
            case .fiveHour: config.sessionLimits.fiveHourPercent = snapped
            case .weekly: config.sessionLimits.weeklyPercent = snapped
            }
        }
        refreshSoon()
    }

    /// Claude Code budget in whole dollars (0 = none).
    func setSessionLimitClaudeBudget(_ dollars: Int) {
        let snapped = SessionLimitSettings.snap(dollars, to: SessionLimitSettings.claudeBudgetChoices)
        updateConfig { $0.sessionLimits.claudeBudgetUSD = snapped }
        refreshSoon()
    }

    /// Codex budget in tokens (0 = none).
    func setSessionLimitCodexBudget(_ tokens: Int) {
        let snapped = SessionLimitSettings.snap(tokens, to: SessionLimitSettings.codexBudgetChoices)
        updateConfig { $0.sessionLimits.codexBudgetTokens = snapped }
        refreshSoon()
    }

    // MARK: - The Now tab: pause level and budget on each account

    /// "Pause at ..." on the Now tab. `percent` is 80, 85, 90 or 95 for BOTH windows, nil for "Don't pause".
    /// The settings are global (every account). While the feature is on the values change at once; while it is
    /// off, a level goes through the same confirm card as Settings and, once accepted, is the only trigger that is
    /// on (the budgets are off), so choosing a level never switches a budget on behind the person's back.
    /// "Don't pause" with no budget left switches the whole feature off (the guard comes out of the files again).
    func setPauseAt(_ percent: Int?) {
        let level = percent.map { SessionLimitSettings.snap($0, to: SessionLimitSettings.percentChoices) } ?? 0
        let current = config.sessionLimits
        if level == 0 {
            guard current.enabled else { return }
            if current.claudeBudgetUSD == 0 && current.codexBudgetTokens == 0 {
                requestSessionLimits(on: false)
                return
            }
            updateConfig { $0.sessionLimits.fiveHourPercent = 0; $0.sessionLimits.weeklyPercent = 0 }
            refreshSoon()
            return
        }
        if current.enabled {
            updateConfig { $0.sessionLimits.fiveHourPercent = level; $0.sessionLimits.weeklyPercent = level }
            refreshSoon()
        } else {
            requestSessionLimits(on: true, applying: { settings in
                settings.fiveHourPercent = level
                settings.weeklyPercent = level
                settings.claudeBudgetUSD = 0
                settings.codexBudgetTokens = 0
            })
        }
    }

    /// "Budget ... a chat" on the Now tab: dollars for Claude Code, tokens for Codex; nil or 0 is off. Same rules as
    /// `setPauseAt`: at once while the feature is on, behind the confirm card while it is off (then the budget is
    /// the only trigger that is on), and "Off" with no pause level left switches the feature off.
    func setChatBudget(_ provider: LimitProvider, _ amount: Int?) {
        let choices = provider == .claude ? SessionLimitSettings.claudeBudgetChoices : SessionLimitSettings.codexBudgetChoices
        let value = amount.map { SessionLimitSettings.snap($0, to: choices) } ?? 0
        func assign(_ settings: inout SessionLimitSettings) {
            if provider == .claude { settings.claudeBudgetUSD = value } else { settings.codexBudgetTokens = value }
        }
        let current = config.sessionLimits
        if value == 0 {
            guard current.enabled else { return }
            var next = current
            assign(&next)
            if next.fiveHourPercent == 0 && next.weeklyPercent == 0 && next.claudeBudgetUSD == 0 && next.codexBudgetTokens == 0 {
                requestSessionLimits(on: false)
                return
            }
            updateConfig { assign(&$0.sessionLimits) }
            refreshSoon()
            return
        }
        if current.enabled {
            updateConfig { assign(&$0.sessionLimits) }
            refreshSoon()
        } else {
            requestSessionLimits(on: true, applying: { settings in
                settings.fiveHourPercent = 0
                settings.weeklyPercent = 0
                settings.claudeBudgetUSD = 0
                settings.codexBudgetTokens = 0
                assign(&settings)
            })
        }
    }

    // MARK: - The guard in the files

    /// The Codex folders the guard goes into: every account's Codex folder and `~/.codex` when it exists.
    func codexGuardFolders() -> [String] {
        GuardTargets.codexFolders(accounts: config.accounts, defaultHome: paths.defaultCodexDir,
                                  defaultExists: folderExists(paths.defaultCodexDir))
    }

    /// True when `path` is an existing folder (not a file). Also used by Ask/AppModel+Ask.swift.
    func folderExists(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    /// The id the guard is remembered under, and that `workGuarded` and the pauses use.
    private func claudeGuardId(_ dir: String) -> String {
        PauseTarget.claudeProfile(GuardFileRules.withoutTrailingSlashes(dir)).id
    }

    private func codexGuardId(_ folder: String) -> String {
        PauseTarget.codexHome(GuardFileRules.withoutTrailingSlashes(folder)).id
    }

    /// Brings the settings files in line with the accounts: adds the guard to every Connected Claude Code
    /// profile and every Codex folder that exists (nothing is written to a file that already has it), and
    /// takes it out of the folders Keel added it to earlier that are no longer on that list (an account
    /// removed, a Codex folder unpaired). Runs on `actionQueue`; problems are shown in Settings.
    /// - completion: called on the main thread when it is done: nil when every file went well, else the problems' words
    ///   (the first-launch setup uses it to say what happened).
    func reconcileGuards(completion: ((String?) -> Void)? = nil) {
        let connected = profiles.filter { $0.isConnected }
        let folders = codexGuardFolders().filter { folderExists($0) }
        let wanted = Set(connected.map { claudeGuardId($0.dir) } + folders.map { codexGuardId($0) })
        let before = guardInstalled
        // With "Pause agents when memory is tight" on, the PreToolUse entries get the long timeout the wait needs.
        let allowWait = config.pauseOnMemory != .off
        guardReconcileKey = desiredGuardKey(profiles: profiles)
        guardBusy = true
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            var problems: [String] = []
            var installed = Set<String>()
            for profile in connected {
                let id = self.claudeGuardId(profile.dir)
                do {
                    try self.claude.addGuard(profileDir: profile.dir, allowWait: allowWait)
                    installed.insert(id)
                } catch {
                    problems.append("Claude Code, \(profile.label): \(error.localizedDescription)")
                    if before.contains(id) { installed.insert(id) }     // still has it: clean it up later
                }
            }
            for folder in folders {
                let id = self.codexGuardId(folder)
                do {
                    try self.codexHooks.addGuard(codexHome: folder, allowWait: allowWait)
                    installed.insert(id)
                } catch {
                    problems.append("Codex, \(self.accountDisplayPath(folder)): \(error.localizedDescription)")
                    if before.contains(id) { installed.insert(id) }
                }
            }
            for id in before.subtracting(wanted) {
                if let failure = self.removeGuard(id: id) {
                    problems.append(failure)
                    installed.insert(id)
                }
            }
            DispatchQueue.main.async {
                self.guardBusy = false
                self.guardInstalled = installed
                self.sessionLimitStore.saveGuarded(installed)
                if !problems.isEmpty {
                    self.settingsError = problems.joined(separator: "\n")
                    self.trackError(.sessionLimits, .writeFailed)
                }
                self.refreshGuardStatus()
                completion?(problems.isEmpty ? nil : problems.joined(separator: "\n"))
            }
        }
    }

    /// Takes the guard out of one folder by its id ("claude:<dir>" or "codex:<dir>"). Returns a problem
    /// text, or nil when it worked (or there was nothing to remove). Call on `actionQueue`.
    private func removeGuard(id: String) -> String? {
        do {
            if id.hasPrefix("claude:") {
                try claude.removeGuard(profileDir: String(id.dropFirst("claude:".count)))
            } else if id.hasPrefix("codex:") {
                try codexHooks.removeGuard(codexHome: String(id.dropFirst("codex:".count)))
            }
            return nil
        } catch {
            let path = accountDisplayPath(String(id.drop(while: { $0 != ":" }).dropFirst()))
            return "\(id.hasPrefix("claude:") ? "Claude Code" : "Codex"), \(path): \(error.localizedDescription)"
        }
    }

    /// Takes the guard out of everything Keel added it to (the remembered folders, every profile, every
    /// Codex folder it knows). Visiting a file without the guard changes nothing. Runs on `actionQueue`.
    func removeGuards() {
        var ids = guardInstalled
        for profile in profiles { ids.insert(claudeGuardId(profile.dir)) }
        for folder in codexGuardFolders() { ids.insert(codexGuardId(folder)) }
        guardBusy = true
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            var problems: [String] = []
            var left = Set<String>()
            for id in ids {
                if let failure = self.removeGuard(id: id) {
                    problems.append(failure)
                    left.insert(id)
                }
            }
            DispatchQueue.main.async {
                self.guardBusy = false
                self.guardInstalled = left
                self.sessionLimitStore.saveGuarded(left)
                self.guardReconcileKey = "?"
                if !problems.isEmpty { self.settingsError = problems.joined(separator: "\n") }
                self.refreshGuardStatus()
            }
        }
    }

    /// Reads which profiles and folders have the guard (a few small files), for the list in Settings.
    /// Called when the panel opens and after every change. Does nothing while no pause that needs the guard is on
    /// (`guardWanted`: near a limit, when memory is tight, before credits).
    func refreshGuardStatus() {
        guard guardWanted else {
            if !guardFolders.isEmpty { guardFolders = [] }
            workQueue.async { self.workGuarded = [] }
            return
        }
        let known = profiles
        let folders = codexGuardFolders()
        let accounts = config.accounts
        let linked = config.linkedFolders
        let ignored = config.ignoredFolders
        let defaultClaude = paths.defaultClaudeDir
        let defaultCodex = paths.defaultCodexDir
        actionQueue.async { [weak self] in
            guard let self = self else { return }
            var rows: [GuardFolderRow] = []
            for profile in known {
                let name = FolderRoles.role(of: profile.dir, accounts: accounts, linked: linked, ignored: ignored,
                                            defaultClaudeDir: defaultClaude).owner
                    .map { AccountText.displayName($0) } ?? profile.label
                var state = GuardFolderRow.State.needsConnect
                if profile.isConnected { state = self.claude.hasGuard(profileDir: profile.dir) ? .on : .off }
                rows.append(GuardFolderRow(tool: .claude, name: "Claude Code \u{00B7} \(name)", path: profile.dir, state: state))
            }
            for folder in folders {
                var name = "Codex"
                if accounts.count > 1,
                   let owner = AccountRules.account(forCodexHome: folder, accounts: accounts, defaultCodexHome: defaultCodex) {
                    name += " \u{00B7} \(AccountText.displayName(owner))"
                }
                var state = GuardFolderRow.State.missing
                if self.folderExists(folder) { state = self.codexHooks.hasGuard(codexHome: folder) ? .on : .off }
                rows.append(GuardFolderRow(tool: .codex, name: name, path: folder, state: state))
            }
            // The folders whose settings file really has the guard are the only ones that may be paused.
            let guarded = Set(rows.filter { $0.state == .on }.map { row in
                row.tool == .claude ? self.claudeGuardId(row.path) : self.codexGuardId(row.path)
            })
            self.workQueue.async {
                let changed = self.workGuarded != guarded
                self.workGuarded = guarded
                // A folder that just got (or lost) the guard is decided at once, not at the next timer tick (15 s
                // with the panel closed): after a launch or after turning the feature on, an account that is already
                // over its line is paused before a new session's first prompt can slip through.
                if changed { self.refreshSoon() }
            }
            DispatchQueue.main.async {
                if self.guardFolders != rows { self.guardFolders = rows }
            }
        }
    }
}
