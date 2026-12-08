// Presentation.swift
// Layer: Features (view models). Small shared types that views render.
// These are plain values: no UI framework imports, so they are easy to read and test. (ConfirmRequest.listDetails
// only calls the static ConfirmCard.folded helper; nothing here draws.)
import Foundation
import KeelCore

/// The four main tabs of the panel.
enum PanelTab: String, CaseIterable, Identifiable {
    case now
    case memory
    case workspace
    case library

    var id: String { rawValue }

    /// The tab as usage stats name it.
    var analyticsTab: AnalyticsTab {
        switch self {
        case .now: return .now
        case .memory: return .memory
        case .workspace: return .workspace
        case .library: return .library
        }
    }

    /// The word on the tab bar. Only this changes with the wording: the case names, raw values and the
    /// analytics ids stay "now", "memory", "workspace" and "library".
    var title: String {
        switch self {
        case .now: return "Now"
        case .memory: return "Memory"
        case .workspace: return "Cleanup"
        case .library: return "Skills"
        }
    }

    /// One plain line under the top of the tab, always visible. nil for a tab that draws its own summary.
    var subtitle: String? {
        switch self {
        case .now: return "What your agents are doing and how much of your limits is left."
        case .memory: return "What is using your Mac's memory, and what agents left running."
        case .workspace: return "Old copies of your projects that agents made (git worktrees), and the space they use."
        case .library: return nil
        }
    }
}

/// How strongly a number should be highlighted. Views map this to colours.
enum Tone: Equatable {
    case neutral
    case good
    case warn
    case crit

    /// Neutral under 70 %, warning from 70 %, critical from 90 %.
    static func forPercent(_ percent: Double) -> Tone {
        if percent >= 90 { return .crit }
        if percent >= 70 { return .warn }
        return .neutral
    }
}

/// One segment of a segmented choice ("30 min | 1 hour | 2 hours"), rendered by SegmentedChoice.
struct ChoiceModel: Identifiable {
    var id: String
    var title: String
    var isSelected: Bool
    /// Tooltip for the segment (the tab bar shows its keyboard shortcut here). nil: none.
    var help: String? = nil
    /// A danger choice ("Delete for good"): its words are red and, once chosen, its pill is tinted red with a small
    /// warning sign (SegmentedChoice). Pair it with a `spoken` label that says why in words.
    var isDestructive: Bool = false
    /// What VoiceOver reads for the segment ("Delete for good, permanent"). nil: the title.
    var spoken: String? = nil
}

/// A question the user must answer before anything destructive happens.
struct ConfirmRequest {
    var title: String
    var message: String
    /// Bullet list of exactly what will happen / to what.
    var details: [String]
    var confirmLabel: String
    var onConfirm: () -> Void
    /// Draws the confirm button in the "crit" colour (removing protected work, stopping processes).
    var isDestructive: Bool = false
    /// Cannot be undone (deleting for good): the title is red too, after a small warning sign. Use with
    /// `isDestructive`. The Trash's card stays neutral.
    var isPermanent: Bool = false
    /// Usage stats (opt-in): the event sent when this card is shown, and the one sent when it is cancelled.
    /// Both nil for a card that is not part of a funnel. `AppModel.requestConfirm` / `cancelConfirm` send them.
    var shownEvent: AnalyticsEvent? = nil
    var cancelEvent: AnalyticsEvent? = nil
    /// A second way to say yes, drawn as a secondary button left of the confirm button ("Turn on and keep it").
    /// nil (the usual case): only Cancel and the confirm button. Both closures run after the slot is emptied.
    var alternateLabel: String? = nil
    var onAlternate: (() -> Void)? = nil
    /// Return presses Cancel instead of the confirm button (ConfirmCard.cancelIsDefault). Use with `isDestructive`,
    /// for a card where a stray Return would end someone's work (restarting an editor with agent sessions in it).
    var cancelIsDefault: Bool = false
}

extension ConfirmRequest {
    /// A list of this many lines or fewer is shown open under the card's one sentence, so the user sees
    /// exactly what will happen before confirming.
    static let openListLimit = 5

    /// The `details` of a confirm card that lists things (processes, worktrees): open when there are
    /// `openListLimit` or fewer, behind a closed "Details" fold when there are more (the count and the
    /// amount are already in the question). `extra` lines (the technical ones: what Keel really runs)
    /// always come last, inside the same list or fold.
    static func listDetails(_ lines: [String], extra: [String] = []) -> [String] {
        let all = lines + extra
        return lines.count <= openListLimit ? all : ConfirmCard.folded(all)
    }
}

