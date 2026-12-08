// SameLoginRules.swift
// Layer: KeelCore / Accounts (pure rules and words).
// Two of the person's accounts signed in to the SAME Claude login: both folders then use one plan and one set of
// limits, "Open terminal as Personal" runs as Work in practice, and the Now tab shows two cards with the same numbers.
// It happens easily: the sign-in reuses the browser's claude.ai session (anthropics/claude-code#87922), so signing a
// second folder in while the browser is signed in as Work signs it in as Work again.
//
// What this decides:
//   - `groups`: which accounts share a login. The same email (case does not matter) in two or more different Claude
//     folders, UNLESS both folders name an organisation and the names differ: one email can hold a personal plan and a
//     Team seat, which are different logins with different limits. A folder whose organisation is unknown is not ruled
//     out. One account per folder (two accounts on one folder read one file, so they are one login, not a shared one).
//   - `key` and `visible`: "Keep both" (Config.keptSameLogins) hides a group the person keeps on one login on purpose.
//     The key is the folders, never the email, so no email is saved. A group that gains a folder gets a new key and
//     warns again.
//   - The words: the Now tab line, the menu bar tooltip line and the "Sign in again" confirm card.
//
// What it never does: read a token, decide on its own, or change a folder. Signing in again is the person's click,
// after a confirm card, in a terminal opened as that account (TerminalCommandRules.claudeReloginCommand).
import Foundation

public enum SameLoginRules {

    /// Groups of two or more accounts on the same Claude login, in account order. Accounts with no known email are
    /// never grouped.
    public static func groups(accounts: [Account], identities: [String: ClaudeIdentity]) -> [[Account]] {
        var order: [String] = []
        var byEmail: [String: [[Account]]] = [:]
        var seenFolders = Set<String>()
        for account in accounts {
            guard let raw = identities[account.id]?.emailAddress else { continue }
            let email = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if email.isEmpty { continue }
            let folder = ProfileDiscovery.matchKey(account.claudeDir)
            if !seenFolders.insert(folder).inserted { continue }
            if byEmail[email] == nil { order.append(email) }
            var buckets = byEmail[email] ?? []
            let org = organisation(identities[account.id])
            // The first bucket whose organisations do not rule this one out.
            if let index = buckets.firstIndex(where: { bucket in
                bucket.allSatisfy { compatible(organisation(identities[$0.id]), org) }
            }) {
                buckets[index].append(account)
            } else {
                buckets.append([account])
            }
            byEmail[email] = buckets
        }
        var result: [[Account]] = []
        for email in order {
            for bucket in byEmail[email] ?? [] where bucket.count >= 2 { result.append(bucket) }
        }
        return result
    }

    /// The group's key for "Keep both": its folders, sorted, joined with "|".
    public static func key(_ group: [Account]) -> String {
        group.map { ProfileDiscovery.matchKey($0.claudeDir) }.sorted().joined(separator: "|")
    }

    /// The groups to warn about: all but those the person keeps on purpose.
    public static func visible(_ groups: [[Account]], kept: [String]) -> [[Account]] {
        let keptSet = Set(kept)
        return groups.filter { !keptSet.contains(key($0)) }
    }

    /// The email the group shares, as one of its accounts' identities says it (for the words), or nil.
    public static func email(of group: [Account], identities: [String: ClaudeIdentity]) -> String? {
        group.lazy.compactMap { identities[$0.id]?.emailAddress }.first
    }

    // MARK: - Words

    /// "Work and Personal use the same Claude login".
    public static func title(labels: [String]) -> String {
        AccountCopyReport.join(labels) + " use the same Claude login"
    }

    /// The line under the title. Names the login and the account to sign in again.
    /// - fixLabel: the account "Sign in again" is offered for (`AccountRules.sharedLoginFixTargets`), nil when none can
    ///   be offered (Claude Code too old to keep one sign-in per folder).
    public static func message(labels: [String], email: String?, fixLabel: String?) -> String {
        let who = email.map { "Both are signed in as \($0)." } ?? "Both are signed in to one Claude account."
        let start = labels.count > 2 ? (email.map { "All are signed in as \($0)." } ?? "All are signed in to one Claude account.") : who
        guard let fix = fixLabel else {
            return start + " Update Claude Code in Settings › Accounts to sign one in again."
        }
        return start + " Sign \(fix) in again with its own account, or close this if you keep them on one login on purpose."
    }

    /// Settings, for a group kept on purpose: "Work and Personal share one Claude login on purpose."
    public static func keptLine(labels: [String]) -> String {
        AccountCopyReport.join(labels) + " share one Claude login on purpose."
    }

    /// The menu bar tooltip line: "Work and Personal: same Claude login".
    public static func tooltipLine(labels: [String]) -> String {
        AccountCopyReport.join(labels) + ": same Claude login"
    }

    /// The confirm card before "Sign in again" opens a terminal.
    public static func confirmTitle(label: String) -> String {
        "Sign \(label) in again?"
    }

    public static func confirmMessage(label: String, folder: String) -> String {
        "A terminal opens as \(label), signs \(folder) out of Claude and starts the sign-in again. Nothing in the folder "
            + "is deleted: history, settings and tools stay."
    }

    /// What the card lists before the person confirms.
    public static func confirmDetails(label: String, sharedEmail: String?) -> [String] {
        var lines: [String] = []
        if let email = sharedEmail {
            lines.append("Now signed in as \(email), like the other account.")
        }
        lines.append("Your browser decides which Claude account signs in: sign out of claude.ai there first, or use a "
            + "private window.")
        lines.append("If your login has several organisations, pick the one \(label) should use on the sign-in page.")
        return lines
    }

    public static let confirmLabel = "Open terminal"

    // MARK: - Organisation

    private static func organisation(_ identity: ClaudeIdentity?) -> String? {
        guard let name = identity?.organizationName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            return nil
        }
        return name.lowercased()
    }

    /// Two known, different organisations are different logins; an unknown one rules nothing out.
    private static func compatible(_ a: String?, _ b: String?) -> Bool {
        guard let a = a, let b = b else { return true }
        return a == b
    }
}
