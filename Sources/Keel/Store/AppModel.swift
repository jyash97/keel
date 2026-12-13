// AppModel.swift
// Layer: Features (the root view model; think "the store").
// Owns the services, the sampling timer and all shared state. Views never see services; they read
// @Published properties (through the per-screen view models) and call intent methods.
//
// Threading rules (important):
//  - @Published state is only touched on the MAIN thread.
//  - Services run on private serial queues (`workQueue`, `worktreeQueue`, ...). Properties named
//    work* are only touched on workQueue.
//  - Background results come back with DispatchQueue.main.async.
//
// This file: state + the sampling tick. Other files extend AppModel (paths under Sources/Keel/):
//   Store/AppModel+Actions.swift        confirm step, Jump, where a banner click leads
//   Store/AppModel+MenuBar.swift        the menu bar item (updateMenuBar) and the memory pressure notification
//   Store/AppModel+Notifications.swift  "needs you", "finished", idle and leak notifications
//   Store/AppModel+Migration.swift      the rest of the Tend -> Keel migration and the old Tend app
//   Panel/AppModel+Header.swift         strings for the panel header; back to Now after a long absence
//   Settings/AppModel+Settings.swift    Settings intents
//   Settings/AppModel+LoginItem.swift   Open at login
//   Awake/AppModel+Awake.swift          Agent Awake
//   Awake/AppModel+LidMode.swift        Agent Awake with the lid closed (asks for the admin password)
//   Awake/AppModel+LidCheck.swift       the lid check: did the Mac stay awake while the lid was closed?
//   Sessions/AppModel+Codex.swift       what a Codex session is doing, from its rollout log
//   Sessions/AppModel+Details.swift     session name (terminal tab title), git branch, model
//   Sessions/AppModel+Subagents.swift   subagents that may be stuck: the rules, the Now-tab line, the notification
//   Memory/AppModel+Docker.swift        Docker readings and stopping a container
//   Memory/AppModel+Stop.swift          stopping processes, Force quit
//   Memory/AppModel+LeftBehind.swift    editor chats Cursor or VS Code left behind (judged in the tick)
//   Workspace/AppModel+Workspace.swift  worktree scans and cleanup (+FolderAccess: folders macOS blocks)
//   SessionLimits/AppModel+SessionLimits.swift  pausing agents near a limit (guard files)
//   SessionLimits/AppModel+MemoryPause.swift    holding working agents while memory is tight (the memory guard file)
//   SessionLimits/AppModel+Freeze.swift         freezing the commands agents started (opt-in, under the memory pause)
//   Ask/AppModel+Ask.swift              answering permission prompts from Keel (opt-in; AskRuntime holds the folder watcher)
//   Usage/AppModel+Resets.swift         silent usage-limit reset detection (Codex and Claude)
//   Usage/AppModel+UsageHistory.swift   the daily usage history and the chart models
//   Usage/AppModel+Spend.swift          usage credits past a limit (plan lines, notices) and sessions using tokens fast
//   Library/AppModel+Library.swift      the Skills tab (+GlobalSkills: skills linked for every tool)
//   Updates/AppModel+Updates.swift      the once-a-day "a new version is out" notice
//   Updates/AppModel+UpdateInstall.swift "Update now": Keel replaces itself with the newer version and restarts
//   Onboarding/AppModel+Onboarding.swift  the first-launch setup
//   Analytics/AppModel+Analytics.swift  opt-in anonymous usage stats: `track(_:)` is the one entry point
//   Accounts/AppModel+Accounts.swift (+AccountSwitching, +AddAccount, +ShellHook, +AccountDetails, +AccountLogin)
//                                       accounts: switching, the shell hook, editors, terminals, logins
import Foundation
import Combine
import KeelCore

final class AppModel: ObservableObject {

    // MARK: - Published state (main thread)

    @Published var memory = MemorySnapshot.empty
    @Published var report = ProcessReport.empty
    @Published var sessions: [AgentSession] = []
    @Published var leakAlerts: [LeakAlert] = []
    @Published var claudeLimits: [ProfileLimits] = []
    @Published var codexLimits: ProfileLimits? = nil
    /// The ACTIVE account's own Codex numbers while `codexLimits` holds another folder's (a session runs under another
    /// account, or under a CODEX_HOME no account owns). nil with one account, when `codexLimits` already is the active
    /// account's folder, or when the active account shares another account's Codex folder (no sign-in of its own).
    /// The Now tab shows it through `activeCodexProvider` (Usage/UsageProviders.swift). Main thread.
    @Published var activeCodexLimits: ProfileLimits? = nil
    /// The usage-limit resets Keel noticed, newest first, at most 20 (see Usage/AppModel+Resets.swift).
    @Published var recentResets: [LimitResetEvent] = []
    /// The daily usage history: points of each account's weekly limit used per day, numbers only (see
    /// Usage/AppModel+UsageHistory.swift). The two vars are its save bookkeeping. Main thread only.
    @Published var usageHistory = UsageHistory()
    var usageHistoryDirty = false
    var usageHistorySavedAt: Date?
    /// Usage credits (see Usage/AppModel+Spend.swift): each account's verdict (on its plan, near a limit, on credits,
    /// stopped), keyed like the usage history (`UsageHistoryRules.accountKey`). Main thread.
    @Published var planStates: [String: PlanState] = [:]
    /// Sessions using the 5-hour limit fast, keyed by conversation id (Claude session id, Codex thread id). Main thread.
    @Published var burnFlags: [String: BurnFlag] = [:]
    /// The kept credits state (`spendState.v1`) and its save bookkeeping; the burn history (memory only) and the red
    /// burn notices already sent (`burnAnnounced.v1`, saved). Main thread.
    var spendBook = SpendBook()
    var spendDirty = false
    var spendSavedAt: Date?
    var burnBook = BurnBook()
    var burnAnnounced: [String: Date] = [:]
    /// Account keys seen with a 5-hour or weekly window during this run (with the usage history: "has plan limits").
    var spendKeysWithWindows = Set<String>()
    /// True once `accountIdentities` has been read at least once (AppModel+AccountDetails). The setup steps that are new
    /// after an update wait for it (the folders step ticks "Part of" from the logins). Usage, limits and pauses never
    /// do: they are keyed by each account's own folders, not by its login. Main thread.
    var accountIdentitiesLoaded = false
    @Published var profiles: [ClaudeProfile] = []
    /// Claude folders whose limits can't arrive because Keel's status line does not run there, and why (keyed by
    /// `ProfileDiscovery.matchKey`; see Now/AppModel+StatusLineCheck.swift). Main thread.
    @Published var statusLineProblems: [String: StatusLineProblem] = [:]
    @Published var config: Config
    /// Session limits: the pauses that hold right now (see SessionLimits/AppModel+SessionLimits.swift).
    /// Empty while the feature is off. The Now tab shows them with a Resume button each.
    @Published var limitPauses: [LimitPause] = []
    /// "Pause agents when memory is tight": non-nil while Keel holds the working agents (see
    /// SessionLimits/AppModel+MemoryPause.swift). The Now tab shows it with a Resume now button.
    @Published var memoryPause: MemoryPauseStatus? = nil
    /// The running subagents of each session (key `SessionActivity.key`), with their verdicts. Empty when none
    /// (see Sessions/AppModel+Subagents.swift). Main thread.
    @Published var subagents: [String: [SubagentReport]] = [:]
    /// Which stuck episodes were announced already (one notification each). Main thread only.
    var subagentEpisodes = SubagentEpisodes()
    /// When the last "Agents paused" notification went out (main queue), so a hold that comes and goes does not
    /// send one every minute. See `notifyMemoryPause`.
    var lastMemoryPauseNotice: Date?
    /// "Also freeze running commands": how many commands are frozen right now (see
    /// SessionLimits/AppModel+Freeze.swift). 0 when nothing is. The Now tab's "Agents paused" block says so.
    @Published var frozenCommandCount = 0
    /// Settings > Session limits: each Claude profile and Codex folder, and whether the guard is in it.
    @Published var guardFolders: [GuardFolderRow] = []
    /// True while the guard is being added to or removed from the files (Settings shows "Working...").
    @Published var guardBusy = false

    // Updates (see Updates/AppModel+Updates.swift). Main thread only.
    /// The newer version the update check found, nil when there is none (or checks are off).
    @Published var availableUpdate: UpdateInfo? = nil
    /// What the last "Check now" found, shown under the button.
    @Published var updateCheckStatus: UpdateCheckStatus = .idle
    /// Where "Update now" is (Updates/AppModel+UpdateInstall.swift).
    @Published var updateInstallState: UpdateInstallState = .idle
    /// This copy's Team ID, read once: nil when it is ad hoc signed, and then only Download is offered.
    let updateTeamID: String? = UpdateInstaller.runningTeamID()

    // Usage stats (see Analytics/AppModel+Analytics.swift). Main thread only.
    /// The switch on the last introduction step. Starts from the saved consent; Start applies it.
    @Published var onboardingStatsOptIn = false
    /// The first-launch setup: which screen, what is ticked, what came back (see Onboarding/AppModel+Onboarding.swift).
    /// Kept here, not in the views, because the panel's views are discarded whenever the panel closes.
    @Published var onboardingFlow = OnboardingFlowState()
    /// "Later" was pressed on the setup steps that are new after an update: they are not shown again until Keel is
    /// launched next time (memory only, so a relaunch brings them back; see `startNewSetupStepsIfDue`).
    var setupStepsLater = false

