// SessionLimitNotices.swift
// Layer: KeelCore / SessionLimits / rules (pure).
// Which pauses deserve a notification, and what it says. One notification per NEW pause: the key of a
// pause (LimitPause.notifyKey) names the window (its reset time) or the conversation, so a pause that
// simply keeps holding is announced once, and a new window or a different conversation is announced
// again. Announced keys are kept for 24 hours (and saved, so a relaunch does not repeat them).
// Also holds the small rules about WHICH folders the guard is installed in.
import Foundation

public enum SessionLimitNotices {
    /// How long an announced key is remembered.
    public static let keepFor: TimeInterval = 24 * 3600

    /// The pauses whose key has not been announced yet, one per key (a copy for a folder signed in to the same
    /// account carries its original's key: one limit, one notification; the first in the list wins).
    public static func fresh(_ pauses: [LimitPause], announced: [String: Date]) -> [LimitPause] {
        var seen = Set<String>()
        return pauses.filter { announced[$0.notifyKey] == nil && seen.insert($0.notifyKey).inserted }
    }

    /// `announced` with `pauses` added and keys older than a day dropped, except the key of a pause that
    /// still holds (`active`): that one must never be forgotten while it lasts, or it would be announced
    /// again the next time anything else is announced.
    public static func marking(_ announced: [String: Date], pauses: [LimitPause], active: [LimitPause],
                               now: Date) -> [String: Date] {
        let live = Set(active.map { $0.notifyKey })
        var next = announced.filter { live.contains($0.key) || now.timeIntervalSince($0.value) < keepFor }
        for pause in pauses { next[pause.notifyKey] = now }
        return next
    }

    /// "Claude Code paused by Keel". For Codex: "Keel asked Codex to pause", because Codex only obeys a hook
    /// the user has trusted with /hooks and Keel cannot see that. With two or more accounts the account is named the
    /// way every notification names it (`NoticeNames.account`): "Claude · Work paused by Keel", "Keel asked Codex ·
    /// Work to pause". "Pause", never "stop": Resume lifts it (UX review 5, N6 and N15).
    public static func title(for pause: LimitPause, accountLabel: String? = nil, accountCount: Int = 1) -> String {
        if pause.provider == .codex {
            let who = NoticeNames.account(provider: "Codex", label: accountLabel, accountCount: accountCount)
            return "Keel asked \(who) to pause"
        }
        if accountCount > 1, let label = accountLabel, !label.trimmingCharacters(in: .whitespaces).isEmpty {
            return "\(NoticeNames.account(provider: "Claude", label: label, accountCount: accountCount)) paused by Keel"
        }
        return "\(SessionLimitText.toolName(pause.provider)) paused by Keel"
    }

    /// The reason sentence, the same words the agent prints.
    public static func body(for pause: LimitPause) -> String {
        pause.reason
    }

    /// The notification id. A click on it opens the Now tab (see AppModel.openFromNotification).
    public static func notificationId(for pause: LimitPause) -> String {
        "limitpause:" + pause.target.id
    }
}

/// Which folders the guard is installed in.
public enum GuardTargets {
    /// The Codex folders to put the guard in: every account's paired Codex folder, plus the default
    /// `~/.codex` when it exists (a Codex started without CODEX_HOME uses it). Cleaned, no repeats (by
    /// `AccountRules.codexMatchKey`, the first spelling kept),
    /// the default first, then alphabetical. A folder that does not exist is still listed (the
    /// Settings list says so); editing it is refused later.
    public static func codexFolders(accounts: [Account], defaultHome: String, defaultExists: Bool) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        func add(_ folder: String) {
            let clean = GuardFileRules.withoutTrailingSlashes(folder.trimmingCharacters(in: .whitespacesAndNewlines))
            // Two spellings of one folder ("//", or a link to it) are one guard target: they share one hooks.json.
            guard clean.hasPrefix("/"), seen.insert(AccountRules.codexMatchKey(clean)).inserted else { return }
            result.append(clean)
        }
        let home = GuardFileRules.withoutTrailingSlashes(defaultHome)
        if defaultExists { add(home) }
        for folder in accounts.compactMap({ $0.codexHome }).sorted() { add(folder) }
        return result.sorted { a, b in
            if a == home { return true }
            if b == home { return false }
            return a < b
        }
    }
}
