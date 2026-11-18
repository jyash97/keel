// SpendRules.swift
// Layer: KeelCore / Usage / rules (pure).
// Is an account still on its plan, near a limit, carrying on with usage credits past a limit, or stopped?
//
// Per tick (the app calls `observe` with one SpendAccountInput per account, then `planState` per account):
//
//   1. The limit episode. A window (5-hour or weekly) at 100% or more whose reset time is still ahead starts an
//      episode: `limitSince` (the numbers' own time), `resetsAt`, and a baseline per conversation (its current
//      amount). The weekly window wins over the 5-hour one. The episode ends when its reset time passes, when newer
//      numbers show no window at its limit (an early reset), or when the same window's reset time jumps forward by
//      more than 5 minutes (a new window that is at its limit again: a new episode).
//   2. Growth. During the episode a conversation whose amount rose above its baseline grew: Claude Code's
//      `cost.total_cost_usd` (dollars, list price) or Codex's blended tokens. A conversation first seen during the
//      episode counts from 0 only when its process started after the limit; otherwise its first amount is its
//      baseline. A total that fell (counters reset) only moves the baseline, and so does growth in the first 2
//      minutes after the limit (`growthGrace`: a reply already on its way when the limit was reached).
//   3. Codex credits. `credits` is carried forward (newest line that had it). A balance that fell between two
//      readings during the episode is credits used (a top-up is not); the drops of the last hour are kept.
//   4. Stops (Claude). A StopFailure classified as a limit, spend limit or billing error, or a quota_auto_resume_*
//      notification, from 5 minutes before the episode began until its reset time, is a stop. Growth after the
//      stop (credits were turned on, work went on) outweighs it.
//
// The verdict (`planState`), first match wins:
//   - Codex `rate_limit_reached_type` set: blocked, with words for each kind (a plain `rate_limit_reached` only
//     while a window is at its limit).
//   - Claude gateway spend limit at 100% or more: blocked at the spend limit.
//   - In an episode: a stop newer than the last growth -> blocked. Codex with `has_credits` or `unlimited` and
//     tokens grew or the balance fell -> on credits. Claude and any conversation's cost grew -> on credits
//     (likely: inferred, dollars estimated). Otherwise at the limit: nearLimit at 100%.
//   - A window (or the gateway spend) at or above the near line (the Session limits pause line, or 90%, whichever
//     is lower): nearLimit, the fullest one (weekly wins a tie).
//   - Otherwise: plan.
import Foundation

public enum SpendRules {
    /// A window at or above this percent is at its limit.
    public static let limitPercent: Double = 100
    /// The near line when no lower pause line is set.
    public static let nearPercent: Double = 90
    /// A reset time that moved forward by more than this is a new window.
    public static let resetMargin: TimeInterval = 5 * 60
    /// A stop sign this long before the episode began still belongs to it (the status line can lag the stop).
    public static let stopSlack: TimeInterval = 5 * 60
    /// Growth seen within this long after the limit only moves the baseline: a reply that was already on its way
    /// when the limit was reached (another session of the same account) is booked just after it, and is not
    /// credits use. A conversation that STARTED after the limit has no grace.
    public static let growthGrace: TimeInterval = 2 * 60
    /// How far back "this hour" looks.
    public static let hour: TimeInterval = 3_600
    /// An account with no input for this long is forgotten.
    public static let forgetAfter: TimeInterval = 8 * 24 * 3_600
    /// `lastSeen` is refreshed at most this often, so an unchanged account does not count as a change every tick.
    static let seenEvery: TimeInterval = 3_600
    /// Smaller changes are noise (a fraction of a cent, a fraction of a token or credit).
    static let epsilon = 1e-6

    /// The result of one `observe`.
    public struct Observation: Equatable {
        public var book: SpendBook
        public var events: [SpendEvent]
        /// True when the book differs from the one passed in (worth saving).
        public var changed: Bool
    }

    // MARK: - Per tick

    /// Updates every account in `inputs` and forgets accounts not seen for `forgetAfter`. Events are at most one
    /// `creditsStarted` and one `blocked` per account and episode.
    public static func observe(book: SpendBook, inputs: [SpendAccountInput], now: Date) -> Observation {
        var out = book
        var events: [SpendEvent] = []
        for input in inputs {
            let result = update(out.accounts[input.key], input: input, now: now)
            out.accounts[input.key] = result.state
            events += result.events
        }
        out.accounts = out.accounts.filter { _, state in
            guard let seen = state.lastSeen else { return false }
            return now.timeIntervalSince(seen) <= forgetAfter
        }
        return Observation(book: out, events: events, changed: out != book)
    }

