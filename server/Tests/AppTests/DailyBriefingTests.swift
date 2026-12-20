import XCTest
@testable import App

final class DailyBriefingTests: XCTestCase {
    func testTrend() {
        XCTAssertEqual(DailyBriefing.trend(current: 120, previous: 100), "+20% vs prior 7 days")
        XCTAssertEqual(DailyBriefing.trend(current: 50, previous: 100), "-50% vs prior 7 days")
        XCTAssertEqual(DailyBriefing.trend(current: 10, previous: 0), "Previous period has no recorded visits")
    }
}
