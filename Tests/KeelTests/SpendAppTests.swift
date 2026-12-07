// SpendAppTests.swift
// Tests for the app side of usage credits and sessions using tokens fast (Usage/SpendInputBuilder.swift, the plan line
// and the session row's extra line in Now/NowViewModel.swift, Settings/BurnThresholdSteps.swift). Pure: plain values in,
// values out; no AppModel, no view, no notification centre.
import XCTest
import KeelCore
@testable import Keel

final class SpendInputBuilderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let defaultClaude = "/Users/me/.claude"
    private let work = "/Users/me/.claude-work"
    private let codexHome = "/Users/me/.codex"

    private func status(_ id: String, folder: String, cost: Double?, at offset: TimeInterval = -30,
                        five: LimitWindow? = nil) -> StatusSnapshot {
        StatusSnapshot(sessionId: id, cwd: "/code/api", model: nil, contextPercent: nil, fiveHour: five, weekly: nil,
                       capturedAt: now.addingTimeInterval(offset), configDir: folder, costUSD: cost)
    }

    private func claudeSession(_ pid: Int32, folder: String?, conversation: String, cost: Double) -> AgentSession {
        var s = AgentSession(pid: pid, startSec: 1_799_990_000, kind: .claudeCode, cwd: "/code/api", configDir: folder,
                             rootBytes: 0, totalBytes: 0, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0)
        s.conversationId = conversation
        s.conversationAmount = cost
        return s
    }

    private func limits(_ folder: String, five: Double, asOf offset: TimeInterval) -> ProfileLimits {
        ProfileLimits(profileDir: folder, fiveHour: LimitWindow(usedPercent: five, resetsAt: now.addingTimeInterval(3_600)),
                      weekly: LimitWindow(usedPercent: 40, resetsAt: now.addingTimeInterval(86_400)),
                      asOf: now.addingTimeInterval(offset))
    }

    private func conversation(_ thread: String, home: String, tokens: Int?, weight: Double? = nil,
                              resumed: Bool = false) -> CodexConversationReading {
        CodexConversationReading(pid: 40, startSec: 1_799_995_000, home: home, threadId: thread, tokens: tokens,
                                 weight: weight, modified: now.addingTimeInterval(-10), resumed: resumed)
    }

    private func build(_ sources: SpendTickSources = SpendTickSources(), claude: [ProfileLimits] = [],
                       codex: CodexUsageReading? = nil, sessions: [AgentSession] = [],
                       shared: [String: String] = [:], hadWindows: Set<String> = []) -> SpendTickInputs {
        SpendInputBuilder.build(sources: sources, claudeLimits: claude, codexReading: codex, sessions: sessions,
                                defaultClaudeDir: defaultClaude, shared: shared, keysWithWindows: hadWindows, now: now)
    }

    /// Without a "Part of" link two folders are two accounts, even when they seem signed in to one login: each keeps
    /// its own numbers and conversations (DECISIONS: "Data per account only; guesses only warn").
    func testTwoAccountsWithoutALinkKeepTheirOwnNumbers() {
        var sources = SpendTickSources()
        sources.claudeStatuses = [status("a", folder: defaultClaude, cost: 1.5), status("b", folder: work, cost: 2.25)]
        let result = build(sources, claude: [limits(defaultClaude, five: 70, asOf: -300), limits(work, five: 80, asOf: -20)])
        XCTAssertEqual(Set(result.spend.map { $0.key }), ["claude:" + defaultClaude, "claude:" + work])
        XCTAssertEqual(result.spend.first { $0.key == "claude:" + defaultClaude }?.fiveHour?.usedPercent, 70)
        XCTAssertEqual(result.spend.first { $0.key == "claude:" + work }?.fiveHour?.usedPercent, 80)
        XCTAssertEqual(result.spend.first { $0.key == "claude:" + defaultClaude }?.sessions.map { $0.id }, ["a"])
    }

    func testAFolderCountedAsPartOfAnAccountIsThatAccountWithTheNewestNumbers() {
        var sources = SpendTickSources()
        sources.claudeStatuses = [status("a", folder: defaultClaude, cost: 1.5), status("b", folder: work, cost: 2.25)]
        let result = build(sources, claude: [limits(defaultClaude, five: 70, asOf: -300), limits(work + "/", five: 80, asOf: -20)],
                           sessions: [claudeSession(10, folder: work, conversation: "b", cost: 2.25)],
                           shared: [defaultClaude: defaultClaude, work: defaultClaude])
        XCTAssertEqual(result.spend.count, 1)
        let input = result.spend[0]
        XCTAssertEqual(input.key, "claude:" + defaultClaude)
        XCTAssertEqual(input.fiveHour?.usedPercent, 80, "the newest numbers of the account's folders")
        XCTAssertEqual(input.observedAt, now.addingTimeInterval(-20))
        XCTAssertEqual(input.sessions.map { $0.id }, ["a", "b"], "every conversation of both folders, once")
        XCTAssertEqual(input.sessions.first { $0.id == "b" }?.startedAt, Date(timeIntervalSince1970: 1_799_990_000))
        XCTAssertEqual(result.burn.count, 1)
        XCTAssertEqual(result.burn[0].sessions.map { $0.key }, ["b"], "burn looks at live sessions only")
        XCTAssertEqual(result.burn[0].sessions.first?.weight, 2.25)
        XCTAssertEqual(result.burn[0].sessions.first?.at, now.addingTimeInterval(-30), "when the status file was written")
        XCTAssertEqual(result.burn[0].fiveHour?.usedPercent, 80)
    }

    func testStopEventsOfTheAccountsFoldersBecomeStopSigns() {
        var sources = SpendTickSources()
        sources.claudeStopEvents = [
            SessionEvent(name: "StopFailure", sessionId: "a", cwd: nil, message: nil, time: now,
                         configDir: work, stopFailure: .limitWeekly),
            SessionEvent(name: "StopFailure", sessionId: "x", cwd: nil, message: nil, time: now,
                         configDir: "/Users/me/.claude-other", stopFailure: .limitSession)
        ]
        let result = build(sources, claude: [limits(work, five: 100, asOf: -10)])
        XCTAssertEqual(result.spend.first?.stops, [SpendStopSignal(kind: .limit(.weekly), at: now)])
    }

    func testAGatewayProfileWithOnlyASpendLimitStillGetsAnInput() {
        var sources = SpendTickSources()
        var snapshot = status("g", folder: work, cost: 3)
        snapshot.spendLimit = ClaudeSpendLimit(usedPercent: 84, resetsAt: nil, usedUSD: 42.1, limitUSD: 50, period: "month")
        sources.claudeStatuses = [snapshot]
        let result = build(sources)
        XCTAssertEqual(result.spend.count, 1)
        XCTAssertNil(result.spend.first?.fiveHour)
        XCTAssertEqual(result.spend.first?.spendLimit?.usedUSD, 42.1)
        XCTAssertEqual(result.spend.first?.observedAt, now.addingTimeInterval(-30))
    }

    func testClaudeWithoutRateLimitsBurnsByDollarsOnlyOnceAReplyCostSomething() {
        var sources = SpendTickSources()
        sources.claudeStatuses = [status("k", folder: work, cost: 0)]
        let live = [claudeSession(11, folder: work, conversation: "k", cost: 0)]
        XCTAssertTrue(build(sources, sessions: live).burn.isEmpty, "no reply yet: the numbers may still come")
        sources.claudeStatuses = [status("k", folder: work, cost: 0.4)]
        let result = build(sources, sessions: [claudeSession(11, folder: work, conversation: "k", cost: 0.4)])
        XCTAssertTrue(result.spend.isEmpty, "no windows: nothing can be past a limit")
        XCTAssertEqual(result.burn.count, 1)
        XCTAssertNil(result.burn.first?.fiveHour)
        XCTAssertEqual(result.burn.first?.observedAt, now)
    }

    func testWithoutPlanLimitsNeedsEvidenceThatTheAccountHasNoPlan() {
        var sources = SpendTickSources()
        sources.claudeStatuses = [status("k", folder: work, cost: 0.4)]
        let live = [claudeSession(11, folder: work, conversation: "k", cost: 0.4)]
        // A Claude login in the folder's .claude.json: a plan, even though this Claude Code sends no rate limits.
        sources.claudeHasLogin = [work: true]
        XCTAssertTrue(build(sources, sessions: live).burn.isEmpty, "no \"spending fast · about $X an hour\" on a plan")
        // The file was read whole and has no login: an API key, Bedrock or Vertex.
        sources.claudeHasLogin = [work: false]
        let api = build(sources, sessions: live, hadWindows: ["claude:" + work])
        XCTAssertEqual(api.burn.count, 1, "the login file wins over an older history")
        XCTAssertNil(api.burn.first?.fiveHour)
        // The file said nothing: only an account that never had windows counts.
        sources.claudeHasLogin = [:]
        XCTAssertTrue(build(sources, sessions: live, hadWindows: ["claude:" + work]).burn.isEmpty)
        XCTAssertEqual(build(sources, sessions: live).burn.count, 1)
    }

    func testCodexWithoutNumbersCountsAsNoPlanOnlyWhenItNeverHadAny() {
        var sources = SpendTickSources()
        sources.codexReadFolder = codexHome
        sources.codexConversations = [conversation("t1", home: codexHome, tokens: 50_000)]
        XCTAssertTrue(build(sources, hadWindows: ["codex:" + codexHome]).burn.isEmpty, "it had windows: a plan")
        // A reading kept from another folder says nothing about the folder read now.
        let elsewhere = CodexUsageReading(
            limits: ProfileLimits(profileDir: "/Users/me/.codex-work", fiveHour: LimitWindow(usedPercent: 10, resetsAt: nil),
                                  weekly: nil, asOf: now),
            planType: "plus", limitId: "codex", fiveMinutes: 300, weekMinutes: nil)
        let result = build(sources, codex: elsewhere)
        XCTAssertEqual(result.burn.map { $0.key }, ["codex:/Users/me/.codex-work"], "only the folder the numbers belong to")
        XCTAssertNotNil(result.burn.first?.fiveHour)
    }

    func testCodexCreditsAndConversationsOfTheFolderRead() {
        let reading = CodexUsageReading(
            limits: ProfileLimits(profileDir: codexHome + "/", fiveHour: LimitWindow(usedPercent: 100, resetsAt: now.addingTimeInterval(1_800)),
                                  weekly: nil, asOf: now.addingTimeInterval(-60)),
            planType: "plus", limitId: nil, fiveMinutes: 300, weekMinutes: nil,
            credits: CodexCredits(hasCredits: true, unlimited: false, balance: 412), creditsAsOf: now.addingTimeInterval(-90),
            limitReachedType: nil)
        var sources = SpendTickSources()
        sources.codexReadFolder = codexHome
        sources.codexConversations = [conversation("t1", home: codexHome, tokens: 1_000, weight: 4_500),
                                      conversation("t2", home: codexHome, tokens: 2_000, resumed: true),
                                      conversation("t3", home: "/Users/me/.codex-work", tokens: 9),
                                      conversation("t4", home: codexHome, tokens: nil)]
        let result = build(sources, codex: reading)
        XCTAssertEqual(result.spend.count, 1)
        let input = result.spend[0]
        XCTAssertEqual(input.key, "codex:" + codexHome)
        XCTAssertEqual(input.credits?.balance, 412)
        XCTAssertEqual(input.creditsAsOf, now.addingTimeInterval(-90))
        XCTAssertEqual(input.sessions.map { $0.id }, ["t1", "t2"])
        XCTAssertEqual(input.sessions.first?.amount, 1_000)
        XCTAssertNil(input.sessions.last?.startedAt, "a resumed conversation's totals include earlier runs")
        XCTAssertEqual(result.burn.first?.sessions.map { $0.weight }, [4_500, 2_000], "the weight, else the tokens")
    }

    func testCodexWithoutRateLimitsBurnsByTokensInTheFolderRead() {
        var sources = SpendTickSources()
        sources.codexReadFolder = codexHome
        sources.codexConversations = [conversation("t1", home: codexHome, tokens: 50_000)]
        let result = build(sources)
        XCTAssertTrue(result.spend.isEmpty)
        XCTAssertEqual(result.burn.count, 1)
        XCTAssertNil(result.burn.first?.fiveHour)
        XCTAssertEqual(result.burn.first?.key, "codex:" + codexHome)
    }

    func testAnotherCodexBucketGivesNothing() {
        let reading = CodexUsageReading(
            limits: ProfileLimits(profileDir: codexHome, fiveHour: LimitWindow(usedPercent: 10, resetsAt: nil),
                                  weekly: nil, asOf: now),
            planType: nil, limitId: "codex_other", fiveMinutes: nil, weekMinutes: nil)
        var sources = SpendTickSources()
        sources.codexReadFolder = codexHome
        sources.codexConversations = [conversation("t1", home: codexHome, tokens: 50_000)]
        let result = build(sources, codex: reading)
        XCTAssertTrue(result.spend.isEmpty)
        XCTAssertTrue(result.burn.isEmpty, "numbers exist, so it is not an account without limits")
    }
}

