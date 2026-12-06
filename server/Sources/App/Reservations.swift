import Vapor

/// Table reservations, booked by guests on /reservations or by staff for a
/// phone call, and run from /reservations-admin.html.
///
/// Bookable times come from the Hours page (BusinessHoursStore): every
/// `slotMinutes` from opening until `lastSeatingMinutes` before the kitchen
/// closes (or closing, if the kitchen runs till close), on days we're open,
/// skipping holidays/closures and `blockedDates`. Capacity is "pacing":
/// at most `coversPerSlot` guests can be booked to arrive in the same slot.
/// Everything is a setting staff can change; online booking is off until
/// an admin turns it on.
struct Reservation: Codable, Content, Equatable {
    var id: String
    /// Short code shown to the guest ("Confirmation #K7Q2PX").
    var code: String
    /// Secret for the guest's own manage link (/reservation/<token>).
    var token: String
    var name: String
    var phone: String
    var email: String?
    var partySize: Int
    /// "yyyy-MM-dd", restaurant time.
    var date: String
    /// "HH:mm", restaurant time.
    var time: String
    var note: String?
    /// requested (waiting for staff to confirm) · confirmed · seated ·
    /// cancelled · noShow
    var status: String
    /// "online" or "staff" (taken over the phone or in person).
    var source: String
    var table: String?
    var createdAt: String
    var updatedAt: String
    var seatedAt: String?
    /// "guest" or "staff", when cancelled.
    var cancelledBy: String?
    /// When the morning-of reminder email went out.
    var reminderSentAt: String? = nil
    /// Staff view only (worked out, not stored): earlier no-shows by this
    /// phone number.
    var priorNoShows: Int? = nil
}

struct ReservationBlockedDate: Codable, Content, Equatable {
    var date: String
    var note: String?
}

struct ReservationSettings: Codable, Content, Equatable {
    /// Guests can book on /reservations. Off: the page says to call.
    var enabled: Bool
    /// On: online bookings are confirmed right away. Off: they come in as
    /// requests for staff to confirm.
    var autoConfirm: Bool
    /// Bigger parties are asked to call.
    var maxPartyOnline: Int
    /// Most guests booked to arrive in the same time slot.
    var coversPerSlot: Int
    var slotMinutes: Int
    /// Last booking this many minutes before the kitchen closes.
    var lastSeatingMinutes: Int
    var maxDaysAhead: Int
    /// Online bookings need at least this much notice.
    var minNoticeMinutes: Int
    /// Days with no online booking (private events, buyouts).
    var blockedDates: [ReservationBlockedDate]

    static let initial = ReservationSettings(
        enabled: false, autoConfirm: true, maxPartyOnline: 8, coversPerSlot: 16, slotMinutes: 30,
        lastSeatingMinutes: 60, maxDaysAhead: 30, minNoticeMinutes: 120, blockedDates: []
    )
}

/// What a guest sees about their own reservation (no internal fields).
struct ReservationPublic: Content {
    var code: String
    var token: String
    var name: String
    var partySize: Int
    var date: String
    var time: String
    var whenLabel: String
    var status: String
    var note: String?
    var canCancel: Bool

    init(_ r: Reservation, now: Date = Date()) {
        code = r.code
        token = r.token
        name = r.name
        partySize = r.partySize
        date = r.date
        time = r.time
        whenLabel = ReservationStore.whenLabel(date: r.date, time: r.time)
        status = r.status
        note = r.note
        canCancel = (r.status == "requested" || r.status == "confirmed")
            && (ReservationStore.moment(date: r.date, time: r.time) ?? .distantPast) > now
    }
}

struct ReservationSlot: Content, Equatable {
    var time: String
    var label: String
    var available: Bool
    /// Guests already booked in this slot (staff view only; 0 for guests).
    var booked: Int
}

struct ReservationAvailability: Content {
    var date: String
    var dayLabel: String
    /// Why there's nothing to book that day, if so ("Closed", a holiday note,
    /// "Too far ahead"...).
    var unavailableReason: String?
    var slots: [ReservationSlot]
}

struct ReservationConfigPublic: Content {
    var enabled: Bool
    var maxPartyOnline: Int
    var maxDaysAhead: Int
    var today: String
}

struct ReservationBookRequest: Content {
    var name: String
    var phone: String
    var email: String?
    var partySize: Int
    var date: String
    var time: String
    var note: String?
    /// Honeypot: a hidden field people never fill in; bots do.
    var website: String?
}

