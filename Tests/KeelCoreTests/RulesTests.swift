// RulesTests.swift
// Unit tests for AwakeRules, LeakDetector, Fmt, ProfileDiscovery labels and Config decoding.
import XCTest
@testable import KeelCore

final class AwakeRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    private func decide(enabled: Bool = true, lastWork: TimeInterval? = 60, onAC: Bool = true, battery: Int? = 80,
                        floor: Int = 25, thermal: Int = 0, enabledAgo: TimeInterval = 3_600,
                        clamshell: Bool = false) -> AwakeDecision {
        AwakeRules.decide(enabled: enabled,
                          lastAgentWork: lastWork.map { now.addingTimeInterval(-$0) },
                          onAC: onAC, batteryPercent: battery, floor: floor, thermal: thermal,
                          enabledAt: now.addingTimeInterval(-enabledAgo), now: now, clamshell: clamshell)
    }

    func testDisabled() {
        let d = decide(enabled: false)
        XCTAssertFalse(d.hold)
        XCTAssertEqual(d.line, "Agent Awake is off")
    }

    func testFourHourLimit() {
        let d = decide(enabledAgo: 4 * 3_600 + 1)
        XCTAssertFalse(d.hold)
        XCTAssertTrue(d.autoDisable)
        XCTAssertEqual(d.line, "Agent Awake turned off after 4 hours")
        XCTAssertNotNil(d.safetyReason)
    }

    func testHot() {
        let d = decide(thermal: 2)
        XCTAssertFalse(d.hold)
        XCTAssertEqual(d.line, "Agent Awake is waiting · the Mac is hot")
        XCTAssertFalse(d.autoDisable)
    }

    func testLowBatteryOnBattery() {
        let d = decide(onAC: false, battery: 20)
        XCTAssertFalse(d.hold)
        XCTAssertEqual(d.line, "Agent Awake is waiting · the battery is at 20%")
    }

    func testLowBatteryOnACIsFine() {
        XCTAssertTrue(decide(onAC: true, battery: 5).hold)
    }

    func testFloorIsAtLeastTen() {
        XCTAssertFalse(decide(onAC: false, battery: 10, floor: 1).hold)
        XCTAssertTrue(decide(onAC: false, battery: 11, floor: 1).hold)
    }

    func testNoRecentAgentWork() {
        XCTAssertEqual(decide(lastWork: 11 * 60).line, "Agent Awake is on · no agent is working")
        XCTAssertEqual(decide(lastWork: nil).line, "Agent Awake is on · no agent is working")
    }

    func testHoldsWhenAgentsWorking() {
        let d = decide(lastWork: 30, onAC: false, enabledAgo: 3_600)
        XCTAssertTrue(d.hold)
        XCTAssertEqual(d.line, "Keeping your Mac awake while agents work · stops at 25% battery")
        // On power, or on a Mac without a battery, there is no battery stop to name.
        XCTAssertEqual(decide(lastWork: 30, onAC: true).line, "Keeping your Mac awake while agents work")
        XCTAssertEqual(decide(lastWork: 30, onAC: false, battery: nil).line, "Keeping your Mac awake while agents work")
    }

    func testTheFooterAddsTheClamshellHintWhileOn() {
        let holding = decide(clamshell: true)
        XCTAssertTrue(holding.hold)
        XCTAssertEqual(holding.line, "Keeping your Mac awake while agents work · lid can close")
        XCTAssertFalse(holding.line.contains("stops at"), "on power there is no battery level to stop at")
        XCTAssertEqual(decide(lastWork: nil, clamshell: true).line,
                       "Agent Awake is on · no agent is working · lid can close")
    }

    func testTheClamshellHintIsNotAddedWhenOffOrPaused() {
        XCTAssertEqual(decide(enabled: false, clamshell: true).line,
                       "Agent Awake is off")
        XCTAssertEqual(decide(thermal: 2, clamshell: true).line, "Agent Awake is waiting · the Mac is hot")
        XCTAssertEqual(decide(onAC: false, battery: 20, clamshell: true).line, "Agent Awake is waiting · the battery is at 20%")
    }

    func testClamshellNeedsPowerAndAnExternalDisplay() {
        XCTAssertTrue(AwakeRules.clamshellPossible(onAC: true, hasExternalDisplay: true))
        XCTAssertFalse(AwakeRules.clamshellPossible(onAC: true, hasExternalDisplay: false))
        XCTAssertFalse(AwakeRules.clamshellPossible(onAC: false, hasExternalDisplay: true))
        XCTAssertFalse(AwakeRules.clamshellPossible(onAC: false, hasExternalDisplay: false))
    }

    func testSleepNoticeNamesTheWorkingSession() {
        let notice = AwakeRules.sleepInterruptedWork(wasOn: true, workingName: "Claude Code in dunder")
        XCTAssertEqual(notice?.title, "Your Mac slept while Claude Code in dunder was working")
        XCTAssertEqual(notice?.body, "Closing the lid sleeps a MacBook even with Agent Awake on. To keep agents running with the lid closed, turn on lid-closed mode, or use clamshell mode: power adapter, external display and keyboard or mouse.")
    }

    func testTheSleepNoticeBlamesTheLidOnlyWhenItCanBeTheCause() {
        // A Mac mini or an iMac has no lid.
        let noLid = AwakeRules.sleepInterruptedWork(wasOn: true, workingName: "Codex in api", hasLid: false)
        XCTAssertEqual(noLid?.body, AwakeRules.sleepNoticeBodyNoLid)
        XCTAssertFalse(noLid?.body.contains("lid") ?? true)
        // Agent Awake had let go already: that is the reason, not the lid.
        let letGo = AwakeRules.sleepInterruptedWork(wasOn: true, workingName: "Codex in api", hasLid: true,
                                                    letGoReason: "the battery is at 18%")
        XCTAssertEqual(letGo?.body, "Agent Awake had stopped keeping it awake because the battery is at 18%.")
    }

    func testTheLetGoNotificationSaysTurnedOffOrWaiting() {
        let off = AwakeRules.letGoNotice(decide(enabledAgo: 4 * 3_600 + 1))
        XCTAssertEqual(off?.title, "Agent Awake turned off")
        XCTAssertTrue(off?.body.contains("Turn it on in the panel footer") ?? false)
        XCTAssertFalse(off?.body.contains("paused") ?? true)
        let hot = AwakeRules.letGoNotice(decide(thermal: 2))
        XCTAssertEqual(hot?.title, "Agent Awake is waiting")
        XCTAssertEqual(hot?.body, "Keel stopped keeping your Mac awake because the Mac is hot. It goes on by itself when that changes.")
        XCTAssertNil(AwakeRules.letGoNotice(decide(lastWork: 30)), "holding: nothing to say")
    }

    func testNoSleepNoticeWhenAwakeWasOffOrNothingWasWorking() {
        XCTAssertNil(AwakeRules.sleepInterruptedWork(wasOn: false, workingName: "Claude Code in dunder"))
        XCTAssertNil(AwakeRules.sleepInterruptedWork(wasOn: true, workingName: nil))
        XCTAssertNil(AwakeRules.sleepInterruptedWork(wasOn: true, workingName: ""))
        XCTAssertNil(AwakeRules.sleepInterruptedWork(wasOn: false, workingName: nil))
    }
}

