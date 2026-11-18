// SpendRulesTests.swift
// Usage credits: every branch of SpendRules (plan, near, at the limit, on credits for Claude and Codex, blocked by a
// stop or by Codex, the gateway's spend limit, the episode's start and end), the saved book, the words (SpendText)
// and the Config fields. All times are fixed; the calendar is UTC.
import XCTest
@testable import KeelCore

final class SpendRulesTests: XCTestCase {
    /// Wed 18 Nov 2026, 14:00 UTC.
    private let t0 = Date(timeIntervalSince1970: 1_795_010_400)
    /// 15:45 UTC the same day: the 5-hour window resets.
    private let resets = Date(timeIntervalSince1970: 1_795_016_700)
    /// Sat 21 Nov 2026, 09:00 UTC: the weekly window resets.
    private let weeklyResets = Date(timeIntervalSince1970: 1_795_251_600)
    private let claudeKey = "claude:/u/.claude"
    private let codexKey = "codex:/u/.codex"

    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    private func claude(_ five: Double, weekly: Double = 40, observed m: Double, sessions: [(String, Double, Double)] = [],
                        stops: [SpendStopSignal] = [], spend: ClaudeSpendLimit? = nil,
                        resetsAt: Date? = nil) -> SpendAccountInput {
        SpendAccountInput(key: claudeKey, provider: .claude,
                          fiveHour: LimitWindow(usedPercent: five, resetsAt: resetsAt ?? resets),
                          weekly: LimitWindow(usedPercent: weekly, resetsAt: weeklyResets), observedAt: at(m),
                          sessions: sessions.map { SpendSessionReading(id: $0.0, amount: $0.1, at: at($0.2)) },
                          stops: stops, spendLimit: spend)
    }

    private func codex(_ five: Double, observed m: Double, tokens: [(String, Double)] = [],
                       credits: CodexCredits? = CodexCredits(hasCredits: true, unlimited: false, balance: 412),
                       creditsAt: Double? = nil, reached: String? = nil) -> SpendAccountInput {
        SpendAccountInput(key: codexKey, provider: .codex,
                          fiveHour: LimitWindow(usedPercent: five, resetsAt: resets),
                          weekly: LimitWindow(usedPercent: 64, resetsAt: weeklyResets), observedAt: at(m),
                          sessions: tokens.map { SpendSessionReading(id: $0.0, amount: $0.1, at: at(m)) },
                          credits: credits, creditsAsOf: credits == nil ? nil : at(creditsAt ?? m),
                          limitReachedType: reached)
    }

    /// One tick: observe, then the verdict for the same input.
    private func step(_ book: inout SpendBook, _ input: SpendAccountInput, now m: Double,
                      pause: Double? = nil, paused: Set<String> = []) -> (events: [SpendEvent], plan: PlanState) {
        let o = SpendRules.observe(book: book, inputs: [input], now: at(m), paused: paused)
        book = o.book
        return (o.events, SpendRules.planState(book.accounts[input.key], input: input, pauseLine: pause, now: at(m)))
    }

    private func atLimit(_ window: SpendWindow = .fiveHour) -> PlanState {
        .nearLimit(window, usedPercent: 100, resetsAt: window == .weekly ? weeklyResets : resets)
    }

    // MARK: - Plan and near

    func testPlanAndTheNearLine() {
        var book = SpendBook()
        XCTAssertEqual(step(&book, claude(50, observed: 0), now: 0).plan, .plan)
        XCTAssertEqual(step(&book, claude(90, observed: 1), now: 1).plan, .nearLimit(.fiveHour, usedPercent: 90, resetsAt: resets))
        XCTAssertEqual(step(&book, claude(85, observed: 2), now: 2).plan, .plan)
        XCTAssertEqual(step(&book, claude(85, observed: 3), now: 3, pause: 80).plan,
                       .nearLimit(.fiveHour, usedPercent: 85, resetsAt: resets), "the Session limits pause line is lower")
        XCTAssertEqual(step(&book, claude(91, weekly: 95, observed: 4), now: 4).plan,
                       .nearLimit(.weekly, usedPercent: 95, resetsAt: weeklyResets), "the fuller window")
        XCTAssertEqual(step(&book, claude(92, weekly: 92, observed: 5), now: 5).plan,
                       .nearLimit(.weekly, usedPercent: 92, resetsAt: weeklyResets), "weekly wins a tie")
        let passed = claude(95, observed: 6, resetsAt: at(5))
        XCTAssertEqual(SpendRules.planState(nil, input: passed, pauseLine: nil, now: at(6)), .plan, "that window has reset")
        XCTAssertTrue(step(&book, claude(95, observed: 7), now: 7).events.isEmpty, "near is no notification")
    }

    // MARK: - Claude

    func testAtTheLimitWithoutGrowthIsAtTheLimit() {
        var book = SpendBook()
        let r = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        XCTAssertEqual(r.plan, atLimit())
        XCTAssertTrue(r.events.isEmpty)
        let s = book.accounts[claudeKey]
        XCTAssertEqual(s?.window, .fiveHour)
        XCTAssertEqual(s?.limitSince, at(0))
        XCTAssertEqual(s?.resetsAt, resets)
        XCTAssertEqual(s?.sessionAmounts, ["a": 5])
        XCTAssertEqual(step(&book, claude(100, observed: 10, sessions: [("a", 5, 10)]), now: 10).plan, atLimit())
    }