/// The card that stays visible after a stop: "2 didn't stop. Force quit?"
struct SurvivorCard: Equatable {
    var title: String
    /// "name · PID 123" lines, so the user sees exactly what Force quit will signal.
    var lines: [String]
    var buttonLabel: String
    var targets: [StopTarget]
    /// The word on the button that closes the card ("Dismiss"; "Leave it" for an app that did not quit).
    var dismissLabel: String = "Dismiss"
    /// Set when the card is about an app that did not quit after being asked: its button then asks to
    /// confirm and force quits the app's main process, instead of signalling `targets`.
    var quitApp: AppQuitRequest? = nil
    /// Usage stats: the kind of stop that left these survivors, so a force quit is counted the same way.
    var analyticsScope: AnalyticsStopScope = .process
}

/// Which running app a Quit is about. The App layer finds it by the pid of its main process, which the
/// Memory tab picks using the bundle identifier (never by "the first process that came with that bundle path").
struct AppQuitTarget: Equatable {
    /// The app's .app folder ("/Applications/1Password.app").
    var bundlePath: String
    /// Its CFBundleIdentifier, nil when it could not be read.
    var bundleId: String?
    /// The pid of its main process, nil when the scan did not see one.
    var mainPid: Int32?
}

/// What happened when Keel asked an app to quit, or force quit it.
enum AppSignalResult: Equatable {
    /// The request went out.
    case sent
    /// No running app matched.
    case notFound
    /// The app was found, but macOS did not deliver the request.
    case refused
}

/// A Quit that was asked for and what is needed to check it and, if it did not work, to force it.
struct AppQuitRequest: Equatable {
    /// "1Password".
    var name: String
    var target: AppQuitTarget
    /// The main process as a stop target: its pid, start time and name are re-checked before Force quit.
    var main: StopTarget?
    /// What the whole app holds now ("freed 117 MB" when it quits).
    var bytes: UInt64
    /// Every listed process of the app (members and hidden targets), to say what quitting really freed.
    var members: [StopTarget] = []
    /// Terminal / iTerm2: the force quit confirm repeats the warning and the sessions.
    var isTerminal: Bool = false
    var sessionLines: [String] = []
}

/// Whether the menu bar icon should show a dot.
enum Attention: Equatable {
    case none
    case warning
    case critical
}

/// One tool / account in the menu bar: its badge and the tighter of its two limits.
struct MenuBarUsage: Equatable {
    var badge: AgentBadge
    var percent: Int
    /// neutral below 70 %, warn from 70 %, crit from 90 % (the number is also always shown).
    var tone: Tone
    /// The account colour the badge is filled with (an index into the profile palette, as in Settings >
    /// Accounts); nil draws it in the one-colour ink. Set by `badgeColorIndex`. Never colours the number.
    var colorIndex: Int? = nil

    /// Which account colour a badge in the menu bar gets, or nil for the ink. Only a Claude badge (filled)
    /// that has an account colour, only while there are two or more accounts to tell apart (the menu bar shows the
    /// account in use; its colour says which one it is), and only with Settings > Appearance > "Colour account
    /// badges in the menu bar" on. Codex has no account colour and stays ink. The letter stays, so colour is never
    /// the only way to tell the accounts apart.
    static func badgeColorIndex(style: AgentBadge.Style, colorIndex: Int?, accountsToTellApart: Int,
                                enabled: Bool) -> Int? {
        guard enabled, accountsToTellApart >= 2, style == .filled else { return nil }
        return colorIndex
    }
}

/// Everything the menu bar item needs to draw itself.
struct MenuBarState: Equatable {
    /// The account in use: its Claude badge and its Codex badge with known limits, in UsageProvider order (owner's
    /// decision 3: never another account's; another account shows only through the needs-you mark and the tooltip).
    var usages: [MenuBarUsage] = []
    /// How many more providers exist than are drawn ("+1"). Always 0 now that only the account in use is drawn; kept
    /// because MenuBarIcon still draws a "+N" when it is set.
    var moreCount: Int = 0
    /// "Claude Code · Work: 5 h 86%, week 40%" lines for the tooltip.
    var tooltip: String = ""
    var attention: Attention = .none
    /// "AI limits" (a badge and percentage per account) or "Memory" (three blocks).
    var mode: MenuBarMode = .limits
    /// Fraction of RAM in use, for the memory icon.
    var memoryFraction: Double = 0
    var pressure: Pressure = .normal
}