final class LeakDetectorTests: XCTestCase {
    private let gib: UInt64 = 1_073_741_824
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testAlertCarriesTheToolKind() {
        var detector = LeakDetector(thresholdBytes: gib)
        _ = detector.update(samples: [LeakSample(pid: 1, name: "app", totalBytes: gib, kind: .codex)], now: t0)
        let alerts = detector.update(samples: [LeakSample(pid: 1, name: "app", totalBytes: gib * 3, kind: .codex)],
                                     now: t0.addingTimeInterval(60))
        XCTAssertEqual(alerts.first?.kind, .codex)
    }

    func testAdviceNamesTheRightWayToResume() {
        XCTAssertEqual(LeakAdvice.forKind(.claudeCode).command, "claude --continue")
        XCTAssertEqual(LeakAdvice.forKind(.codex).command, "codex resume")
        XCTAssertEqual(LeakAdvice.forKind(.gemini).command, "")
        XCTAssertEqual(LeakAdvice.forKind(.gemini).sentence, "Quit and restart it to free the memory.")
        XCTAssertFalse(LeakAdvice.forKind(.claudeCode).sentence.contains("`"), "no backticks: they would show literally")
    }

    func testAlertsOnFastGrowth() {
        var detector = LeakDetector(thresholdBytes: 2 * gib)
        XCTAssertTrue(detector.update(samples: [LeakSample(pid: 1, name: "app", totalBytes: gib)], now: t0).isEmpty)
        let alerts = detector.update(samples: [LeakSample(pid: 1, name: "app", totalBytes: gib * 7 / 2)],
                                     now: t0.addingTimeInterval(120))
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].growthBytes, gib * 5 / 2)
        XCTAssertEqual(alerts[0].pid, 1)
    }

    func testNoAlertBelowThreshold() {
        var detector = LeakDetector(thresholdBytes: 2 * gib)
        _ = detector.update(samples: [LeakSample(pid: 1, name: "a", totalBytes: gib)], now: t0)
        let alerts = detector.update(samples: [LeakSample(pid: 1, name: "a", totalBytes: gib * 2)],
                                     now: t0.addingTimeInterval(60))
        XCTAssertTrue(alerts.isEmpty)
    }

    func testOldSamplesFallOutOfTheWindow() {
        var detector = LeakDetector(thresholdBytes: 2 * gib)
        _ = detector.update(samples: [LeakSample(pid: 1, name: "a", totalBytes: gib)], now: t0)
        // 12 minutes later the first sample is outside the 11 minute window.
        let alerts = detector.update(samples: [LeakSample(pid: 1, name: "a", totalBytes: gib * 4)],
                                     now: t0.addingTimeInterval(12 * 60))
        XCTAssertTrue(alerts.isEmpty)
    }

    func testForgetsFinishedAgents() {
        var detector = LeakDetector(thresholdBytes: 2 * gib)
        _ = detector.update(samples: [LeakSample(pid: 1, name: "a", totalBytes: gib)], now: t0)
        _ = detector.update(samples: [], now: t0.addingTimeInterval(30))
        // A new process that reuses pid 1 starts from scratch.
        let alerts = detector.update(samples: [LeakSample(pid: 1, name: "a", totalBytes: gib * 4)],
                                     now: t0.addingTimeInterval(60))
        XCTAssertTrue(alerts.isEmpty)
    }
}