    @Published var awake = AwakeDecision(hold: false, line: AwakeRules.offLine)
    @Published var awakeEnabled = false
    /// Set when the Mac woke after sleeping while Agent Awake was on and a session was working (see
    /// AppModel+Awake.swift). The Now tab shows it as a card until it is dismissed. Main thread only.
    @Published var sleepNotice: SleepInterruptedNotice? = nil
    /// Lid-closed mode: where it is (off, waiting, asking for the password, active, restoring). See
    /// AppModel+LidMode.swift. Main thread only.
    @Published var lidMode = LidModeState.off
    /// True when `pmset` says sleep is turned off and no Keel watchdog manages it (the warning card).
    @Published var lidLeftover = false
    /// True when a Keel run was left unfinished (a crash, a restart, a killed watchdog) and sleep is
    /// still off: the card cannot be dismissed. False for sleep that someone else turned off.
    @Published var lidLeftoverFirm = false
    /// True while the "Restore normal sleep" admin prompt is open.
    @Published var lidRestoreBusy = false
    /// The lid check that just finished and has not been dismissed (the "Lid check" card on the Now tab).
    /// See AppModel+LidCheck.swift. Main thread only.
    @Published var lidCheckNotice: LidCheckResult? = nil
    /// The last finished lid check, for the line under "Keep running with the lid closed" in Settings.
    @Published var lastLidCheck: LidCheckResult? = nil

    @Published var worktrees = WorktreeReport.empty
    @Published var hasScannedWorktrees = false
    @Published var isScanningWorktrees = false
    @Published var isSizingWorktrees = false
    @Published var isWorkspaceBusy = false
    /// True while the Cleanup tab's "Ask again" runs `tccutil reset` (its button is greyed). Main thread only.
    @Published var isResettingFolderAccess = false
    /// "Removing 3 worktrees…" while a Cleanup action runs in the background (nil otherwise). The Cleanup tab
    /// shows it as one quiet line; the list itself is already updated. Main thread only.
    @Published var workspaceActionNote: String? = nil
    @Published var isStoppingProcesses = false
    /// Shown after a stop when some processes ignored SIGTERM ("2 didn't stop. Force quit?").
    @Published var survivorCard: SurvivorCard? = nil
    /// Counts the Quit requests; the 5-second check of an older request sees that a newer one exists
    /// and leaves the card alone (see AppModel+Stop). Main thread only, not published.
    var quitCheckId = 0
    /// Set when the panel was opened to show one section of the Memory tab (the "Review leftovers"
    /// and "Review" notification actions, and the Memory rows on the Now tab): the id of the
    /// section ("leftovers" or "idle"). The panel scrolls there once and clears it.
    @Published var scrollTarget: String? = nil
    /// "Quiet for a while": sessions and processes that have done nothing for the idle threshold and
    /// hold a lot of memory (see IdleReportRules). Replaced on every tick.
    @Published var idleItems: [IdleItem] = []
    /// Editor chats the editor left behind (KeelCore LeftBehindRules; Memory/AppModel+LeftBehind.swift). Replaced on
    /// every tick. They are left out of "Quiet for a while", the "AI agents" groups and the Now tab's session rows.
    @Published var leftBehind: [LeftBehindSession] = []
    /// What "Stop chats editors left behind" (opt-in) has stopped since Keel started: one line on the Memory tab. Memory
    /// only (Memory/AppModel+LeftBehind.swift).
    @Published var leftBehindStopped = LeftBehindStopSummary()
    /// The session name (terminal tab title) and git branch of each session, keyed like
    /// `SessionActivity.key`. Filled only while the panel is open and emptied when it closes: the
    /// titles live in memory for as long as the panel shows them (see AppModel+Details.swift).
    @Published var sessionDetails: [String: SessionDetails] = [:]
    /// The session behind each Codex conversation: LOWERCASED thread id -> session key
    /// (`SessionActivity.key`). The Memory tab uses it to say "Started by Codex in dunder · Fix login"
    /// on the command trees of the Codex background service. Replaced on every tick.
    @Published var codexThreadOwners: [String: String] = [:]

    // The two observers tell the Docker reader whether the Memory tab is on screen
    // (see AppModel+Docker.swift).
    @Published var selectedTab: PanelTab = .now {
        didSet {
            dockerInterestChanged()
            libraryTabChanged()
            analyticsTabChanged(from: oldValue)
        }
    }
    @Published var showingSettings = false {
        didSet {
            dockerInterestChanged()
            analyticsSettingsChanged(from: oldValue)
            // Settings shows who is signed in: look at a changed ~/.claude.json at once when it opens.
            if showingSettings && !oldValue { refreshAccountDetails(full: true) }
        }
    }
    @Published var toast: String? = nil
    /// True while the toast is a failure the person must act on: it stays 12 s (not 5 s) and a click dismisses it.
    @Published var toastIsError = false
    @Published var confirm: ConfirmRequest? = nil
    @Published var settingsError: String? = nil
    /// Open-at-login state, read from the system when the panel opens (not on every redraw).
    @Published var loginItemStatus: LoginItemStatus = .off
    /// True when notifications are switched off for Keel in System Settings.
    @Published var notificationsDenied = false
    @Published var menuBar = MenuBarState()
    /// Keel's own memory and disk use (shown under Agent Awake in the panel footer).
    @Published var selfMemory: UInt64 = 0
    @Published var selfStorage: SelfStorage? = nil
    /// The last reading of the local Docker engine (nil: Docker is not available, so no section).
    /// Only refreshed while the panel is open on the Memory tab; see AppModel+Docker.swift.
    @Published var docker: DockerSnapshot? = nil

    // The Library tab (see Library/AppModel+Library.swift). All of it is main-thread state.
    /// The last inventory (from the saved copy at first, then from a scan).
    @Published var librarySnapshot = LibrarySnapshot.empty
    /// False until a saved copy or a first scan has arrived (the tab shows its loading note until then).
    @Published var hasLibrarySnapshot = false
    @Published var isScanningLibrary = false
    /// The saved lockfile that "changed / new / missing" is measured against.
    @Published var libraryBaseline: Lockfile? = nil
    /// The installed items compared with `libraryBaseline` (nil when there is no baseline).
    @Published var libraryComparison: LockComparison? = nil
    /// The result of "Compare…" against a file the user picked; shown as a card until closed.
    @Published var libraryCompare: LibraryCompareResult? = nil

    // Global skills (see Library/AppModel+GlobalSkills.swift). Main-thread state; the files are read and
    // linked on libraryQueue.
    /// The inventory of skills by name, and what is linked (from the last Library scan or change).
    @Published var globalSkills = GlobalSkillsState.empty
    /// False until a Library scan has produced `globalSkills`.
    @Published var hasGlobalSkills = false
    /// True while a Global skills change (make, remove, sync) runs on libraryQueue.
    @Published var isChangingGlobalSkills = false
    /// The "Make all skills global" confirm card; nil when closed. Memory only.
    @Published var globalSkillsDraft: GlobalSkillsDraft? = nil
    /// True when the Global skills list shows every row ("and N more" was opened). Memory only.
    @Published var globalSkillsShowAll = false

    // The Accounts feature (see Accounts/AppModel+Accounts.swift). All of it is main-thread state.
    // The accounts themselves, and which one is active, live in `config` (saved with it).
    /// The Claude login of each account (account id -> email and names), read from `.claude.json`.
    @Published var accountIdentities: [String: ClaudeIdentity] = [:]
    /// Whether each paired Codex folder is logged in (account id -> state), from `codex login status`.
    @Published var codexStates: [String: CodexLoginState] = [:]
    /// What `claude auth status --json` said for each account (account id -> `loggedIn` and `authMethod` only),
    /// see AppModel+AccountLogin.swift. Missing: not asked yet, `claude` not found, or no `.claude.json` there.
    @Published var claudeAuthStates: [String: ClaudeAuthStatus] = [:]
    /// Whether a `.claude.json` Claude Code may read exists for each account (account id -> exists; missing: not looked
    /// yet), for the "not signed in" lines (Accounts/AppModel+SignInState.swift). Existence only, read with the emails.
    @Published var claudeLoginFiles: [String: Bool] = [:]
    /// The output of `claude --version`, read once per launch (nil: not read yet or `claude` not found).
    @Published var claudeVersionOutput: String? = nil
    /// What the last environment scan found: variables or apiKeyHelper that make every account use one sign-in,
    /// and the user's own CLAUDE_CONFIG_DIR when it names the default folder (AccountEnvironmentScan).
    @Published var accountEnvironment = AccountEnvironmentReport()
    /// True while the account dropdown under the header pill is open.
    @Published var accountsDropdownOpen = false
    /// Whether the shell hook ("New terminals follow the switch") is in the user's shell files.
    @Published var shellHookState: ShellHookState = .notConnected
    /// Whether a new terminal of the user's CURRENT shell would source Keel's file (Keel's block in
    /// that shell's file, or a line the user added by hand). `shellHookState` is wider: it is
    /// "connected" when any shell's file has the block.
    @Published var shellHookFollows = false
    /// True once the shell files were read (`shellHookState` is `.notConnected` before that too): the setup's
    /// terminals step waits for it (SetupStepFacts.terminalsHookOn).
    @Published var shellHookChecked = false
    /// Editors that were running when the account was switched; the panel offers a restart for each.
    @Published var editorsToRestart: [EditorApp] = []
    /// The account that was just added, whose "next steps" Settings shows until they are dismissed.
    @Published var newAccountId: String? = nil
    /// The ~/.codex* folders found on disk, for the Codex pairing choices.
    @Published var discoveredCodexHomes: [String] = []
    /// Settings > Add account: the card shown before anything is created (what happens, how switching
    /// works, the "Copy from" choices). nil when it is closed. Memory only.
    @Published var addAccountDraft: AddAccountDraft? = nil
    /// The name of the account Keel is creating right now (folders, then the copy), nil otherwise.
    /// Settings says so and a second Add waits. Memory only; set and cleared on main.
    @Published var accountBeingAdded: String? = nil
    /// Settings > Found on this Mac, "Add...": the folder whose card is open, with what Keel read about
    /// it (the email, the Codex folder). Memory only; nothing in it is saved.
    @Published var namingFound: FoundSetupInfo? = nil

