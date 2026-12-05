// OnboardingViewModel.swift
// Layer: Features (view model for the first-launch setup).
// What the three screens show (what Keel found, the five goal rows with their ticks, the plan's bullets and exact
// files, the result of each goal, the switches of the last screen) and the intents behind their buttons. The state
// itself (`onboardingFlow`) lives in AppModel, because the panel's views, and this view model with them, are thrown
// away whenever the panel closes. The words are KeelCore's (OnboardingModel, OnboardingGoals); views never see AppModel.
import Foundation
import AppKit
import Combine
import KeelCore

/// One goal row on screen 1.
struct OnboardingGoalRow: Identifiable, Equatable {
    let goal: OnboardingGoal
    let title: String
    let caption: String
    let isOn: Bool

    var id: String { goal.id }
    /// What VoiceOver reads: the title and the caption (the tick is its value).
    var accessibilityLabel: String { "\(title). \(caption)" }
}

/// One goal row on screen 3.
struct OnboardingDoneRow: Identifiable, Equatable {
    enum State: Equatable {
        /// Being set up (the macOS notification question can take a while).
        case working
        case done
        case failed
    }

    let goal: OnboardingGoal
    let title: String
    let state: State
    /// The result's words (or "Setting up..."): what is on, or the cause.
    let text: String
    let canRetry: Bool

    var id: String { goal.id }
    var accessibilityLabel: String {
        switch state {
        case .working: return "\(title). \(text)"
        case .done: return "\(title). Done. \(text)"
        case .failed: return "\(title). Problem. \(text)"
        }
    }
}