    /// One account, one tick. See the file comment.
    public static func update(_ previous: SpendAccountState?, input: SpendAccountInput,
                              now: Date) -> (state: SpendAccountState, events: [SpendEvent]) {
        var s = previous ?? SpendAccountState(provider: input.provider)
        if s.provider != input.provider { s = SpendAccountState(provider: input.provider) }
        if s.lastSeen.map({ now.timeIntervalSince($0) >= seenEvery || now < $0 }) ?? true { s.lastSeen = now }

        // 1. The episode.
        if s.inEpisode, let resets = s.resetsAt, now >= resets { s.endEpisode() }
        var begunNow = false
        let older = s.lastObservedAt.map { input.observedAt < $0 } ?? false
        if !older {
            let fresh = s.lastObservedAt.map { input.observedAt > $0 } ?? true
            if let hit = windowAtLimit(fiveHour: input.fiveHour, weekly: input.weekly, now: now) {
                if s.inEpisode, hit.kind == s.window, let old = s.resetsAt, let new = hit.window.resetsAt,
                   new.timeIntervalSince(old) > resetMargin {
                    s.endEpisode()   // the same window restarted and is at its limit again
                }
                if s.inEpisode {
                    s.window = hit.kind
                    if let r = hit.window.resetsAt { s.resetsAt = r }
                } else {
                    s.window = hit.kind
                    s.limitSince = min(input.observedAt, now)
                    s.resetsAt = hit.window.resetsAt
                    for reading in latestPerSession(input.sessions) { s.sessionAmounts[reading.id] = reading.amount }
                    begunNow = true
                }
            } else if s.inEpisode && fresh {
                s.endEpisode()       // newer numbers: no window at its limit any more
            }
            s.lastObservedAt = input.observedAt
        }

        // 2. Growth of the conversations.
        if s.inEpisode, !begunNow, let since = s.limitSince {
            var kept: [String: Double] = [:]
            for reading in latestPerSession(input.sessions) {
                var grew = 0.0
                if let base = s.sessionAmounts[reading.id] {
                    if reading.amount > base + epsilon && reading.at >= since.addingTimeInterval(growthGrace) {
                        grew = reading.amount - base
                    }
                } else if let started = reading.startedAt, started >= since, reading.at >= since {
                    grew = reading.amount        // all of it came after the limit
                }
                kept[reading.id] = reading.amount
                if grew > epsilon {
                    switch s.provider {
                    case .claude: s.usdSinceLimit += grew
                    case .codex: s.tokensSinceLimit += grew
                    }
                    s.amountGrewAt = max(s.amountGrewAt ?? reading.at, reading.at)
                }
            }
            s.sessionAmounts = kept
        }

        // 3. Codex credits, carried forward; a falling balance during the episode is credits used.
        if let credits = input.credits {
            let asOf = input.creditsAsOf ?? input.observedAt
            if s.creditsAsOf.map({ asOf > $0 }) ?? true {
                if s.inEpisode, !begunNow, let since = s.limitSince, asOf >= since,
                   let new = credits.balance, let old = s.credits?.balance, new < old - epsilon {
                    let used = old - new
                    s.creditsUsedSinceLimit += used
                    s.recentCreditDrops.append(SpendAmountAt(at: asOf, amount: used))
                    s.balanceFellAt = max(s.balanceFellAt ?? asOf, asOf)
                }
                s.credits = credits
                s.creditsAsOf = asOf
            }
        }
        s.recentCreditDrops = s.recentCreditDrops.filter { now.timeIntervalSince($0.at) <= hour }

        // 4. Stops (Claude).
        if s.inEpisode, let since = s.limitSince, let window = s.window {
            for stop in input.stops where stop.at >= since.addingTimeInterval(-stopSlack)
                && (s.resetsAt.map { stop.at < $0 } ?? true) {
                let reason: BlockReason
                switch stop.kind {
                case .limit(let kind): reason = .limit(kind ?? window)
                case .spendLimit: reason = .spendLimit
                case .billing: reason = .billing
                }
                if s.blockedAt.map({ stop.at > $0 }) ?? true {
                    s.blockedAt = stop.at
                    s.blockedCode = reason.code
                }
            }
        }

        // Events: once per episode each.
        var events: [SpendEvent] = []
        if s.inEpisode {
            switch planState(s, input: input, pauseLine: nil, now: now) {
            case .onCredits(let info):
                if !s.creditsAnnounced {
                    s.creditsAnnounced = true
                    events.append(.creditsStarted(key: input.key, info: info))
                }
            case .blocked(let reason, let resetsAt):
                if !s.blockedAnnounced {
                    s.blockedAnnounced = true
                    events.append(.blocked(key: input.key, provider: input.provider, reason: reason, resetsAt: resetsAt))
                }
            default:
                break
            }
        }
        return (s, events)
    }

