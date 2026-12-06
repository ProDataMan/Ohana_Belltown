import Vapor

struct WaitlistEntry: Codable, Content {
    var id: String
    var name: String
    var phone: String
    var partySize: Int
    var note: String?
    var status: String
    var createdAt: String
    var updatedAt: String
    /// Set when staff mark the party seated ("seated" status) — which table
    /// and when, so QR Insights can report wait times and time from sitting
    /// down to the first QR scan at that table.
    var seatedTable: String?
    var seatedAt: String?
    /// Secret for the guest's own "your place in line" page
    /// (/waitlist/<token>). Nil on entries from before that page existed.
    var token: String? = nil
}

/// What a guest sees on /waitlist/<token>: where they are in line and how
/// long it usually takes, never anyone else's details.
struct WaitlistGuestView: Content {
    var name: String
    var partySize: Int
    /// waiting · ready (staff texted them) · seated · gone (removed, left,
    /// or dropped off after 4 hours)
    var state: String
    /// 1 = next up. Nil once they're not waiting.
    var position: Int?
    var joinedAt: String
    /// Median minutes from joining to being seated, over the last 30 days
    /// (nil until there are at least 3 seated parties to go on).
    var typicalWaitMinutes: Int?
}

enum WaitlistError: Error, Equatable {
    case entryNotFound
}

extension WaitlistError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .entryNotFound: return .notFound
        }
    }

    var reason: String {
        switch self {
        case .entryNotFound: return "Waitlist entry not found."
        }
    }
}

final class WaitlistStore: @unchecked Sendable {
    static let shared = WaitlistStore()
    /// How long a "waiting" entry stays on the live queue before it's
    /// treated as stale (customer presumably left or was seated without
    /// staff clearing it) — this is a same-day walk-in list, not a
    /// reservation book, so old entries shouldn't linger forever.
    static let staleAfterSeconds: TimeInterval = 4 * 60 * 60
    static let retentionDays = 120

    private let lock = NSLock()
    private var fileURL = URL(fileURLWithPath: "Data/waitlist.json")
    private var entries: [WaitlistEntry] = []
    private var loaded = false

    func configure(dataDirectory: String) {
        lock.lock()
        defer { lock.unlock() }
        fileURL = URL(fileURLWithPath: dataDirectory).appendingPathComponent("waitlist.json")
        loaded = false
    }

    private func now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    @discardableResult
    func join(name: String, phone: String, partySize: Int, note: String?) throws -> WaitlistEntry {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let timestamp = now()
        let entry = WaitlistEntry(
            id: UUID().uuidString,
            name: name,
            phone: LoyaltyStore.normalizePhone(phone),
            partySize: partySize,
            note: note,
            status: "waiting",
            createdAt: timestamp,
            updatedAt: timestamp,
            token: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        )
        // Names and phone numbers aren't kept past the site's usual 120
        // days; pruned here since every join rewrites the file anyway.
        let cutoff = Date().addingTimeInterval(-Double(Self.retentionDays) * 86_400)
        let formatter = ISO8601DateFormatter()
        entries.removeAll { (formatter.date(from: $0.createdAt) ?? .distantPast) < cutoff }
        entries.append(entry)
        try persist()
        return entry
    }

