import Vapor

// The daily video report for the owners: every number, rule-based insight and
// narration line for one business day, as the JSON that
// Tools/daily-report/render.py turns into a video. See
// docs/superpowers/specs/2026-12-26-daily-video-report-design.md.
//
// Aggregates only: no guest names, phones, emails, device or customer ids,
// and no feedback message text ever go into a report. Reservations appear as
// a time and a party size.

struct DailyReportStat: Content, Equatable {
    var label: String
    var value: String
    /// e.g. "Last Fri: 12".
    var previous: String?
    /// e.g. "+25%".
    var change: String?
}

struct DailyReportHour: Content, Equatable {
    /// Hours from the business day's midnight: 6…29 (29 = 5am next morning).
    var hour: Int
    var label: String
    var count: Int
}

struct DailyReportDish: Content, Equatable {
    var name: String
    var count: Double
    var detail: String
    /// Site path of the dish's photo, e.g. "/images/menu/spam-musubi.jpg".
    var image: String?
}

struct DailyReportCount: Content, Equatable {
    var label: String
    var count: Int
}

struct DailyReportAhead: Content, Equatable {
    var label: String
    var parties: Int
    var covers: Int
    var byHour: [DailyReportHour]
}

struct DailyReportParty: Content, Equatable {
    var when: String
    var size: Int
}

struct DailyReportMood: Content, Equatable {
    var feedbackCount: Int
    var averageRating: Double?
    var byCategory: [DailyReportCount]
    var reviewPromptShown: Int
    var reviewPromptTapped: Int
    /// "Need something?" requests and unhappy-guest heads-ups on the day.
    var help: DailyReportTableHelp? = nil
}

struct DailyReportTableHelp: Content, Equatable {
    var requests: Int
    var done: Int
    var unanswered: Int
    var medianMinutes: Double?
    var byKind: [DailyReportCount]
    var unhappyAlerts: Int
    var unhappyHandled: Int
}

struct DailyReportSpecial: Content, Equatable {
    var title: String
    var reason: String
    var dish: String
    var image: String?
}

struct DailyReportSlide: Content, Equatable {
    var kind: String
    var title: String
    var narration: String
}

struct DailyReportData: Content {
    var day: String
    var weekday: String
    /// "Friday, December 26".
    var dayLabel: String
    var generatedAt: String
    var glance: [DailyReportStat]
    var qrByHour: [DailyReportHour]
    var ticketsByHour: [DailyReportHour]
    var peakHourLabel: String?
    var ahead: [DailyReportAhead]
    var largeParties: [DailyReportParty]
    var topViewed: [DailyReportDish]
    var topOrdered: [DailyReportDish]
    var rising: [DailyReportDish]
    var stockUp: [DailyReportDish]
    var rotation: [String]
    var noPhotoViewed: [String]
    var emptySearches: [DailyReportCount]
    var quietTables: [String]
    var mood: DailyReportMood
    var special: DailyReportSpecial?
    var todayHours: String?
    var todayDeals: [String]
    var notes: [String]
    var slides: [DailyReportSlide]
}

/// Everything the builder reads, gathered from the stores (`gather`) or
/// handed in by tests.
struct DailyReportInputs {
    /// QR visits started in the 28 days before the report day ends.
    var visits: [QRVisitSummary] = []
    /// POS tickets opened in the 14 days before the report day ends.
    var orders: [PosOrder] = []
    /// Reservations from a week before the report day to two days after.
    var reservations: [Reservation] = []
    var waitlist: [WaitlistEntry] = []
    var feedback: [FeedbackEntry] = []
    /// "Need something?" totals for the report day.
    var helpStats: ServiceRequestStats? = nil
    /// Website visits by calendar day key ("yyyy-MM-dd").
    var websiteVisits: [String: Int] = [:]
    var menu: Menu? = nil
    var specials: [DailySpecial] = []
    var hours: BusinessHoursData? = nil
}

