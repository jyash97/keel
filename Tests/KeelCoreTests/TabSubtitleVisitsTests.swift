import XCTest
@testable import KeelCore

final class TabSubtitleVisitsTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "TabSubtitleVisitsTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testTheSubtitleShowsForTheFirstFiveVisitsOnly() {
        let visits = TabSubtitleVisits(defaults: makeDefaults())
        for visit in 1...5 {
            XCTAssertTrue(visits.shouldShow("Memory"), "visit \(visit)")
            XCTAssertTrue(visits.recordVisit(of: "Memory"), "visit \(visit)")
        }
        XCTAssertFalse(visits.shouldShow("Memory"))
        XCTAssertFalse(visits.recordVisit(of: "Memory"))
        XCTAssertEqual(visits.visits(of: "Memory"), 5, "the counter stops at the limit")
    }

    func testEachTabCountsOnItsOwn() {
        let visits = TabSubtitleVisits(defaults: makeDefaults())
        for _ in 1...5 { visits.recordVisit(of: "Now line") }
        XCTAssertFalse(visits.shouldShow("Now line"))
        XCTAssertTrue(visits.shouldShow("Cleanup line"))
        XCTAssertEqual(visits.visits(of: "Cleanup line"), 0)
    }

    func testTheCountSurvivesANewHelperOnTheSameDefaults() {
        let defaults = makeDefaults()
        TabSubtitleVisits(defaults: defaults).recordVisit(of: "Memory")
        TabSubtitleVisits(defaults: defaults).recordVisit(of: "Memory")
        XCTAssertEqual(TabSubtitleVisits(defaults: defaults).visits(of: "Memory"), 2)
    }
}
