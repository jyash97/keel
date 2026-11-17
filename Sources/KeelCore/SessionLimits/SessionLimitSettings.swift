// SessionLimitSettings.swift
// Layer: KeelCore / SessionLimits / models (plain values, tolerant decoding).
// The "Session limits" settings, saved inside Config (config.json). The feature is OFF by default
// because it can stop an agent: nothing is paused, and no file of Claude Code or Codex is edited,
// until the user turns it on.
//
// Every trigger is a whole number where 0 means "off", so a missing key (it gets the default) and an
// explicit "off" can be told apart. A hand-edited value snaps to the nearest choice offered in Settings.
//
// For a React/TypeScript reader: this is the settings slice for one feature, with a zod-like lenient
// parse (`init(from:)`): a wrong-typed value falls back to its default instead of failing the file.
import Foundation

public struct SessionLimitSettings: Equatable, Codable {
    /// Percent choices for the 5-hour and weekly limits. (0 is "off" and is always allowed.)
    public static let percentChoices = [80, 85, 90, 95]
    /// US dollars per Claude Code conversation.
    public static let claudeBudgetChoices = [2, 5, 10, 20, 50]
    /// Blended tokens per Codex conversation (see CodexTokenUsage).
    public static let codexBudgetChoices = [1_000_000, 2_000_000, 5_000_000, 10_000_000]

    /// The main switch. Off by default.
    public var enabled: Bool
    /// Pause when the 5-hour window is at least this many percent used. 0 = never.
    public var fiveHourPercent: Int
    /// Pause when the weekly window is at least this many percent used. 0 = never.
    public var weeklyPercent: Int
    /// Pause a Claude Code conversation that has cost this many dollars. 0 = no budget.
    public var claudeBudgetUSD: Int
    /// Pause a Codex conversation that has used this many tokens. 0 = no budget.
    public var codexBudgetTokens: Int

    public init(enabled: Bool = false, fiveHourPercent: Int = 90, weeklyPercent: Int = 90,
                claudeBudgetUSD: Int = 0, codexBudgetTokens: Int = 0) {
        self.enabled = enabled
        self.fiveHourPercent = SessionLimitSettings.snap(fiveHourPercent, to: SessionLimitSettings.percentChoices)
        self.weeklyPercent = SessionLimitSettings.snap(weeklyPercent, to: SessionLimitSettings.percentChoices)
        self.claudeBudgetUSD = SessionLimitSettings.snap(claudeBudgetUSD, to: SessionLimitSettings.claudeBudgetChoices)
        self.codexBudgetTokens = SessionLimitSettings.snap(codexBudgetTokens, to: SessionLimitSettings.codexBudgetChoices)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, fiveHourPercent, weeklyPercent, claudeBudgetUSD, codexBudgetTokens
    }

    /// Tolerant decoder: missing keys get the defaults, wrong types too, numbers snap to a choice.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SessionLimitSettings()
        self.init(enabled: (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? d.enabled,
                  fiveHourPercent: (try? c.decodeIfPresent(Int.self, forKey: .fiveHourPercent)) ?? d.fiveHourPercent,
                  weeklyPercent: (try? c.decodeIfPresent(Int.self, forKey: .weeklyPercent)) ?? d.weeklyPercent,
                  claudeBudgetUSD: (try? c.decodeIfPresent(Int.self, forKey: .claudeBudgetUSD)) ?? d.claudeBudgetUSD,
                  codexBudgetTokens: (try? c.decodeIfPresent(Int.self, forKey: .codexBudgetTokens)) ?? d.codexBudgetTokens)
    }

    /// 0 (or anything below) stays 0 = off; any other number snaps to the closest choice.
    public static func snap(_ value: Int, to choices: [Int]) -> Int {
        guard value > 0 else { return 0 }
        return choices.min(by: { abs($0 - value) < abs($1 - value) }) ?? 0
    }

    /// The one-click setting: pause at 90% of the 5-hour and weekly limits, no per-conversation budget.
    /// Settings shows it as "At 90%"; anything else (while the feature is on) is "Custom".
    public static let nearLimitPercent = 90

    /// True when the triggers are exactly the "At 90%" setting (the switch itself does not matter).
    public var isNearLimitPreset: Bool {
        fiveHourPercent == SessionLimitSettings.nearLimitPercent
            && weeklyPercent == SessionLimitSettings.nearLimitPercent
            && claudeBudgetUSD == 0 && codexBudgetTokens == 0
    }

    /// Sets the triggers to the "At 90%" setting. The main switch is left as it is.
    public mutating func applyNearLimitPreset() {
        fiveHourPercent = SessionLimitSettings.nearLimitPercent
        weeklyPercent = SessionLimitSettings.nearLimitPercent
        claudeBudgetUSD = 0
        codexBudgetTokens = 0
    }

    /// True when the feature is on and at least one trigger is set.
    public var watchesAnything: Bool {
        enabled && (fiveHourPercent > 0 || weeklyPercent > 0 || claudeBudgetUSD > 0 || codexBudgetTokens > 0)
    }
}
