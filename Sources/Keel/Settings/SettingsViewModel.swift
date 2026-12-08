// SettingsViewModel.swift
// Layer: Features (view model for Settings).
// Display values and intents for Settings, sorted by subject (owner's decision 6): Agents (how Keel tells you,
// finished turns, stuck subagents, permission prompts), Usage limits (pause, budgets, credits and the usage
// notifications), Memory (the alert, the pause, things left running, fast growth), Mac (Open at login, the battery
// floor, lid-closed mode), Appearance, Backups, Advanced, and the footer. (The accounts have their own
// AccountsViewModel; the scan folders, "Counts as old after" and the removal mode are on the Cleanup tab.)
// Three rules the values follow:
//   - a number belongs to its switch and is only offered while that switch is on;
//   - a row that cannot apply on this Mac is left out (Codex rows without Codex, battery rows without a battery,
//     "Fast use without plan limits" without an API-key or cloud account, Open at login where it cannot work);
//   - an error is drawn under the control that caused it (`error(at:)`); only a problem nobody's click caused (a
//     config file Keel could not read) shows at the top, with Dismiss.
import Foundation
import Combine
import KeelCore

struct FolderRowModel: Identifiable {
    var id: String
    var display: String
}

/// A quiet hint under a Settings row, with a "Turn on" button when it names Show limits and status.
struct SettingsHintModel: Identifiable {
    var id: String
    var text: String
    /// Show a "Turn on" button (the same confirm card as the account row's Show limits and status switch).
    var offersTurnOn: Bool
    /// The Claude folder the button is for; nil means the current account's (or the first one that is off).
    var turnOnDir: String?
}

/// One folder in "How pausing works": "Claude Code · Work", its folder, and what the guard is doing there.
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

/// One line of "Recent resets" (under "A usage limit resets early"): "Codex · Weekly · reset early · Oct 23 16:40".
struct ResetRowModel: Identifiable {
    var id: String
    var text: String
}

/// Settings > Usage limits > "Pause agents at": Don't pause | At 90% | Different (for 5-hour and week).
enum LimitsMode: String {
    case off
    case at90
    case custom
}

/// The control an error belongs to: Settings draws `settingsError` right under it (decision 6), not at the top.
enum SettingsPlace: Equatable {
    case accounts
    case advancedAccounts
    case answerPrompts
    case pauseAt
    case credits
    case memoryPause
    case freeze
}

