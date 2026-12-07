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

    /// Adds this tick's numbers to the history. Called from `apply` on the main thread. Each account is keyed by its
    /// own folders only (`usagePartOfFolders`), so nothing waits for the logins to be read.
    func recordUsageHistory(_ r: TickResult) {
        let shared = usagePartOfFolders()
        var entries: [UsageSampleAccount] = []
        for limits in r.claudeLimits where limits.weekly != nil {
            let folder = claudeAccountFolder(limits.profileDir)
            entries.append(UsageSampleAccount(
                key: UsageHistoryRules.accountKey(provider: .claude, folder: folder, shared: shared),
                provider: .claude, fiveHour: limits.fiveHour, weekly: limits.weekly, observedAt: limits.asOf))
        }
        // Only Codex's default limit bucket, like the reset detection.
        if let codex = r.codexReading, codex.isDefaultBucket, codex.limits.weekly != nil {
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

    /// Each folder the person counted as part of an account (Config.linkedFolders) -> that account's Claude folder, so
    /// its numbers are the account's. Nothing else: two accounts that only seem signed in to one login (the same email
    /// in `.claude.json`, `claude auth status`) keep their own numbers, charts, credits and cards; Settings warns about
    /// them instead (DECISIONS: "Data per account only; guesses only warn"). The Now tab's cards use the same map
    /// (NowGrouping.usageKey).
    func usagePartOfFolders() -> [String: String] {
        linkedFolderTargets()
    }

    /// The account key of a usage row: the key the usage history, the credits book (`planStates`) and the Now card
    /// use for it (`shared` from `usagePartOfFolders`).
    func usageAccountKey(for provider: UsageProvider, shared: [String: String]) -> String {
        if provider.badge.style == .outlined {
            return UsageHistoryRules.accountKey(provider: .codex, folder: ProfileDiscovery.normalize(provider.limits.profileDir))
        }
        return UsageHistoryRules.accountKey(provider: .claude, folder: claudeAccountFolder(provider.limits.profileDir),
                                            shared: shared)
    }

    // MARK: - What the screens show

    /// One chart per account with a reading in the last 14 days: the active account first, then the
    /// others in the order of the usage rows, then accounts that have history but no limits right now.
    var usageChartModels: [UsageChartModel] {
        let now = Date()
        let calendar = Calendar.current
        let shared = usagePartOfFolders()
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
            add(key: usageAccountKey(for: provider, shared: shared), name: provider.name,
                colorIndex: provider.colorIndex, isCodex: provider.badge.style == .outlined)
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
            return claudeName(forFolder: folder)
        case .codex:
            guard let label = codexAccountLabel(forFolder: folder) else { return "Codex" }
            return "Codex \u{00B7} \(label)"
        }
    }

    /// The account's colour, only while there are two or more accounts to tell apart (like the cards).
    private func usageFallbackColor(folder: String) -> Int? {
        guard showsAccountUI else { return nil }
        return owningAccount(ofClaudeFolder: folder)?.colorIndex
    }
}
