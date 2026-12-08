// Config.swift
// Layer: KeelCore / Core / models.
// User settings persisted as JSON by ConfigStore. The decoder is tolerant: every field is
// optional in the file, so older or hand-edited files never fail to load.
import Foundation

/// What the menu bar icon draws.
public enum MenuBarMode: String, Codable, Equatable {
    /// Two rings: weekly and 5-hour AI usage limits.
    case limits
    /// Three stacked blocks that fill as memory is used.
    case memory
}

/// Which memory level triggers the notification: `off` (none), `critical` ("When very tight") or
/// `elevated` ("When it gets tight"). Files written before `off` existed hold only the last two, which
/// still decode; an unknown value falls back to the default in `Config.init(from:)`.
public enum WarnLevel: String, Codable, Equatable {
    case off
    case elevated
    case critical
}

/// Which look the panel uses. Match system is the default (follows macOS light / dark).
/// This only styles Keel's own windows; the menu bar icon always follows the menu bar.
public enum AppearanceMode: String, Codable, Equatable, CaseIterable {
    case dark
    case light
    /// Follow the macOS light / dark setting.
    case system
}

/// Decodes one value of `linkedFolders` or `ignoredFolders`, or nil when it is not text, so one bad entry does not cost the others.
private struct LossyText: Decodable {
    let value: String?

    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(String.self)
    }
}

/// Decodes one entry of `accounts`, or nil when that entry is unusable, so one bad entry in a
/// hand-edited config.json does not cost the user the others.
private struct LossyAccount: Decodable {
    let value: Account?

    init(from decoder: Decoder) throws {
        value = try? Account(from: decoder)
    }
}

public struct Config: Equatable, Codable {
    /// Allowed idle thresholds in minutes: 30 min, 1 hour (default), 2 hours.
    public static let idleChoices = [30, 60, 120]