enum DailyReportBuilder {
    /// The business day starts at 6am Pacific, so 1:30am bar tabs count
    /// toward the night before.
    static let dayStartHour = 6
    static let risingMinimum = 3
    static let rotationDays = 14
    /// Fewer QR visits than this over two weeks says nothing about which
    /// dishes nobody opens.
    static let rotationMinimumVisits = 20
    static let reviewPromptName = "Google review prompt"

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = FeedbackStore.pacific
        return calendar
    }

    /// The most recent complete business day before `now`.
    static func businessDay(endingBefore now: Date) -> (key: String, start: Date, end: Date) {
        let cal = calendar
        let shifted = now.addingTimeInterval(-Double(dayStartHour) * 3600)
        let today = cal.startOfDay(for: shifted)
        let day = cal.date(byAdding: .day, value: -1, to: today)!
        return (FeedbackStore.dayKey(day), start(of: day), start(of: today))
    }

    /// 6am on the calendar day `day` falls on (DST-safe).
    static func start(of day: Date) -> Date {
        let cal = calendar
        return cal.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: cal.startOfDay(for: day))!
    }

    static func rising(yesterday: [String: Int], previous7: [String: Int]) -> [String] {
        yesterday
            .filter { name, count in
                count >= risingMinimum && Double(count) >= 2 * Double(previous7[name] ?? 0) / 7
            }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map(\.key)
    }

    /// "6am"…"11pm", "midnight", "1am"… for hours 6…29.
    static func hourLabel(_ hour: Int) -> String {
        let h = hour % 24
        if h == 0 { return "midnight" }
        if h == 12 { return "noon" }
        return "\(h % 12 == 0 ? 12 : h % 12)\(h < 12 ? "am" : "pm")"
    }

    static func percentChange(_ current: Double, _ previous: Double) -> String? {
        guard previous > 0 else { return nil }
        let change = (current - previous) / previous * 100
        if abs(change) < 0.5 { return "same" }
        return String(format: "%+.0f%%", change)
    }

    static func money(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.locale = Locale(identifier: "en_US")
        formatter.maximumFractionDigits = value >= 100 ? 0 : 2
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "$%.0f", value)
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    // MARK: Gathering

    static func gather(now: Date) -> DailyReportInputs {
        let day = businessDay(endingBefore: now)
        let cal = calendar
        let from28 = cal.date(byAdding: .day, value: -27, to: day.start)!
        let from14 = cal.date(byAdding: .day, value: -13, to: day.start)!
        let weekBefore = cal.date(byAdding: .day, value: -7, to: day.start)!
        let twoAfter = cal.date(byAdding: .day, value: 3, to: day.start)!
        var inputs = DailyReportInputs()
        inputs.visits = QRVisitStore.shared.visits(from: from28, to: day.end)
        inputs.orders = PosOrderStore.shared.orders(from: from14, to: day.end)
        inputs.reservations = ReservationStore.shared.between(fromKey: FeedbackStore.dayKey(weekBefore), toKey: FeedbackStore.dayKey(twoAfter))
        inputs.waitlist = (try? WaitlistStore.shared.history(days: 10, now: now)) ?? []
        inputs.feedback = (try? FeedbackStore.shared.recent(days: 10)) ?? []
        inputs.helpStats = try? ServiceRequestStore.shared.stats(from: day.start, to: day.end, now: now)
        if let site = try? AnalyticsStore.shared.summary(days: 15) {
            for daily in site.days { inputs.websiteVisits[daily.date] = daily.sourceCounts.values.reduce(0, +) }
        }
        inputs.menu = try? MenuStore.shared.get()
        inputs.specials = DailySpecialsStore.shared.get().specials
        inputs.hours = BusinessHoursStore.shared.get()
        return inputs
    }

    static func build(now: Date) -> DailyReportData {
        build(inputs: gather(now: now), now: now)
    }

    // MARK: Building

    /// Nil when nobody asked for anything and there were no heads-ups.
    static func tableHelp(stats: ServiceRequestStats?, feedbackDay: [FeedbackEntry]) -> DailyReportTableHelp? {
        let unhappy = feedbackDay.filter(FeedbackStore.isUnhappyAlert)
        let requests = stats?.total ?? 0
        guard requests > 0 || !unhappy.isEmpty else { return nil }
        let kinds = (stats?.byKind ?? [:]).sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        return DailyReportTableHelp(
            requests: requests, done: stats?.done ?? 0, unanswered: stats?.unanswered ?? 0,
            medianMinutes: stats?.medianMinutesToDone,
            byKind: kinds.map { DailyReportCount(label: ServiceRequestStore.label(for: $0.key), count: $0.value) },
            unhappyAlerts: unhappy.count, unhappyHandled: unhappy.filter { $0.alertHandledAt != nil }.count
        )
    }

    static func build(inputs: DailyReportInputs, now: Date) -> DailyReportData {
        let cal = calendar
        let day = businessDay(endingBefore: now)
        let iso = ISO8601DateFormatter()
        let isoFraction = ISO8601DateFormatter()
        isoFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ value: String?) -> Date? {
            guard let value else { return nil }
            return iso.date(from: value) ?? isoFraction.date(from: value) ?? PosMatching.date(value)
        }
        func shift(_ days: Int) -> (start: Date, end: Date) {
            (cal.date(byAdding: .day, value: days, to: day.start)!, cal.date(byAdding: .day, value: days, to: day.end)!)
        }
        func visits(in window: (start: Date, end: Date)) -> [QRVisitSummary] {
            inputs.visits.filter { guard let at = date($0.startedAt) else { return false }; return at >= window.start && at < window.end }
        }
        func orders(in window: (start: Date, end: Date)) -> [PosOrder] {
            inputs.orders.filter { guard let at = date($0.openedAt) else { return false }; return at >= window.start && at < window.end }
        }
        /// Hours since the business day's midnight (6…29).
        func businessHour(_ at: Date) -> Int {
            let hour = cal.component(.hour, from: at)
            return hour < dayStartHour ? hour + 24 : hour
        }
        func weekdayName(_ d: Date, short: Bool = false) -> String {
            let symbols = short ? cal.shortWeekdaySymbols : cal.weekdaySymbols
            return symbols[cal.component(.weekday, from: d) - 1]
        }
        func uniqueOpened(_ list: [QRVisitSummary]) -> [String: Int] {
            var counts: [String: Int] = [:]
            for visit in list {
                for name in Set(visit.detailViews.map(\.itemName) + visit.photoTaps.map(\.itemName)) { counts[name, default: 0] += 1 }
            }
            return counts
        }
        func soldQuantities(_ list: [PosOrder]) -> [String: Double] {
            var counts: [String: Double] = [:]
            for order in list { for item in order.items { counts[item.name, default: 0] += item.quantity } }
            return counts
        }
        func ranked<V: Comparable>(_ counts: [String: V]) -> [(String, V)] {
            counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { ($0.key, $0.value) }
        }

        let menuItems: [(item: MenuItem, category: MenuCategory)] = (inputs.menu?.categories ?? []).flatMap { category in
            category.items.map { (item: $0, category: category) }
        }
        func image(for name: String) -> String? {
            menuItems.first { PosMatching.sameItem($0.item.name, name) }?.item.images.first
        }

        let dayStartDate = day.start
        let dayLabel: String = {
            let formatter = DateFormatter()
            formatter.timeZone = FeedbackStore.pacific
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "EEEE, MMMM d"
            return formatter.string(from: dayStartDate)
        }()
        let weekday = weekdayName(dayStartDate)
        let shortWeekday = weekdayName(dayStartDate, short: true)
        let lastWeek = shift(-7)
        let today = cal.startOfDay(for: day.end)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today)!

        // Yesterday vs the same weekday last week.
        let qrDay = visits(in: (day.start, day.end))
        let qrLastWeek = visits(in: lastWeek)
        let qrPrevious7 = visits(in: (shift(-7).start, day.start))
        let qrAverage = Double(qrPrevious7.count) / 7
        let tickets = orders(in: (day.start, day.end))
        let ticketsLastWeek = orders(in: lastWeek)
        let reservationsDay = inputs.reservations.filter { $0.date == day.key && $0.status != "cancelled" }
        let reservationsLastWeek = inputs.reservations.filter { $0.date == FeedbackStore.dayKey(lastWeek.start) && $0.status != "cancelled" }
        let waitlistDay = inputs.waitlist.filter { guard let at = date($0.createdAt) else { return false }; return at >= day.start && at < day.end }
        let waitlistLastWeek = inputs.waitlist.filter { guard let at = date($0.createdAt) else { return false }; return at >= lastWeek.start && at < lastWeek.end }
        let websiteDay = inputs.websiteVisits[day.key] ?? 0
        let websiteLastWeek = inputs.websiteVisits[FeedbackStore.dayKey(lastWeek.start)] ?? 0

        var glance: [DailyReportStat] = []
        func stat(_ label: String, _ value: Double, _ previous: Double, format: (Double) -> String = { number($0) }) {
            glance.append(DailyReportStat(label: label, value: format(value), previous: "Last \(shortWeekday): \(format(previous))", change: percentChange(value, previous)))
        }
        stat("QR visits", Double(qrDay.count), Double(qrLastWeek.count))
        glance.append(DailyReportStat(label: "QR, 7-day average", value: String(format: "%.1f", qrAverage), previous: nil, change: percentChange(Double(qrDay.count), qrAverage)))
        stat("Website visits", Double(websiteDay), Double(websiteLastWeek))
        stat("Reservations", Double(reservationsDay.count), Double(reservationsLastWeek.count))
        stat("Waitlist parties", Double(waitlistDay.count), Double(waitlistLastWeek.count))
        let net = tickets.compactMap(\.netSales).reduce(0, +)
        let netLastWeek = ticketsLastWeek.compactMap(\.netSales).reduce(0, +)
        if !tickets.isEmpty {
            stat("Tickets", Double(tickets.count), Double(ticketsLastWeek.count))
            let guests = tickets.compactMap(\.guestCount).reduce(0, +)
            if guests > 0 {
                stat("Guests", Double(guests), Double(ticketsLastWeek.compactMap(\.guestCount).reduce(0, +)))
            }
            if net > 0 {
                stat("Net sales", net, netLastWeek, format: money)
                stat("Average check", net / Double(tickets.count), ticketsLastWeek.isEmpty ? 0 : netLastWeek / Double(ticketsLastWeek.count), format: money)
            }
        }

        // When it was busy.
        func byHour(_ dates: [Date]) -> [DailyReportHour] {
            var counts: [Int: Int] = [:]
            for at in dates { counts[businessHour(at), default: 0] += 1 }
            let used = counts.filter { $0.value > 0 }.keys
            let first = min(used.min() ?? 16, 16), last = max(used.max() ?? 25, 25)
            return (first...last).map { DailyReportHour(hour: $0, label: hourLabel($0), count: counts[$0] ?? 0) }
        }
        let qrByHour = byHour(qrDay.compactMap { date($0.startedAt) })
        let ticketsByHour = tickets.isEmpty ? [] : byHour(tickets.compactMap { date($0.openedAt) })
        let peakSource = ticketsByHour.isEmpty ? qrByHour : ticketsByHour
        let peak = peakSource.max { $0.count == $1.count ? $0.hour > $1.hour : $0.count < $1.count }
        let peakHourLabel = (peak?.count ?? 0) > 0 ? peak?.label : nil

        // Coming up: today and tomorrow's bookings, by hour (covers).
        func ahead(_ dayDate: Date, _ label: String) -> DailyReportAhead {
            let key = FeedbackStore.dayKey(dayDate)
            let list = inputs.reservations.filter { $0.date == key && $0.status != "cancelled" && $0.status != "noShow" }
            var covers: [Int: Int] = [:]
            for reservation in list {
                guard let minutes = BusinessHoursCalculator.minutes(reservation.time) else { continue }
                let hour = minutes / 60
                covers[hour < dayStartHour ? hour + 24 : hour, default: 0] += reservation.partySize
            }
            let hours = covers.keys.sorted().map { DailyReportHour(hour: $0, label: hourLabel($0), count: covers[$0] ?? 0) }
            return DailyReportAhead(label: "\(label) (\(weekdayName(dayDate, short: true)))", parties: list.count, covers: list.reduce(0) { $0 + $1.partySize }, byHour: hours)
        }
        let aheadDays = [ahead(today, "Today"), ahead(tomorrow, "Tomorrow")]
        let largeParties: [DailyReportParty] = inputs.reservations
            .filter { ($0.date == FeedbackStore.dayKey(today) || $0.date == FeedbackStore.dayKey(tomorrow)) && $0.partySize >= 6 && $0.status != "cancelled" }
            .sorted { ($0.date, $0.time) < ($1.date, $1.time) }
            .map { reservation in
                let label = reservation.date == FeedbackStore.dayKey(today) ? "Today" : "Tomorrow"
                return DailyReportParty(when: "\(label) \(BusinessHoursCalculator.display(reservation.time))", size: reservation.partySize)
            }

        // Dishes.
        let openedDay = uniqueOpened(qrDay)
        let openedPrevious7 = uniqueOpened(qrPrevious7)
        let opened7 = uniqueOpened(visits(in: (shift(-6).start, day.end)))
        let opened14 = uniqueOpened(visits(in: (shift(-(rotationDays - 1)).start, day.end)))
        let topViewed = ranked(openedDay).prefix(5).map {
            DailyReportDish(name: $0.0, count: Double($0.1), detail: "\($0.1) table\($0.1 == 1 ? "" : "s") opened it", image: image(for: $0.0))
        }
        let soldDay = soldQuantities(tickets)
        let topOrdered = ranked(soldDay).prefix(5).map {
            DailyReportDish(name: $0.0, count: $0.1, detail: "\(number($0.1)) sold", image: image(for: $0.0))
        }
        let risingDishes = rising(yesterday: openedDay, previous7: openedPrevious7).prefix(3).map { name in
            DailyReportDish(name: name, count: Double(openedDay[name] ?? 0),
                            detail: String(format: "%d opens vs %.1f a day before", openedDay[name] ?? 0, Double(openedPrevious7[name] ?? 0) / 7),
                            image: image(for: name))
        }
        let sold7 = soldQuantities(orders(in: (shift(-6).start, day.end)))
        let stockUp = ranked(sold7).prefix(8).map {
            DailyReportDish(name: $0.0, count: $0.1, detail: "\(number($0.1)) in 7 days, about \(number(($0.1 / 7 * 10).rounded() / 10)) a day", image: image(for: $0.0))
        }
        let visits14 = visits(in: (shift(-(rotationDays - 1)).start, day.end))
        let sold14 = soldQuantities(inputs.orders)
        let rotation: [String] = visits14.count < rotationMinimumVisits ? [] : menuItems
            .filter { $0.item.available }
            .filter { entry in
                !opened14.keys.contains { PosMatching.sameItem($0, entry.item.name) }
                    && !sold14.keys.contains { PosMatching.sameItem($0, entry.item.name) }
            }
            .map(\.item.name)
        let noPhotoViewed = ranked(opened14)
            .filter { name, count in count >= 2 && menuItems.contains { PosMatching.sameItem($0.item.name, name) && $0.item.images.isEmpty } }
            .prefix(3).map(\.0)

        // Missed chances (last 7 days, for enough signal).
        let visits7 = visits(in: (shift(-6).start, day.end))
        var empty: [String: Int] = [:]
        for visit in visits7 { for query in visit.emptySearches { empty[query.lowercased().trimmingCharacters(in: .whitespaces), default: 0] += 1 } }
        let emptySearches = ranked(empty).filter { !$0.0.isEmpty }.prefix(5).map { DailyReportCount(label: $0.0, count: $0.1) }
        let quietTables = QRInsightsBuilder.quietTables(lastWeek: visits7)

        // Mood: counts and ratings only, never the message text.
        let feedbackDay = inputs.feedback.filter { guard let at = date($0.createdAt) else { return false }; return at >= day.start && at < day.end }
        let ratings = feedbackDay.compactMap(\.rating)
        var categories: [String: Int] = [:]
        for entry in feedbackDay { categories[entry.category, default: 0] += 1 }
        let mood = DailyReportMood(
            feedbackCount: feedbackDay.count,
            averageRating: ratings.isEmpty ? nil : Double(ratings.reduce(0, +)) / Double(ratings.count),
            byCategory: ranked(categories).map { DailyReportCount(label: $0.0, count: $0.1) },
            reviewPromptShown: visits7.filter { $0.featureShown.contains(reviewPromptName) }.count,
            reviewPromptTapped: visits7.filter { $0.featureTapped.contains(reviewPromptName) }.count,
            help: tableHelp(stats: inputs.helpStats, feedbackDay: feedbackDay)
        )

        // Suggested special: the most-opened dish this week that isn't in a
        // deal, on the quietest open night of the last four weeks.
        let dealNames = inputs.specials.filter(\.active).flatMap(\.itemNames)
        let candidate = ranked(opened7).first { name, _ in
            !dealNames.contains { PosMatching.sameItem($0, name) } && menuItems.contains { PosMatching.sameItem($0.item.name, name) }
        }
        var special: DailyReportSpecial?
        if let candidate, candidate.1 >= 2 {
            let (dish, opens) = candidate
            var nights: [Int: Int] = [:]
            for weekdayNumber in 1...7 {
                if let hours = inputs.hours, let regular = hours.week.first(where: { $0.weekday == weekdayNumber }), regular.closed { continue }
                nights[weekdayNumber] = 0
            }
            for visit in inputs.visits {
                guard let at = date(visit.startedAt) else { continue }
                let businessDate = at.addingTimeInterval(-Double(dayStartHour) * 3600)
                let weekdayNumber = cal.component(.weekday, from: businessDate)
                if nights[weekdayNumber] != nil { nights[weekdayNumber, default: 0] += 1 }
            }
            let dealDays = Set(inputs.specials.filter { $0.active && $0.date == nil }.map(\.weekday))
            let quietest = nights.filter { !dealDays.contains($0.key) }.min { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }?.key
                ?? nights.min { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }?.key
            let night = quietest.map { cal.weekdaySymbols[$0 - 1] }
            let title = night.map { "\(dish) deal on \($0)s" } ?? "\(dish) deal"
            var reason = "\(opens) tables opened \(dish) this week, and it isn't in any deal yet."
            if let night { reason += " \(night) is your quietest night on the QR menu\(dealDays.isEmpty ? "" : " without a deal")." }
            special = DailyReportSpecial(title: title, reason: reason, dish: dish, image: image(for: dish))
        }

        // Today.
        var todayHours: String?
        if let hoursData = inputs.hours {
            if let open = BusinessHoursCalculator.hours(on: today, data: hoursData) {
                todayHours = "Open \(BusinessHoursCalculator.display(open.open)) to \(BusinessHoursCalculator.display(open.close))"
                    + (open.kitchenClose.map { ", kitchen until \(BusinessHoursCalculator.display($0))" } ?? "")
            } else {
                todayHours = "Closed today"
            }
        }
        let todayKey = FeedbackStore.dayKey(today)
        let todayWeekday = cal.component(.weekday, from: today)
        let todayDeals = inputs.specials
            .filter { $0.active && ($0.date == todayKey || ($0.date == nil && $0.weekday == todayWeekday)) }
            .map { "\($0.title): \($0.deal)" }

        var notes: [String] = []
        if tickets.isEmpty {
            notes.append("No sales were imported for this day.")
        }
        if qrDay.isEmpty {
            notes.append("No QR visits were recorded.")
        }

        let data = DailyReportData(
            day: day.key, weekday: weekday, dayLabel: dayLabel, generatedAt: iso.string(from: now),
            glance: glance, qrByHour: qrByHour, ticketsByHour: ticketsByHour, peakHourLabel: peakHourLabel,
            ahead: aheadDays, largeParties: largeParties,
            topViewed: Array(topViewed), topOrdered: Array(topOrdered), rising: Array(risingDishes), stockUp: Array(stockUp),
            rotation: Array(rotation.prefix(6)), noPhotoViewed: Array(noPhotoViewed),
            emptySearches: Array(emptySearches), quietTables: quietTables, mood: mood, special: special,
            todayHours: todayHours, todayDeals: todayDeals, notes: notes, slides: []
        )
        var result = data
        result.slides = DailyReportNarration.slides(for: data, rotationTotal: rotation.count, qrAverage: qrAverage, qrLastWeek: qrLastWeek.count, net: net, netLastWeek: netLastWeek)
        return result
    }
}

