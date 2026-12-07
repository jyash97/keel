// SessionLimitRules.swift
// Layer: KeelCore / SessionLimits / rules (pure: values in, values out; the clock is a parameter).
// The decision engine of Session limits. Given the settings, what Keel knows about each account's
// usage windows and each conversation, and what the user has already resumed, it answers one question:
// "which targets should be paused right now?"
//
// The rules (each one has a test):
//   - A window pauses its account when it is at or over its threshold (the rounded percent, as shown)
//     and has not ended yet (`resetsAt` missing or in the future). A window that already reset is
//     ignored: the stored percentage is stale then.
//   - When both windows are over, there is ONE pause for the account, worded for the weekly one.
//   - A conversation pauses when it reaches its budget (US dollars for Claude Code, blended tokens
//     for Codex). Only that conversation is paused.
//   - Resume: the user presses Resume on a pause. Every window that held it is then "resumed until its
//     reset time". A new window (a different reset time) pauses again. When the reset time was not
//     known, the resume holds until usage falls clearly below the threshold (10 points under it).
//     A resume covers the line it was pressed at (and lower ones): a higher line chosen afterwards
//     pauses the same window again once usage reaches it.
//     A resumed conversation is never budget-paused again.
//   - "Pause agents instead of using credits" (`pauseBeforeCredits`, its own switch): a window at 100% or more
//     (its reset still ahead) pauses its account at the line `creditsThreshold` (100), whatever the pause line
//     and also while the near-limit feature is off. A resume at a lower line does not cover it (the 100 line is
//     higher), so an account resumed at 90% pauses again when the limit is used up; Resume at 100% then lets
//     it carry on with credits until the window resets. The sentence says the limit is used up and that
//     agents would start using credits. An account known to have no credits (`canContinueOnCredits == false`,
//     Codex's `credits`) is not paused for it: it stops at the limit by itself.
//   - Nothing is paused when both switches are off.
//
// Not here: reading files, writing guard files, notifications, the buttons. Those are in the services
// and in the Keel target.
import Foundation

public enum SessionLimitRules {

    /// How far a window's reset time may move between two reads and still be "the same window". It is
    /// the same margin the reset detector uses.
    public static let sameWindowMargin: TimeInterval = ResetDetector.margin

    /// With no known reset time, a resume holds until usage is this many points under the threshold.
    public static let rearmPoints = 10

    /// The line a window trips at when "Pause agents instead of using credits" is on: the limit itself. Higher than
    /// every pause line (`SessionLimitSettings.percentChoices` ends at 95), so a pause or resume at this line is
    /// always the credits one.
    public static let creditsThreshold = 100

    /// - limits: one entry per account folder whose usage is known (Claude profiles, the Codex folder).
    /// - conversations: every live conversation with a known amount (also those under budget).
    /// - pauseBeforeCredits: "Pause agents instead of using credits" (Config.pauseBeforeCredits): a window at 100%
    ///   pauses its account even when the near-limit feature (`settings.enabled`) is off.
    /// - Returns: the active pauses, sorted by target id (Claude profiles, Codex folders, then conversations).
    public static func evaluate(settings: SessionLimitSettings, limits: [AccountLimitInput],
                                conversations: [ConversationInput], resumes: ResumeState, now: Date,
                                timeZone: TimeZone = .current, pauseBeforeCredits: Bool = false) -> [LimitPause] {
        guard settings.enabled || pauseBeforeCredits else { return [] }
        var pauses: [LimitPause] = []
        var seen = Set<String>()
        for input in limits {
            guard let pause = windowPause(input, settings: settings, pauseBeforeCredits: pauseBeforeCredits,
                                          resumes: resumes, now: now, timeZone: timeZone),
                  seen.insert(pause.id).inserted else { continue }
            pauses.append(pause)
        }
        // Budgets belong to the near-limit feature only.
        guard settings.enabled else { return pauses.sorted { $0.id < $1.id } }
        for conversation in conversations {
            guard let pause = budgetPause(conversation, settings: settings, resumes: resumes),
                  seen.insert(pause.id).inserted else { continue }
            pauses.append(pause)
        }
        return pauses.sorted { $0.id < $1.id }
    }

    // MARK: - Windows

