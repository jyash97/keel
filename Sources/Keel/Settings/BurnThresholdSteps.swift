// BurnThresholdSteps.swift
// Layer: Features (pure). The steppers of Settings > Advanced > Thresholds > "Fast use without plan limits": a few
// fixed values for Claude Code (dollars an hour) and Codex (blended tokens an hour). Config keeps any number in range
// (a hand-edited config.json may hold another one), so a step goes to the next choice above or below the value.
import Foundation
import KeelCore

enum BurnThresholdSteps {
    /// US dollars an hour (Config.defaultBurnDollarsPerHour is 15).
    static let dollarChoices: [Double] = [5, 10, 15, 25, 50, 100]
    /// Blended tokens an hour (Config.defaultBurnTokensPerHour is 1M).
    static let tokenChoices: [Double] = [250_000, 500_000, 1_000_000, 2_000_000, 5_000_000, 10_000_000]

    /// The next choice above (`direction` > 0) or below (< 0) `value`, nil at either end.
    static func step(_ value: Double, in choices: [Double], by direction: Int) -> Double? {
        guard direction != 0 else { return nil }
        if direction > 0 { return choices.first { $0 > value + 1e-9 } }
        return choices.last { $0 < value - 1e-9 }
    }

    /// "$15 an hour".
    static func dollarsText(_ value: Double) -> String {
        SpendText.money(value) + " an hour"
    }

    /// "1M tokens an hour", "250K tokens an hour".
    static func tokensText(_ value: Int) -> String {
        BurnText.tokens(Double(value)) + " tokens an hour"
    }
}