struct ReservationStatusRequest: Content {
    var status: String
    var table: String?
}

struct ReservationDaySummary: Content {
    var date: String
    var dayLabel: String
    var parties: Int
    var covers: Int
    var requests: Int
}

/// For the staff alerts in nav.js and the staff home badge.
struct ReservationStaffSummary: Content {
    /// Today's reservations that are still coming or here (requested,
    /// confirmed, seated), by time.
    var today: [Reservation]
    /// Booked in the last 12 hours (any date), not cancelled — so staff
    /// phones can announce new ones.
    var recentlyBooked: [Reservation]
    /// Waiting for staff to confirm.
    var requests: [Reservation]
}

enum ReservationError: Error, Equatable {
    case bookingOff
    case invalid(String)
    case slotFull
    case tooManyBookings
    case notFound
    case cannotCancel
}

extension ReservationError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound: return .notFound
        case .slotFull, .tooManyBookings: return .conflict
        case .bookingOff: return .forbidden
        case .invalid, .cannotCancel: return .badRequest
        }
    }

    var reason: String {
        switch self {
        case .bookingOff: return "We're not taking online reservations right now. Please give us a call."
        case .invalid(let message): return message
        case .slotFull: return "Sorry, that time just filled up. Please pick another time."
        case .tooManyBookings: return "This phone number already has upcoming reservations. Call us if you need another."
        case .notFound: return "We couldn't find that reservation."
        case .cannotCancel: return "This reservation can't be cancelled online anymore. Please give us a call."
        }
    }
}

final class ReservationStore: @unchecked Sendable {
    static let shared = ReservationStore()
    static let retentionDays = 120
    static let maxUpcomingPerPhone = 2
    static let statuses: Set<String> = ["requested", "confirmed", "seated", "cancelled", "noShow"]
    /// Statuses that take up room in a slot.
    static let holdsASeat: Set<String> = ["requested", "confirmed", "seated"]

    private let lock = NSLock()
    private var fileURL = URL(fileURLWithPath: "Data/reservations.json")
    private var settingsURL = URL(fileURLWithPath: "Data/reservation-settings.json")
    private var reservations: [Reservation] = []
    private var settings = ReservationSettings.initial
    private var loaded = false

    func configure(dataDirectory: String) {
        lock.lock()
        defer { lock.unlock() }
        fileURL = URL(fileURLWithPath: dataDirectory).appendingPathComponent("reservations.json")
        settingsURL = URL(fileURLWithPath: dataDirectory).appendingPathComponent("reservation-settings.json")
        loaded = false
    }

    // MARK: Dates

    static var calendar: Calendar { BusinessHoursCalculator.calendar }

