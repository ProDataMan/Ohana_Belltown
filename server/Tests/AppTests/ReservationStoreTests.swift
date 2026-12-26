import XCTest
@testable import App

final class ReservationStoreTests: XCTestCase {
    var tempDir: URL!
    let iso = ISO8601DateFormatter()

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        ReservationStore.shared.configure(dataDirectory: tempDir.path)
        BusinessHoursStore.shared.configure(dataDirectory: tempDir.path)
        var settings = ReservationSettings.initial
        settings.enabled = true
        _ = try ReservationStore.shared.saveSettings(settings)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// Friday Dec 4, 2026, noon Pacific. Fridays are 1pm–1am, kitchen until 11pm.
    var friNoon: Date { iso.date(from: "2026-12-04T12:00:00-08:00")! }

    func request(_ name: String = "Kai", phone: String = "2065550100", party: Int = 2, date: String = "2026-12-04", time: String = "18:00", website: String? = nil) -> ReservationBookRequest {
        ReservationBookRequest(name: name, phone: phone, email: nil, partySize: party, date: date, time: time, note: nil, website: website)
    }

    func testTimesComeFromTheHoursWithNoticeAndLastSeating() {
        let today = ReservationStore.shared.availability(date: "2026-12-04", partySize: 2, now: friNoon)
        XCTAssertEqual(today.slots.first?.time, "14:00", "opens 1pm, but online needs 2 hours' notice")
        XCTAssertEqual(today.slots.last?.time, "22:00", "last booking an hour before the 11pm kitchen close")
        XCTAssertEqual(today.slots.count, 17)
        let monday = ReservationStore.shared.availability(date: "2026-12-07", partySize: 2, now: friNoon)
        XCTAssertEqual(monday.slots.first?.time, "16:30")
        XCTAssertEqual(monday.slots.last?.time, "21:00", "kitchen closes 10pm Mon–Thu")
        let staff = ReservationStore.shared.availability(date: "2026-12-04", partySize: 2, now: friNoon, forStaff: true)
        XCTAssertEqual(staff.slots.first?.time, "13:00", "staff can book any time the hours allow")
        XCTAssertNotNil(ReservationStore.shared.availability(date: "2026-12-03", partySize: 2, now: friNoon).unavailableReason, "past")
        XCTAssertNotNil(ReservationStore.shared.availability(date: "2027-02-01", partySize: 2, now: friNoon).unavailableReason, "too far ahead")
    }

    func testClosedDaysAndBlockedDatesHaveNoTimes() throws {
        // Saving hours drops dates already past (by the real clock), so the
        // closed day is tomorrow, not a fixed date that turns into the past.
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = Date()
        let tomorrow = pacific.date(byAdding: .day, value: 1, to: now)!
        let parts = pacific.dateComponents([.year, .month, .day], from: tomorrow)
        let closedDay = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        var hours = BusinessHoursData.initial
        hours.exceptions = [HoursException(date: closedDay, closed: true, note: "Closed for a day")]
        _ = try BusinessHoursStore.shared.save(hours)
        XCTAssertEqual(ReservationStore.shared.availability(date: closedDay, partySize: 2, now: now).unavailableReason, "We're closed that day.")
        var settings = ReservationStore.shared.getSettings()
        settings.blockedDates = [ReservationBlockedDate(date: "2026-12-12", note: "Private party")]
        _ = try ReservationStore.shared.saveSettings(settings)
        XCTAssertTrue(ReservationStore.shared.availability(date: "2026-12-12", partySize: 2, now: friNoon).slots.isEmpty)
        XCTAssertFalse(ReservationStore.shared.availability(date: "2026-12-12", partySize: 2, now: friNoon, forStaff: true).slots.isEmpty, "staff can still book a blocked day")
    }

    func testASlotFillsUpButStaffCanStillSqueezeIn() throws {
        _ = try ReservationStore.shared.book(request("A", phone: "2065550101", party: 8), byStaff: false, now: friNoon)
        _ = try ReservationStore.shared.book(request("B", phone: "2065550102", party: 6), byStaff: false, now: friNoon)
        let slot = ReservationStore.shared.availability(date: "2026-12-04", partySize: 4, now: friNoon).slots.first { $0.time == "18:00" }
        XCTAssertEqual(slot?.available, false, "14 of 16 booked: no room for 4")
        XCTAssertThrowsError(try ReservationStore.shared.book(request("C", phone: "2065550103", party: 4), byStaff: false, now: friNoon)) {
            XCTAssertEqual($0 as? ReservationError, .slotFull)
        }
        XCTAssertNoThrow(try ReservationStore.shared.book(request("D", phone: "2065550104", party: 2), byStaff: false, now: friNoon), "2 still fits")
        let squeezed = try ReservationStore.shared.book(request("E", phone: "2065550105", party: 4), byStaff: true, now: friNoon)
        XCTAssertEqual(squeezed.source, "staff")
        XCTAssertEqual(squeezed.status, "confirmed")
    }