    /// Selections and open/closed groups that survive the panel closing (see PanelUIState).
    let panelUI = PanelUIState()

    // MARK: - Dependencies (internal so the extension files can use them)

    let paths: Paths
    let platform: PlatformActions
    let memoryMonitor: MemorySampling
    let processScanner: ProcessScanning
    let processStopper: ProcessStopping
    let worktreeService: WorktreeScanning
    let worktreeActions: WorktreeActions
    let protectedRemover = ProtectedWorktreeRemover()
    let claude: ClaudeIntegration
    let profileDiscovery: ProfileDiscovery
    let codexReader: CodexLimitsReader
    let powerInfo: PowerSampling
    let awakeController: AwakeHolding
    /// Lid-closed mode: the request file the root watchdog looks for, and the no-admin reader of
    /// `pmset -g` and the watchdog's pid file.
    let lidRequest: LidRequestFile
    let sleepStatusReader: SleepStatusReading
    /// The lid check: reads whether the lid is closed, and keeps the last result in a small file.
    let lidReader: LidStateReading
    let lidCheckStore: LidCheckStore
    let configStore: ConfigStoring
    /// The last workspace scan on disk (shown at launch, refreshed in the background).
    let workspaceCache: WorkspaceCacheStore
    let dockerService: DockerService
    /// The Library tab's reader, its saved inventory and its lockfile files.
    let libraryScanner: LibraryScanner
    let libraryCache: LibraryCacheStore
    let lockfileStore: LockfileStore
    /// Global skills: reads ~/.agents/skills, makes and removes the links, keeps the ledger. libraryQueue.
    let globalSkillsService: GlobalSkillsService
    /// The Accounts feature: the two active-account files, the shell hook, the Claude login and Codex
    /// login readers, and folder discovery. They run on `accountQueue`.
    let accountWriter: ActiveAccountWriter
    let shellHookInstaller: ShellHookInstaller
    let identityReader: AccountIdentityReader
    /// The usage numbers Claude Code saved in each folder's `.claude.json` (the VS Code extension writes them too).
    /// Read on `workQueue` in the tick.
    let usageCacheReader: ClaudeUsageCacheReader
    let codexLogin: CodexLoginChecker
    let claudeLogin: ClaudeLoginChecker
    let environmentScanner: AccountEnvironmentScanner
    let accountDiscovery: AccountDiscovery
    /// Reads the event types of Codex sessions' rollout logs. workQueue only.
    let codexRollouts: CodexRolloutReader
    /// Session limits: writes and removes the guard files (workQueue only), edits Codex's hooks.json
    /// (actionQueue), and saves what the user resumed and which pauses were announced.
    let guardFiles: GuardFiles
    let codexHooks: CodexHooksFile
    /// "Also freeze running commands": the signals and the crash-safety record, and the reader of the process
    /// table. workQueue only.
    let freezer: ProcessFreezer
    let freezeReader = FreezeSnapshotReader()
    /// The state files of running subagents (read on the work queue).
    let subagentFiles: SubagentFiles
    let sessionLimitStore = SessionLimitStore()
    /// The public addresses from Info.plist (update file, the repository Star on GitHub opens) and the update
    /// check's saved values. The network call runs on `updateQueue`.
    let buildConfig: BuildConfig
    /// Usage stats: the client exists only in a build with a PostHog key (nil otherwise: no code path, no
    /// queue, no network object). The queue is its own serial queue. Everything else is main-thread state
    /// used by Analytics/AppModel+Analytics.swift.
    let analyticsClient: AnalyticsClient?
    let analyticsQueue: DispatchQueue
    let analyticsStore = AnalyticsStore()
    /// A random id made at each launch, memory only (the `session_id` of every event).
    /// One run of the app. Replaced when stats are switched off, so a later opt-in in the same run (with a
    /// new id) cannot be tied to the old one through it.
    var analyticsSessionId = UUID().uuidString
    let analyticsLaunchedAt = Date()
    var analyticsFirstLaunch = false
    var analyticsFirstSeen: Date?
    var analyticsLastActive: Date?
    var analyticsLimitsSeenSaved = Set<String>()
    var analyticsLimitsSeenRun = Set<String>()
    var analyticsLevels: [String: [Int: Double]] = [:]
    var analyticsThrottleMarks: [String: Date] = [:]
    var analyticsOnboardingStarted = false
    var analyticsOnboardingSteps = Set<Int>()
    let updateStore = UpdateStore()
    /// The one way Keel reaches the network: only the version file uses it. Created on first use, so a Mac
    /// that never asks (checks off, or no address) never builds a URLSession. Main thread.
    /// A fresh transport for each daily check: its URLSession is invalidated when the check is done
    /// (URLSessionTransport.deinit), so the network stack is not kept loaded all day.
    var updateTransport: HTTPTransport { URLSessionTransport() }
    /// Which conversations the Codex background service holds open (libproc, every 30 s). workQueue only.
    let codexServiceIndex = CodexServiceIndex()
    /// Reads two environment variables of the processes below a Codex session or service. workQueue only.
    let codexCommandProbe = CodexCommandProbe()
    /// Reads the git branch of each session's folder from `.git/HEAD`. workQueue only.
    let gitBranches = GitBranchReader()

    // MARK: - Queues (all serial, low priority)

    let workQueue = DispatchQueue(label: "app.keel.work", qos: .utility)
    let worktreeQueue = DispatchQueue(label: "app.keel.worktrees", qos: .utility)
    let sizeQueue = DispatchQueue(label: "app.keel.sizes", qos: .utility)
    /// Docker readings (`docker ps` / `docker stats` can take seconds). Separate from `workQueue`
    /// so a slow `docker` never delays the memory tick.
    let dockerQueue = DispatchQueue(label: "app.keel.docker", qos: .utility)
    let actionQueue = DispatchQueue(label: "app.keel.actions", qos: .userInitiated)
    /// `pmset -g` reads for lid-closed mode (a process each, so never on the main thread).
    let lidQueue = DispatchQueue(label: "app.keel.lid", qos: .utility)
    /// Library scans and lockfile reads (hashing many files can take a moment).
    let libraryQueue = DispatchQueue(label: "app.keel.library", qos: .utility)
    /// The update file (an HTTPS call that can take up to 15 seconds).
    let updateQueue = DispatchQueue(label: "app.keel.updates", qos: .utility)
    /// Account files, the shell hook, `launchctl`, `codex login status` (processes can take a moment).
    let accountQueue = DispatchQueue(label: "app.keel.accounts", qos: .utility)
    /// `codex login status` only. Separate from `accountQueue` so a slow or stuck `codex` never delays
    /// a switch, Connect or Add (those write files on `accountQueue`).
    let accountCheckQueue = DispatchQueue(label: "app.keel.accounts.codex", qos: .utility)

    /// The sampling timer. Created in start(); rescheduled from the main thread (DispatchSource
    /// timers are thread safe); its handler runs on workQueue.
    private var timer: DispatchSourceTimer?
    var panelOpen = false
    /// When the panel last closed and which screen it showed then (see `showNowIfPanelWasAwayLong`).
    var panelClosedAt: Date? = nil
    var panelClosedScreen: (tab: PanelTab, settings: Bool)? = nil
    private var currentInterval: TimeInterval = TickRhythm.closed

    // MARK: - Work-queue private state (touch only on workQueue)

