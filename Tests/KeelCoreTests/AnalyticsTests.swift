// AnalyticsTests.swift
// Tests for opt-in usage stats: consent, buckets, once-a-day gating, the event list (every property uses an
// allowed value type), the exact PostHog body, the in-memory queue (hold, cap, flush, failure, no network
// without consent) and the values kept in UserDefaults. No network: the transport is a fake.
import XCTest
@testable import KeelCore

// MARK: - Helpers

/// Records every request and answers from a script. Safe to call from the client's queue and read afterwards.
private final class FakeAnalyticsTransport: HTTPTransport {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    var results: [Result<HTTPResponse, Error>] = []
    var fallback: Result<HTTPResponse, Error> = .success(HTTPResponse(status: 200, body: Data()))

    var requests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func perform(_ request: URLRequest) -> Result<HTTPResponse, Error> {
        lock.lock(); defer { lock.unlock() }
        recorded.append(request)
        return results.isEmpty ? fallback : results.removeFirst()
    }
}

private struct Offline: Error {}

private func sampleContext() -> AnalyticsContext {
    AnalyticsContext(appVersion: "0.12.0", macOS: "15.1", arch: "arm64", sessionId: "session-1",
                     installAge: "2-7", accounts: "2-5")
}

private func queued(_ event: AnalyticsEvent, at seconds: TimeInterval = 1_700_000_000) -> QueuedAnalyticsEvent {
    AnalyticsRules.queued(event, context: sampleContext(), at: Date(timeIntervalSince1970: seconds))
}

private func jsonObject(_ data: Data?) -> [String: Any] {
    guard let data = data,
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return object
}

/// One event of every kind, built only through the public factories.
private func everyEvent() -> [AnalyticsEvent] {
    [
        .appLaunched(source: .loginItem, firstLaunch: true),
        .appActive(claudeConnected: true, codexFound: false, agentAwakeOn: true, lidModeEnabled: false,
                   sessionLimitsOn: true, openAtLogin: true, checkForUpdates: true, notifyFinished: false,
                   appearance: .system, menuBarMode: .limits),
        .appQuit(uptimeSeconds: 7200),
        .panelOpened(source: .menuBar),
        .tabViewed(.memory),
        .settingsOpened,
        .notificationShown(.needsYou),
        .notificationClicked(.finished),
        .onboardingStarted,
        .onboardingStepViewed(step: 2),
        .onboardingSkipped(atStep: 3),
        .onboardingCompleted(statsOptIn: true),
        .onboardingGoalsChosen([.limits, .needsYou, .memory]),
        .onboardingApplied([OnboardingGoalResult(goal: .limits, ok: true, text: "x", canRetry: false),
                            OnboardingGoalResult(goal: .needsYou, ok: false, text: "y", canRetry: false)]),
        .notificationPermissionResult(.granted),
        .accountConnectShown(.claude),
        .accountConnected(.shell),
        .accountConnectFailed(.claude, code: .writeFailed),
        .accountDisconnected(.claude),
        .accountAdded,
        .accountRemoved,
        .accountSwitched(source: .header),
        .limitsFirstSeen(.codex),
        .sessionJumped(agent: .claude, host: .iterm2),
        .terminalOpened(app: .terminal),
        .workspaceScanStarted(trigger: .manual),
        .workspaceScanCompleted(worktrees: 12, stale: 3, protected: 1, repos: 4, durationSeconds: 12),
        .cleanupConfirmShown(kind: .worktree, count: 3),
        .cleanupCancelled(kind: .nodeModules),
        .cleanupCompleted(kind: .pruneRecords, count: 2, skipped: 0),
        .memoryTabState(leftovers: 4, idleProcesses: 0, dockerRunning: true, pressure: .elevated),
        .stopConfirmShown(scope: .allLeftovers, count: 7),
        .stopCancelled(scope: .idle),
        .processesStopped(scope: .session, count: 1, force: false),
        .dockerContainerStopped,
        .appQuitClicked,
        .libraryScanned(items: 30, skills: 12, mcpServers: 3, plugins: 2, findings: 0, tools: [.claude, .codex]),
        .libraryExported,
        .libraryCompared,
        .globalSkillsCardShown,
        .globalSkillsSynced(linked: 5),
        .limitThresholdCrossed(tool: .claude, window: .fiveHour, level: 90),
        .limitResetDetected(tool: .codex, early: true),
        .sessionLimitsCardShown,
        .sessionPaused(tool: .claude, reason: .weekly),
        .sessionResumed(tool: .codex),
        .askShown(tool: .claude, kind: .bash),
        .askAnswered(answer: .allow, place: .notification, seconds: 12),
        .memoryPauseStarted(level: .critical),
        .memoryPauseLifted(reason: .recovered, durationSeconds: 90),
        .commandsFrozen(count: 4),
        .commandsThawed(reason: .cap, durationSeconds: 90),
        .featureToggled(.lidMode, on: true, source: .settings),
        .awakeEnded(reason: .idle),
        .lidModeWarningShown,
        .lidRunStarted,
        .lidPasswordResult(.approved),
        .lidRunEnded(reason: .lowBattery),
        .lidCheck(result: .failed, durationSeconds: 240),
        .macSleptWhileWorking,
        .sleepRestoreClicked,
        .updateAvailableShown(version: "0.13.0"),
        .updateDownloadClicked(version: "0.13.0"),
        .loginItemResult(.needsApproval),
        .supportClicked(link: .star),
        .errorShown(area: .connect, code: .damaged),
        .analyticsOptedIn(source: .onboarding)
    ]
}

// MARK: - Consent and the cards

final class AnalyticsConsentTests: XCTestCase {
    func testNoKeyMeansOffWhateverTheConsentIs() {
        for consent: Bool? in [nil, true, false] {
            XCTAssertEqual(AnalyticsRules.mode(consent: consent, hasAnalytics: false), .off)
        }
    }