    static func day(_ key: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: key), BusinessHoursCalculator.dayKey(date) == key else { return nil }
        return calendar.startOfDay(for: date)
    }

    static func moment(date: String, time: String) -> Date? {
        guard let day = day(date), let minutes = BusinessHoursCalculator.minutes(time) else { return nil }
        return calendar.date(byAdding: .minute, value: minutes, to: day)
    }

    static func dayLabel(_ key: String) -> String {
        guard let date = day(key) else { return key }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter.string(from: date)
    }

    static func whenLabel(date: String, time: String) -> String {
        "\(dayLabel(date)) at \(BusinessHoursCalculator.display(time))"
    }

    // MARK: Settings

    func getSettings() -> ReservationSettings {
        lock.lock()
        defer { lock.unlock() }
        try? loadIfNeeded()
        return settings
    }

    func saveSettings(_ incoming: ReservationSettings) throws -> ReservationSettings {
        func check(_ ok: Bool, _ message: String) throws {
            if !ok { throw ReservationError.invalid(message) }
        }
        try check((1...30).contains(incoming.maxPartyOnline), "Largest online party should be between 1 and 30.")
        try check((1...200).contains(incoming.coversPerSlot), "Guests per time slot should be between 1 and 200.")
        try check([15, 30, 60].contains(incoming.slotMinutes), "Time slots can be 15, 30 or 60 minutes apart.")
        try check((0...240).contains(incoming.lastSeatingMinutes), "Last booking should be 0 to 240 minutes before the kitchen closes.")
        try check((1...180).contains(incoming.maxDaysAhead), "Days ahead should be between 1 and 180.")
        try check((0...2880).contains(incoming.minNoticeMinutes), "Notice should be between 0 and 2,880 minutes (2 days).")
        var cleaned = incoming
        cleaned.blockedDates = []
        for blocked in incoming.blockedDates {
            guard Self.day(blocked.date) != nil else { throw ReservationError.invalid("A blocked date should look like 2026-12-31.") }
            let note = blocked.note?.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.blockedDates.contains(where: { $0.date == blocked.date }) {
                cleaned.blockedDates.append(ReservationBlockedDate(date: blocked.date, note: (note?.isEmpty ?? true) ? nil : String(note!.prefix(80))))
            }
        }
        cleaned.blockedDates.sort { $0.date < $1.date }
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        settings = cleaned
        try persistSettings()
        return settings
    }

    // MARK: Availability

    /// The day's bookable times and how full each is. `forStaff` ignores the
    /// online rules (notice, days ahead, blocked dates, being switched off)
    /// so staff can book over the phone into any slot the hours allow.
    func availability(date: String, partySize: Int, now: Date = Date(), forStaff: Bool = false) -> ReservationAvailability {
        lock.lock()
        defer { lock.unlock() }
        try? loadIfNeeded()
        return availabilityLocked(date: date, partySize: partySize, now: now, forStaff: forStaff)
    }

    private func availabilityLocked(date: String, partySize: Int, now: Date, forStaff: Bool) -> ReservationAvailability {
        let label = Self.dayLabel(date)
        func none(_ reason: String) -> ReservationAvailability {
            ReservationAvailability(date: date, dayLabel: label, unavailableReason: reason, slots: [])
        }
        guard let day = Self.day(date) else { return none("Pick a date.") }
        let today = Self.calendar.startOfDay(for: now)
        if day < today { return none("That date has passed.") }
        if !forStaff {
            if let last = Self.calendar.date(byAdding: .day, value: settings.maxDaysAhead, to: today), day > last {
                return none("We take reservations up to \(settings.maxDaysAhead) days ahead.")
            }
            if let blocked = settings.blockedDates.first(where: { $0.date == date }) {
                return none(blocked.note.map { "No reservations that day (\($0))." } ?? "No online reservations that day. Please give us a call.")
            }
        }
        guard let span = BusinessHoursCalculator.span(on: day, data: BusinessHoursStore.shared.get()) else {
            return none("We're closed that day.")
        }
        let lastCall = (span.kitchenClose ?? span.close).addingTimeInterval(-Double(settings.lastSeatingMinutes) * 60)
        let endOfDay = Self.calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let earliest = forStaff ? now.addingTimeInterval(-Double(settings.slotMinutes) * 60) : now.addingTimeInterval(Double(settings.minNoticeMinutes) * 60)
        var slots: [ReservationSlot] = []
        var slot = span.open
        let booked = Dictionary(grouping: reservations.filter { $0.date == date && Self.holdsASeat.contains($0.status) }, by: \.time)
            .mapValues { $0.reduce(0) { $0 + $1.partySize } }
        while slot <= lastCall && slot < endOfDay {
            let comps = Self.calendar.dateComponents([.hour, .minute], from: slot)
            let time = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
            let taken = booked[time] ?? 0
            let fits = taken + partySize <= settings.coversPerSlot
            if slot >= earliest {
                slots.append(ReservationSlot(time: time, label: BusinessHoursCalculator.display(time), available: fits, booked: forStaff ? taken : 0))
            }
            slot = slot.addingTimeInterval(Double(settings.slotMinutes) * 60)
        }
        if slots.isEmpty { return none(Self.calendar.isDate(day, inSameDayAs: now) ? "No more times today." : "No times left that day.") }
        if !forStaff && !slots.contains(where: \.available) {
            return ReservationAvailability(date: date, dayLabel: label, unavailableReason: "We're fully booked that day for \(partySize).", slots: slots)
        }
        return ReservationAvailability(date: date, dayLabel: label, unavailableReason: nil, slots: slots)
    }

    // MARK: Booking

    static func cleanPhone(_ raw: String) -> String? {
        let digits = raw.filter(\.isNumber)
        if digits.count == 10 { return digits }
        if digits.count == 11, digits.hasPrefix("1") { return String(digits.dropFirst()) }
        return nil
    }

    private static func newCode() -> String {
        let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in letters.randomElement()! })
    }

    func book(_ request: ReservationBookRequest, byStaff: Bool, now: Date = Date()) throws -> Reservation {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        if !byStaff {
            guard settings.enabled else { throw ReservationError.bookingOff }
            // A bot filled in the hidden field: pretend it worked, save nothing.
            if let trap = request.website, !trap.isEmpty { throw ReservationError.invalid("Something went wrong. Please call us to book.") }
        }
        let name = request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(name.count) else { throw ReservationError.invalid("Please enter a name for the reservation.") }
        guard let phone = Self.cleanPhone(request.phone) else { throw ReservationError.invalid("Please enter a 10-digit phone number.") }
        var email = request.email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if email?.isEmpty ?? true { email = nil }
        if let email, !(email.contains("@") && email.contains(".") && email.count <= 120 && !email.contains(" ")) {
            throw ReservationError.invalid("That email address doesn't look right.")
        }
        let maxParty = byStaff ? 60 : settings.maxPartyOnline
        guard (1...maxParty).contains(request.partySize) else {
            throw ReservationError.invalid(byStaff ? "Party size should be 1 to 60." : "For parties over \(settings.maxPartyOnline), please give us a call.")
        }
        let note = request.note?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
        let availability = availabilityLocked(date: request.date, partySize: request.partySize, now: now, forStaff: byStaff)
        guard let slot = availability.slots.first(where: { $0.time == request.time }) else {
            throw ReservationError.invalid(availability.unavailableReason ?? "That time isn't available. Please pick another.")
        }
        if !byStaff {
            guard slot.available else { throw ReservationError.slotFull }
            let upcoming = reservations.filter {
                $0.phone == phone && Self.holdsASeat.contains($0.status) && (Self.moment(date: $0.date, time: $0.time) ?? .distantPast) > now
            }
            guard upcoming.count < Self.maxUpcomingPerPhone else { throw ReservationError.tooManyBookings }
        }

        let timestamp = ISO8601DateFormatter().string(from: now)
        var code = Self.newCode()
        while reservations.contains(where: { $0.code == code }) { code = Self.newCode() }
        let reservation = Reservation(
            id: UUID().uuidString, code: code, token: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            name: name, phone: phone, email: email, partySize: request.partySize, date: request.date, time: request.time,
            note: (note?.isEmpty ?? true) ? nil : String(note!), status: byStaff || settings.autoConfirm ? "confirmed" : "requested",
            source: byStaff ? "staff" : "online", table: nil, createdAt: timestamp, updatedAt: timestamp, seatedAt: nil, cancelledBy: nil
        )
        // Names, phones and emails aren't kept past the site's usual 120 days.
        if let cutoff = Self.calendar.date(byAdding: .day, value: -Self.retentionDays, to: now) {
            let cutoffKey = BusinessHoursCalculator.dayKey(cutoff)
            reservations.removeAll { $0.date < cutoffKey }
        }
        reservations.append(reservation)
        try persist()
        return reservation
    }

    // MARK: Lookups and changes

    func find(token: String) throws -> Reservation {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard token.count >= 20, let r = reservations.first(where: { $0.token == token }) else { throw ReservationError.notFound }
        return r
    }

    func find(id: String) throws -> Reservation {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard let r = reservations.first(where: { $0.id == id }) else { throw ReservationError.notFound }
        return r
    }

    func cancelByGuest(token: String, now: Date = Date()) throws -> Reservation {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard token.count >= 20, let idx = reservations.firstIndex(where: { $0.token == token }) else { throw ReservationError.notFound }
        guard ReservationPublic(reservations[idx], now: now).canCancel else { throw ReservationError.cannotCancel }
        reservations[idx].status = "cancelled"
        reservations[idx].cancelledBy = "guest"
        reservations[idx].updatedAt = ISO8601DateFormatter().string(from: now)
        try persist()
        return reservations[idx]
    }

    func setStatus(id: String, status: String, table: String?, now: Date = Date()) throws -> Reservation {
        guard Self.statuses.contains(status) else { throw ReservationError.invalid("Unknown status.") }
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        guard let idx = reservations.firstIndex(where: { $0.id == id }) else { throw ReservationError.notFound }
        let timestamp = ISO8601DateFormatter().string(from: now)
        reservations[idx].status = status
        reservations[idx].updatedAt = timestamp
        if status == "seated" {
            reservations[idx].table = table
            reservations[idx].seatedAt = timestamp
        }
        if status == "cancelled" { reservations[idx].cancelledBy = "staff" }
        try persist()
        return reservations[idx]
    }

    /// One day's reservations, by time (every status, so staff see cancels
    /// and no-shows too).
    func list(date: String) throws -> [Reservation] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        return reservations.filter { $0.date == date }.sorted { ($0.time, $0.createdAt) < ($1.time, $1.createdAt) }
            .map { r in
                var row = r
                let misses = reservations.filter { $0.phone == r.phone && $0.status == "noShow" && $0.date < r.date }.count
                row.priorNoShows = misses > 0 ? misses : nil
                return row
            }
    }

    /// Today's confirmed reservations with an email that are due their
    /// morning-of reminder: from 10am, at least an hour before their time,
    /// not booked in the last 3 hours (they just got a confirmation), and
    /// not reminded yet. Marks them reminded and returns them to send.
    func takeDueReminders(now: Date = Date()) throws -> [Reservation] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let todayKey = BusinessHoursCalculator.dayKey(now)
        guard let tenAM = Self.moment(date: todayKey, time: "10:00"), now >= tenAM else { return [] }
        let formatter = ISO8601DateFormatter()
        var due: [Reservation] = []
        for idx in reservations.indices {
            let r = reservations[idx]
            guard r.date == todayKey, r.status == "confirmed", r.email != nil, r.reminderSentAt == nil,
                  let at = Self.moment(date: r.date, time: r.time), at.timeIntervalSince(now) >= 3600,
                  let booked = formatter.date(from: r.createdAt), now.timeIntervalSince(booked) >= 3 * 3600 else { continue }
            reservations[idx].reminderSentAt = formatter.string(from: now)
            due.append(reservations[idx])
        }
        if !due.isEmpty { try persist() }
        return due
    }

    func upcoming(days: Int, now: Date = Date()) throws -> [ReservationDaySummary] {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let today = Self.calendar.startOfDay(for: now)
        return (0..<days).compactMap { offset in
            guard let day = Self.calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let key = BusinessHoursCalculator.dayKey(day)
            let active = reservations.filter { $0.date == key && Self.holdsASeat.contains($0.status) }
            return ReservationDaySummary(
                date: key, dayLabel: Self.dayLabel(key), parties: active.count,
                covers: active.reduce(0) { $0 + $1.partySize }, requests: active.filter { $0.status == "requested" }.count
            )
        }
    }

    /// Reservations for days in [fromKey, toKey) (yyyy-MM-dd), any status.
    func between(fromKey: String, toKey: String) -> [Reservation] {
        lock.lock()
        defer { lock.unlock() }
        try? loadIfNeeded()
        return reservations.filter { $0.date >= fromKey && $0.date < toKey }
    }

    func staffSummary(now: Date = Date()) throws -> ReservationStaffSummary {
        lock.lock()
        defer { lock.unlock() }
        try loadIfNeeded()
        let todayKey = BusinessHoursCalculator.dayKey(now)
        let formatter = ISO8601DateFormatter()
        let since = now.addingTimeInterval(-12 * 3600)
        return ReservationStaffSummary(
            today: reservations.filter { $0.date == todayKey && Self.holdsASeat.contains($0.status) }.sorted { $0.time < $1.time },
            recentlyBooked: reservations.filter {
                $0.status != "cancelled" && (formatter.date(from: $0.createdAt) ?? .distantPast) >= since
            }.sorted { $0.createdAt < $1.createdAt },
            requests: reservations.filter { $0.status == "requested" && $0.date >= todayKey }.sorted { ($0.date, $0.time) < ($1.date, $1.time) }
        )
    }

    // MARK: Files

    private func loadIfNeeded() throws {
        guard !loaded else { return }
        let fm = FileManager.default
        reservations = fm.fileExists(atPath: fileURL.path)
            ? try JSONDecoder().decode([Reservation].self, from: Data(contentsOf: fileURL)) : []
        settings = fm.fileExists(atPath: settingsURL.path)
            ? (try? JSONDecoder().decode(ReservationSettings.self, from: Data(contentsOf: settingsURL))) ?? .initial : .initial
        loaded = true
    }

    private func persist() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(reservations).write(to: fileURL, options: .atomic)
    }

    private func persistSettings() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: settingsURL, options: .atomic)
    }
}