final class SpendWordsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testTheTooltipLineSaysOnCreditsInWords() {
        let claude = CreditsInfo(provider: .claude, window: .fiveHour, since: now, resetsAt: nil, estimatedUSD: 4.2)
        XCTAssertEqual(SpendWords.tooltipLine(name: "Claude \u{00B7} Work", state: .onCredits(claude)),
                       "Claude \u{00B7} Work: on usage credits (\u{2248} $4.20)")
        let none = CreditsInfo(provider: .claude, window: .weekly, since: now, resetsAt: nil, estimatedUSD: 0)
        XCTAssertEqual(SpendWords.tooltipLine(name: "Claude", state: .onCredits(none)), "Claude: on usage credits")
        let codex = CreditsInfo(provider: .codex, window: .fiveHour, since: now, resetsAt: nil, balance: 412)
        XCTAssertEqual(SpendWords.tooltipLine(name: "Codex", state: .onCredits(codex)), "Codex: on credits (412 left)")
        XCTAssertNil(SpendWords.tooltipLine(name: "Codex", state: .plan))
        XCTAssertNil(SpendWords.tooltipLine(name: "Codex", state: .blocked(.creditsUsedUp(nil), resetsAt: nil)))
    }

    func testNotificationIds() {
        XCTAssertEqual(SpendWords.creditsNotificationId(accountKey: "claude:/Users/me/.claude", windowStart: now),
                       "credits:claude:/Users/me/.claude:1800000000")
        XCTAssertEqual(SpendWords.burnNotificationId(pid: 12, startSec: 345), "burn:12:345")
        XCTAssertEqual(SpendWords.burnTone(.usingFast), .warn)
        XCTAssertEqual(SpendWords.burnTone(.runningOutSoon), .crit)
    }
}

