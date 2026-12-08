// NowAccountTests.swift
// The pure rules behind the Now tab's account cards (NowGrouping and NowViewModel's static builders): which
// card a session belongs to, the words and choices of the two limit controls, a conversation's amount against
// its budget, the meter lines, and the two "Worth a look" lines. None of them needs an AppModel or a view.
import XCTest
import KeelCore
@testable import Keel

final class NowGroupingTests: XCTestCase {
    private let home = "/Users/me"
    private var defaultClaude: String { home + "/.claude" }
    private var defaultCodex: String { home + "/.codex" }

    private func session(_ pid: Int32, _ kind: ProcKind, configDir: String? = nil, codexHome: String? = nil) -> AgentSession {
        AgentSession(pid: pid, startSec: UInt64(pid), kind: kind, cwd: nil, configDir: configDir, rootBytes: 0,
                     totalBytes: 0, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0, codexHome: codexHome)
    }

    func testSessionsGoUnderTheAccountOfTheirFolder() {
        let cards: Set<String> = [NowGrouping.claudeCardId(dir: defaultClaude),
                                  NowGrouping.claudeCardId(dir: home + "/.claude-work"),
                                  NowGrouping.codexCardId(home: defaultCodex)]
        let sessions = [
            session(1, .claudeCode),                                           // no folder: the default one
            session(2, .claudeCode, configDir: home + "/.claude-work/"),       // trailing slash does not matter
            session(3, .claudeCode, configDir: home + "/.claude"),
            session(4, .codex),                                                 // no CODEX_HOME: ~/.codex
            session(5, .codex, codexHome: home + "/.codex-work"),               // a home with no card
            session(6, .gemini),
            session(7, .opencode)
        ]
        let grouped = NowGrouping.group(sessions: sessions, cardIds: cards, defaultClaudeDir: defaultClaude,
                                        defaultCodexHome: defaultCodex)
        XCTAssertEqual(grouped.byCard[NowGrouping.claudeCardId(dir: defaultClaude)], [1, 3])
        XCTAssertEqual(grouped.byCard[NowGrouping.claudeCardId(dir: home + "/.claude-work")], [2])
        XCTAssertEqual(grouped.byCard[NowGrouping.codexCardId(home: defaultCodex)], [4])
        XCTAssertEqual(grouped.other, [5, 6, 7], "no account, no card: Other sessions, in the order given")
    }

    func testASameAsDefaultFoldersSessionIsListedOnTheDefaultCard() {
        let linkedDir = home + "/.claude-personal"
        let defaultCard = NowGrouping.claudeCardId(dir: defaultClaude)
        let sessions = [
            session(1, .claudeCode),                                    // ~/.claude itself
            session(2, .claudeCode, configDir: linkedDir + "/"),        // the "Same as Default" folder
            session(3, .claudeCode, configDir: home + "/.claude-lab")   // a folder with no card and no link
        ]
        let grouped = NowViewModel.groupSessions(sessions, cardIds: [defaultCard],
                                                 linked: [linkedDir: defaultClaude],
                                                 defaultClaudeDir: defaultClaude, defaultCodexHome: defaultCodex)
        XCTAssertEqual(grouped.byCard[defaultCard], [1, 2], "the linked folder's session is on the Default card")
        XCTAssertNil(grouped.byCard[NowGrouping.claudeCardId(dir: linkedDir)], "no card of its own")
        XCTAssertEqual(grouped.other, [3])

        // Without the account's card the session is still listed, under Other sessions.
        let noCard = NowViewModel.groupSessions(sessions, cardIds: [], linked: [linkedDir: defaultClaude],
                                                defaultClaudeDir: defaultClaude, defaultCodexHome: defaultCodex)
        XCTAssertTrue(noCard.byCard.isEmpty)
        XCTAssertEqual(noCard.other, [1, 3, 2])
    }

