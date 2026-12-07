// NoticeTextTests.swift
// Tests for KeelCore/Core/NoticeText.swift: the one naming of accounts and sessions, the two levels, quiet hours,
// the Later summary, taking back what stopped being true, the "Keel couldn't notify you" line, and which hook events
// are a prompt that waits. Pure: no clock (fixed dates in a fixed time zone), no notification centre.
import XCTest
@testable import KeelCore

final class NoticeTextTests: XCTestCase {

    private func session(pid: Int32 = 10, start: UInt64 = 1, kind: ProcKind = .claudeCode, cwd: String? = "/Users/x/orbit",
                         status: SessionStatus = .working) -> AgentSession {
        AgentSession(pid: pid, startSec: start, kind: kind, cwd: cwd, configDir: nil, rootBytes: 1, totalBytes: 2,
                     cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0, status: status)
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
        return calendar
    }

    /// 2026-12-07 at `hour`:30 UTC.
    private func at(_ hour: Int) -> Date {
        let components = DateComponents(year: 2026, month: 12, day: 7, hour: hour, minute: 30)
        return utc.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: - Names

    func testAnAccountIsNamedOneWay() {
        XCTAssertEqual(NoticeNames.account(provider: "Claude", label: "Work", accountCount: 2), "Claude \u{00B7} Work")
        XCTAssertEqual(NoticeNames.account(provider: "Codex", label: "Work", accountCount: 3), "Codex \u{00B7} Work")
        // One account: no account name anywhere (decision 2).
        XCTAssertEqual(NoticeNames.account(provider: "Claude", label: "Personal", accountCount: 1), "Claude")
        XCTAssertEqual(NoticeNames.account(provider: "Claude", label: "  ", accountCount: 2), "Claude")
        XCTAssertEqual(NoticeNames.account(provider: "Claude", label: nil, accountCount: 2), "Claude")
        XCTAssertEqual(NoticeNames.account(provider: "Codex", name: "Work"), "Codex \u{00B7} Work")
        XCTAssertEqual(NoticeNames.account(provider: "Codex", name: nil), "Codex")
    }

    func testTheGapLinesNameTheAccountOnlyWhenThereIsOne() {
        XCTAssertEqual(NoticeGaps.blindSpotTitle(name: nil), "Keel can't see when Claude Code needs you")
        XCTAssertEqual(NoticeGaps.blindSpotTitle(name: "Work"), "Keel can't see when Claude Code in Work needs you")
        XCTAssertEqual(NoticeGaps.questionHookTitle(name: nil), "Keel sees questions late")
        XCTAssertEqual(NoticeGaps.questionHookTitle(name: "Work"), "Keel sees questions in Work late")
        XCTAssertEqual(NoticeGaps.questionHookMessage(reason: "The file is read-only."),
                       "Keel couldn't add its question entry to settings.json (The file is read-only). A question shows "
                       + "about 6 seconds later, through Claude Code's own notification.")
        XCTAssertTrue(NoticeGaps.questionHookMessage(reason: " ").hasPrefix("Keel couldn't add its question entry to settings.json. "))
    }

    func testTheWaitingLineNamesOneSessionAndCountsMore() {
        XCTAssertNil(NoticeGaps.waitingLine(count: 0, single: nil, accountName: nil))
        XCTAssertEqual(NoticeGaps.waitingLine(count: 1, single: "Claude Code in api", accountName: nil),
                       "Claude Code in api needs you")
        XCTAssertEqual(NoticeGaps.waitingLine(count: 1, single: "Claude Code in api", accountName: "Work"),
                       "Claude Code in api needs you (Work)")
        XCTAssertEqual(NoticeGaps.waitingLine(count: 1, single: nil, accountName: nil), "1 needs you")
        XCTAssertEqual(NoticeGaps.waitingLine(count: 3, single: "x", accountName: "Work"), "3 need you")
    }

    func testALineNamesItsAccountOnlyWhenThereIsOneToSay() {
        XCTAssertEqual(NoticeNames.withAccount("Claude Code in api needs you", account: "Work"),
                       "Claude Code in api needs you (Work)")
        XCTAssertEqual(NoticeNames.withAccount("Claude Code in api needs you", account: nil),
                       "Claude Code in api needs you")
        XCTAssertEqual(NoticeNames.withAccount("Claude Code in api needs you", account: "  "),
                       "Claude Code in api needs you", "a blank name is no name")
    }

    func testAnAccountsNameIsSaidOnlyWhenItTellsSomethingApart() {
        let main = Account(id: "default", label: "Default", colorIndex: 0, claudeDir: "/Users/x/.claude", codexHome: nil,
                           isDefault: true)
        let work = Account(id: "work", label: "Work", colorIndex: 1, claudeDir: "/Users/x/.claude-work", codexHome: nil,
                           isDefault: false)
        // One account: its folders have no name to say.
        XCTAssertNil(NoticeNames.accountName(owner: main, showsAccountUI: false, folderName: { "claude" }))
        // Two or more: the account's display name ("Default" never shows).
        XCTAssertEqual(NoticeNames.accountName(owner: work, showsAccountUI: true, folderName: { "x" }), "Work")
        XCTAssertEqual(NoticeNames.accountName(owner: main, showsAccountUI: true, folderName: { "x" }), "Personal")
        // A folder no account owns always says which folder it is, even with one account.
        XCTAssertEqual(NoticeNames.accountName(owner: nil, showsAccountUI: false, folderName: { ".claude-lab" }),
                       ".claude-lab")
    }

    func testASessionIsNamedAsItsNowRow() {
        let s = session()
        XCTAssertEqual(NoticeNames.session(s, title: nil), "Claude Code in orbit")
        XCTAssertEqual(NoticeNames.session(s, title: "API refactor"), "Claude Code in API refactor")
        XCTAssertEqual(NoticeNames.session(s, title: ""), "Claude Code in orbit", "an empty tab title falls back")
        XCTAssertEqual(NoticeNames.session(kind: .codex, title: nil, folder: ""), "Codex")
    }

    // MARK: - Levels

    func testOnlyWhatNeedsThePersonNowIsRightAway() {
        for id in ["needs:1:2", "ask:0f", "limitpause:claude:/x", "test:9", "pressure-critical", "lid-leftover"] {
            XCTAssertEqual(NoticeLevels.level(forId: id), .rightAway, id)
        }
        for id in ["finished:1:2", "stuck:1:2:a", "burn:1:2", "credits:k:1", "limitreset:claude:/x:1", "idle", "leak:4",
                   "pressure-warning", "update:1.0", "awake-paused", "awake-slept", "lid-check", "lid-offer",
                   "account-switch", NoticeDigest.summaryId, ""] {
            XCTAssertEqual(NoticeLevels.level(forId: id), .later, id)
        }
    }

    // MARK: - Settings and quiet hours

    func testDefaultsHoldLaterFromTenToEight() {
        let d = NoticeSettings()
        XCTAssertTrue(d.laterOn)
        XCTAssertTrue(d.quietHoursOn)
        XCTAssertEqual(d.quietFrom, 22)
        XCTAssertEqual(d.quietUntil, 8)
        XCTAssertEqual(NoticeSchedule.quietLine(d), "Later notifications wait from 10 pm to 8 am.")
    }

    func testQuietHoursWrapPastMidnight() {
        let d = NoticeSettings()
        XCTAssertTrue(NoticeSchedule.isQuiet(at(22), settings: d, calendar: utc))
        XCTAssertTrue(NoticeSchedule.isQuiet(at(23), settings: d, calendar: utc))
        XCTAssertTrue(NoticeSchedule.isQuiet(at(0), settings: d, calendar: utc))
        XCTAssertTrue(NoticeSchedule.isQuiet(at(7), settings: d, calendar: utc))
        XCTAssertFalse(NoticeSchedule.isQuiet(at(8), settings: d, calendar: utc))
        XCTAssertFalse(NoticeSchedule.isQuiet(at(21), settings: d, calendar: utc))
    }

    func testQuietHoursWithinADayOffOrEqual() {
        let day = NoticeSettings(quietFrom: 1, quietUntil: 6)
        XCTAssertTrue(NoticeSchedule.isQuiet(at(1), settings: day, calendar: utc))
        XCTAssertFalse(NoticeSchedule.isQuiet(at(6), settings: day, calendar: utc))
        XCTAssertFalse(NoticeSchedule.isQuiet(at(23), settings: day, calendar: utc))
        XCTAssertFalse(NoticeSchedule.isQuiet(at(23), settings: NoticeSettings(quietHoursOn: false), calendar: utc))
        XCTAssertFalse(NoticeSchedule.isQuiet(at(3), settings: NoticeSettings(quietFrom: 5, quietUntil: 5), calendar: utc))
    }

    func testHoursAreClampedAndWrittenInTheHouseStyle() {
        XCTAssertEqual(NoticeSettings(quietFrom: -3, quietUntil: 40).quietFrom, 0)
        XCTAssertEqual(NoticeSettings(quietFrom: -3, quietUntil: 40).quietUntil, 23)
        XCTAssertEqual(NoticeSchedule.hourText(0), "12 am")
        XCTAssertEqual(NoticeSchedule.hourText(12), "12 pm")
        XCTAssertEqual(NoticeSchedule.hourText(15), "3 pm")
    }

    func testSettingsDecodeTolerantly() throws {
        let partial = try JSONDecoder().decode(NoticeSettings.self, from: Data(#"{"quietFrom": 21, "laterOn": "yes"}"#.utf8))
        XCTAssertEqual(partial.quietFrom, 21)
        XCTAssertTrue(partial.laterOn, "a wrong-typed value takes its default")
        XCTAssertEqual(partial.quietUntil, 8)
        let round = try JSONDecoder().decode(NoticeSettings.self,
                                             from: JSONEncoder().encode(NoticeSettings(laterOn: false, quietFrom: 23)))
        XCTAssertEqual(round, NoticeSettings(laterOn: false, quietFrom: 23))
    }

    // MARK: - The Later summary

    private func held(_ id: String, _ title: String, _ seconds: TimeInterval) -> HeldNotice {
        HeldNotice(id: id, title: title, body: "b", at: at(12).addingTimeInterval(seconds))
    }

    func testTheFirstLaterNoticeAfterACalmHourGoesOutAtOnce() {
        let one = [held("idle", "3 processes quiet", 0)]
        XCTAssertTrue(NoticeDigest.isDue(held: one, lastSent: nil, now: at(12), quiet: false))
        XCTAssertTrue(NoticeDigest.isDue(held: one, lastSent: at(10), now: at(12), quiet: false))
        XCTAssertFalse(NoticeDigest.isDue(held: one, lastSent: at(12).addingTimeInterval(-600), now: at(12), quiet: false),
                       "the rest wait for the next summary")
        XCTAssertFalse(NoticeDigest.isDue(held: one, lastSent: nil, now: at(23), quiet: true), "quiet hours hold it")
        XCTAssertFalse(NoticeDigest.isDue(held: [], lastSent: nil, now: at(12), quiet: false))
        XCTAssertTrue(NoticeDigest.isDue(held: one, lastSent: at(12).addingTimeInterval(600), now: at(12), quiet: false),
                      "a clock set back counts as long ago")
    }

    func testOneNoticeGoesOutAsItselfSeveralAsOneSummary() {
        let single = [held("update:1.0", "Keel 1.0 is available", 0)]
        XCTAssertEqual(NoticeDigest.summary(single)?.id, "update:1.0")
        let many = (0..<6).map { held("leak:\($0)", "Item \($0)", TimeInterval($0)) }
        let out = NoticeDigest.summary(many)
        XCTAssertEqual(out?.id, NoticeDigest.summaryId)
        XCTAssertEqual(out?.title, "6 updates from Keel")
        XCTAssertEqual(out?.body, "Item 5\nItem 4\nItem 3\nItem 2\nand 2 more")
        XCTAssertNil(NoticeDigest.summary([]))
    }

    func testANewerNoticeOfTheSameIdReplacesTheOlder() {
        var list: [HeldNotice] = []
        list = NoticeDigest.adding(held("idle", "old", 0), to: list)
        list = NoticeDigest.adding(held("leak:1", "leak", 1), to: list)
        list = NoticeDigest.adding(held("idle", "new", 2), to: list)
        XCTAssertEqual(list.map { $0.title }, ["leak", "new"])
        for i in 0..<(NoticeDigest.maxHeld + 5) { list = NoticeDigest.adding(held("x:\(i)", "x", 0), to: list) }
        XCTAssertEqual(list.count, NoticeDigest.maxHeld)
        XCTAssertEqual(list.last?.id, "x:\(NoticeDigest.maxHeld + 4)")
    }

    // MARK: - Taking back

    func testANeedsYouBannerGoesWhenTheTurnEndsOrTheSessionIsGone() {
        let waiting = session(status: .needsYou("Claude needs your permission to use Bash"))
        let before = NoticeTakeBack.live(NoticeFacts(sessions: [waiting]))
        XCTAssertTrue(before.contains("needs:10:1"))
        // Answered and still working (or a subagent replaced the event): kept, so a real wait is never hidden.
        let working = NoticeTakeBack.live(NoticeFacts(sessions: [session(status: .working)]))
        XCTAssertFalse(NoticeTakeBack.ended(previous: before, current: working).contains("needs:10:1"))
        // The turn ended: taken back, and "finished" becomes true.
        let idle = NoticeTakeBack.live(NoticeFacts(sessions: [session(status: .idle)]))
        XCTAssertTrue(NoticeTakeBack.ended(previous: before, current: idle).contains("needs:10:1"))
        XCTAssertTrue(idle.contains("finished:10:1"))
        // The session quit: everything of it goes.
        let gone = NoticeTakeBack.ended(previous: idle, current: NoticeTakeBack.live(NoticeFacts(sessions: [])))
        XCTAssertEqual(gone, ["finished:10:1", "burn:10:1"])
    }

    func testFinishedGoesWithTheNextPrompt() {
        let idle = NoticeTakeBack.live(NoticeFacts(sessions: [session(status: .idle)]))
        let next = NoticeTakeBack.live(NoticeFacts(sessions: [session(status: .working)]))
        XCTAssertEqual(NoticeTakeBack.ended(previous: idle, current: next), ["finished:10:1"])
    }

    func testMachineNoticesGoWhenTheirCauseEnds() {
        let busy = NoticeFacts(sessions: [], idleCount: 2, pressure: .critical, leakPidsAlive: [44],
                               limitPauseIds: ["limitpause:claude:/x"], stuckIds: ["stuck:1:2:a"],
                               awakeStillOff: true, sleepStillOff: true)
        let calm = NoticeFacts(sessions: [])
        let ended = NoticeTakeBack.ended(previous: NoticeTakeBack.live(busy), current: NoticeTakeBack.live(calm))
        XCTAssertEqual(ended, ["idle", "pressure-critical", "pressure-warning", "leak:44", "limitpause:claude:/x",
                               "stuck:1:2:a", "awake-paused", "lid-leftover"])
        // Down from very tight to tight: only the very tight one goes.
        let tight = NoticeFacts(sessions: [], pressure: .warning)
        XCTAssertEqual(NoticeTakeBack.ended(previous: NoticeTakeBack.live(NoticeFacts(sessions: [], pressure: .critical)),
                                            current: NoticeTakeBack.live(tight)), ["pressure-critical"])
        // While Keel holds agents for memory, its notice (the same ids) stays.
        let held = NoticeTakeBack.live(NoticeFacts(sessions: [], pressure: .normal, memoryHeld: true))
        XCTAssertTrue(held.isSuperset(of: ["pressure-warning", "pressure-critical"]))
    }

    func testOneOffFactsAreNeverTakenBack() {
        let live = NoticeTakeBack.live(NoticeFacts(sessions: [session()], idleCount: 1, pressure: .critical))
        for id in ["account-switch", "limitreset:claude:/x:1", "credits:k:1", "update:1.0", "awake-slept", "lid-check"] {
            XCTAssertFalse(live.contains(id), id)
        }
    }

    // MARK: - "Keel couldn't notify you"

    func testTheProblemShowsOnlyWhileSomethingWaitsAndKeelCouldNotTell() {
        XCTAssertNil(NoticeProblems.needsYou(reach: .off, waiting: 0, dismissed: nil), "nothing waits")
        XCTAssertNil(NoticeProblems.needsYou(reach: .banners, waiting: 2, dismissed: nil), "it reached them")
        XCTAssertNil(NoticeProblems.needsYou(reach: .unavailable, waiting: 1, dismissed: nil), "a bare executable")
        XCTAssertNil(NoticeProblems.needsYou(reach: nil, waiting: 1, dismissed: nil), "not read yet")

        let off = NoticeProblems.needsYou(reach: .off, waiting: 1, dismissed: nil)
        XCTAssertEqual(off?.title, "Keel couldn't notify you")
        XCTAssertEqual(off?.message, "An agent needs you, but notifications are off for Keel in System Settings.")
        XCTAssertEqual(off?.fix, .openSystemSettings)
        XCTAssertEqual(off?.fixTitle, "Open System Settings")

        let none = NoticeProblems.needsYou(reach: .noBanners, waiting: 3, dismissed: nil)
        XCTAssertTrue(none?.message.hasPrefix("3 agents need you") ?? false)
        XCTAssertTrue(none?.message.contains("alert style is None") ?? false)

        let asked = NoticeProblems.needsYou(reach: .notAsked, waiting: 1, dismissed: nil)
        XCTAssertEqual(asked?.fix, .allow)
    }

    func testTheProblemIsSaidOncePerReach() {
        XCTAssertNil(NoticeProblems.needsYou(reach: .off, waiting: 1, dismissed: .off))
        XCTAssertNotNil(NoticeProblems.needsYou(reach: .noBanners, waiting: 1, dismissed: .off),
                        "a different problem is new")
    }

    // MARK: - "Answer permission prompts in Keel" may hold only a permission prompt

    func testOnlyAPermissionPromptCanBeHeldForKeelsRequest() {
        XCTAssertTrue(AgentNoticeRules.isPermissionPrompt(session(status: .needsYou("Claude needs your permission to use Bash"))))
        XCTAssertTrue(AgentNoticeRules.isPermissionPrompt(session(kind: .codex, status: .needsYou(CodexTurnRules.runApproval))))
        var question = session(status: .needsYou("Claude needs your permission"))
        question.asksQuestion = true
        XCTAssertFalse(AgentNoticeRules.isPermissionPrompt(question), "a question is never one of Keel's requests")
        XCTAssertFalse(AgentNoticeRules.isPermissionPrompt(session(status: .needsYou("Claude Code needs your input"))),
                       "an MCP form: its banner must not wait for a request it is not")
        XCTAssertFalse(AgentNoticeRules.isPermissionPrompt(session(status: .working)))
    }

    // MARK: - Prompts in the hook events

    private func event(_ name: String, tool: String? = nil, kind: String? = nil, message: String? = nil,
                       question: Date? = nil) -> SessionEvent {
        SessionEvent(name: name, sessionId: "s", cwd: "/w", message: message, time: at(12), configDir: nil, pids: [1],
                     notificationType: kind, toolName: tool, questionSince: question)
    }

    func testAPromptThatWaitsIsSeenInTheEvents() {
        XCTAssertTrue(NoticeRules.isWaitingEvent(event("PreToolUse", tool: "AskUserQuestion")))
        XCTAssertTrue(NoticeRules.isWaitingEvent(event("Notification", kind: "permission_prompt",
                                                       message: "Claude needs your permission to use Bash")))
        XCTAssertTrue(NoticeRules.isWaitingEvent(event("Notification", kind: "elicitation_dialog")))
        XCTAssertTrue(NoticeRules.isWaitingEvent(event("Notification", kind: "permission_prompt", question: at(11))))
        // Not a wait: the idle line, an answer, news, ordinary turn events.
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("Notification", kind: "idle_prompt")))
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("Notification", message: "Claude is waiting for your input")))
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("Notification", kind: "elicitation_response")))
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("Notification", kind: "agent_completed")))
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("PreToolUse", tool: "Bash")))
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("PostToolUse", tool: "AskUserQuestion")))
        XCTAssertFalse(NoticeRules.isWaitingEvent(event("Stop")))
    }
}
