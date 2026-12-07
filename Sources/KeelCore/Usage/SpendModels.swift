// SpendModels.swift
// Layer: KeelCore / Usage / models (plain values, no I/O).
// What "past the limit" looks like for one account (its own folders): still on the plan, near a limit, carrying on with
// usage credits, or stopped. The rules are in SpendRules, the words in SpendText.
//
//   PlanState            the verdict for one account right now (.plan, .nearLimit, .onCredits, .blocked)
//   CreditsInfo          what is known while work runs on credits (Codex balance, Claude's estimated dollars)
//   BlockReason          why work stopped
//   SpendAccountInput    what one tick knows about one account (the app builds it; see SpendInputs)
//   SpendAccountState    the little Keel keeps between ticks (Codable, saved by SpendStore)
//   SpendBook            every account's state, keyed like the usage history ("claude:/Users/me/.claude")
//
// Neither tool says plainly "this account is on credits now". Codex says whether the account HAS credits
// (`credits.has_credits`, `unlimited`, `balance`); Claude Code says nothing about usage credits at all. So Keel
// infers it: the window is at 100% and work still went on (tokens or dollars grew, or the Codex balance fell).
import Foundation

/// The window a near-limit or blocked verdict is about. `spendLimit` is the gateway's spend limit (Claude apps
/// gateway only).
public enum SpendWindow: String, Codable, Equatable {
    case fiveHour
    case weekly
    case spendLimit

    public init(_ kind: LimitWindowKind) {
        switch kind {
        case .fiveHour: self = .fiveHour
        case .weekly: self = .weekly
        }
    }
}

/// Who a Codex workspace limit applies to: the workspace owner's pool or one member's share.
public enum WorkspaceRole: String, Codable, Equatable {
    case owner
    case member
}

/// Why work stopped.
public enum BlockReason: Equatable {
    /// Stopped at the 5-hour or weekly limit (no credits, or Claude said so).
    case limit(LimitWindowKind)
    /// Stopped at the monthly spend limit of usage credits (Claude), or the gateway's spend limit.
    case spendLimit
    /// Codex: the credits are used up (nil role: the account's own credits).
    case creditsUsedUp(WorkspaceRole?)
    /// Codex: a usage limit the workspace set was reached.
    case workspaceLimit(WorkspaceRole)
    /// Claude: the turn stopped on a billing error after the limit.
    case billing

    /// A short stable code, for saving.
    public var code: String {
        switch self {
        case .limit(let kind): return "limit-\(kind.rawValue)"
        case .spendLimit: return "spend"
        case .creditsUsedUp(nil): return "credits"
        case .creditsUsedUp(let role?): return "credits-\(role.rawValue)"
        case .workspaceLimit(let role): return "workspace-\(role.rawValue)"
        case .billing: return "billing"
        }
    }

    public init?(code: String) {
        switch code {
        case "limit-fiveHour": self = .limit(.fiveHour)
        case "limit-weekly": self = .limit(.weekly)
        case "spend": self = .spendLimit
        case "credits": self = .creditsUsedUp(nil)
        case "credits-owner": self = .creditsUsedUp(.owner)
        case "credits-member": self = .creditsUsedUp(.member)
        case "workspace-owner": self = .workspaceLimit(.owner)
        case "workspace-member": self = .workspaceLimit(.member)
        case "billing": self = .billing
        default: return nil
        }
    }

    /// Codex's `rate_limit_reached_type`, or nil for null or an empty value. `window` is the window that is at its
    /// limit (used for `rate_limit_reached`). An unknown newer value is still a stop (credits when it names credits).
    public init?(codexReachedType type: String?, window: LimitWindowKind) {
        guard let type = type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !type.isEmpty else {
            return nil
        }
        switch type {
        case "rate_limit_reached": self = .limit(window)
        case "workspace_owner_credits_depleted": self = .creditsUsedUp(.owner)
        case "workspace_member_credits_depleted": self = .creditsUsedUp(.member)
        case "workspace_owner_usage_limit_reached": self = .workspaceLimit(.owner)
        case "workspace_member_usage_limit_reached": self = .workspaceLimit(.member)
        default:
            // A newer kind: still a stop. Credits in the name means credits, anything else the window.
            self = type.contains("credit") ? .creditsUsedUp(nil) : .limit(window)
        }
    }
}