/// Everything one background sampling pass produced, handed to the main thread in one piece.
struct TickResult {
    var now: Date
    var memory: MemorySnapshot
    var report: ProcessReport
    var sessions: [AgentSession]
    var leaks: [LeakAlert]
    var claudeLimits: [ProfileLimits]
    var codexLimits: ProfileLimits?
    var profiles: [ClaudeProfile]
    var power: PowerState
    /// Keel's own memory footprint.
    var selfMemory: UInt64
    /// Keel's own disk use; nil on ticks where it was not re-measured (once a minute).
    var selfStorage: SelfStorage?
    /// The "Idle for a while" list for this tick.
    var idle: [IdleItem]
    /// The session behind each Codex conversation (lowercased thread id -> session key).
    var threadOwners: [String: String] = [:]
    /// What Codex's latest rate-limit line said, with its plan, limit id and window lengths (the
    /// detail that silent reset detection compares). `codexLimits` is `codexReading?.limits`.
    var codexReading: CodexUsageReading? = nil
    /// The login tag of each Claude profile folder (a hash of the account email), for the profiles whose
    /// numbers could make a reset event this tick. Keyed by `ProfileLimits.profileDir`.
    var claudeLoginTags: [String: String] = [:]
    /// Session limits: the pauses that hold after this tick (empty when the feature is off).
    var limitPauses: [LimitPause] = []
    /// "Pause agents when memory is tight": whether agents are held after this tick, and what just changed
    /// (see SessionLimits/AppModel+MemoryPause.swift).
    var memoryPause = MemoryPauseTick()
    /// "Also freeze running commands": how many are frozen after this tick and what just changed (see
    /// SessionLimits/AppModel+Freeze.swift).
    var freeze = FreezeTick()
    /// The running subagents per session key, judged this tick (Sessions/AppModel+Subagents.swift).
    var subagents: [String: [SubagentReport]] = [:]
    /// What the usage-credits and token-burn step needs (Usage/AppModel+Spend.swift): status snapshots, stop events,
    /// the Codex conversations with their rollout times, the Codex folder read.
    var spend = SpendTickSources()
    /// Claude folders whose status line does not reach Keel, and why (Now/AppModel+StatusLineCheck.swift).
    var statusLineProblems: [String: StatusLineProblem] = [:]
    /// Editor chats the editor left behind (Memory/AppModel+LeftBehind.swift).
    var leftBehind: [LeftBehindSession] = []
}

