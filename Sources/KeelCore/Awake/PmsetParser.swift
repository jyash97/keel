// PmsetParser.swift
// Layer: KeelCore / Awake / rules (pure).
// Reads the text that /usr/bin/pmset prints. Reading needs no admin rights:
//   pmset -g        -> is sleep switched off? (a "SleepDisabled" line)
//   pmset -g batt   -> power source and battery percent
//   pmset -g therm  -> CPU speed limit and thermal warning level. The test inputs are in the format
//                      pmset prints. The root watchdog reads the same text itself (see LidModeCommand);
//                      at run time Keel uses only `sleepDisabled`; the other two parsers are the
//                      reference the tests hold the script's meaning against.
// Nothing here runs a command; it only takes text. The tests feed it typed-in sample outputs.
import Foundation

/// The power source and battery percent from `pmset -g batt`.
public struct PmsetBattery: Equatable {
    /// False only when the first line says the Mac is drawing from 'Battery Power'.
    public var onAC: Bool
    /// The percent of the internal battery, nil when there is none (a desktop) or it cannot be read.
    public var percent: Int?

    public init(onAC: Bool, percent: Int?) {
        self.onAC = onAC
        self.percent = percent
    }
}

/// Heat and throttling from `pmset -g therm`.
public struct PmsetThermal: Equatable {
    /// The CPU_Speed_Limit value (100 means no limit), nil when the output has none.
    public var cpuSpeedLimit: Int?
    /// True when the output has a "Thermal Warning Level = n" line with n above 0.
    public var warningRecorded: Bool

    public init(cpuSpeedLimit: Int?, warningRecorded: Bool) {
        self.cpuSpeedLimit = cpuSpeedLimit
        self.warningRecorded = warningRecorded
    }

    /// True when the Mac is being slowed down because of heat.
    public var isThrottled: Bool {
        if warningRecorded { return true }
        if let limit = cpuSpeedLimit, limit < 100 { return true }
        return false
    }
}

public enum PmsetParser {

    /// True when `pmset -g` lists "SleepDisabled" with the value 1. A missing line counts as 0: the
    /// setting is only listed when sleep has been switched off at least once.
    public static func sleepDisabled(from text: String) -> Bool {
        for line in lines(of: text) {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map { String($0) }
            if words.count >= 2 && words[0] == "SleepDisabled" {
                return words[1] == "1"
            }
        }
        return false
    }

    /// `pmset -g batt`. The first line names the source ("Now drawing from 'AC Power'" or
    /// "'Battery Power'"); the internal battery line carries the percent ("62%; discharging; ...").
    public static func battery(from text: String) -> PmsetBattery {
        var onAC = true
        var percent: Int? = nil
        for line in lines(of: text) {
            if line.contains("Now drawing from") {
                onAC = !line.contains("Battery Power")
            } else if percent == nil && line.contains("InternalBattery") {
                percent = percentBefore(in: line)
            }
        }
        return PmsetBattery(onAC: onAC, percent: percent)
    }

    /// `pmset -g therm`.
    public static func thermal(from text: String) -> PmsetThermal {
        var limit: Int? = nil
        var warning = false
        for line in lines(of: text) {
            if line.lowercased().contains("cpu_speed_limit") {
                limit = lastInteger(in: line)
            } else if line.contains("Thermal Warning Level") {
                // The real line is "<date and time> Thermal Warning Level = <n>" (pmset's source writes
                // exactly these capital letters), so this match is case-sensitive: the note "No thermal
                // warning level has been recorded" does not match. A level of 0 means no warning, and
                // a line whose last word is not a number counts as no warning (the same as the script).
                let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if let last = words.last, last.allSatisfy({ isDigit($0) }), let level = Int(String(last)), level != 0 {
                    warning = true
                }
            }
        }
        return PmsetThermal(cpuSpeedLimit: limit, warningRecorded: warning)
    }

    // MARK: - Helpers

    private static func lines(of text: String) -> [String] {
        return text.components(separatedBy: CharacterSet.newlines)
    }

    private static func isDigit(_ c: Character) -> Bool {
        return c >= "0" && c <= "9"
    }

    /// The whole number written just before the first "%" of the line, or nil.
    static func percentBefore(in line: String) -> Int? {
        let chars = Array(line)
        guard let mark = chars.firstIndex(of: "%") else { return nil }
        var digits: [Character] = []
        var index = mark - 1
        while index >= 0 && isDigit(chars[index]) {
            digits.append(chars[index])
            index -= 1
        }
        if digits.isEmpty { return nil }
        return Int(String(digits.reversed()))
    }

    /// The last whole number written anywhere in the line, or nil.
    static func lastInteger(in line: String) -> Int? {
        var current: [Character] = []
        var last: Int? = nil
        for c in line {
            if isDigit(c) {
                current.append(c)
            } else if !current.isEmpty {
                last = Int(String(current))
                current = []
            }
        }
        if !current.isEmpty { last = Int(String(current)) }
        return last
    }
}