    func testCostGrowthAfterTheLimitIsUsageCredits() throws {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0), ("b", 2, -30)]), now: 0)
        let r = step(&book, claude(100, observed: 5, sessions: [("a", 5.8, 5), ("b", 2, -30)]), now: 5)
        guard case .onCredits(let info) = r.plan else { return XCTFail("\(r.plan)") }
        XCTAssertEqual(info.provider, .claude)
        XCTAssertEqual(info.window, .fiveHour)
        XCTAssertEqual(info.since, at(0))
        XCTAssertEqual(info.resetsAt, resets)
        XCTAssertEqual(info.estimatedUSD ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertNil(info.balance)
        XCTAssertEqual(r.events, [.creditsStarted(key: claudeKey, info: info)])

        let r2 = step(&book, claude(100, observed: 8, sessions: [("a", 6.2, 8), ("b", 2.5, 8)]), now: 8)
        guard case .onCredits(let info2) = r2.plan else { return XCTFail("\(r2.plan)") }
        XCTAssertEqual(info2.estimatedUSD ?? 0, 1.7, accuracy: 1e-9, "the sum of every conversation's rise")
        XCTAssertTrue(r2.events.isEmpty, "announced once per episode")
    }

    func testGrowthRightAfterTheLimitOnlyMovesTheBaseline() throws {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        let r = step(&book, claude(100, observed: 1, sessions: [("a", 5.5, 1)]), now: 1)
        XCTAssertEqual(r.plan, atLimit(), "a reply that was already on its way")
        XCTAssertEqual(book.accounts[claudeKey]?.sessionAmounts["a"], 5.5)
        let r2 = step(&book, claude(100, observed: 6, sessions: [("a", 5.75, 6)]), now: 6)
        guard case .onCredits(let info) = r2.plan else { return XCTFail("\(r2.plan)") }
        XCTAssertEqual(info.estimatedUSD ?? 0, 0.25, accuracy: 1e-9)
    }

    func testASessionThatStartedAfterTheLimitCountsFromZero() throws {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        var input = claude(100, observed: 4, sessions: [("a", 5, 4)])
        input.sessions.append(SpendSessionReading(id: "new", amount: 0.3, at: at(4), startedAt: at(3)))
        input.sessions.append(SpendSessionReading(id: "old", amount: 9, at: at(4)))   // no start time: a baseline only
        let r = step(&book, input, now: 4)
        guard case .onCredits(let info) = r.plan else { return XCTFail("\(r.plan)") }
        XCTAssertEqual(info.estimatedUSD ?? 0, 0.3, accuracy: 1e-9)
        XCTAssertEqual(book.accounts[claudeKey]?.sessionAmounts["old"], 9)
    }

    func testACounterThatFellOnlyMovesTheBaseline() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        XCTAssertEqual(step(&book, claude(100, observed: 5, sessions: [("a", 1, 5)]), now: 5).plan, atLimit())
        XCTAssertEqual(book.accounts[claudeKey]?.sessionAmounts["a"], 1)
    }

    func testAStopAfterTheLimitIsBlockedUntilWorkGoesOn() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        let stop = SpendStopSignal(kind: .limit(.fiveHour), at: at(1))
        let r = step(&book, claude(100, observed: 2, sessions: [("a", 5, 2)], stops: [stop]), now: 2)
        XCTAssertEqual(r.plan, .blocked(.limit(.fiveHour), resetsAt: resets))
        XCTAssertEqual(r.events, [.blocked(key: claudeKey, provider: .claude, reason: .limit(.fiveHour), resetsAt: resets)])
        XCTAssertTrue(step(&book, claude(100, observed: 3, sessions: [("a", 5, 3)], stops: [stop]), now: 3).events.isEmpty)
        // Credits were turned on: the conversation goes on after the stop.
        let r2 = step(&book, claude(100, observed: 9, sessions: [("a", 5.4, 9)], stops: [stop]), now: 9)
        XCTAssertTrue(r2.plan.isOnCredits)
        XCTAssertEqual(r2.events.count, 1)
        // A newer stop wins again (the credits ran out).
        let later = SpendStopSignal(kind: .spendLimit, at: at(12))
        XCTAssertEqual(step(&book, claude(100, observed: 12, sessions: [("a", 5.4, 12)], stops: [later]), now: 12).plan,
                       .blocked(.spendLimit, resetsAt: resets))
    }

    func testEachStopKindAndTheirTimes() {
        let cases: [(SpendStopKind, BlockReason)] = [(.limit(nil), .limit(.fiveHour)), (.limit(.weekly), .limit(.weekly)),
                                                     (.spendLimit, .spendLimit), (.billing, .billing)]
        for (kind, reason) in cases {
            var book = SpendBook()
            _ = step(&book, claude(100, observed: 0), now: 0)
            let r = step(&book, claude(100, observed: 1, stops: [SpendStopSignal(kind: kind, at: at(1))]), now: 1)
            XCTAssertEqual(r.plan, .blocked(reason, resetsAt: resets), "\(kind)")
        }
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0), now: 0)
        let early = SpendStopSignal(kind: .limit(.fiveHour), at: at(-10))
        XCTAssertEqual(step(&book, claude(100, observed: 1, stops: [early]), now: 1).plan, atLimit(), "long before the limit")
        let lagged = SpendStopSignal(kind: .limit(.fiveHour), at: at(-3))
        XCTAssertEqual(step(&book, claude(100, observed: 2, stops: [lagged]), now: 2).plan,
                       .blocked(.limit(.fiveHour), resetsAt: resets), "the status line lagged the stop")
        // No episode, no stop: a stop below the limit says nothing.
        var calm = SpendBook()
        XCTAssertEqual(step(&calm, claude(60, observed: 0, stops: [SpendStopSignal(kind: .limit(nil), at: at(0))]), now: 0).plan,
                       .plan)
    }

    func testTheEpisodeEndsWhenTheWindowResetsAndANewOneAnnouncesAgain() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        XCTAssertEqual(step(&book, claude(100, observed: 5, sessions: [("a", 6, 5)]), now: 5).events.count, 1)
        // 15:45 has passed; the last numbers still say 100% for the old window.
        let r = step(&book, claude(100, observed: 5, sessions: [("a", 6, 5)]), now: 110)
        XCTAssertEqual(r.plan, .plan)
        XCTAssertEqual(book.accounts[claudeKey]?.inEpisode, false)
        XCTAssertEqual(book.accounts[claudeKey]?.usdSinceLimit, 0)
        // The next window reaches its limit: a new episode, announced again.
        let next = at(400)
        _ = step(&book, claude(100, observed: 200, sessions: [("a", 9, 200)], resetsAt: next), now: 200)
        let r2 = step(&book, claude(100, observed: 210, sessions: [("a", 10, 210)], resetsAt: next), now: 210)
        XCTAssertTrue(r2.plan.isOnCredits)
        XCTAssertEqual(r2.events.count, 1)
    }

    func testAnEarlyResetEndsTheEpisodeButOlderNumbersDoNot() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 10), now: 10)
        _ = step(&book, claude(3, observed: 5), now: 11)
        XCTAssertEqual(book.accounts[claudeKey]?.inEpisode, true, "older numbers never move the state back")
        XCTAssertEqual(step(&book, claude(3, observed: 12, resetsAt: at(300)), now: 12).plan, .plan)
        XCTAssertEqual(book.accounts[claudeKey]?.inEpisode, false)
    }

    func testAStaleDipWithTheSameResetTimeKeepsTheEpisode() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        XCTAssertEqual(step(&book, claude(100, observed: 5, sessions: [("a", 6, 5)]), now: 5).events.count, 1)
        // Another session redraws with the 99% of its own last reply: same reset time, older numbers.
        let dip = step(&book, claude(99, observed: 6, sessions: [("a", 6.5, 6)]), now: 6)
        XCTAssertTrue(dip.plan.isOnCredits)
        XCTAssertTrue(dip.events.isEmpty)
        XCTAssertEqual(book.accounts[claudeKey]?.limitSince, at(0), "the same episode")
        XCTAssertEqual(book.accounts[claudeKey]?.usdSinceLimit ?? 0, 1.5, accuracy: 1e-9, "the estimate goes on")
        let back = step(&book, claude(100, observed: 7, sessions: [("a", 7, 7)]), now: 7)
        XCTAssertTrue(back.events.isEmpty, "no second \"now using credits\"")
        XCTAssertEqual(book.accounts[claudeKey]?.usdSinceLimit ?? 0, 2, accuracy: 1e-9)
        // Ten points or more under the limit with the same reset time: the window restarted early.
        XCTAssertEqual(step(&book, claude(88, observed: 8), now: 8).plan, .plan)
        XCTAssertEqual(book.accounts[claudeKey]?.inEpisode, false)
    }

    func testAWindowWithoutAResetTimeEndsItsEpisodeAfterItsLength() {
        func noReset(_ m: Double, amount: Double, at seen: Double) -> SpendAccountInput {
            SpendAccountInput(key: claudeKey, provider: .claude, fiveHour: LimitWindow(usedPercent: 100, resetsAt: nil),
                              weekly: LimitWindow(usedPercent: 40, resetsAt: weeklyResets), observedAt: at(m),
                              sessions: [SpendSessionReading(id: "a", amount: amount, at: at(seen))])
        }
        var book = SpendBook()
        _ = step(&book, noReset(0, amount: 5, at: 0), now: 0)
        XCTAssertEqual(book.accounts[claudeKey]?.inEpisode, true)
        XCTAssertTrue(step(&book, noReset(0, amount: 6, at: 10), now: 10).plan.isOnCredits)
        XCTAssertTrue(step(&book, noReset(0, amount: 6, at: 10), now: 299).plan.isOnCredits, "under 5 hours")
        // Nothing new for 5 hours (an idle or paused account sends nothing): that window has reset by now.
        let r = step(&book, noReset(0, amount: 6, at: 10), now: 300)
        XCTAssertEqual(r.plan, .plan, "not on credits, and not at the limit either")
        XCTAssertEqual(book.accounts[claudeKey]?.inEpisode, false)
        let stale = LimitWindow(usedPercent: 100, resetsAt: nil)
        XCTAssertNil(SpendRules.windowAtLimit(fiveHour: stale, weekly: nil, observedAt: at(0), now: at(300)))
        XCTAssertNotNil(SpendRules.windowAtLimit(fiveHour: stale, weekly: nil, observedAt: at(0), now: at(299)))
        XCTAssertNotNil(SpendRules.windowAtLimit(fiveHour: nil, weekly: stale, observedAt: at(0), now: at(300)),
                        "the weekly window lasts 7 days")
    }

    func testNothingIsAnnouncedWhileKeelPausesTheAccount() throws {
        var book = SpendBook()
        let paused: Set<String> = [claudeKey]
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0, paused: paused)
        // The agent made one more call after Keel's deny.
        let held = step(&book, claude(100, observed: 5, sessions: [("a", 5.6, 5)]), now: 5, paused: paused)
        XCTAssertTrue(held.events.isEmpty)
        XCTAssertEqual(held.plan, atLimit(), "not on credits: Keel holds it")
        XCTAssertEqual(book.accounts[claudeKey]?.creditsAnnounced, false)
        XCTAssertEqual(book.accounts[claudeKey]?.sessionAmounts["a"], 5.6, "only the baseline moved")
        // Resumed at the limit: work goes on with credits, and that is news.
        let resumed = step(&book, claude(100, observed: 9, sessions: [("a", 6, 9)]), now: 9)
        guard case .onCredits(let info) = resumed.plan else { return XCTFail("\(resumed.plan)") }
        XCTAssertEqual(info.estimatedUSD ?? 0, 0.4, accuracy: 1e-9)
        XCTAssertEqual(resumed.events, [.creditsStarted(key: claudeKey, info: info)])
    }

    func testTheSameWindowAtItsLimitAgainIsANewEpisode() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)]), now: 0)
        _ = step(&book, claude(100, observed: 5, sessions: [("a", 6, 5)]), now: 5)
        XCTAssertEqual(book.accounts[claudeKey]?.creditsAnnounced, true)
        let moved = resets.addingTimeInterval(5 * 3_600)
        _ = step(&book, claude(100, observed: 50, sessions: [("a", 6, 50)], resetsAt: moved), now: 50)
        let s = book.accounts[claudeKey]
        XCTAssertEqual(s?.limitSince, at(50))
        XCTAssertEqual(s?.resetsAt, moved)
        XCTAssertEqual(s?.creditsAnnounced, false)
        XCTAssertEqual(s?.usdSinceLimit, 0)
    }

    func testTheWeeklyLimitWinsOverTheFiveHourOne() {
        var book = SpendBook()
        _ = step(&book, claude(100, observed: 0), now: 0)
        XCTAssertEqual(book.accounts[claudeKey]?.window, .fiveHour)
        XCTAssertEqual(step(&book, claude(100, weekly: 100, observed: 3), now: 3).plan, atLimit(.weekly))
        XCTAssertEqual(book.accounts[claudeKey]?.window, .weekly)
        XCTAssertEqual(book.accounts[claudeKey]?.limitSince, at(0), "still the same episode")
    }

    // MARK: - Claude behind a gateway

    func testTheGatewaySpendLimit() throws {
        let over = ClaudeSpendLimit(usedPercent: 104, resetsAt: at(10_000), usedUSD: 52, limitUSD: 50, period: "month")
        XCTAssertEqual(SpendRules.planState(nil, input: claude(40, observed: 0, spend: over), pauseLine: nil, now: at(0)),
                       .blocked(.spendLimit, resetsAt: at(10_000)))
        let near = ClaudeSpendLimit(usedPercent: nil, resetsAt: nil, usedUSD: 46, limitUSD: 50, period: "month")
        XCTAssertEqual(SpendRules.planState(nil, input: claude(40, observed: 0, spend: near), pauseLine: nil, now: at(0)),
                       .nearLimit(.spendLimit, usedPercent: 92, resetsAt: nil))

        var book = SpendBook()
        let gateway = ClaudeSpendLimit(usedPercent: 84.2, resetsAt: nil, usedUSD: 42.1, limitUSD: 50, period: "month")
        _ = step(&book, claude(100, observed: 0, sessions: [("a", 5, 0)], spend: gateway), now: 0)
        let r = step(&book, claude(100, observed: 5, sessions: [("a", 6, 5)], spend: gateway), now: 5)
        guard case .onCredits(let info) = r.plan else { return XCTFail("\(r.plan)") }
        XCTAssertEqual(info.gateway, gateway)
    }

    // MARK: - Codex

    func testCodexTokensGrowingWithCreditsIsOnCreditsAndTheBalanceIsTracked() throws {
        var book = SpendBook()
        XCTAssertEqual(step(&book, codex(100, observed: 0, tokens: [("t", 1_000)]), now: 0).plan, atLimit())
        let r = step(&book, codex(100, observed: 5, tokens: [("t", 5_000)]), now: 5)
        guard case .onCredits(let info) = r.plan else { return XCTFail("\(r.plan)") }
        XCTAssertEqual(info.provider, .codex)
        XCTAssertEqual(info.balance, 412)
        XCTAssertEqual(info.balanceAsOf, at(5))
        XCTAssertEqual(info.creditsUsedSinceLimit, 0)
        XCTAssertEqual(info.creditsUsedThisHour, 0)
        XCTAssertFalse(info.unlimited)
        XCTAssertNil(info.estimatedUSD)
        XCTAssertEqual(r.events, [.creditsStarted(key: codexKey, info: info)])
        XCTAssertEqual(book.accounts[codexKey]?.tokensSinceLimit, 4_000)

        let low = CodexCredits(hasCredits: true, unlimited: false, balance: 400)
        guard case .onCredits(let i2) = step(&book, codex(100, observed: 8, tokens: [("t", 6_000)], credits: low), now: 8).plan
        else { return XCTFail() }
        XCTAssertEqual(i2.balance, 400)
        XCTAssertEqual(i2.creditsUsedSinceLimit, 12)
        XCTAssertEqual(i2.creditsUsedThisHour, 12)

        let lower = CodexCredits(hasCredits: true, unlimited: false, balance: 395)
        guard case .onCredits(let i3) = step(&book, codex(100, observed: 70, tokens: [("t", 7_000)], credits: lower), now: 70).plan
        else { return XCTFail() }
        XCTAssertEqual(i3.creditsUsedSinceLimit, 17)
        XCTAssertEqual(i3.creditsUsedThisHour, 5, "the drop at 14:08 is more than an hour old")
    }

    func testCodexBalanceFallingAloneIsEnough() {
        var book = SpendBook()
        _ = step(&book, codex(100, observed: 0), now: 0)
        let fell = CodexCredits(hasCredits: true, unlimited: false, balance: 410)
        XCTAssertTrue(step(&book, codex(100, observed: 0, credits: fell, creditsAt: 3), now: 3).plan.isOnCredits)
    }

    func testCodexWithoutCreditsStaysAtTheLimit() {
        var book = SpendBook()
        let none = CodexCredits(hasCredits: false, unlimited: false, balance: 0)
        _ = step(&book, codex(100, observed: 0, tokens: [("t", 1_000)], credits: none), now: 0)
        XCTAssertEqual(step(&book, codex(100, observed: 5, tokens: [("t", 2_000)], credits: none), now: 5).plan, atLimit())
    }

    func testCodexUnlimited() throws {
        var book = SpendBook()
        let unlimited = CodexCredits(hasCredits: false, unlimited: true, balance: nil)
        _ = step(&book, codex(100, observed: 0, tokens: [("t", 1_000)], credits: unlimited), now: 0)
        guard case .onCredits(let info) = step(&book, codex(100, observed: 5, tokens: [("t", 2_000)], credits: unlimited),
                                               now: 5).plan else { return XCTFail() }
        XCTAssertTrue(info.unlimited)
        XCTAssertNil(info.balance)
    }

    func testCodexTopUpIsNotUse() throws {
        var book = SpendBook()
        _ = step(&book, codex(100, observed: 0, tokens: [("t", 1_000)]), now: 0)
        _ = step(&book, codex(100, observed: 5, tokens: [("t", 2_000)]), now: 5)
        let topped = CodexCredits(hasCredits: true, unlimited: false, balance: 1_000)
        _ = step(&book, codex(100, observed: 6, tokens: [("t", 2_500)], credits: topped), now: 6)
        XCTAssertEqual(book.accounts[codexKey]?.creditsUsedSinceLimit, 0)
        let used = CodexCredits(hasCredits: true, unlimited: false, balance: 990)
        _ = step(&book, codex(100, observed: 7, tokens: [("t", 3_000)], credits: used), now: 7)
        XCTAssertEqual(book.accounts[codexKey]?.creditsUsedSinceLimit, 10)
    }

    func testCodexCreditsAreCarriedForward() throws {
        var book = SpendBook()
        _ = step(&book, codex(100, observed: 0, tokens: [("t", 1_000)]), now: 0)
        guard case .onCredits(let info) = step(&book, codex(100, observed: 5, tokens: [("t", 2_000)], credits: nil), now: 5).plan
        else { return XCTFail() }
        XCTAssertEqual(info.balance, 412, "the last credits Codex sent")
    }

    func testCodexReachedTypes() {
        let cases: [(String, BlockReason)] = [
            ("rate_limit_reached", .limit(.fiveHour)),
            ("workspace_owner_credits_depleted", .creditsUsedUp(.owner)),
            ("workspace_member_credits_depleted", .creditsUsedUp(.member)),
            ("workspace_owner_usage_limit_reached", .workspaceLimit(.owner)),
            ("workspace_member_usage_limit_reached", .workspaceLimit(.member)),
            ("credits_gone_v2", .creditsUsedUp(nil)),
            ("something_new", .limit(.fiveHour))
        ]
        for (type, reason) in cases {
            var book = SpendBook()
            let r = step(&book, codex(100, observed: 0, reached: type), now: 0)
            XCTAssertEqual(r.plan, .blocked(reason, resetsAt: resets), type)
            XCTAssertEqual(r.events, [.blocked(key: codexKey, provider: .codex, reason: reason, resetsAt: resets)], type)
        }
        // A plain limit stop while no window is at its limit any more is stale.
        XCTAssertEqual(SpendRules.planState(nil, input: codex(80, observed: 0, reached: "rate_limit_reached"),
                                            pauseLine: nil, now: at(0)), .plan)
        // Credits used up holds whatever the windows say.
        XCTAssertEqual(SpendRules.planState(nil, input: codex(80, observed: 0, reached: "workspace_owner_credits_depleted"),
                                            pauseLine: nil, now: at(0)), .blocked(.creditsUsedUp(.owner), resetsAt: nil))
        XCTAssertNil(BlockReason(codexReachedType: nil, window: .weekly))
        XCTAssertNil(BlockReason(codexReachedType: "  ", window: .weekly))
    }

    func testAWorkspaceStopUnderTheLimitNotifiesOncePerReasonAndWindow() {
        var book = SpendBook()
        let member = "workspace_member_usage_limit_reached"
        let r = step(&book, codex(80, observed: 0, reached: member), now: 0)
        XCTAssertEqual(r.plan, .blocked(.workspaceLimit(.member), resetsAt: nil))
        XCTAssertEqual(r.events, [.blocked(key: codexKey, provider: .codex, reason: .workspaceLimit(.member), resetsAt: nil)])
        XCTAssertTrue(step(&book, codex(81, observed: 1, reached: member), now: 1).events.isEmpty, "once")
        // Another reason is news; so is the same one in the next 5-hour window.
        XCTAssertEqual(step(&book, codex(81, observed: 2, reached: "workspace_member_credits_depleted"), now: 2).events.count, 1)
        var next = codex(5, observed: 400, reached: "workspace_member_credits_depleted")
        next.fiveHour = LimitWindow(usedPercent: 5, resetsAt: at(600))
        XCTAssertEqual(step(&book, next, now: 400).events.count, 1)
        // Keel holds the account: nothing.
        var held = SpendBook()
        XCTAssertTrue(step(&held, codex(80, observed: 0, reached: member), now: 0, paused: [codexKey]).events.isEmpty)
        XCTAssertNil(held.accounts[codexKey]?.outsideBlockCode)
    }

    // MARK: - The book

    func testUnchangedInputIsNoChangeAndOldAccountsAreForgotten() {
        let first = SpendRules.observe(book: SpendBook(), inputs: [claude(50, observed: 0)], now: at(0))
        XCTAssertTrue(first.changed)
        let second = SpendRules.observe(book: first.book, inputs: [claude(50, observed: 0)], now: at(1))
        XCTAssertFalse(second.changed, "nothing to save")
        let later = SpendRules.observe(book: second.book, inputs: [], now: at(9 * 24 * 60))
        XCTAssertTrue(later.book.accounts.isEmpty)
        XCTAssertTrue(later.changed)
    }

    func testTheSavedBookRoundTripsAndToleratesJunk() throws {
        var book = SpendBook()
        _ = step(&book, codex(100, observed: 0, tokens: [("t", 1_000)]), now: 0)
        _ = step(&book, codex(100, observed: 5, tokens: [("t", 2_000)],
                              credits: CodexCredits(hasCredits: true, unlimited: false, balance: 400)), now: 5)
        let data = try XCTUnwrap(SpendStore.encode(book))
        XCTAssertEqual(SpendStore.decode(data), book)
        XCTAssertEqual(SpendStore.decode(nil), SpendBook())
        XCTAssertEqual(SpendStore.decode(Data("nope".utf8)), SpendBook())
        let junk = #"{"accounts":{"a":{"provider":"nope"},"b":{"provider":"claude","window":"fiveHour","usdSinceLimit":"x"}}}"#
        let decoded = SpendStore.decode(Data(junk.utf8))
        XCTAssertNil(decoded.accounts["a"])
        XCTAssertEqual(decoded.accounts["b"]?.inEpisode, false, "half an episode is none")
        XCTAssertEqual(decoded.accounts["b"]?.usdSinceLimit, 0)

        var marked = SpendAccountState(provider: .codex)
        marked.outsideBlockCode = "workspace-member"
        marked.outsideBlockWindow = at(60)
        let kept = SpendStore.decode(SpendStore.encode(SpendBook(accounts: ["c": marked])))
        XCTAssertEqual(kept.accounts["c"]?.outsideBlockCode, "workspace-member", "a relaunch does not announce it again")
        XCTAssertEqual(kept.accounts["c"]?.outsideBlockWindow, at(60))

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "keel-spend-\(UUID().uuidString)"))
        let store = SpendStore(defaults: defaults)
        store.save(book)
        XCTAssertEqual(store.load(), book)

        // Token burn's "already announced" marks: kept until their window ends.
        store.saveBurnAnnounced(["t1": at(60), "t2": at(-1)])
        XCTAssertEqual(store.loadBurnAnnounced(now: at(0)), ["t1": at(60)])
        store.saveBurnAnnounced([:])
        XCTAssertEqual(store.loadBurnAnnounced(now: at(0)), [:])
    }

    func testBlockReasonCodesRoundTrip() {
        let all: [BlockReason] = [.limit(.fiveHour), .limit(.weekly), .spendLimit, .creditsUsedUp(nil), .creditsUsedUp(.owner),
                                  .creditsUsedUp(.member), .workspaceLimit(.owner), .workspaceLimit(.member), .billing]
        for reason in all { XCTAssertEqual(BlockReason(code: reason.code), reason) }
        XCTAssertNil(BlockReason(code: "?"))
    }
}