    private static func windowPause(_ input: AccountLimitInput, settings: SessionLimitSettings, pauseBeforeCredits: Bool,
                                    resumes: ResumeState, now: Date, timeZone: TimeZone) -> LimitPause? {
        let target: PauseTarget = input.provider == .claude ? .claudeProfile(input.folder) : .codexHome(input.folder)
        var tripped: [TrippedWindow] = []
        // The pause lines only count while the near-limit feature is on.
        let checks: [(LimitWindowKind, LimitWindow?, Int)] = [
            (.fiveHour, input.fiveHour, settings.enabled ? settings.fiveHourPercent : 0),
            (.weekly, input.weekly, settings.enabled ? settings.weeklyPercent : 0),
        ]
        for (kind, found, line) in checks {
            // An ended window is ignored (its percent is stale), and so is one with no reset time whose numbers are
            // older than the window itself: it has reset since (a paused agent sends nothing, so nothing refreshed
            // the numbers). Ignore it rather than pause for ever. The same test as SpendRules.windowAtLimit.
            guard let window = found, window.isLive(kind: kind, observedAt: input.asOf, now: now),
                  window.usedPercent.isFinite else { continue }
            var threshold = 0
            if line > 0 && window.usedPercent.rounded() >= Double(line) { threshold = line }
            // Pause before credits: the limit itself is used up (the same test as SpendRules.windowAtLimit, not
            // rounded: 99.6% still has room). Its line is higher than any pause line, so a resume at a lower line
            // does not cover it. Not for an account known to have no credits (Codex: no credits, not unlimited): it
            // stops at the limit by itself, so there is nothing to prevent.
            if pauseBeforeCredits && window.usedPercent >= SpendRules.limitPercent && input.canContinueOnCredits != false {
                threshold = creditsThreshold
            }
            guard threshold > 0 else { continue }
            let resume = resumes.windows[ResumeState.windowKey(target, kind)]
            if isResumed(resume, window: window, threshold: threshold, now: now) { continue }
            tripped.append(TrippedWindow(kind: kind, usedPercent: window.usedPercent, threshold: threshold,
                                         resetsAt: window.resetsAt))
        }
        // The weekly window is the longer one, so it speaks when both are over; a window that is used up (pause
        // before credits) speaks before one that is only over its pause line.
        guard let headline = tripped.last(where: { $0.threshold >= creditsThreshold }) ?? tripped.last else { return nil }
        let beforeCredits = headline.threshold >= creditsThreshold

        // The pause lifts when the LAST of its windows resets; one without a reset time makes it unknown.
        var lifts: Date?
        if !tripped.contains(where: { $0.resetsAt == nil }) {
            lifts = tripped.compactMap { $0.resetsAt }.max()
        }
        let kind: LimitPauseKind = headline.kind == .weekly ? .weekly : .fiveHour
        let sentence = beforeCredits
            ? SessionLimitText.creditsReason(provider: input.provider, label: input.label, kind: headline.kind,
                                             resetsAt: lifts, now: now, timeZone: timeZone)
            : SessionLimitText.windowReason(provider: input.provider, label: input.label, kind: headline.kind,
                                            usedPercent: headline.usedPercent, resetsAt: lifts, now: now,
                                            timeZone: timeZone)
        let reason = GuardFileRules.sanitizedReason(sentence)
        let detail = SessionLimitText.windowDetail(kind: headline.kind, usedPercent: headline.usedPercent,
                                                   resetsAt: lifts, now: now, asOf: input.asOf, timeZone: timeZone)
        // The reset time is bucketed to 15 minutes in the key: Codex sometimes reports only "resets in N
        // seconds", so the same window can come back a few seconds apart and must not announce again.
        // A non-finite or absurd time would trap in Int(...): such a reset counts as "open".
        let resetKey = lifts.flatMap { date -> String? in
            let bucket = (date.timeIntervalSince1970 / 900).rounded()
            return bucket.isFinite && abs(bucket) < 1e12 ? String(Int(bucket) * 900) : nil
        } ?? "open"
        return LimitPause(target: target, provider: input.provider, kind: kind, value: headline.usedPercent,
                          threshold: Double(headline.threshold), resetsAt: lifts, tripped: tripped,
                          title: SessionLimitText.rowTitle(input.provider, label: input.label),
                          detail: detail, reason: reason,
                          // The credits pause is a new stop after a Resume at the pause line: its own key, so it is
                          // announced too.
                          notifyKey: "\(target.id)|\(headline.kind.rawValue)|\(resetKey)" + (beforeCredits ? "|credits" : ""))
    }

