// NowViewModel.swift
// Layer: Features (view model for the "Now" tab).
// Turns raw state from AppModel into display-ready values: the lines that say Keel may not be able to tell the person
// (notifications off, a folder where Keel can't see "needs you", a missing question entry), "Waiting for you" (every
// session that needs the person, from every account, with its account named once there are two; owner's decision 4),
// one card per account (meters, limit controls, daily usage, its working and idle sessions and a count of the ones
// waiting above), other sessions, and the "Worth a look" lines.
// Names follow the one rule (`NoticeNames.accountName` through AppModel.claudeAccountName): with one account no
// account name, no colour dot and no "Your accounts" (owner's decision 2).
// All text formatting happens here so the SwiftUI views stay dumb.
import Foundation
import Combine
import KeelCore

final class NowViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    /// The one-time "Help improve Keel?" card (opt-in usage stats). NowView draws it from this.
    let analytics: AnalyticsViewModel

    init(app: AppModel) {
        self.app = app
        self.analytics = AnalyticsViewModel(app: app)
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    // MARK: - Subtitle

    /// The one plain line under the top of the tab.
    var subtitle: String { PanelTab.now.subtitle ?? "" }

    // MARK: - Accounts (limits, controls, daily usage and sessions of each account)

    /// One account card before its rows are built.
    private struct CardShell {
        var id: String
        var isCodex: Bool
        var name: String
        var badge: AgentBadge
        var colorIndex: Int?
        var limits: ProfileLimits?
        var provider: UsageProvider?
        /// A Claude folder whose "Show limits and status" is off: no numbers can come until it is turned on.
        var needsConnect: Bool
        /// The Claude folder of the card; nil for Codex.
        var dir: String? = nil
    }

    /// Everything under "Your accounts" and "Other sessions": one card per Claude account and per Codex home
    /// (limits, the two controls, daily usage, the account's own sessions) and the sessions that belong to no
    /// account. Cards come from `usageProviders` (same order as the menu bar), then Claude folders that have an
    /// account or a running session but no numbers yet, then Codex homes that have a running session.
    var accounts: NowAccountsModel {
        let now = Date()
        let settings = app.config.sessionLimits
        let sessions = orderedSessions
        // A folder counted as part of an account is that account in the usage history (the same map AppModel's chart
        // models use, so a card always finds its chart by key). Nothing else maps: every account is its own card.
        let partOfFolders = app.usagePartOfFolders()
        // Which account each card belongs to (Codex cards are named by it, and the per-account view folds by it).
        let accountKeys = Self.accountCardKeys(app.config.accounts, shared: partOfFolders,
                                               defaultCodexHome: app.paths.defaultCodexDir)
        // "Same as <account>" folders (Config.linkedFolders) have no card of their own: their sessions are listed on
        // the card of the account they count as.
        let linked = app.linkedFolderTargets()
        let shells = cardShells(sessions: sessions, keys: accountKeys, linked: linked)
        let grouped = Self.groupSessions(sessions, cardIds: Set(shells.map { $0.id }), linked: linked,
                                         defaultClaudeDir: app.paths.defaultClaudeDir,
                                         defaultCodexHome: app.paths.defaultCodexDir)
        let byPid = Dictionary(sessions.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        // Every session that needs the person is in "Waiting for you" at the top, whatever its account; a card keeps
        // only a count of them (decision 4), so nothing that needs an answer sits below the fold or behind a fold.
        let waiting = app.waitingSessions
        let waitingPids = Set(waiting.map { $0.pid })
        func rows(_ pids: [Int32], showTool: Bool) -> [SessionRowModel] {
            pids.filter { !waitingPids.contains($0) }.compactMap { byPid[$0] }
                .map { row(for: $0, showTool: showTool, now: now, settings: settings) }
        }
        func waitingCount(_ pids: [Int32]) -> Int { pids.filter { waitingPids.contains($0) }.count }
        func split(_ all: [SessionRowModel]) -> (active: [SessionRowModel], idle: [SessionRowModel]) {
            (all.filter { $0.dot == .needsYou } + all.filter { $0.dot == .working }, all.filter { $0.dot == .idle })
        }

        let charts = shells.isEmpty ? [] : app.usageChartModels
        let pauses = app.limitPauses

        var cards: [AccountCardModel] = []
        // The tools (false = Claude, true = Codex) whose card already carries the shared limit controls.
        var controlsShown = Set<Bool>()
        for shell in shells {
            let pids = grouped.byCard[shell.id] ?? []
            let parts = split(rows(pids, showTool: false))
            let pause = pauses.first { $0.target.id == shell.id }
            let meters = shell.limits.map { Self.meters(limits: $0, pause: pause, settings: settings, now: now) } ?? []
            var staleNote: String? = nil
            if let limits = shell.limits, now.timeIntervalSince(limits.asOf) > 600 {
                staleNote = "As of \(Fmt.relative(from: limits.asOf, now: now))"
            }
            let offersTurnOn = !shell.isCodex && meters.isEmpty && shell.needsConnect
            var hint: String? = nil
            var hintDetail: String? = nil
            var turnOnTitle: String? = nil
            // Keel's status line does not reach Keel for this folder (Now/AppModel+StatusLineCheck.swift): say why and
            // what to do, also under old numbers, instead of waiting for "the next reply" for ever. A folder that is
            // part of the account counts too (it has no card of its own; fresh-3 L1): the hint then names that folder.
            var problemDir = shell.dir
            var problem = shell.dir.flatMap { app.statusLineProblem(forClaudeDir: $0) }
            if problem == nil, let dir = shell.dir, let owner = app.owningAccount(ofClaudeFolder: dir) {
                for part in app.claudeFolders(of: owner) {
                    if let found = app.statusLineProblem(forClaudeDir: part) {
                        problem = found
                        problemDir = part
                        break
                    }
                }
            }
            // Numbers can show without Keel's status line (the usage Claude Code saves itself, e.g. from the VS Code
            // extension). Then the card still warns, in words that fit numbers on screen: they can be behind.
            var behindWarning = false
            if let problem = problem, meters.isEmpty || staleNote != nil {
                hint = StatusLineText.hint(problem)
                hintDetail = StatusLineText.fix(problem)
                if problem.keelCanFix { turnOnTitle = StatusLineText.turnOnAgain }
            } else if let problem = problem, problem == .scriptMissing || problem == .lostFromSettings(replaced: true)
                        || problem == .lostFromSettings(replaced: false) {
                // The status line runs nowhere for this account. (A project file or one silent session leaves the
                // other sessions' numbers coming, so those stay quiet while the numbers are fresh, as before.)
                hint = StatusLineText.behindStatusLineProblem
                hintDetail = StatusLineText.fix(problem)
                if problem.keelCanFix { turnOnTitle = StatusLineText.turnOnAgain }
            } else if !shell.isCodex && !meters.isEmpty && shell.needsConnect {
                hint = StatusLineText.behindStatusLineOff(account: shell.dir.flatMap { app.claudeAccountName(forFolder: $0) })
                hintDetail = StatusLineText.behindStatusLineOffFix
                turnOnTitle = turnOnLabel
                behindWarning = true
            } else if !shell.isCodex && meters.isEmpty {
                if shell.needsConnect {
                    // This account's own usage is not on: say so, with its name, and offer Turn on for its folder.
                    // Never another account's numbers in its place (DECISIONS: "Data per account only").
                    hint = StatusLineText.usageOff(account: shell.dir.flatMap { app.claudeAccountName(forFolder: $0) })
                    turnOnTitle = turnOnLabel
                } else {
                    hint = "Limits appear after Claude's next reply in a terminal, or when you open Account & usage in the Claude Code extension."
                }
            }
            // An account Keel knows is not signed in says so at the top of its card, instead of the hint: no usage can
            // arrive before a sign-in (SignInText.cardLines). Without numbers it shows no controls and no chart either.
            let signIn = signInLine(for: shell, keys: accountKeys)
            let lines = SignInText.cardLines(signIn: signIn?.text, hint: hint)
            if lines.hint == nil {
                hint = nil
                hintDetail = nil
                turnOnTitle = nil
            }
            let waitsForSignIn = signIn != nil && meters.isEmpty
            let showsControls = !offersTurnOn && !waitsForSignIn && controlsShown.insert(shell.isCodex).inserted
            let usageKey = NowGrouping.usageKey(cardId: shell.id, shared: partOfFolders)
            let card = AccountCardModel(
                id: shell.id, isCodex: shell.isCodex, name: shell.name,
                usageKey: usageKey,
                badge: shell.badge, colorIndex: shell.colorIndex,
                meters: meters, staleNote: staleNote,
                resetNote: shell.provider.flatMap { app.limitResetNote(for: $0, now: now) },
                hint: hint, offersTurnOn: offersTurnOn,
                claudeDir: problem != nil && hint != nil ? problemDir : shell.dir, turnOnTitle: turnOnTitle,
                hintIsWarning: (problem != nil || behindWarning) && hint != nil,
                hintDetail: hintDetail, hintDetailOpen: app.panelUI.nowOpen.contains("fix:" + shell.id),
                signIn: signIn,
                pauseId: pause?.id,
                pauseNote: pause.map { Self.pauseNote($0, now: now) },
                showsControls: showsControls,
                pauseLabel: NowGrouping.pauseLabel(settings),
                pauseEntries: NowGrouping.pauseEntries(settings),
                budgetLabel: NowGrouping.budgetLabel(settings, codex: shell.isCodex),
                budgetEntries: NowGrouping.budgetEntries(settings, codex: shell.isCodex),
                // Keel's own pause wins: its note under the header already says why the account is stopped.
                plan: pause == nil ? Self.planLine(app.planStates[usageKey], now: now, calendar: .current) : nil,
                usage: Self.chart(key: usageKey, name: shell.name, in: charts),
                showsUsage: !offersTurnOn && !waitsForSignIn,
                usageExpanded: app.panelUI.nowOpen.contains("usage:" + shell.id),
                activeRows: parts.active, idleRows: parts.idle,
                idleOpen: app.panelUI.nowOpen.contains("idle:" + shell.id),
                idleTitle: "\(parts.idle.count) idle",
                waitingCount: waitingCount(pids))
            // One card per account, even when two accounts seem signed in to one login: each shows its own numbers
            // (or says its usage is not on). Settings warns about the shared login.
            cards.append(card)
        }

        // With two or more accounts the tab shows the account in use (its Claude card, which holds the folders counted
        // as part of it, and the card of the Codex folder it owns) and the cards that must stay in reach; every other
        // card becomes one line (`foldOtherAccounts`).
        var otherAccounts: [String] = []
        if app.showsAccountUI, let active = app.activeAccount {
            let claudeKey = NowGrouping.usageKey(cardId: NowGrouping.claudeCardId(dir: active.claudeDir),
                                                 shared: partOfFolders)
            // The Codex folder the account in use uses (its own, or ~/.codex it shares): its card is shown in full
            // even when another account owns that sign-in (ux-2 #6: its sessions are this account's).
            let codexKey = AccountRules.codexMatchKey(AccountRules.codexFolder(of: active,
                                                                               defaultCodexHome: app.paths.defaultCodexDir))
            if let folded = Self.foldOtherAccounts(cards, claudeKey: claudeKey, activeAccountId: active.id,
                                                   keys: accountKeys, activeCodexKey: codexKey) {
                cards = folded.cards
                otherAccounts = folded.otherAccounts
            }
        }

        let other = split(rows(grouped.other, showTool: true))
        // Editor chats left behind are not session rows: one folded line per editor (`leftBehindLines`).
        let leftBehind = leftBehindLines
        return NowAccountsModel(cards: cards, otherActive: other.active, otherIdle: other.idle,
                                otherIdleOpen: app.panelUI.nowOpen.contains("idle:other"),
                                otherIdleTitle: "\(other.idle.count) idle",
                                summary: sessionSummary, hasSessions: !sessions.isEmpty || !leftBehind.isEmpty,
                                otherAccounts: otherAccounts,
                                waiting: waitingRows(waiting, now: now, settings: settings),
                                heading: app.showsAccountUI ? "Your accounts" : "Limits and sessions",
                                leftBehind: leftBehind)
    }

    /// One folded line per editor that left chats behind ("49 chats left behind by Cursor · 9.8 GB"), with Review: the
    /// Memory tab at "Left running by agents", where they can be stopped. Nothing is stopped from here.
    var leftBehindLines: [NowLeftBehindLineModel] {
        LeftBehindRules.groups(app.leftBehind).map { group in
            NowLeftBehindLineModel(id: group.id, text: LeftBehindText.nowLine(group),
                                   help: LeftBehindText.groupSubtitle(group), button: "Review")
        }
    }

    /// "Review" on a left-behind line: the Memory tab at "Left running by agents".
    func reviewLeftBehind() {
        app.showMemorySection("leftovers")
    }

    /// The session rows of "Waiting for you": every session that needs the person, oldest first, each naming its tool
    /// and (with two or more accounts) its account, since there is no card around it. A session whose permission
    /// request is already a row of the block (Allow, Deny) is not listed twice.
    private func waitingRows(_ waiting: [AgentSession], now: Date, settings: SessionLimitSettings) -> [SessionRowModel] {
        waiting.filter { session in
            !(session.status.isNeedsYou && !session.asksQuestion && app.askPending(forSessionPid: session.pid) != nil)
        }.map { session in
            row(for: session, showTool: true, account: app.accountName(of: session), now: now, settings: settings)
        }
    }

    /// "1 needs you, above" / "2 need you, above": what a card says about its sessions in "Waiting for you".
    static func waitingNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return "\(count) \(count == 1 ? "needs" : "need") you, above"
    }

    /// The sessions sorted into the cards (`NowGrouping.group`), with the sessions of a "Same as" folder (`linked`:
    /// folder -> the Claude folder of the account it counts as) moved to that account's card, or to "Other sessions"
    /// when the account has no card.
    static func groupSessions(_ sessions: [AgentSession], cardIds: Set<String>, linked: [String: String],
                              defaultClaudeDir: String, defaultCodexHome: String) -> NowGrouping.Grouped {
        let linkedIds = Set(linked.keys.map { NowGrouping.claudeCardId(dir: $0) })
        var grouped = NowGrouping.group(sessions: sessions, cardIds: cardIds.union(linkedIds),
                                        defaultClaudeDir: defaultClaudeDir, defaultCodexHome: defaultCodexHome)
        for (folder, target) in linked {
            let from = NowGrouping.claudeCardId(dir: folder)
            // A folder that has a card of its own (it became an account) keeps its sessions.
            guard !cardIds.contains(from), let pids = grouped.byCard.removeValue(forKey: from) else { continue }
            let to = NowGrouping.claudeCardId(dir: target)
            if cardIds.contains(to) { grouped.byCard[to, default: []] += pids } else { grouped.other += pids }
        }
        return grouped
    }

    /// Which account each card belongs to. Claude: by usage key (a folder that is part of an account has the
    /// account's). Codex: by folder
    /// (`AccountRules.codexMatchKey`, so a link to a folder is that folder, as Codex sees it); an account without a
    /// Codex folder of its own uses `defaultCodexHome`, and a folder two accounts use belongs to the default account
    /// first, then the first in the list (the owner `AccountRules.codexOwner` and `codexSharedWith` name, so Settings,
    /// the menu bar and the Now tab agree whose Codex sign-in it is).
    struct AccountCardKeys: Equatable {
        var claude: [String: Account] = [:]
        var codex: [String: Account] = [:]

        /// The account a card belongs to; nil for a folder no Keel account uses.
        func owner(of card: AccountCardModel) -> Account? {
            card.isCodex ? codex[NowViewModel.codexFolderKey(cardId: card.id)] : claude[card.usageKey]
        }
    }

    static func accountCardKeys(_ accounts: [Account], shared: [String: String],
                                defaultCodexHome: String) -> AccountCardKeys {
        var keys = AccountCardKeys()
        for account in accounts.filter({ $0.isDefault }) + accounts.filter({ !$0.isDefault }) {
            let claude = NowGrouping.usageKey(cardId: NowGrouping.claudeCardId(dir: account.claudeDir), shared: shared)
            if keys.claude[claude] == nil { keys.claude[claude] = account }
            let codex = AccountRules.codexMatchKey(AccountRules.codexFolder(of: account, defaultCodexHome: defaultCodexHome))
            if keys.codex[codex] == nil { keys.codex[codex] = account }
        }
        return keys
    }

    /// The folder of a Codex card ("codex:/Users/me/.codex-work"), as a match key.
    static func codexFolderKey(cardId: String) -> String {
        let prefix = "codex:"
        let folder = cardId.hasPrefix(prefix) ? String(cardId.dropFirst(prefix.count)) : cardId
        return AccountRules.codexMatchKey(folder)
    }

    /// The name of a Codex card. With one account "Codex" (`fallback`, the provider's name); with two or more always
    /// whose sign-in it is: "Codex \u{00B7} Default", or the folder for one no account uses ("Codex \u{00B7} ~/.codex-lab").
    static func codexCardName(home: String, fallback: String, accountCount: Int, keys: AccountCardKeys,
                              displayPath: (String) -> String) -> String {
        guard accountCount > 1 else { return fallback }
        if let owner = keys.codex[AccountRules.codexMatchKey(home)] {
            return "Codex \u{00B7} \(AccountText.displayName(owner))"
        }
        return "Codex \u{00B7} " + displayPath(home)
    }

    /// True for a card of the account in use: its Claude card (by usage key, so a folder that is part of it counts) and
    /// the card of the Codex folder it owns, or uses (`activeCodexKey`: an account without a Codex sign-in of its own
    /// uses ~/.codex, so its Codex sessions are there, even though that sign-in is another account's).
    static func isActiveAccountCard(_ card: AccountCardModel, claudeKey: String, activeAccountId: String,
                                    keys: AccountCardKeys, activeCodexKey: String? = nil) -> Bool {
        guard card.isCodex else { return card.usageKey == claudeKey }
        if let key = activeCodexKey, codexFolderKey(cardId: card.id) == key { return true }
        return keys.owner(of: card)?.id == activeAccountId
    }

    /// With two or more accounts, whether a card of another account stays drawn in full instead of becoming one line
    /// under "Other accounts": a card whose folder no Keel account uses (the account pill cannot switch to it). A
    /// session that needs the person is never behind a fold: it is in "Waiting for you" at the top.
    static func staysInFull(_ card: AccountCardModel, keys: AccountCardKeys) -> Bool {
        keys.owner(of: card) == nil
    }

    /// The per-account view: the cards of the account in use first, then the other cards that stay in full
    /// (`staysInFull`), in their order; every other card as one line (`otherAccountLine`). When the account in use
    /// lists no session but a folded account runs one, its first card says where ("Your sessions are running in
    /// Work..."). The shared limit controls ride on the first card of each tool that is shown. nil when the account in
    /// use has no card at all: then every card stays as it is.
    static func foldOtherAccounts(_ cards: [AccountCardModel], claudeKey: String, activeAccountId: String,
                                  keys: AccountCardKeys, activeCodexKey: String? = nil)
        -> (cards: [AccountCardModel], otherAccounts: [String])? {
        func isMine(_ card: AccountCardModel) -> Bool {
            isActiveAccountCard(card, claudeKey: claudeKey, activeAccountId: activeAccountId, keys: keys,
                                activeCodexKey: activeCodexKey)
        }
        let mine = cards.filter { isMine($0) }
        guard !mine.isEmpty else { return nil }
        let others = cards.filter { !isMine($0) }
        let shown = others.filter { staysInFull($0, keys: keys) }
        let folded = others.filter { !staysInFull($0, keys: keys) }
        var result = mine + shown
        if let busy = busyAccountLabel(mine: mine, folded: folded, keys: keys), let first = result.indices.first {
            result[first].sessionsElsewhere = sessionsElsewhereLine(account: busy)
        }
        var toolsWithControls = Set<Bool>()
        for index in result.indices {
            result[index].showsControls = !result[index].offersTurnOn && !result[index].waitsForSignIn
                && toolsWithControls.insert(result[index].isCodex).inserted
        }
        return (cards: result, otherAccounts: folded.map { otherAccountLine($0) })
    }

    /// The account whose sessions run while the account in use has none (its cards list no session at all), taken
    /// from the first folded card with a running session; nil otherwise.
    static func busyAccountLabel(mine: [AccountCardModel], folded: [AccountCardModel],
                                 keys: AccountCardKeys) -> String? {
        guard mine.allSatisfy({ $0.activeRows.isEmpty && $0.idleRows.isEmpty && $0.waitingCount == 0 }) else { return nil }
        for card in folded where !card.activeRows.isEmpty || card.waitingCount > 0 {
            if let owner = keys.owner(of: card) { return AccountText.displayName(owner) }
        }
        return nil
    }

    /// "Your sessions are running in Work. Switch to Work to see them here."
    static func sessionsElsewhereLine(account: String) -> String {
        "Your sessions are running in \(account). Switch to \(account) to see them here."
    }

    /// One line for an account that is not in use: its name, what needs you or works there, and its fuller limit.
    /// "Claude \u{00B7} Work \u{00B7} 1 needs you \u{00B7} 2 working \u{00B7} 5-hour 45%"
    static func otherAccountLine(_ card: AccountCardModel) -> String {
        var parts = [card.name]
        let needsYou = card.waitingCount
        let working = card.activeRows.filter { $0.dot == .working }.count
        if needsYou > 0 { parts.append("\(needsYou) \(needsYou == 1 ? "needs" : "need") you") }
        if working > 0 { parts.append("\(working) working") }
        if needsYou == 0 && working == 0 && !card.idleRows.isEmpty { parts.append("\(card.idleRows.count) idle") }
        if let top = card.meters.max(by: { $0.fraction < $1.fraction }) {
            parts.append("\(top.window) \(top.percentText)")
        } else if card.offersTurnOn && card.signIn == nil {
            // Its usage is not on: said here too, so it is plain without switching to it (an upgrade from 1.0.0).
            parts.append(StatusLineText.usageOffShort)
        }
        // Not signed in wins over "usage not on" (no usage can come before a sign-in) and ends the line.
        if card.signIn != nil { parts.append(SignInText.foldedShort) }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// - linked: "Same as" folders -> the Claude folder of the account they count as (`AppModel.linkedFolderTargets`).
    ///   Such a folder never gets a card of its own; its numbers or its session stand in for that account's card.
    private func cardShells(sessions: [AgentSession], keys: AccountCardKeys,
                            linked: [String: String] = [:]) -> [CardShell] {
        var shells: [CardShell] = []
        var seen = Set<String>()
        func add(_ shell: CardShell) {
            if seen.insert(shell.id).inserted { shells.append(shell) }
        }
        let accounts = app.config.accounts
        let defaultClaude = app.paths.defaultClaudeDir
        let defaultCodex = app.paths.defaultCodexDir
        func profile(forDir dir: String) -> ClaudeProfile? {
            let wanted = ProfileDiscovery.normalize(dir)
            return app.profiles.first { ProfileDiscovery.normalize($0.dir) == wanted }
        }
        // One account: no account names, letters or colours on the cards (decision 2), as in the menu bar.
        let showsAccounts = app.showsAccountUI
        // With two or more accounts a Codex card always names whose sign-in it is (`codexCardName`).
        func codexName(home: String, fallback: String) -> String {
            Self.codexCardName(home: home, fallback: fallback, accountCount: showsAccounts ? accounts.count : 1,
                               keys: keys, displayPath: { self.app.accountDisplayPath($0) })
        }
        func initial(_ label: String) -> String {
            guard showsAccounts else { return "C" }
            let letter = label.first.map { String($0).uppercased() } ?? "C"
            return letter == "X" ? "C" : letter
        }
        func claudeShell(dir: String, provider: UsageProvider?) -> CardShell {
            // The account's name (its own folder or one that is part of it), else the folder's own.
            let name = app.folderDisplayName(dir)
            return CardShell(
                id: NowGrouping.claudeCardId(dir: dir), isCodex: false,
                name: provider?.name ?? app.claudeName(forFolder: dir),
                badge: provider?.badge ?? AgentBadge(letter: initial(name), style: .filled),
                colorIndex: provider?.colorIndex
                    ?? (showsAccounts ? app.owningAccount(ofClaudeFolder: dir)?.colorIndex : nil),
                limits: provider?.limits, provider: provider,
                needsConnect: profile(forDir: dir).map { !$0.isConnected } ?? false, dir: dir)
        }

        let providers = app.usageProviders
        for provider in providers where provider.badge.style == .filled {
            let dir = provider.limits.profileDir
            add(claudeShell(dir: linked[ProfileDiscovery.normalize(dir)] ?? dir, provider: provider))
        }
        let sessionCards = Set(sessions.compactMap {
            NowGrouping.cardId(for: $0, defaultClaudeDir: defaultClaude, defaultCodexHome: defaultCodex)
        })
        // A folder the person chose to Ignore gets no card and no "Turn on": its sessions are under Other sessions.
        let folders = app.profiles.filter { app.folderRole($0.dir) != .ignored }
        for found in folders {
            let hasSession = sessionCards.contains(NowGrouping.claudeCardId(dir: found.dir))
            if let target = linked[ProfileDiscovery.normalize(found.dir)] {
                if hasSession { add(claudeShell(dir: target, provider: nil)) }
                continue
            }
            if hasSession || app.owningAccount(ofClaudeFolder: found.dir) != nil {
                add(claudeShell(dir: found.dir, provider: nil))
            }
        }
        // Claude is on this Mac but nothing above matched: one card, so "Turn on" is still offered.
        if !shells.contains(where: { !$0.isCodex }),
           let first = app.config.activeAccount.flatMap({ profile(forDir: $0.claudeDir) }) ?? folders.first {
            add(claudeShell(dir: first.dir, provider: nil))
        }
        // One card per Codex reading (the folder read for a running session and, with two or more accounts, the active
        // account's own folder when that is another one).
        for provider in providers where provider.badge.style == .outlined {
            let name = codexName(home: provider.limits.profileDir, fallback: provider.name)
            add(CardShell(id: NowGrouping.codexCardId(home: provider.limits.profileDir), isCodex: true,
                          name: name, badge: provider.badge, colorIndex: nil,
                          limits: provider.limits, provider: provider, needsConnect: false))
        }
        for session in sessions where session.kind == .codex {
            guard let id = NowGrouping.cardId(for: session, defaultClaudeDir: defaultClaude, defaultCodexHome: defaultCodex),
                  !seen.contains(id) else { continue }
            let name = codexName(home: session.codexHome ?? defaultCodex, fallback: "Codex")
            add(CardShell(id: id, isCodex: true, name: name,
                          badge: AgentBadge(letter: "X", style: .outlined), colorIndex: nil,
                          limits: nil, provider: nil, needsConnect: false))
        }
        // The account in use has a Codex folder of its own that Keel knows is not signed in: it gets its card, which
        // says so (`signInLine`), although no number or session can come from that folder before the sign-in.
        if let active = app.config.activeAccount, let home = active.codexHome, app.codexSignedOut(active) {
            let key = AccountRules.codexMatchKey(home)
            if !shells.contains(where: { $0.isCodex && Self.codexFolderKey(cardId: $0.id) == key }) {
                add(CardShell(id: NowGrouping.codexCardId(home: home), isCodex: true,
                              name: codexName(home: home, fallback: "Codex"),
                              badge: AgentBadge(letter: "X", style: .outlined), colorIndex: nil,
                              limits: nil, provider: nil, needsConnect: false))
            }
        }
        return shells
    }

    /// The sign-in line of a card: only on the card of an account's own Claude folder or of the Codex folder it owns,
    /// and only when Keel knows that sign-in is missing (`AppModel.claudeSignedOut` / `codexSignedOut`; unknown says
    /// nothing). One account: no name in it (decision 2).
    private func signInLine(for shell: CardShell, keys: AccountCardKeys) -> CardSignInModel? {
        let several = app.showsAccountUI
        if shell.isCodex {
            guard let owner = keys.codex[Self.codexFolderKey(cardId: shell.id)], app.codexSignedOut(owner) else {
                return nil
            }
            let label = AccountText.displayName(owner)
            return CardSignInModel(text: SignInText.codexCard(account: several ? label : nil), accountId: owner.id,
                                   codex: true, help: SignInText.rowHelp(label: several ? label : nil, codex: true))
        }
        // A folder counted as part of an account has a sign-in of its own, which is not the account's: no line.
        guard let dir = shell.dir, let owner = app.owningAccount(ofClaudeFolder: dir),
              ProfileDiscovery.matchKey(owner.claudeDir) == ProfileDiscovery.matchKey(dir),
              app.claudeSignedOut(owner) else { return nil }
        let label = AccountText.displayName(owner)
        return CardSignInModel(text: SignInText.claudeCard(account: app.claudeAccountName(forFolder: dir)),
                               accountId: owner.id, codex: false,
                               help: SignInText.rowHelp(label: several ? label : nil, codex: false))
    }

    /// The two meter lines of a card: only the windows Keel has a number for. A window that holds a pause says
    /// when it is back ("back at 2:00 pm"), otherwise when it resets. `pauseAt` is where the tick sits.
    static func meters(limits: ProfileLimits, pause: LimitPause?, settings: SessionLimitSettings,
                       now: Date) -> [AccountMeterModel] {
        var result: [AccountMeterModel] = []
        func add(id: String, window: String, kind: LimitWindowKind, value: LimitWindow?, level: Int, weekly: Bool) {
            guard let value = value else { return }
            let percent = value.effectivePercent(now: now)
            let pauseAt: Double? = settings.enabled && level > 0 ? Double(level) / 100 : nil
            var reset = ""
            if let held = pause?.tripped.first(where: { $0.kind == kind }) {
                reset = held.resetsAt.map { SessionLimitText.back($0, now: now) } ?? "paused"
            } else if let at = value.resetsAt {
                let when = weekly ? Fmt.weekday(at) : Fmt.clock(at)
                reset = value.hasReset(now: now) ? "reset since \(when)" : "resets \(when)"
            }
            let percentText = "\(Int(percent.rounded()))%"
            var spoken = "\(window): \(percentText) used"
            if !reset.isEmpty { spoken += ", \(reset)" }
            if pauseAt != nil { spoken += ", agents pause at \(level)%" }
            result.append(AccountMeterModel(id: id, window: window, percentText: percentText, fraction: percent / 100,
                                            tone: Tone.forPercent(percent), pauseAt: pauseAt, resetText: reset,
                                            spoken: spoken))
        }
        add(id: "five", window: "5-hour", kind: .fiveHour, value: limits.fiveHour, level: settings.fiveHourPercent, weekly: false)
        add(id: "week", window: "week", kind: .weekly, value: limits.weekly, level: settings.weeklyPercent, weekly: true)
        return result
    }

    /// The line under a paused account's header: which window holds it, its number, when it lifts by itself, and that
    /// it holds new sessions too (a session started while the account is over the line is stopped at its first prompt).
    /// "Paused at 91% of the 5-hour limit, back at 4:10 pm. New sessions wait too; after Resume, send the agent a
    /// message to continue." The window the pause itself names speaks (its `kind` and `value`, as in the agent's
    /// sentence and the notification): the weekly one when both are over their line, the used-up one when a window is
    /// at its limit (pause before credits): "Paused: the 5-hour limit is used up, back at 4:10 pm. New sessions wait
    /// too; after Resume, agents go on with credits once you send them a message."
    static func pauseNote(_ pause: LimitPause, now: Date, timeZone: TimeZone = .current) -> String {
        let after = "after Resume, send the agent a message to continue."
        let kind: LimitWindowKind
        switch pause.kind {
        case .fiveHour: kind = .fiveHour
        case .weekly: kind = .weekly
        case .budget: return "Paused. New sessions wait too; " + after
        }
        let window = kind.label.lowercased()
        let usedUp = pause.threshold >= Double(SessionLimitRules.creditsThreshold)
        var text = usedUp ? "Paused: the \(window) limit is used up"
            : "Paused at \(SessionLimitText.percent(pause.value)) of the \(window) limit"
        if let lifts = pause.resetsAt { text += ", " + SessionLimitText.back(lifts, now: now, timeZone: timeZone) }
        if usedUp { return text + ". New sessions wait too; after Resume, agents go on with credits once you send them a message." }
        return text + ". New sessions wait too; " + after
    }

    /// The plan line of a card (SpendText.cardLine), with its tone: amber near a limit and on credits (with the credit
    /// symbol), red when work stopped. nil on the plan.
    static func planLine(_ state: PlanState?, now: Date, calendar: Calendar) -> PlanLineModel? {
        guard let state = state, let text = SpendText.cardLine(state, now: now, calendar: calendar) else { return nil }
        switch state {
        case .plan: return nil
        case .nearLimit: return PlanLineModel(text: text, tone: .warn, showsCreditsSymbol: false)
        case .onCredits: return PlanLineModel(text: text, tone: .warn, showsCreditsSymbol: true)
        case .blocked: return PlanLineModel(text: text, tone: .crit, showsCreditsSymbol: false)
        }
    }

    /// The usage chart that belongs to a card: the model whose id is the card's usage key; failing that (a chart
    /// built for an account the card names differently) the one with the same name.
    static func chart(key: String, name: String, in models: [UsageChartModel]) -> UsageChartModel? {
        models.first(where: { $0.id == key }) ?? models.first(where: { $0.accountName == name })
    }

    // MARK: - Sessions

    /// The Keel limit provider a process kind belongs to (its conversation can be budget-paused); nil otherwise.
    private static func limitProvider(for kind: ProcKind) -> LimitProvider? {
        switch kind {
        case .claudeCode: return .claude
        case .codex: return .codex
        default: return nil
        }
    }

    /// - account: the account's name, for a row outside its card ("Waiting for you"); nil inside a card, which names it.
    private func row(for session: AgentSession, showTool: Bool, account: String? = nil, now: Date,
                     settings: SessionLimitSettings) -> SessionRowModel {
        // "feat/login · 2 h 5 m": the branch and the running time tell apart two sessions in the same folder (the
        // account and the host app are not repeated here: the card names the account, the tooltip the host). When
        // the first line shows the session's name instead of the folder, the folder leads this line so it is not
        // lost. Sessions under "Other sessions" have no card, so their tool leads.
        let details = app.sessionDetails[session.sessionKey]
        let started = Date(timeIntervalSince1970: TimeInterval(session.startSec))
        let lead: String? = details?.title == nil ? nil : session.folderName
        let tool: String? = showTool ? session.kind.label : nil
        var subtitle = SessionLabelRules.subtitle([lead, tool, account, details?.branch,
                                                   Fmt.duration(now.timeIntervalSince(started))])
        var dot = SessionDot.idle
        var word = "Idle"
        switch session.status {
        case .needsYou(let text):
            dot = .needsYou
            word = session.asksQuestion ? "Asking you a question" : "Needs you"
            // The message replaces the usual line, but the folder stays in front when the first line shows the
            // session's name instead of it (so two sessions in different folders can be told apart).
            let lines = SessionLabelRules.subtitle([lead, tool, account])
            let front = lines.isEmpty ? "" : lines + " \u{00B7} "
            subtitle = front + Self.shortenAtWord(text, limit: max(40, 160 - front.count))
        case .working:
            dot = .working
            word = "Working"
            // A Codex command that is running says so ("Running a command").
            if let note = session.statusNote { subtitle = note + " \u{00B7} " + subtitle }
        case .idle:
            dot = .idle
            word = Self.idleWord(seconds: idleSeconds(for: session, now: now))
            // A Codex turn that ended says so ("Finished · your turn").
            if let note = session.statusNote { subtitle = note + " \u{00B7} " + subtitle }
        }
        // A session whose permission request is a row of "Waiting for you" is not listed as a session row as well
        // (`waitingRows`), so its Jump stays the row's one primary action.
        let jumpIsPrimary = true
        let amount = NowGrouping.amountText(kind: session.kind, amount: session.conversationAmount, settings: settings)
        var budgetPause: String? = nil
        if let provider = Self.limitProvider(for: session.kind), let conversation = session.conversationId, !conversation.isEmpty {
            budgetPause = app.limitPauses.first { $0.target == .conversation(provider, conversation) }?.id
        }
        // What Jump does (one rule, KeelCore `JumpTargetRules`): the row's tooltip, its button word on a needs-you row,
        // and, when there is nothing to jump to, a line that says so instead of a button.
        let target = app.jumpTarget(for: session)
        var help = JumpText.help(target, host: session.hostInfo)
        // Subagents of this session (see Sessions/AppModel+Subagents.swift): one line on the row, one per subagent in the tooltip.
        let reports = app.subagentReports(forSessionKey: session.sessionKey)
        let subagentDetails = SubagentText.detailLines(reports, now: now)
        if !subagentDetails.isEmpty { help += "\n" + subagentDetails.joined(separator: "\n") }
        // Using tokens fast (Usage/AppModel+Spend.swift): the flag is keyed by the conversation.
        var burnLine: String? = nil
        var burnTone: Tone? = nil
        if let conversation = session.conversationId, !conversation.isEmpty, let flag = app.burnFlags[conversation] {
            burnLine = BurnText.rowLine(flag, now: now, calendar: .current)
            burnTone = SpendWords.burnTone(flag.level)
        }
        let rowName = Self.shortName(SessionLabelRules.titleLine(name: details?.title, folder: session.folderName))
        return SessionRowModel(
            id: session.pid, pid: session.pid,
            name: rowName,
            subtitle: subtitle, help: help, dot: dot,
            statusWord: word,
            contextText: session.contextPercent.map { "\(Int($0.rounded()))% context" },
            contextFraction: session.contextPercent.map { min(max($0 / 100, 0), 1) },
            contextTone: Tone.forPercent(session.contextPercent ?? 0),
            amountText: amount?.text, amountFraction: amount?.fraction, amountTone: amount?.tone ?? .neutral,
            budgetPauseId: budgetPause,
            subagentLine: SubagentText.rowLine(reports),
            subagentStuck: reports.contains { $0.status.isStuck },
            subagentDetails: subagentDetails,
            jumpIsPrimary: jumpIsPrimary,
            burnLine: burnLine, burnTone: burnTone,
            jumpTarget: target,
            jumpLabel: JumpText.buttonLabel(target),
            jumpSpoken: JumpText.accessibilityLabel(target, sessionName: rowName),
            jumpHint: JumpText.hint(target),
            noTargetLine: JumpText.noTargetLine(target))
    }

    /// How long a session has been idle: the time of the hook event that said so, else the quiet clock the
    /// idle list uses (only sessions idle for the whole threshold are in it). nil when neither is known.
    private func idleSeconds(for session: AgentSession, now: Date) -> Int? {
        if let since = session.statusSince { return max(0, Int(now.timeIntervalSince(since))) }
        return app.idleItems.first { $0.pid == session.pid && $0.startSec == session.startSec }?.idleSeconds
    }

    /// "Idle", "Idle for 12 min", "Idle for 2 h 5 min", "Idle for 3 days". Under a minute (or unknown) it is just "Idle".
    static func idleWord(seconds: Int?) -> String {
        guard let total = seconds, total >= 60 else { return "Idle" }
        let minutes = total / 60
        if minutes < 60 { return "Idle for \(minutes) min" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "Idle for \(hours) h" : "Idle for \(hours) h \(rest) min"
        }
        let days = hours / 24
        return "Idle for \(days) \(days == 1 ? "day" : "days")"
    }

    /// A session name for the Now tab's headline, cut to 32 characters so the state word after it ("Needs
    /// you") is never the part that gets cut.
    static func shortName(_ text: String) -> String {
        let limit = 32
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "\u{2026}"
    }

    /// Cuts `text` to at most `limit` characters on a word boundary and adds "…" when it was cut.
    /// Claude's message can be 300 characters; the row wraps to 3 lines, so a long one is
    /// shortened here instead of being clipped mid-word by the view.
    static func shortenAtWord(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = String(text.prefix(limit))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            return String(cut[cut.startIndex..<space]) + "…"
        }
        return cut + "…"
    }

    /// Oldest session first. A fixed order keeps rows from swapping places on every refresh
    /// (sorting by memory made two similar sessions trade places every couple of seconds).
    /// Editor chats left behind (`AppModel.leftBehind`) are left out: they are one folded line per editor instead.
    private var orderedSessions: [AgentSession] {
        listedSessions.sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
    }

    /// Every session but the editor chats left behind.
    private var listedSessions: [AgentSession] {
        let left = app.leftBehindKeys
        guard !left.isEmpty else { return app.sessions }
        return app.sessions.filter { !left.contains($0.sessionKey) }
    }

    /// "1 needs you \u{00B7} 2 working \u{00B7} 3 idle" over every session (zero counts are left out). Editor chats left
    /// behind are not counted as idle sessions.
    private var sessionSummary: String {
        let all = listedSessions
        return Self.summary(needsYou: all.filter { $0.status.isNeedsYou }.count,
                            working: all.filter { $0.status == .working }.count,
                            idle: all.filter { $0.status == .idle }.count)
    }

    static func summary(needsYou: Int, working: Int, idle: Int) -> String {
        var parts: [String] = []
        if needsYou > 0 { parts.append("\(needsYou) \(needsYou == 1 ? "needs" : "need") you") }
        if working > 0 { parts.append("\(working) working") }
        if idle > 0 { parts.append("\(idle) idle") }
        return parts.joined(separator: " \u{00B7} ")
    }

    // MARK: - Worth a look (memory and cleanup nudges, at most two lines)

    private static let worktreeIcon = "arrow.triangle.branch"

    /// At most two lines, amount first: the one memory issue worth a look (processes left running by agents, else
    /// fast growth, else things quiet for a while; the Memory tab lists the rest) and the one cleanup suggestion.
    /// Nothing here stops anything; each line only opens the tab that explains it. Empty when there is nothing to say.
    var worthALookRows: [WorthLookRowModel] {
        Self.worthALook(memory: memoryRows, cleanup: worktreeRow)
    }

    /// The memory line that wins (left running, then growth, then quiet) followed by the cleanup line.
    static func worthALook(memory: [WorthLookRowModel], cleanup: WorthLookRowModel?) -> [WorthLookRowModel] {
        func rank(_ row: WorthLookRowModel) -> Int {
            if row.id == "leftovers" || row.id == "leftbehind" { return 0 }
            if row.id.hasPrefix("leak:") { return 1 }
            return 2
        }
        var rows: [WorthLookRowModel] = []
        if let best = memory.enumerated().min(by: { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }) {
            rows.append(best.element)
        }
        if let cleanup = cleanup { rows.append(cleanup) }
        return rows
    }

    /// Every memory issue, only when present: things quiet for a while, processes left running by agents,
    /// fast-growing sessions. The amount leads each title. Each opens the Memory tab at the right place.
    private var memoryRows: [WorthLookRowModel] {
        var rows: [WorthLookRowModel] = []
        let now = Date()

        let summary = IdleReportRules.summary(items: app.idleItems, docker: app.docker, now: now)
        if let line = IdleReportRules.summaryLine(summary, thresholdSeconds: app.config.idleThresholdSeconds) {
            // When only containers are quiet, the "quiet" section is empty: open the Docker section instead.
            let onlyContainers = summary.count == summary.containerCount
            rows.append(WorthLookRowModel(
                id: "idle", icon: "moon.zzz", title: line,
                subtitle: onlyContainers ? "Containers, doing nothing" : "Still open, but doing nothing",
                button: "Review", action: .memory(onlyContainers ? "docker" : "idle")))
        }
        // Editor chats left behind, before the processes left running (both rank first; the chats are usually more).
        // Not when the sessions list already shows their line ("49 chats left behind by Cursor"): said once.
        if leftBehindLines.isEmpty, let title = LeftBehindText.worthALookTitle(LeftBehindRules.groups(app.leftBehind)) {
            rows.append(WorthLookRowModel(
                id: "leftbehind", icon: "bubble.left.and.bubble.right", title: title,
                subtitle: LeftBehindText.worthALookSubtitle, button: "Review", action: .memory("leftovers")))
        }
        let stale = app.report.staleLeftovers
        if !stale.isEmpty {
            rows.append(WorthLookRowModel(
                id: "leftovers", icon: "cpu",
                title: "\(Fmt.bytes(app.report.staleLeftoverBytes)) \u{00B7} \(stale.count) left running by agents",
                subtitle: "Idle and no longer needed", button: "Review", action: .memory("leftovers")))
        }
        for alert in app.leakAlerts {
            rows.append(WorthLookRowModel(
                id: "leak:\(alert.pid)", icon: "chart.line.uptrend.xyaxis",
                title: "\(Fmt.bytes(alert.growthBytes)) \u{00B7} \(alert.kind.label) in \(alert.name) grew in 10 min",
                subtitle: "Now using \(Fmt.bytes(alert.currentBytes))", button: "Review", action: .memory("overview")))
        }
        return rows
    }

    /// The one cleanup suggestion, as one sentence with the amount first ("1.4 GB \u{00B7} 3 old worktrees"). nil once
    /// a scan found nothing old: the line is then left out instead of saying "none". Before the first scan it is a
    /// line with "Check now", so the tab can be found and started from here. When nothing is old but macOS kept Keel
    /// out of a scan folder, a quiet "Keel can't read Desktop" line with "Fix" opens the Cleanup tab's card.
    private var worktreeRow: WorthLookRowModel? {
        guard app.hasScannedWorktrees else {
            return WorthLookRowModel(id: "worktrees", icon: Self.worktreeIcon, title: "Old copies of your projects",
                                     subtitle: "Not checked yet", button: "Check now", action: .cleanup)
        }
        let stale = app.worktrees.stale
        if stale.isEmpty {
            let blocked = app.blockedScanFolders
            guard !blocked.isEmpty else { return nil }
            var names: [String] = []
            for folder in blocked {
                let name = WorkspaceText.blockedName(folder, home: app.paths.home)
                if !names.contains(name) { names.append(name) }
            }
            return WorthLookRowModel(id: "worktrees", icon: "folder.badge.questionmark",
                                     title: WorkspaceText.blockedShortLine(names: names),
                                     subtitle: "Old copies there are missing from Cleanup", button: "Fix",
                                     action: .cleanup)
        }
        let bytes = stale.compactMap { $0.sizeBytes }.reduce(UInt64(0), +)
        let sentence = "\(stale.count) old \(stale.count == 1 ? "worktree" : "worktrees")"
        let title = app.isSizingWorktrees && bytes == 0 ? sentence : "\(Fmt.bytes(bytes)) \u{00B7} \(sentence)"
        return WorthLookRowModel(id: "worktrees", icon: Self.worktreeIcon, title: title,
                                 subtitle: "Merged, or untouched for a while", button: "Review", action: .cleanup)
    }

    // MARK: - Slept while working

    /// The card's "Lid-closed mode…" button: Settings, scrolled to the Mac section.
    func openLidSettings() { app.openSettings(section: .mac) }

    /// The card shown after the Mac slept while Agent Awake was on and a session was working; nil
    /// when there is nothing to show (or it was dismissed).
    var sleepNotice: SleepNoticeCardModel? {
        guard let notice = app.sleepNotice else { return nil }
        let offerLid = app.lastPower.batteryPercent != nil && !app.config.lidModeEnabled
        return SleepNoticeCardModel(title: notice.title, body: notice.body,
                                    lidButton: offerLid ? AwakeRules.lidButton : nil)
    }

    // MARK: - Lid check

    /// The card shown after a lid-closed period was checked; nil when there is nothing to show (or it was dismissed).
    var lidCheckCard: LidCheckCardModel? {
        guard let result = app.lidCheckNotice else { return nil }
        return LidCheckCardModel(verdict: result.verdict, title: LidCheckText.cardTitle,
                                 word: LidCheckText.word(result.verdict),
                                 summary: LidCheckText.summary(result),
                                 detail: LidCheckText.detail(result),
                                 settingsButton: LidCheckText.offersSettings(result) ? LidCheckText.settingsButton : nil)
    }

    func dismissLidCheck() { app.dismissLidCheckNotice() }

    // MARK: - What keeps Keel from telling the person

    /// The lines at the very top of the tab, most important first: notifications can't reach the person while an agent
    /// waits (W4's `noticeProblem`, with its fix and a close button), folders where Keel can't see "needs you"
    /// (Show limits and status is off where Claude Code runs, with Turn on), folders whose question entry is missing.
    /// The menu bar's tooltip says the same (`AppModel.noticeGapLines`).
    var noticeLines: [NowNoticeLineModel] {
        var lines: [NowNoticeLineModel] = []
        if let problem = app.noticeProblem {
            lines.append(NowNoticeLineModel(id: "notifications", title: problem.title, message: problem.message,
                                            buttonTitle: problem.fixTitle, action: .fixNotifications, canDismiss: true))
        }
        for profile in app.needsYouBlindSpots {
            lines.append(NowNoticeLineModel(
                id: "blind:" + ProfileDiscovery.matchKey(profile.dir),
                title: NoticeGaps.blindSpotTitle(name: app.claudeAccountName(forFolder: profile.dir)),
                message: NoticeGaps.blindSpotMessage, buttonTitle: turnOnLabel,
                action: .turnOn(claudeDir: profile.dir), canDismiss: false))
        }
        // Two accounts on one Claude login: both cards would show one plan's numbers, and "Open terminal as" one of
        // them runs as the other. Closing the line keeps both on purpose (Config.keptSameLogins).
        let sameLogin = app.sameLoginWarnings
        for group in sameLogin.groups {
            let labels = group.map { AccountText.displayName($0) }
            let fix = AccountRules.sharedLoginFixTargets(group: group, claudeVersionOutput: app.claudeVersionOutput).first
            let email = SameLoginRules.email(of: group, identities: sameLogin.identities)
            lines.append(NowNoticeLineModel(
                id: Self.sameLoginPrefix + SameLoginRules.key(group),
                title: SameLoginRules.title(labels: labels),
                message: SameLoginRules.message(labels: labels, email: email,
                                                fixLabel: fix.map { AccountText.displayName($0) }),
                buttonTitle: fix.map { AccountText.signInAgain(label: AccountText.displayName($0)) },
                action: fix.map { NowNoticeLineModel.Action.signInAgain(accountId: $0.id) }, canDismiss: true))
        }
        for (dir, reason) in app.questionHookProblems.sorted(by: { $0.key < $1.key }) {
            lines.append(NowNoticeLineModel(
                id: "question:" + dir,
                title: NoticeGaps.questionHookTitle(name: app.claudeAccountName(forFolder: dir)),
                message: NoticeGaps.questionHookMessage(reason: reason), buttonTitle: nil, action: nil,
                canDismiss: false))
        }
        return lines
    }

    func performNoticeLine(_ line: NowNoticeLineModel) {
        switch line.action {
        case .fixNotifications?: app.fixNoticeProblem()
        case .turnOn(let dir)?: turnOnLimits(claudeDir: dir)
        case .signInAgain(let id)?: app.confirmSignInAgain(accountId: id)
        case nil: break
        }
    }

    func dismissNoticeLine(_ line: NowNoticeLineModel) {
        if line.action == .fixNotifications { app.dismissNoticeProblem() }
        if line.id.hasPrefix(Self.sameLoginPrefix) { app.keepSameLogin(key: String(line.id.dropFirst(Self.sameLoginPrefix.count))) }
    }

    /// The id prefix of a same-login line; the rest is its "Keep both" key.
    static let sameLoginPrefix = "samelogin:"

    // MARK: - Waiting for you (every session that needs the person, and permission requests in Keel)

    var askHeading: String { AskText.blockTitle }
    var askHint: String { AskText.blockHint }

    /// One row per permission request. "Claude Code · Work · api": the account is named once there are two (the one
    /// rule, from the request's session). Allow only when Keel shows the whole request (decision 10, W6's
    /// `AskRules.visibility(of:)`); otherwise the caption says why and the terminal is the way to answer.
    var askRows: [AskRowModel] {
        app.askRequests.map { item in
            let summary = item.request.summary
            let session = item.sessionPid.flatMap { pid in app.sessions.first { $0.pid == pid } }
            let who = SessionLabelRules.subtitle([item.agentLabel, session.flatMap { app.accountName(of: $0) },
                                                  item.folder])
            return AskRowModel(id: item.id, who: who, action: summary.action,
                               detail: summary.detail, monospaced: summary.monospaced,
                               hasTerminal: item.sessionPid != nil,
                               answerLabel: JumpText.answerLabel(session.map { app.jumpTarget(for: $0) }),
                               visibility: AskRules.visibility(of: summary), caption: AskRules.caption(for: summary))
        }
    }

    func allowAsk(id: String) { app.answerAsk(id: id, answer: .allow, place: .panel) }
    func denyAsk(id: String) { app.answerAsk(id: id, answer: .deny, place: .panel) }
    func answerAskInTerminal(id: String) { app.answerAskInTerminal(id: id) }

    // MARK: - Agents paused for memory ("Pause agents when memory is tight")

    /// The heading of the block.
    var memoryPauseHeading: String { "Paused for memory" }

    /// One row while Keel holds the working agents: "Agents paused" over "Memory is very tight. They carry on by
    /// themselves when memory frees up.", with a Resume now button. nil when nothing is held.
    var memoryPauseRow: LimitPauseRowModel? {
        guard let status = app.memoryPause else { return nil }
        return LimitPauseRowModel(id: "memory", title: MemoryPauseText.title, detail: MemoryPauseText.detail(status),
                                  action: "Resume now")
    }

    /// The line under the block: how many working sessions are on hold (when known), and what a hold cannot do.
    var memoryPauseHint: String {
        var parts: [String] = []
        if let held = MemoryPauseText.held(count: app.heldSessionCount) { parts.append(held) }
        if let frozen = MemoryPauseText.frozen(count: app.frozenCommandCount) { parts.append(frozen) }
        parts.append(MemoryPauseText.limitNote)
        return parts.joined(separator: " ")
    }

    /// Resume now: the agents go on at once; Keel will not hold them again until memory was fine for 30 seconds.
    func resumeMemoryPause() { app.resumeMemoryPause() }

    // MARK: - Intents

    func dismissSleepNotice() {
        app.dismissSleepNotice()
    }

    /// Folds: "idle:<card id>" (an account's idle sessions, "idle:other" for Other sessions), "usage:<card id>"
    /// (14 days instead of the compact chart) and "fix:<card id>" (the status line hint's "How to fix"). Kept in
    /// `PanelUIState` so they survive the panel closing.
    func toggleOpen(_ key: String) {
        objectWillChange.send()
        if app.panelUI.nowOpen.contains(key) {
            app.panelUI.nowOpen.remove(key)
        } else {
            app.panelUI.nowOpen.insert(key)
        }
    }

    /// Resume: lifts a pause (an account's near-a-limit pause or one conversation's budget pause), so the agent's
    /// next prompt or tool call is allowed again. The agent already ended its turn: the user sends it a message.
    func resumePause(id: String) { app.resumeLimitPause(id: id) }

    /// True while a change to the limits is being written into the agents' files (the menus wait).
    var limitControlsBusy: Bool { app.guardBusy }

    /// "Pause at ...": a level for both windows, "Don't pause", or "Different for 5-hour and week..." which opens
    /// Settings at Usage limits with "Different" chosen, so the two pickers are already there. The settings are
    /// global: every account follows them.
    func choosePauseAt(_ id: String) {
        if id == NowGrouping.customPauseId {
            app.openSettings(section: .limitsCustom)
            return
        }
        guard let value = NowGrouping.value(ofMenuId: id) else { return }
        app.setPauseAt(value == 0 ? nil : value)
    }

    /// "Budget ... a chat": Off or one of the offered amounts (dollars on a Claude card, tokens on Codex's).
    func chooseBudget(_ id: String, codex: Bool) {
        guard let value = NowGrouping.value(ofMenuId: id) else { return }
        app.setChatBudget(codex ? .codex : .claude, value == 0 ? nil : value)
    }

    func jump(pid: Int32) {
        app.jumpToSession(pid: pid)
    }

    /// A "Worth a look" line: the Memory tab at its section, or the Cleanup tab (scanning if it never ran).
    func open(_ row: WorthLookRowModel) {
        switch row.action {
        case .memory(let target):
            app.showMemorySection(target)
        case .cleanup:
            app.selectedTab = .workspace
            if !app.hasScannedWorktrees && !app.isScanningWorktrees { app.scanWorkspace() }
        }
    }

    /// The hint's button on a card. "Turn on" (Show limits and status is off) and "Turn on again" (the folder's
    /// settings.json lost Keel's status line): the confirm card of Show limits and status for the card's folder.
    /// "Turn on again" when Keel's script is missing: Keel writes its scripts back (AppModel.turnOnStatusLineAgain).
    /// Always the card's own folder: one Keel has no profile for yet is turned on as it is
    /// (`requestTurnOnLimitsAndStatus(profileDir:)`), never the current account's instead. Without a folder (the
    /// "Worth a look" line that names none) the current account's.
    func turnOnLimits(claudeDir: String?) {
        guard let dir = claudeDir else {
            app.requestTurnOnLimitsAndStatus()
            return
        }
        if app.profiles.contains(where: { ProfileDiscovery.matchKey($0.dir) == ProfileDiscovery.matchKey(dir) }) {
            app.turnOnStatusLineAgain(claudeDir: dir)
        } else {
            app.requestTurnOnLimitsAndStatus(profileDir: dir)
        }
    }

    /// The button's label (the same word as the account row's switch in Settings).
    var turnOnLabel: String { AccountText.turnOn }

    /// "Sign in" on a card's sign-in line: a terminal opens as that account and starts the sign-in (as in Settings).
    func signIn(_ line: CardSignInModel) {
        app.startSignIn(forAccount: line.accountId, codex: line.codex)
    }
}
