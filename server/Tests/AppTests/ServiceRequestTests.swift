@testable import App
import XCTest

final class ServiceRequestTests: XCTestCase {
    var dir: URL!
    let store = ServiceRequestStore()

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store.configure(dataDirectory: dir.path)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testNeedsAListeningStaffDevice() throws {
        let now = Date()
        XCTAssertFalse(try store.available(now: now))
        XCTAssertThrowsError(try store.create(table: "84", kind: "check", now: now)) { XCTAssertEqual($0 as? ServiceRequestError, .unavailable) }
        store.noteStaffPoll(now: now)
        XCTAssertTrue(try store.available(now: now))
        XCTAssertFalse(try store.available(now: now.addingTimeInterval(ServiceRequestStore.listeningWindow + 1)))
        _ = try store.setEnabled(false)
        XCTAssertFalse(try store.available(now: now))
    }

    func testSameAskWhileOpenIsOneRequestAndCapsHold() throws {
        let now = Date()
        store.noteStaffPoll(now: now)
        let first = try store.create(table: "r3", kind: "check", now: now)
        XCTAssertEqual(first.table, "R3", "table ids are matched like the printed cards")
        XCTAssertEqual(first.section, "bar")
        XCTAssertEqual(try store.create(table: "R3", kind: "check", now: now).id, first.id)
        XCTAssertThrowsError(try store.create(table: "999", kind: "check", now: now)) { XCTAssertEqual($0 as? ServiceRequestError, .unknownTable) }
        XCTAssertThrowsError(try store.create(table: "R3", kind: "sake", now: now)) { XCTAssertEqual($0 as? ServiceRequestError, .unknownKind) }
        for kind in ["water", "server", "utensils"] { _ = try store.create(table: "R3", kind: kind, now: now) }
        XCTAssertEqual(try store.open(now: now).count, 4)
        XCTAssertEqual(ServiceRequestStore.maxOpenPerTable, 4)
        XCTAssertEqual(try store.create(table: "R3", kind: "water", now: now).kind, "water", "asking again for an open one is fine")
    }

    func testDoneExpiryAndStats() throws {
        let start = Date()
        store.noteStaffPoll(now: start)
        let a = try store.create(table: "84", kind: "check", now: start)
        let b = try store.create(table: "85", kind: "water", now: start)
        try store.markDone(id: a.id, by: "kai", now: start.addingTimeInterval(180))
        XCTAssertEqual(try store.status(id: a.id, now: start)?.status, "done")
        let later = start.addingTimeInterval(ServiceRequestStore.expireAfter + 1)
        XCTAssertTrue(try store.open(now: later).isEmpty)
        XCTAssertEqual(try store.status(id: b.id, now: later)?.status, "expired")
        let stats = try store.stats(from: start.addingTimeInterval(-1), to: later, now: later)
        XCTAssertEqual(stats, ServiceRequestStats(total: 2, done: 1, unanswered: 1, medianMinutesToDone: 3, byKind: ["check": 1, "water": 1]))

        // Kept across a restart.
        let reloaded = ServiceRequestStore()
        reloaded.configure(dataDirectory: dir.path)
        XCTAssertEqual(try reloaded.status(id: a.id, now: later)?.status, "done")
    }

    func testDeviceLanguageTags() {
        XCTAssertEqual(AnalyticsStore.cleanLanguage("en-us"), "en-US")
        XCTAssertEqual(AnalyticsStore.cleanLanguage("es_MX"), "es-MX")
        XCTAssertEqual(AnalyticsStore.cleanLanguage("ja"), "ja")
        XCTAssertEqual(AnalyticsStore.cleanLanguage("zh-hant-TW"), "zh-Hant")
        XCTAssertEqual(AnalyticsStore.cleanLanguage("es-419"), "es-419")
        XCTAssertNil(AnalyticsStore.cleanLanguage("<script>"))
        XCTAssertNil(AnalyticsStore.cleanLanguage(""))
        XCTAssertNil(AnalyticsStore.cleanLanguage("english"))
    }
}