    func testWithAKeyTheConsentPicksTheMode() {
        XCTAssertEqual(AnalyticsRules.mode(consent: nil, hasAnalytics: true), .holding)
        XCTAssertEqual(AnalyticsRules.mode(consent: true, hasAnalytics: true), .sending)
        XCTAssertEqual(AnalyticsRules.mode(consent: false, hasAnalytics: true), .off)
    }

    func testTheAskCardNeedsAKeyNoDecisionAndFinishedOnboarding() {
        XCTAssertTrue(AnalyticsRules.showsAskCard(hasAnalytics: true, consent: nil, onboardingDone: true))
        XCTAssertFalse(AnalyticsRules.showsAskCard(hasAnalytics: false, consent: nil, onboardingDone: true))
        XCTAssertFalse(AnalyticsRules.showsAskCard(hasAnalytics: true, consent: true, onboardingDone: true))
        XCTAssertFalse(AnalyticsRules.showsAskCard(hasAnalytics: true, consent: false, onboardingDone: true))
        XCTAssertFalse(AnalyticsRules.showsAskCard(hasAnalytics: true, consent: nil, onboardingDone: false))
    }

    func testTheOnboardingSwitchExistsOnlyWithAKey() {
        XCTAssertTrue(AnalyticsRules.showsOnboardingSwitch(hasAnalytics: true))
        XCTAssertFalse(AnalyticsRules.showsOnboardingSwitch(hasAnalytics: false))
    }

    func testStartDecidesAndSkipLeavesTheConsentAlone() {
        XCTAssertEqual(AnalyticsRules.consentAfterOnboarding(current: nil, statsOn: true), true)
        XCTAssertEqual(AnalyticsRules.consentAfterOnboarding(current: nil, statsOn: false), false)
        XCTAssertNil(AnalyticsRules.consentAfterOnboarding(current: nil, statsOn: nil))
        XCTAssertEqual(AnalyticsRules.consentAfterOnboarding(current: true, statsOn: nil), true)
        XCTAssertEqual(AnalyticsRules.consentAfterOnboarding(current: false, statsOn: nil), false)
    }

    func testTheConsentIsKeptInConfigAndReadsBackAsNilWhenMissingOrWrong() throws {
        func decode(_ json: String) throws -> Config {
            try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        }
        XCTAssertNil(try decode("{}").analyticsConsent)
        XCTAssertEqual(try decode(#"{"analyticsConsent": true}"#).analyticsConsent, true)
        XCTAssertEqual(try decode(#"{"analyticsConsent": false}"#).analyticsConsent, false)
        XCTAssertNil(try decode(#"{"analyticsConsent": "yes"}"#).analyticsConsent)
        var config = Config()
        config.analyticsConsent = true
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: data).analyticsConsent, true)
    }
}

// MARK: - Buckets and gating

final class AnalyticsBucketTests: XCTestCase {
    func testCountBuckets() {
        let expected: [(Int, String)] = [(-3, "0"), (0, "0"), (1, "1"), (2, "2-5"), (5, "2-5"), (6, "6-20"),
                                         (20, "6-20"), (21, "21+"), (5000, "21+")]
        for (count, text) in expected { XCTAssertEqual(AnalyticsRules.bucket(count), text, "count \(count)") }
    }

    func testInstallAgeBuckets() {
        let expected: [(Int, String)] = [(-1, "0"), (0, "0"), (1, "1"), (2, "2-7"), (7, "2-7"), (8, "8-30"),
                                         (30, "8-30"), (31, "31+"), (900, "31+")]
        for (days, text) in expected { XCTAssertEqual(AnalyticsRules.installAgeBucket(days: days), text, "days \(days)") }
    }

    func testInstallAgeCountsCalendarDaysAndNeverGoesNegative() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let first = Date(timeIntervalSince1970: 1_700_000_000)   // 2023-11-14 22:13 UTC
        XCTAssertEqual(AnalyticsRules.installAgeDays(firstSeen: nil, now: first, calendar: calendar), 0)
        XCTAssertEqual(AnalyticsRules.installAgeDays(firstSeen: first, now: first.addingTimeInterval(3 * 3600),
                                                     calendar: calendar), 1)   // past midnight: the next day
        XCTAssertEqual(AnalyticsRules.installAgeDays(firstSeen: first, now: first.addingTimeInterval(86_400 * 10),
                                                     calendar: calendar), 10)
        XCTAssertEqual(AnalyticsRules.installAgeDays(firstSeen: first, now: first.addingTimeInterval(-86_400 * 5),
                                                     calendar: calendar), 0)
    }

    func testUptimeBuckets() {
        XCTAssertEqual(AnalyticsRules.uptimeBucket(0), "<1h")
        XCTAssertEqual(AnalyticsRules.uptimeBucket(3599), "<1h")
        XCTAssertEqual(AnalyticsRules.uptimeBucket(3600), "1-8h")
        XCTAssertEqual(AnalyticsRules.uptimeBucket(8 * 3600 - 1), "1-8h")
        XCTAssertEqual(AnalyticsRules.uptimeBucket(8 * 3600), "8-24h")
        XCTAssertEqual(AnalyticsRules.uptimeBucket(24 * 3600), "1d+")
    }

    func testScanDurationBuckets() {
        XCTAssertEqual(AnalyticsRules.scanDurationBucket(0.2), "<5s")
        XCTAssertEqual(AnalyticsRules.scanDurationBucket(5), "5-30s")
        XCTAssertEqual(AnalyticsRules.scanDurationBucket(29.9), "5-30s")
        XCTAssertEqual(AnalyticsRules.scanDurationBucket(30), "30s+")
    }

    func testAVersionIsSentOnlyWhenItLooksLikeOne() {
        XCTAssertEqual(AnalyticsRules.cleanVersion("0.12.0"), "0.12.0")
        XCTAssertEqual(AnalyticsRules.cleanVersion(" 1.0.0-Beta.1 "), "1.0.0-beta.1")
        XCTAssertEqual(AnalyticsRules.cleanVersion(""), "unknown")
        XCTAssertEqual(AnalyticsRules.cleanVersion("/Users/me/Keel.app"), "unknown")
        XCTAssertEqual(AnalyticsRules.cleanVersion("a sentence with spaces"), "unknown")
        XCTAssertEqual(AnalyticsRules.cleanVersion(String(repeating: "1", count: 21)), "unknown")
    }

    func testOncePerLocalDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let morning = Date(timeIntervalSince1970: 1_700_000_000 - 20_000)   // same UTC day as `evening`
        let evening = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(AnalyticsRules.isNewDay(last: nil, now: evening, calendar: calendar))
        XCTAssertFalse(AnalyticsRules.isNewDay(last: morning, now: evening, calendar: calendar))
        XCTAssertTrue(AnalyticsRules.isNewDay(last: evening, now: evening.addingTimeInterval(86_400),
                                              calendar: calendar))
    }

    func testAtMostOncePerInterval() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(AnalyticsRules.isDue(last: nil, interval: 3600, now: start))
        XCTAssertFalse(AnalyticsRules.isDue(last: start, interval: 3600, now: start.addingTimeInterval(3599)))
        XCTAssertTrue(AnalyticsRules.isDue(last: start, interval: 3600, now: start.addingTimeInterval(3600)))
        // A clock that moved far back must not mute the event for hours.
        XCTAssertTrue(AnalyticsRules.isDue(last: start, interval: 3600, now: start.addingTimeInterval(-7200)))
    }
}

// MARK: - Usage levels

final class AnalyticsLimitLevelTests: XCTestCase {
    private let reset = Date(timeIntervalSince1970: 1_700_000_000)

