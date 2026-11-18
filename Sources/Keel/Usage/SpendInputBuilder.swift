// SpendInputBuilder.swift
// Layer: Features (pure helpers, no AppModel). Turns what one tick read into the inputs of KeelCore's usage-credits
// rules (`SpendRules`: one `SpendAccountInput` per account) and token-burn rules (`BurnRules`: one `BurnAccountInput`
// per account), and holds the few words the app adds around them (`SpendWords`). AppModel+Spend.swift calls it on the
// main thread; the tests call it with plain values.
//
// One account is one login, keyed like the usage history (`UsageHistoryRules.accountKey`): Claude folders that share a
// login (`shared`) are one account, so their conversations are counted once. Codex is keyed by the folder Keel reads
// the limits of.
//
//   Claude  windows + asOf: the newest `ProfileLimits` of the account's folders; a gateway profile that sends only
//           `spend_limit` uses `ClaudeStatusParser.spendLimits(from:)`. Conversations: `SpendInputs.claudeSessions`
//           (every status file of the folders, the newest cost each). Stops: `SpendInputs.claudeStops`.
//           Burn: the LIVE sessions of the folders (weight = amount = cost, at = the status file's time).
//           No windows but a conversation that already cost something (a reply came back without rate limits: an API
//           key, Bedrock): burn without plan limits (Config.burnDollarsPerHour).
//   Codex   windows, credits, `rate_limit_reached_type` from `CodexUsageReading` (the default `codex` bucket only).
//           Conversations: the live sessions whose rollout surely belongs to them (thread id, blended tokens, the
//           rollout's last change). Burn weight: `CodexTokenUsage.weight`. A folder Keel reads that has no rate limits
//           at all while its conversations have token counts: burn without plan limits (Config.burnTokensPerHour).
import Foundation
import KeelCore

/// One Codex conversation that surely belongs to a live session (AppModel+Codex records it), with what the credits and
/// burn rules need. Built on the work queue.
struct CodexConversationReading: Equatable {
    var pid: Int32
    var startSec: UInt64
    /// CODEX_HOME of the session, cleaned (`ProfileDiscovery.normalize`); the default folder when it has none.
    var home: String
    /// Lowercased (the conversation id `AgentSession.conversationId` carries).
    var threadId: String
    /// Blended tokens (CodexConversationFacts.tokens), nil before the first token_count.
    var tokens: Int?
    /// `CodexTokenUsage.weight` of the cumulative usage, nil when unknown.
    var weight: Double?
    /// When the rollout last changed: when those numbers were true.
    var modified: Date
    /// Started with `codex resume` / `codex fork`: its totals include earlier runs, so its process start says nothing.
    var resumed: Bool
}

/// What the work queue copies for the credits and burn step (TickResult.spend).
struct SpendTickSources {
    /// Every Claude Code status snapshot of the tick (the cost of each conversation, a gateway's spend limit).
    var claudeStatuses: [StatusSnapshot] = []
    /// Only the hook events that are a stop sign (`SpendInputs.stopSignal(for:)` is not nil).
    var claudeStopEvents: [SessionEvent] = []
    var codexConversations: [CodexConversationReading] = []
    /// The Codex folder Keel reads the limits of this tick (cleaned), nil when unknown.
    var codexReadFolder: String? = nil
}

/// The inputs of one tick.
struct SpendTickInputs: Equatable {
    var spend: [SpendAccountInput] = []
    var burn: [BurnAccountInput] = []
}

enum SpendInputBuilder {

    /// A Claude folder as an account key uses it: cleaned, and the default folder for an empty one.
    static func claudeFolder(_ dir: String?, defaultDir: String) -> String {
        let folder = ProfileDiscovery.normalize(dir ?? "")
        return folder.isEmpty ? ProfileDiscovery.normalize(defaultDir) : folder
    }

    static func build(sources: SpendTickSources, claudeLimits: [ProfileLimits], codexReading: CodexUsageReading?,
                      sessions: [AgentSession], defaultClaudeDir: String, shared: [String: String],
                      now: Date) -> SpendTickInputs {
        var out = SpendTickInputs()
        buildClaude(into: &out, sources: sources, claudeLimits: claudeLimits, sessions: sessions,
                    defaultClaudeDir: defaultClaudeDir, shared: shared, now: now)
        buildCodex(into: &out, sources: sources, codexReading: codexReading, now: now)
        return out
    }

