// NotificationTargetTests.swift
// Tests for where a click on a banner leads (`NotificationTarget.forId`, Store/AppModel+Actions.swift), and for the
// ids the app layer and KeelCore must agree on (the Notifier's prefixes, the guard rows of Settings), and for the
// menu bar's usage numbers (UsageProvider). Pure: no AppModel, no notification centre.
import XCTest
import KeelCore
@testable import Keel

final class NotificationTargetTests: XCTestCase {

    private func target(_ id: String, memoryPaused: Bool = false) -> NotificationTarget {
        NotificationTarget.forId(id, memoryPaused: memoryPaused)
    }

    func testNeedsAndFinishedNameTheSession() {
        XCTAssertEqual(target("needs:123:1700000000"), .session(pid: 123, startSec: 1_700_000_000))
        XCTAssertEqual(target("finished:7:42"), .session(pid: 7, startSec: 42))
    }

    func testAStuckSubagentLeadsToItsParentSession() {
        XCTAssertEqual(target("stuck:10:510:ab12"), .session(pid: 10, startSec: 510))
        XCTAssertEqual(target("stuck:10:510:agent_1-x"), .session(pid: 10, startSec: 510))
    }

    func testAMalformedSessionIdFallsBackToTheNowTab() {
        for id in ["needs:", "needs:12", "needs:x:1", "needs:1:2:3", "finished:1:-2", "needs:99999999999:1",
                   "stuck:10:510", "stuck:x:510:a", "stuck:10:510:a b", "stuck:10:510:"] {
            XCTAssertEqual(target(id), .nowTab, id)
        }
    }

    func testMemoryIdsOpenTheMemoryTabUnlessAgentsAreHeld() {
        XCTAssertEqual(target("leak:123"), .memoryTab)
        XCTAssertEqual(target("pressure-warning"), .memoryTab)
        XCTAssertEqual(target("pressure-critical"), .memoryTab)
        // The "Agents paused" notification reuses the pressure ids: its Resume now is on the Now tab.
        XCTAssertEqual(target("pressure-critical", memoryPaused: true), .nowTab)
        XCTAssertEqual(target("pressure-warning", memoryPaused: true), .nowTab)
        XCTAssertEqual(target("leak:123", memoryPaused: true), .memoryTab, "a leak is about one process, not the hold")
    }

    func testTheOtherKinds() {
        XCTAssertEqual(target("update:1.2.3"), .settings)
        XCTAssertEqual(target(AskRules.notificationId(for: "0f3a")), .nowTab)
        XCTAssertEqual(target("limitreset:claude:/Users/me/.claude:1700000000"), .nowTab)
        XCTAssertEqual(target(Notifier.limitPausePrefix + "claude:/Users/me/.claude"), .nowTab)
    }

    func testCreditsOpenTheNowTabAndAFastSessionLeadsToItsTerminal() {
        let credits = SpendWords.creditsNotificationId(accountKey: "claude:/Users/me/.claude",
                                                       windowStart: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(target(credits), .nowTab)
        XCTAssertEqual(target("credits:codex:/Users/me/.codex:1700000000"), .nowTab)
        XCTAssertEqual(target(SpendWords.burnNotificationId(pid: 12, startSec: 345)), .session(pid: 12, startSec: 345))
        for id in ["burn:", "burn:12", "burn:x:1", "burn:1:2:3"] {
            XCTAssertEqual(target(id), .nowTab, id)
        }
    }

    func testAnythingElseShowsThePanelAsItIs() {
        for id in ["idle", "awake-paused", "awake-slept", "lid-leftover", "lid-check", "account-switch", "test:17", ""] {
            XCTAssertEqual(target(id), .panel, id)
        }
    }
}

final class NotificationIdAgreementTests: XCTestCase {

    func testTheNotifierAndKeelCoreUseTheSamePrefixes() {
        // The Allow / Deny buttons strip `Notifier.askPrefix` from the id that AskRules built.
        XCTAssertEqual(Notifier.askPrefix, AskRules.notificationPrefix)
        XCTAssertEqual(AskRules.notificationId(for: "abc"), Notifier.askPrefix + "abc")
        // The Resume button strips `Notifier.limitPausePrefix` and hands the rest on as the pause's id, which
        // `AppModel.resumeLimitPause(id:)` looks up.
        let pause = LimitPause(target: .claudeProfile("/Users/me/.claude"), provider: .claude, kind: .weekly,
                               value: 93, threshold: 90, resetsAt: nil, tripped: [], title: "Claude",
                               detail: "Weekly at 93%", reason: "Weekly limit.", notifyKey: "k")
        let id = SessionLimitNotices.notificationId(for: pause)
        XCTAssertTrue(id.hasPrefix(Notifier.limitPausePrefix))
        XCTAssertEqual(String(id.dropFirst(Notifier.limitPausePrefix.count)), pause.id)
    }