    /// nil means "use the default folders that exist".
    public var scanRoots: [String]?
    public var staleDays: Int
    /// What happens to the folder of an old worktree that is removed (the Cleanup tab's "Move to Trash | Delete for
    /// good"): moved to the Trash (default) or deleted right away. Only a choice the person made is kept, see
    /// `worktreeRemovalChosen`.
    public var worktreeRemoval: WorktreeRemovalMode
    /// True once the person picked a removal mode on the Cleanup tab. Files written before this key existed always
    /// held `"delete"` (the old default was saved with every other setting), so a stored "delete" cannot tell a
    /// choice from the default: without this key the mode decodes as the Trash, the safer side. A person who did
    /// choose Delete for good picks it once more, and from then on it is kept.
    public var worktreeRemovalChosen: Bool
    /// The Cleanup tab's "Delete merged PR branches (git branch -d)" tick box. Off by default: removing an old
    /// worktree only removes its folder (and git's record of it) and every branch stays. When on, a fully merged
    /// branch of a removed worktree is also deleted with `git branch -d` (never -D, never the default branch).
    public var deleteMergedBranches: Bool
    public var leakThresholdGB: Int
    public var awakeBatteryFloor: Int
    /// Profile dir -> custom label.
    public var profileLabels: [String: String]
    /// Profile dir -> colour index 0...2.
    public var profileColors: [String: Int]
    /// How long a process must be idle (and abandoned) before it counts as a leftover.
    public var idleMinutes: Int
    public var menuBarMode: MenuBarMode
    public var warnAt: WarnLevel
    /// Match system (default), Dark or Light. Older config files have no value and get Match system.
    public var appearance: AppearanceMode
    /// "Tell me about idle processes": one notification when things have sat idle for a while and
    /// hold memory. On by default; older files have no value and get the default.
    public var notifyIdle: Bool
    /// "Tell me when an agent finishes": a notification when a Claude Code or Codex turn ends.
    /// Off by default.
    public var notifyFinished: Bool
    /// "Tell me when usage limits reset early": a notification when Codex or Claude usage falls back
    /// before its window was due (see Usage/ResetDetector). On by default.
    public var notifyLimitReset: Bool
    /// "Also tell me about scheduled resets": the same notification for a window that ended on time.
    /// Off by default; it only applies while `notifyLimitReset` is on.
    public var notifyScheduledReset: Bool
    /// The accounts (a Claude folder plus its Codex folder, a name and a colour). Empty until the
    /// first launch makes the Default account (see AccountRules.migrate); the rest are added by the person.
    public var accounts: [Account]
    /// Which account new terminals use. nil or an unknown id means the default account.
    public var activeAccountId: String?
    /// Claude folders that are NOT accounts but count as one ("Part of <account>" in the setup's folders step or in
    /// Settings > Accounts > Other Claude folders): folder path -> account id. Their sessions and limits show under that
    /// account (one card, one set of limits). Keel never touches the folder. Older files get none; entries that are
    /// not text, or have an empty folder or id, are dropped on their own (see ClaudeFolderLinks).
    public var linkedFolders: [String: String]
    /// Claude folders the person chose Ignore for (the setup's folders step, or Settings > Accounts > Other Claude
    /// folders): Keel leaves them alone, counts them as no account and does not ask about them again. Kept apart from
    /// "not chosen yet" (a folder in neither list), so Settings counts only the folders nobody decided on. Folder paths
    /// without a trailing slash. Older files get none: an Ignore chosen before this list existed counts as not chosen.
    public var ignoredFolders: [String]
    /// The setup steps the person has been through, by their fixed ids ("goals", "folders", "backup", "changes",
    /// "done"; `OnboardingModel.Screen.id`), so a later version can show only a step that is new (Onboarding/
    /// SetupSteps.swift). An id is added when the person gets past that step. Ids this version does not know are kept
    /// as they are. Files without the list get one from `onboardingDone` and the old `foldersReviewed` key
    /// (`SetupSteps.migratedSeen`): an update from Keel 1.0.0 shows the folders step (when it applies) and the backup
    /// step only.
    public var setupStepsSeen: [String]
    /// "Apps opened from the Dock follow the switch": the switch also runs `launchctl setenv`.
    /// Off by default.
    public var appsFollowSwitch: Bool
    /// Which terminal app "Open terminal" uses. Automatic = Terminal unless iTerm2 hosts more sessions.
    public var terminalChoice: TerminalChoice
    /// Accounts the person keeps on one Claude login on purpose ("Keep both" on the same-login warning). One entry per
    /// group: the folders' match keys, sorted and joined with "|" (`SameLoginRules.key`). No email is saved. A group
    /// that gains another folder gets a new key, so it warns again.
    public var keptSameLogins: [String] = []
    /// "Show the account in terminal tab titles" (off by default): tabs read "Personal · fix-login" in terminals Keel
    /// sets up (TabTitleRules).
    public var accountInTabTitles: Bool = false
    /// Settings > Memory > "Stop chats editors left behind" (off by default): Keel stops by itself the editor chats it
    /// is sure about once they have been quiet for 10 minutes (Leftovers/LeftBehindAutoStop). Older files get off.
    public var stopLeftBehindAutomatically: Bool = false
    /// "Keep my CLAUDE_CONFIG_DIR for <Default>": the user's own shell file or launchd sets CLAUDE_CONFIG_DIR to the
    /// default folder, and they chose (on the confirm card of "New terminals use the selected account") that the
    /// default account keeps that value instead of unsetting it. Off by default; older files get off.
    public var defaultAccountKeepsConfigDir: Bool
    /// The text that value had when it was kept, exactly as the variable holds it ("/Users/me/.claude"): Claude Code
    /// hashes it as written, so Keel never cleans it. nil: none kept.
    public var defaultAccountConfigDir: String?
    /// "Keep running with the lid closed (asks for your password)". Off by default. It can only be
    /// true once `lidModeWarned` is true: a hand-edited file cannot switch it on without the card.
    public var lidModeEnabled: Bool
    /// True once the user accepted the warning card for lid-closed mode.
    public var lidModeWarned: Bool
    /// The longest a lid-closed run lasts: 1 through 8 hours, 4 by default.
    public var lidModeHours: Int
    /// True from the moment Keel asks for the password to start a lid-closed run until a read of
    /// `pmset -g` has shown normal sleep back (or the run was refused). If Keel finds sleep still off
    /// while this is true, a run did not end normally and the warning is firm. Saved to disk so a
    /// crash or a restart does not forget it.
    public var lidRunOpen: Bool
    /// Ids of the accounts whose name the user has confirmed ("Name your current setup": Save name or
    /// Keep). An account whose label is still the one Keel chose and whose id is not here gets the card.
    /// Ids only: no email, no folder. Older files have no value and get an empty list.
    public var confirmedAccountNames: [String]
    /// True once the one-time upgrade to 0.5.3 has marked as named the non-default accounts whose folder
    /// has a saved profile name (see AccountRules.seededConfirmedNames). Older files get false.
    public var confirmedNamesSeeded: Bool
    /// Session limits (v0.7.0): pause an agent near a usage limit or a per-conversation budget. Off by
    /// default; older files have no value and get the defaults (see SessionLimits/SessionLimitSettings).
    public var sessionLimits: SessionLimitSettings
    /// "Check for updates" (v0.8.0): once a day Keel asks one small file whether a newer version exists.
    /// On by default; off means no request at all. Older files have no value and get the default.
    public var checkForUpdates: Bool
    /// True once the first setup was finished or skipped (v0.9.0). Older files have no value and get false, so people
    /// upgrading from Tend see it once too. It decides between the first setup (the panel opens by itself, every step)
    /// and, once it is true, the steps not seen yet (`setupStepsSeen`). "Run setup again" in Settings and the menu bar
    /// icon's menu leaves it as it is (the replay lives in memory).
    public var onboardingDone: Bool
    /// "Open at login" as the user last chose it (v0.9.1). Kept apart from what macOS says, so Keel can
    /// put the login item right at launch when the system lost it. Older files get false.
    public var openAtLogin: Bool
    /// The app path (`Bundle.main.bundleURL.path`) at the last good login item registration. When it differs
    /// from the running path, the app was moved or replaced and Keel registers again. nil: none recorded.
    public var loginItemPath: String?
    /// The build of the app at that registration (`LoginItemRules.buildStamp`: version, executable date and
    /// size). A rebuilt or replaced app at the same path gets a new ad-hoc signature, and macOS may keep
    /// saying "enabled" for a record that no longer opens it; a different stamp makes Keel register once
    /// more. nil: none recorded (older files).
    public var loginItemStamp: String?
    /// Anonymous usage stats (see Analytics/): nil = never asked, false = declined, true = opted in. Nothing is
    /// ever queued or sent unless it is true, and nothing is even kept for sending once it is false. Older
    /// files have no value and get nil.
    public var analyticsConsent: Bool?
    /// "Pause agents when memory is tight": hold working agents while the memory pressure is at the chosen
    /// level (see SessionLimits/MemoryPauseRules). Off by default; older files have no value and get off.
    public var pauseOnMemory: MemoryPauseSetting
    /// "Also freeze running commands" (under the memory pause choice): while a memory hold is active and the
    /// pressure is Very tight, the commands the working agents started are frozen (SIGSTOP) and continued when
    /// memory recovers (see Memory/FreezeRules). Off by default; older files have no value and get false.
    public var freezeCommandsOnMemory: Bool
    /// "Answer permission prompts in Keel" (Settings > Notifications): while on, a permission request of Claude Code or
    /// Codex waits a short while for an Allow or Deny from Keel (the panel or a notification) before the agent asks in
    /// its terminal as usual (see Ask/). Off by default; older files have no value and get false.
    public var answerPromptsInKeel: Bool
    /// "Tell me when a subagent may be stuck": a notification when a helper agent has made no progress for a while
    /// (see Sessions/SubagentRules). On by default; older files have no value and get on. Off keeps the Now-tab line.
    public var notifyStuck: Bool
    /// "after N min of no progress": 5, 10 (default), 20 or 30. Any other value snaps to the nearest choice.
    public var stuckAfterMinutes: Int
    /// "Tell me when work moves to usage credits": one notification per account and limit window when Claude or
    /// Codex carries on past its 5-hour or weekly limit on credits (see Usage/SpendRules). On by default; older
    /// files have no value and get on.
    public var notifyCredits: Bool
    /// "Tell me when a session is using tokens fast": one notification per session and 5-hour window when, at the
    /// current pace, the 5-hour limit would run out within the hour (see Usage/BurnRules). On by default; older
    /// files have no value and get on. Off keeps the Now-tab line.
    public var notifyTokenBurn: Bool
    /// Settings > Notifications: Later on or off, and quiet hours (decision 5; KeelCore NoticeText.swift).
    public var notices = NoticeSettings()
    /// Settings > Memory > "Something grows fast": a notification when an agent's process grows by
    /// `leakThresholdGB` within minutes (ux-4 F1: it had a number but no Off). On by default; older files have no
    /// value and get on. Off keeps the Memory tab's card.
    public var notifyLeak = true
    /// "Pause agents instead of using credits": the app feeds this into the Session limits guard so agents pause
    /// at 100% of a limit instead of carrying on with usage credits. Off by default; older files get off.
    public var pauseBeforeCredits: Bool
    /// Without rate limits (an API key, Bedrock): a Claude Code session spending more than this many US dollars an
    /// hour counts as "using tokens fast". 15 by default; kept between 1 and 1,000.
    public var burnDollarsPerHour: Double
    /// The same for Codex, in blended tokens an hour (see CodexTokenUsage). 1,000,000 by default; kept between
    /// 10,000 and 1,000,000,000.
    public var burnTokensPerHour: Int
    /// "Colour account badges in the menu bar" (Settings > Appearance): with two or more Claude accounts in the menu
    /// bar, each badge is filled with its account's colour (the letter stays). On by default; older files have no
    /// value and get on. It never changes the numbers' amber and red.
    public var colorAccountBadges: Bool