    func testTheUsageKeyFollowsTheHistoryAndPartOfLinks() {
        let work = NowGrouping.claudeCardId(dir: "/Users/me/.claude-work")
        let shared = ["/Users/me/.claude-work": "/Users/me/.claude"]
        XCTAssertEqual(NowGrouping.usageKey(cardId: work, shared: [:]), "claude:/Users/me/.claude-work")
        XCTAssertEqual(NowGrouping.usageKey(cardId: work, shared: shared), "claude:/Users/me/.claude",
                       "a folder counted as part of an account has the account's key")
        XCTAssertEqual(NowGrouping.usageKey(cardId: NowGrouping.codexCardId(home: "/Users/me/.codex"), shared: shared),
                       "codex:/Users/me/.codex")
    }

    func testACardFindsItsChartByKeyThenByName() {
        func model(_ id: String, _ name: String) -> UsageChartModel {
            UsageChartModel(id: id, accountName: name, colorIndex: nil, isCodex: false, bars: [], headline: "",
                            paceTone: .neutral, paceLine: nil, accessibilitySummary: "")
        }
        let models = [model("claude:/a", "Claude \u{00B7} A"), model("claude:/b", "Claude \u{00B7} B")]
        XCTAssertEqual(NowViewModel.chart(key: "claude:/b", name: "Claude \u{00B7} Z", in: models)?.id, "claude:/b")
        XCTAssertEqual(NowViewModel.chart(key: "claude:/x", name: "Claude \u{00B7} A", in: models)?.id, "claude:/a")
        XCTAssertNil(NowViewModel.chart(key: "claude:/x", name: "Codex", in: models))
    }

    func testACardIdIsThePauseTargetId() {
        XCTAssertEqual(NowGrouping.claudeCardId(dir: "/a/.claude/"), PauseTarget.claudeProfile("/a/.claude").id)
        XCTAssertEqual(NowGrouping.codexCardId(home: "/a/.codex"), PauseTarget.codexHome("/a/.codex").id)
    }

    func testPauseLabelAndChoices() {
        var settings = SessionLimitSettings()
        XCTAssertEqual(NowGrouping.pauseLabel(settings), "Don't pause", "off, whatever the stored levels")
        settings.enabled = true
        XCTAssertEqual(NowGrouping.pauseLabel(settings), "Pause at 90%")
        settings.weeklyPercent = 80
        XCTAssertEqual(NowGrouping.pauseLabel(settings), "Pause at custom levels")
        settings.fiveHourPercent = 0
        settings.weeklyPercent = 0
        XCTAssertEqual(NowGrouping.pauseLabel(settings), "Don't pause", "on, but both levels off")

        settings = SessionLimitSettings(enabled: true, fiveHourPercent: 85, weeklyPercent: 85)
        let entries = NowGrouping.pauseEntries(settings)
        XCTAssertEqual(entries.map { $0.id }, ["pause:0", "pause:80", "pause:85", "pause:90", "pause:95", "divider", "pause:custom"])
        XCTAssertEqual(entries.filter { $0.isSelected }.map { $0.id }, ["pause:85"])
        XCTAssertEqual(entries.last?.title, "Different for 5-hour and week\u{2026}")
        XCTAssertEqual(NowGrouping.value(ofMenuId: "pause:85"), 85)
        XCTAssertNil(NowGrouping.value(ofMenuId: NowGrouping.customPauseId))
    }

    func testBudgetLabelAndChoices() {
        var settings = SessionLimitSettings(enabled: true, claudeBudgetUSD: 5, codexBudgetTokens: 2_000_000)
        XCTAssertEqual(NowGrouping.budgetLabel(settings, codex: false), "Budget $5 a chat")
        XCTAssertEqual(NowGrouping.budgetLabel(settings, codex: true), "Budget 2M tokens a chat")
        settings.enabled = false
        XCTAssertEqual(NowGrouping.budgetLabel(settings, codex: false), "No chat budget", "feature off")
        settings = SessionLimitSettings(enabled: true)
        XCTAssertEqual(NowGrouping.budgetLabel(settings, codex: true), "No chat budget")

        settings = SessionLimitSettings(enabled: true, claudeBudgetUSD: 10)
        let claude = NowGrouping.budgetEntries(settings, codex: false)
        XCTAssertEqual(claude.map { $0.id }, ["budget:0", "budget:2", "budget:5", "budget:10", "budget:20", "budget:50"])
        XCTAssertEqual(claude.filter { $0.isSelected }.map { $0.id }, ["budget:10"])
        let codex = NowGrouping.budgetEntries(settings, codex: true)
        XCTAssertEqual(codex.first?.title, "Off")
        XCTAssertTrue(codex.first?.isSelected ?? false, "no Codex budget is set")
        XCTAssertEqual(codex.map { $0.title }, ["Off", "1M tokens", "2M tokens", "5M tokens", "10M tokens"])
    }