final class PlanLineTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func testOnThePlanThereIsNoLine() {
        XCTAssertNil(NowViewModel.planLine(nil, now: now, calendar: utc))
        XCTAssertNil(NowViewModel.planLine(.plan, now: now, calendar: utc))
    }

    func testNearALimitIsAmber() {
        let line = NowViewModel.planLine(.nearLimit(.fiveHour, usedPercent: 92, resetsAt: nil), now: now, calendar: utc)
        XCTAssertEqual(line, PlanLineModel(text: "Near the 5-hour limit \u{00B7} 92% used", tone: .warn, showsCreditsSymbol: false))
    }

    func testOnCreditsIsAmberWithTheCreditSymbol() {
        let info = CreditsInfo(provider: .codex, window: .fiveHour, since: now, resetsAt: now.addingTimeInterval(3_600),
                               balance: 412, creditsUsedThisHour: 38)
        XCTAssertEqual(NowViewModel.planLine(.onCredits(info), now: now, calendar: utc),
                       PlanLineModel(text: "On credits \u{00B7} 412 left \u{00B7} 38 used this hour", tone: .warn,
                                     showsCreditsSymbol: true))
        let claude = CreditsInfo(provider: .claude, window: .fiveHour, since: now,
                                 resetsAt: now.addingTimeInterval(2 * 3_600 + 45 * 60), estimatedUSD: 4.2)
        XCTAssertEqual(NowViewModel.planLine(.onCredits(claude), now: now, calendar: utc)?.text,
                       "On usage credits \u{00B7} \u{2248} $4.20 since the 5-hour limit \u{00B7} resets 10:45 am")
    }

    func testStoppedIsRed() {
        let line = NowViewModel.planLine(.blocked(.creditsUsedUp(nil), resetsAt: nil), now: now, calendar: utc)
        XCTAssertEqual(line, PlanLineModel(text: "Credits used up", tone: .crit, showsCreditsSymbol: false))
        let weekly = NowViewModel.planLine(.blocked(.limit(.weekly), resetsAt: now.addingTimeInterval(86_400)),
                                           now: now, calendar: utc)
        XCTAssertEqual(weekly?.tone, .crit)
        XCTAssertTrue(weekly?.text.hasPrefix("Stopped at the weekly limit \u{00B7} resets ") ?? false)
    }
}

