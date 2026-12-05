// UsageProviders.swift
// Layer: Features.
// One list of "whose usage is this": every Claude profile with known limits, then Codex. Both the
// menu bar and the Now tab read this list, so they always agree on order, names and badges.
//
// Badges are small monograms, not logos (Keel never draws another company's logo):
//   - Claude Code: a FILLED rounded square with "C". With two or more Claude profiles the letter
//     is the profile's initial instead ("W" Work, "P" Personal), so each account is told apart.
//   - Codex:       an OUTLINED rounded square with "X".
// Filled vs outlined tells the tool apart even in the monochrome menu bar; the letter tells the
// account apart. Colour is never the only signal.
import Foundation
import KeelCore

/// A monogram badge. Drawn by MenuBarIcon (AppKit) and AgentBadgeView (SwiftUI).
struct AgentBadge: Equatable {
    enum Style: Equatable {
        case filled     // Claude Code
        case outlined   // Codex
    }
    var letter: String
    var style: Style
}

/// One tool / account with its latest limits.
struct UsageProvider: Equatable, Identifiable {
    var id: String { limits.profileDir }
    /// "Claude Code · Work" or "Codex".
    var name: String
    var badge: AgentBadge
    /// Profile colour index (Claude only).
    var colorIndex: Int?
    var limits: ProfileLimits

    /// The tighter of the two windows, 0 ... 100 (what the menu bar shows).
    func headlinePercent(now: Date) -> Int {
        let week = limits.weekly?.effectivePercent(now: now) ?? 0
        let five = limits.fiveHour?.effectivePercent(now: now) ?? 0
        return Int(max(week, five).rounded())
    }

    /// "Claude Code · Work: 5 h 86%, week 40%" for the menu bar tooltip.
    func summary(now: Date) -> String {
        var parts: [String] = []
        if let five = limits.fiveHour { parts.append("5 h \(Int(five.effectivePercent(now: now).rounded()))%") }
        if let week = limits.weekly { parts.append("week \(Int(week.effectivePercent(now: now).rounded()))%") }
        return "\(name): " + (parts.isEmpty ? "no data yet" : parts.joined(separator: ", "))
    }
}

extension AppModel {
    /// The active account's Claude profile first, then the others in profile order (Default first,
    /// then alphabetical), then Codex. The order never depends on which profile updated last.
    var usageProviders: [UsageProvider] {
        var result: [UsageProvider] = []
        // A profile's slot is its place in the profile list; folders not in the list go last,
        // alphabetically. The slot also gives the fallback badge number, so it stays put too.
        // The active account's folder goes first (slot -1), so the menu bar badge you see first is the
        // account new terminals use. Only the sort order changes; badge letters use the stable slot.
        let activeDir = config.activeAccount?.claudeDir
        func stableSlot(_ dir: String) -> Int { profiles.firstIndex { $0.dir == dir } ?? Int.max }
        func slot(_ dir: String) -> Int { dir == activeDir ? -1 : stableSlot(dir) }
        func stableOrder(_ a: ProfileLimits, _ b: ProfileLimits) -> Bool {
            let slotA = stableSlot(a.profileDir)
            let slotB = stableSlot(b.profileDir)
            if slotA != slotB { return slotA < slotB }
            return a.profileDir < b.profileDir
        }
        let ordered = claudeLimits.sorted { a, b in
            let slotA = slot(a.profileDir)
            let slotB = slot(b.profileDir)
            if slotA != slotB { return slotA < slotB }
            return a.profileDir < b.profileDir
        }
        // The account that owns the folder names it (Settings > Accounts is where the name is
        // edited); a folder with no account falls back to the profile's label.
        func account(for limits: ProfileLimits) -> Account? {
            AccountRules.account(forClaudeDir: limits.profileDir, accounts: config.accounts,
                                 defaultClaudeDir: paths.defaultClaudeDir)
        }
        func label(for limits: ProfileLimits) -> String {
            let profile = profiles.first { $0.dir == limits.profileDir }
            return account(for: limits)?.label ?? profile?.label
                ?? ProfileDiscovery.defaultLabel(forDir: limits.profileDir, home: paths.home)
        }

        // Badge letters are handed out in the STABLE order, not the display order, so switching the
        // active account never swaps the letters of two accounts that start with the same initial.
        let stableEntries = claudeLimits.sorted(by: stableOrder).map { limits -> (dir: String, label: String, profileIndex: Int?) in
            (dir: limits.profileDir, label: label(for: limits),
             profileIndex: profiles.firstIndex { $0.dir == limits.profileDir })
        }
        let letters = AccountRules.badgeLetters(stable: stableEntries, profileCount: profiles.count)

        for limits in ordered {
            let profile = profiles.first { $0.dir == limits.profileDir }
            result.append(UsageProvider(name: "Claude \u{00B7} \(label(for: limits))",
                                        badge: AgentBadge(letter: letters[limits.profileDir] ?? "C", style: .filled),
                                        colorIndex: account(for: limits)?.colorIndex ?? profile?.colorIndex,
                                        limits: limits))
        }
        if let codex = codexLimits {
            result.append(UsageProvider(name: codexName(for: codex), badge: AgentBadge(letter: "X", style: .outlined),
                                        colorIndex: nil, limits: codex))
        }
        return result
    }

    /// "Codex", or "Codex · Work" when the numbers come from a running session's folder that is not
    /// the active account's (so the row never looks like the active account's usage).
    private func codexName(for limits: ProfileLimits) -> String {
        let activeHome = ProfileDiscovery.normalize(config.activeAccount?.codexHome ?? paths.defaultCodexDir)
        let shown = ProfileDiscovery.normalize(limits.profileDir)
        guard shown != activeHome, let label = codexAccountLabel(forFolder: shown) else { return "Codex" }
        return "Codex · \(label)"
    }

    // MARK: - Naming an account (shared by resets, the usage history and credits)

    /// The folder every usage feature keys a Claude profile by (reset snapshots, the usage history, the credits book):
    /// cleaned, and the default folder for an empty one.
    func claudeAccountFolder(_ dir: String) -> String {
        SpendInputBuilder.claudeFolder(dir, defaultDir: paths.defaultClaudeDir)
    }

    /// The name of a Claude folder's account ("Work"): the account's label (edited in Settings > Accounts), else the
    /// profile's, else the folder's default label. `folder` is cleaned (`claudeAccountFolder`).
    func claudeAccountLabel(forFolder folder: String) -> String {
        let account = AccountRules.account(forClaudeDir: folder, accounts: config.accounts,
                                           defaultClaudeDir: paths.defaultClaudeDir)
        let profile = profiles.first { ProfileDiscovery.normalize($0.dir) == folder }
        return account?.label ?? profile?.label ?? ProfileDiscovery.defaultLabel(forDir: folder, home: paths.home)
    }

    /// The name of a Codex folder's account ("Work"), or nil with a single account (nothing to tell apart) or when no
    /// account owns the folder.
    func codexAccountLabel(forFolder folder: String) -> String? {
        guard config.accounts.count > 1 else { return nil }
        return AccountRules.account(forCodexHome: folder, accounts: config.accounts,
                                    defaultCodexHome: paths.defaultCodexDir)?.label
    }
}