    public init(scanRoots: [String]? = nil, staleDays: Int = 7, worktreeRemoval: WorktreeRemovalMode = .trash,
                worktreeRemovalChosen: Bool = false,
                leakThresholdGB: Int = 2,
                awakeBatteryFloor: Int = 25, profileLabels: [String: String] = [:],
                profileColors: [String: Int] = [:], idleMinutes: Int = 60,
                menuBarMode: MenuBarMode = .limits, warnAt: WarnLevel = .elevated,
                appearance: AppearanceMode = .system, notifyIdle: Bool = true,
                notifyFinished: Bool = false, accounts: [Account] = [], activeAccountId: String? = nil,
                appsFollowSwitch: Bool = false, terminalChoice: TerminalChoice = .automatic,
                defaultAccountKeepsConfigDir: Bool = false, defaultAccountConfigDir: String? = nil,
                lidModeEnabled: Bool = false, lidModeWarned: Bool = false, lidModeHours: Int = LidModeRules.defaultHours,
                lidRunOpen: Bool = false, notifyLimitReset: Bool = true,
                notifyScheduledReset: Bool = false, confirmedAccountNames: [String] = [],
                confirmedNamesSeeded: Bool = false, sessionLimits: SessionLimitSettings = SessionLimitSettings(),
                checkForUpdates: Bool = true, onboardingDone: Bool = false,
                openAtLogin: Bool = false, loginItemPath: String? = nil, loginItemStamp: String? = nil,
                analyticsConsent: Bool? = nil, pauseOnMemory: MemoryPauseSetting = .off,
                freezeCommandsOnMemory: Bool = false, answerPromptsInKeel: Bool = false,
                notifyStuck: Bool = true, stuckAfterMinutes: Int = SubagentRules.defaultThresholdMinutes,
                notifyCredits: Bool = true, notifyTokenBurn: Bool = true, pauseBeforeCredits: Bool = false,
                burnDollarsPerHour: Double = Config.defaultBurnDollarsPerHour,
                burnTokensPerHour: Int = Config.defaultBurnTokensPerHour,
                colorAccountBadges: Bool = true, deleteMergedBranches: Bool = false,
                linkedFolders: [String: String] = [:], ignoredFolders: [String] = [], setupStepsSeen: [String] = []) {
        self.linkedFolders = linkedFolders
        self.ignoredFolders = ignoredFolders
        self.setupStepsSeen = setupStepsSeen
        self.colorAccountBadges = colorAccountBadges
        self.deleteMergedBranches = deleteMergedBranches
        self.notifyCredits = notifyCredits
        self.notifyTokenBurn = notifyTokenBurn
        self.pauseBeforeCredits = pauseBeforeCredits
        self.burnDollarsPerHour = Config.clampBurnDollars(burnDollarsPerHour)
        self.burnTokensPerHour = Config.clampBurnTokens(burnTokensPerHour)
        self.notifyStuck = notifyStuck
        self.stuckAfterMinutes = SubagentRules.nearestThreshold(stuckAfterMinutes)
        self.answerPromptsInKeel = answerPromptsInKeel
        self.freezeCommandsOnMemory = freezeCommandsOnMemory
        self.pauseOnMemory = pauseOnMemory
        self.analyticsConsent = analyticsConsent
        self.openAtLogin = openAtLogin
        self.loginItemPath = loginItemPath
        self.loginItemStamp = loginItemStamp
        self.onboardingDone = onboardingDone
        self.checkForUpdates = checkForUpdates
        self.sessionLimits = sessionLimits
        self.confirmedAccountNames = confirmedAccountNames
        self.confirmedNamesSeeded = confirmedNamesSeeded
        self.notifyLimitReset = notifyLimitReset
        self.notifyScheduledReset = notifyScheduledReset
        self.lidRunOpen = lidRunOpen
        self.lidModeWarned = lidModeWarned
        self.lidModeEnabled = lidModeEnabled && lidModeWarned
        self.lidModeHours = LidModeRules.clampHours(lidModeHours)
        self.accounts = accounts
        self.activeAccountId = activeAccountId
        self.appsFollowSwitch = appsFollowSwitch
        self.terminalChoice = terminalChoice
        self.defaultAccountKeepsConfigDir = defaultAccountKeepsConfigDir
        self.defaultAccountConfigDir = defaultAccountConfigDir
        self.notifyIdle = notifyIdle
        self.notifyFinished = notifyFinished
        self.idleMinutes = Config.nearestIdleChoice(idleMinutes)
        self.menuBarMode = menuBarMode
        self.warnAt = warnAt
        self.appearance = appearance
        self.scanRoots = scanRoots
        self.staleDays = staleDays
        self.worktreeRemoval = worktreeRemoval
        // Anything but the default passed in is a choice (tests and callers need not set both).
        self.worktreeRemovalChosen = worktreeRemovalChosen || worktreeRemoval != .trash
        self.leakThresholdGB = leakThresholdGB
        self.awakeBatteryFloor = awakeBatteryFloor
        self.profileLabels = profileLabels
        self.profileColors = profileColors
    }