    func testAmountAgainstABudget() {
        let off = SessionLimitSettings()
        XCTAssertEqual(NowGrouping.amountText(kind: .claudeCode, amount: 3.1, settings: off),
                       NowGrouping.AmountText(text: "$3.10", fraction: nil, tone: .neutral))
        XCTAssertEqual(NowGrouping.amountText(kind: .codex, amount: 1_200_000, settings: off)?.text, "1.2M tokens")

        let on = SessionLimitSettings(enabled: true, claudeBudgetUSD: 5, codexBudgetTokens: 2_000_000)
        let claude = NowGrouping.amountText(kind: .claudeCode, amount: 3.1, settings: on)
        XCTAssertEqual(claude?.text, "$3.10 of $5")
        XCTAssertEqual(claude?.fraction ?? 0, 0.62, accuracy: 0.001)
        XCTAssertEqual(claude?.tone, .neutral, "62%: neutral until 70%")
        XCTAssertEqual(NowGrouping.amountText(kind: .claudeCode, amount: 4.0, settings: on)?.tone, .warn)
        XCTAssertEqual(NowGrouping.amountText(kind: .claudeCode, amount: 7.0, settings: on)?.fraction, 1, "clamped")
        XCTAssertEqual(NowGrouping.amountText(kind: .codex, amount: 1_200_000, settings: on)?.text, "1.2M of 2M")

        XCTAssertNil(NowGrouping.amountText(kind: .claudeCode, amount: nil, settings: on))
        XCTAssertNil(NowGrouping.amountText(kind: .gemini, amount: 1, settings: on))
    }
}