    var workConfig: Config
    /// When the Mac last woke and when Keel last held each session (time asleep or held never counts as a
    /// subagent's silence; see KeelCore `SubagentClock`). workQueue only.
    var workSubagentClock = SubagentClock()
    /// What the tick remembers between runs that nothing outside this file reads (see `TickMemory`). workQueue only.
    private var tickMemory = TickMemory()
    /// Editor chats left behind: busy marks, the transcripts' times and what was stopped automatically
    /// (Memory/AppModel+LeftBehind.swift). workQueue only.
    let leftBehindWork = LeftBehindWorkState()
    /// The key of the saved idle clocks of what runs below a Codex service (see `TickMemory.activityRestored`).
    private static let activityKey = "serviceActivityClocks"
    /// The last Claude limits seen per profile folder (reset detection: when to read the login). workQueue only.
    var workClaudeLimitMarks: [String: ProfileLimits] = [:]
    var workProfiles: [ClaudeProfile] = []
    /// True while the panel is open: the only time tab titles and branches are read (see
    /// AppModel+Details.swift). Set through the work queue by panelDidOpen / panelDidClose.
    var detailsWatching = false
    /// When the tab titles were last asked for, and whether a read is still running.
    var lastTitleRead = Date.distantPast
    var titleReadInFlight = false
    /// Hosts that did not answer a title read, and until when they are left alone. Work queue only.
    var titleBackoffUntil: [String: Date] = [:]
    /// Cleaned tab title and terminal device per session key. Memory only; dropped when the panel closes.
    var tabTitles: [String: String] = [:]
    var sessionTtys: [String: String] = [:]
    /// The sessions of the latest tick, for work that finishes later (a title read).
    var detailSessions: [AgentSession] = []
    /// The conversation each terminal Codex session was matched to (see CodexThreadMatcher), and the
    /// sessions the service index has already been refreshed for. workQueue only.
    var codexAssignments: [ProcKey: CodexAssignment] = [:]
    var codexIndexAsked = Set<ProcKey>()
    /// Open conversations per Codex background service, from the last look; the next scan uses them to
    /// decide whether the service is in use. workQueue only.
    var codexServiceThreadCounts: [Int32: Int] = [:]
    /// Thread id (lowercased) -> session key, the ids of the Codex tool calls that have no output yet, and
    /// the conversations (lowercased thread ids) that have such a call, as of the latest tick (see
    /// AppModel+Codex.swift). workQueue only.
    var workThreadOwners: [String: String] = [:]
    var workPendingCalls = Set<String>()
    var workBusyThreads = Set<String>()
    /// Session limits, work queue only: what the user resumed, the inputs of the last decision (so Resume
    /// can decide again at once), whether the feature was on at the last tick, and the Codex conversations
    /// (session key -> thread id and tokens) that are certain (see AppModel+Codex.swift).
    var workResumes = ResumeState()
    var workLimitInputs = SessionLimitInputs()
    var workLimitsActive = false
    /// Set by `shutdown` (work queue): from then on no tick and no Resume may write a guard file.
    var workShuttingDown = false
    /// Work queue only: the target ids ("claude:<dir>", "codex:<dir>") whose settings file really has the
    /// guard. Only these are ever paused: a pause nothing can enforce would be a lie.
    var workGuarded = Set<String>()
    var workCodexConversations: [String: CodexConversationFacts] = [:]
    /// When the rollout of each of those conversations last changed (session key -> file time), for the credits
    /// and token-burn readings (see Usage/AppModel+Spend.swift). Work queue only.
    var workCodexRolloutTimes: [String: Date] = [:]
    /// Work queue: the last "does this Claude folder hold a login" answer per folder and when it was asked, so a
    /// folder without a login (whose large `.claude.json` changes often) is read at most every 10 minutes.
    var workClaudeLoginAnswers: [String: (answer: Bool?, at: Date)] = [:]
    /// Memory pause, work queue only: the enter / lift state of `MemoryPauseRules` (memory only, never saved).
    var workMemoryPause = MemoryPauseState()
    /// Frozen commands, work queue only: the timing state of `FreezeSchedule` (memory only, never saved).
    var workFreeze = FreezeState()
    /// At most one extra tick waits in the work queue, however often `refreshSoon` is asked (TickPacing). Thread safe.
    let tickRequest = PendingFlag()

    // MARK: - Docker queue state (touch only on dockerQueue)

    /// True while the panel is open on the Memory tab; the idle clocks live here and are dropped
    /// for containers that are gone.
    var dockerWatching = false
    var lastDockerFetch = Date.distantPast
    var dockerIdle = DockerIdleTracker()

    // MARK: - Main-thread private state

    var pressureSource: DispatchSourceMemoryPressure?
    var lastPower = PowerState(onAC: true, batteryPercent: nil, thermal: 0)
    var lastAgentWork: Date?
    /// Silent usage-limit reset detection: the last snapshot per account and window plus the history,
    /// their saved copy, and when the snapshots were last written (see Usage/AppModel+Resets.swift).
    /// Main thread only.
    var resetTracker = ResetTracker()
    let resetStore = LimitResetStore()
    var lastSnapshotSave = Date.distantPast
    /// For each session (keyed like `SessionActivity.key`), the "Needs you" event we already sent
    /// a notification for (see AgentNoticeRules.needsYouKey). Main thread only. One banner per
    /// event, not per tick.
    var announcedNeeds: [String: String] = [:]
    /// The status each session had on the previous tick, and what "finished" notifications were
    /// sent (the turn's token and the time). Main thread only; pruned to the live sessions.
    var lastStatus: [String: SessionStatus] = [:]
    var finishedTokens: [String: String] = [:]
    var finishedAt: [String: Date] = [:]
    /// Idle items already announced (id -> time), and when the last idle notification went out.
    /// Main thread only. Saved to UserDefaults when a notice is sent and read back at launch, so a
    /// relaunch does not announce the same process again (the ids are "proc:<pid>:<start>" and
    /// "session:<pid>:<start>": no names, paths or content).
    var idleNotified: [String: Date] = [:]
    var lastIdleNotice: Date?
    static let idleNotifiedKey = "idleNotified"
    static let lastIdleNoticeKey = "lastIdleNotice"
    /// Session limits, main thread only: the pause keys already announced (key -> time), the folders the
    /// guard was added to ("claude:<dir>", "codex:<dir>"; saved, so a folder that stops being Keel's can
    /// still be cleaned), and which folders and profiles the guard was last reconciled for (see
    /// AppModel+SessionLimits.swift).
    var limitNotified: [String: Date] = [:]
    var guardInstalled = Set<String>()
    var guardReconcileKey = "?"   // never equal to a real key, so the first tick reconciles
    /// "Answer permission prompts in Keel" (see Ask/AppModel+Ask.swift): the requests waiting for an answer
    /// (published for the Now tab), whether the hooks are being edited, and the state behind them.
    @Published var askRequests: [AskPending] = []
    @Published var askBusy = false
    lazy var askRuntime = AskRuntime(paths: paths)
    /// What `PressureAlertRules` remembers between ticks (memory only: a new launch starts empty). Main thread only.
    var pressureAlert = PressureAlertState()
    /// Updates, main thread only: whether the version file is being fetched, and when the schedule was
    /// last looked at (see AppModel+Updates.swift).
    var updateFetchInFlight = false
    /// "Check now" was clicked and its answer (or the scheduled check's, when one was already running) is awaited.
    var updateCheckByHand = false
    var lastUpdateTick = Date.distantPast
    var awakeEnabledAt: Date?
    var awakeAutoOffNote: String?
    var awakePausedNotified = false
    /// What was true the moment the Mac went to sleep (memory only, cleared on wake). Main thread only.
    var sleepSnapshot: SleepSnapshot?
    /// Lid-closed mode bookkeeping that the views never read (deadline, "do not ask again until the next
    /// agent turn", generation counter for late callbacks). Main thread only.
    var lidRuntime = LidRuntime()
    /// The lid check's recorder and bookkeeping (see AppModel+LidCheck.swift). Main thread only.
    var lidCheck = LidCheckRuntime()
    var sizingToken: CancelToken?
    var toastCounter = 0
    /// True once the Library tab has been opened in this session (the first scan has been started).
    var libraryStarted = false
    /// The repos (joined) the last Library scan was given; a Workspace scan that finds others
    /// triggers a new Library scan (see workspaceReposMayHaveChanged).
    var libraryRepoKey = ""
    /// When `codex login status` was last run for the accounts, when the account details were last
    /// refreshed, and whether a refresh is still running on `accountQueue`. Main thread only.
    var lastCodexCheck = Date.distantPast
    var lastAccountRefresh = Date.distantPast
    var accountRefreshBusy = false
    /// True while a `codex login status` round is running on `accountCheckQueue`. Main thread only.
    var codexCheckBusy = false
    /// When `claude auth status` was last asked for each account (account id), whether a round is running on
    /// `accountCheckQueue`, whether `claude --version` was read in this run, and when the environment scan last ran.
    /// Main thread only.
    var lastClaudeAuthCheck: [String: Date] = [:]
    var claudeAuthBusy = false
    var claudeVersionRead = false
    var lastEnvironmentScan = Date.distantPast
    /// True once an environment scan has come back: before that Keel cannot rule out a key, so it says no
    /// "not signed in" (SignInRules).
    var accountEnvironmentScanned = false
    /// Folder sizes already measured, by worktree path, with the commit they were measured at.
    /// After an action only git re-runs; a worktree at the same commit keeps its size. A manual
    /// "Rescan" clears this. Main thread only. Small: one entry per stale / protected worktree.
    var worktreeSizeCache: [String: (head: String, size: FolderSize)] = [:]
    /// Set when an action asked for a scan while one was already running; the running scan starts
    /// one more when it ends (see scanWorkspace). Main thread only.
    var rescanAfterCurrentScan = false
    /// Set when the Cleanup tab sent the person to System Settings > Files and Folders: the next time Keel becomes
    /// the active app, the workspace is scanned again so a folder turned on there is read (see AppModel+FolderAccess).
    /// Main thread only.
    var rescanWhenActiveAgain = false
    /// Old worktrees the person confirmed while a scan was running: their rows are already off the list, and
    /// the removal starts as soon as that scan ends (see trashWorktrees). Main thread only.
    var removalAfterScan: (rows: [Worktree], unticked: Set<String>, mode: WorktreeRemovalMode, deleteBranches: Bool)?
    /// A note about the settings file from launch (see init). Shown once as a toast when the panel
    /// opens, then cleared. Main thread only.
    var configNotice: String?
    /// A sentence for Settings about the folder migration from Tend: it could not be brought over (the rest
    /// of the migration waits), or it was copied and the old folder can go to the Trash. nil otherwise.
    @Published var migrationNote: String? = nil
    /// The old Tend app (before v0.9.0) is running right now. While it is, the settings files are left as
    /// Tend wrote them (it does not know Keel's script names and would undo the rewrite), and Keel offers
    /// to quit it. Main thread only.
    var legacyAppRunning = false
    /// The old-app card was shown since this launch. Main thread only.
    var legacyAppAskedThisLaunch = false
    /// Work queue only: some old script or forwarder is still in the bin folder, so a profile first seen
    /// later (a new terminal with another config folder) must still be looked at.
    var legacyWatchOpen = false
    /// Work queue only: the Claude folders already looked at for old entries.
    var legacyCheckedDirs = Set<String>()

