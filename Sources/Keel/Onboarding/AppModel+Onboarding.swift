// AppModel+Onboarding.swift
// Layer: Store (extension of AppModel).
// The first-launch introduction's state: whether it is done (Config.onboardingDone), what Skip and Start
// do, the profile the last step's "Turn on" acts on, and "Show the introduction again" (Settings > Advanced). The flag lives in config.json like every
// other setting; nothing here touches the disk by itself.
import Foundation
import KeelCore

extension AppModel {
    /// True while the introduction is the panel's content.
    var showsOnboarding: Bool { !config.onboardingDone }

    /// The Claude Code profile the last step's "Show limits and status" row acts on: the active account's, else the
    /// default profile, else the first one found. nil when none exists yet.
    var onboardingProfile: ClaudeProfile? {
        if let account = config.activeAccount { return claudeProfile(for: account) }
        return profiles.first(where: { $0.isDefault }) ?? profiles.first
    }

    /// Skip or Start: remember it, show the normal panel, then say what migrated (if anything) once.
    /// - statsOn: the "Share anonymous usage stats" switch when Start was pressed; nil for Skip, which leaves
    ///   the consent as it was (undecided stays undecided: the Now tab asks later).
    /// - skippedAtStep: the step (1 to 6) Skip was pressed on; nil for Start.
    func completeOnboarding(statsOn: Bool? = nil, skippedAtStep: Int? = nil) {
        if hasAnalytics {
            // Recorded before the answer is applied: while undecided it is held, so a yes sends it with the
            // opt-in flush right away and a no drops it with everything else.
            if let step = skippedAtStep {
                track(.onboardingSkipped(atStep: step))
            } else {
                track(.onboardingCompleted(statsOptIn: statsOn == true))
            }
            let decided = AnalyticsRules.consentAfterOnboarding(current: config.analyticsConsent, statsOn: statsOn)
            if let decided = decided, decided != config.analyticsConsent {
                setAnalyticsConsent(decided, source: .onboarding)
            }
        }
        updateConfig { $0.onboardingDone = true }
        showingSettings = false
        showMigrationNoticeIfDue()
    }

    /// Settings > "Show the introduction again".
    func restartOnboarding() {
        analyticsOnboardingStarted = false
        analyticsOnboardingSteps = []
        onboardingStatsOptIn = config.analyticsConsent == true
        updateConfig { $0.onboardingDone = false }
        showingSettings = false
    }

    /// The quiet notice after a migration from Tend: shown as a toast once the introduction is out of the
    /// way (it is held back while the introduction is the panel's content). The "pending" and "shown"
    /// flags live in UserDefaults (MigrationRules), so a notice that was held back is still due on the
    /// next open, and it is shown exactly once. The Codex line ("run /hooks once") joins it, or comes
    /// alone when the guard in Codex's hooks.json was rewritten after the main notice was shown.
    func showMigrationNoticeIfDue() {
        guard config.onboardingDone else { return }
        let notice = LegacyMigration.takeNotice()
        let retrust = LegacyMigration.takeCodexRetrustNotice()
        if let text = MigrationRules.noticeText(migration: notice, codexRetrust: retrust) { showToast(text) }
    }
}
