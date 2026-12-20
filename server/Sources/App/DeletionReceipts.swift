import Foundation

final class DeletionReceiptStore: @unchecked Sendable {
    static let shared = DeletionReceiptStore()
    private let lock = NSLock()
    private var directory = URL(fileURLWithPath: "Data/deletion-receipts")

    func configure(dataDirectory: String) {
        lock.lock()
        defer { lock.unlock() }
        directory = URL(fileURLWithPath: dataDirectory).appendingPathComponent("deletion-receipts")
    }

    func issue() throws -> String {
        lock.lock()
        defer { lock.unlock() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let code = UUID().uuidString.lowercased()
        try Data("processed".utf8).write(to: directory.appendingPathComponent(code), options: .atomic)
        return code
    }

    func contains(_ code: String) -> Bool {
        guard let uuid = UUID(uuidString: code) else { return false }
        lock.lock()
        defer { lock.unlock() }
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(uuid.uuidString.lowercased()).path)
    }
}