final class NowCardBuilderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_699_963_200)

    func testMetersLeadWithTheNumberAndShowThePauseTick() {
        let limits = ProfileLimits(profileDir: "/x", fiveHour: LimitWindow(usedPercent: 41, resetsAt: now.addingTimeInterval(3_600)),
                                   weekly: LimitWindow(usedPercent: 74, resetsAt: now.addingTimeInterval(2 * 86_400)), asOf: now)
        let on = SessionLimitSettings(enabled: true, fiveHourPercent: 90, weeklyPercent: 85)
        let meters = NowViewModel.meters(limits: limits, pause: nil, settings: on, now: now)
        XCTAssertEqual(meters.map { $0.window }, ["5-hour", "week"])
        XCTAssertEqual(meters.map { $0.percentText }, ["41%", "74%"])
        XCTAssertEqual(meters.map { $0.tone }, [.neutral, .warn], "colour only from 70%")
        XCTAssertEqual(meters[0].pauseAt ?? 0, 0.90, accuracy: 0.0001)
        XCTAssertEqual(meters[1].pauseAt ?? 0, 0.85, accuracy: 0.0001)
        XCTAssertTrue(meters[0].resetText.hasPrefix("resets "))
        XCTAssertTrue(meters[0].spoken.contains("agents pause at 90%"))

        let off = NowViewModel.meters(limits: limits, pause: nil, settings: SessionLimitSettings(), now: now)
        XCTAssertNil(off[0].pauseAt, "no tick while pausing is off")
    }

    func testAPausedWindowSaysWhenItIsBack() {
        let reset = now.addingTimeInterval(3_600)
        let limits = ProfileLimits(profileDir: "/x", fiveHour: LimitWindow(usedPercent: 93, resetsAt: reset),
                                   weekly: LimitWindow(usedPercent: 40, resetsAt: now.addingTimeInterval(86_400)), asOf: now)
        let pause = LimitPause(target: .claudeProfile("/x"), provider: .claude, kind: .fiveHour, value: 93, threshold: 90,
                               resetsAt: reset, tripped: [TrippedWindow(kind: .fiveHour, usedPercent: 93, threshold: 90, resetsAt: reset)],
                               title: "Claude", detail: "", reason: "", notifyKey: "k")
        let meters = NowViewModel.meters(limits: limits, pause: pause, settings: SessionLimitSettings(enabled: true), now: now)
        XCTAssertTrue(meters[0].resetText.hasPrefix("back "), "the window that holds the pause")
        XCTAssertTrue(meters[1].resetText.hasPrefix("resets "), "the other window is not paused")
        XCTAssertEqual(meters[0].tone, .crit)
    }

    func testAPausedCardSaysWhyUntilWhenAndThatNewSessionsWaitToo() {
        let utc = TimeZone(identifier: "UTC")!
        // now is Tue 12:00 pm UTC. Over the 90% line at 91%, the 5-hour window resets at 4:10 pm.
        let reset = now.addingTimeInterval(4 * 3_600 + 600)
        let five = TrippedWindow(kind: .fiveHour, usedPercent: 91, threshold: 90, resetsAt: reset)
        let pause = LimitPause(target: .claudeProfile("/x"), provider: .claude, kind: .fiveHour, value: 91, threshold: 90,
                               resetsAt: reset, tripped: [five], title: "Claude", detail: "", reason: "", notifyKey: "k")
        XCTAssertEqual(NowViewModel.pauseNote(pause, now: now, timeZone: utc),
                       "Paused at 91% of the 5-hour limit, back at 4:10 pm. New sessions wait too; after Resume, send the agent a message to continue.")

        // Both windows over: the weekly one speaks, and the pause lifts when the later one resets.
        let weekReset = now.addingTimeInterval(2 * 86_400)
        let week = TrippedWindow(kind: .weekly, usedPercent: 93.4, threshold: 90, resetsAt: weekReset)
        var both = pause
        both.kind = .weekly
        both.value = 93.4
        both.tripped = [five, week]
        both.resetsAt = weekReset
        XCTAssertEqual(NowViewModel.pauseNote(both, now: now, timeZone: utc),
                       "Paused at 93% of the weekly limit, back Thu 12:00 pm. New sessions wait too; after Resume, send the agent a message to continue.")

        // No reset time known: no "back" part.
        var noReset = pause
        noReset.resetsAt = nil
        XCTAssertTrue(NowViewModel.pauseNote(noReset, now: now, timeZone: utc).hasPrefix("Paused at 91% of the 5-hour limit. New sessions"))
    }

    func testAPauseBeforeCreditsSaysTheWindowIsUsedUpLikeItsReason() {
        let utc = TimeZone(identifier: "UTC")!
        // The 5-hour window is used up (pause before credits) while the weekly one is only over its 90% line: the
        // pause, the agent's sentence and the notification all name the 5-hour window, and so does the card.
        let reset = now.addingTimeInterval(4 * 3_600 + 600)
        let weekReset = now.addingTimeInterval(2 * 86_400)
        let five = TrippedWindow(kind: .fiveHour, usedPercent: 100, threshold: 100, resetsAt: reset)
        let week = TrippedWindow(kind: .weekly, usedPercent: 92, threshold: 90, resetsAt: weekReset)
        let pause = LimitPause(target: .claudeProfile("/x"), provider: .claude, kind: .fiveHour, value: 100, threshold: 100,
                               resetsAt: weekReset, tripped: [five, week], title: "Claude", detail: "", reason: "",
                               notifyKey: "k|credits")
        XCTAssertEqual(NowViewModel.pauseNote(pause, now: now, timeZone: utc),
                       "Paused: the 5-hour limit is used up, back Thu 12:00 pm. New sessions wait too; after Resume, "
                       + "agents go on with credits once you send them a message.")
    }

    func testAWindowThatAlreadyResetReadsZeroAndSaysSo() {
        let limits = ProfileLimits(profileDir: "/x", fiveHour: LimitWindow(usedPercent: 95, resetsAt: now.addingTimeInterval(-60)),
                                   weekly: nil, asOf: now)
        let meters = NowViewModel.meters(limits: limits, pause: nil, settings: SessionLimitSettings(), now: now)
        XCTAssertEqual(meters.count, 1, "no weekly number: no weekly line")
        XCTAssertEqual(meters[0].percentText, "0%")
        XCTAssertTrue(meters[0].resetText.hasPrefix("reset since "))
    }

    private func look(_ id: String, _ action: WorthLookRowModel.Action) -> WorthLookRowModel {
        WorthLookRowModel(id: id, icon: "cpu", title: id, subtitle: "", button: "Review", action: action)
    }

    func testWorthALookIsAtMostTwoLinesMemoryFirst() {
        let idle = look("idle", .memory("idle"))
        let leftovers = look("leftovers", .memory("leftovers"))
        let leak = look("leak:42", .memory("overview"))
        let cleanup = look("worktrees", .cleanup)

        XCTAssertEqual(NowViewModel.worthALook(memory: [idle, leftovers, leak], cleanup: cleanup).map { $0.id },
                       ["leftovers", "worktrees"], "left running wins, then growth, then quiet")
        XCTAssertEqual(NowViewModel.worthALook(memory: [idle, leak], cleanup: nil).map { $0.id }, ["leak:42"])
        XCTAssertEqual(NowViewModel.worthALook(memory: [idle], cleanup: cleanup).map { $0.id }, ["idle", "worktrees"])
        XCTAssertEqual(NowViewModel.worthALook(memory: [], cleanup: nil).map { $0.id }, [])
    }

    func testTheSessionSummaryLeavesZeroCountsOut() {
        XCTAssertEqual(NowViewModel.summary(needsYou: 1, working: 2, idle: 3), "1 needs you \u{00B7} 2 working \u{00B7} 3 idle")
        XCTAssertEqual(NowViewModel.summary(needsYou: 2, working: 0, idle: 0), "2 need you")
        XCTAssertEqual(NowViewModel.summary(needsYou: 0, working: 0, idle: 0), "")
    }
}

