// OnboardingViewModel.swift
// Layer: Features (view model for the first-launch introduction).
// The real values the introduction shows (the user's pause line and their 5-hour usage, when Keel has read
// it, the current account's Connect state) and the intents behind its buttons (Skip, Start, Turn on, the
// usage stats switch). The timing and the words are
// KeelCore's OnboardingModel; views never see AppModel.
import Foundation
import AppKit
import Combine
import KeelCore

final class OnboardingViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Real values

    /// The Session limits pause line (90 unless the user chose another).
    var limit: Int { OnboardingModel.limit(from: app.config.sessionLimits.fiveHourPercent) }

    /// The bar in step 2: the first tool in the menu bar's order that has a 5-hour reading (Claude, then Codex),
    /// as a percent, exactly as the menu bar and the Now tab count it (0 once the window has reset). With no
    /// reading yet (a fresh install) it is the sample, and the picture says "Example".
    var limitReading: OnboardingModel.LimitReading {
        let now = Date()
        for provider in app.usageProviders {
            guard let window = provider.limits.fiveHour else { continue }
            let tool = provider.badge.style == .filled ? LimitProvider.claude : LimitProvider.codex
            return OnboardingModel.limitReading(provider: tool.displayName, percent: window.effectivePercent(now: now))
        }
        return OnboardingModel.limitReading(provider: nil, percent: nil)
    }

    /// The row on the last step: "Show limits and status" + Turn on, "Limits are on for <account>", or nothing
    /// when there is no Claude Code profile to connect. Follows the current account (`onboardingProfile`).
    var connectRow: OnboardingModel.ConnectRow {
        let profile = app.onboardingProfile
        return OnboardingModel.connectRow(found: profile != nil, connected: profile?.isConnected ?? false,
                                          account: profile?.label ?? "")
    }

    /// Read when the introduction opens: Reduce motion shows every step whole, with a Next button.
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// True while VoiceOver is running: the introduction then waits on every step (read once when it opens).
    var voiceOverRunning: Bool { NSWorkspace.shared.isVoiceOverEnabled }

    /// Has VoiceOver read the title of the step that just appeared (nothing while VoiceOver is off).
    func announce(_ text: String) { app.platform.announce(text) }

    func copy(step: Int) -> OnboardingModel.Copy {
        OnboardingModel.copy(step: step, limit: limit)
    }

    // MARK: - Intents

    /// "Start" (last step): the introduction is done, the normal panel shows. The usage stats switch (when this
    /// build has one) decides the consent: on = opted in, off = declined.
    func start() {
        app.completeOnboarding(statsOn: app.hasAnalytics ? app.onboardingStatsOptIn : nil)
    }

    /// "Skip" (top right) on step `step` (counted from 0): the consent stays undecided.
    func skip(atStep step: Int) {
        app.completeOnboarding(statsOn: nil, skippedAtStep: step + 1)
    }

    /// "Turn on": the usual confirm card for the account in use (the same one Settings shows). The card is
    /// the gate; nothing is written until it is confirmed, and the shared connect code sends the analytics.
    func connectClaude() {
        guard let profile = app.onboardingProfile else { return }
        app.requestToggleClaudeConnection(profile: profile)
    }

    // MARK: - Usage stats (opt-in)

    /// The switch above Start, only in a build with a PostHog key.
    var showsStatsSwitch: Bool { app.hasAnalytics }
    var statsSwitchTitle: String { AnalyticsText.switchTitle }
    var statsSwitchCaption: String { AnalyticsText.onboardingCaption }
    var statsSwitchOn: Bool { app.onboardingStatsOptIn }
    func setStatsSwitch(_ on: Bool) { app.onboardingStatsOptIn = on }

    /// The introduction appeared, and a step is on screen (counted from 0). Each is sent once per showing.
    func appeared() { app.analyticsOnboardingAppeared() }
    func stepShown(_ step: Int) { app.analyticsOnboardingStep(index: step) }
}
