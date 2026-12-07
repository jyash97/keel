// NowGrouping.swift
// Layer: Features (pure rules for the Now tab; no AppModel, no clock, no disk).
// Which account card a session belongs to, and the words of the two small controls on a card. Pulled out of
// NowViewModel so they can be tested without a live AppModel.
//
// A card is named by the same id a pause uses (`PauseTarget.id`: "claude:/Users/me/.claude-work",
// "codex:/Users/me/.codex"), so a pause, a session and a card meet on one key. A Claude Code session belongs to
// the card of its CLAUDE_CONFIG_DIR (the default folder when it has none), a Codex session to the card of its
// CODEX_HOME. Anything else (Gemini, opencode, a Claude folder with no card) has no card: it is listed under
// "Other sessions".
import Foundation
import KeelCore

enum NowGrouping {

    // MARK: - Card ids

    static func claudeCardId(dir: String) -> String {
        PauseTarget.claudeProfile(GuardFileRules.withoutTrailingSlashes(dir)).id
    }

    static func codexCardId(home: String) -> String {
        PauseTarget.codexHome(GuardFileRules.withoutTrailingSlashes(home)).id
    }

    /// The id of the account card a session belongs to; nil for a kind of process that has no account card.
    static func cardId(for session: AgentSession, defaultClaudeDir: String, defaultCodexHome: String) -> String? {
        SessionLimitRules.targets(for: session, defaultClaudeDir: defaultClaudeDir, defaultCodexHome: defaultCodexHome)
            .first?.id
    }

    /// The usage history's key for a card: `UsageHistoryRules.accountKey(provider:folder:shared:)` of the card's
    /// provider and folder (a folder counted as part of an account maps to that account's folder; `shared` comes from
    /// `AppModel.usagePartOfFolders`). The same helper builds the id of the account's `UsageChartModel`.
    static func usageKey(cardId: String, shared: [String: String]) -> String {
        guard let colon = cardId.firstIndex(of: ":") else { return cardId }
        let folder = String(cardId[cardId.index(after: colon)...])
        let provider: LimitProvider = cardId.hasPrefix("codex:") ? .codex : .claude
        return UsageHistoryRules.accountKey(provider: provider, folder: folder, shared: shared)
    }

    // MARK: - Grouping

    struct Grouped: Equatable {
        /// Sessions per card id, in the order they were given (the caller sorts them).
        var byCard: [String: [Int32]]
        /// Sessions that belong to no card.
        var other: [Int32]
    }

    /// Sorts the sessions (by pid, in the given order) into the cards named in `cardIds`; the rest are "other".
    static func group(sessions: [AgentSession], cardIds: Set<String>, defaultClaudeDir: String,
                      defaultCodexHome: String) -> Grouped {
        var byCard: [String: [Int32]] = [:]
        var other: [Int32] = []
        for session in sessions {
            if let id = cardId(for: session, defaultClaudeDir: defaultClaudeDir, defaultCodexHome: defaultCodexHome),
               cardIds.contains(id) {
                byCard[id, default: []].append(session.pid)
            } else {
                other.append(session.pid)
            }
        }
        return Grouped(byCard: byCard, other: other)
    }

    // MARK: - The pause level and budget menus

    /// "Don't pause", "Pause at 90%", or "Pause at custom levels" when the 5-hour and weekly levels differ.
    /// The feature being off reads as "Don't pause" whatever values are stored.
    static func pauseLabel(_ settings: SessionLimitSettings) -> String {
        guard settings.enabled, settings.fiveHourPercent > 0 || settings.weeklyPercent > 0 else { return "Don't pause" }
        if settings.fiveHourPercent == settings.weeklyPercent { return "Pause at \(settings.fiveHourPercent)%" }
        return "Pause at custom levels"
    }