/// What is known while work runs on credits past a limit.
public struct CreditsInfo: Equatable {
    public var provider: LimitProvider
    /// The limit that was reached.
    public var window: LimitWindowKind
    /// When Keel first saw the window at its limit (the numbers' own time).
    public var since: Date
    /// When that window resets (credits stop being needed then).
    public var resetsAt: Date?
    /// Codex: `unlimited`.
    public var unlimited: Bool
    /// Codex: credits left (a number of credits, not dollars), and when Codex last said so.
    public var balance: Double?
    public var balanceAsOf: Date?
    /// Codex: credits used since the limit was reached, and in the last hour (drops of the balance between
    /// readings; a top-up is not counted as use). nil for Claude.
    public var creditsUsedSinceLimit: Double?
    public var creditsUsedThisHour: Double?
    /// Codex: blended tokens the conversations used since the limit (shown when credits are unlimited, where no
    /// balance moves). nil for Claude.
    public var tokensSinceLimit: Double?
    /// Claude: the sum of the conversations' cost increases since the limit, at list price. An ESTIMATE: Claude
    /// Code's own `cost.total_cost_usd`, not a bill. nil for Codex.
    public var estimatedUSD: Double?
    /// Claude behind a gateway: the exact spend limit numbers, shown instead of the estimate.
    public var gateway: ClaudeSpendLimit?

    public init(provider: LimitProvider, window: LimitWindowKind, since: Date, resetsAt: Date?,
                unlimited: Bool = false, balance: Double? = nil, balanceAsOf: Date? = nil,
                creditsUsedSinceLimit: Double? = nil, creditsUsedThisHour: Double? = nil,
                tokensSinceLimit: Double? = nil, estimatedUSD: Double? = nil, gateway: ClaudeSpendLimit? = nil) {
        self.provider = provider
        self.window = window
        self.since = since
        self.resetsAt = resetsAt
        self.unlimited = unlimited
        self.balance = balance
        self.balanceAsOf = balanceAsOf
        self.creditsUsedSinceLimit = creditsUsedSinceLimit
        self.creditsUsedThisHour = creditsUsedThisHour
        self.tokensSinceLimit = tokensSinceLimit
        self.estimatedUSD = estimatedUSD
        self.gateway = gateway
    }
}

/// The verdict for one account.
public enum PlanState: Equatable {
    /// Normal: within the plan's included limits.
    case plan
    /// At or past the near line (the Session limits pause line, or 90%) of a window. `usedPercent` can be 100 or
    /// more when the window is at its limit and Keel cannot tell yet whether work goes on.
    case nearLimit(SpendWindow, usedPercent: Double, resetsAt: Date?)
    /// The window is at its limit and work carries on, paid with credits.
    case onCredits(CreditsInfo)
    /// Work stopped. `resetsAt` is when the window that stopped it resets, when known.
    case blocked(BlockReason, resetsAt: Date?)

    public var isOnCredits: Bool {
        if case .onCredits = self { return true }
        return false
    }

    public var isBlocked: Bool {
        if case .blocked = self { return true }
        return false
    }
}

// MARK: - Inputs (one tick)

/// One conversation's cumulative amount: Claude Code, `cost.total_cost_usd` in US dollars; Codex, the blended token
/// total (CodexConversationFacts.tokens). Keyed by the conversation id (Claude session id, Codex thread id).
public struct SpendSessionReading: Equatable {
    public var id: String
    public var amount: Double
    /// When the amount was true (Claude: the status file's time; Codex: the rollout's last change).
    public var at: Date
    /// When the session's process started, when known. A session that started after the limit counts from 0.
    public var startedAt: Date?

    public init(id: String, amount: Double, at: Date, startedAt: Date? = nil) {
        self.id = id
        self.amount = amount
        self.at = at
        self.startedAt = startedAt
    }
}

/// A sign from Claude Code that a turn stopped at a limit: a `StopFailure` hook event (classified by the script) or
/// a `quota_auto_resume_*` Notification.
public enum SpendStopKind: Equatable {
    /// A usage limit; nil when the text did not say which window.
    case limit(LimitWindowKind?)
    /// The monthly spend limit of usage credits.
    case spendLimit
    /// A billing error.
    case billing
}

public struct SpendStopSignal: Equatable {
    public var kind: SpendStopKind
    public var at: Date

