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

    func testTheUsageKeyFollowsTheHistoryAndSharedLogins() {
        let work = NowGrouping.claudeCardId(dir: "/Users/me/.claude-work")
        let shared = ["/Users/me/.claude-work": "/Users/me/.claude"]
        XCTAssertEqual(NowGrouping.usageKey(cardId: work, shared: [:]), "claude:/Users/me/.claude-work")
        XCTAssertEqual(NowGrouping.usageKey(cardId: work, shared: shared), "claude:/Users/me/.claude", "one login, one account")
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

// MARK: - Two folders, one Claude login: one card

final class NowCardMergeTests: XCTestCase {
    private func row(_ id: Int, idle: Bool = false) -> SessionRowModel {
        SessionRowModel(id: Int32(id), pid: Int32(id), name: "s\(id)", subtitle: "", help: "", dot: idle ? .idle : .working,
                        statusWord: idle ? "Idle" : "Working", contextText: nil, contextFraction: nil,
                        contextTone: .neutral, amountText: nil, amountFraction: nil, budgetPauseId: nil,
                        subagentLine: nil, subagentStuck: false, burnLine: nil, burnTone: nil)
    }

    private func card(_ id: String, name: String, meters: Bool, active: [SessionRowModel] = [],
                      idle: [SessionRowModel] = [], controls: Bool = false) -> AccountCardModel {
        let meter = AccountMeterModel(id: "five", window: "5-hour", percentText: "100%", fraction: 1, tone: .neutral,
                                      pauseAt: nil, resetText: "resets 12:50 pm", spoken: "5-hour: 100% used")
        return AccountCardModel(id: id, isCodex: false, name: name, usageKey: "claude:/Users/me/.claude-personal",
                                badge: AgentBadge(letter: "C", style: .filled), meters: meters ? [meter] : [],
                                offersTurnOn: false, showsControls: controls, pauseLabel: "", pauseEntries: [],
                                budgetLabel: "", budgetEntries: [], showsUsage: true, usageExpanded: false,
                                activeRows: active, idleRows: idle, idleOpen: false, idleTitle: "\(idle.count) idle")
    }

    func testTheCardWithNumbersLeadsAndBothNamesAndAllSessionsAreKept() {
        let personal = card("claude:personal", name: "Claude \u{00B7} Personal", meters: true,
                            idle: [row(1, idle: true)], controls: true)
        let other = card("claude:default", name: "Claude \u{00B7} Default", meters: false,
                         active: [row(2)], idle: [row(3, idle: true)])
        let merged = NowViewModel.merged(personal, with: other, label: "Default")
        XCTAssertEqual(merged.id, "claude:personal")
        XCTAssertEqual(merged.name, "Claude \u{00B7} Personal & Default")
        XCTAssertEqual(merged.meters.count, 1)
        XCTAssertTrue(merged.showsControls)
        XCTAssertEqual(merged.activeRows.map { $0.id }, [2])
        XCTAssertEqual(merged.idleRows.map { $0.id }, [1, 3])
        XCTAssertEqual(merged.idleTitle, "2 idle")
    }

    func testWhenOnlyTheSecondHasNumbersItLeadsButTheNamesKeepTheirOrder() {
        let first = card("claude:default", name: "Claude \u{00B7} Default", meters: false, controls: true)
        let second = card("claude:personal", name: "Claude \u{00B7} Personal", meters: true)
        let merged = NowViewModel.merged(first, with: second, label: "Personal")
        XCTAssertEqual(merged.id, "claude:personal")
        XCTAssertEqual(merged.meters.count, 1)
        XCTAssertEqual(merged.name, "Claude \u{00B7} Default & Personal")
        XCTAssertTrue(merged.showsControls)
    }
}