    /// "Budget $5 a chat" / "Budget 2M tokens a chat", or "No chat budget" when off.
    static func budgetLabel(_ settings: SessionLimitSettings, codex: Bool) -> String {
        guard settings.enabled else { return "No chat budget" }
        if codex {
            guard settings.codexBudgetTokens > 0 else { return "No chat budget" }
            return "Budget \(SessionLimitText.tokens(Double(settings.codexBudgetTokens))) tokens a chat"
        }
        guard settings.claudeBudgetUSD > 0 else { return "No chat budget" }
        return "Budget \(SessionLimitText.wholeDollars(settings.claudeBudgetUSD)) a chat"
    }

    static let customPauseId = "pause:custom"

    /// Don't pause, 80%, 85%, 90%, 95%, a divider and "Different for 5-hour and week...". Ids: "pause:0", "pause:80", ...
    static func pauseEntries(_ settings: SessionLimitSettings) -> [InlineMenuEntry] {
        let active = settings.enabled && (settings.fiveHourPercent > 0 || settings.weeklyPercent > 0)
        let same = settings.fiveHourPercent == settings.weeklyPercent
        var entries = [InlineMenuEntry.item("pause:0", "Don't pause", selected: !active)]
        for value in SessionLimitSettings.percentChoices {
            entries.append(.item("pause:\(value)", "\(value)%", selected: active && same && settings.fiveHourPercent == value))
        }
        entries.append(.divider())
        entries.append(.item(customPauseId, "Different for 5-hour and week\u{2026}"))
        return entries
    }

    /// Off plus the offered budgets. Ids: "budget:0", "budget:5", "budget:2000000".
    static func budgetEntries(_ settings: SessionLimitSettings, codex: Bool) -> [InlineMenuEntry] {
        let current = settings.enabled ? (codex ? settings.codexBudgetTokens : settings.claudeBudgetUSD) : 0
        var entries = [InlineMenuEntry.item("budget:0", "Off", selected: current == 0)]
        let choices = codex ? SessionLimitSettings.codexBudgetChoices : SessionLimitSettings.claudeBudgetChoices
        for value in choices {
            let title = codex ? SessionLimitText.tokens(Double(value)) + " tokens" : SessionLimitText.wholeDollars(value)
            entries.append(.item("budget:\(value)", title, selected: current == value))
        }
        return entries
    }

    /// The number in a menu id ("pause:90" -> 90); nil for a non-number such as "pause:custom".
    static func value(ofMenuId id: String) -> Int? {
        guard let colon = id.firstIndex(of: ":") else { return nil }
        return Int(id[id.index(after: colon)...])
    }

    // MARK: - One conversation's amount

    struct AmountText: Equatable {
        /// "$3.10 of $5", "1.2M of 2M", "$3.10", "1.2M tokens".
        var text: String
        /// Amount over budget, 0 ... 1; nil without a budget.
        var fraction: Double?
        var tone: Tone
    }

    /// What a conversation has used, against its budget when one is set (and the feature is on). nil when the
    /// amount is unknown or the process is not Claude Code or Codex.
    static func amountText(kind: ProcKind, amount: Double?, settings: SessionLimitSettings) -> AmountText? {
        guard let amount = amount, amount.isFinite else { return nil }
        switch kind {
        case .claudeCode:
            let budget = settings.enabled ? settings.claudeBudgetUSD : 0
            guard budget > 0 else { return AmountText(text: SessionLimitText.dollars(amount), fraction: nil, tone: .neutral) }
            let fraction = min(max(amount / Double(budget), 0), 1)
            return AmountText(text: "\(SessionLimitText.dollars(amount)) of \(SessionLimitText.wholeDollars(budget))",
                              fraction: fraction, tone: Tone.forPercent(amount / Double(budget) * 100))
        case .codex:
            let budget = settings.enabled ? settings.codexBudgetTokens : 0
            guard budget > 0 else { return AmountText(text: SessionLimitText.tokens(amount) + " tokens", fraction: nil, tone: .neutral) }
            let fraction = min(max(amount / Double(budget), 0), 1)
            return AmountText(text: "\(SessionLimitText.tokens(amount)) of \(SessionLimitText.tokens(Double(budget)))",
                              fraction: fraction, tone: Tone.forPercent(amount / Double(budget) * 100))
        default:
            return nil
        }
    }
}