/// Things only the operating system layer can do. The App layer implements this; view models
/// call it without knowing about AppKit. All methods are called on the main thread.
protocol PlatformActions: AnyObject {
    /// Shows a folder picker and returns the chosen path (nil if cancelled).
    func chooseFolder(completion: @escaping (String?) -> Void)
    func revealInFinder(path: String)
    /// Shows a Save dialog (Library > Export…) and returns the chosen file (nil if cancelled).
    func chooseSaveLocation(suggestedName: String, completion: @escaping (URL?) -> Void)
    /// Shows an Open dialog for one file with one of these extensions ("json") and returns it
    /// (nil if cancelled).
    func chooseFile(allowedExtensions: [String], completion: @escaping (URL?) -> Void)
    /// Jump: brings forward what `target` names for the session whose root is `pid` (KeelCore `JumpTargetRules`): the
    /// exact tab in Terminal or iTerm2, another terminal app, an editor's window for the session's folder, or an app.
    /// Returns false when the app could not be found (and always for `.none`, which callers never pass).
    func jump(to target: JumpTarget, pid: Int32) -> Bool
    /// Opens a new window in Terminal or iTerm2 (`launch.app`), types `launch.command` into its shell
    /// (it sets CLAUDE_CONFIG_DIR and CODEX_HOME for one account) and names the tab `launch.title`.
    func openTerminal(_ launch: TerminalLaunch)
    /// The same, and `completion(false)` on the main thread when macOS did not let Keel open the window (a refused or
    /// unanswered Automation prompt, or the app failed), so a sign-in that never starts can be explained.
    func openTerminal(_ launch: TerminalLaunch, completion: @escaping (Bool) -> Void)
    /// True when iTerm2 is installed (decides whether "Automatic" and "iTerm2" may use it).
    func isITerm2Installed() -> Bool
    /// The code editors from `EditorApp.known` that are running now (VS Code, Cursor, Windsurf ...).
    func runningEditors() -> [EditorApp]
    /// Quits an editor the polite way (like Cmd-Q: it may ask about unsaved files) and opens it again
    /// once it has quit. `completion(true)` when it reopened; false when it did not quit within a
    /// minute or could not be found. Called back on the main thread.
    func restartEditor(_ editor: EditorApp, completion: @escaping (Bool) -> Void)
    /// Puts plain text on the clipboard (Settings → Accounts, "Copy line").
    func copyToClipboard(_ text: String)
    /// Opens an https address in the default browser (Download for a new version, and Star on GitHub).
    /// The model only passes addresses it checked to be https.
    func openURL(_ url: URL)
    /// The title of every tab of Terminal ("Terminal") or iTerm2 ("iTerm2"), as a map from the tab's
    /// terminal device ("/dev/ttys003") to its raw title. nil when it was not asked or not answered:
    /// the app is not running, or Keel has not yet been allowed to control it by a Jump (this call
    /// never brings up the macOS Automation prompt). EXCEPTION to the main-thread rule above: it is
    /// called from the work queue, and `completion` runs on a background queue. Titles are for the
    /// panel only: never save them or put them in a notification.
    func terminalTabTitles(host: String, completion: @escaping ([String: TerminalTab]?) -> Void)
    /// At launch: the notification delegate and the button sets. Asks for nothing.
    func prepareNotifications()
    /// Asks macOS to allow notifications when it was never asked (the setup's "Know when an agent needs me" goal,
    /// or Allow in Settings > Alerts and prompts); otherwise answers with what it already said. The completion
    /// runs on the main thread.
    func requestNotificationPermission(completion: @escaping (NotificationPermission) -> Void)
    /// Reads what macOS says about Keel's notifications now (on, off, banners off, not asked, or unavailable without
    /// an app bundle) and remembers it in `lastNotificationStatus`. The completion runs on the main thread.
    func notificationStatus(completion: @escaping (NotificationStatus) -> Void)
    /// The answer of the last `notificationStatus` read; nil before the first one.
    var lastNotificationStatus: NotificationStatus? { get }
    /// Settings > Alerts and prompts > "Send a test notification": one real banner through the same path as every
    /// other notification ("Keel test: notifications work", time-sensitive like "needs you"). Asks macOS first when
    /// it was never asked. The completion (main thread) says whether macOS took it.
    func sendTestNotification(completion: @escaping (NotificationTestResult) -> Void)
    /// Opens System Settings > Notifications (at Keel where macOS supports it).
    func openNotificationSettings()
    /// Opens System Settings > Privacy & Security > Files and Folders (the Cleanup tab's blocked-folder card).
    func openFilesAndFoldersSettings()
    /// Keel's own bundle identifier ("app.keel.mac"); nil when it runs without an app bundle (`swift run`).
    var ownBundleIdentifier: String? { get }
    /// The Cleanup tab's "Ask again": runs `/usr/bin/tccutil reset <service> <Keel's own bundle id>` (no shell,
    /// off the main thread) so macOS forgets its earlier answer for that place and asks again at the next read.
    /// Only the services in `FolderAccessRules.resettableServices`, never another app's bundle id. `completion`
    /// (main thread) gets nil when it worked, else a few words on why not.
    func resetFolderAccess(service: String, completion: @escaping (String?) -> Void)
    func notify(id: String, title: String, body: String, cooldown: TimeInterval)
    /// Like `notify`, with a "Review leftovers" action button. Choosing it opens the panel.
    func notifyLeftovers(id: String, title: String, body: String, cooldown: TimeInterval)
    /// Like `notify`, with a "Review" action button that opens the panel on the Memory tab at the
    /// "Idle for a while" section. Nothing is stopped from the notification itself.
    func notifyIdle(id: String, title: String, body: String, cooldown: TimeInterval)
    /// Like `notify`, with a "Review" action button that opens the panel on the Now tab, where the
    /// "your Mac slept" card is.
    func notifySleep(id: String, title: String, body: String, cooldown: TimeInterval)
    /// Like `notify`, with a "Resume" action button (limit-pause ids "limitpause:<target>"). Choosing it lifts that
    /// pause without opening the panel; the app layer calls back `AppModel.resumeLimitPause(id:)`.
    func notifyLimitPause(id: String, title: String, body: String, cooldown: TimeInterval)
    /// A permission request an agent made ("Answer permission prompts in Keel", ids "ask:<request id>"). With `canAllow`
    /// the banner has Allow and Deny buttons; without it (the text is too long to read in a banner) only Deny, and
    /// a click on the body opens the panel. The buttons call back `AppModel.answerAsk(id:answer:place:)` without
    /// opening the panel.
    func notifyAsk(id: String, title: String, body: String, canAllow: Bool)
    /// Takes a delivered or waiting notification away (a permission request that was answered elsewhere).
    func removeNotification(id: String)
    /// Asks VoiceOver to read `text` (toasts). Does nothing while VoiceOver is off.
    func announce(_ text: String)
    /// True when at least one screen that is not the Mac's built-in display is online.
    func hasExternalDisplay() -> Bool
    /// Starts telling the app when the Mac is about to sleep and when it has woken. Both closures run
    /// on the main thread. Calling it again replaces the earlier watch.
    func startSleepWatch(onWillSleep: @escaping () -> Void, onDidWake: @escaping () -> Void)
    /// Removes the sleep and wake observers. Safe to call more than once.
    func stopSleepWatch()
    /// Opens a folder in Terminal.app (no Automation permission needed). False if Terminal is missing.
    func openFolderInTerminal(path: String) -> Bool
    /// The bundle identifier in the Info.plist of the app at this path, nil when it cannot be read.
    func bundleIdentifier(atPath path: String) -> String?
    /// The pid macOS lists for the app (same bundle id, same .app folder, or the only instance), nil when none.
    func runningAppPid(bundleId: String?, bundlePath: String) -> Int32?
    /// Asks the running app to quit the normal way, like Cmd-Q (it may ask to save, or hide instead).
    /// `.notFound` when no running app has the pid of `target.mainPid`; `.refused` when macOS did not deliver the request.
    func askToQuit(_ target: AppQuitTarget) -> AppSignalResult
    /// True while the main process Keel asked is still running (not any other instance of the app).
    func isRunning(_ target: AppQuitTarget) -> Bool
    /// Ends the app at once (forceTerminate), only the exact main process Keel checked.
    func forceQuit(_ target: AppQuitTarget) -> AppSignalResult
    /// The old Tend app (bundle id app.tend.mac, before v0.9.0): the copies that are running (never Keel
    /// itself) and the .app folders macOS knows for that id that still exist.
    func legacyAppInstances() -> (running: [MigrationRules.LegacyAppInstance], installed: [String])
    /// Tells the app when a copy of the old Tend app starts (true) or quits (false). Runs on the main
    /// thread. Calling it again replaces the earlier watch.
    func startLegacyAppWatch(_ handler: @escaping (_ running: Bool) -> Void)
    /// Removes that watch. Safe to call more than once.
    func stopLegacyAppWatch()
    /// What Open at login is doing now, read from the system (and the fallback launch agent file).
    var loginItemStatus: LoginItemStatus { get }
    /// Turns Open at login on or off and reads the real state back. The login item calls only talk to
    /// ServiceManagement and a small file, so (EXCEPTION to the main-thread rule above) the app calls
    /// this and `healLoginItem` from the action queue; the answer is used on the main thread.
    func setLoginItem(enabled: Bool) -> LoginItemResult
    /// At launch: when the user wanted Open at login and the system record is lost or points at another
    /// copy or an older build of the app (`storedStamp`), registers again. Returns nil when nothing needed
    /// doing. Same queue rule as above.
    func healLoginItem(wantsOpenAtLogin: Bool, storedPath: String?, storedStamp: String?) -> LoginItemResult?
    /// The running build (CFBundleVersion, executable date and size), stored with the path after a good
    /// registration. One file stat; may be called from the action queue too.
    var loginItemBuildStamp: String? { get }
    /// Opens System Settings > General > Login Items (where a login item waiting for approval is allowed).
    func openLoginItemsSettings()
    /// Opens a folder in a Finder window (the Applications folder).
    func openFolder(path: String)
    func quit()
    /// Closes the panel because another app is coming forward (Jump, Finder, Terminal).
    func closePanel()
    /// Runs one shell command as root after the macOS admin password prompt (`prompt` is the line under
    /// it). Only lid-closed mode uses this, with the constant commands built by `LidModeCommand`. The
    /// command runs in a child `osascript` process with a clean environment, so nothing blocks the main
    /// thread; `completion` is called once, on the main thread. There is no time limit: the user is typing
    /// a password. Only one admin command runs at a time (a second answers `.busy`).
    func runAdminShell(_ command: String, prompt: String, completion: @escaping (Result<Void, AdminError>) -> Void)
    /// Closes the password prompt that `runAdminShell` opened (the child process is ended), if any. The
    /// completion of that call then answers `.cancelled`. Safe to call when nothing is open.
    func cancelAdminShell()
}