    func testEachLevelIsSentOncePerWindow() {
        var result = AnalyticsRules.limitCrossings(percent: 75, resetsAt: reset, sent: [:])
        XCTAssertEqual(result.levels, [70])
        result = AnalyticsRules.limitCrossings(percent: 80, resetsAt: reset, sent: result.sent)
        XCTAssertEqual(result.levels, [])
        result = AnalyticsRules.limitCrossings(percent: 100, resetsAt: reset, sent: result.sent)
        XCTAssertEqual(result.levels, [90, 100])
    }

    func testAJumpOverSeveralLevelsSendsEachOne() {
        let result = AnalyticsRules.limitCrossings(percent: 95, resetsAt: reset, sent: [:])
        XCTAssertEqual(result.levels, [70, 90])
    }

    func testANewWindowSendsTheLevelsAgain() {
        let first = AnalyticsRules.limitCrossings(percent: 75, resetsAt: reset, sent: [:])
        let later = reset.addingTimeInterval(5 * 3600)
        let second = AnalyticsRules.limitCrossings(percent: 75, resetsAt: later, sent: first.sent)
        XCTAssertEqual(second.levels, [70])
    }

    func testAResetTimeThatOnlyDriftsALittleIsTheSameWindow() {
        let first = AnalyticsRules.limitCrossings(percent: 75, resetsAt: reset, sent: [:])
        let drifted = AnalyticsRules.limitCrossings(percent: 76, resetsAt: reset.addingTimeInterval(60),
                                                    sent: first.sent)
        XCTAssertEqual(drifted.levels, [])
    }

    func testFallingBelowALevelForgetsIt() {
        let first = AnalyticsRules.limitCrossings(percent: 95, resetsAt: reset, sent: [:])
        let low = AnalyticsRules.limitCrossings(percent: 10, resetsAt: reset, sent: first.sent)
        XCTAssertEqual(low.levels, [])
        XCTAssertTrue(low.sent.isEmpty)
        let again = AnalyticsRules.limitCrossings(percent: 75, resetsAt: reset, sent: low.sent)
        XCTAssertEqual(again.levels, [70])
    }

    func testNothingHappensBelowSeventyPercent() {
        XCTAssertEqual(AnalyticsRules.limitCrossings(percent: 69.9, resetsAt: reset, sent: [:]).levels, [])
    }

    func testAWindowWithoutAResetTimeStillSendsOnce() {
        let first = AnalyticsRules.limitCrossings(percent: 75, resetsAt: nil, sent: [:])
        XCTAssertEqual(first.levels, [70])
        XCTAssertEqual(AnalyticsRules.limitCrossings(percent: 75, resetsAt: nil, sent: first.sent).levels, [])
    }
}

// MARK: - Mapping Keel's own values

final class AnalyticsMappingTests: XCTestCase {
    func testNotificationKindComesFromTheNotificationId() {
        let expected: [(String, AnalyticsNotification)] = [
            ("needs:123", .needsYou), ("finished:9", .finished), ("pressure", .memoryPressure),
            ("leak:Chrome", .leak), ("idle", .idleProcesses), ("limitreset:x", .limitReset),
            ("update:0.13.0", .update), ("awake-slept", .macSlept), ("lid-leftover", .sleepStillOff),
            ("awake-paused", .awakePaused), ("account-switch", .accountSwitch), ("limitpause:abc", .sessionPaused),
            ("pressure-warning", .memoryPressure), ("pressure-critical", .memoryPressure),
            ("memory-pause", .memoryPaused), ("stuck:12:345:agent-1", .subagentStuck),
            ("credits:claude:/Users/me/.claude:1700000000", .credits), ("burn:12:345", .tokenBurn)
        ]
        for (id, kind) in expected { XCTAssertEqual(AnalyticsRules.notificationKind(forId: id), kind, id) }
        XCTAssertNil(AnalyticsRules.notificationKind(forId: "something-new"))
        XCTAssertEqual(Set(expected.map { $0.1 }).count, 16)
    }

