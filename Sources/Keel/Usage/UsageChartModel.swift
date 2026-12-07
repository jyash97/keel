// UsageChartModel.swift
// Layer: Features. What the Now tab (and anything else) draws for the daily usage chart: plain values,
// no history, no clock. `AppModel.usageChartModels` (AppModel+UsageHistory.swift) builds them; the view is
// `UsageBars` (DesignSystem). The headline sentence is text for the screen to place next to the bars.
import Foundation
import KeelCore

/// One bar: the points of the weekly limit used on one local calendar day.
struct UsageDayBar: Equatable, Identifiable {
    var id: Date { day }
    /// Start of the local day.
    let day: Date
    /// Share of the weekly limit used that day, in percentage points (0 ... about 100).
    let percent: Double
    /// Today's bar is still growing, so it is drawn outlined.
    let isToday: Bool
    /// False for a day Keel did not read this account (drawn as a tick, not as zero usage).
    let hasReading: Bool
    /// The 5-hour limit passed 90% that day.
    let hit5hLimit: Bool
    /// The weekly limit restarted that day.
    let isWeeklyResetDay: Bool
}

/// One account's chart.
struct UsageChartModel: Equatable, Identifiable {
    /// The account key (stable; the same for an account's own folder and the folders counted as part of it).
    let id: String
    /// "Claude · Work", "Codex": the name the Now limit rows use.
    let accountName: String
    /// The profile colour index (Claude only); nil for Codex or an unknown account.
    let colorIndex: Int?
    let isCodex: Bool
    /// 14 days, oldest first, today last.
    let bars: [UsageDayBar]
    /// One calm sentence: "58% of week used · on pace".
    let headline: String
    /// `.neutral` while the week is fine, `.warn` when the limit would run out before the reset,
    /// `.crit` when it would run out a day or more before it (the app's `Tone`; there is no `.critical`).
    let paceTone: Tone
    /// Points per day that use exactly what is left by the reset, or nil when there is not enough data.
    let paceLine: Double?
    /// "Last 14 days: Monday 18 percent, ..." for VoiceOver.
    let accessibilitySummary: String
}
