// AppModel+Header.swift
// Layer: Features. Display strings for the panel header, so PanelView does no formatting.
import Foundation
import KeelCore

extension Pressure {
    /// The plain word for the state of memory, as the Memory tab heading says it: "Fine", "Getting tight",
    /// "Very tight". (The technical level, "normal" / "elevated" / "critical", stays in `label`.)
    var plainWord: String {
        switch self {
        case .normal: return "Fine"
        case .warning: return "Getting tight"
        case .critical: return "Very tight"
        }
    }
}

extension AppModel {
    /// "Memory is fine" / "Memory is getting tight" / "Memory is very tight". The words are never cut
    /// (the account pill gives up room first), so they stay as short as plain words allow.
    var headerStatusText: String {
        switch memory.pressure {
        case .normal: return "Memory is fine"
        case .warning: return "Memory is getting tight"
        case .critical: return "Memory is very tight"
        }
    }

    var headerStatusTone: Tone {
        switch memory.pressure {
        case .normal: return .good
        case .warning: return .warn
        case .critical: return .crit
        }
    }

    /// "62.1 of 64 GB used"
    var headerDetailText: String {
        "\(Fmt.gigabytesNumber(memory.used)) of \(Fmt.ramSize(memory.total)) used"
    }
}
