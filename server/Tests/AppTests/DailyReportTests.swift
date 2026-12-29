import XCTest
@testable import App

final class DailyReportTests: XCTestCase {
    private func pacific(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.timeZone = FeedbackStore.pacific
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }

    private func visit(_ id: String, at: Date, opened: [String] = [], customerName: String? = nil) -> QRVisitSummary {
        QRVisitSummary(
            visitId: id, table: "24", source: "table", device: "iPhone", deviceId: "device-\(id)",
            customerId: customerName == nil ? nil : "cust-1", customerName: customerName,
            startedAt: iso(at), lastSeenAt: iso(at.addingTimeInterval(600)), durationSeconds: 600, pageViews: 2,
            pages: ["/menu"], detailViews: opened.map { QRVisitItemCount(itemName: $0, count: 1) }, photoTaps: [],
            searches: [], emptySearches: [], addedToOrder: [], previousVisits: 0, timeline: []
        )
    }

    func testBusinessDayBoundary() {
        let late = DailyReportBuilder.businessDay(endingBefore: pacific("2026-12-27 11:30"))
        XCTAssertEqual(late.key, "2026-12-26")
        XCTAssertEqual(late.start, pacific("2026-12-26 06:00"))
        XCTAssertEqual(late.end, pacific("2026-12-27 06:00"))
        XCTAssertEqual(DailyReportBuilder.businessDay(endingBefore: pacific("2026-12-27 05:00")).key, "2026-12-25")
    }

    func testRisingRule() {
        XCTAssertEqual(DailyReportBuilder.rising(yesterday: ["A": 3, "B": 2, "C": 6], previous7: ["A": 7, "C": 28]), ["A"])
    }

    func testEmptyDayStillBuilds() {
        let report = DailyReportBuilder.build(inputs: DailyReportInputs(), now: pacific("2026-12-27 11:30"))
        XCTAssertEqual(report.slides.first?.kind, "glance")
        XCTAssertEqual(report.slides.last?.kind, "outro")
        XCTAssertEqual(report.glance.first { $0.label == "QR visits" }?.value, "0")
        XCTAssertTrue(report.notes.contains("No sales were imported for this day."))
        XCTAssertNil(report.peakHourLabel)
    }

    func testCountsAndPeakFromTheBusinessDay() {
        var inputs = DailyReportInputs()
        inputs.visits = [
            visit("a", at: pacific("2026-12-26 22:10"), opened: ["Spam Musubi"]),
            visit("b", at: pacific("2026-12-26 22:40"), opened: ["Spam Musubi", "Lava Flow"]),
            // 1am belongs to the night before.
            visit("c", at: pacific("2026-12-27 01:05")),
            // 7am is the next business day.
            visit("d", at: pacific("2026-12-27 07:00")),
            // Same weekday last week.
            visit("e", at: pacific("2026-12-19 21:00")),
        ]
        inputs.orders = [
            PosOrder(id: "csv:1", source: "csv", ticketNumber: "1", table: "24", room: nil, openedAt: iso(pacific("2026-12-26 22:05")),
                     closedAt: nil, guestCount: 2, items: [PosOrderItem(name: "Spam Musubi", quantity: 3, netSales: 16.5)], netSales: 60),
        ]
        let report = DailyReportBuilder.build(inputs: inputs, now: pacific("2026-12-27 11:30"))
        let qr = report.glance.first { $0.label == "QR visits" }
        XCTAssertEqual(qr?.value, "3")
        XCTAssertEqual(qr?.previous, "Last Sat: 1")
        XCTAssertEqual(qr?.change, "+200%")
        XCTAssertEqual(report.glance.first { $0.label == "Net sales" }?.value, "$60.00")
        XCTAssertEqual(report.peakHourLabel, "10pm")
        XCTAssertEqual(report.qrByHour.first { $0.hour == 25 }?.count, 1)
        XCTAssertEqual(report.topViewed.first?.name, "Spam Musubi")
        XCTAssertEqual(report.topOrdered.first?.count, 3)
        XCTAssertFalse(report.notes.contains("No sales were imported for this day."))
        XCTAssertTrue(report.slides.contains { $0.kind == "stock" })
    }