// MARK: - Every account is its own card (DECISIONS: "Data per account only; guesses only warn")

final class NowCardPerAccountTests: XCTestCase {
    private let home = "/Users/me"

    /// Personal and Default seem signed in to one login (the same email in each `.claude.json`): the keys come from the
    /// accounts' folders and the person's "Part of" links only, so they stay two accounts with two keys (two cards,
    /// two charts, two credits lines), and a folder counted as part of Personal joins Personal's key.
    func testTwoAccountsOnOneLoginKeepTwoKeysAndAPartOfFolderJoinsItsAccount() {
        let defaultClaude = home + "/.claude"
        let personalDir = home + "/.claude-personal"
        let extraDir = home + "/.claude-extra"
        let accounts = [
            Account(id: "default", label: "Default", colorIndex: 0, claudeDir: defaultClaude, codexHome: nil,
                    isDefault: true),
            Account(id: "personal", label: "Personal", colorIndex: 1, claudeDir: personalDir, codexHome: nil,
                    isDefault: false)]
        let shared = ClaudeFolderLinks.targets(linked: [extraDir: "personal"], accounts: accounts)
        let keys = NowViewModel.accountCardKeys(accounts, shared: shared, defaultCodexHome: home + "/.codex")
        let defaultKey = NowGrouping.usageKey(cardId: NowGrouping.claudeCardId(dir: defaultClaude), shared: shared)
        let personalKey = NowGrouping.usageKey(cardId: NowGrouping.claudeCardId(dir: personalDir), shared: shared)
        XCTAssertNotEqual(defaultKey, personalKey)
        XCTAssertEqual(keys.claude[defaultKey]?.id, "default")
        XCTAssertEqual(keys.claude[personalKey]?.id, "personal")
        XCTAssertEqual(NowGrouping.usageKey(cardId: NowGrouping.claudeCardId(dir: extraDir), shared: shared), personalKey)
    }

