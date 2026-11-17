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

extension AppModel {
    /// How long the panel must have been closed before it opens on the Now tab again.
    static let panelAwayLimit: TimeInterval = 5 * 60

    /// A panel opened again after more than 5 minutes starts from the Now tab with Settings closed, not on the
    /// screen it was left on. It does nothing when something already chose the screen in between (a notification
    /// action, "Settings…" in the menu, a link into a Memory or Settings section): then the tab or Settings
    /// differs from what the panel showed when it closed, or a scroll target is waiting.
    func showNowIfPanelWasAwayLong(now: Date) {
        guard let closedAt = panelClosedAt, let left = panelClosedScreen else { return }
        panelClosedAt = nil
        panelClosedScreen = nil
        guard now.timeIntervalSince(closedAt) > Self.panelAwayLimit else { return }
        guard scrollTarget == nil, selectedTab == left.tab, showingSettings == left.settings else { return }
        if selectedTab != .now { selectedTab = .now }
        if showingSettings { showingSettings = false }
    }
}