/// What macOS says about Keel's notifications, as Settings > Alerts and prompts shows it (the first row). Read when
/// Keel starts, when the panel or Settings opens, when Keel becomes the active app and after a permission answer.
enum NotificationStatus: Equatable {
    /// Allowed, with banners or alerts.
    case on
    /// Allowed, but the style is None (or quiet delivery): they reach Notification Center without a banner.
    case bannersOff
    /// Switched off for Keel in System Settings.
    case off
    /// macOS has not been asked yet (it is asked from the setup's goal, the first notification, or Allow here).
    case notAsked
    /// No app bundle (`swift run`): notifications cannot work at all.
    case unavailable

    /// The row's title.
    var title: String {
        switch self {
        case .on: return "Notifications are on"
        case .bannersOff: return "Notifications are on without banners"
        case .off: return "Notifications are off for Keel"
        case .notAsked: return "Notifications: not asked yet"
        case .unavailable: return "Notifications are unavailable"
        }
    }

    /// The quiet line under it; nil when the title says it all.
    var caption: String? {
        switch self {
        case .on:
            return nil
        case .bannersOff:
            return "Keel's alert style is None, so alerts only land in Notification Center. Choose Banners or Alerts for Keel in System Settings."
        case .off:
            return "Keel can't tell you when an agent needs you. Turn them on for Keel in System Settings > Notifications."
        case .notAsked:
            return "macOS asks the first time Keel has something to tell you. Allow now so that first alert isn't missed."
        case .unavailable:
            return "They only work when Keel runs as Keel.app, not as a bare executable (swift run)."
        }
    }