// MARK: - The words

final class SpendTextTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_795_010_400)          // Wed 14:00 UTC
    private let resets = Date(timeIntervalSince1970: 1_795_016_700)      // 15:45 UTC
    private let weeklyResets = Date(timeIntervalSince1970: 1_795_251_600) // Sat 09:00 UTC
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func testClock() {
        XCTAssertEqual(SpendText.clock(resets, calendar: calendar), "3:45 pm")
        XCTAssertEqual(SpendText.clock(at(60), calendar: calendar), "3 pm")
        XCTAssertEqual(SpendText.clock(at(-835), calendar: calendar), "12:05 am")
        XCTAssertEqual(SpendText.when(weeklyResets, now: t0, calendar: calendar), "Sat 9 am")
    }

    func testCardLines() {
        let now = at(20)
        let claude = CreditsInfo(provider: .claude, window: .fiveHour, since: at(10), resetsAt: resets, estimatedUSD: 4.2)
        XCTAssertEqual(SpendText.cardLine(.onCredits(claude), now: now, calendar: calendar),
                       "On usage credits \u{00B7} \u{2248} $4.20 since the 5-hour limit \u{00B7} resets 3:45 pm")
        let gateway = ClaudeSpendLimit(usedPercent: 84.2, resetsAt: nil, usedUSD: 42.1, limitUSD: 50, period: "month")
        var viaGateway = claude
        viaGateway.gateway = gateway
        XCTAssertEqual(SpendText.cardLine(.onCredits(viaGateway), now: now, calendar: calendar),
                       "On usage credits \u{00B7} $42.10 of $50 \u{00B7} resets 3:45 pm")
        let codex = CreditsInfo(provider: .codex, window: .fiveHour, since: at(10), resetsAt: resets, balance: 412,
                                creditsUsedSinceLimit: 50, creditsUsedThisHour: 38)
        XCTAssertEqual(SpendText.cardLine(.onCredits(codex), now: now, calendar: calendar),
                       "On credits \u{00B7} 412 left \u{00B7} 38 used this hour")
        var quiet = codex
        quiet.creditsUsedThisHour = 0
        XCTAssertEqual(SpendText.creditsLine(quiet, now: now, calendar: calendar), "On credits \u{00B7} 412 left \u{00B7} resets 3:45 pm")
        let unlimited = CreditsInfo(provider: .codex, window: .fiveHour, since: at(10), resetsAt: resets, unlimited: true)
        XCTAssertEqual(SpendText.creditsLine(unlimited, now: now, calendar: calendar),
                       "On credits \u{00B7} unlimited \u{00B7} resets 3:45 pm")
        var unlimitedUse = unlimited
        unlimitedUse.tokensSinceLimit = 1_234_000
        XCTAssertEqual(SpendText.creditsLine(unlimitedUse, now: now, calendar: calendar),
                       "On credits \u{00B7} unlimited \u{00B7} 1.2M tokens since the limit")
        // A balance Codex sent more than 10 minutes ago says when it was true.
        var oldBalance = quiet
        oldBalance.balanceAsOf = at(-10)
        XCTAssertEqual(SpendText.creditsLine(oldBalance, now: now, calendar: calendar),
                       "On credits \u{00B7} 412 left as of 1:50 pm \u{00B7} resets 3:45 pm")
        oldBalance.balanceAsOf = at(12)
        XCTAssertEqual(SpendText.creditsLine(oldBalance, now: now, calendar: calendar),
                       "On credits \u{00B7} 412 left \u{00B7} resets 3:45 pm", "8 minutes old: fresh enough")

        XCTAssertEqual(SpendText.cardLine(.blocked(.limit(.weekly), resetsAt: weeklyResets), now: now, calendar: calendar),
                       "Stopped at the weekly limit \u{00B7} resets Sat")
        XCTAssertEqual(SpendText.cardLine(.blocked(.limit(.fiveHour), resetsAt: resets), now: now, calendar: calendar),
                       "Stopped at the 5-hour limit \u{00B7} resets 3:45 pm")
        XCTAssertEqual(SpendText.cardLine(.blocked(.creditsUsedUp(nil), resetsAt: nil), now: now, calendar: calendar),
                       "Credits used up")
        XCTAssertEqual(SpendText.cardLine(.blocked(.creditsUsedUp(.member), resetsAt: nil), now: now, calendar: calendar),
                       "Workspace credits used up")
        XCTAssertEqual(SpendText.cardLine(.blocked(.workspaceLimit(.member), resetsAt: nil), now: now, calendar: calendar),
                       "Stopped at the limit your workspace set")
        XCTAssertEqual(SpendText.cardLine(.blocked(.spendLimit, resetsAt: Date(timeIntervalSince1970: 1_796_083_200)),
                                          now: now, calendar: calendar),
                       "Stopped at the monthly spend limit \u{00B7} resets Dec 1")
        XCTAssertEqual(SpendText.cardLine(.nearLimit(.fiveHour, usedPercent: 92, resetsAt: resets), now: now, calendar: calendar),
                       "Near the 5-hour limit \u{00B7} 92% used")
        XCTAssertEqual(SpendText.cardLine(.nearLimit(.weekly, usedPercent: 100, resetsAt: weeklyResets), now: now,
                                          calendar: calendar), "At the weekly limit \u{00B7} resets Sat")
        XCTAssertNil(SpendText.cardLine(.plan, now: now, calendar: calendar))
        XCTAssertEqual(SpendText.gatewayLine(ClaudeSpendLimit(usedPercent: 84.2, resetsAt: nil, usedUSD: 42.1, limitUSD: 50,
                                                              period: "month")), "$42.10 of $50 this month")
    }

    func testNotifications() {
        let now = at(20)
        let claude = CreditsInfo(provider: .claude, window: .fiveHour, since: at(10), resetsAt: resets, estimatedUSD: 0.8)
        XCTAssertEqual(SpendText.creditsNotice(claude, accountLabel: "Work", now: now, calendar: calendar),
                       SpendNotice(title: "Claude \u{00B7} Work is now using usage credits",
                                   body: "5-hour limit reached at 2:10 pm. Agents keep going on credits until 3:45 pm. \u{2248} $0.80 so far."))
        XCTAssertEqual(SpendText.creditsNotice(claude, accountLabel: "", now: now, calendar: calendar).title,
                       "Claude is now using usage credits")
        let codex = CreditsInfo(provider: .codex, window: .fiveHour, since: at(10), resetsAt: resets, balance: 412)
        XCTAssertEqual(SpendText.creditsNotice(codex, accountLabel: "Work", now: now, calendar: calendar),
                       SpendNotice(title: "Codex \u{00B7} Work is now using credits",
                                   body: "5-hour limit reached at 2:10 pm. Agents keep going on credits until 3:45 pm. 412 credits left."))
        let weekly = CreditsInfo(provider: .codex, window: .weekly, since: at(10), resetsAt: weeklyResets, unlimited: true)
        XCTAssertEqual(SpendText.creditsNotice(weekly, accountLabel: "", now: now, calendar: calendar).body,
                       "Weekly limit reached at 2:10 pm. Agents keep going on credits until Sat 9 am. Credits are unlimited.")
        XCTAssertEqual(SpendText.blockedNotice(provider: .claude, reason: .limit(.weekly), resetsAt: weeklyResets,
                                               accountLabel: "Work", now: now, calendar: calendar),
                       SpendNotice(title: "Claude \u{00B7} Work stopped at the weekly limit",
                                   body: "Agents wait until it resets Sat 9 am."))
    }

    func testNumbers() {
        XCTAssertEqual(SpendText.money(4.2), "$4.20")
        XCTAssertEqual(SpendText.money(0.8), "$0.80")
        XCTAssertEqual(SpendText.money(50), "$50")
        XCTAssertEqual(SpendText.money(42.1), "$42.10")
        XCTAssertEqual(SpendText.money(120.4), "$120")
        XCTAssertEqual(SpendText.money(-3), "$0.00")
        XCTAssertEqual(SpendText.count(412), "412")
        XCTAssertEqual(SpendText.count(2.5), "2.5")
        XCTAssertEqual(SpendText.count(3), "3")
    }
}