    public init(kind: SpendStopKind, at: Date) {
        self.kind = kind
        self.at = at
    }
}

/// What one tick knows about one account (its own Claude folder and the folders counted as part of it).
public struct SpendAccountInput: Equatable {
    /// `UsageHistoryRules.accountKey(provider:folder:shared:)`, so every feature names an account the same way.
    public var key: String
    public var provider: LimitProvider
    public var fiveHour: LimitWindow?
    public var weekly: LimitWindow?
    /// When the window numbers were true (`ProfileLimits.asOf`).
    public var observedAt: Date
    /// Every conversation of the account Keel can see, with its cumulative amount.
    public var sessions: [SpendSessionReading]
    /// Codex: `credits` (carried forward by the reader) and the time of the line it came from.
    public var credits: CodexCredits?
    public var creditsAsOf: Date?
    /// Codex: `rate_limit_reached_type` of the newest line.
    public var limitReachedType: String?
    /// Claude: stop signs from the hook events of the account's folders.
    public var stops: [SpendStopSignal]
    /// Claude behind a gateway: `rate_limits.spend_limit`.
    public var spendLimit: ClaudeSpendLimit?

    public init(key: String, provider: LimitProvider, fiveHour: LimitWindow?, weekly: LimitWindow?, observedAt: Date,
                sessions: [SpendSessionReading] = [], credits: CodexCredits? = nil, creditsAsOf: Date? = nil,
                limitReachedType: String? = nil, stops: [SpendStopSignal] = [], spendLimit: ClaudeSpendLimit? = nil) {
        self.key = key
        self.provider = provider
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.observedAt = observedAt
        self.sessions = sessions
        self.credits = credits
        self.creditsAsOf = creditsAsOf
        self.limitReachedType = limitReachedType
        self.stops = stops
        self.spendLimit = spendLimit
    }
}

// MARK: - Kept between ticks

/// An amount at a moment (a drop of the Codex balance).
public struct SpendAmountAt: Codable, Equatable {
    public var at: Date
    public var amount: Double

    public init(at: Date, amount: Double) {
        self.at = at
        self.amount = amount
    }
}

/// What Keel keeps about one account between ticks: the limit episode (the window at its limit, since when, until
/// when), a baseline per conversation, the running estimates, the last Codex credits, a stop sign, and whether the
/// episode was announced. Numbers, dates and conversation ids only.
public struct SpendAccountState: Codable, Equatable {
    public var provider: LimitProvider
    /// The newest numbers' time seen (older numbers never move the state back).
    public var lastObservedAt: Date?
    /// Last time this account had any input (for forgetting accounts that went away).
    public var lastSeen: Date?

    // The limit episode: set while a window is at its limit.
    public var window: LimitWindowKind?
    public var limitSince: Date?
    public var resetsAt: Date?
    /// Last amount seen per conversation since the episode began.
    public var sessionAmounts: [String: Double]
    /// Last time any conversation's amount grew during the episode.
    public var amountGrewAt: Date?
    /// Claude: the sum of cost increases during the episode (US dollars, list price estimate).
    public var usdSinceLimit: Double
    /// Codex: the sum of blended token increases during the episode.
    public var tokensSinceLimit: Double

    // Codex credits, carried forward like Codex does.
    public var credits: CodexCredits?
    public var creditsAsOf: Date?
    public var creditsUsedSinceLimit: Double
    /// Balance drops in the last hour.
    public var recentCreditDrops: [SpendAmountAt]
    /// Last time the balance fell during the episode.
    public var balanceFellAt: Date?

    // A stop during the episode (Claude's StopFailure / quota notification).
    public var blockedCode: String?
    public var blockedAt: Date?

    // Notices: one per episode each.
    public var creditsAnnounced: Bool
    public var blockedAnnounced: Bool

    // A stop outside any episode (a Codex workspace limit or used-up credits while the windows are under 100%, a
    // gateway's spend limit): announced once per reason and window, so these are kept when an episode ends.
    /// `BlockReason.code` of the stop last announced outside an episode.
    public var outsideBlockCode: String?
    /// The window it was announced in (its reset time: the stop's own, else the 5-hour or weekly window's).
    public var outsideBlockWindow: Date?

