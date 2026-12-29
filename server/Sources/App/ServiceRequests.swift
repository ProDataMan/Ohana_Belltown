import Vapor

/// "Need something?" from a table's QR menu: a guest asks for water, the
/// check, a server, or napkins/utensils, and every logged-in staff device
/// shows and speaks it until someone taps Done. Only the table, what was
/// asked for and the times are kept — nothing about the guest.
struct ServiceRequest: Codable, Content, Equatable {
    var id: String
    var table: String
    var section: String?
    /// One of `ServiceRequestStore.kinds`.
    var kind: String
    var createdAt: Date
    var doneAt: Date?
    var doneBy: String?
    /// Set when nobody tapped Done within `expireAfter`.
    var expiredAt: Date?

    var isOpen: Bool { doneAt == nil && expiredAt == nil }
}

struct ServiceRequestSettings: Codable, Content, Equatable {
    var enabled: Bool
}

struct ServiceRequestData: Codable {
    var requests: [ServiceRequest] = []
    var settings = ServiceRequestSettings(enabled: true)
}

/// What a staff device sees for one open request.
struct OpenServiceRequest: Content {
    var id: String
    var table: String
    var section: String?
    var kind: String
    var label: String
    var createdAt: Date
    var minutes: Int
}

/// The guest's view of their own request.
struct ServiceRequestStatus: Content {
    var id: String
    var kind: String
    var status: String
}

struct ServiceRequestAvailability: Content {
    var available: Bool
}

/// Totals for one stretch of time, for the daily report.
struct ServiceRequestStats: Codable, Equatable {
    var total: Int
    var done: Int
    var unanswered: Int
    /// Median minutes from asking to Done, when anything was done.
    var medianMinutesToDone: Double?
    var byKind: [String: Int]
}

enum ServiceRequestError: Error, Equatable {
    case unavailable
    case unknownTable
    case unknownKind
    case tooMany
}

final class ServiceRequestStore: @unchecked Sendable {
    static let shared = ServiceRequestStore()

    static let kinds: [(id: String, label: String, spoken: String)] = [
        ("water", "Water", "would like water"),
        ("check", "The check", "would like the check"),
        ("server", "A server", "would like a server"),
        ("utensils", "Napkins / utensils", "would like napkins or utensils"),
    ]
    static let expireAfter: TimeInterval = 30 * 60
    /// A staff device that polled this recently counts as "someone's listening".
    static let listeningWindow: TimeInterval = 3 * 60
    static let maxOpenPerTable = 4
    static let maxOpenOverall = 60
    static let retentionDays: Double = 60

    private let lock = NSLock()
    private var fileURL = URL(fileURLWithPath: "Data/service-requests.json")
    private var data = ServiceRequestData()
    private var loaded = false
    private var lastStaffPollAt: Date?

    func configure(dataDirectory: String) {
        lock.lock()
        defer { lock.unlock() }
        fileURL = URL(fileURLWithPath: dataDirectory).appendingPathComponent("service-requests.json")
        loaded = false
        lastStaffPollAt = nil
    }

    static func label(for kind: String) -> String {
        kinds.first { $0.id == kind }?.label ?? kind
    }

    static func spoken(for kind: String) -> String {
        kinds.first { $0.id == kind }?.spoken ?? "needs something"
    }

