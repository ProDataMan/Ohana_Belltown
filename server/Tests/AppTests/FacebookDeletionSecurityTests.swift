import XCTest
import Foundation
import Crypto
@testable import App

final class FacebookDeletionSecurityTests: XCTestCase {
    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private func signed(_ payload: String, secret: String = "test-secret") -> String {
        let encoded = base64URL(Data(payload.utf8))
        let signature = HMAC<SHA256>.authenticationCode(for: Data(encoded.utf8), using: SymmetricKey(data: Data(secret.utf8)))
        return base64URL(Data(signature)) + "." + encoded
    }

    func testSignedRequestValidation() throws {
        let valid = signed(#"{"user_id":"123","algorithm":"HMAC-SHA256"}"#)
        XCTAssertEqual(try FacebookDataDeletion.parseUserId(signedRequest: valid, appSecret: "test-secret"), "123")
        XCTAssertThrowsError(try FacebookDataDeletion.parseUserId(signedRequest: valid, appSecret: "wrong"))
        XCTAssertThrowsError(try FacebookDataDeletion.parseUserId(signedRequest: valid + "x", appSecret: "test-secret"))
        XCTAssertThrowsError(try FacebookDataDeletion.parseUserId(signedRequest: signed(#"{"user_id":"123","algorithm":"none"}"#), appSecret: "test-secret"))
        XCTAssertThrowsError(try FacebookDataDeletion.parseUserId(signedRequest: "malformed", appSecret: "test-secret"))
    }

    func testReceiptPersistence() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DeletionReceiptStore()
        store.configure(dataDirectory: directory.path)
        let code = try store.issue()
        let reopened = DeletionReceiptStore()
        reopened.configure(dataDirectory: directory.path)
        XCTAssertTrue(reopened.contains(code))
        XCTAssertFalse(reopened.contains(UUID().uuidString))
        XCTAssertFalse(reopened.contains("../customers.json"))
    }
}