    /// True when `resume` still covers this window.
    static func isResumed(_ resume: WindowResume?, window: LimitWindow, threshold: Int, now: Date) -> Bool {
        guard let resume = resume else { return false }
        // The line was raised after Resume ("let it run to 95% now"): reaching the new line is a new stop.
        if let resumedAt = resume.threshold, threshold > resumedAt { return false }
        if let until = resume.until {
            if now >= until { return false }
            // The window is still the one that was resumed while its reset time is (about) the same.
            // No reset time any more: the resume stands until `until`.
            guard let current = window.resetsAt else { return true }
            return abs(current.timeIntervalSince(until)) <= sameWindowMargin
        }
        // The reset time was unknown: resumed until usage falls clearly below the threshold.
        return window.usedPercent >= Double(threshold - rearmPoints)
    }

    // MARK: - Budgets

    private static func budgetPause(_ conversation: ConversationInput, settings: SessionLimitSettings,
                                    resumes: ResumeState) -> LimitPause? {
        let budget = conversation.provider == .claude ? settings.claudeBudgetUSD : settings.codexBudgetTokens
        guard budget > 0, conversation.amount.isFinite, conversation.amount >= Double(budget) else { return nil }
        let target = PauseTarget.conversation(conversation.provider, conversation.sessionId)
        // No usable file name (an id with no safe characters): it could never be paused, so do not say it is.
        guard GuardFileRules.fileName(for: target) != nil else { return nil }
        if resumes.sessions[target.id] != nil { return nil }
        let reason = GuardFileRules.sanitizedReason(
            SessionLimitText.budgetReason(provider: conversation.provider, amount: conversation.amount, budget: budget))
        return LimitPause(target: target, provider: conversation.provider, kind: .budget,
                          value: conversation.amount, threshold: Double(budget), resetsAt: nil, tripped: [],
                          title: SessionLimitText.rowTitle(conversation.provider, label: conversation.label),
                          detail: SessionLimitText.budgetDetail(provider: conversation.provider,
                                                                amount: conversation.amount, budget: budget),
                          reason: reason, notifyKey: target.id)
    }

    // MARK: - Keeping the resume state small

    /// Drops resumes that no longer matter, and notes which resumed conversations are still running.
    /// Call it with the same inputs as `evaluate`, and keep the result.
    ///   - A window resume ends with its window (its reset time has passed). One without a reset time
    ///     ends when usage is clearly below the threshold, or after 8 days at the latest.
    ///   - A resumed conversation is remembered while it runs, and for 24 hours after Keel last saw it
    ///     (its "last seen" time is refreshed at most once an hour).
    public static func pruned(_ resumes: ResumeState, settings: SessionLimitSettings, limits: [AccountLimitInput],
                              conversations: [ConversationInput], now: Date) -> ResumeState {
        var next = ResumeState()
        for (key, resume) in resumes.windows {
            if let until = resume.until {
                if now < until { next.windows[key] = resume }
                continue
            }
            if now.timeIntervalSince(resume.at) > 8 * 86_400 { continue }
            if let window = currentWindow(forKey: key, limits: limits) {
                // A resume of a pause before credits was pressed at the limit itself: it re-arms 10 points under it.
                let limit = resume.threshold == creditsThreshold ? creditsThreshold : threshold(forKey: key, settings: settings)
                if window.hasReset(now: now) || (limit > 0 && window.usedPercent < Double(limit - rearmPoints)) { continue }
            }
            next.windows[key] = resume
        }
        let running = Set(conversations.map { PauseTarget.conversation($0.provider, $0.sessionId).id })
        for (key, lastSeen) in resumes.sessions {
            if running.contains(key) {
                // Refreshed at most hourly, so a running conversation does not change the saved state every tick.
                next.sessions[key] = now.timeIntervalSince(lastSeen) > 3600 ? now : lastSeen
            } else if now.timeIntervalSince(lastSeen) <= 24 * 3600 {
                next.sessions[key] = lastSeen
            }
        }
        return next
    }

