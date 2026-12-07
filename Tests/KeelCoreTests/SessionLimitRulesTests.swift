// SessionLimitRulesTests.swift
// Unit tests for the Session limits decision engine (pure: values in, pauses out) and its resume rules.
import XCTest
@testable import KeelCore

final class SessionLimitRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let utc = TimeZone(identifier: "UTC")!
    private let work = "/Users/me/.claude-work"
    private let home = "/Users/me/.codex"

    private func on(five: Int = 90, weekly: Int = 90, claude: Int = 0, codex: Int = 0) -> SessionLimitSettings {
        SessionLimitSettings(enabled: true, fiveHourPercent: five, weeklyPercent: weekly,
                             claudeBudgetUSD: claude, codexBudgetTokens: codex)
    }

    private func window(_ percent: Double, resetsIn seconds: TimeInterval? = 3_600) -> LimitWindow {
        LimitWindow(usedPercent: percent, resetsAt: seconds.map { now.addingTimeInterval($0) })
    }

    private func account(five: LimitWindow? = nil, weekly: LimitWindow? = nil, folder: String? = nil,
                         provider: LimitProvider = .claude, label: String = "") -> AccountLimitInput {
        AccountLimitInput(provider: provider, folder: folder ?? (provider == .claude ? work : home),
                          label: label, fiveHour: five, weekly: weekly)
    }

    private func evaluate(_ settings: SessionLimitSettings, limits: [AccountLimitInput] = [],
                          conversations: [ConversationInput] = [], resumes: ResumeState = .empty,
                          at time: Date? = nil) -> [LimitPause] {
        SessionLimitRules.evaluate(settings: settings, limits: limits, conversations: conversations,
                                   resumes: resumes, now: time ?? now, timeZone: utc)
    }

    // MARK: - Thresholds

    func testNothingWhenTheFeatureIsOff() {
        var settings = on()
        settings.enabled = false
        XCTAssertTrue(evaluate(settings, limits: [account(five: window(99))]).isEmpty)
    }

    func testFiveHourAtThresholdPauses() {
        let pauses = evaluate(on(), limits: [account(five: window(90))])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.kind, .fiveHour)
        XCTAssertEqual(pauses.first?.target, .claudeProfile(work))
        XCTAssertEqual(pauses.first?.tripped.count, 1)
    }

    func testJustUnderThresholdDoesNotPause() {
        XCTAssertTrue(evaluate(on(), limits: [account(five: window(89.4))]).isEmpty)
    }

    func testRoundedPercentIsWhatCounts() {
        // 89.6 shows as 90%, so it pauses at a 90 threshold.
        XCTAssertEqual(evaluate(on(), limits: [account(five: window(89.6))]).count, 1)
    }

    func testThresholdOffMeansNever() {
        XCTAssertTrue(evaluate(on(five: 0), limits: [account(five: window(100))]).isEmpty)
        XCTAssertEqual(evaluate(on(five: 0), limits: [account(five: window(100), weekly: window(95))]).first?.kind, .weekly)
    }

    func testWeeklyAloneSpeaksForWeekly() {
        let pauses = evaluate(on(), limits: [account(five: window(10), weekly: window(93, resetsIn: 86_400))])
        XCTAssertEqual(pauses.first?.kind, .weekly)
        XCTAssertTrue(pauses.first?.reason.contains("weekly") == true)
    }

    func testBothWindowsGiveOnePauseWordedForWeekly() {
        let pauses = evaluate(on(), limits: [account(five: window(95, resetsIn: 3_600), weekly: window(92, resetsIn: 86_400))])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.kind, .weekly)
        XCTAssertEqual(pauses.first?.tripped.map { $0.kind }, [.fiveHour, .weekly])
        // It lifts when the LAST window resets.
        XCTAssertEqual(pauses.first?.resetsAt, now.addingTimeInterval(86_400))
    }

    func testAWindowThatAlreadyResetIsIgnored() {
        XCTAssertTrue(evaluate(on(), limits: [account(five: window(99, resetsIn: -60))]).isEmpty)
    }

    func testUnknownResetTimeStillPausesAndLiftsNever() {
        let pauses = evaluate(on(), limits: [account(five: window(95, resetsIn: nil))])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertNil(pauses.first?.resetsAt)
    }

    func testOneUnknownResetMakesTheWholePauseOpenEnded() {
        let pauses = evaluate(on(), limits: [account(five: window(95, resetsIn: nil), weekly: window(95, resetsIn: 86_400))])
        XCTAssertNil(pauses.first?.resetsAt)
    }

    func testSeveralAccountsPauseSeparately() {
        let a = account(five: window(95), folder: "/Users/me/.claude", label: "Default")
        let b = account(five: window(20), folder: work, label: "Work")
        let c = account(five: window(96), folder: home, provider: .codex)
        let pauses = evaluate(on(), limits: [a, b, c])
        XCTAssertEqual(Set(pauses.map { $0.target }), [.claudeProfile("/Users/me/.claude"), .codexHome(home)])
        XCTAssertEqual(pauses.map { $0.id }, pauses.map { $0.id }.sorted())
    }

    func testTheReasonNamesToolAccountAndNumber() {
        let pauses = evaluate(on(), limits: [account(five: window(91, resetsIn: 3_600), label: "Work")])
        let reason = pauses.first?.reason ?? ""
        XCTAssertTrue(reason.contains("Claude Code (Work)"), reason)
        XCTAssertTrue(reason.contains("91%"), reason)
        XCTAssertTrue(reason.contains("Resume in Keel"), reason)
        // The agent already ended its turn: the words tell the user to send it a message.
        XCTAssertTrue(reason.contains("send a message to continue"), reason)
        XCTAssertFalse(reason.contains("\""))
    }

    // MARK: - Numbers that stopped being fresh (a paused agent sends nothing)

    func testNoResetTimeAndNumbersOlderThanTheWindowDoNotPause() {
        let old = now.addingTimeInterval(-6 * 3600)
        let input = AccountLimitInput(provider: .claude, folder: work, label: "",
                                      fiveHour: window(95, resetsIn: nil), weekly: window(95, resetsIn: nil), asOf: old)
        // The 5-hour window must have reset since (6 h > 5 h); the weekly one has not.
        let pauses = evaluate(on(), limits: [input])
        XCTAssertEqual(pauses.first?.tripped.map { $0.kind }, [.weekly])
    }

    func testNumbersOlderThanAWeekDoNotPauseAtAll() {
        let old = now.addingTimeInterval(-8 * 86_400)
        let input = AccountLimitInput(provider: .claude, folder: work, label: "",
                                      fiveHour: window(95, resetsIn: nil), weekly: window(95, resetsIn: nil), asOf: old)
        XCTAssertTrue(evaluate(on(), limits: [input]).isEmpty)
    }

    func testAKnownResetTimeIsNotAffectedByAge() {
        let old = now.addingTimeInterval(-6 * 3600)
        let input = AccountLimitInput(provider: .claude, folder: work, label: "",
                                      fiveHour: window(95, resetsIn: 600), weekly: nil, asOf: old)
        XCTAssertEqual(evaluate(on(), limits: [input]).count, 1)
    }

    func testTheCardSaysAsOfWhenTheNumbersAreMoreThanAnHourOld() {
        let fresh = AccountLimitInput(provider: .claude, folder: work, label: "", fiveHour: window(95),
                                      weekly: nil, asOf: now.addingTimeInterval(-600))
        XCTAssertFalse(evaluate(on(), limits: [fresh])[0].detail.contains("as of"))
        let stale = AccountLimitInput(provider: .claude, folder: work, label: "", fiveHour: window(95),
                                      weekly: nil, asOf: now.addingTimeInterval(-2 * 3600))
        XCTAssertTrue(evaluate(on(), limits: [stale])[0].detail.contains("as of"))
    }

    // MARK: - Notification key

    func testTheNotifyKeyDoesNotChangeWhenTheResetTimeJittersBySeconds() {
        let a = account(five: window(95, resetsIn: 3_600))
        let b = account(five: window(95, resetsIn: 3_600 + 7))
        XCTAssertEqual(evaluate(on(), limits: [a])[0].notifyKey, evaluate(on(), limits: [b])[0].notifyKey)
        // A genuinely different window (hours later) is a different key.
        let c = account(five: window(95, resetsIn: 3_600 + 18_000))
        XCTAssertNotEqual(evaluate(on(), limits: [a])[0].notifyKey, evaluate(on(), limits: [c])[0].notifyKey)
    }

    // MARK: - Budgets

    func testClaudeBudgetPausesOnlyThatConversation() {
        let busy = ConversationInput(provider: .claude, sessionId: "abc-1", label: "dunder", amount: 5.2)
        let calm = ConversationInput(provider: .claude, sessionId: "abc-2", label: "other", amount: 1.0)
        let pauses = evaluate(on(claude: 5), conversations: [busy, calm])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.target, .conversation(.claude, "abc-1"))
        XCTAssertEqual(pauses.first?.kind, .budget)
        XCTAssertEqual(pauses.first?.detail, "$5.20 of $5 budget")
        XCTAssertNil(pauses.first?.resetsAt)
    }

    func testCodexBudgetUsesTokens() {
        let c = ConversationInput(provider: .codex, sessionId: "0199-aa", label: "app", amount: 2_100_000)
        let pauses = evaluate(on(codex: 2_000_000), conversations: [c])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.detail, "2.1M of 2M tokens")
    }

    func testBudgetOffMeansNever() {
        let c = ConversationInput(provider: .claude, sessionId: "abc", amount: 500)
        XCTAssertTrue(evaluate(on(claude: 0), conversations: [c]).isEmpty)
    }

    func testBudgetForAnIdWithNothingSafeIsNotAPause() {
        let c = ConversationInput(provider: .claude, sessionId: "///", amount: 500)
        XCTAssertTrue(evaluate(on(claude: 5), conversations: [c]).isEmpty)
    }

    func testBudgetResumeIsPermanentForTheConversation() {
        let c = ConversationInput(provider: .claude, sessionId: "abc", label: "x", amount: 6)
        let first = evaluate(on(claude: 5), conversations: [c])
        let resumes = ResumeState().resuming(first[0], now: now)
        XCTAssertTrue(evaluate(on(claude: 5), conversations: [c], resumes: resumes,
                               at: now.addingTimeInterval(86_400 * 3)).isEmpty)
        // Another conversation over budget is still paused.
        let other = ConversationInput(provider: .claude, sessionId: "def", label: "y", amount: 9)
        XCTAssertEqual(evaluate(on(claude: 5), conversations: [c, other], resumes: resumes).count, 1)
    }

    // MARK: - Resume

    func testResumeHoldsUntilTheResetTime() {
        let input = account(five: window(95, resetsIn: 3_600))
        let pause = evaluate(on(), limits: [input])[0]
        let resumes = ResumeState().resuming(pause, now: now)
        XCTAssertTrue(evaluate(on(), limits: [input], resumes: resumes, at: now.addingTimeInterval(600)).isEmpty)
        XCTAssertEqual(resumes.windows[ResumeState.windowKey(pause.target, .fiveHour)]?.until, now.addingTimeInterval(3_600))
    }

    func testANewWindowAfterTheResetPausesAgain() {
        let input = account(five: window(95, resetsIn: 3_600))
        let resumes = ResumeState().resuming(evaluate(on(), limits: [input])[0], now: now)
        // Two hours later the window is a new one (new reset time) and is high again.
        let later = now.addingTimeInterval(7_200)
        let fresh = AccountLimitInput(provider: .claude, folder: work, label: "",
                                      fiveHour: LimitWindow(usedPercent: 92, resetsAt: later.addingTimeInterval(14_400)),
                                      weekly: nil)
        XCTAssertEqual(evaluate(on(), limits: [fresh], resumes: resumes, at: later).count, 1)
    }

    func testAMovedResetTimeOfMoreThanFiveMinutesIsANewWindow() {
        let input = account(five: window(95, resetsIn: 3_600))
        let resumes = ResumeState().resuming(evaluate(on(), limits: [input])[0], now: now)
        // Still before the old reset time, but the window now ends 20 minutes later: a different window.
        let moved = account(five: window(95, resetsIn: 3_600 + 1_200))
        XCTAssertEqual(evaluate(on(), limits: [moved], resumes: resumes, at: now.addingTimeInterval(60)).count, 1)
        // A small wobble (under 5 minutes) is the same window.
        let wobble = account(five: window(95, resetsIn: 3_600 + 120))
        XCTAssertTrue(evaluate(on(), limits: [wobble], resumes: resumes, at: now.addingTimeInterval(60)).isEmpty)
    }

    func testResumeWithUnknownResetHoldsUntilUsageFallsTenPointsUnder() {
        let input = account(five: window(95, resetsIn: nil))
        let pause = evaluate(on(), limits: [input])[0]
        let resumes = ResumeState().resuming(pause, now: now)
        XCTAssertNil(resumes.windows[ResumeState.windowKey(pause.target, .fiveHour)]?.until)
        // Still at or above 80: resumed.
        XCTAssertTrue(evaluate(on(), limits: [account(five: window(92, resetsIn: nil))], resumes: resumes).isEmpty)
        XCTAssertTrue(evaluate(on(), limits: [account(five: window(80, resetsIn: nil))], resumes: resumes).isEmpty)
        // Fell below 80, then climbed again: the resume is spent only once pruned; evaluate alone treats
        // a value under the line as "not resumed" and a value over the threshold as a pause.
        XCTAssertEqual(evaluate(on(), limits: [account(five: window(79, resetsIn: nil))], resumes: resumes).count, 0)
    }

    func testResumeCoversEveryWindowThatHeldThePause() {
        let input = account(five: window(95, resetsIn: 3_600), weekly: window(93, resetsIn: 86_400))
        let pause = evaluate(on(), limits: [input])[0]
        let resumes = ResumeState().resuming(pause, now: now)
        XCTAssertEqual(resumes.windows.count, 2)
        XCTAssertTrue(evaluate(on(), limits: [input], resumes: resumes).isEmpty)
    }

    func testResumeCoversItsLineAndLowerOnesButNotAHigherLineChosenLater() {
        // Paused at 91% with the line at 90, then Resume: no pause at 90 for the rest of the window.
        let at91 = account(five: window(91, resetsIn: 3_600))
        let pause = evaluate(on(five: 90), limits: [at91])[0]
        let resumes = ResumeState().resuming(pause, now: now)
        XCTAssertEqual(resumes.windows[ResumeState.windowKey(pause.target, .fiveHour)]?.threshold, 90)
        XCTAssertTrue(evaluate(on(five: 90), limits: [at91], resumes: resumes).isEmpty)
        XCTAssertTrue(evaluate(on(five: 85), limits: [at91], resumes: resumes).isEmpty, "a lower line is covered too")
        // The person then raises the line to 95: below it nothing pauses; reaching it pauses the same window again.
        XCTAssertTrue(evaluate(on(five: 95), limits: [at91], resumes: resumes).isEmpty)
        let at96 = account(five: window(96, resetsIn: 3_600))
        let again = evaluate(on(five: 95), limits: [at96], resumes: resumes, at: now.addingTimeInterval(600))
        XCTAssertEqual(again.count, 1)
        XCTAssertEqual(again.first?.tripped.first?.threshold, 95)
        // A resume with an unknown reset time follows the same rule.
        let noReset = evaluate(on(five: 90), limits: [account(five: window(91, resetsIn: nil))])[0]
        let noResetResume = ResumeState().resuming(noReset, now: now)
        XCTAssertTrue(evaluate(on(five: 90), limits: [account(five: window(93, resetsIn: nil))], resumes: noResetResume).isEmpty)
        XCTAssertEqual(evaluate(on(five: 95), limits: [account(five: window(95, resetsIn: nil))], resumes: noResetResume).count, 1)
    }

    func testAResumeSavedWithoutALineCoversAnyLine() {
        // Saved by an older Keel (no threshold): it covers the window whatever the line, as before.
        var resumes = ResumeState()
        resumes.windows[ResumeState.windowKey(.claudeProfile(work), .fiveHour)] =
            WindowResume(until: now.addingTimeInterval(3_600), at: now)
        XCTAssertTrue(evaluate(on(five: 95), limits: [account(five: window(97, resetsIn: 3_600))], resumes: resumes).isEmpty)
    }

    func testResumingFiveHourDoesNotCoverALaterWeeklyTrip() {
        let five = account(five: window(95, resetsIn: 3_600), weekly: window(50, resetsIn: 86_400))
        let resumes = ResumeState().resuming(evaluate(on(), limits: [five])[0], now: now)
        let both = account(five: window(95, resetsIn: 3_600), weekly: window(91, resetsIn: 86_400))
        let pauses = evaluate(on(), limits: [both], resumes: resumes)
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.tripped.map { $0.kind }, [.weekly])
    }

    // MARK: - pruned

    func testPrunedDropsAnEndedWindowResume() {
        var resumes = ResumeState()
        let target = PauseTarget.claudeProfile(work)
        resumes.windows[ResumeState.windowKey(target, .fiveHour)] = WindowResume(until: now.addingTimeInterval(60), at: now)
        let kept = SessionLimitRules.pruned(resumes, settings: on(), limits: [], conversations: [], now: now)
        XCTAssertEqual(kept.windows.count, 1)
        let later = SessionLimitRules.pruned(resumes, settings: on(), limits: [], conversations: [], now: now.addingTimeInterval(120))
        XCTAssertTrue(later.windows.isEmpty)
    }

    func testPrunedDropsAnUnknownResetResumeOnceUsageIsLow() {
        var resumes = ResumeState()
        let target = PauseTarget.claudeProfile(work)
        resumes.windows[ResumeState.windowKey(target, .fiveHour)] = WindowResume(until: nil, at: now)
        let high = [account(five: window(85, resetsIn: nil))]
        XCTAssertEqual(SessionLimitRules.pruned(resumes, settings: on(), limits: high, conversations: [], now: now).windows.count, 1)
        let low = [account(five: window(40, resetsIn: nil))]
        XCTAssertTrue(SessionLimitRules.pruned(resumes, settings: on(), limits: low, conversations: [], now: now).windows.isEmpty)
        // And after 8 days whatever the numbers say.
        XCTAssertTrue(SessionLimitRules.pruned(resumes, settings: on(), limits: high, conversations: [],
                                               now: now.addingTimeInterval(9 * 86_400)).windows.isEmpty)
    }

    func testPrunedKeepsARunningConversationAndRefreshesItsTimeHourly() {
        var resumes = ResumeState()
        let key = PauseTarget.conversation(.claude, "abc").id
        resumes.sessions[key] = now.addingTimeInterval(-600)
        let running = [ConversationInput(provider: .claude, sessionId: "abc", amount: 9)]
        let soon = SessionLimitRules.pruned(resumes, settings: on(claude: 5), limits: [], conversations: running, now: now)
        XCTAssertEqual(soon.sessions[key], now.addingTimeInterval(-600), "not rewritten every tick")
        let old = ResumeState(windows: [:], sessions: [key: now.addingTimeInterval(-7_200)])
        let refreshed = SessionLimitRules.pruned(old, settings: on(claude: 5), limits: [], conversations: running, now: now)
        XCTAssertEqual(refreshed.sessions[key], now)
    }

    func testPrunedForgetsAConversationNotSeenForADay() {
        let key = PauseTarget.conversation(.codex, "t1").id
        let resumes = ResumeState(windows: [:], sessions: [key: now.addingTimeInterval(-3 * 3_600)])
        XCTAssertNotNil(SessionLimitRules.pruned(resumes, settings: on(), limits: [], conversations: [], now: now).sessions[key])
        XCTAssertNil(SessionLimitRules.pruned(resumes, settings: on(), limits: [], conversations: [],
                                              now: now.addingTimeInterval(25 * 3_600)).sessions[key])
    }

    // MARK: - Which session is paused

    private func session(kind: ProcKind, configDir: String? = nil, codexHome: String? = nil,
                         conversationId: String? = nil) -> AgentSession {
        var s = AgentSession(pid: 10, startSec: 1, kind: kind, cwd: "/code/dunder", configDir: configDir,
                             rootBytes: 0, totalBytes: 0, cpuPercent: 0, mcpChildren: [],
                             helperCount: 0, helperBytes: 0, codexHome: codexHome)
        s.conversationId = conversationId
        return s
    }

    func testSessionTargetsForClaude() {
        let s = session(kind: .claudeCode, configDir: work + "/", conversationId: "abc")
        XCTAssertEqual(SessionLimitRules.targets(for: s, defaultClaudeDir: "/Users/me/.claude", defaultCodexHome: home),
                       [.claudeProfile(work), .conversation(.claude, "abc")])
        let plain = session(kind: .claudeCode)
        XCTAssertEqual(SessionLimitRules.targets(for: plain, defaultClaudeDir: "/Users/me/.claude", defaultCodexHome: home),
                       [.claudeProfile("/Users/me/.claude")])
    }

    func testSessionTargetsForCodexAndOthers() {
        let s = session(kind: .codex, codexHome: "/Users/me/.codex-work", conversationId: "t1")
        XCTAssertEqual(SessionLimitRules.targets(for: s, defaultClaudeDir: "/c", defaultCodexHome: home),
                       [.codexHome("/Users/me/.codex-work"), .conversation(.codex, "t1")])
        XCTAssertTrue(SessionLimitRules.targets(for: session(kind: .other), defaultClaudeDir: "/c", defaultCodexHome: home).isEmpty)
    }

    func testPauseForSessionMatchesProfileOrConversation() {
        let input = account(five: window(95), folder: work)
        let budget = ConversationInput(provider: .codex, sessionId: "t1", amount: 3_000_000)
        let pauses = evaluate(on(codex: 2_000_000), limits: [input], conversations: [budget])
        let claudeSession = session(kind: .claudeCode, configDir: work)
        XCTAssertEqual(SessionLimitRules.pause(for: claudeSession, in: pauses, defaultClaudeDir: "/d", defaultCodexHome: home)?.kind, .fiveHour)
        let codexSession = session(kind: .codex, conversationId: "t1")
        XCTAssertEqual(SessionLimitRules.pause(for: codexSession, in: pauses, defaultClaudeDir: "/d", defaultCodexHome: home)?.kind, .budget)
        let unrelated = session(kind: .claudeCode, configDir: "/Users/me/.claude-other")
        XCTAssertNil(SessionLimitRules.pause(for: unrelated, in: pauses, defaultClaudeDir: "/d", defaultCodexHome: home))
    }
}

