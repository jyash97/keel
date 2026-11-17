// AppModel+Resets.swift
// Layer: Features. Silent usage-limit reset detection for Codex and Claude (see KeelCore/Usage:
// ResetDetector, ResetTracker, ResetNotice, LimitResetStore).
// It uses only numbers Keel already reads (Codex session logs, Claude's status line): no network, no new
// process, no credentials: Claude's login is a hash of the oauthAccount email Keel already reads;
// Codex's is auth.json's modification time (stat only). Every tick's result is handed to `observeLimitResets`, which compares each
// account's windows with the snapshot kept from the last look, saves what changed, tells the user about
// early resets (when the setting is on) and publishes the history for the Now tab and Settings.
// Main thread only: the tracker, the history and `recentResets` are all main-thread state, and the work
// per tick is a handful of comparisons.
import Foundation
import KeelCore

extension AppModel {

    // MARK: - Launch

    /// Reads the saved snapshots and history (called once from `init`), so a reset that happened while
    /// Keel was closed is still noticed at the first look.
    func loadLimitResets() {
        resetTracker = ResetTracker(snapshots: resetStore.loadSnapshots(), history: resetStore.loadHistory())
        recentResets = resetTracker.history
    }

    // MARK: - Every tick

    /// Compares the numbers of this tick with the last look. Called from `apply` on the main thread.
    func observeLimitResets(_ r: TickResult) {
        let before = resetTracker.history
        var readings: [LimitReading] = []
        for limits in r.claudeLimits {
            if let reading = claudeReading(from: limits, accountCount: r.claudeLimits.count,
                                           loginTag: r.claudeLoginTags[limits.profileDir]) {
                readings.append(reading)
            }
        }
        if let codex = r.codexReading, let reading = codexReading(from: codex) {
            readings.append(reading)
        }
        if readings.isEmpty { return }

        var events: [LimitResetEvent] = []
        var numbersChanged = false
        var touched = false
        for reading in readings {
            let observation = resetTracker.observe(reading, now: r.now)
            events.append(contentsOf: observation.events)
            if observation.numbersChanged { numbersChanged = true }
            if observation.touched { touched = true }
        }

        // Save when a number changed. A snapshot that only moved its "seen at" time is saved at most
        // every 5 minutes: losing a few minutes only makes the "between ... and ..." range wider.
        if numbersChanged || (touched && r.now.timeIntervalSince(lastSnapshotSave) >= 300) {
            resetStore.saveSnapshots(resetTracker.snapshots)
            lastSnapshotSave = r.now
        }
        if !events.isEmpty {
            resetStore.saveHistory(resetTracker.history)
            recentResets = resetTracker.history
            for event in events {
                track(.limitResetDetected(tool: AnalyticsRules.agent(event.provider), early: event.kind == .early),
                      at: r.now)
            }
            announceLimitResets(events, alreadyNoticed: before)
        }
    }

    /// One notification per account (both windows in one body). Early resets when "Tell me when usage
    /// limits reset early" is on; scheduled ones only when the second switch is on as well. Clicking
    /// it opens the panel on the Now tab (see `openFromNotification`).
    private func announceLimitResets(_ events: [LimitResetEvent], alreadyNoticed: [LimitResetEvent]) {
        guard config.notifyLimitReset else { return }
        let notices = ResetNotice.make(from: events, includeScheduled: config.notifyScheduledReset,
                                       alreadyNoticed: alreadyNoticed)
        for notice in notices {
            platform.notify(id: notice.id, title: notice.title, body: notice.body, cooldown: 0)
        }
    }

    // MARK: - Turning the numbers into readings

    /// The key of a Claude profile: its cleaned config folder.
    func resetAccountKey(forClaudeDir dir: String) -> String {
        var key = ProfileDiscovery.normalize(dir)
        if key.isEmpty { key = ProfileDiscovery.normalize(paths.defaultClaudeDir) }
        return key
    }

    private func claudeReading(from limits: ProfileLimits, accountCount: Int, loginTag: String?) -> LimitReading? {
        guard limits.fiveHour != nil || limits.weekly != nil else { return nil }
        let key = resetAccountKey(forClaudeDir: limits.profileDir)
        // The label is only worth saying when there is more than one account to tell apart.
        var label = ""
        if config.accounts.count > 1 || profiles.count > 1 || accountCount > 1 {
            let account = AccountRules.account(forClaudeDir: key, accounts: config.accounts,
                                               defaultClaudeDir: paths.defaultClaudeDir)
            let profile = profiles.first { $0.dir == key }
            label = account?.label ?? profile?.label
                ?? ProfileDiscovery.defaultLabel(forDir: key, home: paths.home)
        }
        return LimitReading(provider: .claude, accountKey: key, accountLabel: label,
                            observedAt: limits.asOf, planType: nil, limitId: nil,
                            fiveHour: limits.fiveHour, fiveMinutes: nil,
                            weekly: limits.weekly, weekMinutes: nil, loginTag: loginTag)
    }

    private func codexReading(from codex: CodexUsageReading) -> LimitReading? {
        let key = ProfileDiscovery.normalize(codex.limits.profileDir)
        if key.isEmpty { return nil }
        var label = ""
        if config.accounts.count > 1,
           let owner = AccountRules.account(forCodexHome: key, accounts: config.accounts,
                                            defaultCodexHome: paths.defaultCodexDir) {
            label = owner.label
        }
        return LimitReading(provider: .codex, accountKey: key, accountLabel: label,
                            observedAt: codex.limits.asOf, planType: codex.planType, limitId: codex.limitId,
                            fiveHour: codex.limits.fiveHour, fiveMinutes: codex.fiveMinutes,
                            weekly: codex.limits.weekly, weekMinutes: codex.weekMinutes,
                            loginTag: codex.loginTag)
    }

    // MARK: - What the screens show

    /// "Reset early · today 16:40" for a usage row whose account was reset early in the last 24 hours,
    /// else nil. Used by the Now tab and the menu bar tooltip.
    func limitResetNote(for provider: UsageProvider, now: Date) -> String? {
        let kind: LimitProvider
        let key: String
        switch provider.badge.style {
        case .outlined:
            kind = .codex
            key = ProfileDiscovery.normalize(provider.limits.profileDir)
        case .filled:
            kind = .claude
            key = resetAccountKey(forClaudeDir: provider.limits.profileDir)
        }
        guard let event = ResetText.latestEarly(in: recentResets, provider: kind, accountKey: key, now: now) else {
            return nil
        }
        return ResetText.noteLine(event, now: now)
    }

    // MARK: - Settings

    func setNotifyLimitReset(_ on: Bool) {
        updateConfig { $0.notifyLimitReset = on }
    }

    func setNotifyScheduledReset(_ on: Bool) {
        updateConfig { $0.notifyScheduledReset = on }
    }

    /// Settings > Usage > Clear: empties the list (and with it the notes on the usage rows). The kept
    /// snapshots stay, so the next look still compares.
    func clearResetHistory() {
        resetTracker.clearHistory()
        resetStore.saveHistory([])
        recentResets = []
        updateMenuBar(now: Date())
    }
}