    // MARK: - Setup

    init(platform: PlatformActions, paths: Paths = .standard) {
        // Keel was called Tend before v0.9.0. The old folder and the saved values move first, before any
        // store below reads them (see Sources/KeelCore/Migration/README.md). Quick, and a no-op afterwards.
        let migrationReport = LegacyMigration(paths: paths).migrateStorage()
        // Before v0.10.0 Keel had a trial and license keys: remove what they left behind, once. Only when the
        // Keel folder is final: a Tend folder that could not be moved yet would bring its license.json later.
        if migrationReport.settled || migrationReport.plan == .keepBoth {
            RetiredLicenseCleanup.run(paths: paths)
        }
        self.paths = paths
        self.platform = platform
        self.memoryMonitor = MemoryMonitor()
        self.processScanner = ProcessScanner()
        self.processStopper = ProcessStopper()
        self.worktreeService = WorktreeService()
        self.worktreeActions = WorktreeActions()
        self.claude = ClaudeIntegration(paths: paths)
        self.profileDiscovery = ProfileDiscovery(paths: paths)
        self.codexReader = CodexLimitsReader(paths: paths)
        self.powerInfo = PowerInfo()
        self.awakeController = AgentAwakeController()
        self.lidRequest = LidRequestFile(path: paths.lidRequestFile)
        self.sleepStatusReader = PmsetReader()
        self.lidReader = ClamshellReader()
        self.lidCheckStore = LidCheckStore(paths: paths)
        let store = ConfigStore(paths: paths)
        self.configStore = store
        self.workspaceCache = WorkspaceCacheStore(paths: paths)
        self.dockerService = DockerService(home: paths.home)
        self.libraryScanner = LibraryScanner(paths: paths)
        self.libraryCache = LibraryCacheStore(paths: paths)
        self.lockfileStore = LockfileStore(paths: paths)
        self.globalSkillsService = GlobalSkillsService(paths: paths)
        self.accountWriter = ActiveAccountWriter(paths: paths)
        self.shellHookInstaller = ShellHookInstaller(paths: paths)
        self.identityReader = AccountIdentityReader(paths: paths)
        self.usageCacheReader = ClaudeUsageCacheReader(paths: paths)
        self.codexLogin = CodexLoginChecker(paths: paths)
        self.claudeLogin = ClaudeLoginChecker(paths: paths)
        self.environmentScanner = AccountEnvironmentScanner(paths: paths)
        self.accountDiscovery = AccountDiscovery(paths: paths)
        self.codexRollouts = CodexRolloutReader(paths: paths)
        self.guardFiles = GuardFiles(paths: paths)
        self.codexHooks = CodexHooksFile(paths: paths)
        self.freezer = ProcessFreezer(paths: paths)
        self.subagentFiles = SubagentFiles(paths: paths)
        let build = BuildConfig.from(info: Bundle.main.infoDictionary)
        self.buildConfig = build
        // Usage stats: only a build with a key and an https host gets a client at all.
        let statsQueue = DispatchQueue(label: "app.keel.analytics", qos: .utility)
        self.analyticsQueue = statsQueue
        if build.hasAnalytics, let key = build.analyticsKey, let host = build.analyticsHost {
            self.analyticsClient = AnalyticsClient(key: key, host: host, queue: statsQueue)
        } else {
            self.analyticsClient = nil
        }
        let loaded = store.load()
        self.config = loaded
        self.workConfig = loaded
        if loaded.appsFollowSwitch {
            // With "Apps opened from the Dock follow the switch" on, Keel's own `launchctl setenv`
            // calls put CLAUDE_CONFIG_DIR and CODEX_HOME into launchd, and a relaunched Keel (an
            // update, a login item) inherits the account that was active when launchd last changed.
            // Keel must not treat that as the user's setting: drop both from this process (and from
            // the git, docker and osascript children it starts). Paths.codexHome reads getenv, so it
            // sees this.
            unsetenv("CODEX_HOME")
            unsetenv("CLAUDE_CONFIG_DIR")
        }
        loadIdleNotices()
        loadLimitResets()
        loadUsageHistory()
        loadSpend()
        loadSessionLimits()
        loadUpdates()
        loadLidCheck()
        prepareAnalytics()
        // A config.json that could not be read was kept aside as config.json.bad: say so in Settings,
        // and once more when the panel is first opened (the Settings note can be cleared by other actions).
        if let problem = store.loadProblem {
            settingsError = problem
            configNotice = problem
            trackError(.config, .readFailed)
        }
        migrationNote = migrationReport.conflict ?? migrationReport.info
    }

    /// Starts sampling. Call once at launch.
    func start() {
        // Notifications: only the delegate and the button sets here. macOS is asked from the first-launch setup
        // ("Know when an agent needs me"), or the first time Keel has a notification to send on a Mac that was
        // never asked (Notifier.deliver). Macs that already answered are not asked again.
        platform.prepareNotifications()
        refreshSystemStatus()
        healLoginItem()
        installMemoryPressureSource()
        // Move settings files that still run the old tend-*.sh scripts to keel-*.sh, then bring Keel's
        // scripts up to date if they were installed by an older version.
        startLegacyAppWatchAndMigrate()
        // Session limits: every guard file left by an earlier run goes first (before the first tick).
        startSessionLimits()
        startAsk()   // requests an earlier Keel left are deleted; the heartbeat and the watcher start when it is on
        // Commands a crashed Keel left frozen are continued before the first tick.
        startFreezeRecovery()
        restoreWorkspaceFromCache()
        startAccounts()
        startSleepWatch()
        startLidChecks()
        // Lid-closed mode on at launch: Agent Awake starts on too.
        armAwakeForLidMode()

        // One timer for the whole app. It runs on workQueue; `leeway` lets macOS batch our wake-ups
        // with other work, which saves energy.
        let source = DispatchSource.makeTimerSource(queue: workQueue)
        source.setEventHandler { [weak self] in self?.timerFired() }
        source.schedule(deadline: .now() + TickRhythm.closed, repeating: TickRhythm.closed,
                        leeway: TickRhythm.leeway(TickRhythm.closed))
        source.resume()
        timer = source
        // The first numbers for the menu bar right away, at user-initiated priority (the timer's ticks are utility).
        refreshSoon(userWaiting: true)
    }

    /// Called when the popover opens: sample at `TickRhythm.open` and refresh right away.
    func panelDidOpen(source: AnalyticsPanelSource = .menuBar) {
        showNowIfPanelWasAwayLong(now: Date())
        panelOpen = true
        analyticsPanelOpened(source: source)
        if let notice = configNotice {
            configNotice = nil
            showToast(notice)
        }
        showMigrationNoticeIfDue()
        offerToRemoveLegacyApp()
        refreshSystemStatus()
        dockerInterestChanged()
        detailsPanelOpened()
        // Not `full`: ~/.claude.json is read whole and Claude Code rewrites it all the time, so a forced
        // read on every open cost a large allocation each time. The identity reader's one-minute floor
        // still picks up a new login quickly, and Settings forces a fresh look when it opens.
        refreshAccountDetails(full: false)
        refreshGuardStatus()
        // Opened again on the Library tab: its data was released on close and the tab did not change, so
        // nothing else would load it.
        if selectedTab == .library { startLibraryIfNeeded() }
        currentInterval = TickRhythm.open
        // Fresh numbers for the panel now, at user-initiated priority; the timer then takes over at the open rhythm.
        refreshSoon(userWaiting: true)
        timer?.schedule(deadline: .now() + TickRhythm.open, repeating: TickRhythm.open,
                        leeway: TickRhythm.leeway(TickRhythm.open))
    }

