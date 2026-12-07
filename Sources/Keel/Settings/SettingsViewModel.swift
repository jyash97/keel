// SettingsViewModel.swift
// Layer: Features (view model for Settings).
// Display values and intents for notifications, limits (Off / At 90% / Custom), the Mac switches,
// appearance, the Advanced section (thresholds, resets), the Star on GitHub link and open-at-login.
// (The scan folders, "Counts as old after" and the removal mode live on the Cleanup tab now.)
// (The accounts have their own AccountsViewModel.)
import Foundation
import Combine
import KeelCore

struct FolderRowModel: Identifiable {
    var id: String
    var display: String
}

/// A quiet hint in Settings > Pause agents, with a "Turn on" button when it names Show limits and status.
struct SettingsHintModel: Identifiable {
    var id: String
    var text: String
    /// Show a "Turn on" button (the same confirm card as the account row's Show limits and status switch).
    var offersTurnOn: Bool
    /// The Claude folder the button is for; nil means the current account's (or the first one that is off).
    var turnOnDir: String?
}

/// One folder in the "Details" of Settings > Pause agents: "Claude Code · Work", its folder, and what the guard is doing there.
struct GuardRowModel: Identifiable {
    var id: String
    var name: String
    /// The folder, as the screen shows it ("~/.claude-work").
    var path: String
    /// "Guard on", "Show limits and status is off for this profile" ...
    var status: String
    /// True when the guard is in place (the word is drawn a little stronger; colour is not used).
    var isOn: Bool
}

/// One line of "Recent resets" in Settings > Advanced: "Codex · Weekly · reset early · Oct 23 16:40 · 72% → 0%".
struct ResetRowModel: Identifiable {
    var id: String
    var text: String
}

/// Settings > Pause agents > "Pause agents near a limit".
enum LimitsMode: String {
    case off
    case at90
    case custom
}

