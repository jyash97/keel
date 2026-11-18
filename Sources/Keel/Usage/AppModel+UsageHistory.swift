// AppModel+UsageHistory.swift
// Layer: Features. The daily usage history: how many points of each account's WEEKLY limit were used on
// each day, and whether the week is on pace (see KeelCore/Usage: UsageHistoryRules, UsageHistoryText,
// UsageHistoryStore).
// It uses only the used percent Keel already reads every tick (Claude's status line, Codex's session log
// line with `rate_limits`): no transcripts, no tokens, no network, no new process. What is saved is
// numbers and account keys in usage-history.json; account names and colours are looked up when the chart
// is built, so renaming an account renames its history.
// Main thread only, like `resetTracker`: the work per tick is a handful of comparisons, and the file
// (a few KB) is written on its own queue at most once a minute, and once on quit.
import Foundation
import KeelCore

/// Writes of usage-history.json go through one queue, so the write on quit comes after the earlier ones.
private let usageHistoryQueue = DispatchQueue(label: "app.keel.usage-history", qos: .utility)

extension AppModel {

    // MARK: - Launch and quit

    /// Reads the saved history (called once from `init`).
    func loadUsageHistory() {
        usageHistory = UsageHistoryRules.prune(UsageHistoryStore(paths: paths).load(), now: Date(), calendar: .current)
        usageHistoryDirty = false
        usageHistorySavedAt = nil
    }

    /// Writes what is not saved yet and waits for it (called from `shutdown`).
    func shutdownUsageHistory() {
        let store = UsageHistoryStore(paths: paths)
        let snapshot = usageHistory
        let needed = usageHistoryDirty
        usageHistoryDirty = false
        usageHistoryQueue.sync {
            if needed { store.save(snapshot) }
        }
    }

    // MARK: - Every tick

    /// Adds this tick's numbers to the history. Called from `apply` on the main thread. Waits until the accounts'
    /// logins are known (`usageKeysReady`), so a second folder on one login never gets a history of its own.
    func recordUsageHistory(_ r: TickResult) {
        guard usageKeysReady else {
            loadAccountIdentitiesIfNeeded()
            return
        }
        let shared = usageSharedFolders()
        var entries: [UsageSampleAccount] = []
        for limits in r.claudeLimits where limits.weekly != nil {
            let folder = resetAccountKey(forClaudeDir: limits.profileDir)
            entries.append(UsageSampleAccount(
                key: UsageHistoryRules.accountKey(provider: .claude, folder: folder, shared: shared),
                provider: .claude, fiveHour: limits.fiveHour, weekly: limits.weekly, observedAt: limits.asOf))
        }
        // Only Codex's default limit bucket, like the reset detection.
        if let codex = r.codexReading, (codex.limitId ?? "codex") == "codex", codex.limits.weekly != nil {
            let folder = ProfileDiscovery.normalize(codex.limits.profileDir)
            if !folder.isEmpty {
                entries.append(UsageSampleAccount(
                    key: UsageHistoryRules.accountKey(provider: .codex, folder: folder), provider: .codex,
                    fiveHour: codex.limits.fiveHour, weekly: codex.limits.weekly, observedAt: codex.limits.asOf))
            }
        }
        if !entries.isEmpty {
            let updated = UsageHistoryRules.record(history: usageHistory, sample: UsageSample(accounts: entries),
                                                   now: r.now, calendar: .current)
            if updated != usageHistory {
                usageHistory = updated
                usageHistoryDirty = true
            }
        }
        if UsageHistoryRules.shouldSave(dirty: usageHistoryDirty, lastSavedAt: usageHistorySavedAt, now: r.now) {
            let store = UsageHistoryStore(paths: paths)
            let snapshot = usageHistory
            usageHistoryDirty = false
            usageHistorySavedAt = r.now
            usageHistoryQueue.async { store.save(snapshot) }
        }
    }

    /// Claude folders that are signed in to one account, each mapped to the group's first folder (the
    /// same grouping Settings > Accounts warns about), so one login is one account in the history. The Now tab's
    /// cards use the same map (NowGrouping.usageKey).
    /// True once the folders that share a login are known: always with fewer than two accounts, otherwise after the
    /// accounts' logins were read once (`accountIdentitiesLoaded`).
    var usageKeysReady: Bool {
        config.accounts.count < 2 || accountIdentitiesLoaded
    }

    func usageSharedFolders() -> [String: String] {
        let groups = AccountRules.sharedLoginGroups(accounts: config.accounts, identities: accountIdentities)
        return UsageHistoryRules.sharedFolders(groups: groups.map { group in
            group.map { ProfileDiscovery.normalize($0.claudeDir) }
        })
    }