    /// The button next to it; nil when there is nothing to do.
    var action: NotificationStatusAction? {
        switch self {
        case .off, .bannersOff: return .openSystemSettings
        case .notAsked: return .allow
        case .on, .unavailable: return nil
        }
    }
}

/// The button of the notification status row.
enum NotificationStatusAction: Equatable {
    /// Opens System Settings > Notifications.
    case openSystemSettings
    /// Asks macOS now (the same question as the setup's "Know when an agent needs me").
    case allow

    var title: String {
        switch self {
        case .openSystemSettings: return "Open System Settings"
        case .allow: return "Allow"
        }
    }
}

/// How "Send a test notification" went.
enum NotificationTestResult: Equatable {
    /// macOS took the banner. Whether it showed is up to Focus and the notification style, which Keel cannot see.
    case sent
    /// Notifications are off for Keel (or the person just said no to the macOS question).
    case off
    /// No app bundle (`swift run`).
    case unavailable
    /// `UNUserNotificationCenter.add` failed: its error, in macOS's words.
    case failed(String)

    /// The line under the button.
    var line: String {
        switch self {
        case .sent: return "Sent. If you didn't see it, check Focus or Notification settings."
        case .off: return "Not sent: notifications are off for Keel. Turn them on in System Settings."
        case .unavailable: return "Not sent: notifications only work when Keel runs as Keel.app."
        case .failed(let reason): return "Not sent. macOS said: \(reason)"
        }
    }
}

/// Why an admin command did not run to the end.
enum AdminError: Error, Equatable {
    /// The user closed the password prompt (AppleScript error -128), or Keel closed it.
    case cancelled
    /// The command did not start because another admin prompt is open, or because the script found a
    /// lid-closed watchdog already running (it exits with status 5 and changes nothing).
    case busy
    /// Anything else: the AppleScript error number and a short fixed message (never the command itself).
    case failed(code: Int, message: String)
}

/// Whether Keel opens at login. `needsApproval` means macOS wants the user to allow it in
/// System Settings > General > Login Items. `launchAgent` means macOS did not accept the login item and
/// the fallback file in ~/Library/LaunchAgents does the job.
enum LoginItemStatus: Equatable {
    case enabled
    case off
    case needsApproval
    case launchAgent

    /// True when Keel will open at the next login (the switch shows on).
    var isOn: Bool { self == .enabled || self == .launchAgent }
}

/// The state after a login item change or repair, and the sentence to show when something went wrong.
struct LoginItemResult: Equatable {
    var status: LoginItemStatus
    var error: String?
}

/// A flag that background work can check to see whether it should stop early.
final class CancelToken {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