    func testMemoryPauseDurationsAreRangesAndOffIsNotSent() {
        XCTAssertEqual(AnalyticsRules.holdDurationBucket(10), "<1m")
        XCTAssertEqual(AnalyticsRules.holdDurationBucket(60), "1-5m")
        XCTAssertEqual(AnalyticsRules.holdDurationBucket(299), "1-5m")
        XCTAssertEqual(AnalyticsRules.holdDurationBucket(600), "5-30m")
        XCTAssertEqual(AnalyticsRules.holdDurationBucket(1800), "30m+")
        XCTAssertEqual(AnalyticsRules.memoryPauseEnd(.recovered), .recovered)
        XCTAssertEqual(AnalyticsRules.memoryPauseEnd(.manual), .manual)
        XCTAssertEqual(AnalyticsRules.memoryPauseEnd(.cap), .cap)
        XCTAssertNil(AnalyticsRules.memoryPauseEnd(.settingOff))
        XCTAssertEqual(AnalyticsEvent.memoryPauseLifted(reason: .cap, durationSeconds: 1800).properties["duration"],
                       AnalyticsValue.text("30m+"))
    }

    func testFrozenCommandsAreSentAsRangesAndReasons() {
        XCTAssertEqual(AnalyticsRules.freezeDurationBucket(3), "<10s")
        XCTAssertEqual(AnalyticsRules.freezeDurationBucket(10), "10-30s")
        XCTAssertEqual(AnalyticsRules.freezeDurationBucket(45), "30-60s")
        XCTAssertEqual(AnalyticsRules.freezeDurationBucket(90), "60s+")
        XCTAssertEqual(AnalyticsRules.freezeEnd(.recovered), .recovered)
        XCTAssertEqual(AnalyticsRules.freezeEnd(.manual), .manual)
        XCTAssertEqual(AnalyticsRules.freezeEnd(.cap), .cap)
        XCTAssertEqual(AnalyticsRules.freezeEnd(.off), .off)
        XCTAssertEqual(AnalyticsRules.freezeEnd(.quit), .quit)
        XCTAssertEqual(AnalyticsEvent.commandsFrozen(count: 12).properties["count"], AnalyticsValue.text("6-20"))
        let thawed = AnalyticsEvent.commandsThawed(reason: .quit, durationSeconds: 45)
        XCTAssertEqual(thawed.properties["reason"], AnalyticsValue.text("quit"))
        XCTAssertEqual(thawed.properties["duration"], AnalyticsValue.text("30-60s"))
    }

    func testHostCategoryKeepsOnlyTheKindOfApp() {
        XCTAssertEqual(AnalyticsRules.hostCategory("iTerm2"), .iterm2)
        XCTAssertEqual(AnalyticsRules.hostCategory("Terminal"), .terminal)
        XCTAssertEqual(AnalyticsRules.hostCategory("Cursor"), .cursor)
        XCTAssertEqual(AnalyticsRules.hostCategory("Code"), .vscode)
        XCTAssertEqual(AnalyticsRules.hostCategory("Ghostty"), .other)
        XCTAssertEqual(AnalyticsRules.hostCategory(nil), .other)
    }

    func testAwakeEndReasons() {
        XCTAssertEqual(AnalyticsRules.awakeEndReason(autoDisable: true, hasSafetyReason: true, thermal: 3, enabled: false),
                       .timeLimit)
        XCTAssertEqual(AnalyticsRules.awakeEndReason(autoDisable: false, hasSafetyReason: true, thermal: 2, enabled: true),
                       .heat)
        XCTAssertEqual(AnalyticsRules.awakeEndReason(autoDisable: false, hasSafetyReason: true, thermal: 0, enabled: true),
                       .battery)
        XCTAssertEqual(AnalyticsRules.awakeEndReason(autoDisable: false, hasSafetyReason: false, thermal: 0, enabled: false),
                       .manual)
        XCTAssertEqual(AnalyticsRules.awakeEndReason(autoDisable: false, hasSafetyReason: false, thermal: 0, enabled: true),
                       .idle)
    }

    func testLidEndReasons() {
        XCTAssertEqual(AnalyticsRules.lidEnd(nil), .manual)
        XCTAssertEqual(AnalyticsRules.lidEnd(.settingOff), .settingOff)
        XCTAssertEqual(AnalyticsRules.lidEnd(.awakeOff), .awakeOff)
        XCTAssertEqual(AnalyticsRules.lidEnd(.awakePaused), .awakePaused)
        XCTAssertEqual(AnalyticsRules.lidEnd(.hot), .hot)
        XCTAssertEqual(AnalyticsRules.lidEnd(.lowBattery), .lowBattery)
        XCTAssertEqual(AnalyticsRules.lidEnd(.timeLimit), .timeLimit)
    }

    func testProviderAndPressureMapping() {
        XCTAssertEqual(AnalyticsRules.agent(LimitProvider.claude), .claude)
        XCTAssertEqual(AnalyticsRules.agent(LimitProvider.codex), .codex)
        XCTAssertEqual(AnalyticsRules.agent(ProcKind.claudeCode), .claude)
        XCTAssertEqual(AnalyticsRules.agent(ProcKind.codex), .codex)
        XCTAssertNil(AnalyticsRules.agent(ProcKind.mcp))
        XCTAssertEqual(AnalyticsRules.window(.fiveHour), .fiveHour)
        XCTAssertEqual(AnalyticsRules.window(.weekly), .weekly)
        XCTAssertEqual(AnalyticsRules.pauseReason(.budget), .budget)
        XCTAssertEqual(AnalyticsRules.pressure(.warning), .elevated)
        XCTAssertEqual(AnalyticsRules.pressure(.critical), .critical)
    }
}

// MARK: - The event list

final class AnalyticsEventTests: XCTestCase {
    func testEveryEventNameHasAFactoryAndOneSample() {
        let names = everyEvent().map { $0.name }
        XCTAssertEqual(Set(names), Set(AnalyticsEventName.allCases))
        XCTAssertEqual(names.count, AnalyticsEventName.allCases.count, "one sample per event, none twice")
    }

