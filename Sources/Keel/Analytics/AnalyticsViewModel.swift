// AnalyticsViewModel.swift
// Layer: Features (view model for opt-in usage stats).
// The values and intents of Settings > Usage stats, the one-time ask card on the Now tab and the switch on
// the last introduction step. All words come from KeelCore (`AnalyticsText`), and the "What's sent" list is
// generated from the event enum, so it can never drift from what is sent. Views never see AppModel.
// Without a PostHog key in the build, `available` is false and nothing here is drawn.
import Foundation
import Combine
import KeelCore

/// The words of the Now card.
struct AnalyticsAskModel {
    var title: String
    var body: String
    var accept: String
    var decline: String
}

final class AnalyticsViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    /// True when this build has usage stats (a key in Info.plist). Everything below is hidden otherwise.
    var available: Bool { app.hasAnalytics }

    // MARK: - Settings > Usage stats

    var switchTitle: String { AnalyticsText.switchTitle }
    var line: String { AnalyticsText.settingsLine }
    /// On only when the user opted in; off while undecided or declined.
    var isOn: Bool { app.config.analyticsConsent == true }
    func setOn(_ on: Bool) { app.setAnalyticsConsentFromSettings(on) }

    var whatsSentTitle: String { AnalyticsText.whatsSentTitle }
    var whatsSentExpanded: Bool { app.panelUI.analyticsSentExpanded }
    func toggleWhatsSent() {
        objectWillChange.send()
        app.panelUI.analyticsSentExpanded.toggle()
    }
    /// The count shown at the end of the disclosure row ("62 events").
    var whatsSentCount: String { "\(AnalyticsText.sentList.count) events" }
    var whatsSentIntro: String { AnalyticsText.whatsSentIntro }
    /// "If you turn stats on, events from the current run so far are included." Only while undecided or off.
    var heldNote: String? { app.config.analyticsConsent == nil ? AnalyticsText.heldNote : nil }   // after a no, nothing was kept
    var sentLines: [AnalyticsSentLine] { AnalyticsText.sentList }

    // MARK: - The ask card on the Now tab

    /// The card, or nil: with a key, nobody decided yet and the introduction is done.
    var askCard: AnalyticsAskModel? {
        guard app.analyticsAskCardShown else { return nil }
        return AnalyticsAskModel(title: AnalyticsText.askTitle, body: AnalyticsText.askBody,
                                 accept: AnalyticsText.askAccept, decline: AnalyticsText.askDecline)
    }
    func answerAsk(share: Bool) { app.answerAnalyticsAsk(share: share) }

    // MARK: - The introduction's switch

    /// Shown on the last step only in a build with a key.
    var showsOnboardingSwitch: Bool { AnalyticsRules.showsOnboardingSwitch(hasAnalytics: app.hasAnalytics) }
    var onboardingSwitchOn: Bool { app.onboardingStatsOptIn }
    var onboardingCaption: String { AnalyticsText.onboardingCaption }
    func setOnboardingSwitch(_ on: Bool) { app.onboardingStatsOptIn = on }
}
