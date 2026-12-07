// AppModel+Analytics.swift
// Layer: Features. Opt-in, anonymous usage stats (see Sources/KeelCore/Analytics and the README next to this
// file). Everything funnels through ONE entry point, `track(_:)`:
//   - a build with no PostHog key (BuildConfig.hasAnalytics false): `analyticsClient` is nil and every call
//     here returns at once. No client, no network object, no UI (the queue object exists but stays idle).
//   - consent nil (not decided): the event is held in memory only (cap 500), never written, never sent
//   - consent false: dropped
//   - consent true: queued, and sent in batches (see AnalyticsClient)
// Threading: everything here is main-thread state; `track` may be called from any thread (it hops to main
// first, with the time of the call). The queue and the request live on `analyticsQueue` inside the client.
// Cheap on main: a dictionary lookup and one async hop per event. Nothing here touches the disk except a
// few UserDefaults writes: the first-run date (once, in a build with a key, whatever the consent; only used for
// the install-age range), and the id, the day of app_active and the once-per-tool marks only while consent is true.
import Foundation
import KeelCore

extension AppModel {

    // MARK: - State

    /// True when this build has usage stats at all (a key and an https host in Info.plist).
    var hasAnalytics: Bool { analyticsClient != nil }

    var analyticsMode: AnalyticsMode {
        AnalyticsRules.mode(consent: config.analyticsConsent, hasAnalytics: analyticsClient != nil)
    }

    /// The one-time card on the Now tab.
    var analyticsAskCardShown: Bool {
        AnalyticsRules.showsAskCard(hasAnalytics: hasAnalytics, consent: config.analyticsConsent,
                                    onboardingDone: config.onboardingDone)
    }

    /// Called once at the end of `init`: the first-launch date, the saved once-only marks, and the client's
    /// state from the saved consent. With no key in the build, nothing at all happens.
    func prepareAnalytics() {
        guard analyticsClient != nil else { return }
        let existing = analyticsStore.firstSeen()
        // The first-seen key is new, so an upgrade has none either: only a Mac that never finished the
        // introduction counts as a first launch.
        analyticsFirstLaunch = existing == nil && !config.onboardingDone
        if let date = existing {
            analyticsFirstSeen = date
        } else {
            analyticsFirstSeen = analyticsLaunchedAt
            analyticsStore.saveFirstSeen(analyticsLaunchedAt)
        }
        analyticsLastActive = analyticsStore.lastActive()
        analyticsLimitsSeenSaved = analyticsStore.limitsSeen()
        analyticsLevels = analyticsStore.levelsSent()
        onboardingStatsOptIn = config.analyticsConsent == true
        applyAnalyticsMode()
    }

    /// Puts the client in the state the saved consent asks for. Off also deletes the id.
    private func applyAnalyticsMode() {
        guard let client = analyticsClient else { return }
        switch analyticsMode {
        case .off:
            analyticsStore.deleteId()
            client.setState(.off)
        case .holding:
            client.setState(.holding)
        case .sending:
            client.setState(.sending(id: analyticsStore.id() ?? analyticsStore.createId()))
        }
    }

    // MARK: - The entry point