// MARK: - Pause agents instead of using credits

final class PauseBeforeCreditsRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)   // 08:00 UTC
    private let utc = TimeZone(identifier: "UTC")!
    private let work = "/Users/me/.claude-work"
    private let home = "/Users/me/.codex"

    private func window(_ percent: Double, resetsIn seconds: TimeInterval? = 3_600) -> LimitWindow {
        LimitWindow(usedPercent: percent, resetsAt: seconds.map { now.addingTimeInterval($0) })
    }

    private func account(five: LimitWindow? = nil, weekly: LimitWindow? = nil, provider: LimitProvider = .claude,
                         label: String = "") -> AccountLimitInput {
        AccountLimitInput(provider: provider, folder: provider == .claude ? work : home, label: label,
                          fiveHour: five, weekly: weekly)
    }

    private var off: SessionLimitSettings { SessionLimitSettings(enabled: false) }

    private func evaluate(_ settings: SessionLimitSettings, _ limits: [AccountLimitInput], resumes: ResumeState = .empty,
                          credits: Bool = true, conversations: [ConversationInput] = []) -> [LimitPause] {
        SessionLimitRules.evaluate(settings: settings, limits: limits, conversations: conversations, resumes: resumes,
                                   now: now, timeZone: utc, pauseBeforeCredits: credits)
    }

    func testAUsedUpWindowPausesWhileTheNearLimitFeatureIsOff() {
        let pauses = evaluate(off, [account(five: window(100))])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.kind, .fiveHour)
        XCTAssertEqual(pauses.first?.threshold, Double(SessionLimitRules.creditsThreshold))
        XCTAssertEqual(pauses.first?.reason,
                       "Keel paused Claude Code: the 5-hour limit is used up, so agents would start using credits. "
                       + "Resume in Keel to keep going on credits, or wait until 9:00 am.")
    }

    func testCodexAndTheWeeklyWindowSayTheirOwnWords() {
        let pauses = evaluate(off, [account(weekly: window(103, resetsIn: 86_400), provider: .codex, label: "Work")])
        XCTAssertEqual(pauses.first?.kind, .weekly)
        XCTAssertEqual(pauses.first?.reason,
                       "Keel paused Codex (Work): the weekly limit is used up, so agents would start using credits. "
                       + "Resume in Keel to keep going on credits, or wait until Sat 8:00 am.")
    }

    func testNothingUnderOneHundredAndNothingWhenTheSwitchIsOff() {
        XCTAssertTrue(evaluate(off, [account(five: window(99.6))]).isEmpty, "99.6% still has room: not rounded")
        XCTAssertTrue(evaluate(off, [account(five: window(100))], credits: false).isEmpty)
        XCTAssertTrue(evaluate(off, [account(five: window(100, resetsIn: -60))]).isEmpty, "a window that reset is stale")
    }

    func testAnAccountKnownToHaveNoCreditsIsNotPausedBeforeCredits() {
        var broke = account(five: window(100), provider: .codex)
        broke.canContinueOnCredits = false
        XCTAssertTrue(evaluate(off, [broke]).isEmpty, "Codex stops at the limit by itself: nothing to prevent")
        var funded = broke
        funded.canContinueOnCredits = true
        XCTAssertEqual(evaluate(off, [funded]).first?.threshold, 100)
        var unknown = broke
        unknown.canContinueOnCredits = nil
        XCTAssertEqual(evaluate(off, [unknown]).first?.threshold, 100, "unknown (Claude Code): pause, as before")
        // The near-limit pause still holds the account at its own line.
        let near = evaluate(SessionLimitSettings(enabled: true, fiveHourPercent: 90, weeklyPercent: 90), [broke])
        XCTAssertEqual(near.count, 1)
        XCTAssertEqual(near.first?.threshold, 90)
        XCTAssertFalse(near.first?.reason.contains("credits") ?? true)
    }

    func testBudgetsStayOffWithOnlyTheCreditsSwitch() {
        let settings = SessionLimitSettings(enabled: false, claudeBudgetUSD: 5)
        let over = ConversationInput(provider: .claude, sessionId: "abc", amount: 9)
        XCTAssertTrue(evaluate(settings, [], conversations: [over]).isEmpty)
    }

    func testAResumeAtTheNearLineDoesNotCoverTheUsedUpLimit() {
        let settings = SessionLimitSettings(enabled: true, fiveHourPercent: 90, weeklyPercent: 90)
        let at92 = evaluate(settings, [account(five: window(92))])
        XCTAssertEqual(at92.first?.threshold, 90)
        XCTAssertFalse(at92.first?.reason.contains("credits") ?? true)
        let resumed = ResumeState().resuming(at92[0], now: now)
        XCTAssertTrue(evaluate(settings, [account(five: window(95))], resumes: resumed).isEmpty)
        // The limit is used up: a new stop, with its own notification key.
        let used = evaluate(settings, [account(five: window(100))], resumes: resumed)
        XCTAssertEqual(used.count, 1)
        XCTAssertEqual(used.first?.threshold, 100)
        XCTAssertNotEqual(used.first?.notifyKey, at92.first?.notifyKey)
        XCTAssertTrue(used.first?.notifyKey.hasSuffix("|credits") ?? false)
        // Resume at 100: it carries on with credits until the window resets.
        let again = resumed.resuming(used[0], now: now)
        XCTAssertTrue(evaluate(settings, [account(five: window(104))], resumes: again).isEmpty)
        // A new window (another reset time) at its limit pauses again.
        XCTAssertEqual(evaluate(settings, [account(five: window(100, resetsIn: 5 * 3_600))], resumes: again).count, 1)
    }

    func testTheUsedUpWindowSpeaksBeforeOneOnlyOverItsLine() {
        let settings = SessionLimitSettings(enabled: true, fiveHourPercent: 90, weeklyPercent: 90)
        let pauses = evaluate(settings, [account(five: window(100), weekly: window(92, resetsIn: 86_400))])
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses.first?.kind, .fiveHour)
        XCTAssertTrue(pauses.first?.reason.contains("used up") ?? false)
        XCTAssertEqual(pauses.first?.tripped.count, 2, "Resume covers both windows")
    }

    func testAResumeOfThePauseBeforeCreditsWithoutAResetTimeRearmsTenPointsUnderTheLimit() {
        let pauses = evaluate(off, [account(five: window(100, resetsIn: nil))])
        let resumed = ResumeState().resuming(pauses[0], now: now)
        let key = ResumeState.windowKey(.claudeProfile(work), .fiveHour)
        XCTAssertEqual(resumed.windows[key]?.threshold, 100)
        let high = SessionLimitRules.pruned(resumed, settings: off, limits: [account(five: window(92, resetsIn: nil))],
                                            conversations: [], now: now)
        XCTAssertNotNil(high.windows[key])
        let low = SessionLimitRules.pruned(resumed, settings: off, limits: [account(five: window(85, resetsIn: nil))],
                                           conversations: [], now: now)
        XCTAssertNil(low.windows[key])
    }
}