    private enum CodingKeys: String, CodingKey {
        case scanRoots, staleDays, worktreeRemoval, worktreeRemovalChosen, leakThresholdGB, awakeBatteryFloor, profileLabels, profileColors
        case idleMinutes, menuBarMode, warnAt, appearance, notifyIdle, notifyFinished
        case accounts, activeAccountId, appsFollowSwitch, terminalChoice, keptSameLogins, accountInTabTitles
        case stopLeftBehindAutomatically
        case defaultAccountKeepsConfigDir, defaultAccountConfigDir
        case lidModeEnabled, lidModeWarned, lidModeHours, lidRunOpen
        case notifyLimitReset, notifyScheduledReset, confirmedAccountNames, confirmedNamesSeeded
        case sessionLimits, checkForUpdates, onboardingDone, openAtLogin, loginItemPath, loginItemStamp
        case analyticsConsent
        case pauseOnMemory
        case freezeCommandsOnMemory
        case answerPromptsInKeel
        case notifyStuck, stuckAfterMinutes
        case notifyCredits, notifyTokenBurn, pauseBeforeCredits, burnDollarsPerHour, burnTokensPerHour
        case colorAccountBadges
        case deleteMergedBranches
        case linkedFolders
        case ignoredFolders
        case setupStepsSeen
        case notices
        case notifyLeak
    }