    func testEventNamesAreSnakeCaseAndUnique() {
        let raw = AnalyticsEventName.allCases.map { $0.rawValue }
        XCTAssertEqual(Set(raw).count, raw.count)
        for name in raw {
            XCTAssertTrue(name.range(of: "^[a-z]+(_[a-z]+)*$", options: .regularExpression) != nil, name)
        }
    }

    func testEveryPropertyIsDeclaredAndUsesAnAllowedValueType() {
        let allowedWords = Set(AnalyticsEventName.allCases.flatMap { $0.propertyNames })
        for event in everyEvent() {
            // Exactly the names the event declares: none extra, none missing.
            XCTAssertEqual(Set(event.properties.keys), Set(event.name.propertyNames), event.name.rawValue)
            for (name, value) in event.properties {
                XCTAssertTrue(allowedWords.contains(name))
                switch value {
                case .bool, .int:
                    break
                case .text(let text):
                    // A token from a fixed set, a bucket, or a version: short, no spaces, no slashes.
                    XCTAssertLessThanOrEqual(text.count, 24, "\(event.name.rawValue).\(name)")
                    XCTAssertFalse(text.contains(" "), "\(event.name.rawValue).\(name)")
                    XCTAssertFalse(text.contains("/"), "\(event.name.rawValue).\(name)")
                    XCTAssertFalse(text.isEmpty, "\(event.name.rawValue).\(name)")
                case .list(let items):
                    for item in items {
                        XCTAssertLessThanOrEqual(item.count, 24)
                        XCTAssertFalse(item.contains(" "))
                        XCTAssertFalse(item.contains("/"))
                    }
                }
            }
        }
    }

    func testCountsAreAlwaysBuckets() {
        let buckets: Set<String> = ["0", "1", "2-5", "6-20", "21+"]
        let countNames: Set<String> = ["count", "skipped", "worktrees", "stale", "protected", "repos", "leftovers",
                                       "idle_processes", "items", "skills", "mcp_servers", "plugins", "findings",
                                       "linked", "accounts"]
        for event in everyEvent() {
            for (name, value) in event.properties where countNames.contains(name) {
                guard case .text(let text) = value else { return XCTFail("\(name) must be a bucket") }
                XCTAssertTrue(buckets.contains(text), "\(event.name.rawValue).\(name) = \(text)")
            }
        }
    }

    func testStepsAndLevelsAreClampedToSmallNumbers() {
        XCTAssertEqual(AnalyticsEvent.onboardingStepViewed(step: 99).properties["step"],
                       AnalyticsValue.int(AnalyticsEvent.highestOnboardingStep))
        XCTAssertEqual(AnalyticsEvent.highestOnboardingStep, max(6, OnboardingModel.Screen.allCases.count),
                       "a setup step added later keeps its own number")
        XCTAssertEqual(AnalyticsEvent.onboardingStepViewed(step: -2).properties["step"], AnalyticsValue.int(1))
        XCTAssertEqual(AnalyticsEvent.onboardingSkipped(atStep: 0).properties["at_step"], AnalyticsValue.int(1))
    }

    func testTheSetupEventsCarryOnlyFixedIds() {
        // Goals: the fixed ids, once each, in the fixed order, whatever order they were given in.
        let goals = AnalyticsEvent.onboardingGoalsChosen([.awake, .limits, .awake, .needsYou])
        XCTAssertEqual(goals.properties["goals"], AnalyticsValue.list(["limits", "needs_you", "awake"]))
        XCTAssertEqual(AnalyticsEvent.onboardingGoalsChosen([]).properties["goals"], AnalyticsValue.list([]))
        // Results: "goal:ok" or "goal:failed", never the words of the screen.
        let applied = AnalyticsEvent.onboardingApplied([
            OnboardingGoalResult(goal: .memory, ok: false, text: "Couldn't change Work: permission denied", canRetry: true),
            OnboardingGoalResult(goal: .limits, ok: true, text: "Limits on for Work", canRetry: false)])
        XCTAssertEqual(applied.properties["results"], AnalyticsValue.list(["limits:ok", "memory:failed"]))
        XCTAssertEqual(AnalyticsEvent.notificationPermissionResult(.denied).properties["result"], AnalyticsValue.text("denied"))
        XCTAssertEqual(AnalyticsEvent.featureToggled(.sessionLimits, on: true, source: .onboarding).properties["source"],
                       AnalyticsValue.text("onboarding"))
    }

    func testTheLibraryEventNamesToolsOnceAndInOrder() {
        let event = AnalyticsEvent.libraryScanned(items: 3, skills: 1, mcpServers: 1, plugins: 1, findings: 0,
                                                  tools: [.codex, .claude, .codex])
        XCTAssertEqual(event.properties["tools"], AnalyticsValue.list(["claude", "codex"]))
    }

    func testPropertyValuesAreTheDocumentedChoices() {
        let event = AnalyticsEvent.featureToggled(.appsFollowSwitch, on: false, source: .card)
        XCTAssertEqual(event.properties["feature"], AnalyticsValue.text("apps_follow_switch"))
        XCTAssertEqual(event.properties["source"], AnalyticsValue.text("card"))
        XCTAssertEqual(AnalyticsEvent.errorShown(area: .loginItem, code: .nothingDone).properties["area"],
                       AnalyticsValue.text("login_item"))
        XCTAssertEqual(AnalyticsEvent.errorShown(area: .loginItem, code: .nothingDone).properties["code"],
                       AnalyticsValue.text("nothing_done"))
        XCTAssertEqual(AnalyticsEvent.appLaunched(source: .loginItem, firstLaunch: false).properties["launch_source"],
                       AnalyticsValue.text("login_item"))
        XCTAssertEqual(AnalyticsEvent.lidRunEnded(reason: .lowBattery).properties["reason"], AnalyticsValue.text("low_battery"))
        XCTAssertEqual(AnalyticsEvent.loginItemResult(.launchAgent).properties["status"], AnalyticsValue.text("launch_agent"))
        XCTAssertEqual(AnalyticsEvent.analyticsOptedIn(source: .nowCard).properties["source"], AnalyticsValue.text("now_card"))
        XCTAssertEqual(AnalyticsEvent.cleanupConfirmShown(kind: .nodeModules, count: 4).properties["kind"],
                       AnalyticsValue.text("node_modules"))
    }