/// Two Claude folders of ONE account (its own folder and one the person counted as part of it), each with its own
/// numbers over the line (both were used lately): one limit, so one notification and one Resume that lets both go.
final class AccountFoldersResumeRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let personal = "/Users/me/.claude"
    private let work = "/Users/me/.claude-work"
    private let settings = SessionLimitSettings(enabled: true, fiveHourPercent: 90, weeklyPercent: 90,
                                                claudeBudgetUSD: 0, codexBudgetTokens: 0)

    private func input(_ folder: String, weekly percent: Double) -> AccountLimitInput {
        AccountLimitInput(provider: .claude, folder: folder, label: "", fiveHour: nil,
                          weekly: LimitWindow(usedPercent: percent, resetsAt: now.addingTimeInterval(86_400)))
    }

    private func decide(_ resumes: ResumeState = .empty) -> [LimitPause] {
        let decided = SessionLimitRules.evaluate(settings: settings,
                                                 limits: [input(personal, weekly: 92), input(work, weekly: 93)],
                                                 conversations: [], resumes: resumes, now: now)
        return SessionLimitRules.expandingAccountFolders(decided, groups: [[personal, work]],
                                                         guarded: ["claude:" + personal, "claude:" + work])
    }

    func testTwoFoldersOfOneAccountPausedOnTheirOwnAreAnnouncedOnce() {
        let pauses = decide()
        XCTAssertEqual(pauses.count, 2)
        XCTAssertTrue(pauses.allSatisfy { $0.sharedFrom == nil })
        XCTAssertEqual(Set(pauses.map { $0.notifyKey }).count, 1)
        XCTAssertEqual(SessionLimitNotices.fresh(pauses, announced: [:]).count, 1)
    }

    func testOneResumeLetsEveryFolderOfTheAccountGo() throws {
        let pauses = decide()
        let shown = try XCTUnwrap(pauses.first)
        let sources = SessionLimitRules.resumeSources(for: shown, in: pauses, groups: [[personal, work]])
        XCTAssertEqual(Set(sources.map { $0.id }), Set(pauses.map { $0.id }))
        var resumes = ResumeState()
        for source in sources { resumes = resumes.resuming(source, now: now) }
        // Nothing comes back, not even as a copy of the other folder's pause.
        XCTAssertTrue(decide(resumes).isEmpty)
    }

    func testResumeSourcesLeavesOtherAccountsAndBudgetsAlone() throws {
        let pauses = decide()
        let shown = try XCTUnwrap(pauses.first)
        // No group: only the pause itself.
        XCTAssertEqual(SessionLimitRules.resumeSources(for: shown, in: pauses, groups: []).map { $0.id }, [shown.id])
        // A budget pause is one conversation.
        let budget = LimitPause(target: .conversation(.claude, "s1"), provider: .claude, kind: .budget, value: 6,
                                threshold: 5, resetsAt: nil, tripped: [], title: "t", detail: "d", reason: "r",
                                notifyKey: "claude-session:s1")
        XCTAssertEqual(SessionLimitRules.resumeSources(for: budget, in: pauses + [budget],
                                                       groups: [[personal, work]]).map { $0.id }, [budget.id])
    }
}