    /// The window a resume key ("claude:/Users/me/.claude|weekly") refers to, if its account is known.
    private static func currentWindow(forKey key: String, limits: [AccountLimitInput]) -> LimitWindow? {
        guard let kind = windowKind(inKey: key) else { return nil }
        for input in limits {
            let target: PauseTarget = input.provider == .claude ? .claudeProfile(input.folder) : .codexHome(input.folder)
            if ResumeState.windowKey(target, kind) == key {
                return kind == .fiveHour ? input.fiveHour : input.weekly
            }
        }
        return nil
    }

    private static func threshold(forKey key: String, settings: SessionLimitSettings) -> Int {
        switch windowKind(inKey: key) {
        case .fiveHour?: return settings.fiveHourPercent
        case .weekly?: return settings.weeklyPercent
        case nil: return 0
        }
    }

    private static func windowKind(inKey key: String) -> LimitWindowKind? {
        guard let bar = key.lastIndex(of: "|") else { return nil }
        return LimitWindowKind(rawValue: String(key[key.index(after: bar)...]))
    }
}

// MARK: - The folders of one account

extension SessionLimitRules {

    /// The Claude folders of one account (its own folder and the folders the person counted as part of it:
    /// `FolderRoles.folderGroups`) share ONE usage limit, so a window pause (near the limit, or before credits) of one
    /// folder holds every folder of its account. Never a folder of another account, even one that seems signed in to
    /// the same login: each account's own status line reports its own numbers, so such an account pauses from its own
    /// reading. `pauses` plus, for each Claude folder pause, a copy for every other folder of its group that has no
    /// pause of its own and whose settings file has the guard (`guarded`, target ids such as
    /// "claude:/Users/me/.claude-work"; a pause nothing can enforce is never made). A copy has the other folder as its
    /// target, `sharedFrom` set to the original's target and the original's notification key (one limit is announced
    /// once); when several folders of one account are paused on their own, they share the first one's key too
    /// (`sharingNotifyKeys`). Budget pauses belong to one conversation and Codex folders are never grouped, so neither
    /// is copied. Folders are matched by `ProfileDiscovery.matchKey`; a copy's target is the folder as `groups` spells
    /// it, without trailing slashes. Sorted like `evaluate` (by target id).
    public static func expandingAccountFolders(_ pauses: [LimitPause], groups: [[String]],
                                               guarded: Set<String>) -> [LimitPause] {
        let multi = groups.filter { $0.count >= 2 }
        if multi.isEmpty { return pauses }
        var result = sharingNotifyKeys(pauses, groups: multi)
        var taken = Set(pauses.compactMap { pause -> String? in
            if case .claudeProfile(let dir) = pause.target { return ProfileDiscovery.matchKey(dir) }
            return nil
        })
        let guardedKeys = Set(guarded.compactMap { id -> String? in
            id.hasPrefix("claude:") ? ProfileDiscovery.matchKey(String(id.dropFirst("claude:".count))) : nil
        })
        for pause in Array(result) where pause.kind != .budget && pause.sharedFrom == nil {
            guard case .claudeProfile(let dir) = pause.target,
                  let group = folderGroup(ofFolder: dir, in: multi) else { continue }
            for other in group {
                let otherKey = ProfileDiscovery.matchKey(other)
                guard guardedKeys.contains(otherKey), taken.insert(otherKey).inserted else { continue }
                var copy = pause
                copy.target = .claudeProfile(GuardFileRules.withoutTrailingSlashes(ProfileDiscovery.normalize(other)))
                copy.sharedFrom = pause.target
                result.append(copy)
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    /// The pause Resume really acts on: for a copy made for another folder of the same account, the pause it was copied
    /// from (in `pauses`; when that one is not listed, the copy with its original target put back). Otherwise the pause
    /// itself.
    public static func resumeSource(for pause: LimitPause, in pauses: [LimitPause]) -> LimitPause {
        guard let origin = pause.sharedFrom else { return pause }
        if let found = pauses.first(where: { $0.target == origin && $0.sharedFrom == nil }) { return found }
        var source = pause
        source.target = origin
        source.sharedFrom = nil
        return source
    }

    /// Every pause one Resume lifts: `resumeSource(for:in:)`, plus the own window pause of every other folder of the
    /// same account (`groups`, as for `expandingAccountFolders`). Two folders of one account can each read numbers over
    /// the line (both were used lately); they are one limit and one card, so one Resume must let both go, not leave the
    /// other folder holding (its pause would even be copied straight back onto the resumed folder). Another account's
    /// pause is never lifted with it. Budget pauses and Codex folders stand alone.
    public static func resumeSources(for pause: LimitPause, in pauses: [LimitPause], groups: [[String]]) -> [LimitPause] {
        let source = resumeSource(for: pause, in: pauses)
        guard source.kind != .budget, case .claudeProfile(let dir) = source.target,
              let group = folderGroup(ofFolder: dir, in: groups.filter { $0.count >= 2 }) else { return [source] }
        let members = Set(group.map { ProfileDiscovery.matchKey($0) })
        var result = [source]
        for other in pauses where other.sharedFrom == nil && other.kind != .budget && other.target != source.target {
            guard case .claudeProfile(let otherDir) = other.target,
                  members.contains(ProfileDiscovery.matchKey(otherDir)) else { continue }
            result.append(other)
        }
        return result
    }

    /// The group (of two or more folders) that holds `folder`, matched by `ProfileDiscovery.matchKey`.
    static func folderGroup(ofFolder folder: String, in groups: [[String]]) -> [String]? {
        let key = ProfileDiscovery.matchKey(folder)
        return groups.first { members in members.contains { ProfileDiscovery.matchKey($0) == key } }
    }

    /// `pauses` where the own window pauses of several folders of one account carry ONE notification key (the first's,
    /// in the given order), so that account's limit is announced once, like a copy. Every other pause is unchanged.
    static func sharingNotifyKeys(_ pauses: [LimitPause], groups: [[String]]) -> [LimitPause] {
        var result = pauses
        var firstKey: [String: String] = [:]      // group (its first member's match key) -> notification key
        for index in result.indices where result[index].kind != .budget && result[index].sharedFrom == nil {
            guard case .claudeProfile(let dir) = result[index].target,
                  let group = folderGroup(ofFolder: dir, in: groups), let first = group.first else { continue }
            let groupKey = ProfileDiscovery.matchKey(first)
            if let key = firstKey[groupKey] {
                result[index].notifyKey = key
            } else {
                firstKey[groupKey] = result[index].notifyKey
            }
        }
        return result
    }
}

// MARK: - Which session is paused?

extension SessionLimitRules {

    /// The targets that would pause this session: its profile folder (Claude Code) or CODEX_HOME
    /// (Codex), and its conversation when Keel knows which one it is. Empty for other kinds of process.
    /// - defaultClaudeDir / defaultCodexHome: used when the session has no folder of its own.
    public static func targets(for session: AgentSession, defaultClaudeDir: String,
                               defaultCodexHome: String) -> [PauseTarget] {
        var result: [PauseTarget] = []
        switch session.kind {
        case .claudeCode:
            let dir = (session.configDir ?? "").isEmpty ? defaultClaudeDir : (session.configDir ?? defaultClaudeDir)
            result.append(.claudeProfile(GuardFileRules.withoutTrailingSlashes(dir)))
            if let id = session.conversationId, !id.isEmpty { result.append(.conversation(.claude, id)) }
        case .codex:
            let home = (session.codexHome ?? "").isEmpty ? defaultCodexHome : (session.codexHome ?? defaultCodexHome)
            result.append(.codexHome(GuardFileRules.withoutTrailingSlashes(home)))
            if let id = session.conversationId, !id.isEmpty { result.append(.conversation(.codex, id)) }
        default:
            break
        }
        return result
    }

    /// The pause that holds this session, if any (the Now tab says "Paused by Keel" on its row).
    public static func pause(for session: AgentSession, in pauses: [LimitPause], defaultClaudeDir: String,
                             defaultCodexHome: String) -> LimitPause? {
        let wanted = targets(for: session, defaultClaudeDir: defaultClaudeDir, defaultCodexHome: defaultCodexHome)
        if wanted.isEmpty { return nil }
        return pauses.first { wanted.contains($0.target) }
    }
}
