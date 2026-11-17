// PmsetParserTests.swift
// Unit tests for PmsetParser. The fixtures are typed in from the layout `pmset` prints on Apple
// silicon and on Intel Macs (tabs and spaces kept as macOS writes them). The thermal warning line
// follows pmset's source (a date, then "Thermal Warning Level = n"); the other layouts come from public
// output. Check them against a real Mac (see the Awake README, "Verify on a Mac").
import XCTest
@testable import KeelCore

final class PmsetParserTests: XCTestCase {

    // MARK: - pmset -g

    private let appleSiliconPlain = """
    System-wide power settings:
    Currently in use:
     standby              1
     Sleep On Power Button 1
     hibernatefile        /var/vm/sleepimage
     powernap             1
     networkoversleep     0
     disksleep            10
     sleep                1 (sleep prevented by powerd, caffeinate)
     hibernatemode        3
     ttyskeepawake        1
     displaysleep         2
     tcpkeepalive         1
     lowpowermode         0
     womp                 0

    """

    private let appleSiliconSleepOff = """
    System-wide power settings:
     SleepDisabled\t\t1
    Currently in use:
     standby              1
     Sleep On Power Button 1
     hibernatefile        /var/vm/sleepimage
     powernap             1
     networkoversleep     0
     disksleep            10
     sleep                0 (sleep prevented by powerd, caffeinate)
     hibernatemode        3
     ttyskeepawake        1
     displaysleep         2
     tcpkeepalive         1
     lowpowermode         0
     womp                 0

    """

    private let intelSleepOn = """
    System-wide power settings:
     SleepDisabled\t\t0
    Currently in use:
     standby              1
     Sleep On Power Button 1
     autorestart          0
     hibernatefile        /var/vm/sleepimage
     powernap             1
     networkoversleep     0
     disksleep            10
     sleep                1 (sleep prevented by coreaudiod, powerd)
     ttyskeepawake        1
     hibernatemode        3
     displaysleep         10
     tcpkeepalive         1
     womp                 1

    """

    func testSleepDisabledIsTrueOnlyForTheValueOne() {
        XCTAssertTrue(PmsetParser.sleepDisabled(from: appleSiliconSleepOff))
        XCTAssertFalse(PmsetParser.sleepDisabled(from: intelSleepOn))
    }

    func testAMissingSleepDisabledLineMeansNormalSleep() {
        XCTAssertFalse(PmsetParser.sleepDisabled(from: appleSiliconPlain))
        XCTAssertFalse(PmsetParser.sleepDisabled(from: ""))
    }

    func testTheSleepSettingLineIsNotMistakenForSleepDisabled() {
        // "sleep 0" and "Sleep On Power Button 1" start with "sleep" but are other settings.
        let text = " sleep                0 (sleep prevented by powerd)\n Sleep On Power Button 1\n"
        XCTAssertFalse(PmsetParser.sleepDisabled(from: text))
    }

    func testSleepDisabledWithSpacesInsteadOfTabs() {
        XCTAssertTrue(PmsetParser.sleepDisabled(from: " SleepDisabled   1\n"))
    }

    // MARK: - pmset -g batt

