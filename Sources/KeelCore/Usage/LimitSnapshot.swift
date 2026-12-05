// LimitSnapshot.swift
// Layer: KeelCore / Usage / models (pure values, no I/O).
// The numbers Keel already reads, kept between two looks so a silent reset can be noticed:
//   LimitSnapshot   one usage window of one account (percent, reset time, when the numbers were true)
//   LimitReading    everything one account reported at one moment (both windows plus identity)
//   LimitResetEvent a reset that was noticed ("72% -> 0%, it was due Thu 9:00 am")
// Saved in UserDefaults as plain numbers and strings only: no prompts, no log text. The decoders are
// strict about what makes a record usable and the callers drop a bad record instead of failing.
import Foundation

/// Which tool the numbers belong to.
public enum LimitProvider: String, Codable, Equatable {
    case codex
    case claude

    /// "Codex" or "Claude" (notifications and the list in Settings).
    public var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        }
    }
}

/// The two usage windows both tools have.
public enum LimitWindowKind: String, Codable, Equatable, CaseIterable {
    case fiveHour
    case weekly

    /// "5-hour" or "Weekly".
    public var label: String {
        switch self {
        case .fiveHour: return "5-hour"
        case .weekly: return "Weekly"
        }
    }

    /// The usual length of the window: 5 hours or 7 days. The one place it is written down: reset detection uses it
    /// when the numbers carry no window length, and `LimitWindow.isLive` as the bound for numbers without a reset time.
    public var length: TimeInterval {
        switch self {
        case .fiveHour: return 5 * 3_600
        case .weekly: return 7 * 86_400
        }
    }
}

extension LimitWindow {
    /// The window has not ended yet: its reset time is ahead, or, without one, less than its own length has passed
    /// since the numbers were true (`observedAt`; nil: no bound). Numbers that old must have reset since: a paused or
    /// idle agent sends nothing, so nothing refreshed them. The credits rules (`SpendRules`) and the pause rules
    /// (`SessionLimitRules`) both ask this, so a window is "at its limit" for both or for neither.
    public func isLive(kind: LimitWindowKind, observedAt: Date?, now: Date) -> Bool {
        if let resets = resetsAt { return resets > now }
        guard let seen = observedAt else { return true }
        return now.timeIntervalSince(seen) < kind.length
    }
}

/// Whether a reset came before its window was due or on time.
public enum LimitResetKind: String, Codable, Equatable {
    /// The window was not due yet (OpenAI resetting Codex early is the case that started this).
    case early
    /// The window ended on schedule. Kept for history; notified only when the user asks for it.
    case scheduled
}

/// One usage window of one account, as of one moment.
public struct LimitSnapshot: Equatable, Codable {
    public var provider: LimitProvider
    /// The folder the numbers came from, cleaned (Codex: the CODEX_HOME that was read; Claude: the
    /// profile's config folder). A different account has a different key, so it never looks like a reset.
    public var accountKey: String
    /// "Work", or "" when the user has a single account. Not part of the identity.
    public var accountLabel: String
    public var usedPercent: Double
    public var resetsAt: Date?
    /// When these numbers were true (not when Keel looked).
    public var observedAt: Date
    /// The window length reported with the numbers (Codex gives it; Claude does not).
    public var windowMinutes: Double?
    /// Codex `plan_type` and `limit_id` of the `rate_limits` object, when present.
    public var planType: String?
    public var limitId: String?
    /// Who was logged in: Claude, a 12-character hash of the login email; Codex, auth.json's
    /// modification time. Never the email itself.
    public var loginTag: String?

    public init(provider: LimitProvider, accountKey: String, accountLabel: String, usedPercent: Double,
                resetsAt: Date?, observedAt: Date, windowMinutes: Double? = nil,
                planType: String? = nil, limitId: String? = nil, loginTag: String? = nil) {
        self.provider = provider
        self.accountKey = accountKey
        self.accountLabel = accountLabel
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.observedAt = observedAt
        self.windowMinutes = windowMinutes
        self.planType = planType
        self.limitId = limitId
        self.loginTag = loginTag
    }

    private enum CodingKeys: String, CodingKey {
        case provider, key, label, used, resets, observed, minutes, plan, limit, login
    }