    func testEveryKindThatNeedsThePersonNowIsTimeSensitive() {
        XCTAssertEqual(NotificationUrgency.forId(AskRules.notificationId(for: "abc")), .timeSensitive)
        XCTAssertTrue(NoticeLevels.rightAwayPrefixes.contains(AskRules.notificationPrefix))
        XCTAssertTrue(NoticeLevels.rightAwayPrefixes.contains(Notifier.limitPausePrefix))
        XCTAssertEqual(NotificationUrgency.forId(AppModel.pressureNotificationId(critical: true)), .timeSensitive)
        XCTAssertEqual(NotificationUrgency.forId(AppModel.pressureNotificationId(critical: false)), .active)
        // Decision 5 (2026-12-07): a stuck subagent, "using tokens fast" and credits are Later: a silent banner.
        XCTAssertEqual(NotificationUrgency.forId(SubagentText.notificationPrefix + "12:345:ab12"), .active)
        XCTAssertEqual(NotificationUrgency.forId(SpendWords.burnNotificationId(pid: 12, startSec: 345)), .active)
        XCTAssertEqual(NotificationUrgency.forId(SpendWords.creditsNotificationId(
            accountKey: "codex:/Users/me/.codex", windowStart: Date(timeIntervalSince1970: 1_700_000_000))), .active)
    }

    func testTheUsageStatsKnowTheNewNotificationKinds() {
        XCTAssertEqual(AnalyticsRules.notificationKind(forId: SpendWords.burnNotificationId(pid: 1, startSec: 2)), .tokenBurn)
        XCTAssertEqual(AnalyticsRules.notificationKind(forId: SpendWords.creditsNotificationId(
            accountKey: "claude:/x", windowStart: Date(timeIntervalSince1970: 0))), .credits)
    }

    func testGuardRowIdsAreThePauseTargetIds() {
        let claude = GuardFolderRow(tool: .claude, name: "Claude Code", path: "/Users/me/.claude", state: .on)
        let codex = GuardFolderRow(tool: .codex, name: "Codex", path: "/Users/me/.codex", state: .missing)
        XCTAssertEqual(claude.id, PauseTarget.claudeProfile("/Users/me/.claude").id)
        XCTAssertEqual(codex.id, PauseTarget.codexHome("/Users/me/.codex").id)
    }
}

// MARK: - The menu bar's usage numbers (Usage/UsageProviders.swift)

final class UsageProviderTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func provider(five: LimitWindow?, week: LimitWindow?) -> UsageProvider {
        UsageProvider(name: "Claude Code \u{00B7} Work", badge: AgentBadge(letter: "W", style: .filled), colorIndex: 0,
                      limits: ProfileLimits(profileDir: "/Users/me/.claude-work", fiveHour: five, weekly: week,
                                            asOf: now))
    }

    func testHeadlineIsTheTighterWindow() {
        let p = provider(five: LimitWindow(usedPercent: 86.4, resetsAt: nil),
                         week: LimitWindow(usedPercent: 40, resetsAt: nil))
        XCTAssertEqual(p.headlinePercent(now: now), 86)
        XCTAssertEqual(p.id, "/Users/me/.claude-work")
    }

    func testAWindowThatHasResetCountsAsZero() {
        let p = provider(five: LimitWindow(usedPercent: 99, resetsAt: now.addingTimeInterval(-1)),
                         week: LimitWindow(usedPercent: 40, resetsAt: now.addingTimeInterval(3_600)))
        XCTAssertEqual(p.headlinePercent(now: now), 40)
        XCTAssertEqual(p.summary(now: now), "Claude Code \u{00B7} Work: 5-hour 0%, week 40%")
    }

    func testOutOfRangeNumbersAreClamped() {
        let p = provider(five: LimitWindow(usedPercent: 140, resetsAt: nil), week: nil)
        XCTAssertEqual(p.headlinePercent(now: now), 100)
        XCTAssertEqual(provider(five: LimitWindow(usedPercent: -5, resetsAt: nil), week: nil).headlinePercent(now: now), 0)
    }

    func testSummaryWithoutNumbers() {
        XCTAssertEqual(provider(five: nil, week: nil).summary(now: now), "Claude Code \u{00B7} Work: no data yet")
        XCTAssertEqual(provider(five: nil, week: nil).headlinePercent(now: now), 0)
        XCTAssertEqual(provider(five: nil, week: LimitWindow(usedPercent: 12.5, resetsAt: nil)).summary(now: now),
                       "Claude Code \u{00B7} Work: week 13%")
    }
}