    private let appleSiliconOnAC = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=4653155)\t87%; charging; 1:20 remaining present: true\n"
    private let appleSiliconOnBattery = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=4653155)\t62%; discharging; 5:31 remaining present: true\n"
    private let intelCharged = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=3473507)\t100%; charged; 0:00 remaining present: true\n"
    private let intelNoEstimate = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=3473507)\t41%; discharging; (no estimate) present: true\n"
    private let desktop = "Now drawing from 'AC Power'\n"

    func testBatteryOnACAppleSilicon() {
        XCTAssertEqual(PmsetParser.battery(from: appleSiliconOnAC), PmsetBattery(onAC: true, percent: 87))
    }

    func testBatteryOnBatteryAppleSilicon() {
        XCTAssertEqual(PmsetParser.battery(from: appleSiliconOnBattery), PmsetBattery(onAC: false, percent: 62))
    }

    func testBatteryIntel() {
        XCTAssertEqual(PmsetParser.battery(from: intelCharged), PmsetBattery(onAC: true, percent: 100))
        XCTAssertEqual(PmsetParser.battery(from: intelNoEstimate), PmsetBattery(onAC: false, percent: 41))
    }

    func testADesktopHasNoPercent() {
        XCTAssertEqual(PmsetParser.battery(from: desktop), PmsetBattery(onAC: true, percent: nil))
    }

    func testBatteryFromEmptyTextIsOnACWithNoPercent() {
        XCTAssertEqual(PmsetParser.battery(from: ""), PmsetBattery(onAC: true, percent: nil))
    }

    func testPercentOfASingleDigit() {
        let text = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t5%; discharging; 0:12 remaining present: true\n"
        XCTAssertEqual(PmsetParser.battery(from: text).percent, 5)
    }

    func testAnUpsLineIsNotTheInternalBattery() {
        let text = "Now drawing from 'AC Power'\n -CyberPower UPS (id=2)\t98%; AC attached\n"
        XCTAssertNil(PmsetParser.battery(from: text).percent)
    }

    // MARK: - pmset -g therm

    private let thermNormalAppleSilicon = """
    Note: No thermal warning level has been recorded
    Note: No performance warning level has been recorded
    Note: No CPU power status has been recorded

    """

    private let thermNormalIntel = """
    Note: No thermal warning level has been recorded
    Note: No performance warning level has been recorded
    CPU Power notify
    \tCPU_Scheduler_Limit \t= 100
    \tCPU_Available_CPUs \t= 8
    \tCPU_Speed_Limit \t= 100

    """

    private let thermThrottledIntel = """
    Note: No thermal warning level has been recorded
    Note: No performance warning level has been recorded
    CPU Power notify
    \tCPU_Scheduler_Limit \t= 100
    \tCPU_Available_CPUs \t= 4
    \tCPU_Speed_Limit \t= 75

    """

    // The real format (pmset.m, show_thermal_warning_level): the date, then "Thermal Warning Level = n"
    // on the same line.
    private let thermWarningRecorded = """
    Thu Oct 22 08:30:00 2026 Thermal Warning Level = 2
    Note: No performance warning level has been recorded

    """

    private let thermWarningLevelZero = """
    Thu Oct 22 08:30:00 2026 Thermal Warning Level = 0
    Note: No performance warning level has been recorded
    CPU Power notify
    \tCPU_Speed_Limit \t= 100

    """

    func testThermalNormalHasNoLimitAndNoWarning() {
        let reading = PmsetParser.thermal(from: thermNormalAppleSilicon)
        XCTAssertEqual(reading, PmsetThermal(cpuSpeedLimit: nil, warningRecorded: false))
        XCTAssertFalse(reading.isThrottled)
    }

    func testThermalNormalIntelHasAFullSpeedLimit() {
        let reading = PmsetParser.thermal(from: thermNormalIntel)
        XCTAssertEqual(reading, PmsetThermal(cpuSpeedLimit: 100, warningRecorded: false))
        XCTAssertFalse(reading.isThrottled)
    }

    func testThermalThrottledBelowOneHundred() {
        let reading = PmsetParser.thermal(from: thermThrottledIntel)
        XCTAssertEqual(reading.cpuSpeedLimit, 75)
        XCTAssertFalse(reading.warningRecorded)
        XCTAssertTrue(reading.isThrottled)
    }

    func testARecordedThermalWarningCounts() {
        let reading = PmsetParser.thermal(from: thermWarningRecorded)
        XCTAssertTrue(reading.warningRecorded)
        XCTAssertTrue(reading.isThrottled)
    }

    func testAnExplicitZeroWarningLevelIsNoWarning() {
        // The root script treats level 0 as normal too (it used to stop the run on it).
        let reading = PmsetParser.thermal(from: thermWarningLevelZero)
        XCTAssertFalse(reading.warningRecorded)
        XCTAssertEqual(reading.cpuSpeedLimit, 100)
        XCTAssertFalse(reading.isThrottled)
        XCTAssertFalse(PmsetParser.thermal(from: "Thu Oct 22 08:30:00 2026 Thermal Warning Level = 0\n").warningRecorded)
    }

    func testTheWarningLevelMatchIsCaseExactAndTheNoteNeverMatches() {
        // Only the capitalised words pmset prints count; the "No thermal warning level" note is not one.
        XCTAssertFalse(PmsetParser.thermal(from: "Note: No thermal warning level has been recorded\n").warningRecorded)
        XCTAssertFalse(PmsetParser.thermal(from: "Thermal warning level: 2\n").warningRecorded)
        XCTAssertFalse(PmsetParser.thermal(from: "thermal warning level = 3\n").warningRecorded)
        XCTAssertTrue(PmsetParser.thermal(from: "Thu Oct 22 08:30:00 2026 Thermal Warning Level = 1\n").warningRecorded)
        XCTAssertTrue(PmsetParser.thermal(from: "Thu Oct 22 08:30:00 2026 Thermal Warning Level = 12\n").warningRecorded)
    }

    func testALevelLineWithoutANumberAtTheEndIsNotAWarning() {
        // Like the script: it reads the last word of the line, and ignores it unless it is all digits.
        XCTAssertFalse(PmsetParser.thermal(from: "Thu Oct 22 08:30:00 2026 Thermal Warning Level\n").warningRecorded)
        XCTAssertFalse(PmsetParser.thermal(from: "Thermal Warning Level = unknown\n").warningRecorded)
        XCTAssertFalse(PmsetParser.thermal(from: "Thermal Warning Level = -1\n").warningRecorded)
    }

    func testThermalFromEmptyTextIsNotThrottled() {
        XCTAssertFalse(PmsetParser.thermal(from: "").isThrottled)
    }

    // MARK: - Helpers

    func testLastIntegerAndPercentHelpers() {
        XCTAssertEqual(PmsetParser.lastInteger(in: "\tCPU_Speed_Limit \t= 75"), 75)
        XCTAssertNil(PmsetParser.lastInteger(in: "no digits"))
        XCTAssertEqual(PmsetParser.percentBefore(in: "x 62%; y 5%"), 62)
        XCTAssertNil(PmsetParser.percentBefore(in: "no percent"))
        XCTAssertNil(PmsetParser.percentBefore(in: "%; starts here"))
    }
}
