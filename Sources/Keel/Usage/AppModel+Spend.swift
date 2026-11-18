// AppModel+Spend.swift
// Layer: Features. Two questions about usage, answered from numbers Keel already reads (no network, no transcripts):
//   1. Usage credits: when a 5-hour or weekly limit is used up, is the account carrying on with usage credits (paid),
//      or has it stopped? (KeelCore/Usage: SpendRules, SpendText, SpendStore.) Each account card on the Now tab says
//      so under its meters, the menu bar turns to its warning colour while an account is on credits, and one
//      notification per account and limit window says when work moves to credits or stops ("Tell me when an account
//      starts using credits").
//   2. Token burn: which live session is eating the 5-hour limit fast, and does it run out before it resets at this
//      pace? (KeelCore/Usage: BurnRules, BurnText.) The session's row says so; red (runs out within the hour) also
//      notifies once per session and 5-hour window ("Tell me when a session uses tokens fast").
//
// Tick     tick (work queue) -> spendSources: the status snapshots, the stop events, the Codex conversations with
//          their rollout times, the Codex folder read -> TickResult.spend
//          apply (main) -> observeSpend: SpendInputBuilder.build -> SpendRules.observe -> planStates, notices, save
//                                        -> BurnRules.observe -> burnFlags, notices
// Saved    spendState.v1 (SpendStore, UserDefaults): at launch, when it changed (at most once a minute), and on quit.
//          The burn history lives in memory only.
//
// Threading: `spendBook`, `spendDirty`, `spendSavedAt`, `burnBook`, `planStates` and `burnFlags` are main thread only;
// `workCodexRolloutTimes` is work queue only (set in AppModel+Codex.swift).
import Foundation
import KeelCore

extension AppModel {

    // MARK: - Launch and quit

    /// Reads the saved credits state (called once from `init`), so an episode that began before a relaunch keeps its
    /// start, its baselines and its "already announced" marks.
    func loadSpend() {
        spendBook = SpendStore().load()
        spendDirty = false
        spendSavedAt = nil
    }

    /// Writes the credits state if it changed since the last save (called from `shutdown`).
    func shutdownSpend() {
        guard spendDirty else { return }
        spendDirty = false
        SpendStore().save(spendBook)
    }

    // MARK: - Every tick: the work queue's part

    /// What the main thread needs from this tick, copied on the work queue: every status snapshot (costs and a
    /// gateway's spend limit), the hook events that are stop signs, each live Codex conversation that surely belongs to
    /// its session (with the rollout's last change), and the Codex folder whose limits are read.
    func spendSources(statuses: [StatusSnapshot], events: [SessionEvent], sessions: [AgentSession],
                      codexReadFolder: String?) -> SpendTickSources {
        dispatchPrecondition(condition: .onQueue(workQueue))
        var sources = SpendTickSources()
        sources.claudeStatuses = statuses
        sources.claudeStopEvents = events.filter { SpendInputs.stopSignal(for: $0) != nil }
        sources.codexReadFolder = codexReadFolder.map(ProfileDiscovery.normalize)
        let defaultHome = paths.defaultCodexDir
        for session in sessions where session.kind == .codex {
            let key = SessionActivity.key(pid: session.pid, startSec: session.startSec)
            guard let facts = workCodexConversations[key], let modified = workCodexRolloutTimes[key] else { continue }
            let home = (session.codexHome ?? "").isEmpty ? defaultHome : (session.codexHome ?? defaultHome)
            sources.codexConversations.append(CodexConversationReading(
                pid: session.pid, startSec: session.startSec, home: ProfileDiscovery.normalize(home),
                threadId: facts.threadId, tokens: facts.tokens, weight: facts.usage?.weight, modified: modified,
                resumed: !(session.codexResumeId ?? "").isEmpty))
        }
        return sources
    }

    // MARK: - Every tick: the main thread's part

