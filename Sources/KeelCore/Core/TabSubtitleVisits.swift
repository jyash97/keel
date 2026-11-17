// TabSubtitleVisits.swift
// Layer: KeelCore / Core (pure apart from the UserDefaults it is given).
// The one-line subtitle at the top of a tab ("What your agents are doing and ...") helps a new user and
// then only takes room: it is drawn for the first five visits of each tab, after that only as the tab's
// tooltip. This counts the visits, one counter per subtitle text, in UserDefaults.
import Foundation

public struct TabSubtitleVisits {
    /// The number of visits that still show the subtitle.
    public static let showLimit = 5

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The UserDefaults key of one subtitle's counter.
    public static func key(for subtitle: String) -> String {
        return "app.keel.tabSubtitleVisits." + subtitle
    }

    /// How many visits were counted so far.
    public func visits(of subtitle: String) -> Int {
        return max(defaults.integer(forKey: Self.key(for: subtitle)), 0)
    }

    /// True while the subtitle is still drawn (fewer than `showLimit` visits counted).
    public func shouldShow(_ subtitle: String) -> Bool {
        return visits(of: subtitle) < Self.showLimit
    }

    /// Counts one visit (stops counting at the limit, so the number never grows without end).
    /// Returns whether this visit showed the subtitle.
    @discardableResult
    public func recordVisit(of subtitle: String) -> Bool {
        let before = visits(of: subtitle)
        if before < Self.showLimit {
            defaults.set(before + 1, forKey: Self.key(for: subtitle))
        }
        return before < Self.showLimit
    }
}
