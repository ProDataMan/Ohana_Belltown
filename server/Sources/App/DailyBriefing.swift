import Vapor

/// Management-only aggregate report. No guest identifiers leave this endpoint.
enum DailyBriefing {
    struct Metric: Content {
        var label: String
        var value: String
        var detail: String
        var href: String
    }
    struct Report: Content {
        var generatedAt: String
        var period: String
        var observations: [String]
        var metrics: [Metric]
    }
    static func trend(current: Int, previous: Int) -> String {
        guard previous > 0 else { return "Previous period has no recorded visits" }
        let change = (Double(current) - Double(previous)) / Double(previous) * 100
        return String(format: "%+.0f%% vs prior 7 days", change)
    }
    static func render(now: Date) throws -> Report {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = FeedbackStore.pacific
        let today = calendar.startOfDay(for: now)
        let week = calendar.date(byAdding: .day, value: -7, to: today)!
        let prior = calendar.date(byAdding: .day, value: -14, to: today)!
        let month = calendar.dateInterval(of: .month, for: now)!.start
        let weekStart = calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: today) + 5) % 7), to: today)!
        let dayKey = FeedbackStore.dayKey(today)
        let site = try AnalyticsStore.shared.summary(days: 15)
        let recent = site.days.filter { $0.date >= FeedbackStore.dayKey(week) && $0.date < dayKey }
        let earlier = site.days.filter { $0.date >= FeedbackStore.dayKey(prior) && $0.date < FeedbackStore.dayKey(week) }
        let visits = recent.reduce(0) { $0 + $1.sourceCounts.values.reduce(0,+) }
        let previous = earlier.reduce(0) { $0 + $1.sourceCounts.values.reduce(0,+) }
        let comparison = trend(current: visits, previous: previous)
        var metrics: [Metric] = []
        var observations: [String] = []
        func add(_ label: String, _ value: String, _ detail: String, _ href: String) {
            metrics.append(Metric(label: label, value: value, detail: detail, href: href))
        }
        add("Website visits", String(visits), comparison, "/analytics.html")
        observations.append("Website recorded \(visits) visits over the last seven complete days. \(comparison).")
        let qr = QRVisitStore.shared.visits(from: week, to: today)
        let tickets = PosOrderStore.shared.orders(from: week, to: today)
        let insights = QRInsightsBuilder.build(visits: qr, from: week, to: today, menu: try? MenuStore.shared.get(), orders: tickets)
        add("QR visits", String(insights.totalVisits), "\(insights.returning.returningDevices) returning devices", "/qr-insights.html")
        add("Happy Hour QR visits", String(insights.happyHour.visitsDuringHappyHour), "Recorded during the QR report’s Happy Hour window", "/qr-insights.html")
        if let item = insights.items.max(by: { $0.visits < $1.visits }), item.visits > 0 {
            add("Most viewed dish", item.itemName, "\(item.visits) QR visits opened details", "/qr-insights.html")
            observations.append("\(item.itemName) attracted the most QR menu interest.")
        }
        if let item = insights.items.max(by: { $0.timesOrdered < $1.timesOrdered }), item.timesOrdered > 0 {
            add("Most ordered dish", item.itemName, "\(item.timesOrdered) imported tickets", "/pos-orders.html")
        }
        let priorTickets = PosOrderStore.shared.orders(from: prior, to: week)
        let recentAmounts = tickets.compactMap(\.netSales)
        let priorAmounts = priorTickets.compactMap(\.netSales)
        if !recentAmounts.isEmpty && !priorAmounts.isEmpty {
            let current = recentAmounts.reduce(0,+), previousSales = priorAmounts.reduce(0,+)
            let detail = previousSales > 0 ? String(format: "%+.0f%% vs prior 7 days; import coverage may differ", (current-previousSales)/previousSales*100) : "Prior imported net sales not positive"
            add("7-day imported sales", String(format: "$%.2f",current), detail, "/pos-orders.html")
        }
        let sync = PosOrderStore.shared.lastSync()
        for (label, start) in [("Today", today), ("Week to date", weekStart), ("Month to date", month)] {
            let orders = PosOrderStore.shared.orders(from: start, to: now)
            let amounts = orders.compactMap(\.netSales)
            let value = amounts.isEmpty ? "Unavailable" : String(format: "$%.2f", amounts.reduce(0,+))
            add("\(label) imported sales", value, "\(amounts.count) of \(orders.count) tickets with net sales; coverage not guaranteed", "/pos-orders.html")
        }
        if let sync {
            observations.append("Last POS import: \(sync.at). \(sync.error == nil ? "Imported sales may be incomplete." : "The latest import reported an error.")")
        } else { observations.append("No POS import status is available. Check POS Orders before relying on sales figures.") }
        let waits = try WaitlistStore.shared.history(days: 8, now: now).compactMap { entry -> Double? in
            guard entry.status == "seated", let joined = PosMatching.date(entry.createdAt), joined >= week, joined < today,
                  let seated = entry.seatedAt.flatMap(PosMatching.date) else { return nil }
            let minutes = seated.timeIntervalSince(joined) / 60
            return minutes >= 0 && minutes < 240 ? minutes : nil
        }
        add("Average recorded wait", waits.isEmpty ? "Unavailable" : String(format: "%.0f min", waits.reduce(0,+)/Double(waits.count)), "\(waits.count) seated parties", "/waitlist-admin.html")
        let loyalty = try LoyaltyStore.shared.allCustomers()
        let newMembers = loyalty.filter { (PosMatching.date($0.createdAt) ?? .distantPast) >= week && (PosMatching.date($0.createdAt) ?? .distantFuture) < today }.count
        add("New loyalty cards", String(newMembers), "Last 7 complete days", "/loyalty-admin.html")
        add("Loyalty redemptions", String(loyalty.reduce(0) { $0 + $1.totalRedeemed }), "Lifetime total on retained cards", "/loyalty-admin.html")
        let bookings = try EntertainmentStore.shared.upcoming(from: dayKey)
        if let next = bookings.first {
            add("Next entertainment", next.performerName, next.date, "/entertainment-admin.html")
            observations.append("Next recorded entertainment booking: \(next.performerName), \(next.date).")
        } else { observations.append("No upcoming entertainment booking is recorded.") }
        add("Current loyalty punches", String(loyalty.reduce(0) { $0 + $1.punches }), "Outstanding punches on retained cards, not punches earned this week", "/loyalty-admin.html")
        let campaigns = recent.reduce(into: [String:Int]()) { totals, day in
            for (key,value) in day.campaignCounts { totals[key,default:0] += value }
        }
        if let campaign = campaigns.max(by: { $0.value < $1.value }), campaign.value > 0 {
            add("Top tracked campaign", campaign.key, "\(campaign.value) visits", "/analytics.html")
        }
        let sources = recent.reduce(into: [String:Int]()) { totals, day in
            for (key,value) in day.sourceCounts { totals[key,default:0] += value }
        }
        if let source = sources.max(by: { $0.value < $1.value }), source.value > 0 {
            add("Top traffic source", source.key, "\(source.value) visits", "/analytics.html")
        }
        return Report(generatedAt: ISO8601DateFormatter().string(from: now), period: "\(FeedbackStore.dayKey(week)) through \(FeedbackStore.dayKey(today.addingTimeInterval(-1))) (Pacific)", observations: observations, metrics: metrics)
    }
}