    // MARK: - The verdict

    /// The verdict for one account. Call it with the state `observe` just returned for the same input.
    /// - pauseLine: the Session limits pause percent while that feature is on (nil or 0 otherwise); the near line
    ///   is the lower of it and 90%.
    public static func planState(_ state: SpendAccountState?, input: SpendAccountInput, pauseLine: Double?,
                                 now: Date) -> PlanState {
        let hit = windowAtLimit(fiveHour: input.fiveHour, weekly: input.weekly, now: now)
        let episode = (state?.inEpisode ?? false) && (state?.resetsAt.map { $0 > now } ?? true) ? state : nil

        // Codex said why it stopped.
        if input.provider == .codex,
           let reason = BlockReason(codexReachedType: input.limitReachedType,
                                    window: hit?.kind ?? episode?.window ?? .fiveHour) {
            if case .limit = reason {
                if let hit = hit { return .blocked(reason, resetsAt: hit.window.resetsAt) }
                // A plain limit stop whose window has reset since: stale, ignore it.
            } else {
                return .blocked(reason, resetsAt: hit?.window.resetsAt ?? episode?.resetsAt)
            }
        }
        // A gateway's spend limit is reached.
        if input.provider == .claude, let gateway = input.spendLimit, let percent = gateway.effectivePercent,
           percent >= limitPercent, gateway.resetsAt.map({ $0 > now }) ?? true {
            return .blocked(.spendLimit, resetsAt: gateway.resetsAt)
        }
        // At a limit.
        if let s = episode, let kind = s.window, let since = s.limitSince {
            let growth = [s.amountGrewAt, s.balanceFellAt].compactMap { $0 }.max()
            if let code = s.blockedCode, let reason = BlockReason(code: code), let at = s.blockedAt,
               growth.map({ at >= $0 }) ?? true {
                return .blocked(reason, resetsAt: s.resetsAt)
            }
            switch input.provider {
            case .codex:
                let credits = input.credits ?? s.credits
                if (credits?.canContinue ?? false) && growth != nil {
                    let thisHour = s.recentCreditDrops.filter { now.timeIntervalSince($0.at) <= hour }
                        .reduce(0) { $0 + $1.amount }
                    return .onCredits(CreditsInfo(provider: .codex, window: kind, since: since, resetsAt: s.resetsAt,
                                                  unlimited: credits?.unlimited ?? false, balance: credits?.balance,
                                                  balanceAsOf: s.creditsAsOf,
                                                  creditsUsedSinceLimit: s.creditsUsedSinceLimit,
                                                  creditsUsedThisHour: thisHour))
                }
            case .claude:
                if s.amountGrewAt != nil {
                    return .onCredits(CreditsInfo(provider: .claude, window: kind, since: since, resetsAt: s.resetsAt,
                                                  estimatedUSD: s.usdSinceLimit, gateway: input.spendLimit))
                }
            }
            let percent = (hit?.kind == kind ? hit?.window.usedPercent : nil) ?? limitPercent
            return .nearLimit(SpendWindow(kind), usedPercent: percent, resetsAt: s.resetsAt)
        }
        // Near a limit.
        var line = nearPercent
        if let pause = pauseLine, pause > 0 { line = min(line, pause) }
        var best: (window: SpendWindow, percent: Double, resetsAt: Date?)?
        let windows: [(LimitWindowKind, LimitWindow?)] = [(.weekly, input.weekly), (.fiveHour, input.fiveHour)]
        for (kind, window) in windows {
            guard let w = window, w.usedPercent >= line, w.resetsAt.map({ $0 > now }) ?? true else { continue }
            if best == nil || w.usedPercent > best!.percent { best = (SpendWindow(kind), w.usedPercent, w.resetsAt) }
        }
        if input.provider == .claude, let gateway = input.spendLimit, let percent = gateway.effectivePercent,
           percent >= line, gateway.resetsAt.map({ $0 > now }) ?? true {
            if best == nil || percent > best!.percent { best = (.spendLimit, percent, gateway.resetsAt) }
        }
        if let b = best { return .nearLimit(b.window, usedPercent: b.percent, resetsAt: b.resetsAt) }
        return .plan
    }