/// The spoken script, one plain paragraph per slide. Slides with nothing to
/// show are left out, except the opening and closing ones.
enum DailyReportNarration {
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + ", and " + names.last!
        }
    }

    static func slides(for d: DailyReportData, rotationTotal: Int, qrAverage: Double, qrLastWeek: Int, net: Double, netLastWeek: Double) -> [DailyReportSlide] {
        var slides: [DailyReportSlide] = []
        let qr = Int(d.glance.first?.value ?? "0") ?? 0
        let short = String(d.weekday.prefix(3))

        var opening = "Aloha! Here's your Ohana report for \(d.dayLabel). "
        if qr == 0 {
            opening += "No QR menu visits were recorded. "
        } else {
            opening += "\(qr) table\(qr == 1 ? "" : "s") scanned the QR menu"
            if qrLastWeek > 0 {
                let change = Double(qr - qrLastWeek) / Double(qrLastWeek) * 100
                if abs(change) < 0.5 {
                    opening += ", the same as last \(d.weekday). "
                } else {
                    opening += String(format: ", %@ %.0f percent on last %@. ", change > 0 ? "up" : "down", abs(change), d.weekday)
                }
            } else {
                opening += ". "
            }
            opening += String(format: "Your daily average this past week was %.0f. ", qrAverage)
        }
        if net > 0 {
            opening += "Net sales were \(DailyReportBuilder.money(net))"
            if netLastWeek > 0 { opening += ", against \(DailyReportBuilder.money(netLastWeek)) last \(d.weekday)" }
            opening += ". "
        } else {
            opening += "No sales were imported from Heartland for this day, so the sales slides are waiting on data. "
        }
        slides.append(DailyReportSlide(kind: "glance", title: "\(short) at a glance", narration: opening))

        let busy = (d.ticketsByHour.isEmpty ? d.qrByHour : d.ticketsByHour).filter { $0.count > 0 }
        if let peak = d.peakHourLabel, !busy.isEmpty {
            let topHours = busy.sorted { $0.count == $1.count ? $0.hour < $1.hour : $0.count > $1.count }.prefix(3).sorted { $0.hour < $1.hour }.map(\.label)
            var text = "The busiest hour was \(peak). "
            if topHours.count > 1 { text += "Most of the action was at \(DailyReportNarration.list(topHours)). " }
            text += d.ticketsByHour.isEmpty ? "That's from QR scans. Once tickets are imported, this chart will use orders. " : "That's from tickets opened. "
            slides.append(DailyReportSlide(kind: "hours", title: "When it was busy", narration: text))
        }

        if !d.topViewed.isEmpty || !d.topOrdered.isEmpty {
            var text = ""
            if !d.topOrdered.isEmpty {
                text += "Top sellers: \(list(d.topOrdered.prefix(3).map { "\($0.name), \(DailyReportBuilder.number($0.count))" })). "
            }
            if !d.topViewed.isEmpty {
                text += "On the QR menu, guests opened \(list(d.topViewed.prefix(3).map(\.name))) the most. "
            }
            if !d.rising.isEmpty {
                text += "On the rise: \(list(d.rising.map(\.name))), well above its usual day. "
            }
            slides.append(DailyReportSlide(kind: "dishes", title: "What people wanted", narration: text))
        }

        if !d.stockUp.isEmpty {
            let top = d.stockUp.prefix(3).map { "\($0.name), about \(DailyReportBuilder.number(($0.count / 7).rounded())) a day" }
            slides.append(DailyReportSlide(kind: "stock", title: "Stock up on", narration: "Over the last seven days your fastest movers were \(list(top)). Check you have enough on hand for the weekend. "))
        }

        if !d.rotation.isEmpty || !d.noPhotoViewed.isEmpty {
            var text = ""
            if !d.rotation.isEmpty {
                text += "\(rotationTotal) dish\(rotationTotal == 1 ? "" : "es") weren't opened or ordered in two weeks, including \(list(Array(d.rotation.prefix(3)))). They could rotate out, or try a new photo or name first. "
            }
            if !d.noPhotoViewed.isEmpty {
                text += "\(list(d.noPhotoViewed)) \(d.noPhotoViewed.count == 1 ? "gets" : "get") looked at with no photo. A photo usually means more orders. "
            }
            slides.append(DailyReportSlide(kind: "rotation", title: "Rotation check", narration: text))
        }

        if !d.emptySearches.isEmpty || !d.quietTables.isEmpty {
            var text = ""
            if !d.emptySearches.isEmpty {
                text += "This week guests searched the menu for \(list(d.emptySearches.prefix(3).map { "\($0.label)" })) and found nothing. "
            }
            if !d.quietTables.isEmpty {
                text += "\(d.quietTables.count) tables had no scans all week. Check their QR cards are still there. "
            }
            slides.append(DailyReportSlide(kind: "missed", title: "Missed chances", narration: text))
        }

        if d.mood.feedbackCount > 0 || d.mood.reviewPromptShown > 0 || d.mood.help != nil {
            var text = ""
            if d.mood.feedbackCount > 0 {
                text += "\(d.mood.feedbackCount) guest\(d.mood.feedbackCount == 1 ? "" : "s") left feedback"
                if let rating = d.mood.averageRating { text += String(format: ", averaging %.1f stars", rating) }
                text += ". "
            }
            if d.mood.reviewPromptShown > 0 {
                text += "The Google review card showed \(d.mood.reviewPromptShown) time\(d.mood.reviewPromptShown == 1 ? "" : "s") this week, and \(d.mood.reviewPromptTapped) tapped through. "
            }
            if let help = d.mood.help {
                if help.requests > 0 {
                    text += "Guests asked for help from their table \(help.requests) time\(help.requests == 1 ? "" : "s")"
                    if let top = help.byKind.first { text += ", most often \(top.label.lowercased())" }
                    text += ". "
                    if let median = help.medianMinutes {
                        let minutes = max(1, Int(median.rounded()))
                        text += "Someone tapped Done in about \(minutes) minute\(minutes == 1 ? "" : "s"). "
                    }
                    if help.unanswered > 0 {
                        text += "\(help.unanswered) went unanswered for half an hour. "
                    }
                }
                if help.unhappyAlerts > 0 {
                    text += "\(help.unhappyAlerts) unhappy guest\(help.unhappyAlerts == 1 ? "" : "s") at a table set off a heads-up, and \(help.unhappyHandled) got a visit. "
                }
            }
            slides.append(DailyReportSlide(kind: "mood", title: "How guests felt", narration: text))
        }

        if let special = d.special {
            slides.append(DailyReportSlide(kind: "special", title: "Try this special", narration: "Here's an idea: a \(special.title). \(special.reason) "))
        }

        var next = ""
        if let hours = d.todayHours { next += "\(hours). " }
        if !d.todayDeals.isEmpty { next += "Today's deals: \(list(d.todayDeals.map { $0.components(separatedBy: ":").first ?? $0 })). " }
        let bookings = d.ahead.first
        if let bookings, bookings.parties > 0 {
            next += "\(bookings.parties) reservation\(bookings.parties == 1 ? "" : "s") on the book today, \(bookings.covers) guests. "
        }
        if !d.largeParties.isEmpty {
            next += "Large parties: \(list(d.largeParties.map { "\($0.size) at \($0.when.lowercased())" })). Plan staff for those. "
        }
        if !next.isEmpty {
            slides.append(DailyReportSlide(kind: "ahead", title: "Next 24 hours", narration: next))
        }

        slides.append(DailyReportSlide(kind: "outro", title: "Mahalo!", narration: "That's the report. The numbers are written out under the video. Have a great shift, a hui hou! "))
        return slides
    }
}