    // MARK: - Claude

    private static func buildClaude(into out: inout SpendTickInputs, sources: SpendTickSources,
                                    claudeLimits: [ProfileLimits], sessions: [AgentSession], defaultClaudeDir: String,
                                    shared: [String: String], now: Date) {
        func folder(_ dir: String?) -> String { claudeFolder(dir, defaultDir: defaultClaudeDir) }
        func key(_ folder: String) -> String {
            UsageHistoryRules.accountKey(provider: .claude, folder: folder, shared: shared)
        }
        let gateways = ClaudeStatusParser.spendLimits(from: sources.claudeStatuses)
        let live = sessions.filter { $0.kind == .claudeCode }

        // The folders of each account: those with numbers, a gateway's spend limit, or a live session.
        var groups: [String: Set<String>] = [:]
        for limits in claudeLimits { let f = folder(limits.profileDir); groups[key(f), default: []].insert(f) }
        for dir in gateways.keys { let f = folder(dir); groups[key(f), default: []].insert(f) }
        for session in live { let f = folder(session.configDir); groups[key(f), default: []].insert(f) }

        // A conversation's process start, so one that began after the limit counts from 0.
        var startedAt: [String: Date] = [:]
        for session in live {
            guard let id = session.conversationId, !id.isEmpty else { continue }
            startedAt[id] = Date(timeIntervalSince1970: TimeInterval(session.startSec))
        }

        for accountKey in groups.keys.sorted() {
            let folderSet = groups[accountKey] ?? []
            let folders = folderSet.sorted()
            let limits = claudeLimits.filter { folderSet.contains(folder($0.profileDir)) }.max { $0.asOf < $1.asOf }
            let gateway = gateways.filter { folderSet.contains(folder($0.key)) }.map { $0.value }
                .max { $0.asOf < $1.asOf }
            let readings = SpendInputs.claudeSessions(statuses: sources.claudeStatuses, folders: folders,
                                                      defaultFolder: defaultClaudeDir, startedAt: startedAt)

            // Credits: only an account with numbers (windows or a gateway's spend limit) can be past a limit.
            if limits != nil || gateway != nil {
                out.spend.append(SpendAccountInput(
                    key: accountKey, provider: .claude, fiveHour: limits?.fiveHour, weekly: limits?.weekly,
                    observedAt: limits?.asOf ?? gateway?.asOf ?? now, sessions: readings,
                    stops: SpendInputs.claudeStops(events: sources.claudeStopEvents, folders: folders,
                                                   defaultFolder: defaultClaudeDir),
                    spendLimit: gateway?.limit ?? limits?.spendLimit))
            }

            // Burn: the live conversations of the account.
            let byId = Dictionary(readings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var burnSessions: [BurnSessionReading] = []
            for session in live where folderSet.contains(folder(session.configDir)) {
                guard let id = session.conversationId, !id.isEmpty, let reading = byId[id] else { continue }
                burnSessions.append(BurnSessionReading(key: id, weight: reading.amount, amount: reading.amount,
                                                       at: reading.at, startedAt: startedAt[id]))
            }
            if let limits = limits {
                // Plan limits: the 5-hour window is what is measured; without one there is nothing to measure.
                if let five = limits.fiveHour {
                    out.burn.append(BurnAccountInput(key: accountKey, provider: .claude, fiveHour: five,
                                                     observedAt: limits.asOf, sessions: burnSessions))
                }
            } else if !burnSessions.isEmpty, readings.contains(where: { $0.amount > 0 }) {
                // A reply came back with a cost but no rate limits: an API key or Bedrock.
                out.burn.append(BurnAccountInput(key: accountKey, provider: .claude, fiveHour: nil, observedAt: now,
                                                 sessions: burnSessions))
            }
        }
    }

    // MARK: - Codex

    private static func buildCodex(into out: inout SpendTickInputs, sources: SpendTickSources,
                                   codexReading: CodexUsageReading?, now: Date) {
        func started(_ c: CodexConversationReading) -> Date? {
            c.resumed ? nil : Date(timeIntervalSince1970: TimeInterval(c.startSec))
        }
        func burnSessions(_ list: [CodexConversationReading]) -> [BurnSessionReading] {
            list.compactMap { c in
                guard let tokens = c.tokens else { return nil }
                return BurnSessionReading(key: c.threadId, weight: c.weight ?? Double(tokens), amount: Double(tokens),
                                          at: c.modified, startedAt: started(c))
            }
        }
        var readFolderHasNumbers = false
        let readFolder = sources.codexReadFolder.map(ProfileDiscovery.normalize)
        // Only Codex's default limit bucket, like the reset detection and the usage history.
        if let reading = codexReading, (reading.limitId ?? "codex") == "codex" {
            let folder = ProfileDiscovery.normalize(reading.limits.profileDir)
            if !folder.isEmpty {
                readFolderHasNumbers = folder == readFolder
                let accountKey = UsageHistoryRules.accountKey(provider: .codex, folder: folder)
                let conversations = sources.codexConversations.filter { $0.home == folder }
                let spendSessions = conversations.compactMap { c -> SpendSessionReading? in
                    guard let tokens = c.tokens else { return nil }
                    return SpendSessionReading(id: c.threadId, amount: Double(tokens), at: c.modified,
                                               startedAt: started(c))
                }
                out.spend.append(SpendAccountInput(
                    key: accountKey, provider: .codex, fiveHour: reading.limits.fiveHour, weekly: reading.limits.weekly,
                    observedAt: reading.limits.asOf, sessions: spendSessions, credits: reading.credits,
                    creditsAsOf: reading.creditsAsOf, limitReachedType: reading.limitReachedType))
                if let five = reading.limits.fiveHour {
                    out.burn.append(BurnAccountInput(key: accountKey, provider: .codex, fiveHour: five,
                                                     observedAt: reading.limits.asOf,
                                                     sessions: burnSessions(conversations)))
                }
            }
        } else if codexReading != nil {
            readFolderHasNumbers = true   // another bucket: numbers exist, they are just not the default ones
        }
        // The folder Keel reads has no rate limits at all, yet its conversations count tokens: an API key.
        if let folder = readFolder, !folder.isEmpty, !readFolderHasNumbers {
            let sessions = burnSessions(sources.codexConversations.filter { $0.home == folder })
            if !sessions.isEmpty {
                out.burn.append(BurnAccountInput(key: UsageHistoryRules.accountKey(provider: .codex, folder: folder),
                                                 provider: .codex, fiveHour: nil, observedAt: now, sessions: sessions))
            }
        }
    }
}

/// The few words the app adds around SpendText and BurnText: the menu bar tooltip line, the plan line's tone, the
/// notification ids.
enum SpendWords {