    /// Active, non-stale entries currently waiting, oldest first.
    func active() throws -> [WaitlistEntry] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let cutoff = Date().addingTimeInterval(-Self.staleAfterSeconds)
        let formatter = ISO8601DateFormatter()
        return entries
            .filter { entry in
                guard entry.status == "waiting" || entry.status == "notified" else { return false }
                guard let created = formatter.date(from: entry.createdAt) else { return true }
                return created > cutoff
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Everyone who joined in the last `days` days, newest first, whatever
    /// happened to them — for the history on /waitlist-admin.html (entries
    /// are kept 120 days, see retentionDays).
    func history(days: Int, now: Date = Date()) throws -> [WaitlistEntry] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let formatter = ISO8601DateFormatter()
        return entries
            .filter { (formatter.date(from: $0.createdAt) ?? .distantPast) >= cutoff }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Median join-to-seated minutes over the last 30 days, if 3+ parties.
    private func typicalWaitLocked(now: Date) -> Int? {
        let formatter = ISO8601DateFormatter()
        let since = now.addingTimeInterval(-30 * 86_400)
        let waits = entries.compactMap { e -> Double? in
            guard e.status == "seated", let joined = formatter.date(from: e.createdAt), joined >= since,
                  let seated = e.seatedAt.flatMap(formatter.date) else { return nil }
            let minutes = seated.timeIntervalSince(joined) / 60
            return minutes >= 0 && minutes < 240 ? minutes : nil
        }.sorted()
        guard waits.count >= 3 else { return nil }
        return Int(waits[waits.count / 2].rounded())
    }

    func guestView(token: String, now: Date = Date()) throws -> WaitlistGuestView {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard token.count >= 20, let entry = entries.first(where: { $0.token == token }) else { throw WaitlistError.entryNotFound }
        let formatter = ISO8601DateFormatter()
        let cutoff = now.addingTimeInterval(-Self.staleAfterSeconds)
        let stale = (formatter.date(from: entry.createdAt) ?? now) <= cutoff
        let waitingNow = (entry.status == "waiting" || entry.status == "notified") && !stale
        var position: Int? = nil
        if waitingNow {
            let line = entries.filter {
                ($0.status == "waiting" || $0.status == "notified") && (formatter.date(from: $0.createdAt) ?? now) > cutoff
            }.sorted { $0.createdAt < $1.createdAt }
            position = (line.firstIndex { $0.id == entry.id } ?? 0) + 1
        }
        let state: String
        switch entry.status {
        case "seated": state = "seated"
        case "notified" where waitingNow: state = "ready"
        case "waiting" where waitingNow: state = "waiting"
        default: state = "gone"
        }
        return WaitlistGuestView(
            name: entry.name, partySize: entry.partySize, state: state, position: position,
            joinedAt: entry.createdAt, typicalWaitMinutes: typicalWaitLocked(now: now)
        )
    }

    /// The guest took themselves off the list ("left").
    func leave(token: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard token.count >= 20, let idx = entries.firstIndex(where: { $0.token == token }) else { throw WaitlistError.entryNotFound }
        guard entries[idx].status == "waiting" || entries[idx].status == "notified" else { return }
        entries[idx].status = "left"
        entries[idx].updatedAt = now()
        try persist()
    }

    @discardableResult
    func markNotified(id: String) throws -> WaitlistEntry {
        try updateStatus(id: id, status: "notified")
    }

    func markSeated(id: String, table: String) throws -> WaitlistEntry {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard let idx = entries.firstIndex(where: { $0.id == id }) else {
            throw WaitlistError.entryNotFound
        }
        let timestamp = now()
        entries[idx].status = "seated"
        entries[idx].seatedTable = table
        entries[idx].seatedAt = timestamp
        entries[idx].updatedAt = timestamp
        try persist()
        return entries[idx]
    }

    /// Parties seated at a table in `[from, to)`.
    func seated(from: Date, to: Date) throws -> [WaitlistEntry] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let formatter = ISO8601DateFormatter()
        return entries.filter { entry in
            guard entry.status == "seated", entry.seatedTable != nil,
                  let seated = entry.seatedAt.flatMap(formatter.date) else { return false }
            return seated >= from && seated < to
        }
    }

    @discardableResult
    func remove(id: String) throws -> WaitlistEntry {
        try updateStatus(id: id, status: "removed")
    }

    private func updateStatus(id: String, status: String) throws -> WaitlistEntry {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard let idx = entries.firstIndex(where: { $0.id == id }) else {
            throw WaitlistError.entryNotFound
        }
        entries[idx].status = status
        entries[idx].updatedAt = now()
        try persist()
        return entries[idx]
    }

    private func loadIfNeeded() throws {
        guard !loaded else { return }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: fileURL.path) {
            let raw = try Data(contentsOf: fileURL)
            entries = try JSONDecoder().decode([WaitlistEntry].self, from: raw)
        } else {
            entries = []
            try persist()
        }
        loaded = true
    }

    private func persist() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let encoded = try encoder.encode(entries)
        try encoded.write(to: fileURL, options: .atomic)
    }
}