    /// Keys Keel reads from older files but no longer writes.
    private enum LegacyKeys: String, CodingKey {
        /// The one-time folders review of the builds before the remembered setup steps: true counts as the folders
        /// step seen (`SetupSteps.migratedSeen`).
        case foldersReviewed
    }

    /// Tolerant decoder: missing keys fall back to defaults, values are clamped.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        // A value of the wrong type falls back to its default on its own; it never makes the
        // whole file unreadable (which would reset every other setting and the accounts).
        scanRoots = try? c.decodeIfPresent([String].self, forKey: .scanRoots)
        let days = (try? c.decodeIfPresent(Int.self, forKey: .staleDays)) ?? d.staleDays
        let leak = (try? c.decodeIfPresent(Int.self, forKey: .leakThresholdGB)) ?? d.leakThresholdGB
        let floor = (try? c.decodeIfPresent(Int.self, forKey: .awakeBatteryFloor)) ?? d.awakeBatteryFloor
        staleDays = min(max(days, 1), 60)
        // The removal mode is kept only when the person chose it (`worktreeRemovalChosen`). Missing, unknown or
        // wrong-typed values, and the "delete" every older file holds without that mark, mean the Trash (the default).
        let chosenMark = (try? c.decodeIfPresent(Bool.self, forKey: .worktreeRemovalChosen)) ?? false
        let storedMode: WorktreeRemovalMode? = try? c.decodeIfPresent(WorktreeRemovalMode.self, forKey: .worktreeRemoval)
        if chosenMark, let mode = storedMode {
            worktreeRemoval = mode
            worktreeRemovalChosen = true
        } else {
            worktreeRemoval = d.worktreeRemoval
            worktreeRemovalChosen = false
        }
        leakThresholdGB = min(max(leak, 1), 8)
        awakeBatteryFloor = min(max(floor, 10), 80)
        profileLabels = (try? c.decodeIfPresent([String: String].self, forKey: .profileLabels)) ?? [:]
        profileColors = (try? c.decodeIfPresent([String: Int].self, forKey: .profileColors)) ?? [:]
        let idle = (try? c.decodeIfPresent(Int.self, forKey: .idleMinutes)) ?? d.idleMinutes
        idleMinutes = Config.nearestIdleChoice(idle)
        // Unknown strings fall back to the defaults instead of failing the whole file.
        menuBarMode = (try? c.decodeIfPresent(MenuBarMode.self, forKey: .menuBarMode)) ?? d.menuBarMode
        warnAt = (try? c.decodeIfPresent(WarnLevel.self, forKey: .warnAt)) ?? d.warnAt
        // Missing (old files) or unknown values mean Match system.
        appearance = (try? c.decodeIfPresent(AppearanceMode.self, forKey: .appearance)) ?? d.appearance
        // The two notification switches: missing or wrong-typed values mean the defaults.
        notifyIdle = (try? c.decodeIfPresent(Bool.self, forKey: .notifyIdle)) ?? d.notifyIdle
        notifyFinished = (try? c.decodeIfPresent(Bool.self, forKey: .notifyFinished)) ?? d.notifyFinished
        // Stuck subagents: missing or wrong-typed values mean on and 10 minutes; any other number snaps to a choice.
        notifyStuck = (try? c.decodeIfPresent(Bool.self, forKey: .notifyStuck)) ?? d.notifyStuck
        let stuckMinutes = (try? c.decodeIfPresent(Int.self, forKey: .stuckAfterMinutes)) ?? d.stuckAfterMinutes
        stuckAfterMinutes = SubagentRules.nearestThreshold(stuckMinutes)
        // Accounts: a broken entry is dropped on its own, a repeated id keeps the first one, and a
        // value of the wrong type means "no accounts" (the migration then builds them again).
        let rawAccounts = (try? c.decodeIfPresent([LossyAccount].self, forKey: .accounts)) ?? []
        var seenIds = Set<String>()
        var list: [Account] = []
        for item in rawAccounts {
            guard let account = item.value, seenIds.insert(account.id).inserted else { continue }
            list.append(account)
        }
        accounts = list
        let activeId: String? = try? c.decodeIfPresent(String.self, forKey: .activeAccountId)
        activeAccountId = activeId
        appsFollowSwitch = (try? c.decodeIfPresent(Bool.self, forKey: .appsFollowSwitch)) ?? d.appsFollowSwitch
        terminalChoice = (try? c.decodeIfPresent(TerminalChoice.self, forKey: .terminalChoice)) ?? d.terminalChoice
        keptSameLogins = (try? c.decodeIfPresent([String].self, forKey: .keptSameLogins)) ?? d.keptSameLogins
        accountInTabTitles = (try? c.decodeIfPresent(Bool.self, forKey: .accountInTabTitles)) ?? d.accountInTabTitles
        stopLeftBehindAutomatically = (try? c.decodeIfPresent(Bool.self, forKey: .stopLeftBehindAutomatically))
            ?? d.stopLeftBehindAutomatically
        // Keep my CLAUDE_CONFIG_DIR: missing or wrong-typed means off; the text is kept exactly (an empty one is none).
        defaultAccountKeepsConfigDir = (try? c.decodeIfPresent(Bool.self, forKey: .defaultAccountKeepsConfigDir))
            ?? d.defaultAccountKeepsConfigDir
        let keptDir: String? = try? c.decodeIfPresent(String.self, forKey: .defaultAccountConfigDir)
        defaultAccountConfigDir = (keptDir?.isEmpty ?? true) ? nil : keptDir
        // Lid-closed mode: off unless the warning card was accepted; hours clamped to 1 through 8.
        let warned = (try? c.decodeIfPresent(Bool.self, forKey: .lidModeWarned)) ?? d.lidModeWarned
        let lidOn = (try? c.decodeIfPresent(Bool.self, forKey: .lidModeEnabled)) ?? d.lidModeEnabled
        let lidHours = (try? c.decodeIfPresent(Int.self, forKey: .lidModeHours)) ?? d.lidModeHours
        lidModeWarned = warned
        lidModeEnabled = lidOn && warned
        lidModeHours = LidModeRules.clampHours(lidHours)
        lidRunOpen = (try? c.decodeIfPresent(Bool.self, forKey: .lidRunOpen)) ?? d.lidRunOpen
        // Limit-reset notifications: missing or wrong-typed values mean the defaults (early on, scheduled off).
        notifyLimitReset = (try? c.decodeIfPresent(Bool.self, forKey: .notifyLimitReset)) ?? d.notifyLimitReset
        notifyScheduledReset = (try? c.decodeIfPresent(Bool.self, forKey: .notifyScheduledReset)) ?? d.notifyScheduledReset
        // Confirmed account names: a missing or wrong-typed value means none; empty and repeated ids are dropped.
        let rawConfirmed = (try? c.decodeIfPresent([String].self, forKey: .confirmedAccountNames)) ?? []
        var confirmedSeen = Set<String>()
        var confirmedList: [String] = []
        for id in rawConfirmed {
            if id.isEmpty || confirmedSeen.contains(id) { continue }
            confirmedSeen.insert(id)
            confirmedList.append(id)
        }
        confirmedAccountNames = confirmedList
        // The one-time upgrade seed: a missing or wrong-typed value means it has not run yet.
        confirmedNamesSeeded = (try? c.decodeIfPresent(Bool.self, forKey: .confirmedNamesSeeded)) ?? false
        // Session limits: a missing or unreadable block means the defaults (off).
        sessionLimits = (try? c.decodeIfPresent(SessionLimitSettings.self, forKey: .sessionLimits)) ?? d.sessionLimits
        // Update check: missing or wrong-typed means on (the default).
        checkForUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .checkForUpdates)) ?? d.checkForUpdates
        // First-launch introduction: missing or wrong-typed means it has not been shown yet.
        onboardingDone = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingDone)) ?? d.onboardingDone
        // Open at login: missing or wrong-typed means off and no recorded path.
        openAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .openAtLogin)) ?? d.openAtLogin
        let loginPath: String? = try? c.decodeIfPresent(String.self, forKey: .loginItemPath)
        loginItemPath = loginPath
        let loginStamp: String? = try? c.decodeIfPresent(String.self, forKey: .loginItemStamp)
        loginItemStamp = loginStamp
        // Usage stats: missing or wrong-typed means "never asked" (nil), which sends nothing.
        let consent: Bool? = try? c.decodeIfPresent(Bool.self, forKey: .analyticsConsent)
        analyticsConsent = consent
        // Pause agents when memory is tight: missing, wrong-typed or unknown means off.
        pauseOnMemory = (try? c.decodeIfPresent(MemoryPauseSetting.self, forKey: .pauseOnMemory)) ?? d.pauseOnMemory
        // Also freeze running commands: missing or wrong-typed means off.
        freezeCommandsOnMemory = (try? c.decodeIfPresent(Bool.self, forKey: .freezeCommandsOnMemory)) ?? d.freezeCommandsOnMemory
        // Answer permission prompts in Keel: missing or wrong-typed means off.
        answerPromptsInKeel = (try? c.decodeIfPresent(Bool.self, forKey: .answerPromptsInKeel)) ?? d.answerPromptsInKeel
        // Usage credits and token burn: missing or wrong-typed means the defaults (both notices on, no pause before
        // credits, $15 and 1M tokens an hour); the two numbers are kept in range.
        notifyCredits = (try? c.decodeIfPresent(Bool.self, forKey: .notifyCredits)) ?? d.notifyCredits
        notifyTokenBurn = (try? c.decodeIfPresent(Bool.self, forKey: .notifyTokenBurn)) ?? d.notifyTokenBurn
        pauseBeforeCredits = (try? c.decodeIfPresent(Bool.self, forKey: .pauseBeforeCredits)) ?? d.pauseBeforeCredits
        let dollars = (try? c.decodeIfPresent(Double.self, forKey: .burnDollarsPerHour)) ?? d.burnDollarsPerHour
        burnDollarsPerHour = Config.clampBurnDollars(dollars)
        let tokens = (try? c.decodeIfPresent(Int.self, forKey: .burnTokensPerHour)) ?? d.burnTokensPerHour
        burnTokensPerHour = Config.clampBurnTokens(tokens)
        // Account colours on the menu bar badges: missing or wrong-typed means on (the default).
        colorAccountBadges = (try? c.decodeIfPresent(Bool.self, forKey: .colorAccountBadges)) ?? d.colorAccountBadges
        // Delete merged branches with old worktrees: missing or wrong-typed means off (branches stay).
        deleteMergedBranches = (try? c.decodeIfPresent(Bool.self, forKey: .deleteMergedBranches)) ?? d.deleteMergedBranches
        // Linked folders: missing or wrong-typed means none; a value that is not text, an empty folder or an empty id
        // is dropped on its own, and a folder is kept without its trailing slash.
        let rawLinks = (try? c.decodeIfPresent([String: LossyText].self, forKey: .linkedFolders)) ?? [:]
        var links: [String: String] = [:]
        for (folder, item) in rawLinks {
            let key = ProfileDiscovery.normalize(folder)
            guard !key.isEmpty, let id = item.value, !id.isEmpty else { continue }
            links[key] = id
        }
        linkedFolders = links
        // Ignored folders: missing or wrong-typed means none; an entry that is not text or is empty is dropped on its
        // own, a folder is kept without its trailing slash, and two spellings of one folder are kept once.
        let rawIgnored = (try? c.decodeIfPresent([LossyText].self, forKey: .ignoredFolders)) ?? []
        var ignoredList: [String] = []
        var ignoredKeys = Set<String>()
        for item in rawIgnored {
            guard let text = item.value else { continue }
            let folder = ProfileDiscovery.normalize(text)
            guard !folder.isEmpty, ignoredKeys.insert(ProfileDiscovery.matchKey(folder)).inserted else { continue }
            ignoredList.append(folder)
        }
        ignoredFolders = ignoredList
        // Notification levels and quiet hours: missing or unreadable means the defaults.
        notices = (try? c.decodeIfPresent(NoticeSettings.self, forKey: .notices)) ?? NoticeSettings()
        // "Something grows fast": missing or wrong-typed means on, as before the switch existed.
        notifyLeak = (try? c.decodeIfPresent(Bool.self, forKey: .notifyLeak)) ?? true
        // The setup steps seen: an entry that is not text is dropped on its own, every other one (an id a newer Keel
        // wrote too) is kept as it is. Missing or wrong-typed (a file from before the list): made from what that file
        // says was done (`SetupSteps.migratedSeen`).
        if let rawSeen = try? c.decodeIfPresent([LossyText].self, forKey: .setupStepsSeen) {
            setupStepsSeen = rawSeen.compactMap { $0.value }
        } else {
            let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
            let reviewed: Bool = (try? legacy?.decodeIfPresent(Bool.self, forKey: .foldersReviewed)) ?? false
            setupStepsSeen = SetupSteps.migratedSeen(onboardingDone: onboardingDone, foldersReviewed: reviewed)
        }
    }

    /// The default "using tokens fast" line without rate limits: $15 an hour for Claude Code.
    public static let defaultBurnDollarsPerHour: Double = 15
    /// The same for Codex: 1,000,000 blended tokens an hour.
    public static let defaultBurnTokensPerHour = 1_000_000

    /// 1 through 1,000 dollars an hour; a number that is not finite gives the default.
    public static func clampBurnDollars(_ value: Double) -> Double {
        guard value.isFinite else { return defaultBurnDollarsPerHour }
        return min(max(value, 1), 1_000)
    }

    /// 10,000 through 1,000,000,000 tokens an hour.
    public static func clampBurnTokens(_ value: Int) -> Int {
        min(max(value, 10_000), 1_000_000_000)
    }

    /// Snaps any number to the closest allowed idle threshold (30, 60 or 120 minutes).
    public static func nearestIdleChoice(_ minutes: Int) -> Int {
        idleChoices.min(by: { abs($0 - minutes) < abs($1 - minutes) }) ?? 60
    }

    public var idleThresholdSeconds: TimeInterval { TimeInterval(idleMinutes * 60) }

    /// Folders that are scanned by default if they exist. Never Documents/Desktop/Downloads,
    /// because reading those triggers macOS privacy prompts.
    public static let defaultRootNames = ["code", "Code", "dev", "Developer", "projects", "Projects",
                                          "src", "work", "repos", "github", "git"]

    public static func defaultScanRoots(home: String, fileManager: FileManager = .default) -> [String] {
        var result: [String] = []
        for name in defaultRootNames {
            let path = home + "/" + name
            var isDir: ObjCBool = false
            // On case-insensitive disks "code" and "Code" are the same folder; skip duplicates.
            if fileManager.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
               !result.contains(where: { $0.lowercased() == path.lowercased() }) {
                result.append(path)
            }
        }
        return result
    }

    public var leakThresholdBytes: UInt64 { UInt64(leakThresholdGB) * 1_073_741_824 }
}