// MARK: - Config

final class SpendConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testDefaultsAndAnOldFile() throws {
        let configs = try [Config(), decode("{}"), decode(#"{"staleDays": 9}"#)]
        for config in configs {
            XCTAssertTrue(config.notifyCredits)
            XCTAssertTrue(config.notifyTokenBurn)
            XCTAssertFalse(config.pauseBeforeCredits)
            XCTAssertEqual(config.burnDollarsPerHour, 15)
            XCTAssertEqual(config.burnTokensPerHour, 1_000_000)
        }
        XCTAssertEqual(BurnSettings(config: Config()), BurnSettings(dollarsPerHour: 15, tokensPerHour: 1_000_000))
    }

    func testWrongTypesFallBackAndNumbersStayInRange() throws {
        let odd = try decode(#"{"notifyCredits":"yes","notifyTokenBurn":false,"pauseBeforeCredits":true,"burnDollarsPerHour":0.2,"burnTokensPerHour":5,"staleDays":9}"#)
        XCTAssertTrue(odd.notifyCredits)
        XCTAssertFalse(odd.notifyTokenBurn)
        XCTAssertTrue(odd.pauseBeforeCredits)
        XCTAssertEqual(odd.burnDollarsPerHour, 1)
        XCTAssertEqual(odd.burnTokensPerHour, 10_000)
        XCTAssertEqual(odd.staleDays, 9, "the other settings are kept")
        let big = try decode(#"{"burnDollarsPerHour":"x","burnTokensPerHour":2000000000000}"#)
        XCTAssertEqual(big.burnDollarsPerHour, 15)
        XCTAssertEqual(big.burnTokensPerHour, 1_000_000_000)
        XCTAssertEqual(Config(burnDollarsPerHour: .infinity).burnDollarsPerHour, 15)
    }

    func testRoundTrip() throws {
        let config = Config(notifyCredits: false, notifyTokenBurn: false, pauseBeforeCredits: true,
                            burnDollarsPerHour: 22.5, burnTokensPerHour: 2_000_000)
        let back = try JSONDecoder().decode(Config.self, from: try JSONEncoder().encode(config))
        XCTAssertEqual(back, config)
        XCTAssertEqual(back.burnDollarsPerHour, 22.5)
    }
}
