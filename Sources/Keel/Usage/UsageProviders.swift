// UsageProviders.swift
// Layer: Features.
// One list of "whose usage is this": every Claude profile with known limits, then Codex. Both the
// menu bar and the Now tab read this list, so they always agree on order, names and badges.
//
// Badges are small monograms, not logos (Keel never draws another company's logo):
//   - Claude Code: a FILLED rounded square with "C". With two or more accounts the letter is the
//     account's initial instead ("W" Work, "P" Personal), so each account is told apart.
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
    /// "Claude · Work" or "Codex"; just "Claude" for the only account (`AppModel.claudeName(forFolder:)`).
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

    /// "Claude · Work: 5-hour 86%, week 40%" for the menu bar tooltip (the card's words: "5-hour", never "5 h", which
    /// VoiceOver reads as "five h").
    func summary(now: Date) -> String {
        var parts: [String] = []
        if let five = limits.fiveHour { parts.append("5-hour \(Int(five.effectivePercent(now: now).rounded()))%") }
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
        // A "Same as" folder's numbers are its account's (Config.linkedFolders): no badge of its own; the newer of the two
        // readings counts, named as that account. A folder no account uses (removed, ignored) shows only while a
        // Claude Code session runs in it (`LimitMerge.shownClaudeReadings`).
        let linked = linkedFolderTargets()
        // An ignored folder is no account's: its sessions are listed under Other sessions and it never gets a badge
        // or a card (fresh-8 D), even while a session runs in it.
        let runningDirs = sessions.filter { $0.kind == .claudeCode }.map { session -> String in
            let dir = session.configDir ?? ""
            return dir.isEmpty ? paths.defaultClaudeDir : dir
        }.filter { folderRole($0) != .ignored }
        let shownLimits = LimitMerge.shownClaudeReadings(claudeLimits, linked: linked,
                                                         accountDirs: config.accounts.map { $0.claudeDir },
                                                         runningDirs: runningDirs)
        func stableSlot(_ dir: String) -> Int { profiles.firstIndex { $0.dir == dir } ?? Int.max }
        func slot(_ dir: String) -> Int {
            if dir == activeDir { return -1 }
            if let target = linked[ProfileDiscovery.normalize(dir)], let active = activeDir,
               target == ProfileDiscovery.normalize(active) { return -1 }
            return stableSlot(dir)
        }
        func stableOrder(_ a: ProfileLimits, _ b: ProfileLimits) -> Bool {
            let slotA = stableSlot(a.profileDir)
            let slotB = stableSlot(b.profileDir)
            if slotA != slotB { return slotA < slotB }
            return a.profileDir < b.profileDir
        }
        let ordered = shownLimits.sorted { a, b in
            let slotA = slot(a.profileDir)
            let slotB = slot(b.profileDir)
            if slotA != slotB { return slotA < slotB }
            return a.profileDir < b.profileDir
        }

        // Badge letters tell accounts apart, so they are initials only while there is something to tell apart (two or
        // more accounts, `showsAccountUI`); with one account every Claude badge is "C". They are handed out in the
        // STABLE order, not the display order, so switching the active account never swaps the letters of two
        // accounts that start with the same initial.
        var letters: [String: String] = [:]
        if showsAccountUI {
            let stableEntries = shownLimits.sorted(by: stableOrder).map { limits -> (dir: String, label: String, profileIndex: Int?) in
                (dir: limits.profileDir, label: folderDisplayName(limits.profileDir),
                 profileIndex: profiles.firstIndex { $0.dir == limits.profileDir })
            }
            letters = AccountRules.badgeLetters(stable: stableEntries, profileCount: profiles.count)
        }

        for limits in ordered {
            // The account that owns the folder (its own or "part of") names and colours it; no colour with one account.
            let owner = owningAccount(ofClaudeFolder: limits.profileDir)
            result.append(UsageProvider(name: claudeName(forFolder: limits.profileDir),
                                        badge: AgentBadge(letter: letters[limits.profileDir] ?? "C", style: .filled),
                                        colorIndex: showsAccountUI ? owner?.colorIndex : nil,
                                        limits: limits))
        }
        // Codex: the active account's own folder first (`activeCodexProvider`, only there while the tick read another
        // folder), then the folder the tick read (`codexLimits`). Each is its own outlined provider, so the Now tab makes
        // one card per folder and the menu bar's first Codex badge is the active account's.
        if let own = activeCodexProvider { result.append(own) }
        if let codex = codexLimits,
           activeCodexProvider.map({ AccountRules.codexMatchKey($0.limits.profileDir) })
               != AccountRules.codexMatchKey(codex.profileDir) {
            result.append(UsageProvider(name: codexName(for: codex), badge: AgentBadge(letter: "X", style: .outlined),
                                        colorIndex: nil, limits: codex))
        }
        return result
    }

    /// The ACTIVE account's own Codex numbers, as a provider, while the tick read another Codex folder.
    ///
    /// Why: the tick reads the folder a running Codex session uses (`codexLimits`), which can be another account's (or a
    /// CODEX_HOME no account owns). With two or more accounts the tick then also reads the active account's own folder
    /// (`activeCodexLimits`), so its numbers do not vanish while Codex runs elsewhere.
    ///
    /// For the Now tab: this is the provider of the active account's Codex card. Its `limits.profileDir` is the active
    /// account's Codex folder as Keel stores it (`AccountRules.codexFolder(of:defaultCodexHome:)`, cleaned), so
    /// `NowGrouping.codexCardId(home: provider.limits.profileDir)` is that card's id. Its name is "Codex" (the active
    /// account's own). nil with one account, when the tick already read the active folder (`codexLimits` is then the
    /// active account's, under its plain "Codex" name), when that folder has no numbers yet, or when the active account
    /// has no Codex sign-in of its own (it shares another account's folder: `AccountRules.codexSharedWith`).
    /// `usageProviders` lists it before the provider of `codexLimits`, never twice for one folder.
    var activeCodexProvider: UsageProvider? {
        guard let own = activeCodexLimits else { return nil }
        return UsageProvider(name: codexName(for: own), badge: AgentBadge(letter: "X", style: .outlined),
                             colorIndex: nil, limits: own)
    }

    /// Whose Codex numbers these are. "Codex" with one account (`showsAccountUI`), and for the active account's own
    /// folder. With two or more accounts, any other folder says whose sign-in it holds (`AccountRules.codexOwner`: an
    /// account with no Codex folder of its own uses ~/.codex, which is the default account's): "Codex · Work", or the
    /// folder for a CODEX_HOME no account owns ("Codex · ~/.codex-lab"). So the row never looks like the active
    /// account's usage when it is not.
    private func codexName(for limits: ProfileLimits) -> String {
        guard showsAccountUI else { return "Codex" }
        let folder = ProfileDiscovery.normalize(limits.profileDir)
        guard let owner = AccountRules.codexOwner(ofFolder: folder, accounts: config.accounts,
                                                  defaultCodexHome: paths.defaultCodexDir) else {
            return "Codex · " + accountDisplayPath(folder)
        }
        return owner.id == config.activeAccount?.id ? "Codex" : "Codex · \(AccountText.displayName(owner))"
    }

    // MARK: - Naming an account (one rule for the menu bar, the Now tab, resets, the usage history and credits)

    /// The folder every usage feature keys a Claude profile by (reset snapshots, the usage history, the credits book):
    /// cleaned, and the default folder for an empty one.
    func claudeAccountFolder(_ dir: String) -> String {
        SpendInputBuilder.claudeFolder(dir, defaultDir: paths.defaultClaudeDir)
    }

    /// The account name worth saying for a Claude folder (`NoticeNames.accountName`, the one rule): nil for a folder of
    /// the only account, the account's name with two or more, the folder's own name for a folder no account owns.
    func claudeAccountName(forFolder dir: String) -> String? {
        NoticeNames.accountName(owner: owningAccount(ofClaudeFolder: dir), showsAccountUI: showsAccountUI,
                                folderName: { self.folderDisplayName(dir) })
    }

    /// "Claude · Work", or "Claude" for a folder of the only account: what a card, a badge's tooltip line and a chart
    /// are called.
    func claudeName(forFolder dir: String) -> String {
        NoticeNames.account(provider: "Claude", name: claudeAccountName(forFolder: dir))
    }

    /// The account name worth saying for a session (the one rule): its Claude folder's or its Codex folder's; nil for
    /// another kind of agent, or when nothing needs telling apart (one account).
    func accountName(of session: AgentSession) -> String? {
        switch session.kind {
        case .claudeCode:
            return claudeAccountName(forFolder: session.configDir ?? "")
        case .codex:
            let home = session.codexHome ?? ""
            return codexAccountLabel(forFolder: ProfileDiscovery.normalize(home.isEmpty ? paths.defaultCodexDir : home))
        default:
            return nil
        }
    }

    /// The name of a Codex folder's account ("Work"), or nil with a single account (nothing to tell apart) or when no
    /// account owns the folder.
    func codexAccountLabel(forFolder folder: String) -> String? {
        guard showsAccountUI else { return nil }
        return AccountRules.account(forCodexHome: folder, accounts: config.accounts,
                                    defaultCodexHome: paths.defaultCodexDir).map { AccountText.displayName($0) }
    }
}