final class SettingsViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?
    private var errorWatch: AnyCancellable?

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

    /// "Different" was chosen, so the two level pickers stay up even if both levels happen to be 90%.
    private var customChosen = false {
        willSet { objectWillChange.send() }
    }

    /// The control the person used last in Settings, and when: an error that arrives within two minutes is drawn
    /// under it.
    private var lastUsed: (place: SettingsPlace, at: Date)?
    /// Where the current `settingsError` is drawn; nil: at the top (nobody's click in Settings caused it).
    private var errorPlace: SettingsPlace? {
        willSet { objectWillChange.send() }
    }

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
        // `settingsError` is one slot many features write; this decides once, when it arrives, which control it
        // belongs to.
        self.errorWatch = app.$settingsError.removeDuplicates().sink { [weak self] error in
            self?.settingsErrorArrived(error)
        }
    }

    // MARK: - Errors under the control that caused them

    /// Settings calls this for every control it forwards (and the Accounts blocks on any click inside them).
    func noteUsed(_ place: SettingsPlace) {
        lastUsed = (place, Date())
    }

    private func settingsErrorArrived(_ error: String?) {
        guard error != nil else {
            if errorPlace != nil { errorPlace = nil }
            return
        }
        if let used = lastUsed, app.showingSettings, Date().timeIntervalSince(used.at) < 120 {
            errorPlace = used.place
        } else {
            errorPlace = nil
        }
    }

    /// The error to draw under `place`, nil when it belongs elsewhere (or there is none).
    func error(at place: SettingsPlace) -> String? {
        errorPlace == place ? app.settingsError : nil
    }

    /// A problem no click in Settings caused (Keel could not read its config file at launch): at the top, with Dismiss.
    var topErrorText: String? { errorPlace == nil ? app.settingsError : nil }
    func dismissTopError() { app.settingsError = nil }

    /// Settings closed: an error that belonged to a control is old news now (it was shown where it happened).
    func settingsDisappeared() {
        if errorPlace != nil { app.settingsError = nil }
        lastUsed = nil
        if app.settingsRuntime.customLimitsRequested { app.settingsRuntime.customLimitsRequested = false }
        customChosen = false
    }

    /// The folder migration from Tend could not finish (or finished by copying): see AppModel.migrationNote.
    var migrationNote: String? { app.migrationNote }

    // MARK: - Top: notifications that cannot reach the person, and the one Codex step

    /// nil until macOS has answered the first status read (a moment after the panel opens).
    var notificationStatus: NotificationStatus? { app.notificationStatus }
    /// The banner at the top of Settings, only while something is to be done ("Notifications are off for Keel" with
    /// Open System Settings, or "not asked yet" with Allow). Nothing is drawn while all is well.
    var notificationBannerTitle: String? { notificationStatus?.action == nil ? nil : notificationStatus?.title }
    var notificationBannerCaption: String? { notificationStatus?.caption }
    var notificationBannerActionTitle: String? { notificationStatus?.action?.title }
    func notificationBannerAction() {
        guard let action = notificationStatus?.action else { return }
        app.performNotificationStatusAction(action)
    }

    /// Settings appeared: read the status again (the person may have changed it in System Settings).
    func settingsAppeared() {
        app.refreshNotificationStatus()
    }

    /// One Codex step for both features that need it (permission prompts and the pause), said once. It goes away once
    /// a request from Codex reached Keel (proof that Codex trusts Keel's entries).
    var codexTrustHint: String? {
        let guardInCodex = app.guardFolders.contains { $0.tool == .codex && $0.state == .on }
        let unproven = app.showsCodexTrustHint || (guardInCodex && !app.askRuntime.codexRequestSeen)
        return unproven ? SettingsText.codexTrustHint : nil
    }

    // MARK: - Agents

    var needsYouTitle: String { SettingsText.needsYouTitle }

    /// The accounts whose Claude Code has Show limits and status off (and whose folder exists): Keel can't see when
    /// they need the person.
    private var unwatchedAccounts: [Account] {
        app.config.accounts.filter { app.folderExists($0.claudeDir) && !app.limitsOn(for: $0) }
    }

    /// Under "An agent needs you": the last test's result, else the honest line (ux-5 N2): "Right away, with a
    /// sound" only when notifications reach the person and every account is watched; otherwise what is missing.
    var needsYouCaption: String {
        if let result = testNotificationResult { return result.line }
        return SettingsText.needsYouCaption(reach: app.noticeReach,
                                            unwatched: unwatchedAccounts.map { AccountText.displayName($0) },
                                            showsNames: app.showsAccountUI)
    }

    /// "Turn on" beside that line when an account is not watched (and notifications themselves work).
    var needsYouTurnOnDir: String? {
        guard app.noticeReach == nil || app.noticeReach == .banners else { return nil }
        return unwatchedAccounts.first?.claudeDir
    }

    let testNotificationTitle = "Send a test notification"
    var testNotificationBusy: Bool { testInFlight }
    private var testNotificationResult: NotificationTestResult? = nil {
        willSet { objectWillChange.send() }
    }
    private var testInFlight = false {
        willSet { objectWillChange.send() }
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

    /// "An agent finishes" (off by default).
    var notifyFinishedOn: Bool { app.config.notifyFinished }
    func setNotifyFinished(_ on: Bool) { app.setNotifyFinished(on) }

    /// "A subagent may be stuck" (on) and, only while it is on, how long a subagent may make no progress first.
    var notifyStuckTitle: String { "A subagent may be stuck" }
    var notifyStuckCaption: String { SubagentText.settingCaption }
    var notifyStuckOn: Bool { app.config.notifyStuck }
    func setNotifyStuck(_ on: Bool) { app.setNotifyStuck(on) }
    var stuckThresholdTitle: String { SubagentText.thresholdTitle }
    var stuckThresholdCaption: String { SubagentText.thresholdCaption }
    var stuckChoices: [ChoiceModel] {
        SubagentRules.thresholdChoices.map {
            ChoiceModel(id: String($0), title: SubagentText.thresholdLabel($0),
                        isSelected: app.config.stuckAfterMinutes == $0)
        }
    }
    func chooseStuck(_ id: String) { if let m = Int(id) { app.setStuckAfterMinutes(m) } }

    // "Answer permission prompts in Keel". The switch asks first (the confirm card), then adds Keel's entry to the
    // files of Claude Code and Codex; off takes it out again.
    var answerPromptsTitle: String { AskText.settingTitle }
    var answerPromptsCaption: String { AskText.settingCaption }
    var answerPromptsOn: Bool { app.config.answerPromptsInKeel }
    var answerPromptsBusy: Bool { app.askBusy }
    func setAnswerPrompts(_ on: Bool) {
        noteUsed(.answerPrompts)
        app.requestAnswerPrompts(on: on)
    }
    /// While it is on and no agent can be reached yet: "Turn on". (The Codex step is the one hint at the top.)
    var answerPromptsHints: [SettingsHintModel] {
        guard app.config.answerPromptsInKeel, !app.askHasTarget else { return [] }
        return [SettingsHintModel(id: "ask-target", text: AskText.settingNoTarget, offersTurnOn: true, turnOnDir: nil)]
    }
    var answerPromptsDetail: String { AskText.settingDetail }

    // Notifications that can wait (decision 5; the model is AppModel+NotificationsDelivery).
    var laterTitle: String { SettingsText.laterTitle }
    var laterCaption: String { SettingsText.laterCaption }
    var laterOn: Bool { app.noticeSettings.laterOn }
    func setLater(_ on: Bool) { app.setLaterNotices(on) }

    var quietTitle: String { SettingsText.quietTitle }
    var quietOn: Bool { app.noticeSettings.quietHoursOn }
    func setQuiet(_ on: Bool) { app.setQuietHours(on) }
    /// "Later notifications wait from 10 pm to 8 am."
    var quietLine: String { app.quietHoursLine }
    var quietFromText: String { NoticeSchedule.hourText(app.noticeSettings.quietFrom) }
    var quietUntilText: String { NoticeSchedule.hourText(app.noticeSettings.quietUntil) }
    /// One hour at a time, round the clock; never onto the other end (equal hours would mean "never quiet").
    func stepQuietFrom(_ direction: Int) {
        let s = app.noticeSettings
        app.setQuietHours(from: Self.nextHour(s.quietFrom, direction, avoiding: s.quietUntil), until: s.quietUntil)
    }
    func stepQuietUntil(_ direction: Int) {
        let s = app.noticeSettings
        app.setQuietHours(from: s.quietFrom, until: Self.nextHour(s.quietUntil, direction, avoiding: s.quietFrom))
    }
    static func nextHour(_ hour: Int, _ direction: Int, avoiding other: Int) -> Int {
        var next = ((hour + direction) % 24 + 24) % 24
        if next == other { next = ((next + direction) % 24 + 24) % 24 }
        return next
    }
    /// "2 notifications wait until 8 am." while Later notices are held, nil when none wait.
    var heldLine: String? {
        let s = app.noticeSettings
        let quietNow = NoticeSchedule.isQuiet(Date(), settings: s)
        return SettingsText.heldLine(count: app.heldNoticeCount, until: quietNow ? s.quietUntil : nil)
    }

    // MARK: - Usage limits: Pause agents at

    var sessionLimitsBusy: Bool { app.guardBusy }

    var pauseAtTitle: String { SettingsText.pauseAtTitle }

    /// Off when the feature is off; At 90% when both levels are 90%; otherwise Different (also when "Different" was
    /// chosen here, or the Now tab's "Different for 5-hour and week..." opened Settings). The budgets have their own
    /// row and do not decide the choice.
    var limitsMode: LimitsMode {
        let settings = app.config.sessionLimits
        if !settings.enabled { return .off }
        if customChosen || app.settingsRuntime.customLimitsRequested { return .custom }
        let at90 = settings.fiveHourPercent == SessionLimitSettings.nearLimitPercent
            && settings.weeklyPercent == SessionLimitSettings.nearLimitPercent
        return at90 ? .at90 : .custom
    }

    /// "Don't pause | At 90% | Different". Ids are the LimitsMode raw values.
    var limitsModeChoices: [ChoiceModel] {
        let mode = limitsMode
        return [ChoiceModel(id: LimitsMode.off.rawValue, title: SettingsText.pauseOff, isSelected: mode == .off),
                ChoiceModel(id: LimitsMode.at90.rawValue, title: SettingsText.pauseAt90, isSelected: mode == .at90),
                ChoiceModel(id: LimitsMode.custom.rawValue, title: SettingsText.pauseDifferent,
                            isSelected: mode == .custom, spoken: "Different for 5-hour and week")]
    }

    var pauseCaption: String {
        if app.guardBusy { return "Working\u{2026}" }
        let mode = limitsMode
        return SettingsText.pauseCaption(off: mode == .off, different: mode == .custom)
    }

    /// Don't pause turns the guard out at once. At 90% and Different turn it on behind the confirm card when it was
    /// off. While it is on, At 90% sets both levels to 90% at once (the budgets stay as they are) and Different shows
    /// the two pickers.
    func chooseLimitsMode(_ id: String) {
        guard let mode = LimitsMode(rawValue: id) else { return }
        noteUsed(.pauseAt)
        app.settingsRuntime.customLimitsRequested = false
        switch mode {
        case .off:
            customChosen = false
            app.requestSessionLimits(on: false)
        case .at90:
            customChosen = false
            if app.config.sessionLimits.enabled {
                app.setSessionLimitPercent(window: .fiveHour, percent: SessionLimitSettings.nearLimitPercent)
                app.setSessionLimitPercent(window: .weekly, percent: SessionLimitSettings.nearLimitPercent)
            } else {
                app.requestSessionLimits(on: true, applyingPreset: true)
            }
        case .custom:
            customChosen = true
            if !app.config.sessionLimits.enabled { app.requestSessionLimits(on: true) }
        }
    }

    /// The 5-hour and weekly pickers: only for Different, right under the choice (no fold).
    var showsLevelPickers: Bool { limitsMode == .custom }
    /// The budgets: only while agents pause at all.
    var showsBudgets: Bool { limitsMode != .off }
    /// The Codex budget only when Codex is on this Mac (or a budget is set and must stay reachable).
    var showsCodexBudget: Bool { codexPresent || app.config.sessionLimits.codexBudgetTokens != 0 }

    /// "Budget per session": its own row while agents pause (it used to hide in the Custom fold).
    var budgetTitle: String { "Budget per session" }
    var budgetCaption: String {
        showsCodexBudget
            ? "Pause one session when its estimated cost (Claude Code) or its tokens (Codex) reach this."
            : "Pause one session when its estimated cost reaches this."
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

    /// "Off | $2 | $5 | $10 | $20 | $50" per Claude Code session. Ids are whole dollars.
    var claudeBudgetChoices: [ChoiceModel] {
        let selected = app.config.sessionLimits.claudeBudgetUSD
        var items = [ChoiceModel(id: "0", title: "Off", isSelected: selected == 0)]
        for value in SessionLimitSettings.claudeBudgetChoices {
            items.append(ChoiceModel(id: String(value), title: SessionLimitText.wholeDollars(value), isSelected: selected == value))
        }
        return items
    }

    /// "Off | 1M | 2M | 5M | 10M" tokens per Codex session. Ids are token counts.
    var codexBudgetChoices: [ChoiceModel] {
        let selected = app.config.sessionLimits.codexBudgetTokens
        var items = [ChoiceModel(id: "0", title: "Off", isSelected: selected == 0)]
        for value in SessionLimitSettings.codexBudgetChoices {
            items.append(ChoiceModel(id: String(value), title: SessionLimitText.tokens(Double(value)), isSelected: selected == value))
        }
        return items
    }

    func chooseFiveHourLimit(_ id: String) {
        noteUsed(.pauseAt)
        if let v = Int(id) { app.setSessionLimitPercent(window: .fiveHour, percent: v) }
    }
    func chooseWeeklyLimit(_ id: String) {
        noteUsed(.pauseAt)
        if let v = Int(id) { app.setSessionLimitPercent(window: .weekly, percent: v) }
    }
    func chooseClaudeBudget(_ id: String) {
        noteUsed(.pauseAt)
        if let v = Int(id) { app.setSessionLimitClaudeBudget(v) }
    }
    func chooseCodexBudget(_ id: String) {
        noteUsed(.pauseAt)
        if let v = Int(id) { app.setSessionLimitCodexBudget(v) }
    }

    // "At 100%, pause instead of using paid credits" (off by default). Turning it on asks first when the guard is
    // not in the agents' files yet (the same card as Pause agents at).
    var creditsTitle: String { SettingsText.creditsTitle }
    var creditsCaption: String { app.guardBusy ? "Working\u{2026}" : SettingsText.creditsCaption }
    var pauseBeforeCreditsOn: Bool { app.config.pauseBeforeCredits }
    func setPauseBeforeCredits(_ on: Bool) {
        noteUsed(.credits)
        app.requestPauseBeforeCredits(on: on)
    }

    /// The watch line and the hints show while agents pause at a level or before credits (the same guard does both).
    var showsLimitsStatus: Bool { limitsMode != .off || app.config.pauseBeforeCredits }

    /// "Watching Work and Personal", "Watching Claude Code and Codex", "Not watching anything yet" (visible, not
    /// under Details: it says whether the pause works at all).
    var watchLine: String {
        if app.guardBusy { return "Working\u{2026}" }
        let rows = app.guardFolders
        var names: [String] = []
        for row in rows where row.tool == .claude && row.state == .on {
            let name = app.owningAccount(ofClaudeFolder: row.path).map { AccountText.displayName($0) }
                ?? row.name.replacingOccurrences(of: "Claude Code \u{00B7} ", with: "")
            if !names.contains(name) { names.append(name) }
        }
        let codexOn = rows.contains { $0.tool == .codex && $0.state == .on }
        return SettingsText.watchLine(claudeNames: names, codexOn: codexOn, showsNames: app.showsAccountUI)
    }

    /// An account Keel cannot watch yet, each with "Turn on" (Show limits and status).
    var limitsHints: [SettingsHintModel] {
        guard showsLimitsStatus, !app.guardBusy else { return [] }
        var hints: [SettingsHintModel] = []
        var seen = Set<String>()
        for row in app.guardFolders where row.tool == .claude && row.state == .needsConnect {
            let name = app.owningAccount(ofClaudeFolder: row.path).map { AccountText.displayName($0) }
                ?? row.name.replacingOccurrences(of: "Claude Code \u{00B7} ", with: "")
            guard seen.insert(name).inserted else { continue }
            let text = app.showsAccountUI ? "\(name) is not watched yet." : "Claude Code is not watched yet."
            hints.append(SettingsHintModel(id: "unwatched:" + row.path, text: text, offersTurnOn: true, turnOnDir: row.path))
        }
        return hints
    }

    /// "Turn on" next to a hint: the confirm card for Show limits and status (see AccountsViewModel.toggleClaudeHooks).
    func turnOnLimitsAndStatus(dir: String?) { app.requestTurnOnLimitsAndStatus(profileDir: dir) }
    var turnOnLabel: String { AccountText.turnOn }

    /// Each Claude Code profile and Codex folder, and whether the guard is in it ("How pausing works").
    var guardRows: [GuardRowModel] {
        app.guardFolders.map { folder in
            let status: String
            switch folder.state {
            case .on: status = "Keel's pause check is in place"
            case .off: status = "Keel's pause check is not added yet"
            case .needsConnect: status = "Show limits and status is off for this account, so it is not watched"
            case .missing: status = "Folder not found"
            }
            return GuardRowModel(id: folder.id, name: folder.name, path: Self.abbreviate(folder.path),
                                 status: status, isOn: folder.state == .on)
        }
    }

    /// The honest lines of "How pausing works".
    var sessionLimitsFootnote: String {
        "Agents finish their current step, then pause. Resume them on the Now tab."
    }
    var sessionLimitsDetail: String {
        "If Keel is not running, a pause lifts by itself within 10 minutes."
    }
    /// Inside "How pausing works": the way to skip the check for one run.
    var guardSkipLine: String { "KEEL_GUARD_OFF=1 skips the check for one run." }

    // MARK: - Usage limits: Tell me when

    // Usage credits and sessions using tokens fast (both on by default). Off keeps the Now-tab lines and the menu
    // bar; only the notification goes. See Usage/AppModel+Spend.swift.
    var notifyCreditsTitle: String { "An account starts using paid credits" }
    var notifyCreditsCaption: String {
        "When Claude or Codex carries on past a 5-hour or weekly limit on paid credits, or stops there. Once per limit window."
    }
    var notifyCreditsOn: Bool { app.config.notifyCredits }
    func setNotifyCredits(_ on: Bool) { app.setNotifyCredits(on) }

    var notifyBurnTitle: String { "A session uses tokens fast" }
    var notifyBurnCaption: String {
        "When one session's pace would use up the 5-hour limit within the hour. Once per session and window."
    }
    var notifyBurnOn: Bool { app.config.notifyTokenBurn }
    func setNotifyBurn(_ on: Bool) { app.setNotifyTokenBurn(on) }

    /// "Fast use without plan limits": an API key or a cloud provider has no 5-hour limit, so a session counts as
    /// fast above an amount an hour. Shown under "A session uses tokens fast" while it is on, and only when an
    /// account uses an API key or a cloud provider (or a value was changed and must stay reachable). Shown with the
    /// notification off too: the Now tab's fast-use lines use the same amounts.
    var showsBurnFallback: Bool {
        let keyed = app.claudeAuthStates.values.contains {
            ClaudeAuthStatusParser.state($0) == .apiKey || ClaudeAuthStatusParser.usesCloudProvider($0)
        }
        return keyed || app.config.burnDollarsPerHour != Config.defaultBurnDollarsPerHour
            || app.config.burnTokensPerHour != Config.defaultBurnTokensPerHour
    }
    /// The Codex stepper only with Codex on this Mac (or a changed value).
    var showsCodexBurnFallback: Bool {
        codexPresent || app.config.burnTokensPerHour != Config.defaultBurnTokensPerHour
    }
    var burnFallbackTitle: String { "Fast use without plan limits" }
    var burnFallbackCaption: String {
        "With an API key or a cloud provider there is no 5-hour limit to measure against. A session above this pace counts as fast."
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

    /// "A usage limit resets early" (on by default) and, only while it is on, "Scheduled resets too" (off) and the
    /// last resets Keel noticed.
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

    /// The one honest line about timing, under the reset rows.
    var resetFootnote: String {
        "Keel notices a reset the next time Codex or Claude reports usage."
    }

    func clearResets() { app.clearResetHistory() }

    // MARK: - Memory

    /// "Off | Very tight | Getting tight": the memory notification. Ids are the WarnLevel raw values.
    var warnTitle: String { "Tell me when memory is" }
    var warnChoices: [ChoiceModel] {
        [ChoiceModel(id: WarnLevel.off.rawValue, title: SettingsText.memoryOff, isSelected: app.config.warnAt == .off),
         ChoiceModel(id: WarnLevel.critical.rawValue, title: SettingsText.memoryVeryTight,
                     isSelected: app.config.warnAt == .critical),
         ChoiceModel(id: WarnLevel.elevated.rawValue, title: SettingsText.memoryGettingTight,
                     isSelected: app.config.warnAt == .elevated)]
    }
    func chooseWarn(_ id: String) { if let w = WarnLevel(rawValue: id) { app.setWarnAt(w) } }

    /// "Off | Very tight | Getting tight": the memory pause, with the same words. Ids are `MemoryPauseSetting` raw values.
    var memoryPauseTitle: String { "Pause agents when memory is" }
    var memoryPauseChoices: [ChoiceModel] {
        MemoryPauseSetting.allCases.map { setting in
            let title: String
            switch setting {
            case .off: title = SettingsText.memoryOff
            case .veryTight: title = SettingsText.memoryVeryTight
            case .gettingTight: title = SettingsText.memoryGettingTight
            }
            return ChoiceModel(id: setting.rawValue, title: title, isSelected: app.config.pauseOnMemory == setting,
                               spoken: MemoryPauseText.choiceTitle(setting))
        }
    }
    var memoryPauseCaption: String {
        if app.guardBusy { return "Working\u{2026}" }
        return MemoryPauseText.settingCaption
    }

    /// Off to a level goes through the confirm card (the check is added to the agents' files); the rest is at once.
    func chooseMemoryPause(_ id: String) {
        guard let setting = MemoryPauseSetting(rawValue: id) else { return }
        noteUsed(.memoryPause)
        app.requestMemoryPause(setting)
    }

    /// "Also freeze running commands": only while a memory pause level is chosen.
    var freezeCommandsVisible: Bool { app.config.pauseOnMemory != .off }
    var freezeCommandsTitle: String { MemoryPauseText.freezeTitle }
    var freezeCommandsCaption: String { MemoryPauseText.freezeCaption }
    var freezeCommandsOn: Bool { app.config.freezeCommandsOnMemory }
    func setFreezeCommands(_ on: Bool) {
        noteUsed(.freeze)
        app.setFreezeCommands(on)
    }

    /// "Stop chats editors left behind" (off by default): Keel stops by itself only the editor chats it is sure about,
    /// after 10 quiet minutes (Memory/AppModel+LeftBehind.swift).
    var stopLeftBehindTitle: String { LeftBehindText.autoStopSettingTitle }
    var stopLeftBehindCaption: String { LeftBehindText.autoStopSettingCaption }
    var stopLeftBehindOn: Bool { app.config.stopLeftBehindAutomatically }
    func setStopLeftBehind(_ on: Bool) { app.setStopLeftBehindAutomatically(on) }

    /// "How a memory pause works": what it holds, what it cannot do and what freezing means.
    var memoryPauseDetails: [String] {
        var lines = [MemoryPauseText.settingScope, MemoryPauseText.limitNote]
        if freezeCommandsVisible { lines.append(MemoryPauseText.freezeDetail) }
        return lines
    }

    /// While a memory pause is on and Keel cannot reach any agent yet: "Turn on" for Show limits and status.
    var memoryPauseHints: [SettingsHintModel] {
        guard app.config.pauseOnMemory != .off, !app.guardBusy else { return [] }
        let rows = app.guardFolders
        guard !rows.isEmpty, !rows.contains(where: { $0.state == .on }) else { return [] }
        // "Turn on" only when some Claude folder really has Show limits and status off (else it would do nothing).
        let canTurnOn = rows.contains { $0.tool == .claude && $0.state == .needsConnect }
        return [SettingsHintModel(id: "noguard", text: MemoryPauseText.settingNoGuard, offersTurnOn: canTurnOn,
                                  turnOnDir: nil)]
    }

    /// "Something left running holds memory" (on by default): the batched notification about quiet processes and
    /// idle sessions that hold a lot of memory.
    var notifyIdleTitle: String { "Something left running holds memory" }
    var notifyIdleCaption: String { "When quiet processes or idle agent sessions hold a lot of memory." }
    var notifyIdleOn: Bool { app.config.notifyIdle }
    func setNotifyIdle(_ on: Bool) { app.setNotifyIdle(on) }

    /// "30 min | 1 hour | 2 hours". Ids are the minutes. Always shown: the Memory tab's "Quiet for a while" and its
    /// offer to stop use it too, not only the notification.
    var idleTitle: String { "Counts as left running after" }
    var idleCaption: String { "How long it stays quiet before the Memory tab offers to stop it (and, with the switch on, Keel tells you)." }
    var idleChoices: [ChoiceModel] {
        let titles = [30: "30 min", 60: "1 hour", 120: "2 hours"]
        return Config.idleChoices.map {
            ChoiceModel(id: String($0), title: titles[$0] ?? "\($0) min", isSelected: app.config.idleMinutes == $0)
        }
    }
    func chooseIdle(_ id: String) { if let m = Int(id) { app.setIdleMinutes(m) } }

    /// "Something grows fast": a switch (ux-4 F1: the number had no Off), and under it, only while on, how much growth
    /// in about 11 minutes is worth a notification (1 to 8 GB). Off keeps the Memory tab's card.
    var leakTitle: String { "Something grows fast" }
    var notifyLeakOn: Bool { app.config.notifyLeak }
    func setNotifyLeak(_ on: Bool) { app.setNotifyLeak(on) }
    var leakThresholdTitle: String { "Counts as fast growth at" }
    var leakThresholdGB: Int { app.config.leakThresholdGB }
    var leakThresholdText: String { "\(leakThresholdGB) GB" }
    /// "When something grows by 2 GB in about 11 minutes" (the real numbers).
    var leakAlertCaption: String {
        "When something grows by \(leakThresholdGB) GB in \(LeakDetector.windowPhrase)."
    }
    var canDecreaseLeakThreshold: Bool { leakThresholdGB > 1 }
    var canIncreaseLeakThreshold: Bool { leakThresholdGB < 8 }
    func stepLeakThreshold(_ direction: Int) { app.setLeakThresholdGB(leakThresholdGB + direction) }

    // MARK: - Mac: Open at login

    /// False where Open at login cannot work (a temporary copy macOS made, the disk image, no app bundle): the switch
    /// is off and cannot be used, and the place note below says why and offers the move.
    var loginItemCanApply: Bool { LoginItemText.cannotTurnOn(for: app.appLocation) == nil }
    /// On when Keel will really open at login, and also while macOS waits for the person to allow it (that is what
    /// they asked for; tapping it then turns it off and unregisters).
    var loginItemOn: Bool {
        loginItemCanApply && (app.loginItemStatus.isOn || app.loginItemStatus == .needsApproval)
    }
    /// True while a change is on its way to macOS: the switch ignores taps, and its caption says so.
    private var loginItemBusy = false {
        willSet { objectWillChange.send() }
    }
    /// The last use of the switch that did not end as asked: what was asked, and the sentence to show.
    private var loginItemAnswer: (wanted: Bool, text: String)? = nil {
        willSet { objectWillChange.send() }
    }
    /// One plain line under "Open at login": "Checking with macOS..." while busy, "Waiting for you to allow Keel..."
    /// while macOS waits, or how Keel opens while the launch agent does the job.
    var loginItemCaption: String? {
        if loginItemBusy { return LoginItemText.working }
        if !loginItemCanApply { return nil }
        if app.loginItemStatus == .needsApproval { return SettingsText.loginApprovalCaption }
        return app.loginItemStatus == .launchAgent ? LoginItemText.agentCaption : nil
    }
    /// Why the switch did not change (or why the launch-time repair failed), with the next step. Shown right under
    /// the switch. Gone once the switch shows what was asked. Not shown where it cannot apply (the place note says it).
    var loginItemProblem: String? {
        guard loginItemCanApply else { return nil }
        if let answer = loginItemAnswer, loginItemOn != answer.wanted { return answer.text }
        return app.loginItemRepairProblem
    }
    /// The exact words (with the file) for "Login item file"; nil unless the launch agent does the job.
    var loginItemDetail: String? {
        app.loginItemStatus == .launchAgent ? LoginItemText.launchAgent : nil
    }
    /// True while macOS waits for the person to allow Keel in System Settings > Login Items (the button shows).
    var loginItemNeedsApproval: Bool { loginItemCanApply && app.loginItemStatus == .needsApproval }

    /// The note when Keel runs from a temporary copy, a disk image or outside Applications; nil when all is well.
    var loginItemPlaceNote: String? { LoginItemText.placeNote(for: app.appLocation) }
    var loginItemPlaceTitle: String { LoginItemText.placeTitle }
    /// "Move to Applications" in that note: the same card as at launch.
    var showsMoveButton: Bool { app.canMoveToApplications }
    var moveButtonTitle: String { AppMoveText.settingsButton }
    func moveToApplications() { app.requestAppMove() }
    /// "Show in Finder" selects the copy the person opened; for a temporary copy macOS made whose original is not
    /// known, there is nothing useful to show, so the button is left out.
    var showsShowInFinder: Bool { app.appLocation != .translocated || app.appOriginalPath != nil }

    func setLoginItem(_ on: Bool) {
        guard !loginItemBusy, loginItemCanApply else { return }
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

    // MARK: - Mac: battery and lid (MacBooks only)

    /// False on a Mac without a battery: the Agent Awake battery floor and lid-closed mode are left out there.
    var hasBattery: Bool { app.lastPower.batteryPercent != nil }

    var batteryFloor: Int { app.config.awakeBatteryFloor }
    var batteryFloorText: String { "\(batteryFloor)%" }
    var canDecreaseBatteryFloor: Bool { batteryFloor > 10 }
    var canIncreaseBatteryFloor: Bool { batteryFloor < 80 }
    /// - direction: +1 or -1; the battery floor moves by 5 %.
    func stepBatteryFloor(_ direction: Int) { app.setAwakeBatteryFloor(batteryFloor + 5 * direction) }

    var lidModeOn: Bool { app.config.lidModeEnabled }
    var lidHours: Int { app.config.lidModeHours }
    var lidHoursText: String { "\(lidHours) h" }
    var canDecreaseLidHours: Bool { lidHours > LidModeRules.minHours }
    var canIncreaseLidHours: Bool { lidHours < LidModeRules.maxHours }
    /// "Off", why it waits, "On · lid can close until 2:30 am · stops at 25% battery", or "Restoring ...".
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
    /// Under the lid rows while lid-closed mode is on (it explains when the lid still sleeps the Mac).
    var lidFootnote: String {
        "Closing the lid puts a MacBook to sleep unless lid-closed mode is running, or it has power, an external display and a keyboard or mouse attached."
    }
    func setLidMode(_ on: Bool) { app.setLidModeEnabled(on) }
    func stepLidHours(_ direction: Int) { app.setLidModeHours(lidHours + direction) }
    func restoreSleepNow() { app.restoreSleepNow() }

    // MARK: - Appearance

    /// "Match system | Light | Dark". Ids are the AppearanceMode raw values.
    var appearanceChoices: [ChoiceModel] {
        [ChoiceModel(id: AppearanceMode.system.rawValue, title: "Match system", isSelected: app.config.appearance == .system),
         ChoiceModel(id: AppearanceMode.light.rawValue, title: "Light", isSelected: app.config.appearance == .light),
         ChoiceModel(id: AppearanceMode.dark.rawValue, title: "Dark", isSelected: app.config.appearance == .dark)]
    }
    var themeCaption: String { "The menu bar icon follows macOS, whatever you pick here." }
    func chooseAppearance(_ id: String) { if let m = AppearanceMode(rawValue: id) { app.setAppearance(m) } }

    var menuBarChoices: [ChoiceModel] {
        [ChoiceModel(id: MenuBarMode.limits.rawValue, title: "AI limits", isSelected: app.config.menuBarMode == .limits),
         ChoiceModel(id: MenuBarMode.memory.rawValue, title: "Memory", isSelected: app.config.menuBarMode == .memory)]
    }
    var menuBarCaption: String {
        "AI limits shows how much of the limit is used. Memory shows three blocks that fill as memory is used."
    }
    func chooseMenuBar(_ id: String) { if let m = MenuBarMode(rawValue: id) { app.setMenuBarMode(m) } }

    // "Colour account badges in the menu bar" (on by default). Shown only in AI limits mode with two or more
    // accounts: with one account there is nothing to tell apart. The menu bar shows only the account in use (decision
    // 3), so the colour says which account that is. See Store/AppModel+MenuBar.swift.
    var colorAccountBadgesVisible: Bool { app.config.menuBarMode == .limits && app.showsAccountUI }
    var colorAccountBadgesTitle: String { "Colour account badges in the menu bar" }
    var colorAccountBadgesCaption: String {
        "The Claude badge takes the colour of the account in use, from Settings > Accounts. Numbers still turn amber and red near a limit."
    }
    var colorAccountBadgesOn: Bool { app.config.colorAccountBadges }
    func setColorAccountBadges(_ on: Bool) { app.setColorAccountBadges(on) }

    // MARK: - Advanced

    var advancedOpen: Bool { advancedExpanded }
    func toggleAdvanced() { advancedExpanded.toggle() }

    // MARK: - Backups (Settings > Backups; see Settings/BackupsActions.swift)

    var backupsSectionTitle: String { BackupText.sectionTitle }
    /// When the last backup was made, what goes in, and that restoring is copying a file back by hand.
    var backupsCaption: String {
        BackupText.caption(last: app.lastBackupDate, now: Date(), problem: app.backupProblem)
    }
    var backupBusy: Bool { app.backupBusy }
    var backUpNowTitle: String { app.backupBusy ? BackupText.backingUp : BackupText.backUpNow }
    var showBackupsTitle: String { BackupText.showInFinder }
    func backUpNow() { app.backUpNow() }
    func showBackupsInFinder() { app.showBackupsInFinder() }

    // MARK: - Support Keel and the footer

    /// "If Keel helps, a star on GitHub helps other people find it."
    var supportLine: String { SupportText.starLine }
    var starTitle: String { SupportText.settingsStarTitle }
    /// The section shows when the build's repository address is https (Keel's own repository by default).
    var showsSupport: Bool { app.buildConfig.repoURL != nil }
    func openStar() { app.openSupportPage(app.buildConfig.repoURL, link: .star) }

    var versionText: String {
        AppModel.isDevBuild ? "Keel (dev build)" : "Keel " + AppModel.appVersion
    }

    /// "Keel uses 31 MB memory · 4.2 MB on disk": Keel's own cost, next to the version in the footer.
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

    // MARK: - Intents

    func close() { app.showingSettings = false }
    func quit() { app.quitApp() }
    /// "Run setup again": the panel shows every step of the setup once more, as a replay.
    func showIntroduction() { app.restartOnboarding() }

    // MARK: - Helpers

    /// Codex is on this Mac: a Codex folder of an account (or ~/.codex) exists, or a Codex session runs.
    private var codexPresent: Bool {
        if app.codexGuardFolders().contains(where: { app.folderExists($0) }) { return true }
        return app.sessions.contains { $0.kind == .codex }
    }

    private static func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