    /// "Claude · Work: on usage credits (≈ $4.20)", "Codex: on credits (412 left)"; nil unless the account is on credits.
    /// - name: the account's usage row name ("Claude · Work", "Codex").
    static func tooltipLine(name: String, state: PlanState) -> String? {
        guard case .onCredits(let info) = state else { return nil }
        switch info.provider {
        case .claude:
            if let gateway = info.gateway, let used = gateway.usedUSD, let limit = gateway.limitUSD {
                return "\(name): on usage credits (\(SpendText.money(used)) of \(SpendText.money(limit)))"
            }
            if let usd = info.estimatedUSD, usd > 0 {
                return "\(name): on usage credits (\u{2248} \(SpendText.money(usd)))"
            }
            return "\(name): on usage credits"
        case .codex:
            if info.unlimited { return "\(name): on credits (unlimited)" }
            if let balance = info.balance { return "\(name): on credits (\(SpendText.count(balance)) left)" }
            return "\(name): on credits"
        }
    }

    /// "credits:<account key>:<when the limit episode began, unix seconds>": one banner per account and limit window
    /// (the blocked notice of the same window replaces it). A click opens the Now tab.
    static func creditsNotificationId(accountKey: String, windowStart: Date) -> String {
        let seconds = windowStart.timeIntervalSince1970
        let whole = seconds.isFinite && abs(seconds) < 1e12 ? Int(seconds.rounded(.down)) : 0
        return creditsPrefix + accountKey + ":" + String(whole)
    }

    static let creditsPrefix = "credits:"

    /// "burn:<pid>:<start>": the session using its 5-hour limit fast. A click jumps to that session.
    static func burnNotificationId(pid: Int32, startSec: UInt64) -> String {
        burnPrefix + "\(pid):\(startSec)"
    }

    static let burnPrefix = "burn:"

    /// The tone of a session's burn line: amber while it uses the limit fast, red when it runs out within the hour.
    static func burnTone(_ level: BurnLevel) -> Tone {
        level == .runningOutSoon ? .crit : .warn
    }
}