    /// Called when the popover closes: back to the slow rhythm (see `desiredInterval`).
    func panelDidClose() {
        panelClosedAt = Date()
        panelClosedScreen = (selectedTab, showingSettings)
        panelOpen = false
        accountsDropdownOpen = false
        dockerInterestChanged()
        detailsPanelClosed()
        releaseLibraryMemory()
        // The panel's SwiftUI tree was just released: hand the freed pages back to macOS, so the
        // footprint drops back to the closed-panel level instead of staying at its high-water mark.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
            _ = malloc_zone_pressure_relief(nil, 0)
        }
        currentInterval = desiredInterval()
        timer?.schedule(deadline: .now() + currentInterval, repeating: currentInterval,
                        leeway: TickRhythm.leeway(currentInterval))
    }

    /// How often the timer samples, in seconds, and how late macOS may run a fire (the numbers are in KeelCore's
    /// TickPacing, next to the test that checks them against SessionAssembler's CPU sample window).
    private enum TickRhythm {
        /// The panel is open: the screen is live.
        static let open: TimeInterval = TickPacing.openInterval
        /// The panel is closed and memory pressure is Elevated or Critical: alerts and the menu bar stay fresh.
        static let pressure: TimeInterval = TickPacing.pressureInterval
        /// The panel is closed and memory is Normal: the slow rhythm.
        static let closed: TimeInterval = TickPacing.closedInterval
        /// The leeway for a rhythm: 0.5 s open, 2 s closed. Never zero, so macOS can batch the wake-up (energy).
        static func leeway(_ interval: TimeInterval) -> DispatchTimeInterval {
            .milliseconds(TickPacing.leewayMillis(forInterval: interval))
        }
    }

    /// What `tick()` remembers from one run to the next: the readers' caches, clocks and "last done" times. Only
    /// this file reads it, and only on workQueue. Kept as one value so the tick's own memory is not mixed in with the
    /// state the feature files share. (The `work...` properties above are still separate: the extension files read
    /// them. Moving them in here is the next step towards the TickEngine in ARCHITECTURE.md.)
    private struct TickMemory {
        /// The memory growth watch.
        var leakDetector = LeakDetector()
        /// The last Codex reading (kept while nothing newer is found: it shows "as of ..."), when the folder was last
        /// read, and which folder that was.
        var codexCache: CodexUsageReading?
        var lastCodexRead = Date.distantPast
        var lastCodexHome: String?
        /// The active account's own Codex folder's reading, read in the same once-a-minute step while `codexCache` is
        /// another folder's (see the tick); nil otherwise. `lastActiveCodexHome` is that folder at the last read.
        var activeCodexCache: CodexUsageReading?
        var lastActiveCodexHome: String?
        /// Last time each session's CPU showed activity (see SessionActivity).
        var sessionActivity: [String: Date] = [:]
        /// The same, built from the "turn" CPU (every non-MCP process, any age). Used for sessions whose newest hook
        /// event says a turn is running.
        var turnActivity: [String: Date] = [:]
        /// Since when each session's whole tree has been quiet (see IdleReportRules).
        var quietClocks: [String: Date] = [:]
        /// The idle clocks of what runs below a Codex service are saved once a minute (`AppModel.activityKey`) and
        /// given back at the first tick after a launch (see LeftoverEngine.restoreActivity). Pids, start times and two
        /// numbers each; nothing else. `lastSavedActivity` is what was last written (or read back at launch), so an
        /// unchanged set is not written again.
        var activityRestored = false
        var lastActivitySave = Date.distantPast
        var lastSavedActivity: [String: [Double]]?
        /// When Keel's own disk use was last measured.
        var lastSelfStorageRead = Date.distantPast
        /// When the profiles were last discovered, and whether something changed since (`markProfilesDirty`).
        var lastProfileRefresh = Date.distantPast
        var profilesDirty = true
        /// When the last tick finished (system uptime, seconds), so the timer fire merged during a slow tick is
        /// skipped (see `timerFired`).
        var lastTickEnded: TimeInterval?
        /// Whether Keel's status line runs where Claude Code runs (Now/AppModel+StatusLineCheck.swift).
        var statusLine = StatusLineCheckMemory()
    }

    /// `TickRhythm.open` while the panel is open. When it is closed: `pressure` under Elevated / Critical
    /// memory pressure and `closed` when memory is Normal.
    private func desiredInterval() -> TimeInterval {
        if panelOpen { return TickRhythm.open }
        return memory.pressure == .normal ? TickRhythm.closed : TickRhythm.pressure
    }

    /// Re-schedules the timer when the wanted rhythm changed (main thread).
    private func updateSampling() {
        let wanted = desiredInterval()
        guard wanted != currentInterval else { return }
        currentInterval = wanted
        timer?.schedule(deadline: .now() + wanted, repeating: wanted, leeway: TickRhythm.leeway(wanted))
    }

    /// Releases anything that must not outlive the app.
    func shutdown() {
        timer?.cancel()           // first: no new tick may start and write a guard file after this
        platform.stopSleepWatch()
        shutdownSessionLimits()   // no pause may outlive Keel
        shutdownAsk()             // no request may outlive Keel
        shutdownFreeze()          // nothing may stay frozen (after the line above: no tick freezes again)
        awakeController.release()
        lidShutdown()   // withdraw the lid-closed request: the root watchdog then restores sleep
        lidCheckShutdown()
        shutdownUsageHistory()   // writes the daily usage history if it changed since the last save
        shutdownSpend()          // writes the credits state if it changed since the last save
        analyticsShutdown()   // last: sends at most 2 seconds' worth, and only after an opt-in
    }

    /// Asks for an immediate extra sample (after an action, for example).
    /// - userWaiting: someone is looking right now (the panel just opened, Keel just started): the tick runs at
    ///   user-initiated priority instead of the work queue's utility priority, so a busy Mac (agents compiling, memory
    ///   pressure) does not push the numbers the person is waiting for to the back of the line.
    func refreshSoon(userWaiting: Bool = false) {
        // At most ONE extra tick waits in the queue: memory pressure events come in bursts exactly when ticks are
        // slow, and each used to queue a full tick of its own. The flag is cleared right before that tick runs, so
        // a change made while it runs still gets a tick of its own.
        guard tickRequest.claim() else { return }
        let qos: DispatchQoS = userWaiting ? .userInitiated : .unspecified
        let flags: DispatchWorkItemFlags = userWaiting ? .enforceQoS : []
        workQueue.async(qos: qos, flags: flags) { [weak self] in
            guard let self = self else { return }
            self.tickRequest.clear()
            self.tick()
        }
    }

    // MARK: - The tick (runs on workQueue)

    /// The timer's handler. A DispatchSource timer merges the fires that come due while a tick runs into one, which
    /// would run right after a slow tick ends; that one is skipped so the work queue gets a rest (TickPacing).
    private func timerFired() {
        dispatchPrecondition(condition: .onQueue(workQueue))
        guard TickPacing.timerFireShouldRun(lastTickEnded: tickMemory.lastTickEnded,
                                            now: ProcessInfo.processInfo.systemUptime) else { return }
        tick()
    }

    private func tick() {
        dispatchPrecondition(condition: .onQueue(workQueue))
        defer { tickMemory.lastTickEnded = ProcessInfo.processInfo.systemUptime }
        if !tickMemory.activityRestored {
            tickMemory.activityRestored = true
            if let saved = UserDefaults.standard.dictionary(forKey: AppModel.activityKey) as? [String: [Double]] {
                processScanner.restoreActivity(saved)
                tickMemory.lastSavedActivity = saved
            }
        }
        let now = Date()
        let cfg = workConfig

        let memorySample = memoryMonitor.sample()
        var processReport = processScanner.scan(idleThreshold: cfg.idleThresholdSeconds,
                                                codexServiceThreads: codexServiceThreadCounts)
        if now.timeIntervalSince(tickMemory.lastActivitySave) >= 60 {
            // Written only when the clocks changed: on most Macs there is no Codex service and the records stay
            // empty, and an unchanged write still costs a round trip to cfprefsd and a plist write.
            let records = processScanner.activityRecords()
            if records != tickMemory.lastSavedActivity {
                UserDefaults.standard.set(records, forKey: AppModel.activityKey)
                tickMemory.lastSavedActivity = records
            }
            tickMemory.lastActivitySave = now
        }

        // Memory growth watch.
        tickMemory.leakDetector.thresholdBytes = cfg.leakThresholdBytes
        // Sample what restarting the session would free: the agent process plus its MCP servers.
        // Not the whole tree: a build or test run under the agent can grow by gigabytes and then
        // simply ends, which is not a leak in the session.
        let leakSamples = processReport.agents.map { agent -> LeakSample in
            let mcpBytes = agent.mcpChildren.reduce(UInt64(0)) { $0 + $1.footprint }
            return LeakSample(pid: agent.pid, name: agent.folderName, totalBytes: agent.rootBytes + mcpBytes,
                              kind: agent.kind)
        }
        let leaks = tickMemory.leakDetector.update(samples: leakSamples, now: now)

        // Small files written by Keel's Claude scripts.
        let files = claude.readState(now: now)
        // Two sources for the same account limits: the status line (terminal sessions only) and the numbers Claude Code
        // saved itself (also written by the VS Code extension). The newer one counts, so working in the extension no
        // longer leaves the bars at the last terminal session's numbers.
        let claudeLimits = ClaudeLimitSources.merged(status: ClaudeStatusParser.limits(from: files.statuses),
                                                     saved: savedClaudeLimits(config: cfg, now: now))
        let claudeLoginTags = readClaudeLoginTags(claudeLimits)

        let codexHome = readCodexIfDue(processReport, config: cfg, now: now)

        discoverProfilesIfDue(processReport, statuses: files.statuses, config: cfg, pressure: memorySample.pressure,
                              now: now)

        tickMemory.sessionActivity = SessionActivity.update(previous: tickMemory.sessionActivity,
                                                            agents: processReport.agents, now: now)
        tickMemory.turnActivity = SessionActivity.update(previous: tickMemory.turnActivity,
                                                         agents: processReport.agents, now: now,
                                                         cpu: { $0.turnCpuPercent })
        // Codex has no hook events: its rollout log says whether a command waits for approval.
        let codexVerdicts = codexTurnVerdicts(agents: processReport.agents, services: processReport.codexServices,
                                              now: now, keepProbed: serviceTreeRootKeys(processReport))
        // What the commands of the Codex background service say about themselves (which conversation and
        // which tool call started them; two environment values each, read once).
        attachServiceTreeFacts(to: &processReport)
        let sessions = SessionAssembler.assemble(agents: processReport.agents, statuses: files.statuses,
                                                 events: files.events,
                                                 defaultConfigDir: paths.defaultClaudeDir,
                                                 lastBusy: tickMemory.sessionActivity, lastTurnBusy: tickMemory.turnActivity,
                                                 codexVerdicts: codexVerdicts,
                                                 codexConversations: workCodexConversations, now: now)
        // Session limits: decide what to pause and keep the guard files in step.
        // Both Codex readings: a guarded active folder can be paused even while another folder is the one read.
        let limitPauses = evaluateSessionLimits(claudeLimits: claudeLimits, codexLimits: tickMemory.codexCache?.limits,
                                                codexCredits: tickMemory.codexCache?.credits,
                                                moreCodex: tickMemory.activeCodexCache.map { [$0] } ?? [],
                                                sessions: sessions, config: cfg, now: now)
        // Memory pause: hold the working agents while the polled pressure is tight (after the limit step, so
        // the memory guard file is written last).
        let memoryPauseTick = evaluateMemoryPause(pressure: memorySample.pressure, config: cfg, now: now)
        // Frozen commands: only while that hold is active and the pressure is Critical (reads the step above).
        let freezeTick = evaluateFreeze(pressure: memorySample.pressure, sessions: sessions, config: cfg, now: now)
        // Subagents that may be stuck (Sessions/AppModel+Subagents.swift). Not judged while Keel holds their session:
        // the memory pause and frozen commands hold all, a limit pause only the sessions it applies to.
        let subagentReports = evaluateSubagents(
            sessions: sessions, config: cfg,
            holdActive: memoryPauseTick.status != nil || freezeTick.frozenCount > 0, limitPauses: limitPauses, now: now)
        // Session name and branch: only while the panel is open (see AppModel+Details.swift).
        updateSessionDetails(sessions: sessions, now: now)
        // Is Keel's status line running where Claude Code runs? Without it no limits arrive (Now/AppModel+StatusLineCheck.swift).
        let statusLineProblems = checkStatusLine(sessions: sessions, statuses: files.statuses, events: files.events,
                                                 profiles: workProfiles, now: now, memory: &tickMemory.statusLine)

        // "Quiet for a while": the sessions and quiet processes that hold memory and do nothing.
        tickMemory.quietClocks = IdleReportRules.updateQuietClocks(previous: tickMemory.quietClocks,
                                                                   sessions: sessions, now: now)
        // Idle command trees of the Codex background service count too (the engine does not look below it).
        let quietAll = processReport.quiet + serviceQuietProcesses(processReport, thresholdSeconds: cfg.idleThresholdSeconds)
        // Editor chats left behind (Memory/AppModel+LeftBehind.swift): one group per editor, so they are not listed one
        // by one in "Quiet for a while" as well.
        let leftBehind = evaluateLeftBehind(
            sessions: sessions, quietClocks: tickMemory.quietClocks, events: files.events, limitPauses: limitPauses,
            holdAll: memoryPauseTick.status != nil || freezeTick.frozenCount > 0, subagents: subagentReports, now: now)
        // Opt-in: stop the ones Keel is sure about by itself (Settings > Memory > "Stop chats editors left behind").
        autoStopLeftBehind(leftBehind, sessions: sessions, enabled: cfg.stopLeftBehindAutomatically)
        let idleItems = IdleReportRules.items(sessions: sessions, quietClocks: tickMemory.quietClocks,
                                              quiet: quietAll,
                                              thresholdSeconds: cfg.idleThresholdSeconds, now: now,
                                              excluding: Set(leftBehind.map { $0.key }))

        // Keel's own footprint every tick (one cheap call); its disk use once a minute, never while memory is very
        // tight (a folder walk on a swapping disk; the last value stays on screen).
        let selfMemory = SelfUsage.memoryBytes()
        var selfStorage: SelfStorage?
        if TickPacing.selfStorageDue(last: tickMemory.lastSelfStorageRead, now: now, pressure: memorySample.pressure) {
            // Outside Keel.app (`swift run`) bundlePath is the whole build folder; measure only
            // the executable then, so a dev build never walks thousands of files every minute.
            let bundle = Bundle.main.bundlePath
            let appPath = bundle.hasSuffix(".app") ? bundle : (Bundle.main.executablePath ?? "")
            selfStorage = SelfUsage.storage(appPath: appPath, paths: paths,
                                            bundleId: Bundle.main.bundleIdentifier ?? "app.keel.mac")
            tickMemory.lastSelfStorageRead = now
        }
        let power = powerInfo.read()

        var result = TickResult(now: now, memory: memorySample, report: processReport, sessions: sessions,
                                leaks: leaks, claudeLimits: claudeLimits, codexLimits: tickMemory.codexCache?.limits,
                                profiles: workProfiles, power: power,
                                selfMemory: selfMemory, selfStorage: selfStorage, idle: idleItems,
                                threadOwners: workThreadOwners, codexReading: tickMemory.codexCache,
                                claudeLoginTags: claudeLoginTags, limitPauses: limitPauses,
                                memoryPause: memoryPauseTick, freeze: freezeTick, subagents: subagentReports)
        result.statusLineProblems = statusLineProblems
        result.leftBehind = leftBehind
        // Usage credits and token burn (Usage/AppModel+Spend.swift): what the main thread needs, copied here.
        result.spend = spendSources(statuses: files.statuses, events: files.events, sessions: sessions,
                                    codexReadFolder: codexHome, claudeLimits: claudeLimits)
        // The active account's own Codex numbers travel next to the result (only `codexLimits` is part of TickResult).
        let activeCodex = tickMemory.activeCodexCache?.limits
        DispatchQueue.main.async { [weak self, result] in self?.apply(result, activeCodexLimits: activeCodex) }

        // Docker, on its own queue so a slow `docker` never delays the numbers above. Only does
        // anything while the Memory tab is open, at most every 30 seconds (120 while memory is very tight), and
        // only when a container VM process is already running (Keel never starts an engine).
        let idleThreshold = cfg.idleThresholdSeconds
        let vmRunning = processReport.dockerVmBytes > 0
        let dockerEvery = TickPacing.dockerInterval(normal: AppModel.dockerEvery, pressure: memorySample.pressure)
        dockerQueue.async { [weak self] in
            self?.fetchDockerIfDue(now: now, idleThreshold: idleThreshold, vmRunning: vmRunning, every: dockerEvery)
        }
    }

    /// The numbers Claude Code saved in each account's Claude folder (and ~/.claude before the first setup). The
    /// reader keeps them per file and reads a changed file at most once a minute. workQueue.
    private func savedClaudeLimits(config cfg: Config, now: Date) -> [ProfileLimits] {
        let defaultDir = ProfileDiscovery.normalize(paths.defaultClaudeDir)
        var seen = Set<String>()
        var result: [ProfileLimits] = []
        // Only the accounts' folders: a folder no account uses (ignored, removed) would otherwise make numbers, reset
        // notices and history for an account the person set aside.
        let dirs = cfg.accounts.isEmpty ? [paths.defaultClaudeDir] : cfg.accounts.map { $0.claudeDir }
        for dir in dirs {
            let clean = ProfileDiscovery.normalize(dir)
            guard !clean.isEmpty, seen.insert(ProfileDiscovery.matchKey(clean)).inserted else { continue }
            if let limits = usageCacheReader.limits(forClaudeDir: dir, isDefault: clean == defaultDir, now: now) {
                result.append(limits)
            }
        }
        return result
    }

    /// Which Claude login each profile's numbers belong to (profile folder -> tag), so a /login to another account
    /// never looks like a reset. The login is read (oauthAccount email only, hashed) only when the numbers could make
    /// an event. Also keeps this tick's numbers for the next comparison. workQueue.
    private func readClaudeLoginTags(_ claudeLimits: [ProfileLimits]) -> [String: String] {
        var tags: [String: String] = [:]
        var marks: [String: ProfileLimits] = [:]
        for limits in claudeLimits {
            if LimitLogin.needsCheck(previous: workClaudeLimitMarks[limits.profileDir], current: limits) {
                var dir = ProfileDiscovery.normalize(limits.profileDir)
                if dir.isEmpty { dir = ProfileDiscovery.normalize(paths.defaultClaudeDir) }
                let isDefault = dir == ProfileDiscovery.normalize(paths.defaultClaudeDir)
                if let email = identityReader.identity(forClaudeDir: dir, isDefault: isDefault, force: true)?.emailAddress,
                   let tag = LimitLogin.tag(email: email) {
                    tags[limits.profileDir] = tag
                }
            }
            marks[limits.profileDir] = limits
        }
        workClaudeLimitMarks = marks
        return tags
    }

    /// Codex: at most once a minute (or right away when the folder to read changes). Updates the two cached readings
    /// in `tickMemory` and returns the folder whose numbers `codexCache` holds. workQueue.
    /// Which folder: the one a running Codex session uses (a session started without CODEX_HOME
    /// uses ~/.codex). If sessions run in several folders, the active account's folder wins when it
    /// is one of them; otherwise the first in sorted order, so the row never flips between two.
    /// With no Codex running, the active account's Codex folder is read, so the row follows the switch.
    private func readCodexIfDue(_ processReport: ProcessReport, config cfg: Config, now: Date) -> String {
        let runningHomes = AccountRules.runningCodexHomes(
            sessionHomes: processReport.agents.filter { $0.kind == .codex }.map { $0.codexHome },
            serviceHomes: processReport.codexServices.filter { $0.openThreads > 0 }.map { $0.codexHome },
            defaultHome: paths.defaultCodexDir)
        let activeCodexHome = cfg.activeAccount.map {
            AccountRules.codexFolder(of: $0, defaultCodexHome: paths.defaultCodexDir)
        } ?? paths.defaultCodexDir
        let codexHome = AccountRules.codexFolderToRead(running: runningHomes, activeHome: activeCodexHome)
        // With two or more accounts the Now tab shows the active account's Codex card. When a session elsewhere decided
        // which folder is read above, the active account's own folder is read too, so its card does not vanish (and
        // its numbers reach the pause step below). Both reads are cached by the reader: unchanged files are not read.
        let ownCodexHome = AccountRules.activeCodexFolderToRead(readFolder: codexHome, active: cfg.activeAccount,
                                                                accounts: cfg.accounts,
                                                                defaultCodexHome: paths.defaultCodexDir)
        guard now.timeIntervalSince(tickMemory.lastCodexRead) >= 60 || codexHome != tickMemory.lastCodexHome
            || ownCodexHome != tickMemory.lastActiveCodexHome else { return codexHome }
        // Keep the last known numbers when nothing newer is found (they show "as of …").
        if let fresh = codexReader.readDetailed(codexHome: codexHome) {
            tickMemory.codexCache = fresh
        } else if let old = tickMemory.codexCache {
            // The folder has no numbers. The old ones belong to another folder: keep them only
            // while a Codex session still runs there, otherwise they describe no one.
            let oldKey = AccountRules.codexMatchKey(old.limits.profileDir)
            if oldKey != AccountRules.codexMatchKey(codexHome)
                && !runningHomes.contains(where: { AccountRules.codexMatchKey($0) == oldKey }) {
                tickMemory.codexCache = nil
            }
        }
        if let own = ownCodexHome {
            if let fresh = codexReader.readDetailed(codexHome: own) {
                tickMemory.activeCodexCache = fresh
            } else if let old = tickMemory.activeCodexCache,
                      AccountRules.codexMatchKey(old.limits.profileDir) != AccountRules.codexMatchKey(own) {
                // Another account's numbers (the active account changed): they are not this one's.
                tickMemory.activeCodexCache = nil
            }
        } else {
            tickMemory.activeCodexCache = nil
        }
        tickMemory.lastCodexRead = now
        tickMemory.lastCodexHome = codexHome
        tickMemory.lastActiveCodexHome = ownCodexHome
        return codexHome
    }

    /// Profiles: every 10 seconds (60 while memory is very tight), or right after something changed. Sets
    /// `workProfiles`. workQueue.
    private func discoverProfilesIfDue(_ processReport: ProcessReport, statuses: [StatusSnapshot], config cfg: Config,
                                       pressure: Pressure, now: Date) {
        guard TickPacing.profilesDue(last: tickMemory.lastProfileRefresh, now: now, dirty: tickMemory.profilesDirty,
                                     pressure: pressure) else { return }
        var seen = Set<String>()
        for agent in processReport.agents { if let dir = agent.configDir { seen.insert(dir) } }
        for status in statuses where !status.configDir.isEmpty { seen.insert(status.configDir) }
        // Every account's Claude folder is a profile, even before Claude Code has made files in it.
        for account in cfg.accounts { seen.insert(account.claudeDir) }
        let integration = claude
        workProfiles = profileDiscovery.discover(extraDirs: Array(seen), config: cfg) {
            integration.isConnected(profileDir: $0)
        }
        tickMemory.lastProfileRefresh = now
        tickMemory.profilesDirty = false
        // A profile first seen now may still run the old tend-*.sh scripts (see AppModel+Migration).
        migrateNewlySeenProfiles(workProfiles.map { $0.dir })
    }

    // MARK: - Applying results (main thread)

    private func apply(_ r: TickResult, activeCodexLimits activeCodex: ProfileLimits? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        if memory != r.memory { memory = r.memory }
        // Skip the write when nothing but the scan time changed (common: nothing happens in 2 s), so no
        // screen re-renders for nothing. The scan time alone is not shown anywhere.
        var sameAsBefore = r.report
        sameAsBefore.scannedAt = report.scannedAt
        if sameAsBefore != report { report = r.report }
        panelUI.pruneExpanded(agentPids: r.report.agents.map { $0.pid },
                              appNames: (r.report.aiApps + r.report.otherApps).map { $0.name },
                              origins: r.report.leftovers.map { $0.origin },
                              treeIds: serviceTreeIds(r.report)
                                + Set(r.leftBehind.map { $0.host }).map { LeftBehindGroup.id(forHost: $0) })
        if codexThreadOwners != r.threadOwners { codexThreadOwners = r.threadOwners }
        if sessions != r.sessions { sessions = r.sessions }
        if leakAlerts != r.leaks { leakAlerts = r.leaks }
        if claudeLimits != r.claudeLimits { claudeLimits = r.claudeLimits }
        if codexLimits != r.codexLimits { codexLimits = r.codexLimits }
        if activeCodexLimits != activeCodex { activeCodexLimits = activeCodex }
        if profiles != r.profiles { profiles = r.profiles }
        if statusLineProblems != r.statusLineProblems { statusLineProblems = r.statusLineProblems }
        // The memory hold, frozen commands and the memory notification come first (they need `report` and
        // `sessions` above, nothing below), so they go out before any other work of this tick on a slow Mac.
        let pauseNotified = applyMemoryPause(r.memoryPause)
        applyFreeze(r.freeze)
        applySubagents(r.subagents)
        // The memory notification, from the polled level the screen shows (not from the kernel's event). Left out
        // only when the "Agents paused" notification really went out in this tick: it replaces it (same id).
        checkPressureAlert(level: r.memory.pressure, now: r.now, pauseJustStarted: pauseNotified)
        // Notice a reset nobody announced, from the numbers just read (Usage/AppModel+Resets.swift).
        // After `profiles` is set, so the first tick already has the right labels.
        observeLimitResets(r)
        // The accounts' logins, read once soon after launch: ~/.claude's account is named from its login, and the
        // shared-login warning and the setup's folders step need them. No number waits for them.
        loadAccountIdentitiesIfNeeded()
        recordUsageHistory(r)   // the daily usage chart (Usage/AppModel+UsageHistory.swift)
        observeSpend(r)         // usage credits and sessions using tokens fast (Usage/AppModel+Spend.swift)
        analyticsTick(r)
        applySessionLimits(r.limitPauses, now: r.now)
        maintainGuards(profiles: r.profiles)
        askTick(profiles: r.profiles)
        lastPower = r.power
        if selfMemory != r.selfMemory { selfMemory = r.selfMemory }
        if let storage = r.selfStorage, selfStorage != storage { selfStorage = storage }
        if idleItems != r.idle { idleItems = r.idle }
        if leftBehind != r.leftBehind { leftBehind = r.leftBehind }

        sendNotifications(for: r)
        // The update check (cheap: the rules run at most once a minute).
        updateTick(now: r.now)
        // A Codex call Keel cannot classify that has waited a long time still reads "Working", but no
        // longer holds the Mac awake (countsAsWork is false), so Awake can let go.
        if r.sessions.contains(where: { $0.status == .working && $0.countsAsWork }) { lastAgentWork = r.now }
        refreshAwake(now: r.now)
        // After the lid-closed decision above: the check reads its state (see AppModel+LidCheck.swift).
        lidCheckTick()
        updateMenuBar(now: r.now)
        updateSampling()
        // The Claude email of each account changes only when someone logs in; looked at while the
        // panel is open (a stat per account, cached). While it is closed, reset detection reads it on
        // demand (see the tick), only when a profile's numbers could make an event.
        if panelOpen { refreshAccountDetails(full: false) }
        // A "still running" card for an app that has quit since goes away.
        dropQuitCardIfGone()
    }

    // MARK: - Shared helpers for the extension files

    /// Updates the config on the main thread and hands a copy to the work queue, which also saves it.
    func updateConfig(_ change: (inout Config) -> Void) {
        var copy = config
        change(&copy)
        guard copy != config else { return }
        config = copy
        applyConfigToProfiles()
        let snapshot = copy
        workQueue.async { [weak self] in
            self?.workConfig = snapshot
            self?.tickMemory.profilesDirty = true
            self?.configStore.save(snapshot)
        }
    }

    /// True while a process with this pid exists (signal 0 only checks; EPERM means it exists but belongs to
    /// someone else). Any thread.
    static func isProcessAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    /// Forces the next tick to re-read profiles (after Connect / Disconnect).
    func markProfilesDirty() {
        workQueue.async { [weak self] in self?.tickMemory.profilesDirty = true }
        refreshSoon()
    }

    /// Shows a short message for a few seconds (5 s; 12 s for an error, which a click also dismisses) and has
    /// VoiceOver read it. Pass `isError: true` for a failure the person has to act on ("Could not ...").
    func showToast(_ text: String, isError: Bool = false) {
        toast = text
        toastIsError = isError
        toastCounter += 1
        let mine = toastCounter
        platform.announce(text)
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 12 : 5)) { [weak self] in
            guard let self = self, self.toastCounter == mine else { return }
            self.dismissToast()
        }
    }

    /// Hides the toast now (a click on an error toast, or its timer).
    func dismissToast() {
        toast = nil
        toastIsError = false
    }

    /// Re-applies label / colour overrides immediately so editing feels instant.
    private func applyConfigToProfiles() {
        let home = paths.home
        let updated = profiles.map { profile -> ClaudeProfile in
            var p = profile
            p.label = config.profileLabels[p.dir] ?? ProfileDiscovery.defaultLabel(forDir: p.dir, home: home)
            if let color = config.profileColors[p.dir] { p.colorIndex = color }
            return p
        }
        if updated != profiles { profiles = updated }
    }
}