final class FmtTests: XCTestCase {
    func testBytes() {
        XCTAssertEqual(Fmt.bytes(4_509_715_661), "4.2 GB")
        XCTAssertEqual(Fmt.bytes(850 * 1_048_576), "850 MB")
        XCTAssertEqual(Fmt.bytes(12 * 1_024), "12 KB")
        XCTAssertEqual(Fmt.bytes(0), "0 KB")
    }

    func testRamSize() {
        XCTAssertEqual(Fmt.ramSize(64 * 1_073_741_824), "64 GB")
    }

    func testDuration() {
        XCTAssertEqual(Fmt.duration(6_240), "1 h 44 m")
        XCTAssertEqual(Fmt.duration(720), "12 m")
        XCTAssertEqual(Fmt.duration(10), "1 m")
        XCTAssertEqual(Fmt.duration(2 * 86_400 + 3 * 3_600), "2 d 3 h")
    }

    func testRelative() {
        let now = Date()
        XCTAssertEqual(Fmt.relative(from: now.addingTimeInterval(-10), now: now), "just now")
        XCTAssertEqual(Fmt.relative(from: now.addingTimeInterval(-120), now: now), "2 min ago")
        XCTAssertEqual(Fmt.relative(from: now.addingTimeInterval(-3 * 3_600), now: now), "3 h ago")
        XCTAssertEqual(Fmt.relative(from: now.addingTimeInterval(-5 * 86_400), now: now), "5 d ago")
    }
}

final class ProfileAndConfigTests: XCTestCase {
    func testDefaultLabels() {
        XCTAssertEqual(ProfileDiscovery.defaultLabel(forDir: "/Users/me/.claude", home: "/Users/me"), "Default")
        XCTAssertEqual(ProfileDiscovery.defaultLabel(forDir: "/Users/me/.claude-work", home: "/Users/me"), "Work")
        XCTAssertEqual(ProfileDiscovery.defaultLabel(forDir: "/Users/me/.claude-client-a", home: "/Users/me"), "Client-a")
    }

    func testConfigDecodesMissingKeysWithDefaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        XCTAssertEqual(config, Config())
        XCTAssertNil(config.scanRoots)
        XCTAssertEqual(config.staleDays, 7)
        XCTAssertEqual(config.leakThresholdGB, 2)
        XCTAssertEqual(config.awakeBatteryFloor, 25)
    }

    func testConfigClampsValues() throws {
        let json = "{\"staleDays\":500,\"leakThresholdGB\":0,\"awakeBatteryFloor\":3}"
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        XCTAssertEqual(config.staleDays, 60)
        XCTAssertEqual(config.leakThresholdGB, 1)
        XCTAssertEqual(config.awakeBatteryFloor, 10)
    }

    func testConfigRoundTrip() throws {
        var config = Config()
        config.scanRoots = ["/a", "/b"]
        config.profileLabels = ["/x": "Work"]
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: data), config)
    }

    func testOrigKeyMatchesScriptRule() {
        XCTAssertEqual(Paths.origKey(forProfileDir: "/Users/me/my dir/.claude"), "_Users_me_my_dir_.claude")
    }
}
