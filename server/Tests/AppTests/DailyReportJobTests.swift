import XCTest
@testable import App

final class DailyReportJobTests: XCTestCase {
    private func pacific(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.timeZone = FeedbackStore.pacific
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    private func record(status: String = "built", emailed: Bool = false) -> DailyReportRecord {
        DailyReportRecord(day: "2026-12-26", token: "t", status: status, error: nil, builtAt: "x",
                          emailedAt: emailed ? "y" : nil, expiresAt: "2027-01-25T14:00:00Z", seconds: 90)
    }

    func testPhases() {
        func due(_ time: String, _ record: DailyReportRecord?, reminded: String? = nil, tickets: Bool = false) -> [DailyReportPhase] {
            DailyReportJob.phases(now: pacific("2026-12-27 \(time)"), record: record, remindedDay: reminded, hasTickets: tickets)
        }
        XCTAssertEqual(due("10:29", nil), [])
        XCTAssertEqual(due("10:30", nil), [.remind])
        XCTAssertEqual(due("10:30", nil, tickets: true), [])
        XCTAssertEqual(due("10:40", nil, reminded: "2026-12-26"), [])
        XCTAssertEqual(due("11:30", nil), [.build])
        XCTAssertEqual(due("11:45", record()), [])
        XCTAssertEqual(due("12:00", record()), [.email])
        XCTAssertEqual(due("12:00", record(status: "failed")), [.email])
        XCTAssertEqual(due("12:05", record(emailed: true)), [])
        // A redeploy over the build time builds late rather than skipping.
        XCTAssertEqual(due("15:00", nil), [.build])
    }

    func testTokensAreLongAndUrlSafe() {
        let a = DailyReportStore.newToken(), b = DailyReportStore.newToken()
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.count, 43)
        XCTAssertNil(a.range(of: "[^A-Za-z0-9_-]", options: .regularExpression))
    }
}