/// Emails to the guest (only if they gave an address; sent through
/// EmailSenderFactory, so only logged until Resend is fully set up).
enum ReservationEmails {
    static func manageURL(_ r: Reservation) -> String {
        PublicBaseURL.get() + "/reservation/\(r.token)"
    }

    static func confirmation(_ r: Reservation) -> LoyaltyEmails.Message {
        let when = ReservationStore.whenLabel(date: r.date, time: r.time)
        let requested = r.status == "requested"
        return LoyaltyEmails.message(
            subject: requested ? "We got your reservation request, \(r.name)" : "You're booked at Ohana Belltown: \(when)",
            heading: requested ? "Request received, brah!" : "Shoots, you're booked!",
            paragraphs: [
                "Aloha \(r.name)! \(requested ? "We got your request for" : "Your table is reserved:") \(r.partySize) \(r.partySize == 1 ? "guest" : "guests") on \(when).",
                requested ? "We'll confirm shortly." : "Confirmation #\(r.code). If plans change, you can cancel from the link below, or call (206) 956-9329.",
                "Ohana Belltown, 2207 1st Ave, Seattle.",
            ],
            button: ("See or cancel your reservation", manageURL(r)),
            footer: "You're getting this because you booked a table at Ohana Belltown. Ohana Belltown, 2207 1st Ave, Seattle, WA 98121."
        )
    }