    // MARK: - What the screens show

    /// One chart per account with a reading in the last 14 days: the active account first, then the
    /// others in the order of the usage rows, then accounts that have history but no limits right now.
    var usageChartModels: [UsageChartModel] {
        let now = Date()
        let calendar = Calendar.current
        let shared = usageSharedFolders()
        let withReading = Set(UsageHistoryRules.accountKeys(history: usageHistory, now: now, calendar: calendar))
        if withReading.isEmpty { return [] }

        var models: [UsageChartModel] = []
        var done = Set<String>()
        func add(key: String, name: String, colorIndex: Int?, isCodex: Bool) {
            guard withReading.contains(key), !done.contains(key) else { return }
            done.insert(key)
            models.append(usageChartModel(key: key, name: name, colorIndex: colorIndex, isCodex: isCodex,
                                          now: now, calendar: calendar))
        }
        for provider in usageProviders {
            let isCodex = provider.badge.style == .outlined
            let key: String
            if isCodex {
                key = UsageHistoryRules.accountKey(provider: .codex,
                                                   folder: ProfileDiscovery.normalize(provider.limits.profileDir))
            } else {
                key = UsageHistoryRules.accountKey(provider: .claude,
                                                   folder: resetAccountKey(forClaudeDir: provider.limits.profileDir),
                                                   shared: shared)
            }
            add(key: key, name: provider.name, colorIndex: provider.colorIndex, isCodex: isCodex)
        }
        for key in withReading.sorted() where !done.contains(key) {
            let provider = usageHistory.accounts[key]?.provider ?? .claude
            let folder = String(key.dropFirst(provider.rawValue.count + 1))
            add(key: key, name: usageFallbackName(provider: provider, folder: folder),
                colorIndex: provider == .claude ? usageFallbackColor(folder: folder) : nil,
                isCodex: provider == .codex)
        }
        return models
    }

    private func usageChartModel(key: String, name: String, colorIndex: Int?, isCodex: Bool, now: Date,
                                 calendar: Calendar) -> UsageChartModel {
        let points = UsageHistoryRules.dailyPoints(history: usageHistory, accountKey: key, now: now, calendar: calendar)
        let pace = UsageHistoryRules.pace(history: usageHistory, accountKey: key, now: now, calendar: calendar)
        var tone = Tone.neutral
        var line: Double?
        if let pace = pace {
            if case .ahead(let runsOutAt) = pace.verdict {
                // A day or more locked out before the reset is red; less is amber.
                tone = pace.resetsAt.timeIntervalSince(runsOutAt) >= 24 * 3600 ? .crit : .warn
            }
            if pace.verdict != .unknown { line = pace.evenPacePerDay }
        }
        let bars = points.map { point in
            UsageDayBar(day: point.day, percent: point.points, isToday: point.isToday,
                        hasReading: point.hasReading, hit5hLimit: point.hit5hLimit,
                        isWeeklyResetDay: point.isWeeklyResetDay)
        }
        return UsageChartModel(
            id: key, accountName: name, colorIndex: colorIndex, isCodex: isCodex, bars: bars,
            headline: UsageHistoryText.headline(history: usageHistory, accountKey: key, now: now, calendar: calendar),
            paceTone: tone, paceLine: line,
            accessibilitySummary: UsageHistoryText.chartSummary(points, calendar: calendar))
    }

    /// The name of an account that has history but no usage row right now.
    private func usageFallbackName(provider: LimitProvider, folder: String) -> String {
        switch provider {
        case .claude:
            let account = AccountRules.account(forClaudeDir: folder, accounts: config.accounts,
                                               defaultClaudeDir: paths.defaultClaudeDir)
            let profile = profiles.first(where: { $0.dir == folder })
            let label = account?.label ?? profile?.label
                ?? ProfileDiscovery.defaultLabel(forDir: folder, home: paths.home)
            return "Claude \u{00B7} \(label)"
        case .codex:
            if config.accounts.count > 1,
               let owner = AccountRules.account(forCodexHome: folder, accounts: config.accounts,
                                                defaultCodexHome: paths.defaultCodexDir) {
                return "Codex \u{00B7} \(owner.label)"
            }
            return "Codex"
        }
    }

    private func usageFallbackColor(folder: String) -> Int? {
        let account = AccountRules.account(forClaudeDir: folder, accounts: config.accounts,
                                           defaultClaudeDir: paths.defaultClaudeDir)
        let profile = profiles.first(where: { $0.dir == folder })
        return account?.colorIndex ?? profile?.colorIndex
    }
}
