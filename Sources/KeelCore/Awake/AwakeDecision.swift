// AwakeDecision.swift
// Layer: KeelCore / Awake / models.
// The result of AwakeRules.decide: whether to hold the sleep assertion now, the footer line, and the
// two flags (a safety pause, the 4-hour switch-off).
import Foundation

public struct AwakeDecision: Equatable {
    /// True when the sleep-prevention assertion should be held right now.
    public var hold: Bool
    /// One line for the footer.
    public var line: String
    /// Non-nil when Keel paused itself for a safety reason (used for a notification).
    public var safetyReason: String?
    /// True when the switch itself should be turned off (4-hour limit).
    public var autoDisable: Bool

    public init(hold: Bool, line: String, safetyReason: String? = nil, autoDisable: Bool = false) {
        self.hold = hold
        self.line = line
        self.safetyReason = safetyReason
        self.autoDisable = autoDisable
    }
}