    /// Called from `apply` on the main thread, after the usage history.
    func observeSpend(_ r: TickResult) {
        dispatchPrecondition(condition: .onQueue(.main))
        let inputs = SpendInputBuilder.build(sources: r.spend, claudeLimits: r.claudeLimits, codexReading: r.codexReading,
                                             sessions: r.sessions, defaultClaudeDir: paths.defaultClaudeDir,
                                             shared: usageSharedFolders(), now: r.now)

        // 1. Usage credits.
        let observation = SpendRules.observe(book: spendBook, inputs: inputs.spend, now: r.now)
        spendBook = observation.book
        if observation.changed { spendDirty = true }
        var states: [String: PlanState] = [:]
        let line = spendPauseLine
        for input in inputs.spend {
            states[input.key] = SpendRules.planState(spendBook.accounts[input.key], input: input, pauseLine: line,
                                                     now: r.now)
        }
        if planStates != states { planStates = states }
        announceSpend(observation.events, pauses: r.limitPauses, now: r.now)
        if spendDirty, spendSavedAt.map({ r.now.timeIntervalSince($0) >= 60 || r.now < $0 }) ?? true {
            SpendStore().save(spendBook)
            spendDirty = false
            spendSavedAt = r.now
        }

        // 2. Sessions using the 5-hour limit fast.
        let burn = BurnRules.observe(book: burnBook, inputs: inputs.burn, settings: BurnSettings(config: config),
                                     now: r.now)
        burnBook = burn.book
        if burnFlags != burn.flags { burnFlags = burn.flags }
        announceBurn(burn.events, sessions: r.sessions, now: r.now)
    }

    /// The near line for the plan verdict: the lower Session limits pause line while that feature is on, else nil
    /// (SpendRules then uses 90%).
    var spendPauseLine: Double? {
        let settings = config.sessionLimits
        guard settings.enabled else { return nil }
        return [settings.fiveHourPercent, settings.weeklyPercent].filter { $0 > 0 }.min().map { Double($0) }
    }

    // MARK: - Notifications

    /// One notification per account and limit window when work moves to credits, and one when it stops ("Stopped at
    /// the weekly limit"), both under "Tell me when an account starts using credits". Not for a stop of an account
    /// Keel paused itself (pause before credits): that pause has its own notification.
    private func announceSpend(_ events: [SpendEvent], pauses: [LimitPause], now: Date) {
        guard config.notifyCredits, !events.isEmpty else { return }
        let shared = usageSharedFolders()
        let pausedKeys = Set(pauses.compactMap { pause -> String? in
            switch pause.target {
            case .claudeProfile(let dir):
                return UsageHistoryRules.accountKey(provider: .claude, folder: resetAccountKey(forClaudeDir: dir),
                                                    shared: shared)
            case .codexHome(let dir):
                return UsageHistoryRules.accountKey(provider: .codex, folder: ProfileDiscovery.normalize(dir))
            case .conversation:
                return nil
            }
        })
        for event in events {
            switch event {
            case .creditsStarted(let key, let info):
                let notice = SpendText.creditsNotice(info, accountLabel: spendAccountLabel(key: key), now: now,
                                                     calendar: .current)
                platform.notify(id: SpendWords.creditsNotificationId(accountKey: key,
                                                                    windowStart: spendWindowStart(key, fallback: info.since)),
                                title: notice.title, body: notice.body, cooldown: 0)
            case .blocked(let key, let provider, let reason, let resetsAt):
                if pausedKeys.contains(key) { continue }
                let notice = SpendText.blockedNotice(provider: provider, reason: reason, resetsAt: resetsAt,
                                                     accountLabel: spendAccountLabel(key: key), now: now,
                                                     calendar: .current)
                platform.notify(id: SpendWords.creditsNotificationId(accountKey: key,
                                                                    windowStart: spendWindowStart(key, fallback: resetsAt ?? now)),
                                title: notice.title, body: notice.body, cooldown: 0)
            }
        }
    }

    /// When the account's limit episode began (the notification id names the window), or `fallback`.
    private func spendWindowStart(_ key: String, fallback: Date) -> Date {
        spendBook.accounts[key]?.limitSince ?? fallback
    }

