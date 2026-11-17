// PressureAlertRulesTests.swift
// Tests for the memory pressure notification rule: when a polled level rises into an alerting level, the
// first reading after launch, escalation, the cooldown per level, and the calm minute before a new rise.
import XCTest
@testable import KeelCore

final class PressureAlertRulesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Feeds a list of (seconds from t0, level) readings through the rule and returns what was sent, in order.
    private func run(_ readings: [(TimeInterval, Pressure)], warnAt: WarnLevel = .elevated,
                     state start: PressureAlertState = PressureAlertState()) -> [(TimeInterval, PressureAlert)] {
        var state = start
        var sent: [(TimeInterval, PressureAlert)] = []
        for (offset, level) in readings {
            let result = PressureAlertRules.step(state: state, level: level, warnAt: warnAt,
                                                 now: t0.addingTimeInterval(offset))
            state = result.state
            if let alert = result.alert { sent.append((offset, alert)) }
        }
        return sent
    }

    private func alerts(_ readings: [(TimeInterval, Pressure)], warnAt: WarnLevel = .elevated) -> [PressureAlert] {
        run(readings, warnAt: warnAt).map { $0.1 }
    }

    func testNothingWhileNormal() {
        XCTAssertEqual(alerts([(0, .normal), (15, .normal), (30, .normal)]), [])
    }

    func testRiseToElevatedAlertsOnce() {
        XCTAssertEqual(alerts([(0, .normal), (15, .normal), (30, .warning), (35, .warning), (40, .warning)]),
                       [.gettingTight])
    }

    func testRiseToCriticalAlertsOnce() {
        XCTAssertEqual(alerts([(0, .normal), (15, .critical), (20, .critical)]), [.veryTight])
    }

    func testAlreadyElevatedAtLaunchAlertsOnTheFirstReading() {
        XCTAssertEqual(alerts([(0, .warning), (5, .warning)]), [.gettingTight])
        XCTAssertEqual(alerts([(0, .critical), (5, .critical)]), [.veryTight])
    }

    func testWarnAtOffNeverAlerts() {
        XCTAssertEqual(alerts([(0, .warning), (5, .critical), (10, .normal), (100, .critical)], warnAt: .off), [])
    }

    func testWarnAtCriticalIgnoresElevated() {
        XCTAssertEqual(alerts([(0, .normal), (15, .warning), (20, .warning)], warnAt: .critical), [])
        XCTAssertEqual(alerts([(0, .warning)], warnAt: .critical), [])
    }

    func testWarnAtCriticalStillAlertsOnCriticalAfterElevated() {
        XCTAssertEqual(alerts([(0, .normal), (15, .warning), (20, .critical)], warnAt: .critical), [.veryTight])
    }

    func testEscalationFromElevatedToCriticalAlwaysAlerts() {
        // The Elevated alert was sent a moment ago; Critical has its own cooldown, so it still goes out.
        let sent = run([(0, .normal), (15, .warning), (20, .critical)])
        XCTAssertEqual(sent.map { $0.1 }, [.gettingTight, .veryTight])
        XCTAssertEqual(sent.map { $0.0 }, [15, 20])
    }

    func testFallingLevelNeverAlerts() {
        XCTAssertEqual(alerts([(0, .critical), (5, .warning), (10, .warning), (15, .normal)]), [.veryTight])
    }

    func testCriticalFallingToElevatedDoesNotSendAGettingTightAlert() {
        XCTAssertEqual(alerts([(0, .normal), (15, .critical), (20, .warning), (25, .warning)]), [.veryTight])
    }

    func testAShortDipToNormalDoesNotAlertAgain() {
        // Back to Normal for only 15 s, then Elevated again: not a new episode.
        XCTAssertEqual(alerts([(0, .warning), (5, .normal), (20, .warning), (25, .warning)]), [.gettingTight])
    }

    func testAfterACalmMinuteANewRiseAlertsAgainOnceTheCooldownIsOver() {
        // First alert at t = 0. Calm from 100 s. Rise again at 700 s: more than the 10 minute cooldown.
        let sent = run([(0, .warning), (100, .normal), (170, .normal), (700, .warning), (705, .warning)])
        XCTAssertEqual(sent.map { $0.1 }, [.gettingTight, .gettingTight])
        XCTAssertEqual(sent.map { $0.0 }, [0, 700])
    }

    func testTheCooldownHoldsBackARiseThatCameTooSoon() {
        // A calm minute, then a new rise 3 minutes after the first alert: still inside the cooldown.
        XCTAssertEqual(alerts([(0, .warning), (10, .normal), (80, .normal), (180, .warning), (185, .warning)]),
                       [.gettingTight])
    }

    func testTheCooldownIsPerLevel() {
        // Elevated alerted at 0, Critical at 20, Critical again after a calm minute and 11 minutes.
        let sent = run([(0, .warning), (20, .critical), (30, .normal), (100, .normal), (700, .critical)])
        XCTAssertEqual(sent.map { $0.1 }, [.gettingTight, .veryTight, .veryTight])
    }

    func testCriticalAfterAShortDipFromCriticalIsStillHeldByItsCooldown() {
        // Critical, Normal for 5 s, Critical: a rise from Normal needs a calm minute, so nothing.
        XCTAssertEqual(alerts([(0, .critical), (5, .normal), (10, .critical)]), [.veryTight])
    }

    func testAShortDipDoesNotHideAHigherLevel() {
        // Elevated alerted, a 5 s dip to Normal, then Critical: Critical has not been told yet.
        XCTAssertEqual(alerts([(0, .normal), (15, .warning), (20, .normal), (25, .critical)]), [.gettingTight, .veryTight])
        // Critical alerted, a short dip, then Elevated: lower than what was already said, nothing.
        XCTAssertEqual(alerts([(0, .critical), (5, .normal), (10, .warning), (15, .warning)]), [.veryTight])
    }

    func testACalmMinuteForgetsWhatTheEpisodeAlerted() {
        var state = PressureAlertRules.step(state: PressureAlertState(), level: .critical, warnAt: .elevated, now: t0).state
        XCTAssertEqual(state.alertedSeverity, 2)
        state = PressureAlertRules.step(state: state, level: .normal, warnAt: .elevated, now: t0.addingTimeInterval(5)).state
        XCTAssertEqual(state.alertedSeverity, 2, "a short dip keeps it")
        state = PressureAlertRules.step(state: state, level: .normal, warnAt: .elevated, now: t0.addingTimeInterval(70)).state
        XCTAssertEqual(state.alertedSeverity, 0)
        XCTAssertTrue(state.armed)
    }

    func testCalmMinuteIsCountedFromTheFirstNormalReading() {
        var state = PressureAlertState(previous: .warning, armed: false, normalSince: nil,
                                       lastSent: [.gettingTight: t0.addingTimeInterval(-3600)])
        state = PressureAlertRules.step(state: state, level: .normal, warnAt: .elevated, now: t0).state
        XCTAssertFalse(state.armed)
        XCTAssertEqual(state.normalSince, t0)
        state = PressureAlertRules.step(state: state, level: .normal, warnAt: .elevated,
                                        now: t0.addingTimeInterval(59)).state
        XCTAssertFalse(state.armed)
        state = PressureAlertRules.step(state: state, level: .normal, warnAt: .elevated,
                                        now: t0.addingTimeInterval(60)).state
        XCTAssertTrue(state.armed)
        // A reading above Normal restarts the calm clock.
        state = PressureAlertRules.step(state: state, level: .warning, warnAt: .critical,
                                        now: t0.addingTimeInterval(61)).state
        XCTAssertNil(state.normalSince)
    }

    func testSeverityOrder() {
        XCTAssertLessThan(Pressure.normal.severity, Pressure.warning.severity)
        XCTAssertLessThan(Pressure.warning.severity, Pressure.critical.severity)
    }
}
