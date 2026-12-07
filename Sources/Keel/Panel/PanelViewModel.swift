// PanelViewModel.swift
// Layer: Features (view model for the panel shell: header, tabs, footer, overlays).
// PanelView talks only to this class. It also creates the per-screen view models, so no view ever
// holds the AppModel (the store) directly.
import Foundation
import Combine
import KeelCore

final class PanelViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    // The screen view models are made the first time their screen is shown (lazy), not all at once when
    // the panel opens: each one subscribes to the store and rebuilds its rows on every change, so a
    // screen that is never opened should cost nothing.
    private(set) lazy var now = NowViewModel(app: app)
    private(set) lazy var memory = MemoryViewModel(app: app)
    private(set) lazy var workspace = WorkspaceViewModel(app: app)
    private(set) lazy var library = LibraryViewModel(app: app)
    private(set) lazy var settings = SettingsViewModel(app: app)
    /// The header pill, its dropdown, the editor restart card and Settings > Accounts.
    private(set) lazy var accounts = AccountsViewModel(app: app)
    /// The update notice (Settings > Updates and the footer line).
    private(set) lazy var updates = UpdatesViewModel(app: app)
    /// Opt-in usage stats (Settings > Usage stats).
    private(set) lazy var analytics = AnalyticsViewModel(app: app)
    /// The first-launch introduction (shown instead of the tabs until it is finished or skipped).
    private(set) lazy var onboarding = OnboardingViewModel(app: app)

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Tabs

    var tabs: [PanelTab] { PanelTab.allCases }
    var selectedTab: PanelTab { app.selectedTab }
    var showingSettings: Bool { app.showingSettings }
    /// True while the first-launch introduction is the panel's content.
    var showsOnboarding: Bool { app.showsOnboarding }

    /// True for the tab that looks selected (none while Settings is open).
    func isSelected(_ tab: PanelTab) -> Bool { tab == app.selectedTab && !app.showingSettings }

    func select(_ tab: PanelTab) {
        app.selectedTab = tab
        app.showingSettings = false
    }

    /// True while the Cleanup tab's sticky action bar is on screen (the toast and cards are lifted above it).
    var cleanupBarVisible: Bool {
        selectedTab == .workspace && !showingSettings && workspace.showsActionBar
    }

    /// The tab bar as a segmented control: one choice per tab (id = the tab's raw value).
    var tabChoices: [ChoiceModel] {
        Array(tabs.enumerated()).map { index, tab in
            // The tooltip names the keyboard shortcut (Command-1 ... Command-4, see StatusItemController) and
            // the tab's one-line purpose (which is drawn above the tab only for its first visits, TabSubtitle).
            ChoiceModel(id: tab.rawValue, title: tab.title, isSelected: isSelected(tab),
                        help: "\(tab.title) (\u{2318}\(index + 1))" + (tab.subtitle.map { ". " + $0 } ?? ""))
        }
    }

    func selectTab(id: String) {
        if let tab = PanelTab(rawValue: id) { select(tab) }
    }

    func toggleSettings() { app.showingSettings.toggle() }

    // MARK: - Header and footer

    var headerStatusText: String { app.headerStatusText }
    var headerStatusTone: Tone { app.headerStatusTone }
    var awakeOn: Bool { app.awakeEnabled }
    /// The Agent Awake line ("Agent Awake is off", "Keeping your Mac awake while agents work · stops at 25% battery").
    /// While lid-closed mode is asking, active or restoring, its own sentence replaces it
    /// ("Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery").
    var awakeLine: String { app.lidFooterLineOrArmed ?? app.awake.line }
    /// One extra quiet line while lid-closed mode is on but waiting (nil otherwise).
    var awakeSubline: String? { app.lidFooterExtra }
    /// The footer's tooltip: what Agent Awake does and the lid. On a laptop with lid-closed mode off it also says
    /// where lid-closed mode is (the footer has no second line for it).
    var awakeHelp: String {
        let laptop = app.lastPower.batteryPercent != nil
        return laptop && !app.config.lidModeEnabled ? AwakeRules.footerHelpLaptop : AwakeRules.footerHelp
    }
    func openLidSettings() { app.openSettings(section: .mac) }
    /// The account dropdown's "Turn on" for new terminals (a confirm card follows).
    func turnOnNewTerminals() {
        // The toggle turns the hook off when it is connected: only ever ask to turn it on from here.
        guard app.shellHookState == .notConnected else { return }
        app.requestShellHookToggle()
    }

    /// True while the Mac is actually kept awake (not "Waiting" or "Paused").
    var awakeHolding: Bool { app.awake.hold }

    func setAwake(_ on: Bool) { app.setAwake(on) }

    /// The footer's "Start lid-closed mode" while a lid-closed run could start (the only way the password prompt
    /// opens), nil otherwise.
    var lidOfferTitle: String? { app.lidOfferTitle }
    func startLidRunNow() { app.startLidRunNow() }

    // MARK: - Leftover sleep state (lid-closed mode)

    /// True while sleep is turned off on this Mac and no Keel watchdog manages it (and, for the soft
    /// card, it was not dismissed in this run).
    var lidLeftoverVisible: Bool { app.lidLeftoverShown }
    /// The firm wording when a Keel run did not end normally, the soft one otherwise.
    var lidLeftoverMessage: String {
        app.lidLeftoverFirm ? LidModeRules.leftoverFirmMessage : LidModeRules.leftoverSoftMessage
    }
    /// Only the soft card may be set aside: while a run is unfinished, sleep stays off until it is restored.
    var lidLeftoverCanDismiss: Bool { !app.lidLeftoverFirm }
    var lidLeftoverButton: String { LidModeRules.leftoverButton }
    var lidRestoreBusy: Bool { app.lidRestoreBusy }
    func restoreLeftoverSleep() { app.restoreLeftoverSleep() }
    func dismissLidLeftover() { app.dismissLidLeftover() }

    /// The soft card about a lid-closed startup file left in /Library/LaunchDaemons (sleep is normal).
    var lidStartupFileVisible: Bool { app.lidStartupFileShown }
    func removeLidStartupFile() { app.removeLidStartupFile() }
    func dismissLidStartupFile() { app.dismissLidStartupFile() }

    // MARK: - Move Keel to Applications (Settings/AppModel+AppMove.swift)

    /// The card, nil when none is up. Drawn like the confirm card, never at the same time as it.
    var appMoveCard: AppMoveCardModel? { app.confirm == nil ? app.appMoveCard : nil }
    var appMoveBusy: Bool { app.appMoveBusy }
    func acceptAppMove() { app.acceptAppMove() }
    func declineAppMove() { app.declineAppMove() }

    // MARK: - Overlays

    var toastText: String? { app.toast }
    /// An error toast stays longer and can be clicked away.
    var toastIsError: Bool { app.toastIsError }
    func dismissToast() { app.dismissToast() }
    var confirm: ConfirmRequest? { app.confirm }
    var survivorCard: SurvivorCard? { app.survivorCard }

    /// The result of Library > Compare…, as plain text lines (nil when there is none).
    // Built from the store directly, so drawing the overlays does not create the Library view model.
    var libraryCompareCard: LibraryCompareCardModel? {
        guard let result = app.libraryCompare else { return nil }
        return LibraryContentBuilder.compareCard(result, now: Date())
    }

    func closeLibraryCompare() { app.dismissLibraryCompare() }

    /// The "Make all skills global" card (nil when closed).
    var globalSkillsCard: GlobalSkillsCardModel? {
        guard let draft = app.globalSkillsDraft, app.confirm == nil else { return nil }
        return GlobalSkillsContentBuilder.card(draft: draft)
    }

    /// A card that asks something is up (the confirm card, Add account, Compare, Use everywhere, Move to
    /// Applications): what is behind it takes no keys, so Return and Tab belong to the card.
    var modalCardShown: Bool {
        app.confirm != nil || app.addAccountDraft != nil || app.libraryCompare != nil || globalSkillsCard != nil
            || app.appMoveCard != nil
    }

    func acceptConfirm() { app.acceptConfirm() }
    func acceptConfirmAlternate() { app.acceptConfirmAlternate() }
    func cancelConfirm() { app.cancelConfirm() }
    func forceQuit() { app.forceQuitSurvivors() }
    func dismissSurvivors() { app.dismissSurvivors() }

    // MARK: - Scrolling to a Memory section (from a notification action or the Now tab)

    /// The section the panel should scroll to, once, or nil: a Memory section ("leftovers" or "idle") while the
    /// Memory tab is showing, a Skills section ("library:mcp") while the Skills tab is showing, or a Settings
    /// section ("settings:limits", see SettingsSection) while Settings is open.
    var pendingScrollTarget: String? {
        guard let target = app.scrollTarget else { return nil }
        if app.showingSettings { return target.hasPrefix(SettingsSection.scrollPrefix) ? target : nil }
        // A Skills section ("library:mcp"): "Needs a look" at the top of the Skills tab jumps to it.
        if app.selectedTab == .library { return target.hasPrefix(LibraryContentBuilder.scrollPrefix) ? target : nil }
        return app.selectedTab == .memory && !target.hasPrefix(SettingsSection.scrollPrefix) ? target : nil
    }

    func didScroll() {
        if app.scrollTarget != nil { app.scrollTarget = nil }
    }
}