final class SessionRowExtraLineTests: XCTestCase {
    private func row(subagent: String? = nil, stuck: Bool = false, burn: String? = nil, tone: Tone? = nil) -> SessionRowModel {
        SessionRowModel(id: 1, pid: 1, name: "api", subtitle: "", help: "", dot: .working, statusWord: "Working",
                        contextText: nil, contextFraction: nil, contextTone: .neutral, amountText: nil,
                        amountFraction: nil, budgetPauseId: nil, subagentLine: subagent, subagentStuck: stuck,
                        burnLine: burn, burnTone: tone)
    }

    func testAStuckSubagentWinsThenTheBurnLineThenTheSubagentsAtWork() {
        XCTAssertNil(row().extraLine)
        XCTAssertEqual(row(subagent: "2 subagents working").extraLine?.tone, .neutral)
        let burn = row(subagent: "2 subagents working", burn: "Using your 5-hour limit fast \u{00B7} 18% in 15 min", tone: .warn)
        XCTAssertEqual(burn.extraLine?.text, "Using your 5-hour limit fast \u{00B7} 18% in 15 min")
        XCTAssertEqual(burn.extraLine?.tone, .warn)
        let red = row(burn: "At this pace the 5-hour limit runs out around 3:40 pm", tone: .crit)
        XCTAssertEqual(red.extraLine?.tone, .crit)
        let stuck = row(subagent: "1 subagent may be stuck \u{00B7} 14 min", stuck: true, burn: "fast", tone: .crit)
        XCTAssertEqual(stuck.extraLine?.text, "1 subagent may be stuck \u{00B7} 14 min")
        XCTAssertEqual(stuck.extraLine?.tone, .warn)
    }
}