    /// Records one event. A no-op without a key; held while consent is undecided; dropped when declined.
    /// Safe from any thread.
    func track(_ event: AnalyticsEvent, at date: Date = Date()) {
        guard analyticsClient != nil else { return }
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.track(event, at: date) }
            return
        }
        guard let client = analyticsClient, analyticsMode != .off else { return }
        client.record(AnalyticsRules.queued(event, context: analyticsContext(now: date), at: date))
    }

    /// The properties every event carries.
    private func analyticsContext(now: Date) -> AnalyticsContext {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let days = AnalyticsRules.installAgeDays(firstSeen: analyticsFirstSeen, now: now)
        return AnalyticsContext(appVersion: AppModel.appVersion,
                                macOS: AnalyticsContext.macOSText(major: os.majorVersion, minor: os.minorVersion),
                                arch: AnalyticsContext.currentArch,
                                sessionId: analyticsSessionId,
                                installAge: AnalyticsRules.installAgeBucket(days: days),
                                accounts: AnalyticsRules.bucket(config.accounts.count))
    }

    // MARK: - Consent

    /// The Settings switch, the Now card and the introduction's switch all end here. On: a fresh random id,
    /// everything held so far is kept for the first flush, `analytics_opted_in` is queued and sent at once.
    /// Off: the id is deleted and anything queued is dropped. No event is sent for opting out.
    func setAnalyticsConsent(_ on: Bool, source: AnalyticsOptInSource) {
        guard let client = analyticsClient else { return }
        let wasOn = config.analyticsConsent == true
        updateConfig { $0.analyticsConsent = on }
        if on {
            let id = analyticsStore.id() ?? analyticsStore.createId()
            client.setState(.sending(id: id))
            // What was only remembered in memory while undecided is saved now.
            analyticsLimitsSeenSaved.formUnion(analyticsLimitsSeenRun)
            analyticsStore.saveLimitsSeen(analyticsLimitsSeenSaved)
            analyticsStore.saveLevelsSent(analyticsLevels)
            if let last = analyticsLastActive { analyticsStore.saveLastActive(last) }
            if !wasOn { track(.analyticsOptedIn(source: source)) }
            client.flush()
        } else {
            analyticsStore.deleteId()
            analyticsSessionId = UUID().uuidString
            client.setState(.off)
        }
    }

    /// The Now card's two buttons. Either one removes the card for good (consent is no longer nil).
    func answerAnalyticsAsk(share: Bool) {
        setAnalyticsConsent(share, source: .nowCard)
    }

    /// The Settings switch.
    func setAnalyticsConsentFromSettings(_ on: Bool) {
        setAnalyticsConsent(on, source: .settings)
    }

    // MARK: - Throttling

    /// True when `interval` seconds passed since the last time this returned true for `key` (memory only).
    func analyticsDue(_ key: String, interval: TimeInterval, now: Date) -> Bool {
        guard AnalyticsRules.isDue(last: analyticsThrottleMarks[key], interval: interval, now: now) else { return false }
        analyticsThrottleMarks[key] = now
        return true
    }

    // MARK: - Launch, tick, quit

    /// Sent a moment after launch (so a link that opened Keel can say "url"). `launchSource` comes from the
    /// App layer: login item only when macOS said so, "unknown" when Open at login is on and it did not say.
    func trackLaunch(source: AnalyticsLaunchSource) {
        track(.appLaunched(source: source, firstLaunch: analyticsFirstLaunch), at: analyticsLaunchedAt)
    }

    /// Called from `apply` on every refresh: once a day app_active, the usage levels, and the 30 minute flush.
    func analyticsTick(_ r: TickResult) {
        guard let client = analyticsClient, analyticsMode != .off else { return }
        let now = r.now
        // app_active: once per local calendar day, after the first moments (discovery of Codex folders and
        // the login item state are asynchronous at launch).
        if now.timeIntervalSince(analyticsLaunchedAt) >= 15,
           AnalyticsRules.isNewDay(last: analyticsLastActive, now: now) {
            analyticsLastActive = now
            if analyticsMode == .sending { analyticsStore.saveLastActive(now) }
            track(.appActive(claudeConnected: profiles.contains { $0.isConnected },
                             codexFound: !discoveredCodexHomes.isEmpty || r.codexLimits != nil,
                             agentAwakeOn: awakeEnabled, lidModeEnabled: config.lidModeEnabled,
                             sessionLimitsOn: config.sessionLimits.enabled, openAtLogin: loginItemStatus.isOn,
                             checkForUpdates: config.checkForUpdates, notifyFinished: config.notifyFinished,
                             appearance: config.appearance, menuBarMode: config.menuBarMode), at: now)
        }
        observeLimitsForAnalytics(r)
        // The periodic flush is looked at most once a minute.
        if analyticsDue("flush-tick", interval: 60, now: now) { client.tick(now: now) }
    }

    /// Called at the end of `shutdown`: the last events, then a send that never holds quit for more than 2 s.
    /// While consent is undecided or declined nothing is sent (the held events are simply lost).
    func analyticsShutdown() {
        guard let client = analyticsClient, analyticsMode != .off else { return }
        let now = Date()
        if awake.hold {
            track(.awakeEnded(reason: .quit), at: now)
        }
        if lidMode.phase == .active { track(.lidRunEnded(reason: .quit), at: now) }
        track(.appQuit(uptimeSeconds: now.timeIntervalSince(analyticsLaunchedAt)), at: now)
        if analyticsMode == .sending { client.flushAndWait(timeout: 2) }
    }

    // MARK: - The panel

    /// Called from `panelDidOpen`.
    func analyticsPanelOpened(source: AnalyticsPanelSource) {
        guard analyticsMode != .off else { return }
        track(.panelOpened(source: source))
        if showsOnboarding { return }
        if selectedTab == .memory && !showingSettings { trackMemoryTabState() }
    }

    /// Called from the `selectedTab` observer: a tab view only when the tab really changed.
    func analyticsTabChanged(from old: PanelTab) {
        guard analyticsMode != .off, old != selectedTab, !showsOnboarding else { return }
        track(.tabViewed(selectedTab.analyticsTab))
        if selectedTab == .memory { trackMemoryTabState() }
    }

    /// Called from the `showingSettings` observer.
    func analyticsSettingsChanged(from old: Bool) {
        guard analyticsMode != .off, !old, showingSettings else { return }
        track(.settingsOpened)
    }

    /// memory_tab_state: with each view of the Memory tab, at most once an hour.
    private func trackMemoryTabState() {
        let now = Date()
        guard analyticsDue("memory_tab_state", interval: 3600, now: now) else { return }
        track(.memoryTabState(leftovers: report.leftovers.count, idleProcesses: idleItems.count,
                              dockerRunning: !(docker?.containers.isEmpty ?? true),
                              pressure: AnalyticsRules.pressure(memory.pressure)), at: now)
    }

    // MARK: - Notifications

    /// A notification was really shown (the App layer calls this after macOS accepted it).
    func analyticsNotificationShown(id: String) {
        guard let kind = AnalyticsRules.notificationKind(forId: id) else { return }
        track(.notificationShown(kind))
    }

    /// A notification, or one of its buttons, was clicked.
    func analyticsNotificationClicked(id: String) {
        guard let kind = AnalyticsRules.notificationKind(forId: id) else { return }
        track(.notificationClicked(kind))
    }

    /// macOS was really asked (it had not been asked before) and answered. Sent for the setup's question and for
    /// the first-notification question alike.
    func analyticsNotificationPermission(_ answer: NotificationPermission) {
        track(.notificationPermissionResult(answer == .granted ? .granted : .denied))
    }

    // MARK: - The introduction

    /// The introduction appeared (once per showing).
    func analyticsOnboardingAppeared() {
        guard analyticsMode != .off, !analyticsOnboardingStarted else { return }
        analyticsOnboardingStarted = true
        track(.onboardingStarted)
    }

    /// A step is on screen. `index` counts from 0; each step is sent once per showing.
    func analyticsOnboardingStep(index: Int) {
        guard analyticsMode != .off, analyticsOnboardingSteps.insert(index).inserted else { return }
        track(.onboardingStepViewed(step: index + 1))
    }

    // MARK: - Small helpers for the call sites

    func trackError(_ area: AnalyticsErrorArea, _ code: AnalyticsFailure) {
        track(.errorShown(area: area, code: code))
    }

    func trackFeature(_ feature: AnalyticsFeature, on: Bool, source: AnalyticsToggleSource) {
        track(.featureToggled(feature, on: on, source: source))
    }

    func trackSessionJumped(pid: Int32) {
        guard let session = sessions.first(where: { $0.pid == pid }),
              let agent = AnalyticsRules.agent(session.kind) else { return }
        track(.sessionJumped(agent: agent, host: AnalyticsRules.hostCategory(session.host)))
    }

    // MARK: - Usage limits

    /// limits_first_seen (once per install per tool) and limit_threshold_crossed (once per tool, window and
    /// level per reset window). Only the level (70, 90, 100) is sent, never the exact percentage.
    private func observeLimitsForAnalytics(_ r: TickResult) {
        var tools: [(AnalyticsAgent, [ProfileLimits])] = []
        if !r.claudeLimits.isEmpty { tools.append((.claude, r.claudeLimits)) }
        if let codex = r.codexLimits { tools.append((.codex, [codex])) }
        var changed = false
        for (tool, list) in tools {
            if list.contains(where: { $0.fiveHour != nil || $0.weekly != nil }) { trackLimitsFirstSeen(tool) }
            for kind in [LimitWindowKind.fiveHour, LimitWindowKind.weekly] {
                // The fullest window of this tool (with several Claude accounts, the highest one).
                var bestPercent: Double?
                var bestReset: Date?
                for limits in list {
                    guard let window = kind == .fiveHour ? limits.fiveHour : limits.weekly else { continue }
                    let percent = window.effectivePercent(now: r.now)
                    if bestPercent == nil || percent > (bestPercent ?? 0) {
                        bestPercent = percent
                        bestReset = window.resetsAt
                    }
                }
                guard let percent = bestPercent else { continue }
                let analyticsWindow = AnalyticsRules.window(kind)
                let key = tool.rawValue + "." + analyticsWindow.rawValue
                let before = analyticsLevels[key] ?? [:]
                let result = AnalyticsRules.limitCrossings(percent: percent, resetsAt: bestReset, sent: before)
                if result.sent != before {
                    analyticsLevels[key] = result.sent
                    changed = true
                }
                for level in result.levels {
                    track(.limitThresholdCrossed(tool: tool, window: analyticsWindow, level: level), at: r.now)
                }
            }
        }
        if changed && analyticsMode == .sending { analyticsStore.saveLevelsSent(analyticsLevels) }
    }

    private func trackLimitsFirstSeen(_ tool: AnalyticsAgent) {
        let name = tool.rawValue
        if analyticsLimitsSeenSaved.contains(name) || analyticsLimitsSeenRun.contains(name) { return }
        analyticsLimitsSeenRun.insert(name)
        track(.limitsFirstSeen(tool))
        // Remembered on disk only once the user has opted in (see setAnalyticsConsent for the earlier ones).
        if analyticsMode == .sending {
            analyticsLimitsSeenSaved.insert(name)
            analyticsStore.saveLimitsSeen(analyticsLimitsSeenSaved)
        }
    }
}