    // MARK: - Helpers

    /// The window at its limit (100% or more, reset time still ahead or unknown); the weekly one first.
    public static func windowAtLimit(fiveHour: LimitWindow?, weekly: LimitWindow?,
                                     now: Date) -> (kind: LimitWindowKind, window: LimitWindow)? {
        for (kind, window) in [(LimitWindowKind.weekly, weekly), (LimitWindowKind.fiveHour, fiveHour)] {
            guard let w = window, w.usedPercent >= limitPercent else { continue }
            if let resets = w.resetsAt, resets <= now { continue }
            return (kind, w)
        }
        return nil
    }

    /// One reading per conversation: the newest (then the largest amount).
    static func latestPerSession(_ readings: [SpendSessionReading]) -> [SpendSessionReading] {
        var best: [String: SpendSessionReading] = [:]
        for r in readings where r.amount.isFinite && r.amount >= 0 && !r.id.isEmpty {
            if let current = best[r.id], (current.at, current.amount) >= (r.at, r.amount) { continue }
            best[r.id] = r
        }
        return best.values.sorted { $0.id < $1.id }
    }
}

// MARK: - Building the inputs

/// Pure helpers that turn what the app already reads into `SpendAccountInput` pieces.
public enum SpendInputs {
    /// The stop sign in one Claude Code hook event: a StopFailure classified as a limit, the spend limit or billing,
    /// or a `quota_auto_resume_*` notification (stopped at a limit, waiting). nil for anything else.
    public static func stopSignal(for event: SessionEvent) -> SpendStopSignal? {
        if event.name == "StopFailure", let kind = event.stopFailure {
            switch kind {
            case .limitSession: return SpendStopSignal(kind: .limit(.fiveHour), at: event.time)
            case .limitWeekly: return SpendStopSignal(kind: .limit(.weekly), at: event.time)
            case .limitSpend: return SpendStopSignal(kind: .spendLimit, at: event.time)
            case .limit: return SpendStopSignal(kind: .limit(nil), at: event.time)
            case .billing: return SpendStopSignal(kind: .billing, at: event.time)
            case .other: return nil
            }
        }
        if event.name == "Notification", let kind = event.notificationType,
           SessionStateResolver.quotaWaitNotificationTypes.contains(kind) {
            return SpendStopSignal(kind: .limit(nil), at: event.time)
        }
        return nil
    }

    /// The stop signs among the events of the given Claude folders (an event without a folder belongs to
    /// `defaultFolder`). Folders are compared after `ProfileDiscovery.normalize`.
    public static func claudeStops(events: [SessionEvent], folders: [String], defaultFolder: String) -> [SpendStopSignal] {
        let wanted = Set(folders.map(ProfileDiscovery.normalize))
        return events.compactMap { event -> SpendStopSignal? in
            guard wanted.contains(folder(event.configDir, defaultFolder)) else { return nil }
            return stopSignal(for: event)
        }
    }

    /// One reading per conversation (the newest status that has a cost) among the status snapshots of the given
    /// Claude folders. `startedAt` maps a session id to its process start when the app knows it.
    public static func claudeSessions(statuses: [StatusSnapshot], folders: [String], defaultFolder: String,
                                      startedAt: [String: Date] = [:]) -> [SpendSessionReading] {
        let wanted = Set(folders.map(ProfileDiscovery.normalize))
        let readings = statuses.compactMap { s -> SpendSessionReading? in
            guard let cost = s.costUSD, wanted.contains(folder(s.configDir, defaultFolder)) else { return nil }
            return SpendSessionReading(id: s.sessionId, amount: cost, at: s.capturedAt, startedAt: startedAt[s.sessionId])
        }
        return SpendRules.latestPerSession(readings)
    }

    private static func folder(_ dir: String?, _ defaultFolder: String) -> String {
        let d = dir ?? ""
        return ProfileDiscovery.normalize(d.isEmpty ? defaultFolder : d)
    }
}