    static func reminder(_ r: Reservation) -> LoyaltyEmails.Message {
        let time = BusinessHoursCalculator.display(r.time)
        return LoyaltyEmails.message(
            subject: "See you tonight at \(time), \(r.name)!",
            heading: "See you tonight, brah!",
            paragraphs: [
                "Aloha \(r.name)! Just a reminder: your table for \(r.partySize) is at \(time) tonight at Ohana Belltown, 2207 1st Ave.",
                "Plans changed? Cancel from the link below so someone else can have the table. Running late? Call (206) 956-9329.",
            ],
            button: ("See or cancel your reservation", manageURL(r)),
            footer: "You're getting this because you booked a table at Ohana Belltown. Ohana Belltown, 2207 1st Ave, Seattle, WA 98121."
        )
    }

    /// Every 15 minutes: send any morning-of reminders that are due.
    static func scheduleReminders(_ app: Application) {
        app.eventLoopGroup.next().scheduleRepeatedTask(initialDelay: .minutes(2), delay: .minutes(15)) { _ in
            guard let due = try? ReservationStore.shared.takeDueReminders() else { return }
            due.forEach { send(reminder($0), for: $0, app: app) }
        }
    }

    static func cancelled(_ r: Reservation) -> LoyaltyEmails.Message {
        LoyaltyEmails.message(
            subject: "Your Ohana Belltown reservation is cancelled",
            heading: "Reservation cancelled",
            paragraphs: [
                "Aloha \(r.name), your reservation for \(r.partySize) on \(ReservationStore.whenLabel(date: r.date, time: r.time)) is cancelled.",
                "Hope to see you another time!",
            ],
            button: ("Book another time", PublicBaseURL.get() + "/reservations"),
            footer: "You're getting this because you booked a table at Ohana Belltown. Ohana Belltown, 2207 1st Ave, Seattle, WA 98121."
        )
    }