    /// An account whose usage is not on says so in words, also as a folded "Other accounts" line, and shows no number.
    func testAnAccountWithoutItsStatusLineSaysItsUsageIsNotOn() {
        let id = NowGrouping.claudeCardId(dir: home + "/.claude-personal")
        let card = AccountCardModel(id: id, isCodex: false, name: "Claude \u{00B7} Personal", usageKey: id,
                                    badge: AgentBadge(letter: "P", style: .filled), meters: [],
                                    offersTurnOn: true, showsControls: false, pauseLabel: "", pauseEntries: [],
                                    budgetLabel: "", budgetEntries: [], showsUsage: false, usageExpanded: false,
                                    activeRows: [], idleRows: [], idleOpen: false, idleTitle: "")
        XCTAssertEqual(NowViewModel.otherAccountLine(card), "Claude \u{00B7} Personal \u{00B7} usage not on")
        XCTAssertEqual(StatusLineText.usageOff(account: "Personal"),
                       "Keel can't see Personal's usage yet. Turn on to show its limits.")
    }

    /// Numbers from Claude Code's saved usage while Keel's status line is off: the card warns they can be behind.
    func testSavedNumbersWithTheStatusLineOffSayTheyCanBeBehind() {
        XCTAssertEqual(StatusLineText.behindStatusLineOff(account: "Personal"),
                       "These numbers can be behind: Keel's status line is off for Personal.")
        XCTAssertEqual(StatusLineText.behindStatusLineOff(account: nil),
                       "These numbers can be behind: Keel's status line is off.")
        XCTAssertFalse(StatusLineText.behindStatusLineProblem.contains("can't be read"))
    }

    /// An account Keel knows is not signed in: its folded line ends with "not signed in" instead of "usage not on", and
    /// without numbers the card waits for the sign-in (no controls, no chart).
    func testAnAccountThatIsNotSignedInSaysSoWhenFolded() {
        let id = NowGrouping.claudeCardId(dir: home + "/.claude-personal")
        let line = CardSignInModel(text: SignInText.claudeCard(account: "Personal"), accountId: "personal",
                                   codex: false, help: SignInText.rowHelp(label: "Personal", codex: false))
        let card = AccountCardModel(id: id, isCodex: false, name: "Claude \u{00B7} Personal", usageKey: id,
                                    badge: AgentBadge(letter: "P", style: .filled), meters: [],
                                    offersTurnOn: true, signIn: line, showsControls: false, pauseLabel: "",
                                    pauseEntries: [], budgetLabel: "", budgetEntries: [], showsUsage: false,
                                    usageExpanded: false, activeRows: [], idleRows: [], idleOpen: false, idleTitle: "")
        XCTAssertEqual(NowViewModel.otherAccountLine(card), "Claude \u{00B7} Personal \u{00B7} not signed in")
        XCTAssertTrue(card.waitsForSignIn)
        XCTAssertEqual(line.text, "Personal isn't signed in to Claude yet.")
    }
}

// MARK: - Two or more accounts: which cards stay drawn in full

final class NowAccountFoldTests: XCTestCase {
    private let home = "/Users/me"
    private var defaultClaude: String { home + "/.claude" }
    private var work: String { home + "/.claude-work" }
    private var personal: String { home + "/.claude-personal" }
    private var defaultCodex: String { home + "/.codex" }
    private var workCodex: String { home + "/.codex-work" }

    /// Personal has no Codex folder of its own: it uses ~/.codex, which is Default's. Listed first on purpose: the
    /// default account still owns the folder.
    private var accounts: [Account] {
        [Account(id: "personal", label: "Personal", colorIndex: 1, claudeDir: personal, codexHome: nil, isDefault: false),
         Account(id: "default", label: "Main", colorIndex: 0, claudeDir: defaultClaude, codexHome: defaultCodex,
                 isDefault: true),
         Account(id: "work", label: "Work", colorIndex: 2, claudeDir: work, codexHome: workCodex, isDefault: false)]
    }

