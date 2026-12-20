import XCTest
import Foundation
@testable import App

final class PrivacyDeletionTests: XCTestCase {
    func testOrderIdentityErasurePersistsAndPreservesOtherOrders() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TableOrdersStore()
        store.configure(dataDirectory: directory.path)
        _ = try store.place(tableId: "12", itemName: "Sushi", itemId: nil, section: nil, customerId: "target", deviceId: "device-target", customerName: "Target", customerPhotoURL: "https://example.com/photo")
        _ = try store.place(tableId: "13", itemName: "Rice", itemId: nil, section: nil, customerId: "other", deviceId: "device-other")
        try store.eraseCustomerIdentity(customerId: "target")
        try store.eraseCustomerIdentity(customerId: "target")
        let reopened = TableOrdersStore()
        reopened.configure(dataDirectory: directory.path)
        XCTAssertTrue(try reopened.ordersForCustomer(customerId: "target").isEmpty)
        XCTAssertTrue(try reopened.ordersForDevice(deviceId: "device-target").isEmpty)
        XCTAssertEqual(try reopened.ordersForCustomer(customerId: "other").count, 1)
        let entries = try JSONDecoder().decode([TableOrderEntry].self, from: Data(contentsOf: directory.appendingPathComponent("table-orders.json")))
        XCTAssertEqual(entries.count, 2)
        let redacted = try XCTUnwrap(entries.first { $0.itemName == "Sushi" })
        XCTAssertNil(redacted.customerName)
        XCTAssertNil(redacted.customerPhotoURL)
    }

    func testLinkedQRVisitErasureSurvivesReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = QRVisitStore()
        store.configure(dataDirectory: directory.path)
        let now = Date()
        func event(_ visit: String, _ customer: String?) -> QRVisitEvent {
            QRVisitEvent(visitId: visit, deviceId: "device-123", customerId: customer, table: "12", source: nil, device: nil, type: "page", page: "/menu", itemName: nil, query: nil, at: ISO8601DateFormatter().string(from: now))
        }
        XCTAssertTrue(store.record(event("visit-target", nil)))
        XCTAssertTrue(store.record(event("visit-target", "target")))
        XCTAssertTrue(store.record(event("visit-other", "other")))
        try store.eraseCustomerVisits(customerId: "target")
        try store.eraseCustomerVisits(customerId: "target")
        let reopened = QRVisitStore()
        reopened.configure(dataDirectory: directory.path)
        let events = reopened.events(from: now.addingTimeInterval(-60), to: now.addingTimeInterval(60))
        XCTAssertEqual(events.map(\.visitId), ["visit-other"])
    }
}