    public init(provider: LimitProvider) {
        self.provider = provider
        sessionAmounts = [:]
        usdSinceLimit = 0
        tokensSinceLimit = 0
        creditsUsedSinceLimit = 0
        recentCreditDrops = []
        creditsAnnounced = false
        blockedAnnounced = false
    }

    /// True while a window is at its limit.
    public var inEpisode: Bool { window != nil && limitSince != nil }

    /// Ends the episode: everything about it is forgotten; the last credits and times stay.
    public mutating func endEpisode() {
        window = nil
        limitSince = nil
        resetsAt = nil
        sessionAmounts = [:]
        amountGrewAt = nil
        usdSinceLimit = 0
        tokensSinceLimit = 0
        creditsUsedSinceLimit = 0
        recentCreditDrops = []
        balanceFellAt = nil
        blockedCode = nil
        blockedAt = nil
        creditsAnnounced = false
        blockedAnnounced = false
    }

    private enum CodingKeys: String, CodingKey {
        case provider, lastObservedAt, lastSeen, window, limitSince, resetsAt, sessionAmounts, amountGrewAt
        case usdSinceLimit, tokensSinceLimit, credits, creditsAsOf, creditsUsedSinceLimit, recentCreditDrops
        case balanceFellAt, blockedCode, blockedAt, creditsAnnounced, blockedAnnounced
        case outsideBlockCode, outsideBlockWindow
    }

    /// Tolerant: only `provider` is required; anything else that is missing or unreadable gets its empty value.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(provider: try c.decode(LimitProvider.self, forKey: .provider))
        lastObservedAt = try? c.decodeIfPresent(Date.self, forKey: .lastObservedAt)
        lastSeen = try? c.decodeIfPresent(Date.self, forKey: .lastSeen)
        window = try? c.decodeIfPresent(LimitWindowKind.self, forKey: .window)
        limitSince = try? c.decodeIfPresent(Date.self, forKey: .limitSince)
        resetsAt = try? c.decodeIfPresent(Date.self, forKey: .resetsAt)
        sessionAmounts = (try? c.decodeIfPresent([String: Double].self, forKey: .sessionAmounts)) ?? [:]
        amountGrewAt = try? c.decodeIfPresent(Date.self, forKey: .amountGrewAt)
        usdSinceLimit = (try? c.decodeIfPresent(Double.self, forKey: .usdSinceLimit)) ?? 0
        tokensSinceLimit = (try? c.decodeIfPresent(Double.self, forKey: .tokensSinceLimit)) ?? 0
        credits = try? c.decodeIfPresent(CodexCredits.self, forKey: .credits)
        creditsAsOf = try? c.decodeIfPresent(Date.self, forKey: .creditsAsOf)
        creditsUsedSinceLimit = (try? c.decodeIfPresent(Double.self, forKey: .creditsUsedSinceLimit)) ?? 0
        recentCreditDrops = (try? c.decodeIfPresent([SpendAmountAt].self, forKey: .recentCreditDrops)) ?? []
        balanceFellAt = try? c.decodeIfPresent(Date.self, forKey: .balanceFellAt)
        blockedCode = try? c.decodeIfPresent(String.self, forKey: .blockedCode)
        blockedAt = try? c.decodeIfPresent(Date.self, forKey: .blockedAt)
        creditsAnnounced = (try? c.decodeIfPresent(Bool.self, forKey: .creditsAnnounced)) ?? false
        blockedAnnounced = (try? c.decodeIfPresent(Bool.self, forKey: .blockedAnnounced)) ?? false
        outsideBlockCode = try? c.decodeIfPresent(String.self, forKey: .outsideBlockCode)
        outsideBlockWindow = try? c.decodeIfPresent(Date.self, forKey: .outsideBlockWindow)
        // An episode needs both halves; half of one is no episode.
        if window == nil || limitSince == nil { endEpisode() }
    }
}

/// Every account's state. Codable; saved by `SpendStore`.
public struct SpendBook: Codable, Equatable {
    public var accounts: [String: SpendAccountState]

    public init(accounts: [String: SpendAccountState] = [:]) {
        self.accounts = accounts
    }
}

/// Something worth a notification, at most once per account and limit episode each.
public enum SpendEvent: Equatable {
    /// Work carries on past the limit, on credits.
    case creditsStarted(key: String, info: CreditsInfo)
    /// Work stopped past the limit.
    case blocked(key: String, provider: LimitProvider, reason: BlockReason, resetsAt: Date?)
}