    /// Throws when the record is unusable (missing or non-numeric required fields); the optional ones
    /// fall back to nil.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let provider = try c.decode(LimitProvider.self, forKey: .provider)
        let key = try c.decode(String.self, forKey: .key)
        let used = try c.decode(Double.self, forKey: .used)
        let observed = try c.decode(Double.self, forKey: .observed)
        guard !key.isEmpty, used.isFinite, observed.isFinite, observed > 0 else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "Unusable limit snapshot"))
        }
        self.provider = provider
        self.accountKey = key
        self.accountLabel = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
        self.usedPercent = used
        self.observedAt = Date(timeIntervalSince1970: observed)
        let resets = try? c.decodeIfPresent(Double.self, forKey: .resets)
        if let seconds = resets, seconds.isFinite, seconds > 0 {
            self.resetsAt = Date(timeIntervalSince1970: seconds)
        } else {
            self.resetsAt = nil
        }
        self.windowMinutes = try? c.decodeIfPresent(Double.self, forKey: .minutes)
        self.planType = try? c.decodeIfPresent(String.self, forKey: .plan)
        self.limitId = try? c.decodeIfPresent(String.self, forKey: .limit)
        self.loginTag = try? c.decodeIfPresent(String.self, forKey: .login)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(provider, forKey: .provider)
        try c.encode(accountKey, forKey: .key)
        try c.encode(accountLabel, forKey: .label)
        try c.encode(usedPercent, forKey: .used)
        try c.encode(observedAt.timeIntervalSince1970, forKey: .observed)
        try c.encodeIfPresent(resetsAt?.timeIntervalSince1970, forKey: .resets)
        try c.encodeIfPresent(windowMinutes, forKey: .minutes)
        try c.encodeIfPresent(planType, forKey: .plan)
        try c.encodeIfPresent(limitId, forKey: .limit)
        try c.encodeIfPresent(loginTag, forKey: .login)
    }

    /// True when `other` holds the same numbers and identity (only the time it was seen may differ).
    public func sameNumbers(as other: LimitSnapshot) -> Bool {
        provider == other.provider && accountKey == other.accountKey && accountLabel == other.accountLabel
            && usedPercent == other.usedPercent && resetsAt == other.resetsAt
            && windowMinutes == other.windowMinutes && planType == other.planType && limitId == other.limitId
            && loginTag == other.loginTag
    }
}

/// What one account reported at one moment: both windows, and the identity fields that tell two
/// accounts in one folder apart. The tracker splits it into one snapshot per window.
public struct LimitReading: Equatable {
    public var provider: LimitProvider
    public var accountKey: String
    public var accountLabel: String
    public var observedAt: Date
    public var planType: String?
    public var limitId: String?
    public var fiveHour: LimitWindow?
    public var fiveMinutes: Double?
    public var weekly: LimitWindow?
    public var weekMinutes: Double?
    /// Who was logged in (see `LimitSnapshot.loginTag`); nil means unknown.
    public var loginTag: String?

    public init(provider: LimitProvider, accountKey: String, accountLabel: String, observedAt: Date,
                planType: String?, limitId: String?, fiveHour: LimitWindow?, fiveMinutes: Double?,
                weekly: LimitWindow?, weekMinutes: Double?, loginTag: String? = nil) {
        self.provider = provider
        self.accountKey = accountKey
        self.accountLabel = accountLabel
        self.observedAt = observedAt
        self.planType = planType
        self.limitId = limitId
        self.fiveHour = fiveHour
        self.fiveMinutes = fiveMinutes
        self.weekly = weekly
        self.weekMinutes = weekMinutes
        self.loginTag = loginTag
    }

    /// The snapshot of one window, nil when the account did not report that window.
    public func snapshot(for kind: LimitWindowKind) -> LimitSnapshot? {
        let window: LimitWindow?
        let minutes: Double?
        switch kind {
        case .fiveHour:
            window = fiveHour
            minutes = fiveMinutes
        case .weekly:
            window = weekly
            minutes = weekMinutes
        }
        guard let found = window else { return nil }
        return LimitSnapshot(provider: provider, accountKey: accountKey, accountLabel: accountLabel,
                             usedPercent: found.usedPercent, resetsAt: found.resetsAt,
                             observedAt: observedAt, windowMinutes: minutes,
                             planType: planType, limitId: limitId,
                             loginTag: loginTag)
    }
}

/// A reset that was noticed. `since` and `until` are the two looks it happened between: the
/// numbers were still high at `since` and low at `until`, so the reset was somewhere in between.
public struct LimitResetEvent: Equatable, Codable, Identifiable {
    public var kind: LimitResetKind
    public var provider: LimitProvider
    public var accountKey: String
    /// "Work", or "" with a single account.
    public var accountLabel: String
    public var window: LimitWindowKind
    public var previousPercent: Double
    public var currentPercent: Double
    /// When the window was due to reset (the previous snapshot's reset time).
    public var wasDueAt: Date
    /// The new window's reset time, when the new numbers carry one.
    public var newResetsAt: Date?
    public var since: Date
    public var until: Date