    func testEveryEventHasASummaryLine() {
        for name in AnalyticsEventName.allCases {
            XCTAssertFalse(name.summary.isEmpty, name.rawValue)
            XCTAssertFalse(name.summary.contains("\n"), name.rawValue)
        }
        XCTAssertEqual(AnalyticsText.sentList.count, AnalyticsEventName.allCases.count)
        XCTAssertEqual(AnalyticsText.sentList.map { $0.name }, AnalyticsEventName.allCases.map { $0.rawValue })
    }

    func testTheWordsPromiseWhatTheSpecSays() {
        XCTAssertEqual(AnalyticsText.settingsLine,
                       "Off by default. Helps decide what to build next. No names, paths, prompts or code, ever.")
        XCTAssertEqual(AnalyticsText.heldNote,
                       "If you turn stats on, events from the current run so far are included.")
        XCTAssertEqual(AnalyticsText.askAccept, "Share stats")
        XCTAssertEqual(AnalyticsText.askDecline, "No thanks")
        XCTAssertEqual(AnalyticsText.whatsSentTitle, "What's sent")
    }
}

// MARK: - The request body

final class AnalyticsPayloadTests: XCTestCase {
    func testTheBatchAddress() {
        XCTAssertEqual(AnalyticsRules.batchURL(host: URL(string: "https://us.i.posthog.com")!)?.absoluteString,
                       "https://us.i.posthog.com/batch/")
        XCTAssertEqual(AnalyticsRules.batchURL(host: URL(string: "https://eu.i.posthog.com/")!)?.absoluteString,
                       "https://eu.i.posthog.com/batch/")
        XCTAssertEqual(AnalyticsRules.batchURL(host: URL(string: "https://example.com/ph?x=1#y")!)?.absoluteString,
                       "https://example.com/ph/batch/")
    }

    func testTheBodyHasTheKeyAndTheBatch() throws {
        let events = [queued(.tabViewed(.library)), queued(.settingsOpened, at: 1_700_000_100)]
        let body = jsonObject(AnalyticsRules.payload(key: "phc_test", distinctId: "id-1", events: events))
        XCTAssertEqual(body["api_key"] as? String, "phc_test")
        let batch = try XCTUnwrap(body["batch"] as? [[String: Any]])
        XCTAssertEqual(batch.count, 2)
        XCTAssertEqual(batch[0]["event"] as? String, "tab_viewed")
        XCTAssertEqual(batch[0]["distinct_id"] as? String, "id-1")
        XCTAssertEqual(batch[1]["event"] as? String, "settings_opened")
        let stamp = try XCTUnwrap(batch[0]["timestamp"] as? String)
        XCTAssertNotNil(ISO8601DateFormatter().date(from: stamp.components(separatedBy: ".").first! + "Z"),
                        "ISO 8601: \(stamp)")
    }

    func testEveryEventCarriesTheMarkersAndTheSuperProperties() throws {
        let body = jsonObject(AnalyticsRules.payload(key: "k", distinctId: "id", events: [queued(.tabViewed(.now))]))
        let batch = try XCTUnwrap(body["batch"] as? [[String: Any]])
        let properties = try XCTUnwrap(batch[0]["properties"] as? [String: Any])
        XCTAssertEqual(properties["$process_person_profile"] as? Bool, false)
        XCTAssertEqual(properties["$geoip_disable"] as? Bool, true)
        XCTAssertEqual(properties["$lib"] as? String, "keel-mac")
        XCTAssertEqual(properties["tab"] as? String, "now")
        XCTAssertEqual(properties["app_version"] as? String, "0.12.0")
        XCTAssertEqual(properties["macos"] as? String, "15.1")
        XCTAssertEqual(properties["arch"] as? String, "arm64")
        XCTAssertEqual(properties["session_id"] as? String, "session-1")
        XCTAssertEqual(properties["install_age"] as? String, "2-7")
        XCTAssertEqual(properties["accounts"] as? String, "2-5")
    }

    func testTheFullPropertySetOfEveryEventIsExactlyWhatItDeclares() throws {
        let allowed = Set(AnalyticsContext.propertyNames).union(["$process_person_profile", "$geoip_disable", "$lib"])
        let events = everyEvent().map { queued($0) }
        let body = jsonObject(AnalyticsRules.payload(key: "k", distinctId: "id", events: events))
        let batch = try XCTUnwrap(body["batch"] as? [[String: Any]])
        XCTAssertEqual(batch.count, events.count)
        for (index, item) in batch.enumerated() {
            let name = events[index].name
            let keys = Set((item["properties"] as? [String: Any] ?? [:]).keys)
            XCTAssertEqual(keys, allowed.union(name.propertyNames), name.rawValue)
        }
    }

    func testAPropertyThatIsNotDeclaredIsDroppedAtPayloadTime() throws {
        var event = queued(.tabViewed(.now))
        event.properties["path"] = AnalyticsValue.text("/Users/me/secret")
        event.properties["email"] = AnalyticsValue.text("me@example.com")
        let body = jsonObject(AnalyticsRules.payload(key: "k", distinctId: "id", events: [event]))
        let batch = try XCTUnwrap(body["batch"] as? [[String: Any]])
        let properties = try XCTUnwrap(batch[0]["properties"] as? [String: Any])
        XCTAssertNil(properties["path"])
        XCTAssertNil(properties["email"])
        XCTAssertEqual(properties["tab"] as? String, "now")
    }