    func testOnlineRulesPartySizePhoneLimitHoneypotAndRequests() throws {
        XCTAssertThrowsError(try ReservationStore.shared.book(request(party: 9), byStaff: false, now: friNoon), "over 8: call us")
        XCTAssertThrowsError(try ReservationStore.shared.book(request(phone: "555"), byStaff: false, now: friNoon))
        XCTAssertThrowsError(try ReservationStore.shared.book(request(time: "13:00"), byStaff: false, now: friNoon), "not enough notice")
        XCTAssertThrowsError(try ReservationStore.shared.book(request(website: "http://spam"), byStaff: false, now: friNoon), "bot trap")
        _ = try ReservationStore.shared.book(request(time: "18:00"), byStaff: false, now: friNoon)
        _ = try ReservationStore.shared.book(request(time: "19:00"), byStaff: false, now: friNoon)
        XCTAssertThrowsError(try ReservationStore.shared.book(request(time: "20:00"), byStaff: false, now: friNoon)) {
            XCTAssertEqual($0 as? ReservationError, .tooManyBookings)
        }
        var settings = ReservationStore.shared.getSettings()
        settings.autoConfirm = false
        _ = try ReservationStore.shared.saveSettings(settings)
        let request = try ReservationStore.shared.book(self.request("Noe", phone: "2065550199"), byStaff: false, now: friNoon)
        XCTAssertEqual(request.status, "requested")
        XCTAssertEqual(try ReservationStore.shared.staffSummary(now: friNoon).requests.map(\.name), ["Noe"])
        settings.enabled = false
        _ = try ReservationStore.shared.saveSettings(settings)
        XCTAssertThrowsError(try ReservationStore.shared.book(self.request("Off", phone: "2065550198"), byStaff: false, now: friNoon)) {
            XCTAssertEqual($0 as? ReservationError, .bookingOff)
        }
    }

    func testGuestCancelsBeforeButNotAfterAndStaffSeat() throws {
        let r = try ReservationStore.shared.book(request(), byStaff: false, now: friNoon)
        let later = iso.date(from: "2026-12-04T18:30:00-08:00")!
        XCTAssertThrowsError(try ReservationStore.shared.cancelByGuest(token: r.token, now: later)) {
            XCTAssertEqual($0 as? ReservationError, .cannotCancel)
        }
        let seated = try ReservationStore.shared.setStatus(id: r.id, status: "seated", table: "30", now: later)
        XCTAssertEqual(seated.table, "30")
        XCTAssertNotNil(seated.seatedAt)
        let other = try ReservationStore.shared.book(request("Lani", phone: "2065550111", time: "19:00"), byStaff: false, now: friNoon)
        XCTAssertEqual(try ReservationStore.shared.cancelByGuest(token: other.token, now: friNoon).cancelledBy, "guest")
        let summary = try ReservationStore.shared.upcoming(days: 1, now: friNoon)
        XCTAssertEqual(summary.first?.parties, 1, "the cancelled one doesn't count")
        XCTAssertEqual(summary.first?.covers, 2)
    }

    func testMorningRemindersAndPastNoShows() throws {
        var withEmail = request("Lani", phone: "2065550120", date: "2026-12-05", time: "19:00")
        withEmail.email = "lani@example.com"
        let r = try ReservationStore.shared.book(withEmail, byStaff: false, now: friNoon)
        let satNine = iso.date(from: "2026-12-05T09:00:00-08:00")!
        let satTen = iso.date(from: "2026-12-05T10:05:00-08:00")!
        XCTAssertTrue(try ReservationStore.shared.takeDueReminders(now: satNine).isEmpty, "not before 10am")
        XCTAssertEqual(try ReservationStore.shared.takeDueReminders(now: satTen).map(\.id), [r.id])
        XCTAssertTrue(try ReservationStore.shared.takeDueReminders(now: satTen.addingTimeInterval(900)).isEmpty, "only once")
        // Booked just now for tonight: the confirmation is enough.
        var late = request("Kimo", phone: "2065550121", date: "2026-12-05", time: "20:00")
        late.email = "kimo@example.com"
        _ = try ReservationStore.shared.book(late, byStaff: false, now: satTen)
        XCTAssertTrue(try ReservationStore.shared.takeDueReminders(now: satTen.addingTimeInterval(600)).isEmpty)

        _ = try ReservationStore.shared.setStatus(id: r.id, status: "noShow", table: nil, now: satTen)
        _ = try ReservationStore.shared.book(request("Lani", phone: "2065550120", date: "2026-12-12", time: "19:00"), byStaff: true, now: satTen)
        XCTAssertEqual(try ReservationStore.shared.list(date: "2026-12-12").first?.priorNoShows, 1)
    }

    func testSettingsAreChecked() {
        var bad = ReservationSettings.initial
        bad.slotMinutes = 20
        XCTAssertThrowsError(try ReservationStore.shared.saveSettings(bad))
        bad = .initial
        bad.blockedDates = [ReservationBlockedDate(date: "12/25", note: nil)]
        XCTAssertThrowsError(try ReservationStore.shared.saveSettings(bad))
    }
}