    /// Stable and unique per account, window and moment (the list in Settings uses it).
    public var id: String {
        // Clamped so a damaged saved value can never trap in the Int conversion.
        let raw = until.timeIntervalSince1970
        let seconds = raw.isFinite ? Int(Swift.max(-1.0e15, Swift.min(1.0e15, raw))) : 0
        return "\(provider.rawValue)|\(accountKey)|\(window.rawValue)|\(seconds)"
    }

    public init(kind: LimitResetKind, provider: LimitProvider, accountKey: String, accountLabel: String,
                window: LimitWindowKind, previousPercent: Double, currentPercent: Double, wasDueAt: Date,
                newResetsAt: Date?, since: Date, until: Date) {
        self.kind = kind
        self.provider = provider
        self.accountKey = accountKey
        self.accountLabel = accountLabel
        self.window = window
        self.previousPercent = previousPercent
        self.currentPercent = currentPercent
        self.wasDueAt = wasDueAt
        self.newResetsAt = newResetsAt
        self.since = since
        self.until = until
    }

    private enum CodingKeys: String, CodingKey {
        case kind, provider, key, label, window, from, to, due, next, since, until
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(LimitResetKind.self, forKey: .kind)
        let provider = try c.decode(LimitProvider.self, forKey: .provider)
        let key = try c.decode(String.self, forKey: .key)
        let window = try c.decode(LimitWindowKind.self, forKey: .window)
        let from = try c.decode(Double.self, forKey: .from)
        let to = try c.decode(Double.self, forKey: .to)
        let due = try c.decode(Double.self, forKey: .due)
        let since = try c.decode(Double.self, forKey: .since)
        let until = try c.decode(Double.self, forKey: .until)
        guard !key.isEmpty, from.isFinite, to.isFinite, due.isFinite, since.isFinite, until.isFinite,
              due > 0, since > 0, until > 0 else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "Unusable reset event"))
        }
        self.kind = kind
        self.provider = provider
        self.accountKey = key
        self.accountLabel = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
        self.window = window
        self.previousPercent = from
        self.currentPercent = to
        self.wasDueAt = Date(timeIntervalSince1970: due)
        let next = try? c.decodeIfPresent(Double.self, forKey: .next)
        if let seconds = next, seconds.isFinite, seconds > 0 {
            self.newResetsAt = Date(timeIntervalSince1970: seconds)
        } else {
            self.newResetsAt = nil
        }
        self.since = Date(timeIntervalSince1970: since)
        self.until = Date(timeIntervalSince1970: until)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(provider, forKey: .provider)
        try c.encode(accountKey, forKey: .key)
        try c.encode(accountLabel, forKey: .label)
        try c.encode(window, forKey: .window)
        try c.encode(previousPercent, forKey: .from)
        try c.encode(currentPercent, forKey: .to)
        try c.encode(wasDueAt.timeIntervalSince1970, forKey: .due)
        try c.encodeIfPresent(newResetsAt?.timeIntervalSince1970, forKey: .next)
        try c.encode(since.timeIntervalSince1970, forKey: .since)
        try c.encode(until.timeIntervalSince1970, forKey: .until)
    }
}

/// The login part of reset detection, without credentials.
public enum LimitLogin {
    /// 12 hex characters of SHA-256 of the trimmed, lowercased email. Only this is kept.
    public static func tag(email: String) -> String? {
        let clean = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        return String(LibraryHasher.sha256Hex(clean).prefix(12))
    }

    /// True when a Claude profile's new numbers could make a reset event, so its login is worth
    /// reading now: first sight, a window that appeared or went, a reset time that moved by more
    /// than 5 minutes, or usage that fell.
    public static func needsCheck(previous: ProfileLimits?, current: ProfileLimits) -> Bool {
        guard let previous = previous else { return true }
        return changed(previous.fiveHour, current.fiveHour) || changed(previous.weekly, current.weekly)
    }

    private static func changed(_ a: LimitWindow?, _ b: LimitWindow?) -> Bool {
        guard let a = a, let b = b else { return (a == nil) != (b == nil) }
        if b.usedPercent < a.usedPercent { return true }
        switch (a.resetsAt, b.resetsAt) {
        case (nil, nil): return false
        case let (x?, y?): return abs(x.timeIntervalSince(y)) > ResetDetector.margin
        default: return true
        }
    }
}