    private var keys: NowViewModel.AccountCardKeys {
        NowViewModel.accountCardKeys(accounts, shared: [:], defaultCodexHome: defaultCodex)
    }

    private func key(_ dir: String) -> String {
        NowGrouping.usageKey(cardId: NowGrouping.claudeCardId(dir: dir), shared: [:])
    }

    private func row(_ id: Int, dot: SessionDot) -> SessionRowModel {
        SessionRowModel(id: Int32(id), pid: Int32(id), name: "s\(id)", subtitle: "", help: "", dot: dot,
                        statusWord: "", contextText: nil, contextFraction: nil, contextTone: .neutral,
                        amountText: nil, amountFraction: nil, budgetPauseId: nil)
    }

    private func card(_ dir: String, codex: Bool = false, active: [SessionRowModel] = [],
                      idle: [SessionRowModel] = []) -> AccountCardModel {
        let id = codex ? NowGrouping.codexCardId(home: dir) : NowGrouping.claudeCardId(dir: dir)
        return AccountCardModel(id: id, isCodex: codex, name: dir, usageKey: codex ? id : key(dir),
                                badge: AgentBadge(letter: "C", style: .filled), meters: [],
                                offersTurnOn: false, showsControls: false, pauseLabel: "", pauseEntries: [],
                                budgetLabel: "", budgetEntries: [], showsUsage: true, usageExpanded: false,
                                activeRows: active, idleRows: idle, idleOpen: false, idleTitle: "")
    }

    private func fold(_ cards: [AccountCardModel], active: String, claudeDir: String, codexDir: String? = nil)
        -> (cards: [AccountCardModel], otherAccounts: [String])? {
        NowViewModel.foldOtherAccounts(cards, claudeKey: key(claudeDir), activeAccountId: active, keys: keys,
                                       activeCodexKey: codexDir.map { AccountRules.codexMatchKey($0) })
    }

    func testASharedCodexFolderBelongsToTheDefaultAccount() {
        XCTAssertEqual(keys.owner(of: card(defaultCodex, codex: true))?.id, "default")
        XCTAssertEqual(keys.owner(of: card(workCodex, codex: true))?.id, "work")
        XCTAssertEqual(keys.owner(of: card(personal))?.id, "personal")
        XCTAssertNil(keys.owner(of: card(home + "/.codex-lab", codex: true)))
        XCTAssertNil(keys.owner(of: card(home + "/.claude-found")))
    }

    func testTheActiveAccountLeadsAndOtherAccountsFold() {
        let cards = [card(defaultClaude, active: [row(1, dot: .working)]), card(defaultCodex, codex: true),
                     card(work), card(workCodex, codex: true)]
        let folded = fold(cards, active: "work", claudeDir: work)
        XCTAssertEqual(folded?.cards.map { $0.id }, [NowGrouping.claudeCardId(dir: work),
                                                     NowGrouping.codexCardId(home: workCodex)])
        XCTAssertEqual(folded?.otherAccounts.count, 2)
        // The shared limit controls ride on the first card of each tool.
        XCTAssertEqual(folded?.cards.map { $0.showsControls }, [true, true])
    }

    func testAFolderNoAccountUsesStaysInFullAndWaitingSessionsDoNotKeepACardOpen() {
        // A session that needs you is in "Waiting for you" at the top (decision 4): its card folds like any other and
        // its line keeps the count.
        var waiting = card(defaultClaude)
        waiting.waitingCount = 2
        let cards = [card(work), waiting,
                     card(home + "/.codex-lab", codex: true, active: [row(2, dot: .working)]),
                     card(home + "/.claude-found", idle: [row(3, dot: .idle)]), card(defaultCodex, codex: true)]
        let folded = fold(cards, active: "work", claudeDir: work)
        XCTAssertEqual(folded?.cards.map { $0.id }, [NowGrouping.claudeCardId(dir: work),
                                                     NowGrouping.codexCardId(home: home + "/.codex-lab"),
                                                     NowGrouping.claudeCardId(dir: home + "/.claude-found")])
        XCTAssertEqual(folded?.otherAccounts.count, 2)
        XCTAssertEqual(folded?.otherAccounts.first, defaultClaude + " \u{00B7} 2 need you")
    }