    func testReportHasNoGuestIdentifiers() throws {
        let now = pacific("2026-12-27 11:30")
        var inputs = DailyReportInputs()
        inputs.visits = [visit("a", at: pacific("2026-12-26 20:00"), opened: ["Poke Bowl"], customerName: "Test Guest")]
        inputs.reservations = [
            Reservation(id: "r1", code: "K7Q2PX", token: "tok-secret", name: "Pat Example", phone: "2065550100", email: "pat@example.com",
                        partySize: 7, date: "2026-12-27", time: "19:30", note: "window please", status: "confirmed", source: "online",
                        table: nil, createdAt: iso(now), updatedAt: iso(now), seatedAt: nil, cancelledBy: nil),
        ]
        inputs.feedback = [
            FeedbackEntry(id: "f1", category: "food", rating: 5, message: "secret words", page: "/menu",
                          contactEmail: "guest@example.com", acknowledged: false, createdAt: iso(pacific("2026-12-26 21:00"))),
        ]
        let report = DailyReportBuilder.build(inputs: inputs, now: now)
        let json = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        for secret in ["Test Guest", "cust-1", "device-a", "Pat Example", "2065550100", "pat@example.com", "K7Q2PX", "tok-secret", "window please", "secret words", "guest@example.com"] {
            XCTAssertFalse(json.contains(secret), "report leaked \(secret)")
        }
        XCTAssertEqual(report.ahead.first?.covers, 7)
        XCTAssertEqual(report.largeParties, [DailyReportParty(when: "Today 7:30pm", size: 7)])
        XCTAssertEqual(report.mood.feedbackCount, 1)
    }

    func testTableHelpAndUnhappyHeadsUpsInTheReport() throws {
        let now = pacific("2026-12-27 11:30")
        var inputs = DailyReportInputs()
        inputs.helpStats = ServiceRequestStats(total: 5, done: 4, unanswered: 1, medianMinutesToDone: 2.4, byKind: ["check": 3, "water": 2])
        inputs.feedback = [
            FeedbackEntry(id: "f1", category: "service", rating: 2, message: "slow tonight", page: "/menu", contactEmail: nil,
                          acknowledged: false, createdAt: iso(pacific("2026-12-26 20:00")), table: "84",
                          alertHandledAt: iso(pacific("2026-12-26 20:05")), alertHandledBy: "kai"),
            FeedbackEntry(id: "f2", category: "food", rating: 1, message: "no table", page: "/menu", contactEmail: nil,
                          acknowledged: false, createdAt: iso(pacific("2026-12-26 21:00"))),
        ]
        let report = DailyReportBuilder.build(inputs: inputs, now: now)
        let help = try XCTUnwrap(report.mood.help)
        XCTAssertEqual(help.requests, 5)
        XCTAssertEqual(help.byKind.first, DailyReportCount(label: "The check", count: 3))
        XCTAssertEqual(help.unhappyAlerts, 1, "only a low rating from a table is a heads-up")
        XCTAssertEqual(help.unhappyHandled, 1)
        let narration = try XCTUnwrap(report.slides.first { $0.kind == "mood" }).narration
        XCTAssertTrue(narration.contains("asked for help from their table 5 times, most often the check"))
        XCTAssertTrue(narration.contains("about 2 minutes"))
        XCTAssertTrue(narration.contains("1 went unanswered"))
        XCTAssertTrue(narration.contains("1 unhappy guest"))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(report), as: UTF8.self).contains("kai"))

        XCTAssertNil(DailyReportBuilder.tableHelp(stats: nil, feedbackDay: []))
    }
}