    /// A table id as printed on the cards and the floor map ("12", "R3"),
    /// or nil when there's no such table.
    static func knownTable(_ value: String?) -> TableMapEntry? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return TableMap.entries.first { $0.id.caseInsensitiveCompare(value) == .orderedSame }
    }

    // MARK: Staff listening

    func noteStaffPoll(now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        lastStaffPollAt = now
    }

    func staffListening(now: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return staffListeningLocked(now: now)
    }

    private func staffListeningLocked(now: Date) -> Bool {
        guard let last = lastStaffPollAt else { return false }
        return now.timeIntervalSince(last) <= Self.listeningWindow
    }

    /// Whether a guest should see the button right now.
    func available(now: Date = Date()) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        return data.settings.enabled && staffListeningLocked(now: now)
    }

    // MARK: Settings

    func settings() throws -> ServiceRequestSettings {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        return data.settings
    }

    func setEnabled(_ enabled: Bool) throws -> ServiceRequestSettings {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        data.settings.enabled = enabled
        try persist()
        return data.settings
    }

    // MARK: Requests

    /// A guest's request. Asking again for the same thing at the same table
    /// while it's still open returns the open one instead of a second.
    func create(table: String, kind: String, now: Date = Date()) throws -> ServiceRequest {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard data.settings.enabled, staffListeningLocked(now: now) else { throw ServiceRequestError.unavailable }
        guard let entry = Self.knownTable(table) else { throw ServiceRequestError.unknownTable }
        guard Self.kinds.contains(where: { $0.id == kind }) else { throw ServiceRequestError.unknownKind }
        expireLocked(now: now)
        let open = data.requests.filter(\.isOpen)
        if let existing = open.first(where: { $0.table == entry.id && $0.kind == kind }) {
            return existing
        }
        guard open.filter({ $0.table == entry.id }).count < Self.maxOpenPerTable,
              open.count < Self.maxOpenOverall else { throw ServiceRequestError.tooMany }
        let request = ServiceRequest(
            id: UUID().uuidString, table: entry.id, section: entry.section, kind: kind, createdAt: now
        )
        data.requests.append(request)
        try persist()
        return request
    }

    /// Open requests, oldest first.
    func open(now: Date = Date()) throws -> [OpenServiceRequest] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        if expireLocked(now: now) { try persist() }
        return data.requests.filter(\.isOpen)
            .sorted { $0.createdAt < $1.createdAt }
            .map {
                OpenServiceRequest(
                    id: $0.id, table: $0.table, section: $0.section, kind: $0.kind, label: Self.label(for: $0.kind),
                    createdAt: $0.createdAt, minutes: max(0, Int(now.timeIntervalSince($0.createdAt) / 60))
                )
            }
    }

    func status(id: String, now: Date = Date()) throws -> ServiceRequestStatus? {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        if expireLocked(now: now) { try persist() }
        guard let request = data.requests.first(where: { $0.id == id }) else { return nil }
        let status = request.doneAt != nil ? "done" : (request.expiredAt != nil ? "expired" : "open")
        return ServiceRequestStatus(id: request.id, kind: request.kind, status: status)
    }

    @discardableResult
    func markDone(id: String, by staff: String?, now: Date = Date()) throws -> ServiceRequest? {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard let idx = data.requests.firstIndex(where: { $0.id == id }) else { return nil }
        if data.requests[idx].doneAt == nil {
            data.requests[idx].doneAt = now
            data.requests[idx].doneBy = staff
            data.requests[idx].expiredAt = nil
            try persist()
        }
        return data.requests[idx]
    }

    /// Requests made in [start, end).
    func stats(from start: Date, to end: Date, now: Date = Date()) throws -> ServiceRequestStats {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        if expireLocked(now: now) { try persist() }
        let inRange = data.requests.filter { $0.createdAt >= start && $0.createdAt < end }
        let minutes = inRange.compactMap { request in request.doneAt.map { $0.timeIntervalSince(request.createdAt) / 60 } }.sorted()
        var median: Double?
        if !minutes.isEmpty {
            let mid = minutes.count / 2
            median = minutes.count % 2 == 1 ? minutes[mid] : (minutes[mid - 1] + minutes[mid]) / 2
        }
        return ServiceRequestStats(
            total: inRange.count,
            done: inRange.filter { $0.doneAt != nil }.count,
            unanswered: inRange.filter { $0.expiredAt != nil }.count,
            medianMinutesToDone: median,
            byKind: inRange.reduce(into: [String: Int]()) { $0[$1.kind, default: 0] += 1 }
        )
    }

    /// Marks open requests older than `expireAfter` as unanswered. Returns
    /// whether anything changed.
    @discardableResult
    private func expireLocked(now: Date) -> Bool {
        var changed = false
        for idx in data.requests.indices where data.requests[idx].isOpen
            && now.timeIntervalSince(data.requests[idx].createdAt) >= Self.expireAfter {
            data.requests[idx].expiredAt = now
            changed = true
        }
        return changed
    }

    private func loadIfNeeded() throws {
        guard !loaded else { return }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            data = try decoder.decode(ServiceRequestData.self, from: Data(contentsOf: fileURL))
        } else {
            data = ServiceRequestData()
        }
        loaded = true
    }

    private func persist() throws {
        let cutoff = Date().addingTimeInterval(-Self.retentionDays * 24 * 3600)
        data.requests.removeAll { $0.createdAt < cutoff }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(data).write(to: fileURL, options: .atomic)
    }
}

struct ServiceRequestCreate: Content {
    var table: String
    var kind: String
}

struct ServiceRequestSettingsUpdate: Content {
    var enabled: Bool
}

func registerServiceRequestRoutes(_ app: Application) {
    // Public: whether to show the button (and whether a low rating will
    // reach someone right now).
    app.get("api", "service-requests", "available") { _ throws -> ServiceRequestAvailability in
        ServiceRequestAvailability(available: try ServiceRequestStore.shared.available())
    }

    app.post("api", "service-requests") { req throws -> Response in
        let body = try req.content.decode(ServiceRequestCreate.self)
        do {
            let request = try ServiceRequestStore.shared.create(table: body.table, kind: body.kind)
            let response = Response(status: .created)
            try response.content.encode(ServiceRequestStatus(id: request.id, kind: request.kind, status: "open"))
            return response
        } catch let error as ServiceRequestError {
            switch error {
            case .unavailable:
                throw Abort(.serviceUnavailable, reason: "Please wave to a server: requests from the menu are off right now.")
            case .unknownTable:
                throw Abort(.badRequest, reason: "We couldn't tell which table you're at. Please wave to a server.")
            case .unknownKind:
                throw Abort(.badRequest, reason: "Unknown request.")
            case .tooMany:
                throw Abort(.tooManyRequests, reason: "We've got your requests. Someone will be right over.")
            }
        }
    }

    app.get("api", "service-requests", ":id") { req throws -> ServiceRequestStatus in
        guard let id = req.parameters.get("id"), let status = try ServiceRequestStore.shared.status(id: id) else {
            throw Abort(.notFound)
        }
        return status
    }

    // Staff devices poll this every few seconds; the poll is also what
    // tells guests someone is listening.
    app.get("api", "service-requests", "open") { req throws -> [OpenServiceRequest] in
        try requireStaffAccess(req)
        ServiceRequestStore.shared.noteStaffPoll()
        return try ServiceRequestStore.shared.open()
    }

    app.post("api", "service-requests", ":id", "done") { req throws -> HTTPStatus in
        let user = try requireStaffAccess(req)
        guard let id = req.parameters.get("id"), try ServiceRequestStore.shared.markDone(id: id, by: user.username) != nil else {
            throw Abort(.notFound)
        }
        return .ok
    }

    app.get("api", "service-requests", "settings") { req throws -> ServiceRequestSettings in
        try requireStaffAccess(req)
        return try ServiceRequestStore.shared.settings()
    }

    app.put("api", "service-requests", "settings") { req throws -> ServiceRequestSettings in
        try requireAdmin(req)
        let body = try req.content.decode(ServiceRequestSettingsUpdate.self)
        return try ServiceRequestStore.shared.setEnabled(body.enabled)
    }
}