    static func send(_ message: LoyaltyEmails.Message, for r: Reservation, app: Application) {
        guard let email = r.email else { return }
        let sender = EmailSenderFactory.make(client: app.client, logger: app.logger)
        let logger = app.logger
        Task {
            do {
                try await sender.send(to: email, subject: message.subject, body: message.text, html: message.html)
            } catch {
                logger.error("Reservation email failed: \(error)")
            }
        }
    }

    /// The reservation as a calendar file.
    static func calendar(_ r: Reservation) -> String? {
        guard let start = ReservationStore.moment(date: r.date, time: r.time) else { return nil }
        let end = start.addingTimeInterval(90 * 60)
        let utc = DateFormatter()
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
        }
        return [
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Ohana Belltown//Reservations//EN", "BEGIN:VEVENT",
            "UID:reservation-\(r.id)@ohanasushigrill.com", "DTSTAMP:\(utc.string(from: Date()))",
            "DTSTART:\(utc.string(from: start))", "DTEND:\(utc.string(from: end))",
            "SUMMARY:\(esc("Dinner at Ohana Belltown (party of \(r.partySize))"))",
            "DESCRIPTION:\(esc("Confirmation #\(r.code). Change or cancel: \(manageURL(r))"))",
            "LOCATION:\(esc("Ohana Belltown, 2207 1st Ave, Seattle, WA 98121"))",
            "END:VEVENT", "END:VCALENDAR", "",
        ].joined(separator: "\r\n")
    }
}