    func testTheBodyNeverContainsTheHomeFolderOrAnyName() throws {
        let events = everyEvent().map { queued($0) }
        let data = try XCTUnwrap(AnalyticsRules.payload(key: "k", distinctId: "id", events: events))
        // JSONSerialization writes "/" as "\/": undo that, or the path checks could never fail.
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        XCTAssertFalse(text.contains(NSHomeDirectory()))
        XCTAssertFalse(text.contains("/Users/"))
    }

    func testAnEmptyBatchStillMakesValidJSON() {
        let body = jsonObject(AnalyticsRules.payload(key: "k", distinctId: "id", events: []))
        XCTAssertEqual((body["batch"] as? [Any])?.count, 0)
    }

    func testAppendingKeepsTheNewestFiveHundred() {
        var list: [QueuedAnalyticsEvent] = []
        for index in 0..<520 {
            list = AnalyticsRules.appending(queued(.settingsOpened, at: TimeInterval(1_700_000_000 + index)),
                                            to: list, limit: AnalyticsClient.maxQueued)
        }
        XCTAssertEqual(list.count, 500)
        XCTAssertEqual(list.first?.timestamp, Date(timeIntervalSince1970: 1_700_000_020))
        XCTAssertEqual(list.last?.timestamp, Date(timeIntervalSince1970: 1_700_000_519))
    }

    func testTheContextCarriesNoIdentifierOfThePerson() {
        let keys = Set(sampleContext().properties().keys)
        XCTAssertEqual(keys, Set(AnalyticsContext.propertyNames))
        XCTAssertEqual(AnalyticsContext.macOSText(major: 15, minor: 1), "15.1")
        XCTAssertTrue(["arm64", "x86_64"].contains(AnalyticsContext.currentArch))
    }
}

// MARK: - The queue and the sending

final class AnalyticsClientTests: XCTestCase {
    private let host = URL(string: "https://us.i.posthog.com")!
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeClient(_ transport: FakeAnalyticsTransport) -> AnalyticsClient {
        let queue = DispatchQueue(label: "test.analytics")
        return AnalyticsClient(key: "phc_test", host: host, queue: queue, makeTransport: { transport })!
    }

    private func record(_ client: AnalyticsClient, _ count: Int, now: Date? = nil) {
        for _ in 0..<count { client.record(queued(.settingsOpened), now: now ?? start) }
        client.drain()
    }

    func testAHostThatCannotMakeAnAddressGivesNoClient() {
        let queue = DispatchQueue(label: "test.none")
        XCTAssertNil(AnalyticsClient(key: "k", host: URL(string: "mailto:a@b.c")!, queue: queue))
    }

    func testNothingIsKeptOrSentWhileOff() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.off)
        record(client, 50)
        client.flush(now: start)
        client.drain()
        XCTAssertEqual(client.queuedCount, 0)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testNothingIsSentWhileHoldingNoMatterHowManyEventsOrHowLong() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        record(client, 120)
        client.tick(now: start.addingTimeInterval(3 * 3600))
        client.drain()
        XCTAssertEqual(client.queuedCount, 120)
        XCTAssertTrue(transport.requests.isEmpty, "no network call without consent")
    }

    func testHoldingKeepsAtMostFiveHundredAndDropsTheOldest() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        for index in 0..<530 {
            client.record(queued(.settingsOpened, at: TimeInterval(1_700_000_000 + index)))
        }
        client.drain()
        let kept = client.queuedEvents
        XCTAssertEqual(kept.count, 500)
        XCTAssertEqual(kept.first?.timestamp, Date(timeIntervalSince1970: 1_700_000_030))
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testDecliningDropsEverythingThatWasHeld() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        record(client, 10)
        client.setState(.off)
        client.drain()
        XCTAssertEqual(client.queuedCount, 0)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testOptingInSendsWhatWasHeldWithTheFirstFlush() throws {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        record(client, 5)
        client.setState(.sending(id: "uuid-1"))
        client.record(queued(.analyticsOptedIn(source: .settings)), now: start)
        client.flush(now: start)
        client.drain()
        XCTAssertEqual(transport.requests.count, 1)
        let body = jsonObject(transport.requests[0].httpBody)
        let batch = try XCTUnwrap(body["batch"] as? [[String: Any]])
        XCTAssertEqual(batch.count, 6)
        XCTAssertEqual(batch.last?["event"] as? String, "analytics_opted_in")
        XCTAssertEqual(batch[0]["distinct_id"] as? String, "uuid-1")
        XCTAssertEqual(client.queuedCount, 0)
    }

    func testTheRequestIsAJSONPostToTheBatchAddressWithNoCookies() throws {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 1)
        client.flush(now: start)
        client.drain()
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://us.i.posthog.com/batch/")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.timeoutInterval, 15)
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertEqual(jsonObject(request.httpBody)["api_key"] as? String, "phc_test")
    }

    func testThirtyWaitingEventsTriggerASend() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 29)
        XCTAssertTrue(transport.requests.isEmpty)
        record(client, 1)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(client.queuedCount, 0)
    }

    func testTheTickSendsOnlyAfterThirtyMinutes() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 3)
        // The client counts from its creation (now), so a launch waits the normal 30 minutes.
        let made = Date()
        client.tick(now: made.addingTimeInterval(5 * 60))
        client.drain()
        XCTAssertEqual(transport.requests.count, 0, "5 minutes after launch is too soon")
        client.tick(now: made.addingTimeInterval(31 * 60))
        client.drain()
        XCTAssertEqual(transport.requests.count, 1)
        record(client, 3)
        client.tick(now: made.addingTimeInterval(60 * 60))
        client.drain()
        XCTAssertEqual(transport.requests.count, 1, "29 minutes after the last send is too soon")
        client.tick(now: made.addingTimeInterval(62 * 60))
        client.drain()
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testTheTickDoesNothingWhileHolding() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        record(client, 3)
        client.tick(now: start)
        client.drain()
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testAFailedSendKeepsTheEventsAndWaitsBeforeTryingAgain() {
        let transport = FakeAnalyticsTransport()
        transport.fallback = .failure(Offline())
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 30, now: start)                           // 30th event triggers a send that fails
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(client.queuedCount, 30, "kept for the next try")
        // More events inside the 5 minute back-off must not retry.
        record(client, 40, now: start.addingTimeInterval(60))
        XCTAssertEqual(transport.requests.count, 1, "no tight retry loop")
        // After the back-off the next trigger tries again, and this time it works.
        transport.fallback = .success(HTTPResponse(status: 200, body: Data()))
        record(client, 1, now: start.addingTimeInterval(6 * 60))
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(client.queuedCount, 0)
    }

    func testAServerErrorCountsAsAFailure() {
        let transport = FakeAnalyticsTransport()
        transport.fallback = .success(HTTPResponse(status: 500, body: Data()))
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 2)
        client.flush(now: start)
        client.drain()
        XCTAssertEqual(client.queuedCount, 2)
    }

    func testARedirectAnswerCountsAsAFailure() {
        let transport = FakeAnalyticsTransport()
        transport.fallback = .success(HTTPResponse(status: 302, body: Data()))
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 2)
        client.flush(now: start)
        client.drain()
        XCTAssertEqual(client.queuedCount, 2)
    }

    func testBigQueuesGoOutInChunksOfAHundredAndStopAtTheFirstFailure() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        record(client, 250)
        transport.results = [.success(HTTPResponse(status: 200, body: Data())), .failure(Offline())]
        client.setState(.sending(id: "id"))
        client.flush(now: start)
        client.drain()
        XCTAssertEqual(transport.requests.count, 2)
        let first = (jsonObject(transport.requests[0].httpBody)["batch"] as? [Any])?.count
        XCTAssertEqual(first, 100)
        XCTAssertEqual(client.queuedCount, 150, "the accepted chunk is gone, the rest is kept")
    }

    func testQuitSendsWhatWaitsAndReturnsQuicklyWhenNothingWaits() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 4)
        // A long cap: flushAndWait returns as soon as the send is done, and a busy CI machine may take a while.
        client.flushAndWait(timeout: 30, now: start)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(client.queuedCount, 0)
        // Nothing waits: it returns at once. The bound only has to tell that apart from waiting out the 30 s cap.
        let before = Date()
        client.flushAndWait(timeout: 30, now: start)
        XCTAssertLessThan(Date().timeIntervalSince(before), 10)
        XCTAssertEqual(transport.requests.count, 1, "nothing left to send")
    }

    func testQuitWithoutConsentSendsNothing() {
        let transport = FakeAnalyticsTransport()
        let client = makeClient(transport)
        client.setState(.holding)
        record(client, 4)
        client.flushAndWait(timeout: 1, now: start)
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testTurningStatsOffAfterOnDropsTheQueue() {
        let transport = FakeAnalyticsTransport()
        transport.fallback = .failure(Offline())
        let client = makeClient(transport)
        client.setState(.sending(id: "id"))
        record(client, 5)
        client.flush(now: start)
        client.drain()
        XCTAssertEqual(client.queuedCount, 5)
        client.setState(.off)
        client.drain()
        XCTAssertEqual(client.queuedCount, 0)
    }
}

