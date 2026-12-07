// AppModel+Onboarding.swift
// Layer: Store (extension of AppModel).
// The first-launch setup's state and intents: whether it is done (Config.onboardingDone), where the person is
// in it (`onboardingFlow`), what Keel found, the plan the ticked goals make, the ONE batch intent that does
// the work (`applyOnboardingGoals`), Skip and Open Keel, and "Play introduction" (Settings > Advanced).
//
// The folders step (only when Keel found Claude folders besides ~/.claude): one row per folder with who it is
// signed in to (checked off the main thread; the row says "Checking..." meanwhile and the step never waits), its
// running sessions and a choice (Separate account, Part of <~/.claude's account>, Ignore; see KeelCore
// OnboardingFolders). The choices and ~/.claude's account name are applied when the setup moves on to the last screen
// (`applyOnboardingFolderChoices`, through `applyClaudeFolderChoice`), so Skip still writes nothing. An ignored
// folder gets no "Show limits and status".
//
// The backup step ("Back up your settings first", always, after screen 1 and the folders step): "Back up now" runs the
// same `backUpNow` as Settings > Backups, off the main thread on the backup queue, for the folders its list names
// (`onboardingBackupFolders`), and the result shows on the step. Skip goes on without one. Neither writes anything
// outside Keel's Backups folder, and the consent screen comes after it, so the backup is made before any change.
//
// The folders review (`onboardingFlow.isReview`): one time, for people upgrading from Keel 1.0.0, which made every
// Claude folder an account. When two accounts are signed in to one Claude login, the panel shows the folders step
// alone: ~/.claude's name, and "Count <account> as part of <account>" for each account on a shared login (a confirm
// card each; only Keel's list changes), then Done. `Config.foldersReviewed` remembers it was shown.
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
    /// True while the setup is the panel's content: the first time (until Skip or Open Keel), or a replay from
    /// Settings. A replay is kept in memory only (`onboardingFlow.isReplay`), so quitting Keel during one opens the
    /// normal panel next time, not a first-run setup with its defaults ticked and Open at login on.
    var showsOnboarding: Bool { !config.onboardingDone || onboardingFlow.isReplay || onboardingFlow.isReview }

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

    /// The primary button of screen 1. The ticks are recorded (their ids only), then the backup step comes (with
    /// Claude folders to ask about, the folders step first: `continueOnboardingFromFolders` goes on to it). After the
    /// backup step (`continueOnboardingPastBackup`): nothing ticked goes to the last screen; goals that edit a file go
    /// to the consent screen; anything else is done at once, because pressing "Set up N things" is the confirmation of
    /// a change to Keel's own settings.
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
        onboardingFlow.screen = .backup
    }

    /// "Continue" on the folders step: on to the backup step. The rows on screen now are the ones the person saw
    /// (`foldersSeen`); a folder found later is left alone.
    func continueOnboardingFromFolders() {
        onboardingFlow.foldersSeen = Set(onboardingFolders().filter { $0.hasChoice }
            .map { ProfileDiscovery.matchKey($0.dir) })
        onboardingFlow.screen = .backup
    }

    /// "Continue" (after the backup) or "Skip" (without one) on the backup step: on to the consent screen, or straight
    /// to the last one (see `continueOnboardingFromGoals`). Skip does not wait for a backup still running: its result
    /// lands on the step if the person comes back to it, and Keel backs up by itself before its first change to a file.
    func continueOnboardingFromBackup() {
        continueOnboardingPastBackup()
    }

    /// What screen 1's button did before the folders and backup steps existed. The plan is made after the folder
    /// choices, so an ignored folder is not connected and the consent screen is skipped when nothing is left that edits
    /// a file.
    private func continueOnboardingPastBackup() {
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

    /// "Back" on the consent screen (to the folders step when it was shown, past the backup step:
    /// `OnboardingModel.screen(before:foldersShown:)`) or on the folders step. Nothing was written yet (a backup made on
    /// the way is only in Keel's Backups folder).
    func backOnboardingToGoals() {
        onboardingFlow.screen = OnboardingModel.screen(before: onboardingFlow.screen,
                                                       foldersShown: onboardingFlow.foldersShown)
    }

    /// "Turn on" on the consent screen: the person has seen every change, so now they are made. The folder choices
    /// go first, so the accounts exist when the results name them.
    func turnOnOnboardingChanges() {
        let plan = onboardingPlan()
        applyOnboardingFolderChoices()
        onboardingFlow.screen = .done
        applyOnboardingGoals(Set(plan.goals))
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
        var list = [OnboardingFolder(dir: defaultDir, label: onboardingDefaultName, isDefault: true,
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
        let linked = claudeFolderChoice(dir: folder.dir) == .partOf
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
        let folders = onboardingFolders().filter { folder in
            if !folder.hasChoice { return true }
            return onboardingFlow.sawFolder(folder.dir) && onboardingFolderChoice(folder) != .ignore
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
           folder.hasChoice, onboardingFolderChoice(folder) == .partOf {
            return onboardingDefaultName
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

    /// Applies the folders step and the Default account's name (Keel's own list only; no folder is touched). Runs
    /// once the setup moves on to the last screen: Skip, before that, writes nothing.
    /// Only the rows the person saw are applied (`foldersSeen`).
    func applyOnboardingFolderChoices() {
        let before = (accounts: config.accounts, linked: config.linkedFolders)
        if let typed = onboardingFlow.defaultName, let main = mainAccount {
            let clean = AccountRules.cleanLabel(typed)
            if !clean.isEmpty && clean != main.label { _ = renameAccount(main.id, to: clean) }
        }
        for folder in onboardingFolders() where folder.hasChoice && onboardingFlow.sawFolder(folder.dir) {
            applyClaudeFolderChoice(dir: folder.dir, choice: onboardingFolderChoice(folder), announce: false)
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
    ///   writes nothing.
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
        updateConfig { c in
            c.onboardingDone = true
            // The setup is this version's folders review (its folders step asked about every folder).
            c.foldersReviewed = true
        }
        onboardingFlow = OnboardingFlowState()
        showingSettings = false
        showMigrationNoticeIfDue()
    }

    /// Settings > Advanced > "Play introduction": the screens again (the backup step too). Only the screens: nothing is
    /// ticked, and nothing is applied until the person ticks goals and presses the button themselves.
    func restartOnboarding() {
        analyticsOnboardingStarted = false
        analyticsOnboardingSteps = []
        onboardingStatsOptIn = config.analyticsConsent == true
        // Memory only: `Config.onboardingDone` stays true (see `showsOnboarding`).
        onboardingFlow = OnboardingFlowState(isReplay: true)
        showingSettings = false
    }

    // MARK: - The one-time folders review (upgrades from Keel 1.0.0)

    /// Starts the review once Keel knows which accounts share a login (`accountIdentitiesLoaded`): only after the setup
    /// was done on an older Keel, never twice (`Config.foldersReviewed`), and never with the panel open (it would replace
    /// what the person is looking at; it shows on the next open). With nothing to review it is marked done at once.
    func startFoldersReviewIfDue() {
        guard config.onboardingDone, !config.foldersReviewed, accountIdentitiesLoaded,
              !onboardingFlow.isReview, !onboardingFlow.isReplay else { return }
        let merges = partOfSuggestions()
        if merges.isEmpty {
            updateConfig { $0.foldersReviewed = true }
            return
        }
        guard !panelOpen else { return }
        var flow = OnboardingFlowState(isReview: true)
        // The rows of the review: the accounts on a shared login now (counting one as part of another keeps its row,
        // which then says so).
        flow.foldersSeen = Set(merges.map { ProfileDiscovery.matchKey($0.account.claudeDir) })
        onboardingFlow = flow
    }

    /// The review's rows (the folders captured when it started), sorted so a row stays in place when its account is
    /// counted as part of another. From the config, not the discovered profiles, so the rows are there at launch too.
    func onboardingReviewFolders() -> [String] {
        let dirs = config.accounts.map { ProfileDiscovery.normalize($0.claudeDir) }
            + config.linkedFolders.keys.map { ProfileDiscovery.normalize($0) }
        var keys = Set<String>()
        return dirs.filter { onboardingFlow.sawFolder($0) && keys.insert(ProfileDiscovery.matchKey($0)).inserted }.sorted()
    }

    /// Done on the review (Esc does nothing there, see StatusItemController): ~/.claude's typed name is applied, the review is never shown again, and
    /// the normal panel shows. Anything not counted as part stays as it is.
    func finishFoldersReview() {
        if let typed = onboardingFlow.defaultName, let main = mainAccount {
            let clean = AccountRules.cleanLabel(typed)
            if !clean.isEmpty && clean != main.label { _ = renameAccount(main.id, to: clean) }
        }
        updateConfig { $0.foldersReviewed = true }
        onboardingFlow = OnboardingFlowState()
        showMigrationNoticeIfDue()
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