final class BurnThresholdStepsTests: XCTestCase {
    func testStepsGoToTheNextChoiceAndStopAtTheEnds() {
        let dollars = BurnThresholdSteps.dollarChoices
        XCTAssertEqual(BurnThresholdSteps.step(15, in: dollars, by: 1), 25)
        XCTAssertEqual(BurnThresholdSteps.step(15, in: dollars, by: -1), 10)
        XCTAssertNil(BurnThresholdSteps.step(5, in: dollars, by: -1))
        XCTAssertNil(BurnThresholdSteps.step(100, in: dollars, by: 1))
        // A hand-edited value between two choices steps to the nearest one in that direction.
        XCTAssertEqual(BurnThresholdSteps.step(20, in: dollars, by: 1), 25)
        XCTAssertEqual(BurnThresholdSteps.step(20, in: dollars, by: -1), 15)
        XCTAssertNil(BurnThresholdSteps.step(15, in: dollars, by: 0))
        XCTAssertEqual(BurnThresholdSteps.step(1_000_000, in: BurnThresholdSteps.tokenChoices, by: 1), 2_000_000)
        XCTAssertTrue(BurnThresholdSteps.dollarChoices.contains(Config.defaultBurnDollarsPerHour))
        XCTAssertTrue(BurnThresholdSteps.tokenChoices.contains(Double(Config.defaultBurnTokensPerHour)))
    }

    func testTheValuesReadAsAnAmountAnHour() {
        XCTAssertEqual(BurnThresholdSteps.dollarsText(15), "$15 an hour")
        XCTAssertEqual(BurnThresholdSteps.tokensText(1_000_000), "1M tokens an hour")
        XCTAssertEqual(BurnThresholdSteps.tokensText(250_000), "250K tokens an hour")
    }
}