// MARK: - What is kept on the Mac

final class AnalyticsStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() {
        super.setUp()
        suite = "keel.analytics.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testThereIsNoIdUntilOneIsMade() {
        XCTAssertNil(AnalyticsStore(defaults: defaults).id())
    }

    func testTheIdIsARandomUUIDThatIsKeptAndThenDeleted() {
        let store = AnalyticsStore(defaults: defaults)
        let id = store.createId()
        XCTAssertNotNil(UUID(uuidString: id))
        XCTAssertEqual(store.id(), id)
        XCTAssertEqual(defaults.string(forKey: "analyticsId.v1"), id)
        store.deleteId()
        XCTAssertNil(store.id())
        XCTAssertNil(defaults.object(forKey: "analyticsId.v1"))
    }

    func testTurningStatsOnAgainMakesAFreshId() {
        let store = AnalyticsStore(defaults: defaults)
        let first = store.createId()
        store.deleteId()
        let second = store.createId()
        XCTAssertNotEqual(first, second)
    }

    func testFirstSeenAndLastActiveRoundTrip() {
        let store = AnalyticsStore(defaults: defaults)
        XCTAssertNil(store.firstSeen())
        XCTAssertNil(store.lastActive())
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        store.saveFirstSeen(when)
        store.saveLastActive(when.addingTimeInterval(60))
        XCTAssertEqual(store.firstSeen(), when)
        XCTAssertEqual(store.lastActive(), when.addingTimeInterval(60))
    }

    func testAnUnreadableDateIsTreatedAsMissing() {
        defaults.set("not a date", forKey: "analyticsFirstSeen.v1")
        defaults.set(-5.0, forKey: "analyticsLastActive.v1")
        let store = AnalyticsStore(defaults: defaults)
        XCTAssertNil(store.firstSeen())
        XCTAssertNil(store.lastActive())
    }

    func testOncePerInstallToolsRoundTrip() {
        let store = AnalyticsStore(defaults: defaults)
        XCTAssertTrue(store.limitsSeen().isEmpty)
        store.saveLimitsSeen(["claude", "codex"])
        XCTAssertEqual(store.limitsSeen(), ["claude", "codex"])
    }

    func testSentLevelsRoundTrip() {
        let store = AnalyticsStore(defaults: defaults)
        XCTAssertTrue(store.levelsSent().isEmpty)
        store.saveLevelsSent(["claude.five_hour": [70: 1_700_000_000, 90: 1_700_000_000]])
        XCTAssertEqual(store.levelsSent()["claude.five_hour"]?[70], 1_700_000_000)
        XCTAssertEqual(store.levelsSent()["claude.five_hour"]?[90], 1_700_000_000)
    }
}