final class OnboardingViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Where the person is

    var screen: OnboardingModel.Screen { app.onboardingFlow.screen }
    var eyebrow: String { OnboardingModel.eyebrow(screen) }

    /// Skip is in the header of the first two screens; on the last one the setup is done, so Open Keel is the way out.
    var showsSkip: Bool { screen != .done }

    /// Read when a screen appears: Reduce motion shows the boat as a still picture.
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Has VoiceOver say the title of the screen that just appeared (nothing while VoiceOver is off).
    func announce(_ text: String) { app.platform.announce(text) }

    /// The title of a screen, for VoiceOver.
    func title(of screen: OnboardingModel.Screen) -> String {
        switch screen {
        case .goals: return OnboardingModel.goalsTitle
        case .changes: return OnboardingModel.changesTitle
        case .done: return OnboardingModel.doneTitle
        }
    }

    // MARK: - Screen 1: goals

    private var found: OnboardingFound { app.onboardingFound() }

    /// "Found Claude Code (Work, Personal) and Codex, 2 agents running", or the not-found sentence.
    var foundLine: String { OnboardingGoals.foundLine(found) }

    /// The goals offered (only memory, disk and awake while no agent was found), each with its tick.
    var goalRows: [OnboardingGoalRow] {
        let picked = app.onboardingSelection()
        let floor = app.config.awakeBatteryFloor
        return OnboardingGoals.offered(found: found).map { goal in
            OnboardingGoalRow(goal: goal, title: goal.title, caption: goal.caption(batteryFloor: floor),
                              isOn: picked.contains(goal))
        }
    }

    /// "Set up 3 things", or "Skip setup" with nothing ticked.
    var primaryTitle: String { OnboardingGoals.primaryTitle(count: app.onboardingPlan().goals.count) }

    func toggle(_ goal: OnboardingGoal) { app.toggleOnboardingGoal(goal) }
    func continueFromGoals() { app.continueOnboardingFromGoals() }

    // MARK: - Screen 2: what changes

    /// One plain line per change.
    var changeBullets: [String] { app.onboardingPlan().changes.map { $0.text } }

    /// The exact files, behind "Details".
    var detailGroups: [OnboardingDetailGroup] { app.onboardingConsentDetails(for: app.onboardingPlan()) }

    func back() { app.backOnboardingToGoals() }
    func turnOn() { app.turnOnOnboardingChanges() }

    // MARK: - Screen 3: you're set

    /// One row per goal that was set up, with its real result (or "Setting up...").
    var doneRows: [OnboardingDoneRow] {
        let flow = app.onboardingFlow
        return flow.shownGoals.map { goal -> OnboardingDoneRow in
            if flow.applying.contains(goal) {
                return OnboardingDoneRow(goal: goal, title: goal.title, state: .working,
                                         text: OnboardingModel.workingWord, canRetry: false)
            }
            let result = flow.result(for: goal)
            return OnboardingDoneRow(goal: goal, title: goal.title, state: result?.ok == true ? .done : .failed,
                                     text: result?.text ?? "", canRetry: result?.canRetry ?? false)
        }
    }

    var doneSubtitle: String {
        doneRows.isEmpty ? OnboardingModel.doneSubtitleNothing : OnboardingModel.doneSubtitleSomething
    }

    /// "One more step for Codex ..." once a pause goal that worked is on screen and Codex was found.
    var codexNote: String? {
        let flow = app.onboardingFlow
        guard flow.applying.isEmpty else { return nil }
        let worked = Set(flow.results.filter { $0.ok }.map { $0.goal })
        return OnboardingGoals.codexTrustNote(codexFound: found.codex, goals: worked)
    }

    func tryAgain(_ goal: OnboardingGoal) { app.retryOnboardingGoal(goal) }

    // Open at login: on at first (a replay shows what it is now), applied when Open Keel is pressed.

    var openAtLoginOn: Bool { app.onboardingFlow.openAtLoginOn(current: app.config.openAtLogin) }
    func setOpenAtLogin(_ on: Bool) { app.onboardingFlow.openAtLogin = on }

    /// "Keel is not in your Applications folder ..." (or the temporary-location note), nil when the app is in place.
    var openAtLoginNote: String? { LoginItemText.placeNote(for: app.appLocation) }

    // Usage stats (opt-in): the switch, only in a build with a PostHog key.

    var showsStatsSwitch: Bool { OnboardingModel.showsStatsSwitch(screen: screen, hasAnalytics: app.hasAnalytics) }
    var statsSwitchTitle: String { AnalyticsText.switchTitle }
    var statsSwitchCaption: String { AnalyticsText.onboardingCaption }
    var statsSwitchOn: Bool { app.onboardingStatsOptIn }
    func setStatsSwitch(_ on: Bool) { app.onboardingStatsOptIn = on }

    // Star and sponsor: a quiet ask at the end of the last screen. Each opens the browser and leaves the setup open.

    var supportLine: String { showsSponsor ? SupportText.starLine : SupportText.starOnlyLine }
    var starTitle: String { SupportText.starTitle }
    var sponsorTitle: String { SupportText.sponsorShortTitle }
    var showsStar: Bool { app.buildConfig.repoURL != nil }
    var showsSponsor: Bool { app.buildConfig.sponsorURL != nil }
    func openStar() { app.openSupportPage(app.buildConfig.repoURL, link: .star, closesPanel: false) }
    func openSponsor() { app.openSupportPage(app.buildConfig.sponsorURL, link: .sponsor, closesPanel: false) }

    // MARK: - Leaving

    /// "Open Keel": Open at login and the stats switch are applied as shown, and the normal panel shows. The stats switch
    /// (when this build has one) decides the consent: on = opted in, off = declined.
    func openKeel() {
        app.finishOnboarding(statsOn: app.hasAnalytics ? app.onboardingStatsOptIn : nil)
    }

    /// "Skip for now": writes nothing, marks the setup seen, leaves the stats consent undecided.
    func skip() {
        app.completeOnboarding(statsOn: nil, skippedAtStep: OnboardingModel.number(screen))
    }

    // MARK: - Usage stats

    /// The setup appeared, and a screen is on screen. Each is sent once per showing.
    func appeared() { app.analyticsOnboardingAppeared() }
    func screenShown(_ screen: OnboardingModel.Screen) { app.analyticsOnboardingStep(index: screen.rawValue) }
}