    /// A red flag notifies once per session and 5-hour window (BurnRules keeps that), with "Tell me when a session uses
    /// tokens fast" on. The banner names the session as its row does (its tab title while known, else its folder).
    private func announceBurn(_ events: [BurnEvent], sessions: [AgentSession], now: Date) {
        guard config.notifyTokenBurn else { return }
        for case .runningOutSoon(let flag) in events {
            guard let session = sessions.first(where: { $0.conversationId == flag.sessionKey }) else { continue }
            let key = SessionActivity.key(pid: session.pid, startSec: session.startSec)
            let label = SessionLabelRules.titleLine(name: sessionDetails[key]?.title, folder: session.folderName)
            let notice = BurnText.notice(flag, sessionLabel: label, now: now, calendar: .current)
            platform.notify(id: SpendWords.burnNotificationId(pid: session.pid, startSec: session.startSec),
                            title: notice.title, body: notice.body, cooldown: 0)
        }
    }

    /// The account's name for a notification: "Work", or "" when there is only one account to tell apart.
    func spendAccountLabel(key: String) -> String {
        if key.hasPrefix("codex:") {
            guard config.accounts.count > 1 else { return "" }
            let folder = String(key.dropFirst("codex:".count))
            return AccountRules.account(forCodexHome: folder, accounts: config.accounts,
                                        defaultCodexHome: paths.defaultCodexDir)?.label ?? ""
        }
        guard config.accounts.count > 1 || profiles.count > 1 || claudeLimits.count > 1 else { return "" }
        let folder = String(key.dropFirst("claude:".count))
        let account = AccountRules.account(forClaudeDir: folder, accounts: config.accounts,
                                           defaultClaudeDir: paths.defaultClaudeDir)
        let profile = profiles.first { ProfileDiscovery.normalize($0.dir) == folder }
        return account?.label ?? profile?.label ?? ProfileDiscovery.defaultLabel(forDir: folder, home: paths.home)
    }

    // MARK: - What the screens show

    /// The account key of a usage row (the same key the Now card and the chart use).
    func spendKey(for provider: UsageProvider, shared: [String: String]) -> String {
        if provider.badge.style == .outlined {
            return UsageHistoryRules.accountKey(provider: .codex, folder: ProfileDiscovery.normalize(provider.limits.profileDir))
        }
        return UsageHistoryRules.accountKey(provider: .claude, folder: resetAccountKey(forClaudeDir: provider.limits.profileDir),
                                            shared: shared)
    }

    /// The menu bar tooltip lines of the accounts on credits ("Claude · Work: on usage credits (≈ $4.20)"), one per
    /// account (two rows on one login say it once).
    func creditsTooltipLines(_ providers: [UsageProvider]) -> [String] {
        let shared = usageSharedFolders()
        var seen = Set<String>()
        var lines: [String] = []
        for provider in providers {
            let key = spendKey(for: provider, shared: shared)
            guard seen.insert(key).inserted, let state = planStates[key],
                  let line = SpendWords.tooltipLine(name: provider.name, state: state) else { continue }
            lines.append(line)
        }
        return lines
    }

    /// True while any account carries on past a limit with usage credits (the menu bar's warning colour).
    var anyAccountOnCredits: Bool {
        planStates.values.contains { $0.isOnCredits }
    }

    // MARK: - Settings

    /// "Tell me when an account starts using credits" (on by default). The Now-tab line and the menu bar stay.
    func setNotifyCredits(_ on: Bool) {
        let changed = config.notifyCredits != on
        updateConfig { $0.notifyCredits = on }
        if changed { trackFeature(.notifyCredits, on: on, source: .settings) }
    }

    /// "Tell me when a session uses tokens fast" (on by default). The row line stays.
    func setNotifyTokenBurn(_ on: Bool) {
        let changed = config.notifyTokenBurn != on
        updateConfig { $0.notifyTokenBurn = on }
        if changed { trackFeature(.notifyTokenBurn, on: on, source: .settings) }
    }

    /// Advanced > Thresholds > "Fast use without plan limits": dollars an hour for Claude Code (kept in Config's range).
    func setBurnDollarsPerHour(_ dollars: Double) {
        updateConfig { $0.burnDollarsPerHour = Config.clampBurnDollars(dollars) }
    }

    /// The same for Codex, in blended tokens an hour.
    func setBurnTokensPerHour(_ tokens: Int) {
        updateConfig { $0.burnTokensPerHour = Config.clampBurnTokens(tokens) }
    }
}