    func testTheCodexFolderTheActiveAccountUsesIsShownInFullEvenWhenAnotherAccountOwnsIt() {
        // Personal has no Codex sign-in of its own: it runs Codex in ~/.codex, which is Main's (ux-2 #6).
        let cards = [card(personal), card(defaultCodex, codex: true, active: [row(1, dot: .working)]), card(defaultClaude)]
        let folded = fold(cards, active: "personal", claudeDir: personal, codexDir: defaultCodex)
        XCTAssertEqual(folded?.cards.map { $0.id }, [NowGrouping.claudeCardId(dir: personal),
                                                     NowGrouping.codexCardId(home: defaultCodex)])
        XCTAssertEqual(folded?.otherAccounts.count, 1)
    }

    func testACardCountsItsWaitingSessions() {
        XCTAssertNil(NowViewModel.waitingNote(0))
        XCTAssertEqual(NowViewModel.waitingNote(1), "1 needs you, above")
        XCTAssertEqual(NowViewModel.waitingNote(3), "3 need you, above")
        var one = card(work)
        one.waitingCount = 1
        XCTAssertEqual(one.waitingNote, "1 needs you, above")
        XCTAssertEqual(NowViewModel.otherAccountLine(one), work + " \u{00B7} 1 needs you")
    }

    func testAnAccountThatSharesDefaultsCodexHasNoCodexCardOfItsOwn() {
        let cards = [card(personal), card(defaultCodex, codex: true), card(defaultClaude)]
        let folded = fold(cards, active: "personal", claudeDir: personal)
        XCTAssertEqual(folded?.cards.map { $0.id }, [NowGrouping.claudeCardId(dir: personal)])
        XCTAssertEqual(folded?.otherAccounts.count, 2)
    }

    func testWithNoCardOfTheActiveAccountNothingFolds() {
        XCTAssertNil(fold([card(defaultClaude), card(defaultCodex, codex: true)], active: "work", claudeDir: work))
    }

    func testTheBusyAccountIsNamedOnTheFirstCardOnlyWhenTheActiveOneHasNoSession() {
        let busy = card(defaultClaude, active: [row(1, dot: .working)])
        let folded = fold([card(work), busy], active: "work", claudeDir: work)
        XCTAssertEqual(folded?.cards.first?.sessionsElsewhere,
                       "Your sessions are running in Main. Switch to Main to see them here.")
        let quietThere = fold([card(work, idle: [row(2, dot: .idle)]), busy], active: "work", claudeDir: work)
        XCTAssertNil(quietThere?.cards.first?.sessionsElsewhere)
        // Only idle sessions elsewhere: nothing is running there.
        let idleElsewhere = fold([card(work), card(defaultClaude, idle: [row(3, dot: .idle)])], active: "work",
                                 claudeDir: work)
        XCTAssertNil(idleElsewhere?.cards.first?.sessionsElsewhere)
    }

    func testCodexCardsNameTheirOwnerWithTwoOrMoreAccounts() {
        let path: (String) -> String = { $0.replacingOccurrences(of: "/Users/me", with: "~") }
        XCTAssertEqual(NowViewModel.codexCardName(home: defaultCodex, fallback: "Codex", accountCount: 3, keys: keys,
                                                  displayPath: path), "Codex \u{00B7} Main")
        XCTAssertEqual(NowViewModel.codexCardName(home: home + "/.codex-lab", fallback: "Codex", accountCount: 3,
                                                  keys: keys, displayPath: path), "Codex \u{00B7} ~/.codex-lab")
        XCTAssertEqual(NowViewModel.codexCardName(home: defaultCodex, fallback: "Codex", accountCount: 1, keys: keys,
                                                  displayPath: path), "Codex")
    }
}
