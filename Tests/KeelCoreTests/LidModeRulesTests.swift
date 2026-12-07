// LidModeRulesTests.swift
// Unit tests for LidModeRules (when lid-closed mode may ask for the password, when it must stop),
// its sentences, the Config fields behind the setting, and the longer Agent Awake time limit.
import XCTest
@testable import KeelCore

final class LidModeRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    private func inputs(settingOn: Bool = true, awakeOn: Bool = true, awakeHolding: Bool = true,
                        agentWorking: Bool = true, onAC: Bool = true, battery: Int? = 80, floor: Int = 25,
                        thermal: Int = 0, deadlineIn: TimeInterval? = 3_600) -> LidModeInputs {
        return LidModeInputs(settingOn: settingOn, awakeOn: awakeOn, awakeHolding: awakeHolding,
                             agentWorking: agentWorking, onAC: onAC, batteryPercent: battery, floor: floor,
                             thermal: thermal, now: now,
                             deadline: deadlineIn.map { now.addingTimeInterval($0) })
    }

    // MARK: - Engage

    func testEngagesWhenEveryConditionHolds() {
        XCTAssertEqual(LidModeRules.engage(inputs()), .engage)
    }

    func testDoesNotEngageWithTheSettingOff() {
        XCTAssertEqual(LidModeRules.engage(inputs(settingOn: false)), .blocked(.settingOff))
    }

    func testDoesNotEngageWithAgentAwakeOff() {
        XCTAssertEqual(LidModeRules.engage(inputs(awakeOn: false)), .blocked(.awakeOff))
    }

    func testDoesNotEngageWithoutAnAgentWorking() {
        XCTAssertEqual(LidModeRules.engage(inputs(agentWorking: false)), .blocked(.noAgentWork))
    }

    func testDoesNotEngageWhenSeriousOrCriticalHeat() {
        XCTAssertEqual(LidModeRules.engage(inputs(thermal: 2)), .blocked(.hot))
        XCTAssertEqual(LidModeRules.engage(inputs(thermal: 3)), .blocked(.hot))
        XCTAssertEqual(LidModeRules.engage(inputs(thermal: 1)), .engage)
    }

    func testOnACTheBatteryLevelDoesNotMatter() {
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: true, battery: 3)), .engage)
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: true, battery: nil)), .engage)
    }

    func testOnBatteryItNeedsALevelAboveTheFloor() {
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: 26, floor: 25)), .engage)
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: 25, floor: 25)), .blocked(.lowBattery(25)))
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: 10, floor: 25)), .blocked(.lowBattery(10)))
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: nil)), .blocked(.lowBattery(nil)))
    }

    func testTheFloorNeverCountsAsLessThanTen() {
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: 10, floor: 1)), .blocked(.lowBattery(10)))
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: 11, floor: 1)), .engage)
    }

    func testTheBlocksAreCheckedInOrder() {
        // Setting off wins over everything; Agent Awake off wins over heat; heat over battery; battery over idle.
        XCTAssertEqual(LidModeRules.engage(inputs(settingOn: false, awakeOn: false, thermal: 3)), .blocked(.settingOff))
        XCTAssertEqual(LidModeRules.engage(inputs(awakeOn: false, thermal: 3)), .blocked(.awakeOff))
        XCTAssertEqual(LidModeRules.engage(inputs(onAC: false, battery: 5, thermal: 3)), .blocked(.hot))
        XCTAssertEqual(LidModeRules.engage(inputs(agentWorking: false, onAC: false, battery: 5)), .blocked(.lowBattery(5)))
    }

    // MARK: - Stop

    func testKeepsGoingWhileEverythingIsFine() {
        XCTAssertNil(LidModeRules.stop(inputs()))
        XCTAssertNil(LidModeRules.stop(inputs(agentWorking: false)))   // between turns, within the 10 minutes
    }

    func testStopsWhenTheSettingIsTurnedOff() {
        XCTAssertEqual(LidModeRules.stop(inputs(settingOn: false)), .settingOff)
    }

    func testStopsWhenAgentAwakeIsTurnedOff() {
        XCTAssertEqual(LidModeRules.stop(inputs(awakeOn: false)), .awakeOff)
    }

    func testStopsWhenAgentAwakeLetsGo() {
        // No agent worked for 10 minutes (or Agent Awake paused for heat, battery or its limit).
        XCTAssertEqual(LidModeRules.stop(inputs(awakeHolding: false)), .awakePaused)
    }

    func testStopsAtTheDeadline() {
        XCTAssertNil(LidModeRules.stop(inputs(deadlineIn: 1)))
        XCTAssertEqual(LidModeRules.stop(inputs(deadlineIn: 0)), .timeLimit)
        XCTAssertEqual(LidModeRules.stop(inputs(deadlineIn: -60)), .timeLimit)
        XCTAssertNil(LidModeRules.stop(inputs(deadlineIn: nil)))
    }

    func testStopsWhenHot() {
        XCTAssertEqual(LidModeRules.stop(inputs(thermal: 2)), .hot)
        XCTAssertNil(LidModeRules.stop(inputs(thermal: 1)))
    }

    func testStopsAtOrBelowTheFloorOnBatteryOnly() {
        // At the floor itself the run ends with the low-battery sentence (the same boundary as starting,
        // as Agent Awake's own pause and as the root watchdog).
        XCTAssertEqual(LidModeRules.stop(inputs(onAC: false, battery: 24, floor: 25)), .lowBattery)
        XCTAssertEqual(LidModeRules.stop(inputs(onAC: false, battery: 25, floor: 25)), .lowBattery)
        XCTAssertNil(LidModeRules.stop(inputs(onAC: false, battery: 26, floor: 25)))
        XCTAssertNil(LidModeRules.stop(inputs(onAC: true, battery: 4, floor: 25)))
        XCTAssertEqual(LidModeRules.stop(inputs(onAC: false, battery: nil)), .lowBattery)
    }

    func testTheStopFloorIsAlsoAtLeastTen() {
        XCTAssertEqual(LidModeRules.stop(inputs(onAC: false, battery: 9, floor: 1)), .lowBattery)
        XCTAssertEqual(LidModeRules.stop(inputs(onAC: false, battery: 10, floor: 1)), .lowBattery)
        XCTAssertNil(LidModeRules.stop(inputs(onAC: false, battery: 11, floor: 1)))
    }

    func testTheStopAndTheStartBoundariesAgree() {
        for percent in [9, 10, 11, 24, 25, 26] {
            let start = LidModeRules.engage(inputs(onAC: false, battery: percent, floor: 25))
            let stop = LidModeRules.stop(inputs(onAC: false, battery: percent, floor: 25))
            let startBlocked = (start != .engage)
            XCTAssertEqual(startBlocked, stop == .lowBattery, "battery \(percent) %")
        }
    }

    func testTheTimeLimitIsCheckedBeforeAgentAwakeTurnsOff() {
        // Agent Awake turns itself off at its own limit; the run should then end with the time-limit
        // sentence, not silently as "Agent Awake off".
        XCTAssertEqual(LidModeRules.stop(inputs(awakeOn: false, deadlineIn: 0)), .timeLimit)
        XCTAssertEqual(LidModeRules.stop(inputs(awakeOn: false, deadlineIn: -5)), .timeLimit)
        XCTAssertEqual(LidModeRules.stop(inputs(awakeOn: false, deadlineIn: 600)), .awakeOff)
        // The setting turned off still wins over everything.
        XCTAssertEqual(LidModeRules.stop(inputs(settingOn: false, awakeOn: false, deadlineIn: -5)), .settingOff)
    }

    func testTheStopsAreCheckedInOrder() {
        XCTAssertEqual(LidModeRules.stop(inputs(awakeHolding: false, onAC: false, battery: 5, thermal: 3, deadlineIn: -1)), .timeLimit)
        XCTAssertEqual(LidModeRules.stop(inputs(awakeHolding: false, onAC: false, battery: 5, thermal: 3)), .hot)
        XCTAssertEqual(LidModeRules.stop(inputs(awakeHolding: false, onAC: false, battery: 5)), .lowBattery)
        XCTAssertEqual(LidModeRules.stop(inputs(awakeHolding: false)), .awakePaused)
    }

    func testOnlySafetyStopsHaveASentence() {
        XCTAssertNotNil(LidModeRules.stopNote(.hot))
        XCTAssertNotNil(LidModeRules.stopNote(.lowBattery))
        XCTAssertNotNil(LidModeRules.stopNote(.timeLimit))
        XCTAssertNil(LidModeRules.stopNote(.settingOff))
        XCTAssertNil(LidModeRules.stopNote(.awakeOff))
        XCTAssertNil(LidModeRules.stopNote(.awakePaused))
    }

    // MARK: - Leftover state

    func testLeftoverIsSleepOffWithNoLiveWatchdog() {
        XCTAssertTrue(LidModeRules.isLeftover(SleepGuardStatus(sleepDisabled: true, watchdogAlive: false)))
        XCTAssertFalse(LidModeRules.isLeftover(SleepGuardStatus(sleepDisabled: true, watchdogAlive: true)))
        XCTAssertFalse(LidModeRules.isLeftover(SleepGuardStatus(sleepDisabled: false, watchdogAlive: false)))
        XCTAssertFalse(LidModeRules.isLeftover(SleepGuardStatus(sleepDisabled: false, watchdogAlive: true)))
    }

    // MARK: - Words

    func testTheFooterSentences() {
        XCTAssertEqual(LidModeRules.activeLine(untilText: "2:30 am", floor: 25),
                       "Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery")
        XCTAssertEqual(LidModeRules.line(for: .noAgentWork), "Lid-closed mode can start once an agent works")
        XCTAssertEqual(LidModeRules.line(for: .awakeOff), "Lid-closed mode starts when Agent Awake is on")
        XCTAssertEqual(LidModeRules.line(for: .lowBattery(20)), "Lid-closed mode waits: battery at 20%")
        XCTAssertEqual(LidModeRules.cancelledNote, "Lid-closed mode not started (password cancelled)")
        XCTAssertEqual(LidModeRules.restoringLine, "Restoring normal sleep…")
    }

    func testTheClockTextIsTwelveHour() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 10
        parts.day = 22
        parts.hour = 2
        parts.minute = 30
        let date = calendar.date(from: parts)
        XCTAssertNotNil(date)
        if let date = date {
            XCTAssertEqual(LidModeRules.clockText(date), "2:30 am")
        }
    }

    func testTheClockTextUsesLowerCaseAmAndPmWithoutALeadingZero() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        func date(hour: Int, minute: Int) -> Date? {
            var parts = DateComponents()
            parts.year = 2026
            parts.month = 10
            parts.day = 22
            parts.hour = hour
            parts.minute = minute
            return calendar.date(from: parts)
        }
        XCTAssertEqual(date(hour: 14, minute: 5).map { LidModeRules.clockText($0) }, "2:05 pm")
        XCTAssertEqual(date(hour: 23, minute: 59).map { LidModeRules.clockText($0) }, "11:59 pm")
        XCTAssertEqual(date(hour: 0, minute: 10).map { LidModeRules.clockText($0) }, "12:10 am")
        XCTAssertEqual(date(hour: 12, minute: 0).map { LidModeRules.clockText($0) }, "12:00 pm")
    }

    func testTheFooterLinesWriteThePercentWithoutASpaceAndTheClockInTwelveHours() {
        XCTAssertEqual(LidModeRules.activeLine(untilText: "2:30 am", floor: 25),
                       "Keeping your Mac awake with the lid closed until 2:30 am \u{00B7} stops at 25% battery")
        XCTAssertEqual(LidModeRules.armedLine, "Lid-closed mode is on \u{00B7} start it when an agent works")
        // The password prompt opens only from the Start button: no line may say a run starts by itself.
        for line in [LidModeRules.armedLine, LidModeRules.offerLine, LidModeRules.offerNoticeBody, LidModeRules.nextTurnLine] {
            XCTAssertFalse(line.contains("starts when"), line)
        }
        XCTAssertEqual(LidModeRules.offerButton, "Start lid-closed mode")
        XCTAssertFalse(LidModeRules.line(for: .lowBattery(20)).contains(" %"))
        XCTAssertFalse(LidModeRules.warningText(floor: 25, hours: 4).contains(" %"))
        XCTAssertEqual(LidCheckText.reason(.lowBattery, batteryPercent: 18), "The battery was at 18%, so Keel let the Mac sleep.")
    }

    func testTheFooterTooltipForALaptopNamesWhereLidClosedModeIs() {
        XCTAssertTrue(AwakeRules.footerHelpLaptop.hasPrefix(AwakeRules.footerHelp))
        XCTAssertTrue(AwakeRules.footerHelpLaptop.contains("Settings > Mac"))
    }

    func testTheWarningCardText() {
        let text = LidModeRules.warningText(floor: 25, hours: 4)
        XCTAssertEqual(text, "While agents work with the lid closed, your Mac stays fully on, and the Apple menu cannot put it to sleep either. Use this only on a desk with airflow, never in a bag. Keel asks for your password when a run starts. The same prompt adds one small file, /Library/LaunchDaemons/app.keel.lid-restore.plist, that turns normal sleep back on at the next startup if a run is cut short (a crash or a power loss); a normal end removes it. Keel turns normal sleep back on when agents have been idle for 10 minutes, the battery reaches 25%, the Mac gets hot, Keel quits, or after 4 hours.")
        XCTAssertTrue(LidModeRules.warningText(floor: 30, hours: 1).hasSuffix("or after 1 hour."))
    }

    func testTheWarningCardNamesTheStartupFileTheScriptWrites() {
        // The file the card names is the file the script writes and the restore command removes.
        XCTAssertTrue(LidModeRules.warningText(floor: 25, hours: 4).contains(LidModeCommand.restorePlistPath))
        XCTAssertTrue(LidModeCommand.script.contains("LP=$LD/app.keel.lid-restore.plist"))
        XCTAssertTrue(LidModeCommand.restoreCommand.hasSuffix(LidModeCommand.restorePlistPath))
        XCTAssertTrue(LidModeCommand.restoreCommand.contains(LidModeCommand.legacyRestorePlistPath))
        XCTAssertTrue(LidModeRules.undoByHand.contains("sudo pmset -a disablesleep 0"))
        XCTAssertTrue(LidModeRules.undoByHand.contains(LidModeCommand.restorePlistPath))
        XCTAssertTrue(LidModeRules.undoByHand.contains(LidModeCommand.legacyRestorePlistPath))
    }

    func testTheLeftoverWordsAreCalmAndHonest() {
        XCTAssertEqual(LidModeRules.leftoverFirmMessage, "Lid-closed mode didn't end normally. Sleep is still off: this Mac won't sleep with the lid closed or on low battery.")
        XCTAssertEqual(LidModeRules.leftoverSoftMessage, "Sleep is turned off on this Mac, and no Keel run is managing it.")
        XCTAssertEqual(LidModeRules.leftoverNoticeTitle, "Sleep is still turned off")
        XCTAssertEqual(LidModeRules.leftoverNoticeBody, "Lid-closed mode didn't end normally, so this Mac won't sleep, even with the lid closed or on low battery. Open Keel to turn normal sleep back on.")
        XCTAssertNotEqual(LidModeRules.leftoverFirmMessage, LidModeRules.leftoverSoftMessage)
    }

    func testTheWaitingAndPauseSentences() {
        XCTAssertEqual(LidModeRules.cancelledTwiceNote, "Lid-closed mode not started. Start it from the Agent Awake row when you need it.")
        XCTAssertEqual(LidModeRules.previousRunLine, "Lid-closed mode waits for the last run to end")
        XCTAssertEqual(LidModeRules.awakeEndsSoonLine, "Lid-closed mode waits: Agent Awake ends soon")
        XCTAssertEqual(LidModeRules.minRunSeconds, 600)
        XCTAssertEqual(LidModeRules.nextTurnLine, "Lid-closed mode can be started again once agents have been idle for 10 minutes")
        XCTAssertTrue(LidModeRules.restoredNote.hasPrefix("Normal sleep restored."))
    }

    func testTheSleepNoticeMentionsLidClosedMode() {
        XCTAssertTrue(AwakeRules.sleepNoticeBody.contains("turn on lid-closed mode"))
        XCTAssertTrue(AwakeRules.sleepNoticeBody.contains("clamshell mode"))
    }

    func testTheHoursStepperIsOneThroughEight() {
        XCTAssertEqual(LidModeRules.clampHours(0), 1)
        XCTAssertEqual(LidModeRules.clampHours(1), 1)
        XCTAssertEqual(LidModeRules.clampHours(4), 4)
        XCTAssertEqual(LidModeRules.clampHours(8), 8)
        XCTAssertEqual(LidModeRules.clampHours(9), 8)
        XCTAssertEqual(LidModeRules.clampHours(-3), 1)
    }

    // MARK: - Config

    func testLidModeIsOffByDefaultWithFourHours() {
        let config = Config()
        XCTAssertFalse(config.lidModeEnabled)
        XCTAssertFalse(config.lidModeWarned)
        XCTAssertEqual(config.lidModeHours, 4)
    }

    func testTheSettingCannotBeOnWithoutTheWarningHavingBeenAccepted() {
        XCTAssertFalse(Config(lidModeEnabled: true, lidModeWarned: false).lidModeEnabled)
        XCTAssertTrue(Config(lidModeEnabled: true, lidModeWarned: true).lidModeEnabled)
    }

    func testAHandEditedFileCannotSwitchItOnEither() throws {
        let json = "{\"lidModeEnabled\": true}".data(using: .utf8) ?? Data()
        let config = try JSONDecoder().decode(Config.self, from: json)
        XCTAssertFalse(config.lidModeEnabled)
        XCTAssertFalse(config.lidModeWarned)
    }

    func testDecodingClampsTheHoursAndKeepsAcceptedSettings() throws {
        let json = "{\"lidModeEnabled\": true, \"lidModeWarned\": true, \"lidModeHours\": 99}".data(using: .utf8) ?? Data()
        let config = try JSONDecoder().decode(Config.self, from: json)
        XCTAssertTrue(config.lidModeEnabled)
        XCTAssertEqual(config.lidModeHours, 8)
        let low = "{\"lidModeHours\": 0}".data(using: .utf8) ?? Data()
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: low).lidModeHours, 1)
        let wrongType = "{\"lidModeEnabled\": \"yes\", \"lidModeHours\": \"many\"}".data(using: .utf8) ?? Data()
        let tolerant = try JSONDecoder().decode(Config.self, from: wrongType)
        XCTAssertFalse(tolerant.lidModeEnabled)
        XCTAssertEqual(tolerant.lidModeHours, 4)
    }

    func testTheSettingsRoundTripThroughJSON() throws {
        let original = Config(lidModeEnabled: true, lidModeWarned: true, lidModeHours: 6, lidRunOpen: true)
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: data), original)
    }

    func testTheRunMarkerIsOffByDefaultAndSurvivesAnOldFile() throws {
        XCTAssertFalse(Config().lidRunOpen)
        // A file from before the marker existed has no key: it decodes as false.
        let old = "{\"lidModeEnabled\": true, \"lidModeWarned\": true}".data(using: .utf8) ?? Data()
        XCTAssertFalse(try JSONDecoder().decode(Config.self, from: old).lidRunOpen)
        let marked = "{\"lidRunOpen\": true}".data(using: .utf8) ?? Data()
        XCTAssertTrue(try JSONDecoder().decode(Config.self, from: marked).lidRunOpen)
        // A value of the wrong type falls back to false and does not cost the other settings.
        let wrong = "{\"lidRunOpen\": \"yes\", \"lidModeWarned\": true, \"lidModeHours\": 6}".data(using: .utf8) ?? Data()
        let tolerant = try JSONDecoder().decode(Config.self, from: wrong)
        XCTAssertFalse(tolerant.lidRunOpen)
        XCTAssertEqual(tolerant.lidModeHours, 6)
    }

    func testThePathsMatchTheCommandsRequestFile() {
        let paths = Paths(home: "/Users/yash")
        XCTAssertEqual(paths.lidRequestFile, LidModeCommand.requestPath(home: "/Users/yash"))
        XCTAssertEqual(paths.lidRequestFile, "/Users/yash/Library/Application Support/Keel/lid-awake/request")
    }

    // MARK: - Agent Awake's own time limit follows the lid-closed hours

    func testAgentAwakeKeepsItsFourHourLimitByDefault() {
        let d = AwakeRules.decide(enabled: true, lastAgentWork: now, onAC: true, batteryPercent: 80, floor: 25,
                                  thermal: 0, enabledAt: now.addingTimeInterval(-(4 * 3_600 + 1)), now: now)
        XCTAssertEqual(d.line, "Agent Awake turned off after 4 hours")
        XCTAssertTrue(d.autoDisable)
    }

    func testAgentAwakeCanBeAskedForALongerLimit() {
        let fiveHoursIn = AwakeRules.decide(enabled: true, lastAgentWork: now, onAC: true, batteryPercent: 80,
                                            floor: 25, thermal: 0, enabledAt: now.addingTimeInterval(-5 * 3_600),
                                            now: now, maxHours: 6)
        XCTAssertTrue(fiveHoursIn.hold)
        let pastSix = AwakeRules.decide(enabled: true, lastAgentWork: now, onAC: true, batteryPercent: 80,
                                        floor: 25, thermal: 0, enabledAt: now.addingTimeInterval(-(6 * 3_600 + 1)),
                                        now: now, maxHours: 6)
        XCTAssertFalse(pastSix.hold)
        XCTAssertTrue(pastSix.autoDisable)
        XCTAssertEqual(pastSix.line, "Agent Awake turned off after 6 hours")
        XCTAssertEqual(pastSix.safetyReason, "6 hours have passed")
    }
}