final class SettingsViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    /// The "Advanced" disclosure at the bottom of Settings is open. Kept in `PanelUIState`, so it stays as it was
    /// when the panel is reopened (and a link from another screen can open it first); changing it tells SwiftUI to
    /// draw again.
    private var advancedExpanded: Bool {
        get { app.panelUI.advancedExpanded }
        set {
            objectWillChange.send()
            app.panelUI.advancedExpanded = newValue
        }
    }

    /// "Custom" was chosen, so its four pickers stay up even if the values happen to equal "At 90%".
    /// Memory only; with the values read from the config, "Custom" simply means "not the At 90% setting".
    private var customChosen = false {
        willSet { objectWillChange.send() }
    }

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Values

    var leakThresholdGB: Int { app.config.leakThresholdGB }
    var batteryFloor: Int { app.config.awakeBatteryFloor }

    // Stepper texts and limits (the limits match the clamping in AppModel+Settings and Config).
    var leakThresholdText: String { "\(leakThresholdGB) GB" }
    /// "Tell me when something grows by 2 GB in about 11 minutes" (the real numbers).
    var leakAlertCaption: String {
        "Tell me when something grows by \(leakThresholdGB) GB in \(LeakDetector.windowPhrase)"
    }
    var batteryFloorText: String { "\(batteryFloor)%" }
    var canDecreaseLeakThreshold: Bool { leakThresholdGB > 1 }
    var canIncreaseLeakThreshold: Bool { leakThresholdGB < 8 }
    var canDecreaseBatteryFloor: Bool { batteryFloor > 10 }
    var canIncreaseBatteryFloor: Bool { batteryFloor < 80 }
    // Lid-closed mode (Agent Awake with the lid closed; asks for the admin password).
    /// False on a Mac without a battery (no lid): the whole section is left out there.
    var showsLidMode: Bool { app.lastPower.batteryPercent != nil }
    var lidModeOn: Bool { app.config.lidModeEnabled }
    var lidHours: Int { app.config.lidModeHours }
    var lidHoursText: String { "\(lidHours) h" }
    var canDecreaseLidHours: Bool { lidHours > LidModeRules.minHours }
    var canIncreaseLidHours: Bool { lidHours < LidModeRules.maxHours }
    /// "Off", why it waits, "On · lid can close until 2:30 am · stops at 25% battery", or "Restoring ...".
    /// Settings shows it only while the switch is on.
    var lidStateLine: String { app.lidSettingsLine }
    /// True while sleep is switched off by a running lid-closed mode (then "Restore normal sleep now" shows).
    var lidCanRestoreNow: Bool { app.lidMode.phase == .active }
    var lidUndoByHand: String { LidModeRules.undoByHand }
    /// "Last lid-closed run: passed today 2:20 pm · 1 h 12 min"; nil until a lid-closed period has been checked.
    var lidCheckLine: String? {
        guard let result = app.lastLidCheck else { return nil }
        return LidCheckText.settingsLine(result, now: Date())
    }
    var lidCheckHint: String { LidCheckText.hint }
    func setLidMode(_ on: Bool) { app.setLidModeEnabled(on) }
    func stepLidHours(_ direction: Int) { app.setLidModeHours(lidHours + direction) }
    func restoreSleepNow() { app.restoreSleepNow() }

    /// The switch shows what the system says: on only when Keel will really open at login.
    var loginItemOn: Bool { app.loginItemStatus.isOn }
    /// True while a change is on its way to macOS: the switch ignores taps, and its caption says so.
    private var loginItemBusy = false {
        willSet { objectWillChange.send() }
    }
    /// The last use of the switch that did not end as asked: what was asked, and the sentence to show.
    private var loginItemAnswer: (wanted: Bool, text: String)? = nil {
        willSet { objectWillChange.send() }
    }
    /// One plain line under "Open at login": "Checking with macOS..." while busy, or how Keel opens while the
    /// launch agent does the job.
    var loginItemCaption: String? {
        if loginItemBusy { return LoginItemText.working }
        return app.loginItemStatus == .launchAgent ? LoginItemText.agentCaption : nil
    }
    /// Why the switch did not change, with the next step. Shown right under the switch, where it was used (the
    /// note at the top of Settings is out of sight there). Gone once the switch shows what was asked.
    var loginItemProblem: String? {
        guard let answer = loginItemAnswer, app.loginItemStatus.isOn != answer.wanted else { return nil }
        return answer.text
    }
    /// The exact words (with the folder) for the "Details" under that line; nil unless the line shows.
    var loginItemDetail: String? {
        app.loginItemStatus == .launchAgent ? LoginItemText.launchAgent : nil
    }
    /// True while macOS waits for the user to allow Keel in System Settings > Login Items.
    var loginItemNeedsApproval: Bool { app.loginItemStatus == .needsApproval }
    var loginItemApprovalLine: String { LoginItemText.approval }
    /// The note when Keel runs from a temporary copy, a disk image or outside Applications; nil when all is well.
    var loginItemPlaceNote: String? { LoginItemText.placeNote(for: app.appLocation) }
    var loginItemPlaceTitle: String { LoginItemText.placeTitle }

    // MARK: - Notification status and the test (the first rows of Alerts and prompts)

    /// nil until macOS has answered the first status read (a moment after the panel opens): the row is left out.
    var notificationStatus: NotificationStatus? { app.notificationStatus }
    var notificationStatusTitle: String? { notificationStatus?.title }
    var notificationStatusCaption: String? { notificationStatus?.caption }
    /// "Open System Settings" or "Allow"; nil when there is nothing to do.
    var notificationStatusActionTitle: String? { notificationStatus?.action?.title }

    func notificationStatusAction() {
        guard let action = notificationStatus?.action else { return }
        app.performNotificationStatusAction(action)
    }

    /// Settings appeared: read the status again (the person may have changed it in System Settings).
    func settingsAppeared() {
        app.refreshNotificationStatus()
    }

    let testNotificationTitle = "Send a test notification"
    /// The result of the last test while this panel is open, or what the button does.
    var testNotificationCaption: String {
        testNotificationResult?.line ?? "Sends one banner the way \u{201C}an agent needs you\u{201D} does."
    }
    var testNotificationBusy: Bool { testInFlight }

    private var testNotificationResult: NotificationTestResult? = nil {
        willSet { objectWillChange.send() }
    }
    private var testInFlight = false {
        willSet { objectWillChange.send() }
    }

    /// True when the status row itself carries "Send test" (notifications are on, or there is nothing to fix): the
    /// common case is then one row instead of two. While something needs fixing, the fix is the row's button and the
    /// test keeps its own row.
    var statusRowOffersTest: Bool { notificationStatus != nil && notificationStatusActionTitle == nil }

    /// The status row's caption: the last test's result, else what the status says, else what the test does.
    var notificationRowCaption: String? {
        guard statusRowOffersTest else { return notificationStatusCaption }
        return testNotificationResult?.line ?? notificationStatusCaption ?? testNotificationCaption
    }

    func sendTestNotification() {
        guard !testInFlight else { return }
        testInFlight = true
        testNotificationResult = nil
        app.sendTestNotification { [weak self] result in
            self?.testInFlight = false
            self?.testNotificationResult = result
        }
    }

    /// What Keel tells you whatever the switches say (memory alerts have their own Off choice).
    var alwaysNotifiesNote: String { "Keel always tells you when an agent needs you." }
    var errorText: String? { app.settingsError }

    /// The folder migration from Tend could not finish (or finished by copying): see AppModel.migrationNote.
    var migrationNote: String? { app.migrationNote }

    var versionText: String {
        AppModel.isDevBuild ? "Keel (dev build)" : "Keel " + AppModel.appVersion
    }

    /// "Keel uses 31 MB memory · 4.2 MB on disk": Keel's own cost, next to the version in the footer (it used to be
    /// a strip at the bottom of every tab), so the low-memory promise can still be checked.
    var selfUsageLine: String {
        var line = "Keel uses \(Fmt.bytes(app.selfMemory)) memory"
        if let storage = app.selfStorage { line += " \u{00B7} \(Fmt.bytes(storage.totalBytes)) on disk" }
        return line
    }

    /// Tooltip: "App 3.9 MB · Data 0.3 MB · Cache 12 KB".
    var selfUsageDetail: String {
        guard let s = app.selfStorage else { return "Disk use is measured once a minute." }
        var parts = ["App \(Fmt.bytes(s.appBytes))", "Data \(Fmt.bytes(s.dataBytes))"]
        if s.cacheBytes > 0 { parts.append("Cache \(Fmt.bytes(s.cacheBytes))") }
        return parts.joined(separator: " \u{00B7} ")
    }

    // MARK: - Appearance

    /// "Match system | Light | Dark". Ids are the AppearanceMode raw values.
    var appearanceChoices: [ChoiceModel] {
        [ChoiceModel(id: AppearanceMode.system.rawValue, title: "Match system", isSelected: app.config.appearance == .system),
         ChoiceModel(id: AppearanceMode.light.rawValue, title: "Light", isSelected: app.config.appearance == .light),
         ChoiceModel(id: AppearanceMode.dark.rawValue, title: "Dark", isSelected: app.config.appearance == .dark)]
    }

    func chooseAppearance(_ id: String) { if let m = AppearanceMode(rawValue: id) { app.setAppearance(m) } }

    // MARK: - Advanced

    var advancedOpen: Bool { advancedExpanded }
    func toggleAdvanced() { advancedExpanded.toggle() }

    // MARK: - Leftovers, menu bar and alerts

    /// "30 min | 1 hour | 2 hours". Ids are the minutes.
    var idleChoices: [ChoiceModel] {
        let titles = [30: "30 min", 60: "1 hour", 120: "2 hours"]
        return Config.idleChoices.map {
            ChoiceModel(id: String($0), title: titles[$0] ?? "\($0) min", isSelected: app.config.idleMinutes == $0)
        }
    }

    var menuBarChoices: [ChoiceModel] {
        [ChoiceModel(id: MenuBarMode.limits.rawValue, title: "AI limits", isSelected: app.config.menuBarMode == .limits),
         ChoiceModel(id: MenuBarMode.memory.rawValue, title: "Memory", isSelected: app.config.menuBarMode == .memory)]
    }

    // Appearance > "Colour account badges in the menu bar" (on by default). Shown only in AI limits mode with two or
    // more accounts: with one account there is no second badge to tell apart. See Store/AppModel+MenuBar.swift.
    var colorAccountBadgesVisible: Bool { app.config.menuBarMode == .limits && app.config.accounts.count > 1 }
    var colorAccountBadgesTitle: String { "Colour account badges in the menu bar" }
    var colorAccountBadgesCaption: String {
        "Each account's badge takes its colour from Settings > Accounts. Numbers still turn amber and red near a limit."
    }
    var colorAccountBadgesOn: Bool { app.config.colorAccountBadges }
    func setColorAccountBadges(_ on: Bool) { app.setColorAccountBadges(on) }

    /// "Off | When very tight | When it gets tight": the memory alert, in Alerts and prompts. Ids are the WarnLevel raw values.
    var warnChoices: [ChoiceModel] {
        [ChoiceModel(id: WarnLevel.off.rawValue, title: "Off", isSelected: app.config.warnAt == .off),
         ChoiceModel(id: WarnLevel.critical.rawValue, title: "When very tight", isSelected: app.config.warnAt == .critical),
         ChoiceModel(id: WarnLevel.elevated.rawValue, title: "When it gets tight", isSelected: app.config.warnAt == .elevated)]
    }

    /// "Something stays quiet for a while" (on by default) and "An agent finishes" (off).
    var notifyIdleOn: Bool { app.config.notifyIdle }
    var notifyFinishedOn: Bool { app.config.notifyFinished }
    func setNotifyIdle(_ on: Bool) { app.setNotifyIdle(on) }
    func setNotifyFinished(_ on: Bool) { app.setNotifyFinished(on) }

    // "Tell me when a subagent may be stuck" (on) and how long a silent subagent may be quiet first (Alerts and prompts).
    var notifyStuckTitle: String { SubagentText.settingTitle }
    var notifyStuckCaption: String { SubagentText.settingCaption }
    var stuckThresholdTitle: String { SubagentText.thresholdTitle }
    var stuckThresholdCaption: String { SubagentText.thresholdCaption }
    var notifyStuckOn: Bool { app.config.notifyStuck }
    func setNotifyStuck(_ on: Bool) { app.setNotifyStuck(on) }
    var stuckChoices: [ChoiceModel] {
        SubagentRules.thresholdChoices.map {
            ChoiceModel(id: String($0), title: SubagentText.thresholdLabel($0),
                        isSelected: app.config.stuckAfterMinutes == $0)
        }
    }
    func chooseStuck(_ id: String) { if let m = Int(id) { app.setStuckAfterMinutes(m) } }

    // Usage credits and sessions using tokens fast (Alerts and prompts; both on by default). Off keeps the Now-tab lines and
    // the menu bar; only the notification goes. See Usage/AppModel+Spend.swift.
    var notifyCreditsTitle: String { "Tell me when an account starts using credits" }
    var notifyCreditsCaption: String {
        "When Claude or Codex carries on past a 5-hour or weekly limit on paid credits, or stops there. Once per limit window."
    }
    var notifyCreditsOn: Bool { app.config.notifyCredits }
    func setNotifyCredits(_ on: Bool) { app.setNotifyCredits(on) }
    var notifyBurnTitle: String { "Tell me when a session uses tokens fast" }
    var notifyBurnCaption: String {
        "When one session's pace would use up the 5-hour limit within the hour. Once per session and window."
    }
    var notifyBurnOn: Bool { app.config.notifyTokenBurn }
    func setNotifyBurn(_ on: Bool) { app.setNotifyTokenBurn(on) }

    // Advanced > Thresholds > "Fast use without plan limits": with an API key or Bedrock there is no 5-hour limit, so a
    // session counts as using tokens fast above an amount an hour.
    var burnFallbackTitle: String { "Fast use without plan limits" }
    var burnFallbackCaption: String {
        "With an API key or Bedrock there is no 5-hour limit to measure against. A session above this pace counts as using tokens fast."
    }
    var burnDollarsText: String { BurnThresholdSteps.dollarsText(app.config.burnDollarsPerHour) }
    var burnTokensText: String { BurnThresholdSteps.tokensText(app.config.burnTokensPerHour) }
    var canDecreaseBurnDollars: Bool {
        BurnThresholdSteps.step(app.config.burnDollarsPerHour, in: BurnThresholdSteps.dollarChoices, by: -1) != nil
    }
    var canIncreaseBurnDollars: Bool {
        BurnThresholdSteps.step(app.config.burnDollarsPerHour, in: BurnThresholdSteps.dollarChoices, by: 1) != nil
    }
    var canDecreaseBurnTokens: Bool {
        BurnThresholdSteps.step(Double(app.config.burnTokensPerHour), in: BurnThresholdSteps.tokenChoices, by: -1) != nil
    }
    var canIncreaseBurnTokens: Bool {
        BurnThresholdSteps.step(Double(app.config.burnTokensPerHour), in: BurnThresholdSteps.tokenChoices, by: 1) != nil
    }
    func stepBurnDollars(_ direction: Int) {
        if let next = BurnThresholdSteps.step(app.config.burnDollarsPerHour, in: BurnThresholdSteps.dollarChoices, by: direction) {
            app.setBurnDollarsPerHour(next)
        }
    }
    func stepBurnTokens(_ direction: Int) {
        if let next = BurnThresholdSteps.step(Double(app.config.burnTokensPerHour), in: BurnThresholdSteps.tokenChoices,
                                              by: direction) {
            app.setBurnTokensPerHour(Int(next))
        }
    }

    // "Answer permission prompts in Keel" (Alerts and prompts). The switch asks first (the confirm card), then adds Keel's entry
    // to the files of Claude Code and Codex; off takes it out again.
    var answerPromptsTitle: String { AskText.settingTitle }
    var answerPromptsCaption: String { AskText.settingCaption }
    var answerPromptsOn: Bool { app.config.answerPromptsInKeel }
    var answerPromptsBusy: Bool { app.askBusy }
    func setAnswerPrompts(_ on: Bool) { app.requestAnswerPrompts(on: on) }
    /// While it is on: no agent can be reached yet (Turn on), and the one-time Codex step.
    var answerPromptsHints: [SettingsHintModel] {
        guard app.config.answerPromptsInKeel else { return [] }
        var hints: [SettingsHintModel] = []
        if !app.askHasTarget {
            hints.append(SettingsHintModel(id: "ask-target", text: AskText.settingNoTarget, offersTurnOn: true, turnOnDir: nil))
        }
        if app.askCodexInstalled {
            hints.append(SettingsHintModel(id: "ask-codex", text: AskText.codexTrustHint, offersTurnOn: false, turnOnDir: nil))
        }
        return hints
    }
    var answerPromptsDetail: String { AskText.settingDetail }

    // MARK: - Pause agents (Near a limit)

    var sessionLimitsOn: Bool { app.config.sessionLimits.enabled }
    var sessionLimitsBusy: Bool { app.guardBusy }

    /// Off when the feature is off; At 90% when it is on with exactly that setting; otherwise Custom (also
    /// when the user chose Custom and left the values where At 90% has them).
    var limitsMode: LimitsMode {
        let settings = app.config.sessionLimits
        if !settings.enabled { return .off }
        if customChosen { return .custom }
        return settings.isNearLimitPreset ? .at90 : .custom
    }

    /// "Off | At 90% | Custom". Ids are the LimitsMode raw values.
    var limitsModeChoices: [ChoiceModel] {
        let mode = limitsMode
        return [ChoiceModel(id: LimitsMode.off.rawValue, title: "Off", isSelected: mode == .off),
                ChoiceModel(id: LimitsMode.at90.rawValue, title: "At 90%", isSelected: mode == .at90),
                ChoiceModel(id: LimitsMode.custom.rawValue, title: "Custom", isSelected: mode == .custom)]
    }

    /// The pickers for the 5-hour limit, the weekly limit and the two budgets show only in Custom.
    var showsCustomLimits: Bool { limitsMode == .custom }
    /// The status line (and its Details) show while the feature is on, or while agents pause before credits (the same
    /// guard does both).
    var showsLimitsStatus: Bool { limitsMode != .off || app.config.pauseBeforeCredits }

    // "Pause agents instead of using credits" (Pause agents; off by default). Turning it on asks first when the guard is
    // not in the agents' files yet (the same card as Near a limit).
    var pauseBeforeCreditsTitle: String { "Pause agents instead of using credits" }
    var pauseBeforeCreditsCaption: String {
        if app.guardBusy { return "Working\u{2026}" }
        return "At 100% of a limit, agents pause rather than continue on paid credits. Claude Code: needs usage credits turned on to matter."
    }
    var pauseBeforeCreditsOn: Bool { app.config.pauseBeforeCredits }
    func setPauseBeforeCredits(_ on: Bool) { app.requestPauseBeforeCredits(on: on) }

    /// Off turns the guard out at once. At 90% and Custom turn it on behind the confirm card when it was
    /// off; when it is already on, At 90% sets the preset at once and Custom just opens the pickers.
    func chooseLimitsMode(_ id: String) {
        guard let mode = LimitsMode(rawValue: id) else { return }
        switch mode {
        case .off:
            customChosen = false
            app.requestSessionLimits(on: false)
        case .at90:
            customChosen = false
            if app.config.sessionLimits.enabled {
                app.applyNearLimitPreset()
            } else {
                app.requestSessionLimits(on: true, applyingPreset: true)
            }
        case .custom:
            customChosen = true
            if !app.config.sessionLimits.enabled { app.requestSessionLimits(on: true) }
        }
    }

    /// "Off | 80% | 85% | 90% | 95%". Ids are the percentages ("0" is off).
    var fiveHourChoices: [ChoiceModel] { percentChoices(selected: app.config.sessionLimits.fiveHourPercent) }
    var weeklyChoices: [ChoiceModel] { percentChoices(selected: app.config.sessionLimits.weeklyPercent) }

    private func percentChoices(selected: Int) -> [ChoiceModel] {
        var items = [ChoiceModel(id: "0", title: "Off", isSelected: selected == 0)]
        for value in SessionLimitSettings.percentChoices {
            items.append(ChoiceModel(id: String(value), title: "\(value)%", isSelected: selected == value))
        }
        return items
    }

    /// "Off | $2 | $5 | $10 | $20 | $50" per Claude Code conversation. Ids are whole dollars.
    var claudeBudgetChoices: [ChoiceModel] {
        let selected = app.config.sessionLimits.claudeBudgetUSD
        var items = [ChoiceModel(id: "0", title: "Off", isSelected: selected == 0)]
        for value in SessionLimitSettings.claudeBudgetChoices {
            items.append(ChoiceModel(id: String(value), title: SessionLimitText.wholeDollars(value), isSelected: selected == value))
        }
        return items
    }

    /// "Off | 1M | 2M | 5M | 10M" tokens per Codex conversation. Ids are token counts.
    var codexBudgetChoices: [ChoiceModel] {
        let selected = app.config.sessionLimits.codexBudgetTokens
        var items = [ChoiceModel(id: "0", title: "Off", isSelected: selected == 0)]
        for value in SessionLimitSettings.codexBudgetChoices {
            items.append(ChoiceModel(id: String(value), title: SessionLimitText.tokens(Double(value)), isSelected: selected == value))
        }
        return items
    }

    func chooseFiveHourLimit(_ id: String) { if let v = Int(id) { app.setSessionLimitPercent(window: .fiveHour, percent: v) } }
    func chooseWeeklyLimit(_ id: String) { if let v = Int(id) { app.setSessionLimitPercent(window: .weekly, percent: v) } }
    func chooseClaudeBudget(_ id: String) { if let v = Int(id) { app.setSessionLimitClaudeBudget(v) } }
    func chooseCodexBudget(_ id: String) { if let v = Int(id) { app.setSessionLimitCodexBudget(v) } }

    /// The row titles of "Pause agents" (the section header already says "Pause agents").
    var nearLimitTitle: String { "Near a limit" }

    /// First line of "Custom levels and budgets".
    var customLimitsNote: String { "You can also change the level and budget on the Now tab." }

    /// The hints of both rows that ask the person to do something (Turn on, the one-time Codex step), each once:
    /// the limit row's while it is on, the memory row's while it is on. They stay visible, not under Details.
    var pauseHints: [SettingsHintModel] {
        var seen = Set<String>()
        var result: [SettingsHintModel] = []
        let limits = showsLimitsStatus ? limitsHints : []
        for hint in limits + memoryPauseHints where seen.insert(hint.id).inserted {
            result.append(hint)
        }
        return result
    }

    /// The caption under the choice (one sentence).
    var sessionLimitsCaption: String {
        if app.guardBusy { return "Working\u{2026}" }
        return "When you reach a limit, Claude Code and Codex pause before their next step."
    }

    /// One plain line about what is watched: "On for 2 accounts", "On for Codex", "Not watching anything yet".
    var limitsStatusLine: String {
        if app.guardBusy { return "Working\u{2026}" }
        let rows = app.guardFolders
        if rows.isEmpty { return "Not watching anything yet" }
        let claudeOn = rows.filter { $0.tool == .claude && $0.state == .on }.count
        let codexOn = rows.filter { $0.tool == .codex && $0.state == .on }.count
        if claudeOn > 0 { return "On for \(claudeOn) \(claudeOn == 1 ? "account" : "accounts")" }
        if codexOn > 0 { return "On for Codex" }
        return "Not watching anything yet"
    }

    /// The one-time Codex step, as it is worded in both places.
    static let codexApprovalHint =
        "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel. Until then Keel can't pause Codex."

    /// What the user has to do, if anything: turn on Show limits and status for an account Keel cannot
    /// watch yet (a "Turn on" button each), and approve Keel's check once inside Codex.
    var limitsHints: [SettingsHintModel] {
        if app.guardBusy { return [] }
        let rows = app.guardFolders
        var hints: [SettingsHintModel] = []
        for row in rows where row.tool == .claude && row.state == .needsConnect {
            let name = row.name.replacingOccurrences(of: "Claude Code \u{00B7} ", with: "")
            hints.append(SettingsHintModel(id: "unwatched:" + row.path, text: "\(name) is not watched yet.",
                                           offersTurnOn: true, turnOnDir: row.path))
        }
        if rows.contains(where: { $0.tool == .codex && $0.state == .on }) {
            hints.append(SettingsHintModel(id: "codex", text: Self.codexApprovalHint, offersTurnOn: false, turnOnDir: nil))
        }
        return hints
    }

    /// "Turn on" next to a hint: the confirm card for Show limits and status (see AccountsViewModel.toggleClaudeHooks).
    func turnOnLimitsAndStatus(dir: String?) { app.requestTurnOnLimitsAndStatus(profileDir: dir) }
    var turnOnLabel: String { AccountText.turnOn }

    /// Each Claude Code profile and Codex folder, and whether the guard is in it (the "Details" list).
    var guardRows: [GuardRowModel] {
        app.guardFolders.map { folder in
            let status: String
            switch folder.state {
            case .on:
                status = folder.tool == .codex ? "Guard on \u{00B7} in Codex, type /hooks and choose Trust for Keel" : "Guard on"
            case .off: status = "Guard not installed yet"
            case .needsConnect: status = "Show limits and status is off for this account, so it is not watched"
            case .missing: status = "Folder not found"
            }
            return GuardRowModel(id: folder.id, name: folder.name, path: Self.abbreviate(folder.path),
                                 status: status, isOn: folder.state == .on)
        }
    }

    /// The honest line under the section (the technical one is in Details).
    var sessionLimitsFootnote: String {
        "Agents finish their current step, then pause. Resume them on the Now tab."
    }

    /// The part that was in the footnote before, now under Details: what happens if Keel is not running.
    var sessionLimitsDetail: String {
        "If Keel is not running, a pause lifts by itself within 10 minutes."
    }

    // MARK: - Limits: Pause agents when memory is tight

    /// "Off | When very tight | As soon as it gets tight" (in order of strength). Ids are the `MemoryPauseSetting` raw values.
    var memoryPauseChoices: [ChoiceModel] {
        MemoryPauseSetting.allCases.map { setting in
            ChoiceModel(id: setting.rawValue, title: MemoryPauseText.choiceTitle(setting),
                        isSelected: app.config.pauseOnMemory == setting)
        }
    }

    /// Off to a level goes through the confirm card (the check is added to the agents' files); the rest is at once.
    func chooseMemoryPause(_ id: String) {
        guard let setting = MemoryPauseSetting(rawValue: id) else { return }
        app.requestMemoryPause(setting)
    }

    /// The row title ("Pause agents" is the section header); the confirm card keeps the full sentence.
    var memoryPauseTitle: String { "When memory is tight" }

    var memoryPauseCaption: String {
        if app.guardBusy { return "Working\u{2026}" }
        return MemoryPauseText.settingCaption
    }

    /// The "Also freeze running commands" switch shows only while a memory pause level is chosen.
    var freezeCommandsVisible: Bool { app.config.pauseOnMemory != .off }
    var freezeCommandsTitle: String { MemoryPauseText.freezeTitle }
    var freezeCommandsCaption: String { MemoryPauseText.freezeCaption }
    var freezeCommandsOn: Bool { app.config.freezeCommandsOnMemory }
    func setFreezeCommands(_ on: Bool) { app.setFreezeCommands(on) }

    /// Under the setting's Details: what it holds, what it cannot do and what freezing means.
    var memoryPauseDetails: [String] {
        var lines = [MemoryPauseText.settingScope, MemoryPauseText.limitNote]
        if freezeCommandsVisible { lines.append(MemoryPauseText.freezeDetail) }
        return lines
    }

    /// What the user has to do, if anything, while the option is on: Keel cannot reach any agent yet ("Turn on"
    /// for Show limits and status), or Codex needs its one approval.
    var memoryPauseHints: [SettingsHintModel] {
        guard app.config.pauseOnMemory != .off, !app.guardBusy else { return [] }
        let rows = app.guardFolders
        var hints: [SettingsHintModel] = []
        if !rows.isEmpty && !rows.contains(where: { $0.state == .on }) {
            // "Turn on" only when some Claude folder really has Show limits and status off (else it would do nothing).
            let canTurnOn = rows.contains { $0.tool == .claude && $0.state == .needsConnect }
            hints.append(SettingsHintModel(id: "noguard", text: MemoryPauseText.settingNoGuard, offersTurnOn: canTurnOn,
                                           turnOnDir: nil))
        }
        if rows.contains(where: { $0.tool == .codex && $0.state == .on }) {
            hints.append(SettingsHintModel(id: "codex", text: Self.codexApprovalHint, offersTurnOn: false, turnOnDir: nil))
        }
        return hints
    }

    /// Inside Details: the way to skip the guard for one run.
    var guardSkipLine: String { "KEEL_GUARD_OFF=1 skips the guard for one run." }

    // MARK: - Usage (silent limit-reset detection)

    /// "Usage limits reset early" (on by default) and "Scheduled resets too" (off).
    var notifyLimitResetOn: Bool { app.config.notifyLimitReset }
    var notifyScheduledResetOn: Bool { app.config.notifyScheduledReset }
    func setNotifyLimitReset(_ on: Bool) { app.setNotifyLimitReset(on) }
    func setNotifyScheduledReset(_ on: Bool) { app.setNotifyScheduledReset(on) }

    /// The last five resets Keel noticed, newest first. Scheduled ones are listed only while the
    /// "Scheduled resets too" switch is on.
    var recentResetRows: [ResetRowModel] {
        let showScheduled = app.config.notifyScheduledReset
        return app.recentResets.filter { $0.kind == .early || showScheduled }
            .prefix(5).map { ResetRowModel(id: $0.id, text: ResetText.historyLine($0)) }
    }

    /// The one honest line about timing, shown under the list of recent resets and in the README.
    var resetFootnote: String {
        "Keel notices a reset the next time Codex or Claude reports usage."
    }

    func clearResets() { app.clearResetHistory() }

    func chooseIdle(_ id: String) { if let m = Int(id) { app.setIdleMinutes(m) } }
    func chooseMenuBar(_ id: String) { if let m = MenuBarMode(rawValue: id) { app.setMenuBarMode(m) } }
    func chooseWarn(_ id: String) { if let w = WarnLevel(rawValue: id) { app.setWarnAt(w) } }

    private static func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    // MARK: - Backups (Settings > Backups; see Settings/BackupsActions.swift)

    var backupsSectionTitle: String { BackupText.sectionTitle }
    var backupsTitle: String { BackupText.rowTitle }
    /// When the last backup was made, what goes in, and that restoring is copying a file back by hand.
    var backupsCaption: String {
        BackupText.caption(last: app.lastBackupDate, now: Date(), problem: app.backupProblem)
    }
    var backupBusy: Bool { app.backupBusy }
    var backUpNowTitle: String { app.backupBusy ? BackupText.backingUp : BackupText.backUpNow }
    var showBackupsTitle: String { BackupText.showInFinder }
    func backUpNow() { app.backUpNow() }
    func showBackupsInFinder() { app.showBackupsInFinder() }

    // MARK: - Support Keel

    /// "If Keel helps, a star on GitHub helps other people find it."
    var supportLine: String { SupportText.starLine }
    var starTitle: String { SupportText.settingsStarTitle }
    /// The section shows when the build's repository address is https (Keel's own repository by default).
    var showsSupport: Bool { app.buildConfig.repoURL != nil }
    func openStar() { app.openSupportPage(app.buildConfig.repoURL, link: .star) }

    // MARK: - Intents

    func close() { app.showingSettings = false }

    /// - direction: +1 or -1. GB move by 1, the battery floor by 5 %.
    func stepLeakThreshold(_ direction: Int) { app.setLeakThresholdGB(leakThresholdGB + direction) }
    func stepBatteryFloor(_ direction: Int) { app.setAwakeBatteryFloor(batteryFloor + 5 * direction) }
    func setLoginItem(_ on: Bool) {
        guard !loginItemBusy else { return }
        loginItemBusy = true
        loginItemAnswer = nil
        app.setLoginItem(on) { [weak self] result in
            guard let self = self else { return }
            self.loginItemBusy = false
            if let text = result.error { self.loginItemAnswer = (wanted: on, text: text) }
        }
    }
    func openLoginItemsSettings() { app.openLoginItemsSettings() }
    func showAppInFinder() { app.revealAppInFinder() }
    func openApplicationsFolder() { app.openApplicationsFolder() }
    func quit() { app.quitApp() }
    /// "Play introduction": the panel shows the first-launch steps once more.
    func showIntroduction() { app.restartOnboarding() }
}
