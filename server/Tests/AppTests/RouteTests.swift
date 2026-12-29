import XCTVapor
import Crypto
@testable import App

final class RouteTests: XCTestCase {
    var app: Application!
    var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        app = try await Application.make(.testing)
        try configure(app)
        // Real browsers always send a User-Agent; requests without one are
        // treated as bots and left out of analytics. Give test requests a
        // phone's unless a test sets its own (the bot tests do).
        app.middleware.use(DefaultUserAgentMiddleware(), at: .beginning)

        // Point every store at an isolated temp directory so tests don't touch
        // real data or interfere with each other.
        FileSessionsStore.shared.configure(dataDirectory: tempDir.path)
        MenuStore.shared.configure(dataDirectory: tempDir.path, resourcesDirectory: app.directory.resourcesDirectory)
        Uploads.configure(dataDirectory: tempDir.path)
        UploadMetadataStore.shared.configure(dataDirectory: tempDir.path)
        EventsStore.shared.configure(dataDirectory: tempDir.path)
        LoyaltyStore.shared.configure(dataDirectory: tempDir.path)
        UserStore.shared.configure(dataDirectory: tempDir.path)
        CustomerUserStore.shared.configure(dataDirectory: tempDir.path)
        AnalyticsStore.shared.configure(dataDirectory: tempDir.path)
        WaitlistStore.shared.configure(dataDirectory: tempDir.path)
        ReservationStore.shared.configure(dataDirectory: tempDir.path)
        BusinessHoursStore.shared.configure(dataDirectory: tempDir.path)
        TableOrdersStore.shared.configure(dataDirectory: tempDir.path)
        StaffingStore.shared.configure(dataDirectory: tempDir.path)
        OrderSystemStore.shared.configure(dataDirectory: tempDir.path)
        FeedbackStore.shared.configure(dataDirectory: tempDir.path)
        ServiceRequestStore.shared.configure(dataDirectory: tempDir.path)
        StaffRewardsStore.shared.configure(dataDirectory: tempDir.path)
        CompetitorPricingStore.shared.configure(dataDirectory: tempDir.path)
        CompetitorPhotoReviewStore.shared.configure(dataDirectory: tempDir.path)
        SwagStore.shared.configure(dataDirectory: tempDir.path)
        SwagOrdersStore.shared.configure(dataDirectory: tempDir.path)
        GiftCardOrdersStore.shared.configure(dataDirectory: tempDir.path)
        EntertainmentStore.shared.configure(dataDirectory: tempDir.path)
        MenuItemEngagementStore.shared.configure(dataDirectory: tempDir.path)
        QRVisitStore.shared.configure(dataDirectory: tempDir.path)
        PosOrderStore.shared.configure(dataDirectory: tempDir.path)
        BusinessHoursStore.shared.configure(dataDirectory: tempDir.path)
        DailySpecialsStore.shared.configure(dataDirectory: tempDir.path)
        InstagramPostsStore.shared.configure(dataDirectory: tempDir.path)
        DailyReportStore.shared.configure(dataDirectory: tempDir.path)
    }

    override func tearDown() async throws {
        try await app.asyncShutdown()
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testQuickUploadMutationsAndBulkConflictProtection() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "uploader", password: "password123", role: "employee")
        let selection = ByteBuffer(string: #"{"name":"Nearby","placeId":"p1"}"#)
        for path in ["api/competitor-pricing/restaurants/select", "api/competitor-pricing/restaurants/missing/photos"] {
            try app.test(.POST, path, headers: ["Content-Type": "application/json"], body: selection) { XCTAssertEqual($0.status, .unauthorized) }
            try app.test(.POST, path, headers: ["Content-Type": "application/json", "Cookie": employee], body: selection) { XCTAssertEqual($0.status, .forbidden) }
        }
        let headers: HTTPHeaders = ["Content-Type": "application/json", "Cookie": admin]
        var id = ""
        try app.test(.POST, "api/competitor-pricing/restaurants/select", headers: headers, body: selection) { res in
            XCTAssertEqual(res.status, .ok)
            id = try res.content.decode(CompetitorRestaurant.self).id
        }
        var revision = ""
        var oldBody = ByteBuffer()
        try app.test(.GET, "api/competitor-pricing/restaurants", headers: headers) { res in
            revision = try XCTUnwrap(res.headers.first(name: "ETag"))
            oldBody = res.body
        }
        try app.test(.POST, "api/competitor-pricing/restaurants/\(id)/photos", headers: headers, body: ByteBuffer(string: #"{"url":"/uploads/new.jpg"}"#)) {
            XCTAssertEqual($0.status, .ok)
        }
        try app.test(.POST, "api/competitor-pricing/restaurants/\(id)/photos", headers: headers, body: ByteBuffer(string: #"{"url":"/uploads/../bad.jpg"}"#)) {
            XCTAssertEqual($0.status, .badRequest)
        }
        try app.test(.POST, "api/competitor-pricing/restaurants/missing/photos", headers: headers, body: ByteBuffer(string: #"{"url":"/uploads/new.jpg"}"#)) {
            XCTAssertEqual($0.status, .notFound)
        }
        try app.test(.PUT, "api/competitor-pricing/restaurants", headers: headers, body: oldBody) { XCTAssertEqual($0.status, .preconditionRequired) }
        var staleHeaders = headers
        staleHeaders.add(name: "If-Match", value: revision)
        try app.test(.PUT, "api/competitor-pricing/restaurants", headers: staleHeaders, body: oldBody) { XCTAssertEqual($0.status, .conflict) }
        XCTAssertEqual(try CompetitorPricingStore.shared.restaurants()[0].menuPhotoUrls, ["/uploads/new.jpg"])
    }

    func testQRVisitEventsAreRecordedValidatedAndAdminOnly() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "visits", password: "password123", role: "employee")
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        let visit = "visit-0001-abcd"
        let device = "device-0001-abcd"
        for body in [
            #"{"visitId":"\#(visit)","deviceId":"\#(device)","table":"12","type":"start","source":"table","page":"/menu"}"#,
            #"{"visitId":"\#(visit)","deviceId":"\#(device)","table":"12","type":"page","page":"/menu"}"#,
            #"{"visitId":"\#(visit)","deviceId":"\#(device)","table":"12","type":"details","page":"/menu","itemName":"Spam Musubi"}"#,
            #"{"visitId":"\#(visit)","deviceId":"\#(device)","table":"12","type":"details","page":"/menu","itemName":"Spam Musubi"}"#,
            // Rejected: unknown type, bad id, page that isn't a path.
            #"{"visitId":"\#(visit)","deviceId":"\#(device)","table":"12","type":"hack"}"#,
            #"{"visitId":"x","deviceId":"\#(device)","type":"page","page":"/menu"}"#,
        ] {
            try app.test(.POST, "api/analytics/qr-visit-event", headers: json, body: ByteBuffer(string: body)) {
                XCTAssertEqual($0.status, .ok)
            }
        }

        try app.test(.GET, "api/analytics/qr-visits") { XCTAssertEqual($0.status, .unauthorized) }
        try app.test(.GET, "api/analytics/qr-visits", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden) }
        try app.test(.GET, "api/analytics/qr-visits?date=nope", headers: ["Cookie": admin]) { XCTAssertEqual($0.status, .badRequest) }
        try app.test(.GET, "api/analytics/qr-visits", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .ok)
            let visits = try res.content.decode([QRVisitSummary].self)
            XCTAssertEqual(visits.count, 1)
            XCTAssertEqual(visits.first?.table, "12")
            XCTAssertEqual(visits.first?.source, "table")
            XCTAssertEqual(visits.first?.pageViews, 1)
            XCTAssertEqual(visits.first?.detailViews.first?.itemName, "Spam Musubi")
            XCTAssertEqual(visits.first?.detailViews.first?.count, 2)
            XCTAssertEqual(visits.first?.timeline.count, 4)
        }
        try app.test(.GET, "api/analytics/qr-insights") { XCTAssertEqual($0.status, .unauthorized) }
        try app.test(.GET, "api/analytics/qr-insights", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden) }
        try app.test(.GET, "api/analytics/qr-insights?days=7", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .ok)
            let insights = try res.content.decode(QRInsights.self)
            XCTAssertEqual(insights.totalVisits, 1)
            XCTAssertEqual(insights.items.first?.itemName, "Spam Musubi")
        }
        try app.test(.GET, "api/analytics/qr-visits?table=7", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(try res.content.decode([QRVisitSummary].self).count, 0)
        }
        try app.test(.GET, "api/analytics/qr-visits.csv", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.headers.contentType?.subType, "csv")
            let lines = res.body.string.split(separator: "\n")
            XCTAssertEqual(lines.count, 5)
            XCTAssertTrue(lines[3].contains(#""details","/menu","Spam Musubi""#))
        }
    }

    func testPosEndpointsAreAdminOnlyAndCSVImportFeedsVisitMatching() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "pos", password: "password123", role: "employee")
        for (method, path) in [(HTTPMethod.GET, "api/pos/status"), (.POST, "api/pos/sync"), (.POST, "api/pos/import-csv"), (.GET, "api/pos/orders")] {
            try app.test(method, path) { XCTAssertEqual($0.status, .unauthorized, path) }
            try app.test(method, path, headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden, path) }
        }
        try app.test(.GET, "api/pos/status", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(try res.content.decode(PosStatusResponse.self).apiConfigured, false)
        }
        // Without HEARTLAND_API_KEY, a manual sync fails with a clear reason.
        try app.test(.POST, "api/pos/sync", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .badGateway)
            XCTAssertTrue(res.body.string.contains("HEARTLAND_API_KEY"))
        }

        // A QR visit at table 30 now, and a ticket at table 30 opened now.
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        for body in [
            #"{"visitId":"visit-pos-0001","deviceId":"device-pos-0001","table":"30","type":"start","source":"table","page":"/menu"}"#,
            #"{"visitId":"visit-pos-0001","deviceId":"device-pos-0001","table":"30","type":"details","page":"/menu","itemName":"Spam Musubi"}"#,
        ] {
            try app.test(.POST, "api/analytics/qr-visit-event", headers: json, body: ByteBuffer(string: body)) { XCTAssertEqual($0.status, .ok) }
        }
        let now = ISO8601DateFormatter().string(from: Date())
        let csv = "Ticket,Table,Opened,Item,Qty,Net Sales,Guests\n77,30,\(now),Spam Musubi,2,10.00,2\n"
        try app.test(.POST, "api/pos/import-csv", headers: ["Cookie": admin, "Content-Type": "text/csv"], body: ByteBuffer(string: csv)) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(try res.content.decode(PosCSVImport.Result.self).orders, 1)
        }
        try app.test(.POST, "api/pos/import-csv", headers: ["Cookie": admin, "Content-Type": "text/csv"], body: ByteBuffer(string: "a,b\n1,2\n")) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
        try app.test(.GET, "api/analytics/qr-visits", headers: ["Cookie": admin]) { res in
            let visits = try res.content.decode([QRVisitSummary].self)
            XCTAssertEqual(visits.first?.posOrders.first?.ticketNumber, "77")
        }
        try app.test(.GET, "api/pos/orders", headers: ["Cookie": admin]) { res in
            let rows = try res.content.decode([PosOrderRow].self)
            XCTAssertEqual(rows.first?.qrVisits, 1)
            XCTAssertEqual(rows.first?.onFloorMap, true)
        }
        try app.test(.GET, "api/analytics/qr-insights?days=7", headers: ["Cookie": admin]) { res in
            let insights = try res.content.decode(QRInsights.self)
            XCTAssertEqual(insights.pos?.tableOrdersWithQRVisit, 1)
            XCTAssertEqual(insights.items.first { $0.itemName == "Spam Musubi" }?.visitsThatOrdered, 1)
        }
    }

    func testItemEditorSetsKeepsAndClearsTheScanPitch() throws {
        let (admin, _) = try makeAdminAndSecondAccount(username: "pitch", password: "password123", role: "employee")
        try MenuStore.shared.save(Menu(restaurant: "Ohana", lastUpdated: "now", categories: [
            MenuCategory(section: "menu", name: "Entrees", note: nil, items: [MenuItem(id: "katsu", name: "Chicken Katsu")]),
        ]))
        let headers: HTTPHeaders = ["Cookie": admin, "Content-Type": "application/json"]
        func patch(_ extra: String) throws -> MenuItem {
            var item: MenuItem?
            let body = #"{"name":"Chicken Katsu","images":[],"tags":[],"featured":false,"available":true,"happyHour":false"# + extra + "}"
            try app.test(.PATCH, "api/menu/items/katsu", headers: headers, body: ByteBuffer(string: body)) { res in
                XCTAssertEqual(res.status, .ok)
                item = try res.content.decode(MenuItem.self)
            }
            return try XCTUnwrap(item)
        }
        XCTAssertEqual(try patch(#","scanPitch":"Broke da mouth!""#).scanPitch, "Broke da mouth!")
        XCTAssertEqual(try patch("").scanPitch, "Broke da mouth!", "an editor that doesn't send it leaves it alone")
        XCTAssertNil(try patch(#","scanPitch":"""#).scanPitch)

        // Popup events are accepted on QR visits.
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        for type in ["feature-shown", "feature-tap"] {
            let body = #"{"visitId":"visit-pitch-01","deviceId":"device-pitch-01","table":"30","type":"\#(type)","page":"/menu","itemName":"Chicken Katsu"}"#
            try app.test(.POST, "api/analytics/qr-visit-event", headers: json, body: ByteBuffer(string: body)) { XCTAssertEqual($0.status, .ok) }
        }
        try app.test(.GET, "api/analytics/qr-visits", headers: ["Cookie": admin]) { res in
            let visit = try res.content.decode([QRVisitSummary].self).first
            XCTAssertEqual(visit?.featureShown, ["Chicken Katsu"])
            XCTAssertEqual(visit?.featureTapped, ["Chicken Katsu"])
        }
    }

    func testAnonymousGuestsDontGetASessionFromAnalyticsOrSessionChecks() throws {
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        let calls: [(HTTPMethod, String, String?)] = [
            (.GET, "api/session", nil),
            (.POST, "api/analytics/qr-visit-event", #"{"visitId":"visit-nosess-1","deviceId":"device-nosess-1","table":"30","type":"start","source":"table","page":"/menu"}"#),
            (.POST, "api/analytics/menu-item-engagement", #"{"itemName":"Poke","clickType":"details","deviceId":"device-nosess-1"}"#),
            (.POST, "api/analytics/pageview", #"{"path":"/menu"}"#),
        ]
        for (method, path, body) in calls {
            try app.test(method, path, headers: json, body: body.map { ByteBuffer(string: $0) }) { res in
                XCTAssertEqual(res.status, .ok, path)
                XCTAssertNil(res.headers.setCookie?["vapor-session"], "\(path) created a session for an anonymous guest")
            }
        }
    }

    func testHoursArePublicButOnlyAdminsCanEditThem() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "hrs", password: "password123", role: "employee")
        try app.test(.GET, "api/hours") { res in
            XCTAssertEqual(res.status, .ok)
            let hours = try res.content.decode(BusinessHoursPublic.self)
            XCTAssertEqual(hours.week.map(\.label), ["Mon–Thu", "Fri–Sun"])
            XCTAssertEqual(hours.happyHourSummary, "Mon–Thu 4:30–6pm · Fri 3–6pm")
        }
        try app.test(.GET, "api/hours/edit", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden) }
        var data = BusinessHoursData.initial
        data.seasonLabel = "Winter hours"
        data.exceptions = [HoursException(date: "2099-12-25", closed: true, note: "Christmas")]
        let body = try JSONEncoder().encode(data)
        try app.test(.PUT, "api/hours", headers: ["Cookie": employee, "Content-Type": "application/json"], body: ByteBuffer(data: body)) {
            XCTAssertEqual($0.status, .forbidden)
        }
        try app.test(.PUT, "api/hours", headers: ["Cookie": admin, "Content-Type": "application/json"], body: ByteBuffer(data: body)) {
            XCTAssertEqual($0.status, .ok)
        }
        var bad = data
        bad.week[0].close = "1am"
        try app.test(.PUT, "api/hours", headers: ["Cookie": admin, "Content-Type": "application/json"], body: ByteBuffer(data: try JSONEncoder().encode(bad))) {
            XCTAssertEqual($0.status, .badRequest)
        }
        try app.test(.GET, "api/hours") { res in
            XCTAssertEqual(try res.content.decode(BusinessHoursPublic.self).seasonLabel, "Winter hours")
        }
    }

    func testDailySpecialsArePublicAndEditableByAdmins() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "deals", password: "password123", role: "employee")
        try app.test(.GET, "api/daily-specials") { res in
            XCTAssertEqual(res.status, .ok)
            let deals = try res.content.decode(DailySpecialsPublic.self)
            XCTAssertEqual(deals.week.map(\.title), ["Musubi Monday", "Taco Tuesday"])
        }
        var data = DailySpecialsData.initial
        data.specials.append(DailySpecial(id: "", weekday: 4, title: "Wing Wednesday", deal: "$1 wings", details: nil, itemNames: ["Spicy Teriyaki Wings"], active: true))
        let headers = { (cookie: String) -> HTTPHeaders in ["Cookie": cookie, "Content-Type": "application/json"] }
        try app.test(.PUT, "api/daily-specials", headers: headers(employee), body: ByteBuffer(data: try JSONEncoder().encode(data))) {
            XCTAssertEqual($0.status, .forbidden)
        }
        try app.test(.PUT, "api/daily-specials", headers: headers(admin), body: ByteBuffer(data: try JSONEncoder().encode(data))) { res in
            XCTAssertEqual(res.status, .ok)
            let saved = try res.content.decode(DailySpecialsData.self)
            XCTAssertFalse(saved.specials[2].id.isEmpty, "a new special gets an id")
        }
        var bad = data
        bad.specials[0].deal = "  "
        try app.test(.PUT, "api/daily-specials", headers: headers(admin), body: ByteBuffer(data: try JSONEncoder().encode(bad))) {
            XCTAssertEqual($0.status, .badRequest)
        }
        try app.test(.GET, "api/daily-specials/edit", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden) }
    }

    func testOneFeedbackSubmissionCanBeMarkedRead() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "fb", password: "password123", role: "employee")
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        var ids: [String] = []
        for message in ["The poke was amazing", "Website menu was slow"] {
            try app.test(.POST, "api/feedback", headers: json, body: ByteBuffer(string: #"{"category":"food","rating":5,"message":"\#(message)","page":"/menu"}"#)) { res in
                ids.append(try res.content.decode(FeedbackReceipt.self).id)
            }
        }
        try app.test(.POST, "api/feedback/\(ids[0])/acknowledge", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden) }
        try app.test(.POST, "api/feedback/nope/acknowledge", headers: ["Cookie": admin]) { XCTAssertEqual($0.status, .notFound) }
        try app.test(.POST, "api/feedback/\(ids[0])/acknowledge", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(try res.content.decode(FeedbackEntry.self).acknowledged, true)
        }
        try app.test(.GET, "api/feedback/unacknowledged-count", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(try res.content.decode(FeedbackUnacknowledgedCount.self).count, 1)
        }
    }

    func testSessionEndpointAnswersForGuestsStaffAndCustomers() throws {
        try app.test(.GET, "api/session") { res in
            XCTAssertEqual(res.status, .ok)
            let session = try res.content.decode(SessionStatus.self)
            XCTAssertNil(session.staff)
            XCTAssertNil(session.customer)
        }
        let (admin, _) = try makeAdminAndSecondAccount(username: "sess", password: "password123", role: "employee")
        try app.test(.GET, "api/session", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(try res.content.decode(SessionStatus.self).staff?.role, .admin)
        }
    }

    func testStaffAndBotsAreLeftOutOfAnalytics() throws {
        let (admin, _) = try makeAdminAndSecondAccount(username: "botcheck", password: "password123", role: "employee")
        // Loading a page no longer counts it by itself — the page's script
        // reports the view — but requests from bots are still tallied.
        try app.test(.GET, "about") { XCTAssertEqual($0.status, .ok) }
        try app.test(.GET, "about", headers: ["User-Agent": "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"]) { _ in }
        try app.test(.GET, "about", headers: ["User-Agent": "facebookexternalhit/1.1"]) { _ in }

        let json: HTTPHeaders = ["Content-Type": "application/json"]
        let view = ByteBuffer(string: #"{"path":"/about"}"#)
        try app.test(.POST, "api/analytics/pageview", headers: json, body: view) { XCTAssertEqual($0.status, .ok) }
        var bot = json
        bot.replaceOrAdd(name: .userAgent, value: "Mozilla/5.0 HeadlessChrome/152.0")
        try app.test(.POST, "api/analytics/pageview", headers: bot, body: view) { _ in }
        var staff = json
        staff.add(name: .cookie, value: admin)
        try app.test(.POST, "api/analytics/pageview", headers: staff, body: view) { _ in }
        var notCounted = json
        notCounted.add(name: .cookie, value: "ohana_no_track=1")
        try app.test(.POST, "api/analytics/pageview", headers: notCounted, body: view) { _ in }
        try app.test(.POST, "api/analytics/pageview", headers: json, body: ByteBuffer(string: #"{"path":"https://evil.example"}"#)) { _ in }

        try app.test(.GET, "scan?table=30", headers: ["Cookie": admin]) { XCTAssertEqual($0.status, .seeOther) }
        try app.test(.GET, "scan?table=28", headers: ["Cookie": "ohana_no_track=1"]) { XCTAssertEqual($0.status, .seeOther) }
        AnalyticsStore.shared.flush()
        let summary = try AnalyticsStore.shared.summary(days: 1)
        XCTAssertEqual(summary.topPages.first { $0.path == "/about" }?.count, 1)
        XCTAssertEqual(summary.botViews, 2)
        XCTAssertTrue(summary.qrScans.isEmpty, "staff, or a device marked don't-count, testing a card isn't a scan")
    }

    func testVisitSourcesActionsAndUniqueVisitors() throws {
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        for body in [
            #"{"source":"google-maps","landing":"/menu","deviceId":"device-aaaa-0001"}"#,
            #"{"source":"google-maps","landing":"/","deviceId":"device-aaaa-0001"}"#,
            #"{"source":"flyer","landing":"/specials","campaign":"fall-specials","deviceId":"device-bbbb-0002"}"#,
            // Rejected: label with spaces, landing that isn't a path.
            #"{"source":"bad source","landing":"/"}"#,
            #"{"source":"direct","landing":"https://evil.example"}"#,
        ] {
            try app.test(.POST, "api/analytics/visit", headers: json, body: ByteBuffer(string: body)) { XCTAssertEqual($0.status, .ok) }
        }
        for body in [
            #"{"action":"order-online","page":"/menu","source":"google-maps"}"#,
            #"{"action":"call","page":"/contact","source":"flyer"}"#,
            #"{"action":"social:instagram","page":"/","source":"direct"}"#,
            #"{"action":"steal-cookies","page":"/","source":"direct"}"#,
        ] {
            try app.test(.POST, "api/analytics/action", headers: json, body: ByteBuffer(string: body)) { XCTAssertEqual($0.status, .ok) }
        }
        AnalyticsStore.shared.flush()
        let summary = try AnalyticsStore.shared.summary(days: 1)
        XCTAssertEqual(summary.visits, 3)
        XCTAssertEqual(summary.uniqueVisitors, 2)
        XCTAssertEqual(summary.sources.first?.label, "google-maps")
        XCTAssertEqual(summary.sources.first?.count, 2)
        XCTAssertEqual(summary.campaigns.map(\.label), ["fall-specials"])
        XCTAssertEqual(Set(summary.actions.map(\.label)), ["order-online", "call", "social:instagram"])
        XCTAssertEqual(summary.actionsBySource.first { $0.action == "order-online" }?.key, "google-maps")
        XCTAssertEqual(summary.actionsByPage.first { $0.action == "call" }?.key, "/contact")
    }

    func testWaitlistPartyCanBeSeatedAtAFloorMapTable() throws {
        let (admin, _) = try makeAdminAndSecondAccount(username: "seat", password: "password123", role: "employee")
        var id = ""
        try app.test(.POST, "api/waitlist/join", headers: ["Content-Type": "application/json"],
                     body: ByteBuffer(string: #"{"name":"Kai","phone":"2065550100","partySize":2}"#)) { res in
            id = try res.content.decode(WaitlistEntry.self).id
        }
        let headers: HTTPHeaders = ["Cookie": admin, "Content-Type": "application/json"]
        try app.test(.POST, "api/waitlist/\(id)/seat", headers: headers, body: ByteBuffer(string: #"{"table":"Z99"}"#)) {
            XCTAssertEqual($0.status, .badRequest)
        }
        try app.test(.POST, "api/waitlist/\(id)/seat", headers: headers, body: ByteBuffer(string: #"{"table":"Table 30"}"#)) { res in
            let entry = try res.content.decode(WaitlistEntry.self)
            XCTAssertEqual(entry.status, "seated")
            XCTAssertEqual(entry.seatedTable, "30")
            XCTAssertNotNil(entry.seatedAt)
        }
        XCTAssertEqual(try WaitlistStore.shared.seated(from: Date().addingTimeInterval(-60), to: Date().addingTimeInterval(60)).count, 1)
    }

    func testWaitlistHistoryKeepsEveryoneWhoJoinedForStaffOnly() throws {
        let iso = ISO8601DateFormatter()
        func entry(_ name: String, daysAgo: Double, status: String) -> WaitlistEntry {
            let at = iso.string(from: Date().addingTimeInterval(-daysAgo * 86_400))
            return WaitlistEntry(id: name, name: name, phone: "2065550100", partySize: 2, note: nil, status: status, createdAt: at, updatedAt: at)
        }
        try JSONEncoder().encode([
            entry("Missed", daysAgo: 3, status: "waiting"),
            entry("Seated", daysAgo: 1, status: "seated"),
            entry("Long ago", daysAgo: 45, status: "removed"),
        ]).write(to: tempDir.appendingPathComponent("waitlist.json"))
        WaitlistStore.shared.configure(dataDirectory: tempDir.path)

        XCTAssertTrue(try WaitlistStore.shared.active().isEmpty, "none of them are on the live list")
        XCTAssertEqual(try WaitlistStore.shared.history(days: 30).map(\.name), ["Seated", "Missed"], "newest first, within the range")
        XCTAssertEqual(try WaitlistStore.shared.history(days: 120).count, 3)

        try app.test(.GET, "api/waitlist/history?days=30") { XCTAssertEqual($0.status, .unauthorized) }
        let (staff, _) = try makeAdminAndSecondAccount(username: "hist", password: "password123", role: "employee")
        try app.test(.GET, "api/waitlist/history?days=90", headers: ["Cookie": staff]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(try res.content.decode([WaitlistEntry].self).map(\.name), ["Seated", "Missed", "Long ago"])
        }
    }

    func testSiteLastUpdatedIsTheLaterOfThePublishAndTheLastMenuEdit() throws {
        let iso = ISO8601DateFormatter()
        let deployed = iso.date(from: "2026-12-05T20:00:00Z")!
        XCTAssertEqual(SiteUpdated.latest(deployedAt: deployed, menuDay: "2026-11-20"), deployed)
        XCTAssertEqual(SiteUpdated.latest(deployedAt: deployed, menuDay: "2026-12-09"), iso.date(from: "2026-12-09T12:00:00Z"))
        XCTAssertEqual(SiteUpdated.latest(deployedAt: nil, menuDay: "not a date"), nil)
        try app.test(.GET, "api/site-updated") { res in
            XCTAssertEqual(res.status, .ok)
            let updated = try XCTUnwrap(iso.date(from: try res.content.decode(SiteUpdatedResponse.self).updatedAt))
            XCTAssertGreaterThan(updated, iso.date(from: "2026-01-01T00:00:00Z")!, "a real date, not a typed-in one")
        }
    }

    func testStaffHomeIsForAnyStaffIncludingPerformers() throws {
        try app.test(.GET, "staff") { res in
            XCTAssertEqual(res.status, .seeOther)
            XCTAssertEqual(res.headers.first(name: .location), "/login?next=/staff")
        }
        let (_, performer) = try makeAdminAndSecondAccount(username: "dj", password: "password123", role: "entertainmentProvider")
        try app.test(.GET, "staff", headers: ["Cookie": performer]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertTrue(res.body.string.contains("staff-home.js"))
        }
    }

    func testReservationsOffUntilTurnedOnThenBookManageAndCancel() throws {
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        let tomorrow = BusinessHoursCalculator.dayKey(Date().addingTimeInterval(86_400))
        try app.test(.GET, "api/reservations/config") { res in
            XCTAssertFalse(try res.content.decode(ReservationConfigPublic.self).enabled, "off until an admin turns it on")
        }
        try app.test(.GET, "api/reservations/availability?date=\(tomorrow)&party=2") { XCTAssertEqual($0.status, .forbidden) }
        let booking = #"{"name":"Leilani","phone":"(206) 555-0142","email":"leilani@example.com","partySize":4,"date":"\#(tomorrow)","time":"TIME","note":"birthday"}"#
        try app.test(.POST, "api/reservations", headers: json, body: ByteBuffer(string: booking.replacingOccurrences(of: "TIME", with: "18:00"))) {
            XCTAssertEqual($0.status, .forbidden)
        }

        let (admin, employee) = try makeAdminAndSecondAccount(username: "host", password: "password123", role: "employee")
        var settings = ReservationSettings.initial
        settings.enabled = true
        let settingsBody = ByteBuffer(data: try JSONEncoder().encode(settings))
        try app.test(.PUT, "api/reservations/settings", headers: ["Content-Type": "application/json", "Cookie": employee], body: settingsBody) {
            XCTAssertEqual($0.status, .forbidden, "only admins change the settings")
        }
        try app.test(.PUT, "api/reservations/settings", headers: ["Content-Type": "application/json", "Cookie": admin], body: settingsBody) {
            XCTAssertEqual($0.status, .ok)
        }
        try app.test(.GET, "api/hours") { XCTAssertTrue(try $0.content.decode(BusinessHoursPublic.self).reservationsEnabled) }

        var time = ""
        try app.test(.GET, "api/reservations/availability?date=\(tomorrow)&party=4") { res in
            let availability = try res.content.decode(ReservationAvailability.self)
            XCTAssertFalse(availability.slots.isEmpty)
            XCTAssertEqual(availability.slots.map(\.booked).max(), 0, "guests don't see counts")
            time = availability.slots.last!.time
        }
        var token = ""
        try app.test(.POST, "api/reservations", headers: json, body: ByteBuffer(string: booking.replacingOccurrences(of: "TIME", with: time))) { res in
            XCTAssertEqual(res.status, .ok)
            let r = try res.content.decode(ReservationPublic.self)
            XCTAssertEqual(r.status, "confirmed")
            XCTAssertEqual(r.code.count, 6)
            XCTAssertTrue(r.canCancel)
            token = r.token
        }
        try app.test(.GET, "reservation/\(token)") { XCTAssertEqual($0.status, .ok) }
        try app.test(.GET, "api/reservations/manage/\(token)/calendar.ics") { res in
            XCTAssertTrue(res.body.string.contains("SUMMARY:Dinner at Ohana Belltown (party of 4)"))
        }
        try app.test(.GET, "api/reservations/staff-summary") { XCTAssertEqual($0.status, .unauthorized) }
        try app.test(.GET, "api/reservations/day?date=\(tomorrow)", headers: ["Cookie": employee]) { res in
            let rows = try res.content.decode([Reservation].self)
            XCTAssertEqual(rows.map(\.phone), ["2065550142"])
            XCTAssertEqual(rows.first?.note, "birthday")
        }
        try app.test(.POST, "api/reservations/manage/\(token)/cancel") { res in
            XCTAssertEqual(try res.content.decode(ReservationPublic.self).status, "cancelled")
        }
        try app.test(.GET, "api/reservations/manage/not-a-real-token-at-all") { XCTAssertEqual($0.status, .notFound) }
    }

    func testWaitlistGuestSeesTheirPlaceInLineAndCanLeave() throws {
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        func join(_ name: String) throws -> String {
            var token = ""
            try app.test(.POST, "api/waitlist/join", headers: json, body: ByteBuffer(string: #"{"name":"\#(name)","phone":"2065550100","partySize":2}"#)) { res in
                token = try XCTUnwrap(try res.content.decode(WaitlistEntry.self).token)
            }
            return token
        }
        let first = try join("Kai")
        let second = try join("Malia")
        try app.test(.GET, "waitlist/\(second)") { XCTAssertEqual($0.status, .ok) }
        try app.test(.GET, "api/waitlist/guest/\(second)") { res in
            let view = try res.content.decode(WaitlistGuestView.self)
            XCTAssertEqual(view.position, 2)
            XCTAssertEqual(view.state, "waiting")
            XCTAssertNil(view.typicalWaitMinutes, "not enough history yet")
        }
        try app.test(.POST, "api/waitlist/guest/\(first)/leave") { res in
            XCTAssertEqual(try res.content.decode(WaitlistGuestView.self).state, "gone")
        }
        try app.test(.GET, "api/waitlist/guest/\(second)") { res in
            XCTAssertEqual(try res.content.decode(WaitlistGuestView.self).position, 1, "moves up when someone ahead leaves")
        }
        let id = try WaitlistStore.shared.active().first { $0.name == "Malia" }!.id
        try WaitlistStore.shared.markNotified(id: id)
        try app.test(.GET, "api/waitlist/guest/\(second)") { XCTAssertEqual(try $0.content.decode(WaitlistGuestView.self).state, "ready") }
        try app.test(.GET, "api/waitlist/guest/short") { XCTAssertEqual($0.status, .notFound) }
    }

    func testLateNightTagIsSavedFromTheItemEditor() throws {
        let (admin, _) = try makeAdminAndSecondAccount(username: "late", password: "password123", role: "employee")
        let item = try XCTUnwrap(MenuStore.shared.get().categories.first?.items.first)
        let body = #"{"name":"\#(item.name)","images":[],"tags":[],"featured":false,"available":true,"happyHour":false,"lateNight":true}"#
        try app.test(.PATCH, "api/menu/items/\(item.id)", headers: ["Content-Type": "application/json", "Cookie": admin], body: ByteBuffer(string: body)) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertTrue(try res.content.decode(MenuItem.self).lateNight)
        }
        let without = #"{"name":"\#(item.name)","images":[],"tags":[],"featured":false,"available":true,"happyHour":false}"#
        try app.test(.PATCH, "api/menu/items/\(item.id)", headers: ["Content-Type": "application/json", "Cookie": admin], body: ByteBuffer(string: without)) { res in
            XCTAssertTrue(try res.content.decode(MenuItem.self).lateNight, "an older editor that doesn't send it leaves it alone")
        }
    }

    func testWeeklyReportIsForAdminsAndCoversTheDoor() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "weekly", password: "password123", role: "employee")
        try app.test(.GET, "api/reports/weekly", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .forbidden) }
        try app.test(.GET, "api/reports/weekly", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertTrue(try res.content.decode([String: String].self)["text"]?.contains("Waitlist:") ?? false)
        }
    }

    func testEventPagesCarryGoogleEventData() throws {
        let booking = try EntertainmentStore.shared.create(EntertainmentBookingRequest(
            date: "2026-12-11", startTime: "21:00", performerName: "DJ Kai </script>", bio: "House & island beats", photos: ["/uploads/kai.jpg"]
        ))
        try app.test(.GET, "event/\(booking.id)") { res in
            let html = res.body.string
            XCTAssertTrue(html.contains(#"<script type="application/ld+json">"#))
            XCTAssertTrue(html.contains(#""@type":"Event""#))
            XCTAssertTrue(html.contains(#""startDate":"2026-12-11T21:00:00-08:00""#))
            XCTAssertFalse(html.contains("DJ Kai </script>"), "can't break out of the script tag")
        }
    }

    func testWaitlistDropsEntriesOlderThanRetention() throws {
        let old = WaitlistEntry(
            id: "old", name: "Old Guest", phone: "2065550199", partySize: 2, note: nil, status: "removed",
            createdAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-121 * 86_400)),
            updatedAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-121 * 86_400))
        )
        try JSONEncoder().encode([old]).write(to: tempDir.appendingPathComponent("waitlist.json"))
        WaitlistStore.shared.configure(dataDirectory: tempDir.path)
        try WaitlistStore.shared.join(name: "New Guest", phone: "2065550100", partySize: 2, note: nil)
        let stored = try String(contentsOf: tempDir.appendingPathComponent("waitlist.json"), encoding: .utf8)
        XCTAssertFalse(stored.contains("Old Guest"))
        XCTAssertTrue(stored.contains("New Guest"))
    }

    func testUploadsAreCachedForGoodButPagesStayNoCache() throws {
        try Data("not really a jpeg".utf8).write(to: URL(fileURLWithPath: Uploads.directory + "photo.jpg"))
        try app.test(.GET, "uploads/photo.jpg") { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.headers.first(name: .cacheControl), "public, max-age=31536000, immutable")
        }
        // A size the server can't produce (here: ImageMagick can't read the
        // file) falls back to the original rather than failing.
        try app.test(.GET, "uploads/photo.jpg?w=480") { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.body.string, "not really a jpeg")
        }
        try app.test(.GET, "uploads/missing.jpg") { res in
            XCTAssertEqual(res.status, .notFound)
            XCTAssertNotEqual(res.headers.first(name: .cacheControl), "public, max-age=31536000, immutable")
        }
        try app.test(.GET, "api/menu") { res in
            XCTAssertEqual(res.headers.first(name: .cacheControl), "no-cache")
        }
    }

    // Facebook's link-preview crawler asks for bytes 0-524287 of every page;
    // a file smaller than that must still come back (in full), not 400.
    func testOverLongByteRangeGetsTheWholeFileInsteadOf400() throws {
        let crawler: HTTPHeaders = ["Range": "bytes=0-524287", "User-Agent": "facebookexternalhit/1.1"]
        for path in ["robots.txt", "menu", "about"] {
            try app.test(.GET, path, headers: crawler) { res in
                XCTAssertEqual(res.status, .ok, path)
                XCTAssertFalse(res.body.string.isEmpty, path)
            }
        }
        // An in-bounds range is still honored.
        try app.test(.GET, "robots.txt", headers: ["Range": "bytes=0-9"]) { res in
            XCTAssertEqual(res.status, .partialContent)
            XCTAssertEqual(res.body.readableBytes, 10)
        }
    }

    func testHealthz() throws {
        try app.test(.GET, "healthz") { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.body.string, "ok")
        }
    }

    func testScanRedirectsToMenuOrHappyHour() throws {
        try app.test(.GET, "scan") { res in
            XCTAssertEqual(res.status, .seeOther)
            let location = res.headers.first(name: .location)
            XCTAssertTrue(location == "/menu?qr=1" || location == "/happy-hour?qr=1" || location == "/drinks?qr=1", "unexpected redirect target: \(location ?? "nil")")
        }
    }

    func testScanPreservesTableIdOnRedirect() throws {
        try app.test(.GET, "scan?table=5") { res in
            XCTAssertEqual(res.status, .seeOther)
            let location = res.headers.first(name: .location)
            XCTAssertTrue(location == "/menu?qr=1&table=5" || location == "/happy-hour?qr=1&table=5" || location == "/drinks?qr=1&table=5", "unexpected redirect target: \(location ?? "nil")")
        }
    }

    // The front-door "browse the menu while you wait" QR — no table, just
    // asks the menu page to show real prices.
    func testScanPreservesPricesFlagOnRedirect() throws {
        try app.test(.GET, "scan?prices=1") { res in
            XCTAssertEqual(res.status, .seeOther)
            let location = res.headers.first(name: .location)
            XCTAssertTrue(location == "/menu?qr=1&prices=1" || location == "/happy-hour?qr=1&prices=1" || location == "/drinks?qr=1&prices=1", "unexpected redirect target: \(location ?? "nil")")
        }
    }

    func testScanCombinesTableAndPricesFlagOnRedirect() throws {
        try app.test(.GET, "scan?table=5&prices=1") { res in
            XCTAssertEqual(res.status, .seeOther)
            let location = res.headers.first(name: .location)
            XCTAssertTrue(
                location == "/menu?qr=1&table=5&prices=1" || location == "/happy-hour?qr=1&table=5&prices=1" || location == "/drinks?qr=1&table=5&prices=1",
                "unexpected redirect target: \(location ?? "nil")"
            )
        }
    }

    // The table side of the card always lands on the full menu (during
    // Happy Hour, Yoshi offers the Happy Hour menu there); the Happy Hour
    // side lands on Happy Hour while it's on, the regular menu otherwise.
    // Both carry the table id, and the Happy Hour side is marked `card=hh`.
    func testQRCardsLandOnTheirMenu() throws {
        XCTAssertEqual(scanLanding(isHappyHourCard: false, happyHourNow: true), "/menu", "Yoshi asks instead")
        XCTAssertEqual(scanLanding(isHappyHourCard: false, happyHourNow: false), "/menu")
        XCTAssertEqual(scanLanding(isHappyHourCard: true, happyHourNow: true), "/happy-hour")
        XCTAssertEqual(scanLanding(isHappyHourCard: true, happyHourNow: false), "/menu")
        XCTAssertEqual(scanLanding(isHappyHourCard: false, happyHourNow: false, barOnly: true), "/drinks", "kitchen closed, bar open")
        XCTAssertEqual(scanLanding(isHappyHourCard: true, happyHourNow: false, barOnly: true), "/drinks")

        let now = BusinessHoursCalculator.build(data: BusinessHoursStore.shared.get()).now
        let barOnly = now.open && !now.kitchenOpen
        let happyHourPage = barOnly ? "/drinks" : now.happyHourNow ? "/happy-hour" : "/menu"
        try app.test(.GET, "scan?table=5") { res in
            XCTAssertEqual(res.headers.first(name: .location), "\(barOnly ? "/drinks" : "/menu")?qr=1&table=5")
        }
        try app.test(.GET, "scan?table=5&hh=1") { res in
            XCTAssertEqual(res.status, .seeOther)
            XCTAssertEqual(res.headers.first(name: .location), "\(happyHourPage)?qr=1&card=hh&table=5")
        }
        try app.test(.GET, "scan?hh=1") { res in
            XCTAssertEqual(res.headers.first(name: .location), "\(happyHourPage)?qr=1&card=hh")
        }
    }

    // Every real /scan hit should show up in the QR-scan report regardless
    // of whether the guest goes on to order — this is what makes "which
    // tables are using the QR menu, or is it the front-door generic one"
    // reportable at all, since order data alone misses browse-only scans.
    func testScanRecordsQRScanByTableOrGenericFrontDoor() throws {
        try app.test(.GET, "scan?table=5") { _ in }
        try app.test(.GET, "scan?table=5&hh=1") { _ in }
        try app.test(.GET, "scan?table=9") { _ in }
        try app.test(.GET, "scan?prices=1") { _ in } // the front-door "While You Wait" QR — no table
        try app.test(.GET, "scan") { _ in } // defensively, a bare hit with nothing at all

        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/analytics/summary?days=1", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let summary = try res.content.decode(AnalyticsSummary.self)

            guard let table5 = summary.qrScans.first(where: { $0.table == "5" }) else {
                return XCTFail("expected a scan entry for table 5")
            }
            XCTAssertEqual(table5.count, 2, "the table QR and its Happy Hour back-of-card both count toward the same table")

            guard let table9 = summary.qrScans.first(where: { $0.table == "9" }) else {
                return XCTFail("expected a scan entry for table 9")
            }
            XCTAssertEqual(table9.count, 1)

            guard let generic = summary.qrScans.first(where: { $0.table == AnalyticsStore.genericScanLabel }) else {
                return XCTFail("expected a generic front-door scan entry")
            }
            XCTAssertEqual(generic.count, 2, "both the prices=1 front-door scan and the bare /scan hit have no table")

            XCTAssertEqual(summary.qrScans.last?.table, AnalyticsStore.genericScanLabel, "the generic bucket should sort last, not compete in the table ranking")
        }
    }

    // analytics.html itself is admin-gated at the page level, but its data
    // came from a mix of requireLogin/requireAdmin endpoints underneath —
    // meaning a logged-in-but-non-admin employee could hit those APIs
    // directly and read analytics data the page would never have shown
    // them. Verifies the tightened endpoints now reject a plain employee
    // (403) while still allowing an admin (200).
    func testAnalyticsDataEndpointsRequireAdminNotJustAnyStaffLogin() throws {
        var adminCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                adminCookie = "\(name)=\(value.string)"
            }
        }
        guard let admin = adminCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let createBody = ByteBuffer(string: #"{"username":"employee1","displayName":"Employee","password":"employeepass","role":"employee"}"#)
        try app.test(.POST, "api/users", headers: ["Content-Type": "application/json", "Cookie": admin], body: createBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        var employeeCookie: String?
        try app.test(.POST, "api/auth/login", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"employee1","password":"employeepass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                employeeCookie = "\(name)=\(value.string)"
            }
        }
        guard let employee = employeeCookie else { return XCTFail("expected a session cookie from login") }

        let endpoints: [(HTTPMethod, String)] = [
            (.GET, "api/table-orders/delivery-stats"),
            (.GET, "api/table-orders/occupancy-stats"),
            (.GET, "api/feedback"),
            (.POST, "api/feedback/acknowledge-all"),
        ]
        for (method, path) in endpoints {
            try app.test(method, path, headers: ["Cookie": employee]) { res in
                XCTAssertEqual(res.status, .forbidden, "\(path) should reject a non-admin employee")
            }
            try app.test(method, path, headers: ["Cookie": admin]) { res in
                XCTAssertEqual(res.status, .ok, "\(path) should still allow an admin")
            }
        }

        // The site-wide feedback-badge count is deliberately exempt — any
        // logged-in staff member sees it, not just admins.
        try app.test(.GET, "api/feedback/unacknowledged-count", headers: ["Cookie": employee]) { res in
            XCTAssertEqual(res.status, .ok)
        }
    }

    func testTableOrderFullLifecycleFlow() throws {
        let orderBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Spam Musubi","section":"menu"}"#)
        var orderId: String?
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: orderBody) { res in
            XCTAssertEqual(res.status, .ok)
            let entry = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(entry.tableId, "5")
            XCTAssertEqual(entry.status, "pending")
            orderId = entry.id
        }
        guard let id = orderId else { return XCTFail("expected an order id") }

        try app.test(.GET, "api/table-orders/dashboard") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/table-orders/dashboard", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let dashboard = try res.content.decode(TableOrdersDashboard.self)
            XCTAssertEqual(dashboard.needsEntry.map { $0.id }, [id])
            XCTAssertTrue(dashboard.awaitingDelivery.isEmpty)
        }

        try app.test(.POST, "api/table-orders/\(id)/enter", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let entered = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(entered.status, "entered")
            XCTAssertNotNil(entered.estimatedReadyAt)
        }
        try app.test(.GET, "api/table-orders/dashboard", headers: ["Cookie": cookie]) { res in
            let dashboard = try res.content.decode(TableOrdersDashboard.self)
            XCTAssertTrue(dashboard.needsEntry.isEmpty)
            XCTAssertEqual(dashboard.awaitingDelivery.map { $0.id }, [id])
        }

        // Delivery confirmation is public — no cookie needed, since a
        // customer can tap "Mark Received" themselves.
        try app.test(.POST, "api/table-orders/\(id)/deliver") { res in
            XCTAssertEqual(res.status, .ok)
            let delivered = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(delivered.status, "delivered")
        }
        try app.test(.GET, "api/table-orders/dashboard", headers: ["Cookie": cookie]) { res in
            let dashboard = try res.content.decode(TableOrdersDashboard.self)
            XCTAssertTrue(dashboard.awaitingDelivery.isEmpty)
        }

        try app.test(.GET, "api/table-orders/delivery-stats", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let stats = try res.content.decode(DeliveryStatsSummary.self)
            XCTAssertEqual(stats.completedOrders, 1)
        }

        try app.test(.GET, "api/table-orders/occupancy-stats") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.GET, "api/table-orders/occupancy-stats", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let stats = try res.content.decode(TableOccupancyStatsSummary.self)
            XCTAssertEqual(stats.sessions, 1)
            XCTAssertFalse(stats.isBaselineOnly)
        }
    }

    func testTableOrderCancelRequiresLoginAndRemovesFromNeedsEntry() throws {
        let orderBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Spam Musubi","section":"menu"}"#)
        var orderId: String?
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: orderBody) { res in
            let entry = try res.content.decode(TableOrderEntry.self)
            orderId = entry.id
        }
        guard let id = orderId else { return XCTFail("expected an order id") }

        // Unlike deliver, cancel is staff-only — a guest shouldn't be able
        // to cancel their own order out from under themselves.
        try app.test(.POST, "api/table-orders/\(id)/cancel") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let cancelBody = ByteBuffer(string: #"{"reason":"Guest changed their mind"}"#)
        try app.test(.POST, "api/table-orders/\(id)/cancel", headers: ["Cookie": cookie, "Content-Type": "application/json"], body: cancelBody) { res in
            XCTAssertEqual(res.status, .ok)
            let cancelled = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(cancelled.status, "cancelled")
            XCTAssertEqual(cancelled.cancelReason, "Guest changed their mind")
        }

        try app.test(.GET, "api/table-orders/dashboard", headers: ["Cookie": cookie]) { res in
            let dashboard = try res.content.decode(TableOrdersDashboard.self)
            XCTAssertTrue(dashboard.needsEntry.isEmpty, "a cancelled order shouldn't still show up as needing entry")
        }

        // Already-delivered orders refuse to cancel (409), not silently succeed.
        let orderBody2 = ByteBuffer(string: #"{"tableId":"6","itemName":"Poke Bowl","section":"menu"}"#)
        var secondId: String?
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: orderBody2) { res in
            secondId = try res.content.decode(TableOrderEntry.self).id
        }
        guard let id2 = secondId else { return XCTFail("expected a second order id") }
        try app.test(.POST, "api/table-orders/\(id2)/enter", headers: ["Cookie": cookie]) { _ in }
        try app.test(.POST, "api/table-orders/\(id2)/deliver") { _ in }
        try app.test(.POST, "api/table-orders/\(id2)/cancel", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .conflict)
        }
    }

    func testStaffingCanBeReadAndUpdated() throws {
        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/table-orders/staffing", headers: ["Cookie": cookie]) { res in
            let config = try res.content.decode(StaffingConfig.self)
            XCTAssertEqual(config.staffOnDuty, StaffingStore.defaultStaffOnDuty)
        }

        let updateBody = ByteBuffer(string: #"{"staffOnDuty":5}"#)
        try app.test(.POST, "api/table-orders/staffing", headers: ["Content-Type": "application/json", "Cookie": cookie], body: updateBody) { res in
            let config = try res.content.decode(StaffingConfig.self)
            XCTAssertEqual(config.staffOnDuty, 5)
        }
    }

    func testTableOrderCapturesSelectedModifiers() throws {
        let orderBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Chicken Teriyaki","modifiers":["Yosh Size","Add Katsu"]}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: orderBody) { res in
            XCTAssertEqual(res.status, .ok)
            let entry = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(entry.modifiers, ["Yosh Size", "Add Katsu"])
        }
    }

    func testDeviceOrderHistoryTracksOnlyMatchingDeviceIdAndRequiresTheParam() throws {
        try app.test(.GET, "api/table-orders/device-history") { res in
            XCTAssertEqual(res.status, .badRequest)
        }

        let mineBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Mine","deviceId":"device-1"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: mineBody) { res in
            XCTAssertEqual(res.status, .ok)
            let entry = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(entry.deviceId, "device-1")
        }
        let otherBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Not mine","deviceId":"device-2"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: otherBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        let anonymousBody = ByteBuffer(string: #"{"tableId":"5","itemName":"No device id"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: anonymousBody) { res in
            let entry = try res.content.decode(TableOrderEntry.self)
            XCTAssertNil(entry.deviceId)
        }

        try app.test(.GET, "api/table-orders/device-history?deviceId=device-1") { res in
            XCTAssertEqual(res.status, .ok)
            let orders = try res.content.decode([TableOrderEntry].self)
            XCTAssertEqual(orders.map(\.itemName), ["Mine"])
        }
    }

    func testFeedbackSubmitIsPublicButListingRequiresLogin() throws {
        let body = ByteBuffer(string: #"{"category":"food","rating":5,"message":"Great sushi!","page":"/menu"}"#)
        try app.test(.POST, "api/feedback", headers: ["Content-Type": "application/json"], body: body) { res in
            XCTAssertEqual(res.status, .ok)
            let receipt = try res.content.decode(FeedbackReceipt.self)
            XCTAssertFalse(receipt.managerAlerted)
            XCTAssertFalse(res.body.string.contains("contactEmail"))
        }

        try app.test(.GET, "api/feedback") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/feedback", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let entries = try res.content.decode([FeedbackEntry].self)
            XCTAssertEqual(entries.count, 1)
        }

        try app.test(.GET, "api/feedback/unacknowledged-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(FeedbackUnacknowledgedCount.self)
            XCTAssertEqual(count.count, 1)
        }

        try app.test(.POST, "api/feedback/acknowledge-all", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/feedback/unacknowledged-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(FeedbackUnacknowledgedCount.self)
            XCTAssertEqual(count.count, 0)
        }
    }

    func testFeedbackFromLoggedInCustomerCapturesAccountEmailAutomatically() throws {
        let registerBody = ByteBuffer(string: #"{"email":"guest@example.com","displayName":"Guest","password":"guestpass1"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from register") }

        // No contactEmail in the request body — it should still get attached
        // server-side from the logged-in customer's account.
        let body = ByteBuffer(string: #"{"category":"food","message":"Loved it!"}"#)
        try app.test(.POST, "api/feedback", headers: ["Content-Type": "application/json", "Cookie": cookie], body: body) { res in
            XCTAssertEqual(res.status, .ok)
        }
        XCTAssertEqual(try FeedbackStore.shared.recent(days: 1).first?.contactEmail, "guest@example.com")
    }

    func testFeedbackRejectsEmptyMessageAndInvalidRating() throws {
        let emptyBody = ByteBuffer(string: #"{"category":"food","message":""}"#)
        try app.test(.POST, "api/feedback", headers: ["Content-Type": "application/json"], body: emptyBody) { res in
            XCTAssertEqual(res.status, .badRequest)
        }

        let badRatingBody = ByteBuffer(string: #"{"category":"food","message":"Hi","rating":9}"#)
        try app.test(.POST, "api/feedback", headers: ["Content-Type": "application/json"], body: badRatingBody) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
    }

    func testTableOrderRejectsEmptyFields() throws {
        let orderBody = ByteBuffer(string: #"{"tableId":"","itemName":"Spam Musubi"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: orderBody) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
    }

    func testLoggedInCustomerCanPlaceATablelessPickupOrder() throws {
        let registerBody = ByteBuffer(string: #"{"email":"pickup@example.com","displayName":"Guest","password":"guestpass1"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from register") }

        let nicknameBody = ByteBuffer(string: #"{"nickname":"Ronnie"}"#)
        try app.test(.POST, "api/customer/nickname", headers: ["Content-Type": "application/json", "Cookie": cookie], body: nicknameBody) { res in
            XCTAssertEqual(res.status, .ok)
            let customer = try res.content.decode(CustomerUserPublic.self)
            XCTAssertEqual(customer.nickname, "Ronnie")
        }

        let orderBody = ByteBuffer(string: #"{"tableId":"","itemName":"Spam Musubi"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json", "Cookie": cookie], body: orderBody) { res in
            XCTAssertEqual(res.status, .ok)
            let entry = try res.content.decode(TableOrderEntry.self)
            XCTAssertEqual(entry.tableId, "pickup")
            XCTAssertEqual(entry.customerName, "Ronnie")
        }
    }

    func testCustomerOrderHistoryReflectsOrdersPlacedWhileSignedIn() throws {
        let registerBody = ByteBuffer(string: #"{"email":"guest@example.com","displayName":"Guest","password":"guestpass1"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from register") }

        try app.test(.GET, "api/customer/order-history") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let orderBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Spam Musubi"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json", "Cookie": cookie], body: orderBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        // Placed anonymously (no customer cookie) — shouldn't show up in this customer's history.
        let anonBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Someone Else's Order"}"#)
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"], body: anonBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.GET, "api/customer/order-history", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let orders = try res.content.decode([TableOrderEntry].self)
            XCTAssertEqual(orders.map { $0.itemName }, ["Spam Musubi"])
        }
    }

    func testCustomerLoyaltyPhoneLinkingRequiresLoginAndReflectsPunches() throws {
        let phoneBody = ByteBuffer(string: #"{"phone":"2065550100"}"#)
        try app.test(.POST, "api/customer/loyalty-phone", headers: ["Content-Type": "application/json"], body: phoneBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let registerBody = ByteBuffer(string: #"{"email":"guest@example.com","displayName":"Guest","password":"guestpass1"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            XCTAssertEqual(res.status, .ok)
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from register") }

        try app.test(.GET, "api/customer/loyalty", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let view = try res.content.decode(CustomerLoyaltyView.self)
            XCTAssertNil(view.linkedPhone)
        }

        try app.test(.POST, "api/customer/loyalty-phone", headers: ["Content-Type": "application/json", "Cookie": cookie], body: phoneBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try LoyaltyStore.shared.addPunch(phone: "2065550100", count: 3)

        try app.test(.GET, "api/customer/loyalty", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let view = try res.content.decode(CustomerLoyaltyView.self)
            XCTAssertEqual(view.linkedPhone, "2065550100")
            XCTAssertEqual(view.status?.punches, 3)
        }

        let unlinkBody = ByteBuffer(string: #"{"phone":null}"#)
        try app.test(.POST, "api/customer/loyalty-phone", headers: ["Content-Type": "application/json", "Cookie": cookie], body: unlinkBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/customer/loyalty", headers: ["Cookie": cookie]) { res in
            let view = try res.content.decode(CustomerLoyaltyView.self)
            XCTAssertNil(view.linkedPhone)
        }
    }

    func testLoyaltyReferralHappyPathAndErrorCases() throws {
        let selfReferralBody = ByteBuffer(string: #"{"phone":"2065550100","referrerPhone":"2065550100"}"#)
        try app.test(.POST, "api/loyalty/referral", headers: ["Content-Type": "application/json"], body: selfReferralBody) { res in
            XCTAssertEqual(res.status, .badRequest)
        }

        let referralBody = ByteBuffer(string: #"{"phone":"2065550100","referrerPhone":"2065559999"}"#)
        try app.test(.POST, "api/loyalty/referral", headers: ["Content-Type": "application/json"], body: referralBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        // Already has a card now (created by the referral above) — can't
        // backfill a referrer a second time.
        try app.test(.POST, "api/loyalty/referral", headers: ["Content-Type": "application/json"], body: referralBody) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
    }

    func testDeliveredSushiOrderAutomaticallyPunchesTheSignedInCustomersLinkedCard() throws {
        let registerBody = ByteBuffer(string: #"{"email":"sushifan@example.com","displayName":"Sushi Fan","password":"guestpass1"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from register") }

        let phoneBody = ByteBuffer(string: #"{"phone":"2065550200"}"#)
        try app.test(.POST, "api/customer/loyalty-phone", headers: ["Content-Type": "application/json", "Cookie": cookie], body: phoneBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        let orderBody = ByteBuffer(string: #"{"tableId":"5","itemName":"Volcano Roll","section":"sushi"}"#)
        var orderId: String?
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json", "Cookie": cookie], body: orderBody) { res in
            XCTAssertEqual(res.status, .ok)
            orderId = try res.content.decode(TableOrderEntry.self).id
        }
        guard let id = orderId else { return XCTFail("expected an order id") }

        try app.test(.POST, "api/table-orders/\(id)/deliver") { res in
            XCTAssertEqual(res.status, .ok)
        }

        let status = try LoyaltyStore.shared.lookup(phone: "2065550200")
        XCTAssertEqual(status.punches, 1, "delivering a sushi order for a signed-in customer with a linked rewards phone should auto-punch their card")
    }

    func testPlaceReviewsReturnsEmptyWithoutAPIConfigured() throws {
        try app.test(.GET, "api/place-reviews") { res in
            XCTAssertEqual(res.status, .ok)
            let summary = try res.content.decode(PlaceReviewsSummary.self)
            XCTAssertTrue(summary.reviews.isEmpty)
        }
    }

    func testNearbyRestaurantsRequiresAdminAndReturnsEmptyWithoutAPIConfigured() throws {
        try app.test(.GET, "api/competitor-pricing/nearby-restaurants") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        // No GOOGLE_PLACES_API_KEY/GOOGLE_PLACE_ID in the test environment —
        // same graceful empty-list fallback as /api/place-reviews.
        try app.test(.GET, "api/competitor-pricing/nearby-restaurants", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let candidates = try res.content.decode([NearbyRestaurantCandidate].self)
            XCTAssertTrue(candidates.isEmpty)
        }
    }

    /// The Quick Upload page's GPS-anchored variant — same admin gate and
    /// same graceful empty-list fallback without an API key configured, plus
    /// its own `lat`/`lng` requirement (there's no Ohana place id to fall
    /// back on here, unlike the Ohana-anchored lookup above).
    func testNearbyRestaurantsByLocationRequiresAdminCoordinatesAndAPIKey() throws {
        try app.test(.GET, "api/competitor-pricing/nearby-restaurants-by-location?lat=47.6&lng=-122.3") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/competitor-pricing/nearby-restaurants-by-location", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .badRequest, "lat/lng are required — there's no fixed location to fall back on here")
        }

        // No GOOGLE_PLACES_API_KEY in the test environment — same graceful
        // empty-list fallback as the Ohana-anchored lookup.
        try app.test(.GET, "api/competitor-pricing/nearby-restaurants-by-location?lat=47.6&lng=-122.3", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let candidates = try res.content.decode([NearbyRestaurantCandidate].self)
            XCTAssertTrue(candidates.isEmpty)
        }
    }

    func testAIExtractionStatusAndExtractReflectNoAPIKeyConfigured() throws {
        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        // No ANTHROPIC_API_KEY in the test environment — the status check
        // should report unavailable, and attempting the extraction anyway
        // should fail with a clear "not configured" reason (503) rather
        // than a confusing crash or generic error.
        try app.test(.GET, "api/competitor-pricing/ai-extraction-status", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let status = try res.content.decode(AIExtractionStatus.self)
            XCTAssertFalse(status.available)
        }

        let extractBody = ByteBuffer(string: #"{"photoUrl":"/uploads/does-not-exist.jpg"}"#)
        try app.test(.POST, "api/competitor-pricing/extract-menu", headers: ["Cookie": cookie, "Content-Type": "application/json"], body: extractBody) { res in
            XCTAssertEqual(res.status, .serviceUnavailable)
        }
    }

    func testCompetitorPhotoReviewTracksUnreviewedAndMarkReviewedAndPrunesOnRemoval() throws {
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        // Saving a restaurant with a new photo registers it as unreviewed.
        let restaurantsBody = ByteBuffer(string: #"[{"id":"r1","name":"Test Place","menuPhotoUrls":["/uploads/photo1.jpg"]}]"#)
        try app.test(.PUT, "api/competitor-pricing/restaurants", headers: ["Cookie": cookie, "Content-Type": "application/json", "If-Match": try XCTUnwrap(CompetitorPricingStore.shared.restaurantsResponse().headers.first(name: "ETag"))], body: restaurantsBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(CompetitorUnreviewedPhotoCount.self)
            XCTAssertEqual(count.count, 1)
        }
        try app.test(.GET, "api/competitor-pricing/photos/unreviewed", headers: ["Cookie": cookie]) { res in
            let urls = try res.content.decode([String].self)
            XCTAssertEqual(urls, ["/uploads/photo1.jpg"])
        }

        // Marking it reviewed clears the count.
        let markReviewedBody = ByteBuffer(string: #"{"url":"/uploads/photo1.jpg"}"#)
        try app.test(.POST, "api/competitor-pricing/photos/mark-reviewed", headers: ["Cookie": cookie, "Content-Type": "application/json"], body: markReviewedBody) { res in
            XCTAssertEqual(res.status, .noContent)
        }
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(CompetitorUnreviewedPhotoCount.self)
            XCTAssertEqual(count.count, 0)
        }

        // Adding a second photo registers only the new one as unreviewed —
        // the already-reviewed first photo doesn't get re-flagged.
        let restaurantsBody2 = ByteBuffer(string: #"[{"id":"r1","name":"Test Place","menuPhotoUrls":["/uploads/photo1.jpg","/uploads/photo2.jpg"]}]"#)
        try app.test(.PUT, "api/competitor-pricing/restaurants", headers: ["Cookie": cookie, "Content-Type": "application/json", "If-Match": try XCTUnwrap(CompetitorPricingStore.shared.restaurantsResponse().headers.first(name: "ETag"))], body: restaurantsBody2) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(CompetitorUnreviewedPhotoCount.self)
            XCTAssertEqual(count.count, 1)
        }

        // Removing the restaurant entirely prunes all its photos from the
        // review store, including the already-reviewed one.
        let emptyBody = ByteBuffer(string: "[]")
        try app.test(.PUT, "api/competitor-pricing/restaurants", headers: ["Cookie": cookie, "Content-Type": "application/json", "If-Match": try XCTUnwrap(CompetitorPricingStore.shared.restaurantsResponse().headers.first(name: "ETag"))], body: emptyBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(CompetitorUnreviewedPhotoCount.self)
            XCTAssertEqual(count.count, 0)
        }
    }

    /// The quick-capture flow: a photo uploaded with no restaurant chosen at
    /// all should land in the inbox, count toward the site-wide unreviewed
    /// badge, and disappear from the inbox (but stay in the general
    /// unreviewed list) once it's matched to a restaurant and reviewed.
    func testCompetitorPhotoInboxTracksUnassignedUploadsSeparatelyFromPerRestaurantOnes() throws {
        try app.test(.POST, "api/competitor-pricing/photos/inbox") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let inboxBody = ByteBuffer(string: #"{"url":"/uploads/inbox-photo.jpg"}"#)
        try app.test(.POST, "api/competitor-pricing/photos/inbox", headers: ["Cookie": cookie, "Content-Type": "application/json"], body: inboxBody) { res in
            XCTAssertEqual(res.status, .noContent)
        }

        // Counts toward the general unreviewed badge, same as any other photo.
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(CompetitorUnreviewedPhotoCount.self)
            XCTAssertEqual(count.count, 1)
        }

        // And shows up in the dedicated inbox list, with who uploaded it.
        try app.test(.GET, "api/competitor-pricing/photos/inbox", headers: ["Cookie": cookie]) { res in
            let entries = try res.content.decode([CompetitorPhotoInboxEntry].self)
            XCTAssertEqual(entries.count, 1)
            XCTAssertEqual(entries[0].url, "/uploads/inbox-photo.jpg")
            XCTAssertEqual(entries[0].uploadedByName, "Admin")
        }

        // A second inbox upload for the same URL is a no-op, not a duplicate.
        try app.test(.POST, "api/competitor-pricing/photos/inbox", headers: ["Cookie": cookie, "Content-Type": "application/json"], body: inboxBody) { res in
            XCTAssertEqual(res.status, .noContent)
        }
        try app.test(.GET, "api/competitor-pricing/photos/inbox", headers: ["Cookie": cookie]) { res in
            let entries = try res.content.decode([CompetitorPhotoInboxEntry].self)
            XCTAssertEqual(entries.count, 1)
        }

        // Once it's been matched to a restaurant (same photo URL, now
        // attached) and marked reviewed, it drops out of the inbox entirely.
        let restaurantsBody = ByteBuffer(string: #"[{"id":"r1","name":"Matched Later","menuPhotoUrls":["/uploads/inbox-photo.jpg"]}]"#)
        try app.test(.PUT, "api/competitor-pricing/restaurants", headers: ["Cookie": cookie, "Content-Type": "application/json", "If-Match": try XCTUnwrap(CompetitorPricingStore.shared.restaurantsResponse().headers.first(name: "ETag"))], body: restaurantsBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        let markReviewedBody = ByteBuffer(string: #"{"url":"/uploads/inbox-photo.jpg"}"#)
        try app.test(.POST, "api/competitor-pricing/photos/mark-reviewed", headers: ["Cookie": cookie, "Content-Type": "application/json"], body: markReviewedBody) { res in
            XCTAssertEqual(res.status, .noContent)
        }
        try app.test(.GET, "api/competitor-pricing/photos/inbox", headers: ["Cookie": cookie]) { res in
            let entries = try res.content.decode([CompetitorPhotoInboxEntry].self)
            XCTAssertTrue(entries.isEmpty)
        }
        try app.test(.GET, "api/competitor-pricing/unreviewed-photo-count", headers: ["Cookie": cookie]) { res in
            let count = try res.content.decode(CompetitorUnreviewedPhotoCount.self)
            XCTAssertEqual(count.count, 0)
        }
    }

    func testMenuAPIReturnsSeedMenuWithoutAuth() throws {
        try app.test(.GET, "api/menu") { res in
            XCTAssertEqual(res.status, .ok)
        }
    }

    func testMenuWriteRequiresLogin() throws {
        let body = ByteBuffer(string: #"{"restaurant":"Ohana","lastUpdated":"now","categories":[]}"#)
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json"], body: body) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
    }

    func testAdditionsCatalogRequiresLoginToViewAndSave() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/additions-catalog") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.GET, "api/additions-catalog", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let items = try res.content.decode([AdditionCatalogItem].self)
            XCTAssertEqual(items, [])
        }

        let newCatalogBody = ByteBuffer(string: #"[{"id":"a1","name":"Add Bacon","priceDelta":5.5}]"#)
        try app.test(.PUT, "api/additions-catalog", headers: ["Content-Type": "application/json"], body: newCatalogBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.PUT, "api/additions-catalog", headers: ["Content-Type": "application/json", "Cookie": cookie], body: newCatalogBody) { res in
            XCTAssertEqual(res.status, .ok)
            let items = try res.content.decode([AdditionCatalogItem].self)
            XCTAssertEqual(items, [AdditionCatalogItem(id: "a1", name: "Add Bacon", priceDelta: 5.5)])
        }
        try app.test(.GET, "api/additions-catalog", headers: ["Cookie": cookie]) { res in
            let items = try res.content.decode([AdditionCatalogItem].self)
            XCTAssertEqual(items.count, 1, "saved catalog should persist across requests")
        }
    }

    func testSeedAdditionsRequiresLoginAndAppliesKnownModifiers() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let menuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana","lastUpdated":"now","categories":[
          {"section":"menu","name":"Entrees","note":null,"items":[
            {"name":"Loco Moco","price":18}
          ]}
        ]}
        """#)
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": cookie], body: menuBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.POST, "api/menu/seed-additions") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/menu/seed-additions", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let result = try res.content.decode(SeedAdditionsResult.self)
            XCTAssertEqual(result.catalogAdded, 15)
            XCTAssertEqual(result.itemsUpdated, ["Loco Moco"])
        }

        try app.test(.GET, "api/menu") { res in
            let menu = try res.content.decode(Menu.self)
            let locoMoco = menu.categories.first?.items.first { $0.name == "Loco Moco" }
            XCTAssertEqual(locoMoco?.modifiers.count, 6)
        }
    }

    func testSingleItemGetPatchDeleteLifecycle() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let menuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana","lastUpdated":"now","categories":[
          {"section":"menu","name":"Rolls","note":null,"items":[
            {"id":"item-1","name":"Volcano Roll","description":null,"price":14,"images":[],"tags":[],"featured":false,"available":true,"happyHour":false}
          ]}
        ]}
        """#)
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": cookie], body: menuBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.GET, "api/menu/items/item-1") { res in
            XCTAssertEqual(res.status, .ok)
            let location = try res.content.decode(MenuItemLocation.self)
            XCTAssertEqual(location.item.name, "Volcano Roll")
            XCTAssertEqual(location.categoryName, "Rolls")
        }

        try app.test(.GET, "api/menu/items/does-not-exist") { res in
            XCTAssertEqual(res.status, .notFound)
        }

        let patchBody = ByteBuffer(string: #"""
        {"name":"Volcano Roll","description":"Now spicier","price":16,"images":["/uploads/x.jpg"],"tags":[],"featured":true,"available":true,"happyHour":true}
        """#)
        try app.test(.PATCH, "api/menu/items/item-1", headers: ["Content-Type": "application/json"], body: patchBody) { res in
            XCTAssertEqual(res.status, .unauthorized, "editing an item requires a logged-in employee")
        }
        try app.test(.PATCH, "api/menu/items/item-1", headers: ["Content-Type": "application/json", "Cookie": cookie], body: patchBody) { res in
            XCTAssertEqual(res.status, .ok)
            let updated = try res.content.decode(MenuItem.self)
            XCTAssertEqual(updated.price, 16)
            XCTAssertTrue(updated.featured)
            XCTAssertTrue(updated.happyHour)
            XCTAssertEqual(updated.modifiers, [], "a PATCH body omitting modifiers shouldn't error — older clients haven't sent this field yet")
        }

        let patchWithModifiersBody = ByteBuffer(string: #"""
        {"name":"Volcano Roll","description":"Now spicier","price":16,"images":[],"tags":[],"featured":true,"available":true,"happyHour":true,"modifiers":[{"id":"m1","name":"Yosh Size","priceDelta":25.2}]}
        """#)
        try app.test(.PATCH, "api/menu/items/item-1", headers: ["Content-Type": "application/json", "Cookie": cookie], body: patchWithModifiersBody) { res in
            XCTAssertEqual(res.status, .ok)
            let updated = try res.content.decode(MenuItem.self)
            XCTAssertEqual(updated.modifiers.map { $0.name }, ["Yosh Size"])
            XCTAssertEqual(updated.modifiers.map { $0.priceDelta }, [25.2])
        }

        try app.test(.DELETE, "api/menu/items/item-1") { res in
            XCTAssertEqual(res.status, .unauthorized, "deleting an item requires a logged-in employee")
        }
        try app.test(.DELETE, "api/menu/items/item-1", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .noContent)
        }
        try app.test(.GET, "api/menu/items/item-1") { res in
            XCTAssertEqual(res.status, .notFound)
        }
    }

    func testDeleteUploadRefusesWhileReferencedThenSucceedsOnceFreed() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let path = Uploads.directory + "dup.jpg"
        try Data("fake image bytes".utf8).write(to: URL(fileURLWithPath: path))

        let menuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana","lastUpdated":"now","categories":[
          {"section":"menu","name":"Rolls","note":null,"items":[
            {"id":"item-1","name":"Volcano Roll","description":null,"price":14,"images":["/uploads/dup.jpg"],"tags":[],"featured":false,"available":true,"happyHour":false}
          ]}
        ]}
        """#)
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": cookie], body: menuBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.DELETE, "api/uploads/dup.jpg", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .conflict, "still referenced by item-1, shouldn't delete out from under it")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))

        let freedMenuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana","lastUpdated":"now","categories":[
          {"section":"menu","name":"Rolls","note":null,"items":[
            {"id":"item-1","name":"Volcano Roll","description":null,"price":14,"images":[],"tags":[],"featured":false,"available":true,"happyHour":false}
          ]}
        ]}
        """#)
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": cookie], body: freedMenuBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.DELETE, "api/uploads/dup.jpg") { res in
            XCTAssertEqual(res.status, .unauthorized, "deleting an upload requires a logged-in employee")
        }
        try app.test(.DELETE, "api/uploads/dup.jpg", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .noContent)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))

        try app.test(.DELETE, "api/uploads/dup.jpg", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .notFound, "already deleted")
        }

        try app.test(.DELETE, "api/uploads/..%2F..%2Fetc%2Fpasswd", headers: ["Cookie": cookie]) { res in
            // Vapor's router rejects the encoded ".." segments before this
            // route's own ".." guard ever runs — still blocked either way.
            XCTAssertEqual(res.status, .forbidden, "path traversal attempt")
        }
    }

    func testUploadInfoReportsSizeAndUploaderThenRequiresLoginAndRealFile() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        // A real (if tiny) 1x1 PNG — the info endpoint shells out to
        // ImageMagick's `identify` for dimensions, which needs actual image
        // bytes to decode, not placeholder text.
        let pngBytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let boundary = "test-boundary"
        var body = ByteBuffer()
        body.writeString("--\(boundary)\r\n")
        body.writeString("Content-Disposition: form-data; name=\"image\"; filename=\"test.png\"\r\n")
        body.writeString("Content-Type: image/png\r\n\r\n")
        body.writeBytes(pngBytes)
        body.writeString("\r\n--\(boundary)--\r\n")

        var uploadedURL: String?
        try app.test(
            .POST, "api/upload",
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)", "Cookie": cookie],
            body: body
        ) { res in
            XCTAssertEqual(res.status, .ok)
            let decoded = try res.content.decode(UploadResponse.self)
            uploadedURL = decoded.url
        }
        guard let url = uploadedURL, let filename = url.split(separator: "/").last else {
            return XCTFail("expected an upload URL back")
        }

        try app.test(.GET, "api/uploads/\(filename)/info") { res in
            XCTAssertEqual(res.status, .unauthorized, "photo details require a logged-in employee")
        }

        try app.test(.GET, "api/uploads/\(filename)/info", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let info = try res.content.decode(UploadInfo.self)
            XCTAssertEqual(info.sizeBytes, pngBytes.count)
            XCTAssertEqual(info.uploadedByName, "Admin", "should record whoever was logged in at upload time")
            XCTAssertNotNil(info.uploadedAt)
            // Dimensions depend on ImageMagick's `identify` being installed —
            // present in the deployed container (see Dockerfile) but not
            // guaranteed in every dev/CI environment, so only check shape,
            // not the exact 1x1 value, when it's actually available.
            if let width = info.width, let height = info.height {
                XCTAssertEqual(width, 1)
                XCTAssertEqual(height, 1)
            }
        }

        try app.test(.GET, "api/uploads/does-not-exist.png/info", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .notFound)
        }
    }

    func testMenuItemPatchAutoAwardsStaffRewardPoints() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let menuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana","lastUpdated":"now","categories":[
          {"section":"menu","name":"Rolls","note":null,"items":[
            {"id":"item-1","name":"Volcano Roll","description":null,"price":null,"images":[],"tags":[],"featured":false,"available":true,"happyHour":false}
          ]}
        ]}
        """#)
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": cookie], body: menuBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        // Adds this item's first-ever photo (bounty rate, 50 pts), sets a
        // price (10 pts), and marks it featured (10 pts) — 70 points total.
        let patchBody = ByteBuffer(string: #"""
        {"name":"Volcano Roll","description":null,"price":18,"images":["/uploads/a.jpg"],"tags":[],"featured":true,"available":true,"happyHour":false}
        """#)
        try app.test(.PATCH, "api/menu/items/item-1", headers: ["Content-Type": "application/json", "Cookie": cookie], body: patchBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.GET, "api/staff-rewards/me", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let status = try res.content.decode(StaffRewardStatus.self)
            // photo_bounty (50) + price (10) + special (10) = 70.
            XCTAssertEqual(status.points, 70)
        }
    }

    func testStaffRewardsAwardAndRedeemRequireAdmin() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let awardBody = ByteBuffer(string: #"{"staffId":"admin1","category":"social","note":"Instagram post"}"#)
        try app.test(.POST, "api/staff-rewards/award", headers: ["Content-Type": "application/json"], body: awardBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/staff-rewards/award", headers: ["Content-Type": "application/json", "Cookie": cookie], body: awardBody) { res in
            XCTAssertEqual(res.status, .ok)
            let status = try res.content.decode(StaffRewardStatus.self)
            XCTAssertEqual(status.points, 30, "social = 30 points")
        }

        try app.test(.GET, "api/staff-rewards") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.GET, "api/staff-rewards", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let cards = try res.content.decode([StaffRewardCard].self)
            XCTAssertEqual(cards.count, 1)
        }

        let redeemBody = ByteBuffer(string: #"{"catalogItemId":"roll-or-appetizer","note":null}"#)
        try app.test(.POST, "api/staff-rewards/admin1/redeem", headers: ["Content-Type": "application/json"], body: redeemBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/staff-rewards/admin1/redeem", headers: ["Content-Type": "application/json", "Cookie": cookie], body: redeemBody) { res in
            XCTAssertEqual(res.status, .badRequest, "only 30 points so far, needs 100 for the default reward")
        }
    }

    func testUpdateDisplayNameRequiresAdminAndFixesATypo() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        var userId: String?
        let createBody = ByteBuffer(string: #"{"username":"dayna","displayName":"Dana","password":"12345","role":"employee"}"#)
        try app.test(.POST, "api/users", headers: ["Content-Type": "application/json", "Cookie": cookie], body: createBody) { res in
            XCTAssertEqual(res.status, .ok)
            userId = try res.content.decode(StaffUserPublic.self).id
        }
        guard let id = userId else { return XCTFail("expected a created user id") }

        let renameBody = ByteBuffer(string: #"{"displayName":"Dayna"}"#)
        try app.test(.POST, "api/users/\(id)/display-name", headers: ["Content-Type": "application/json"], body: renameBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/users/\(id)/display-name", headers: ["Content-Type": "application/json", "Cookie": cookie], body: renameBody) { res in
            XCTAssertEqual(res.status, .ok)
            let updated = try res.content.decode(StaffUserPublic.self)
            XCTAssertEqual(updated.displayName, "Dayna")
        }
    }

    func testStaffCanLogOtherActivityInstantlyButNotAutoDetectedOrSocialCategories() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let logBody = ByteBuffer(string: #"{"category":"other","note":"Helped set up the patio"}"#)
        try app.test(.POST, "api/staff-rewards/log", headers: ["Content-Type": "application/json"], body: logBody) { res in
            XCTAssertEqual(res.status, .unauthorized, "logging your own activity still requires being logged in")
        }
        try app.test(.POST, "api/staff-rewards/log", headers: ["Content-Type": "application/json", "Cookie": cookie], body: logBody) { res in
            XCTAssertEqual(res.status, .ok)
            let status = try res.content.decode(StaffRewardStatus.self)
            XCTAssertEqual(status.points, 20, "other = 20 points, credited instantly")
        }

        let claimedPhotoBody = ByteBuffer(string: #"{"category":"photo","note":"totally added a photo, trust me"}"#)
        try app.test(.POST, "api/staff-rewards/log", headers: ["Content-Type": "application/json", "Cookie": cookie], body: claimedPhotoBody) { res in
            XCTAssertEqual(res.status, .badRequest, "photo/price/special/event can only be earned by actually doing the edit")
        }

        let claimedSocialBody = ByteBuffer(string: #"{"category":"social","note":"trust me"}"#)
        try app.test(.POST, "api/staff-rewards/log", headers: ["Content-Type": "application/json", "Cookie": cookie], body: claimedSocialBody) { res in
            XCTAssertEqual(res.status, .badRequest, "social posts go through the request/review queue instead of instant self-report")
        }
    }

    func testSocialRequestNeedsALinkAndOnlyCreditsPointsOnceApproved() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let emptyLinkBody = ByteBuffer(string: #"{"link":"","note":null}"#)
        try app.test(.POST, "api/staff-rewards/social-requests", headers: ["Content-Type": "application/json", "Cookie": cookie], body: emptyLinkBody) { res in
            XCTAssertEqual(res.status, .badRequest, "a link is required")
        }

        var requestId: String?
        let submitBody = ByteBuffer(string: #"{"link":"https://instagram.com/p/abc123","note":"New roll post"}"#)
        try app.test(.POST, "api/staff-rewards/social-requests", headers: ["Content-Type": "application/json"], body: submitBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/staff-rewards/social-requests", headers: ["Content-Type": "application/json", "Cookie": cookie], body: submitBody) { res in
            XCTAssertEqual(res.status, .ok)
            let request = try res.content.decode(StaffSocialRequest.self)
            XCTAssertEqual(request.status, "pending")
            requestId = request.id
        }
        guard let id = requestId else { return XCTFail("expected a request id") }

        // No points yet — still pending.
        try app.test(.GET, "api/staff-rewards/me", headers: ["Cookie": cookie]) { res in
            let status = try res.content.decode(StaffRewardStatus.self)
            XCTAssertEqual(status.points, 0)
        }

        try app.test(.GET, "api/staff-rewards/social-requests") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.GET, "api/staff-rewards/social-requests", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let requests = try res.content.decode([StaffSocialRequest].self)
            XCTAssertEqual(requests.count, 1)
        }

        let approveBody = ByteBuffer(string: #"{"approve":true}"#)
        try app.test(.POST, "api/staff-rewards/social-requests/\(id)/review", headers: ["Content-Type": "application/json"], body: approveBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/staff-rewards/social-requests/\(id)/review", headers: ["Content-Type": "application/json", "Cookie": cookie], body: approveBody) { res in
            XCTAssertEqual(res.status, .ok)
            let request = try res.content.decode(StaffSocialRequest.self)
            XCTAssertEqual(request.status, "approved")
        }

        try app.test(.GET, "api/staff-rewards/me", headers: ["Cookie": cookie]) { res in
            let status = try res.content.decode(StaffRewardStatus.self)
            XCTAssertEqual(status.points, 30, "approval credits the social point value")
        }

        // Reviewing again should fail — it's already been decided.
        try app.test(.POST, "api/staff-rewards/social-requests/\(id)/review", headers: ["Content-Type": "application/json", "Cookie": cookie], body: approveBody) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
    }

    func testRewardCatalogRequiresLoginToViewAndAdminToEdit() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/staff-rewards/catalog") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.GET, "api/staff-rewards/catalog", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let items = try res.content.decode([RewardCatalogItem].self)
            XCTAssertTrue(items.contains { $0.id == "roll-or-appetizer" && $0.pointCost == 1000 })
            XCTAssertTrue(items.contains { $0.id == "bandana" && $0.pointCost == 1000 })
            XCTAssertTrue(items.contains { $0.id == "tshirt" && $0.pointCost == 2500 })
            XCTAssertTrue(items.contains { $0.id == "hat" && $0.pointCost == 5000 })
        }

        let newCatalogBody = ByteBuffer(string: #"[{"id":"hat","name":"Ohana Hat","pointCost":750}]"#)
        try app.test(.PUT, "api/staff-rewards/catalog", headers: ["Content-Type": "application/json"], body: newCatalogBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.PUT, "api/staff-rewards/catalog", headers: ["Content-Type": "application/json", "Cookie": cookie], body: newCatalogBody) { res in
            XCTAssertEqual(res.status, .ok)
            let items = try res.content.decode([RewardCatalogItem].self)
            XCTAssertEqual(items, [RewardCatalogItem(id: "hat", name: "Ohana Hat", pointCost: 750)])
        }
    }

    func testPointValuesRequireLoginToViewAndAdminToEdit() throws {
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/staff-rewards/point-values") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.GET, "api/staff-rewards/point-values", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let values = try res.content.decode([String: Int].self)
            XCTAssertEqual(values, StaffRewardsStore.defaultPointValues)
        }

        let newValuesBody = ByteBuffer(string: #"{"photo":99,"photo_bounty":150,"price":10,"special":10,"event":35,"other":20,"social":30}"#)
        try app.test(.PUT, "api/staff-rewards/point-values", headers: ["Content-Type": "application/json"], body: newValuesBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.PUT, "api/staff-rewards/point-values", headers: ["Content-Type": "application/json", "Cookie": cookie], body: newValuesBody) { res in
            XCTAssertEqual(res.status, .ok)
            let values = try res.content.decode([String: Int].self)
            XCTAssertEqual(values["photo"], 99)
        }

        // A manual award for "photo" should now reflect the saved override.
        let awardBody = ByteBuffer(string: #"{"staffId":"admin1","category":"photo","note":null}"#)
        try app.test(.POST, "api/staff-rewards/award", headers: ["Content-Type": "application/json", "Cookie": cookie], body: awardBody) { res in
            XCTAssertEqual(res.status, .ok)
            let status = try res.content.decode(StaffRewardStatus.self)
            XCTAssertEqual(status.points, 99)
        }
    }

    func testTableMapIsPublicAndCoversAllSections() throws {
        try app.test(.GET, "api/table-map") { res in
            XCTAssertEqual(res.status, .ok)
            let entries = try res.content.decode([TableMapEntry].self)
            XCTAssertEqual(entries.count, TableMap.entries.count)
            let sections = Set(entries.map(\.section))
            XCTAssertEqual(sections, Set(TableMap.sections))
            XCTAssertEqual(Set(entries.map(\.id)), TableMap.allIds)
        }
    }

    func testEventsWriteRequiresAdmin() throws {
        let body = ByteBuffer(string: #"{"events":[]}"#)
        try app.test(.PUT, "api/events", headers: ["Content-Type": "application/json"], body: body) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
    }

    func testLoyaltyLookupIsPublicButPunchIsNot() throws {
        let lookupBody = ByteBuffer(string: #"{"phone":"2065551234"}"#)
        try app.test(.POST, "api/loyalty/lookup", headers: ["Content-Type": "application/json"], body: lookupBody) { res in
            XCTAssertEqual(res.status, .notFound, "no card exists yet for this number")
        }

        let punchBody = ByteBuffer(string: #"{"phone":"2065551234"}"#)
        try app.test(.POST, "api/loyalty/punch", headers: ["Content-Type": "application/json"], body: punchBody) { res in
            XCTAssertEqual(res.status, .unauthorized, "punching requires a logged-in employee")
        }
    }

    // The redemption cap protects program economics, so reading it is
    // public (rewards.js states it in its own copy) but changing it is
    // admin-only — a plain employee shouldn't be able to raise the ceiling
    // on what a free roll can cost.
    func testRedemptionCapIsPublicToReadButAdminOnlyToChange() throws {
        try app.test(.GET, "api/loyalty/redemption-cap") { res in
            XCTAssertEqual(res.status, .ok)
        }

        var adminCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                adminCookie = "\(name)=\(value.string)"
            }
        }
        guard let admin = adminCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let createBody = ByteBuffer(string: #"{"username":"employee1","displayName":"Employee","password":"employeepass","role":"employee"}"#)
        try app.test(.POST, "api/users", headers: ["Content-Type": "application/json", "Cookie": admin], body: createBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        var employeeCookie: String?
        try app.test(.POST, "api/auth/login", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"employee1","password":"employeepass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                employeeCookie = "\(name)=\(value.string)"
            }
        }
        guard let employee = employeeCookie else { return XCTFail("expected a session cookie from login") }

        let capBody = ByteBuffer(string: #"{"maxRedemptionPrice":15.0}"#)
        try app.test(.PUT, "api/loyalty/redemption-cap", headers: ["Content-Type": "application/json", "Cookie": employee], body: capBody) { res in
            XCTAssertEqual(res.status, .forbidden, "a plain employee shouldn't be able to change the redemption cap")
        }
        try app.test(.PUT, "api/loyalty/redemption-cap", headers: ["Content-Type": "application/json", "Cookie": admin], body: capBody) { res in
            XCTAssertEqual(res.status, .ok)
            let updated = try res.content.decode(RedemptionCapResponse.self)
            XCTAssertEqual(updated.maxRedemptionPrice, 15.0)
        }
        try app.test(.GET, "api/loyalty/redemption-cap") { res in
            let current = try res.content.decode(RedemptionCapResponse.self)
            XCTAssertEqual(current.maxRedemptionPrice, 15.0)
        }
    }

    // The whole point of the cap: a customer who racked up 10 punches on
    // cheap orders shouldn't be able to redeem against the priciest thing
    // on the menu. Confirms it end to end through the actual HTTP route.
    func testRedeemRejectsAMenuItemOverTheCapButAllowsOneUnderIt() throws {
        var adminCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                adminCookie = "\(name)=\(value.string)"
            }
        }
        guard let admin = adminCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let cap = try LoyaltyStore.shared.redemptionCap()
        let menuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana Belltown","lastUpdated":"","categories":[{"section":"sushi","name":"Rolls","items":[
            {"name":"Cheap Roll","price":\#(cap - 1)},
            {"name":"Pricey Roll","price":\#(cap + 10)}
        ]}]}
        """#)
        var cheapId: String?
        var priceyId: String?
        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": admin], body: menuBody) { res in
            XCTAssertEqual(res.status, .ok)
            let menu = try res.content.decode(Menu.self)
            cheapId = menu.categories[0].items[0].id
            priceyId = menu.categories[0].items[1].id
        }
        guard let cheapItemId = cheapId, let priceyItemId = priceyId else { return XCTFail("expected saved menu items") }

        try LoyaltyStore.shared.addPunch(phone: "2065559876", count: 10)

        try app.test(.POST, "api/loyalty/redeem", headers: ["Content-Type": "application/json", "Cookie": admin],
                      body: ByteBuffer(string: #"{"phone":"2065559876","menuItemId":"\#(priceyItemId)"}"#)) { res in
            XCTAssertEqual(res.status, .badRequest, "should reject an item priced over the cap")
        }

        try app.test(.POST, "api/loyalty/redeem", headers: ["Content-Type": "application/json", "Cookie": admin],
                      body: ByteBuffer(string: #"{"phone":"2065559876","menuItemId":"\#(cheapItemId)"}"#)) { res in
            XCTAssertEqual(res.status, .ok, "should allow an item priced at or under the cap")
            let status = try res.content.decode(LoyaltyStatus.self)
            XCTAssertEqual(status.punches, 0)
            XCTAssertEqual(status.totalRedeemed, 1)
        }
    }

    func testStaffBootstrapLoginAndSessionGatedRoute() throws {
        let bootstrapBody = ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)
        var sessionCookie: String?

        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"], body: bootstrapBody) { res in
            XCTAssertEqual(res.status, .ok)
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }

        guard let cookie = sessionCookie else {
            return XCTFail("expected a session cookie from bootstrap")
        }

        try app.test(.GET, "edit.html", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.GET, "edit.html") { res in
            XCTAssertEqual(res.status, .seeOther, "should redirect to /login without a session")
        }
    }

    func testCustomerRegisterAndLogin() throws {
        let registerBody = ByteBuffer(string: #"{"email":"guest@example.com","displayName":"Guest","password":"guestpass1"}"#)
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        let loginBody = ByteBuffer(string: #"{"email":"guest@example.com","password":"guestpass1"}"#)
        try app.test(.POST, "api/customer/login", headers: ["Content-Type": "application/json"], body: loginBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        let wrongBody = ByteBuffer(string: #"{"email":"guest@example.com","password":"wrong"}"#)
        try app.test(.POST, "api/customer/login", headers: ["Content-Type": "application/json"], body: wrongBody) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
    }

    func testCustomerDeleteAccountRequiresLoginAndActuallyErasesTheRecord() throws {
        let registerBody = ByteBuffer(string: #"{"email":"eraseme@example.com","displayName":"Erase Me","password":"erasepass1"}"#)
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.POST, "api/customer/delete-account") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        var sessionCookie: String?
        let loginBody = ByteBuffer(string: #"{"email":"eraseme@example.com","password":"erasepass1"}"#)
        try app.test(.POST, "api/customer/login", headers: ["Content-Type": "application/json"], body: loginBody) { res in
            XCTAssertEqual(res.status, .ok)
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from login") }

        try app.test(.POST, "api/customer/delete-account", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
        }

        // Erased, not just deactivated — re-registering with the same email should succeed,
        // which a deactivated (but still-present) account would block with emailTaken.
        try app.test(.POST, "api/customer/register", headers: ["Content-Type": "application/json"], body: registerBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
    }

    /// Builds a Facebook-style `signed_request`: base64url(HMAC-SHA256 of the
    /// payload) + "." + base64url(JSON payload) — mirrors what Facebook's
    /// Data Deletion callback actually sends.
    private func makeFacebookSignedRequest(userId: String, secret: String) -> String {
        func base64URLEncode(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        let payload = try! JSONSerialization.data(withJSONObject: [
            "user_id": userId, "algorithm": "HMAC-SHA256", "issued_at": Int(Date().timeIntervalSince1970),
        ])
        let payloadB64 = base64URLEncode(payload)
        let key = SymmetricKey(data: Data(secret.utf8))
        let signature = HMAC<SHA256>.authenticationCode(for: Data(payloadB64.utf8), using: key)
        return "\(base64URLEncode(Data(signature))).\(payloadB64)"
    }

    func testFacebookDataDeletionCallbackDeletesMatchingCustomer() throws {
        setenv("FACEBOOK_OAUTH_APP_SECRET", "test-secret", 1)
        defer { unsetenv("FACEBOOK_OAUTH_APP_SECRET") }

        let customer = try CustomerUserStore.shared.findOrCreateFromOAuth(
            provider: .facebook, providerId: "fb-customer-1", email: "fan@example.com", displayName: "Fan"
        )

        let signedRequest = makeFacebookSignedRequest(userId: "fb-customer-1", secret: "test-secret")
        let body = ByteBuffer(string: "signed_request=\(signedRequest)")
        try app.test(.POST, "auth/facebook/data-deletion", headers: ["Content-Type": "application/x-www-form-urlencoded"], body: body) { res in
            XCTAssertEqual(res.status, .ok)
            struct Ack: Decodable { var url: String; var confirmation_code: String }
            let ack = try res.content.decode(Ack.self)
            XCTAssertTrue(ack.url.contains("/data-deletion-status?id="))
        }

        XCTAssertThrowsError(try CustomerUserStore.shared.find(id: customer.id))
    }

    func testFacebookDataDeletionCallbackUnlinksStaffWithoutDeletingTheAccount() throws {
        setenv("FACEBOOK_OAUTH_APP_SECRET", "test-secret", 1)
        defer { unsetenv("FACEBOOK_OAUTH_APP_SECRET") }

        let staff = try UserStore.shared.create(
            username: "server1", displayName: "Server One", password: "staffpass1", role: .employee, mustChangePassword: false
        )
        try UserStore.shared.linkOAuth(id: staff.id, provider: .facebook, providerId: "fb-staff-1")

        let signedRequest = makeFacebookSignedRequest(userId: "fb-staff-1", secret: "test-secret")
        let body = ByteBuffer(string: "signed_request=\(signedRequest)")
        try app.test(.POST, "auth/facebook/data-deletion", headers: ["Content-Type": "application/x-www-form-urlencoded"], body: body) { res in
            XCTAssertEqual(res.status, .ok)
        }

        let updated = try UserStore.shared.find(id: staff.id)
        XCTAssertNil(updated.facebookId, "the Facebook link should be gone")
        XCTAssertEqual(updated.username, "server1", "the staff record itself is a real employment record, not Facebook-sourced data — it should survive")
    }

    func testFacebookDataDeletionCallbackRejectsBadSignature() throws {
        setenv("FACEBOOK_OAUTH_APP_SECRET", "test-secret", 1)
        defer { unsetenv("FACEBOOK_OAUTH_APP_SECRET") }

        let signedRequest = makeFacebookSignedRequest(userId: "someone", secret: "wrong-secret")
        let body = ByteBuffer(string: "signed_request=\(signedRequest)")
        try app.test(.POST, "auth/facebook/data-deletion", headers: ["Content-Type": "application/x-www-form-urlencoded"], body: body) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
    }

    /// Regression test for a real production bug: a failed OAuth exchange
    /// used to propagate as Vapor's raw, undecorated error response — which,
    /// hit via a full-page browser navigation with no file extension in the
    /// URL, got downloaded by the browser as "callback.json" instead of
    /// showing anything. `oauthCallbackFallback` (OAuthRoutes.swift) now
    /// catches any failure after the code/state check and redirects instead.
    /// `FACEBOOK_OAUTH_APP_ID` alone (no `_APP_SECRET`) reproduces exactly
    /// that failure shape: the authorization redirect succeeds, but the
    /// callback's token exchange throws.
    func testFacebookCallbackRedirectsInsteadOfLeakingRawErrorOnFailure() throws {
        setenv("FACEBOOK_OAUTH_APP_ID", "test-app-id", 1)
        defer { unsetenv("FACEBOOK_OAUTH_APP_ID") }

        var sessionCookie: String?
        var capturedState: String?
        try app.test(.GET, "auth/facebook/customer") { res in
            XCTAssertEqual(res.status, .seeOther)
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
            let location = res.headers.first(name: .location) ?? ""
            capturedState = URLComponents(string: location)?.queryItems?.first(where: { $0.name == "state" })?.value
        }
        guard let cookie = sessionCookie, let state = capturedState else {
            return XCTFail("expected a session cookie and an encoded state from the Facebook authorization redirect")
        }
        let encodedState = state.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? state

        try app.test(.GET, "auth/facebook/callback?code=whatever&state=\(encodedState)", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .seeOther, "a failed exchange should redirect, never leak Vapor's raw error response")
            XCTAssertEqual(res.headers.first(name: .location), "/account-login?error=oauth_failed")
            XCTAssertNotEqual(res.headers.contentType?.description, "application/json", "the whole point is that this is no longer a downloadable JSON error body")
        }
    }

    func testMenuItemEngagementTracksByItemDeviceAndClickType() throws {
        func record(item: String, clickType: String, device: String) throws {
            try app.test(
                .POST, "api/analytics/menu-item-engagement", headers: ["Content-Type": "application/json"],
                body: ByteBuffer(string: #"{"itemName":"\#(item)","clickType":"\#(clickType)","deviceId":"\#(device)"}"#)
            ) { res in
                XCTAssertEqual(res.status, .ok)
            }
        }

        // Two devices tap the photo, one of them twice — should count 3 total
        // clicks but only 2 unique devices. A third device only opens details.
        try record(item: "Poke Bowl", clickType: "photo", device: "device-a")
        try record(item: "Poke Bowl", clickType: "photo", device: "device-a")
        try record(item: "Poke Bowl", clickType: "photo", device: "device-b")
        try record(item: "Poke Bowl", clickType: "details", device: "device-c")

        // Garbage input should be silently ignored, not error — this is a
        // fire-and-forget beacon from the page, never something that should
        // surface a failure to a customer.
        try app.test(
            .POST, "api/analytics/menu-item-engagement", headers: ["Content-Type": "application/json"],
            body: ByteBuffer(string: #"{"itemName":"Poke Bowl","clickType":"bogus","deviceId":"device-d"}"#)
        ) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(
            .POST, "api/analytics/menu-item-engagement", headers: ["Content-Type": "application/json"],
            body: ByteBuffer(string: #"{"itemName":"","clickType":"photo","deviceId":"device-e"}"#)
        ) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.GET, "api/analytics/menu-item-engagement") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/analytics/menu-item-engagement", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let counts = try res.content.decode([MenuItemEngagementCount].self)
            guard let photoCount = counts.first(where: { $0.menuItemName == "Poke Bowl" && $0.clickType == "photo" }) else {
                return XCTFail("expected a photo-click entry for Poke Bowl")
            }
            XCTAssertEqual(photoCount.totalClicks, 3)
            XCTAssertEqual(photoCount.uniqueDevices, 2)

            guard let detailsCount = counts.first(where: { $0.menuItemName == "Poke Bowl" && $0.clickType == "details" }) else {
                return XCTFail("expected a details-click entry for Poke Bowl")
            }
            XCTAssertEqual(detailsCount.totalClicks, 1)
            XCTAssertEqual(detailsCount.uniqueDevices, 1)
        }
    }

    func testMenuItemTapRateCombinesImpressionsAndTaps() throws {
        func recordImpressions(_ items: [String], device: String) throws {
            let itemsJSON = items.map { #""\#($0)""# }.joined(separator: ",")
            try app.test(
                .POST, "api/analytics/menu-item-impressions", headers: ["Content-Type": "application/json"],
                body: ByteBuffer(string: #"{"itemNames":[\#(itemsJSON)],"deviceId":"\#(device)"}"#)
            ) { res in
                XCTAssertEqual(res.status, .ok)
            }
        }
        func recordTap(item: String, clickType: String, device: String) throws {
            try app.test(
                .POST, "api/analytics/menu-item-engagement", headers: ["Content-Type": "application/json"],
                body: ByteBuffer(string: #"{"itemName":"\#(item)","clickType":"\#(clickType)","deviceId":"\#(device)"}"#)
            ) { res in
                XCTAssertEqual(res.status, .ok)
            }
        }

        // "Volcano Roll": shown to 2 devices, tapped once (by one of them) — tap rate 1/2.
        try recordImpressions(["Volcano Roll", "Rainbow Roll"], device: "device-a")
        try recordImpressions(["Volcano Roll"], device: "device-b")
        try recordTap(item: "Volcano Roll", clickType: "details", device: "device-a")

        // "Rainbow Roll": shown once, never tapped — tap rate 0, not nil, since it *was* shown.
        // "Never Shown Special": tapped without ever having a recorded impression — tap rate nil.
        try recordTap(item: "Never Shown Special", clickType: "photo", device: "device-c")

        // A batch with no deviceId should no-op rather than error — same
        // fire-and-forget contract as the single-event endpoint.
        try app.test(
            .POST, "api/analytics/menu-item-impressions", headers: ["Content-Type": "application/json"],
            body: ByteBuffer(string: #"{"itemNames":["Volcano Roll"]}"#)
        ) { res in
            XCTAssertEqual(res.status, .ok)
        }

        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.GET, "api/analytics/menu-item-tap-rate", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            let rates = try res.content.decode([MenuItemTapRate].self)

            guard let volcano = rates.first(where: { $0.menuItemName == "Volcano Roll" }) else {
                return XCTFail("expected a Volcano Roll entry")
            }
            XCTAssertEqual(volcano.impressions, 2)
            XCTAssertEqual(volcano.taps, 1)
            XCTAssertEqual(volcano.tapRate ?? -1, 0.5, accuracy: 0.0001)

            guard let rainbow = rates.first(where: { $0.menuItemName == "Rainbow Roll" }) else {
                return XCTFail("expected a Rainbow Roll entry")
            }
            XCTAssertEqual(rainbow.impressions, 1)
            XCTAssertEqual(rainbow.taps, 0)
            XCTAssertEqual(rainbow.tapRate ?? -1, 0, accuracy: 0.0001)

            guard let neverShown = rates.first(where: { $0.menuItemName == "Never Shown Special" }) else {
                return XCTFail("expected a Never Shown Special entry")
            }
            XCTAssertEqual(neverShown.impressions, 0)
            XCTAssertEqual(neverShown.taps, 1)
            XCTAssertNil(neverShown.tapRate, "an item with no recorded impressions should report a nil rate, not a misleading 0 or divide-by-zero")
        }
    }

    func testPopularItemsExcludesSoldOutAndRanksByViews() throws {
        let menuBody = ByteBuffer(string: #"""
        {"restaurant":"Ohana","lastUpdated":"now","categories":[
          {"section":"menu","name":"Rolls","note":null,"items":[
            {"name":"Volcano Roll","description":null,"price":14,"images":[],"tags":[],"featured":false,"available":true},
            {"name":"Rainbow Roll","description":null,"price":13,"images":[],"tags":[],"featured":false,"available":true},
            {"name":"Sold Out Roll","description":null,"price":12,"images":[],"tags":[],"featured":false,"available":false}
          ]}
        ]}
        """#)
        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": cookie], body: menuBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        func recordView(_ name: String, times: Int) throws {
            for _ in 0..<times {
                try app.test(.POST, "api/analytics/item-view", headers: ["Content-Type": "application/json"],
                             body: ByteBuffer(string: #"{"name":"\#(name)"}"#)) { res in
                    XCTAssertEqual(res.status, .ok)
                }
            }
        }
        try recordView("Volcano Roll", times: 3)
        try recordView("Rainbow Roll", times: 1)
        try recordView("Sold Out Roll", times: 5)

        try app.test(.GET, "api/analytics/popular-items?days=30&limit=6") { res in
            XCTAssertEqual(res.status, .ok)
            let items = try res.content.decode([MenuItem].self)
            XCTAssertEqual(items.map { $0.name }, ["Volcano Roll", "Rainbow Roll"], "sold-out item should be excluded despite having the most views")
        }
    }

    func testSwagProductsListIsPublicButSavingRequiresLogin() throws {
        try app.test(.GET, "api/swag/products") { res in
            XCTAssertEqual(res.status, .ok)
            let products = try res.content.decode([SwagProduct].self)
            XCTAssertEqual(products, [])
        }

        let body = ByteBuffer(string: #"[{"id":"p1","name":"Bandana","price":10,"images":[],"available":true}]"#)
        try app.test(.PUT, "api/swag/products", headers: ["Content-Type": "application/json"], body: body) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        var sessionCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                sessionCookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie = sessionCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.PUT, "api/swag/products", headers: ["Content-Type": "application/json", "Cookie": cookie], body: body) { res in
            XCTAssertEqual(res.status, .ok)
            let products = try res.content.decode([SwagProduct].self)
            XCTAssertEqual(products.map(\.name), ["Bandana"])
        }

        try app.test(.GET, "api/swag/products") { res in
            let products = try res.content.decode([SwagProduct].self)
            XCTAssertEqual(products.map(\.price), [10])
        }
    }

    func testSwagCheckoutRequiresSquareConfigAndValidatesTheCart() throws {
        // No SQUARE_ACCESS_TOKEN/SQUARE_LOCATION_ID in the test environment —
        // checkout-status should report unavailable, mirroring the
        // AI-extraction-status "hidden until configured" pattern.
        try app.test(.GET, "api/swag/checkout-status") { res in
            XCTAssertEqual(res.status, .ok)
            let status = try res.content.decode(SquareCheckoutStatus.self)
            XCTAssertFalse(status.available)
        }

        let checkoutBody = ByteBuffer(string: #"{"tableId":"5","items":[{"productId":"p1","quantity":1}]}"#)
        try app.test(.POST, "api/swag/checkout", headers: ["Content-Type": "application/json"], body: checkoutBody) { res in
            XCTAssertEqual(res.status, .serviceUnavailable, "checkout should refuse to start without configured Square credentials")
        }
    }

    func testSwagOrdersRequireLogin() throws {
        try app.test(.GET, "api/swag/orders") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/swag/orders/does-not-exist/deliver") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
    }

    func testSwagSquareWebhookRequiresConfiguredSecretAndSignature() throws {
        // No SQUARE_WEBHOOK_SIGNATURE_KEY in the test environment.
        try app.test(.POST, "api/swag/square-webhook", body: ByteBuffer(string: "{}")) { res in
            XCTAssertEqual(res.status, .serviceUnavailable)
        }
    }

    func testGiftCardCheckoutRequiresSquareConfigAndValidatesInput() throws {
        // No SQUARE_ACCESS_TOKEN/SQUARE_LOCATION_ID in the test environment.
        let validBody = ByteBuffer(string: #"{"amount":50,"buyerName":"Kai","buyerEmail":"kai@example.com"}"#)
        try app.test(.POST, "api/gift-cards/checkout", headers: ["Content-Type": "application/json"], body: validBody) { res in
            XCTAssertEqual(res.status, .serviceUnavailable, "checkout should refuse to start without configured Square credentials")
        }
    }

    func testGiftCardOrdersRequireLogin() throws {
        try app.test(.GET, "api/gift-cards/orders") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        try app.test(.POST, "api/gift-cards/orders/does-not-exist/fulfill") { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
    }

    func testPhotoBonusRequestRequiresAMenuItemButSocialDoesNot() throws {
        let photoWithoutItem = ByteBuffer(string: #"{"phone":"2065550100","type":"photo","content":"/uploads/x.jpg"}"#)
        try app.test(.POST, "api/loyalty/bonus-request", headers: ["Content-Type": "application/json"], body: photoWithoutItem) { res in
            XCTAssertEqual(res.status, .badRequest, "a photo claim needs a dish to publish into once approved")
        }

        let photoWithItem = ByteBuffer(string: #"{"phone":"2065550100","type":"photo","content":"/uploads/x.jpg","menuItemId":"item-1","menuItemName":"Volcano Roll"}"#)
        try app.test(.POST, "api/loyalty/bonus-request", headers: ["Content-Type": "application/json"], body: photoWithItem) { res in
            XCTAssertEqual(res.status, .ok)
            let request = try res.content.decode(BonusRequest.self)
            XCTAssertEqual(request.menuItemId, "item-1")
            XCTAssertEqual(request.menuItemName, "Volcano Roll")
        }

        let socialWithoutItem = ByteBuffer(string: #"{"phone":"2065550100","type":"social","content":"@someone"}"#)
        try app.test(.POST, "api/loyalty/bonus-request", headers: ["Content-Type": "application/json"], body: socialWithoutItem) { res in
            XCTAssertEqual(res.status, .ok, "a social tag isn't always about one specific dish, so it should stay optional")
        }
    }

    // Receipt claims exist specifically so a customer can earn a punch
    // without the table-order system being live (see the order-system-phase
    // tests below) — needs no menu item, and an approved one is worth a
    // full punch rather than the 1/10 a photo/social share earns.
    func testReceiptClaimNeedsNoMenuItemAndAwardsAFullPunchOnApproval() throws {
        let receiptBody = ByteBuffer(string: #"{"phone":"2065550200","type":"receipt","content":"/uploads/receipt.jpg"}"#)
        var requestId: String?
        try app.test(.POST, "api/loyalty/bonus-request", headers: ["Content-Type": "application/json"], body: receiptBody) { res in
            XCTAssertEqual(res.status, .ok, "a receipt claim shouldn't need a menu item")
            let request = try res.content.decode(BonusRequest.self)
            XCTAssertNil(request.menuItemId)
            requestId = request.id
        }
        guard let id = requestId else { return XCTFail("expected a created bonus request") }

        var adminCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                adminCookie = "\(name)=\(value.string)"
            }
        }
        guard let admin = adminCookie else { return XCTFail("expected a session cookie from bootstrap") }

        try app.test(.POST, "api/loyalty/bonus-requests/\(id)/review", headers: ["Content-Type": "application/json", "Cookie": admin],
                      body: ByteBuffer(string: #"{"approve":true}"#)) { res in
            XCTAssertEqual(res.status, .ok)
            let reviewed = try res.content.decode(BonusRequest.self)
            XCTAssertEqual(reviewed.pointsAwarded, 10)
        }

        try app.test(.POST, "api/loyalty/lookup", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"phone":"2065550200"}"#)) { res in
            let status = try res.content.decode(LoyaltyStatus.self)
            XCTAssertEqual(status.punches, 1)
        }
    }

    // The order-system phase decides whether the menu page's ordering UI is
    // live at all (see OrderSystemSettings.swift + menu-section.js) —
    // reading it is public, but flipping it is a whole-site rollout
    // decision, so it gets the same admin-only bar as the redemption cap.
    func testOrderSystemPhaseIsPublicToReadButAdminOnlyToChange() throws {
        try app.test(.GET, "api/order-system/phase") { res in
            XCTAssertEqual(res.status, .ok)
            let config = try res.content.decode(OrderSystemConfig.self)
            XCTAssertEqual(config.phase, .menuOnly, "should default to paused/menu-only until an admin turns ordering back on")
        }

        var adminCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                adminCookie = "\(name)=\(value.string)"
            }
        }
        guard let admin = adminCookie else { return XCTFail("expected a session cookie from bootstrap") }

        let createBody = ByteBuffer(string: #"{"username":"employee1","displayName":"Employee","password":"employeepass","role":"employee"}"#)
        try app.test(.POST, "api/users", headers: ["Content-Type": "application/json", "Cookie": admin], body: createBody) { res in
            XCTAssertEqual(res.status, .ok)
        }
        var employeeCookie: String?
        try app.test(.POST, "api/auth/login", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"employee1","password":"employeepass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                employeeCookie = "\(name)=\(value.string)"
            }
        }
        guard let employee = employeeCookie else { return XCTFail("expected a session cookie from login") }

        let phaseBody = ByteBuffer(string: #"{"phase":"fullOrdering"}"#)
        try app.test(.PUT, "api/order-system/phase", headers: ["Content-Type": "application/json", "Cookie": employee], body: phaseBody) { res in
            XCTAssertEqual(res.status, .forbidden, "a plain employee shouldn't be able to flip ordering on site-wide")
        }
        try app.test(.PUT, "api/order-system/phase", headers: ["Content-Type": "application/json", "Cookie": admin], body: phaseBody) { res in
            XCTAssertEqual(res.status, .ok)
            let updated = try res.content.decode(OrderSystemConfig.self)
            XCTAssertEqual(updated.phase, .fullOrdering)
        }
        try app.test(.GET, "api/order-system/phase") { res in
            let current = try res.content.decode(OrderSystemConfig.self)
            XCTAssertEqual(current.phase, .fullOrdering)
        }
    }

    // MARK: - entertainmentProvider role boundary

    /// Bootstraps an admin, creates one more account with the given role,
    /// logs both in, and returns their session cookies.
    func testDishShareLinkHasAPreviewAndSendsGuestsToTheDish() throws {
        try MenuStore.shared.save(Menu(restaurant: "Ohana", lastUpdated: "now", categories: [
            MenuCategory(section: "sushi", name: "Rolls", note: nil, items: [
                MenuItem(id: "volcano", name: "Volcano Roll", description: "Baked & spicy", images: ["/uploads/volcano.jpg"]),
            ]),
        ]))
        try app.test(.GET, "dish/volcano?utm_source=share&utm_campaign=dish") { res in
            XCTAssertEqual(res.status, .ok)
            let html = res.body.string
            XCTAssertTrue(html.contains(#"<meta property="og:title" content="Volcano Roll at Ohana Belltown" />"#))
            XCTAssertTrue(html.contains(#"og:description" content="Baked &amp; spicy""#))
            XCTAssertTrue(html.contains("/uploads/volcano.jpg\" />"), "the preview image is the dish photo, as an absolute URL")
            XCTAssertTrue(html.contains(#"location.replace("\/sushi?item=volcano&utm_source=share&utm_campaign=dish")"#)
                          || html.contains(#"location.replace("/sushi?item=volcano&utm_source=share&utm_campaign=dish")"#),
                          "a person is sent to the dish on its own menu page, keeping the share tags")
        }
        try app.test(.GET, "dish/not-a-dish") { res in
            XCTAssertEqual(res.status, .seeOther)
            XCTAssertEqual(res.headers.first(name: .location), "/menu")
        }
    }

    func testDealPageShowsTheDealAndItsDishes() throws {
        try MenuStore.shared.save(Menu(restaurant: "Ohana", lastUpdated: "now", categories: [
            MenuCategory(section: "menu", name: "Pupus", note: nil, items: [MenuItem(id: "spam-musubi", name: "Spam Musubi")]),
        ]))
        var data = DailySpecialsStore.shared.get()
        let musubi = try XCTUnwrap(data.specials.first { $0.title == "Musubi Monday" })
        data.specials = data.specials.map { special in
            var special = special
            if special.id == musubi.id { special.itemNames = ["Spam Musubi"] }
            return special
        }
        try DailySpecialsStore.shared.save(data)
        try app.test(.GET, "deal/\(musubi.id)") { res in
            XCTAssertEqual(res.status, .ok)
            let html = res.body.string
            XCTAssertTrue(html.contains("<h1>Musubi Monday</h1>"))
            XCTAssertTrue(html.contains("Every Monday"))
            XCTAssertTrue(html.contains(#"href="/dish/spam-musubi""#))
            XCTAssertTrue(html.contains("og:title"))
        }
        try app.test(.GET, "deal/nope") { res in
            XCTAssertEqual(res.headers.first(name: .location), "/specials")
        }
    }

    func testEventPreviewAndCalendarFile() throws {
        let booking = try EntertainmentStore.shared.create(EntertainmentBookingRequest(
            date: "2026-12-03", startTime: "21:00", performerName: "Kimo & Friends", bio: "Slack key, ukulele", photos: ["/uploads/kimo.jpg"]
        ))
        try app.test(.GET, "event/\(booking.id)") { res in
            XCTAssertEqual(res.status, .ok)
            let html = res.body.string
            XCTAssertTrue(html.contains("DJ Night: Kimo &amp; Friends at Ohana Belltown"), "a Thursday booking is a DJ Night")
            XCTAssertTrue(html.contains("Thursday, December 3 at 9:00pm"))
            XCTAssertTrue(html.contains("/uploads/kimo.jpg"))
            XCTAssertTrue(html.contains("/entertainment/thursday"))
        }
        try app.test(.GET, "event/\(booking.id)/calendar.ics") { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.headers.contentType?.description.hasPrefix("text/calendar"), true)
            let ics = res.body.string
            XCTAssertTrue(ics.contains("DTSTART:20261204T050000Z"), "9pm Pacific (PST) is 5am UTC the next day")
            XCTAssertTrue(ics.contains("DTEND:20261204T080000Z"))
            XCTAssertTrue(ics.contains("SUMMARY:DJ Night: Kimo & Friends at Ohana Belltown"))
            XCTAssertTrue(ics.contains("DESCRIPTION:Slack key\\, ukulele"), "commas are escaped in .ics text")
            XCTAssertTrue(ics.contains("\r\nEND:VCALENDAR\r\n"))
        }
        try app.test(.GET, "event/nope/calendar.ics") { XCTAssertEqual($0.status, .notFound) }
        try app.test(.GET, "event/nope") { XCTAssertEqual($0.headers.first(name: .location), "/entertainment") }
    }

    func testALinkWithoutAPhotoPreviewsWithYoshi() throws {
        let booking = try EntertainmentStore.shared.create(EntertainmentBookingRequest(
            date: "2026-12-04", startTime: "21:00", performerName: "DJ Kai", bio: nil, photos: []
        ))
        try app.test(.GET, "event/\(booking.id)") { res in
            XCTAssertTrue(res.body.string.contains(#"<meta property="og:image" content="https://www.ohanasushigrill.com/images/og-yoshi.png" />"#))
        }
    }

    func testDeadLinksGetYoshisLostPageButAPIsAndFilesDont() throws {
        let browser: HTTPHeaders = ["Accept": "text/html,application/xhtml+xml"]
        try app.test(.GET, "no-such-page", headers: browser) { res in
            XCTAssertEqual(res.status, .notFound)
            XCTAssertTrue(res.body.string.contains("Ho brah, dis page stay lost!"))
        }
        try app.test(.GET, "entertainment/someday", headers: browser) { res in
            XCTAssertEqual(res.status, .notFound)
            XCTAssertTrue(res.body.string.contains("dis page stay lost"), "a route's own not-found gets the page too")
        }
        try app.test(.GET, "api/no-such-thing", headers: browser) { res in
            XCTAssertEqual(res.status, .notFound)
            XCTAssertFalse(res.body.string.contains("dis page stay lost"))
        }
        try app.test(.GET, "images/no-such.png", headers: browser) { res in
            XCTAssertEqual(res.status, .notFound)
            XCTAssertFalse(res.body.string.contains("dis page stay lost"))
        }
        try app.test(.GET, "no-such-page") { res in
            XCTAssertEqual(res.status, .notFound)
            XCTAssertFalse(res.body.string.contains("dis page stay lost"), "only browsers asking for a page")
        }
    }

    func testRewardsEmailsGoToVerifiedMembersWithYoshi() throws {
        let (registered, token) = try CustomerUserStore.shared.register(email: "leilani@example.com", displayName: "Leilani Kahale", password: "password123")
        _ = try CustomerUserStore.shared.updateLoyaltyPhone(id: registered.id, phone: "(206) 555-0142")
        XCTAssertNil(CustomerUserStore.shared.findVerified(loyaltyPhone: "2065550142"), "not until they verify their email")
        _ = try CustomerUserStore.shared.verify(token: token)
        let member = try XCTUnwrap(CustomerUserStore.shared.findVerified(loyaltyPhone: "206-555-0142"))
        XCTAssertEqual(member.email, "leilani@example.com")

        let birthday = LoyaltyEmails.birthday(for: member)
        XCTAssertEqual(birthday.subject, "Happy birthday from Ohana, Leilani! 🎂")
        XCTAssertTrue(birthday.text.contains("bonus punch"))
        XCTAssertTrue(birthday.html.contains("https://www.ohanasushigrill.com/images/yoshi.png"))
        XCTAssertTrue(birthday.html.contains("Happy birthday, brah!"))

        let reward = LoyaltyEmails.rewardReady(for: member)
        XCTAssertTrue(reward.subject.hasPrefix("Leilani, your free roll is ready"))
        XCTAssertTrue(reward.text.contains("/sushi"))

        let tricky = LoyaltyEmails.message(subject: "s", heading: "<b>Hi</b>", paragraphs: ["Tom & Jerry"], button: ("Go", "https://x.test/?a=1&b=2"))
        XCTAssertTrue(tricky.html.contains("&lt;b&gt;Hi&lt;/b&gt;"))
        XCTAssertTrue(tricky.html.contains("Tom &amp; Jerry"))
    }

    func testGuestPhotoWallNeedsApprovalConsentAndStaff() throws {
        let (admin, _) = try makeAdminAndSecondAccount(username: "wall", password: "password123", role: "employee")
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        func claim(consent: Bool) throws -> String {
            var id: String?
            let body = #"{"phone":"2065550300","type":"photo","content":"/uploads/plate.jpg","menuItemId":"x","menuItemName":"Loco Moco","featureConsent":\#(consent)}"#
            try app.test(.POST, "api/loyalty/bonus-request", headers: json, body: ByteBuffer(string: body)) { res in
                XCTAssertEqual(res.status, .ok)
                id = try res.content.decode(BonusRequest.self).id
            }
            return try XCTUnwrap(id)
        }
        let consented = try claim(consent: true)
        let declined = try claim(consent: false)
        let staff: HTTPHeaders = ["Content-Type": "application/json", "Cookie": admin]
        let show = ByteBuffer(string: #"{"show":true}"#)

        try app.test(.POST, "api/loyalty/bonus-requests/\(consented)/wall", headers: json, body: show) { res in
            XCTAssertEqual(res.status, .unauthorized, "only staff choose what goes on the page")
        }
        try app.test(.POST, "api/loyalty/bonus-requests/\(consented)/wall", headers: staff, body: show) { res in
            XCTAssertEqual(res.status, .badRequest, "not before it's approved")
        }
        for id in [consented, declined] {
            try app.test(.POST, "api/loyalty/bonus-requests/\(id)/review", headers: staff, body: ByteBuffer(string: #"{"approve":true}"#)) {
                XCTAssertEqual($0.status, .ok)
            }
        }
        try app.test(.POST, "api/loyalty/bonus-requests/\(declined)/wall", headers: staff, body: show) { res in
            XCTAssertEqual(res.status, .badRequest, "not without the guest's OK")
        }
        try app.test(.POST, "api/loyalty/bonus-requests/\(consented)/wall", headers: staff, body: show) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/guest-photos") { res in
            XCTAssertEqual(res.status, .ok)
            let photos = try res.content.decode([GuestWallPhoto].self)
            XCTAssertEqual(photos.map(\.url), ["/uploads/plate.jpg"])
            XCTAssertEqual(photos.first?.dish, "Loco Moco")
            XCTAssertFalse(res.body.string.contains("2065550300"), "the public wall never shows the guest's phone")
        }
        try app.test(.POST, "api/loyalty/bonus-requests/\(consented)/wall", headers: staff, body: ByteBuffer(string: #"{"show":false}"#)) {
            XCTAssertEqual($0.status, .ok)
        }
        try app.test(.GET, "api/guest-photos") { res in
            XCTAssertEqual(try res.content.decode([GuestWallPhoto].self).count, 0)
        }
    }

    func testInstagramPostsAreStaffPickedAndCleanedUp() throws {
        XCTAssertEqual(InstagramPostsData.permalink("https://www.instagram.com/p/DAbc123_x/?igsh=xyz"), "https://www.instagram.com/p/DAbc123_x/")
        XCTAssertEqual(InstagramPostsData.permalink("https://instagram.com/ohanabelltown/reel/C9zz/"), "https://www.instagram.com/reel/C9zz/")
        XCTAssertNil(InstagramPostsData.permalink("https://example.com/p/abc/"))
        XCTAssertNil(InstagramPostsData.permalink("https://www.instagram.com/ohanabelltown/"))

        let body = ByteBuffer(string: #"{"posts":["https://www.instagram.com/p/AAA/?igsh=1","https://www.instagram.com/p/AAA/"]}"#)
        try app.test(.PUT, "api/instagram-posts", headers: ["Content-Type": "application/json"], body: body) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }
        let (admin, _) = try makeAdminAndSecondAccount(username: "insta", password: "password123", role: "employee")
        let staff: HTTPHeaders = ["Content-Type": "application/json", "Cookie": admin]
        try app.test(.PUT, "api/instagram-posts", headers: staff, body: body) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/instagram-posts") { res in
            XCTAssertEqual(try res.content.decode(InstagramPostsData.self).posts, ["https://www.instagram.com/p/AAA/"], "tracking tags dropped, duplicates merged")
        }
        try app.test(.PUT, "api/instagram-posts", headers: staff, body: ByteBuffer(string: #"{"posts":["https://evil.example/p/x"]}"#)) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
    }

    private func makeAdminAndSecondAccount(username: String, password: String, role: String) throws -> (admin: String, other: String) {
        var adminCookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"admin-\#(username)","displayName":"Admin","password":"adminpass123"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                adminCookie = "\(name)=\(value.string)"
            }
        }
        guard let admin = adminCookie else { XCTFail("expected a session cookie from bootstrap"); return ("", "") }

        let createBody = ByteBuffer(string: #"{"username":"\#(username)","displayName":"\#(username)","password":"\#(password)","role":"\#(role)"}"#)
        try app.test(.POST, "api/users", headers: ["Content-Type": "application/json", "Cookie": admin], body: createBody) { res in
            XCTAssertEqual(res.status, .ok)
        }

        var otherCookie: String?
        try app.test(.POST, "api/auth/login", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"username":"\#(username)","password":"\#(password)"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                otherCookie = "\(name)=\(value.string)"
            }
        }
        guard let other = otherCookie else { XCTFail("expected a session cookie from login"); return ("", "") }
        return (admin, other)
    }

    // A representative sample across every staff area — menu, table orders,
    // loyalty (customer PII), waitlist (customer phone numbers), swag,
    // gift cards, staff rewards — confirming requireStaffAccess actually
    // rejects this role at the API level, not just on the HTML page.
    func testEntertainmentProviderBlockedFromOtherStaffRoutes() throws {
        let (admin, dj) = try makeAdminAndSecondAccount(username: "dj1", password: "djpass123", role: "entertainmentProvider")

        let getEndpoints: [String] = [
            "api/table-orders/dashboard", "api/loyalty/customers", "api/waitlist",
            "api/swag/orders", "api/gift-cards/orders", "api/staff-rewards/catalog",
            "api/customer/birthdays-upcoming",
        ]
        for path in getEndpoints {
            try app.test(.GET, path, headers: ["Cookie": dj]) { res in
                XCTAssertEqual(res.status, .forbidden, "\(path) should reject an entertainmentProvider")
            }
            try app.test(.GET, path, headers: ["Cookie": admin]) { res in
                XCTAssertNotEqual(res.status, .forbidden, "\(path) should still allow an admin")
            }
        }

        try app.test(.PUT, "api/menu", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"categories":[]}"#)) { res in
            XCTAssertEqual(res.status, .forbidden, "menu editing must stay blocked for an entertainmentProvider")
        }
    }

    // The inverse of the above — the one feature this role exists for, plus
    // its own account fields, must keep working.
    func testEntertainmentProviderAllowedOnEntertainmentBookingsAndOwnAccount() throws {
        let (_, dj) = try makeAdminAndSecondAccount(username: "dj2", password: "djpass123", role: "entertainmentProvider")

        try app.test(.GET, "api/entertainment", headers: ["Cookie": dj]) { res in
            XCTAssertEqual(res.status, .ok)
        }

        let inWindowDate = dateString(daysFromToday: 14)
        var createdId: String?
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"date":"\#(inWindowDate)","performerName":"DJ Flow","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
            createdId = try res.content.decode(EntertainmentBooking.self).id
        }
        XCTAssertNotNil(createdId)

        try app.test(.POST, "api/account/change-password", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"currentPassword":"djpass123","newPassword":"newdjpass123"}"#)) { res in
            XCTAssertEqual(res.status, .ok, "an entertainmentProvider must still be able to manage their own account")
        }
    }

    // Page-level check — serveStaffPage's own allowlist, separate from the
    // API-level requireStaffAccess checks above.
    func testEntertainmentProviderPageAccessAllowlist() throws {
        let (_, dj) = try makeAdminAndSecondAccount(username: "dj3", password: "djpass123", role: "entertainmentProvider")

        for page in ["edit.html", "table-orders-admin.html", "loyalty-admin.html", "swag-admin.html", "waitlist-admin.html"] {
            try app.test(.GET, page, headers: ["Cookie": dj]) { res in
                XCTAssertEqual(res.status, .forbidden, "\(page) should be blocked for an entertainmentProvider")
            }
        }
        for page in ["entertainment-admin.html", "account.html", "change-password.html", "help.html"] {
            try app.test(.GET, page, headers: ["Cookie": dj]) { res in
                XCTAssertEqual(res.status, .ok, "\(page) should stay reachable for an entertainmentProvider")
            }
        }
    }

    // The 60-day booking window, exercised over real HTTP rather than
    // calling EntertainmentStore directly (see EntertainmentStoreTests for
    // the pure date-math unit tests) — this confirms the route handlers
    // actually apply the check to the request's role, not just that the
    // underlying math is correct.
    func testEntertainmentProviderBookingWindowEnforcedOverHTTP() throws {
        let (employee, dj) = try makeAdminAndSecondAccount(username: "dj4", password: "djpass123", role: "entertainmentProvider")

        let tooFar = dateString(daysFromToday: 90)
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"date":"\#(tooFar)","performerName":"Too Far Out","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .forbidden)
        }

        // An admin/employee books something outside the DJ's own window...
        var farEntryId: String?
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": employee],
                      body: ByteBuffer(string: #"{"date":"\#(tooFar)","performerName":"Booked By Staff","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
            farEntryId = try res.content.decode(EntertainmentBooking.self).id
        }
        guard let id = farEntryId else { return XCTFail("expected an id") }

        // ...and the DJ account can't touch it either way, even though it
        // didn't create it.
        try app.test(.PUT, "api/entertainment/\(id)", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"date":"\#(tooFar)","performerName":"Hijacked","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .forbidden)
        }
        try app.test(.DELETE, "api/entertainment/\(id)", headers: ["Cookie": dj]) { res in
            XCTAssertEqual(res.status, .forbidden)
        }

        // A DJ's own in-window booking can't be dragged outside the window either.
        let inWindow = dateString(daysFromToday: 10)
        var ownEntryId: String?
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"date":"\#(inWindow)","performerName":"DJ Flow","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
            ownEntryId = try res.content.decode(EntertainmentBooking.self).id
        }
        guard let ownId = ownEntryId else { return XCTFail("expected an id") }
        try app.test(.PUT, "api/entertainment/\(ownId)", headers: ["Content-Type": "application/json", "Cookie": dj],
                      body: ByteBuffer(string: #"{"date":"\#(tooFar)","performerName":"DJ Flow","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .forbidden, "moving an own in-window booking out past 60 days should still be rejected")
        }

        // Admin/employee accounts have no window restriction at all.
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": employee],
                      body: ByteBuffer(string: #"{"date":"\#(tooFar)","performerName":"No Limit For Staff","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
        }
    }

    // A booking's night is derived from its date, so /entertainment/<day>
    // only ever needs one query param to find the right subset — this
    // confirms the route actually applies EntertainmentStore.weekday(of:)
    // rather than, say, returning everything regardless of the filter.
    func testUpcomingEntertainmentFiltersByWeekdayQueryParam() throws {
        // Computed relative to "today" (not hardcoded) so this test can't
        // rot into the past the way an earlier version of it did — a
        // hardcoded date stops being "upcoming" the moment it passes.
        let wednesdayDate = nextDate(forWeekday: "wednesday")
        let thursdayDate = nextDate(forWeekday: "thursday")

        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json"],
                      body: ByteBuffer(string: #"{"date":"\#(wednesdayDate)","performerName":"Wednesday Act","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .unauthorized)
        }

        let (admin, _) = try makeAdminAndSecondAccount(username: "booker1", password: "bookerpass1", role: "employee")
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": admin],
                      body: ByteBuffer(string: #"{"date":"\#(wednesdayDate)","performerName":"Wednesday Act","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.POST, "api/entertainment", headers: ["Content-Type": "application/json", "Cookie": admin],
                      body: ByteBuffer(string: #"{"date":"\#(thursdayDate)","performerName":"Thursday Act","photos":[]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
        }

        try app.test(.GET, "api/entertainment/upcoming?weekday=wednesday") { res in
            let bookings = try res.content.decode([EntertainmentBooking].self)
            XCTAssertEqual(bookings.map(\.performerName), ["Wednesday Act"])
        }
        try app.test(.GET, "api/entertainment/upcoming?weekday=thursday") { res in
            let bookings = try res.content.decode([EntertainmentBooking].self)
            XCTAssertEqual(bookings.map(\.performerName), ["Thursday Act"])
        }
        try app.test(.GET, "api/entertainment/upcoming?weekday=friday") { res in
            let bookings = try res.content.decode([EntertainmentBooking].self)
            XCTAssertTrue(bookings.isEmpty)
        }
        // No filter at all returns everything, unfiltered.
        try app.test(.GET, "api/entertainment/upcoming") { res in
            let bookings = try res.content.decode([EntertainmentBooking].self)
            XCTAssertEqual(Set(bookings.map(\.performerName)), ["Wednesday Act", "Thursday Act"])
        }
    }

    // Each of the 7 nights gets its own public page at a known URL; anything
    // else under /entertainment/ should 404, not silently serve the template.
    func testEntertainmentNightPagesServeForValidWeekdaysOnly() throws {
        for weekday in ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"] {
            try app.test(.GET, "entertainment/\(weekday)") { res in
                XCTAssertEqual(res.status, .ok, "/entertainment/\(weekday) should serve the shared night page")
            }
        }
        try app.test(.GET, "entertainment/someday") { res in
            XCTAssertEqual(res.status, .notFound)
        }
        try app.test(.GET, "entertainment/Wednesday") { res in
            XCTAssertEqual(res.status, .notFound, "the route match is case-sensitive lowercase, matching the JSON weekday values")
        }
    }

    private func dateString(daysFromToday: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let date = calendar.date(byAdding: .day, value: daysFromToday, to: calendar.startOfDay(for: Date()))!
        return formatter.string(from: date)
    }

    /// The next "yyyy-MM-dd" (today or later) that falls on the given
    /// weekday name — used instead of a hardcoded date so a test comparing
    /// against "upcoming" bookings can't rot into the past the way a fixed
    /// literal date eventually does.
    private func nextDate(forWeekday weekday: String) -> String {
        for offset in 0...7 {
            let candidate = dateString(daysFromToday: offset)
            if EntertainmentStore.weekday(of: candidate) == weekday {
                return candidate
            }
        }
        fatalError("no matching weekday found within a week — should never happen")
    }

    // MARK: Staff preview isolation and the admin daily briefing

    private func bootstrapAdminCookie() throws -> String {
        var cookie: String?
        try app.test(.POST, "api/auth/bootstrap", headers: ["Content-Type": "application/json"],
                     body: ByteBuffer(string: #"{"username":"admin1","displayName":"Admin","password":"adminpass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first {
                cookie = "\(name)=\(value.string)"
            }
        }
        guard let cookie else { throw Abort(.internalServerError, reason: "no session cookie from bootstrap") }
        return cookie
    }

    func testStaffPreviewScanIsNotCountedButCarriesThePreviewFlag() throws {
        let admin = try bootstrapAdminCookie()
        try app.test(.GET, "scan?table=7&staffPreview=1", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .seeOther)
            XCTAssertTrue(res.headers.first(name: .location)?.contains("staffPreview=1") == true, "the preview flag rides along to the menu")
        }
        // Without a staff login the flag is ignored: it can't be used to hide real scans.
        try app.test(.GET, "scan?table=8&staffPreview=1") { res in
            XCTAssertFalse(res.headers.first(name: .location)?.contains("staffPreview=1") == true)
        }
        try app.test(.GET, "api/analytics/summary?days=1", headers: ["Cookie": admin]) { res in
            let summary = try res.content.decode(AnalyticsSummary.self)
            XCTAssertNil(summary.qrScans.first { $0.table == "7" }, "a signed-in staff preview is not a scan")
            XCTAssertEqual(summary.qrScans.first { $0.table == "8" }?.count, 1, "a guest adding staffPreview=1 still counts")
        }
    }

    func testStaffPreviewCannotPlaceTableOrders() throws {
        let body = ByteBuffer(string: #"{"tableId":"7","itemName":"Spam Musubi"}"#)
        try app.test(.POST, "api/table-orders", headers: [
            "Content-Type": "application/json",
            "Referer": "https://www.ohanasushigrill.com/menu?staffPreview=1&table=7",
        ], body: body) { res in
            XCTAssertEqual(res.status, .forbidden)
        }
        // Control: the same order without the preview Referer is accepted and shows up for staff.
        try app.test(.POST, "api/table-orders", headers: ["Content-Type": "application/json"],
                     body: ByteBuffer(string: #"{"tableId":"7","itemName":"Poke Bowl"}"#)) { res in
            XCTAssertEqual(res.status, .ok)
        }
        try app.test(.GET, "api/table-orders/dashboard", headers: ["Cookie": try bootstrapAdminCookie()]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertTrue(res.body.string.contains("Poke Bowl"))
            XCTAssertFalse(res.body.string.contains("Spam Musubi"), "the preview order was never queued for staff")
        }
    }

    func testDailyBriefingIsAdminOnlyAndNotCached() throws {
        try app.test(.GET, "api/reports/daily") { res in
            XCTAssertTrue([.unauthorized, .forbidden].contains(res.status), "signed-out visitors get nothing")
        }
        let admin = try bootstrapAdminCookie()
        try app.test(.POST, "api/users", headers: ["Content-Type": "application/json", "Cookie": admin],
                     body: ByteBuffer(string: #"{"username":"employee1","displayName":"Employee","password":"employeepass","role":"employee"}"#)) { res in
            XCTAssertEqual(res.status, .ok)
        }
        var employee: String?
        try app.test(.POST, "api/auth/login", headers: ["Content-Type": "application/json"],
                     body: ByteBuffer(string: #"{"username":"employee1","password":"employeepass"}"#)) { res in
            if let cookies = res.headers.setCookie?.all, let (name, value) = cookies.first { employee = "\(name)=\(value.string)" }
        }
        try app.test(.GET, "api/reports/daily", headers: ["Cookie": employee ?? ""]) { res in
            XCTAssertEqual(res.status, .forbidden, "employees don't see the business briefing")
        }
        try app.test(.GET, "api/reports/daily", headers: ["Cookie": admin]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.headers.first(name: .cacheControl), "no-store")
            XCTAssertNotNil(try? JSONSerialization.jsonObject(with: Data(res.body.string.utf8)), "returns JSON")
        }
    }

    // MARK: Daily video report

    func testDailyReportFailedRenderIsRecordedAndStillHasItsPage() async throws {
        setenv("DAILY_REPORT_TOOL", tempDir.appendingPathComponent("missing-render.py").path, 1)
        defer { unsetenv("DAILY_REPORT_TOOL") }
        let record = await DailyReportJob.buildNow(app)
        XCTAssertEqual(record?.status, "failed")
        XCTAssertFalse(record?.error?.isEmpty ?? true)
        let day = try XCTUnwrap(record?.day)
        XCTAssertTrue(FileManager.default.fileExists(atPath: DailyReportStore.shared.directory(for: day).appendingPathComponent("report.json").path))
        let token = try XCTUnwrap(record?.token)
        try await app.test(.GET, "r/\(token)") { res async in
            XCTAssertEqual(res.status, .ok)
            XCTAssertTrue(res.body.string.contains("couldn't be built"))
        }
    }

    func testDailyReportLinksArePrivateEscapedAndExpire() throws {
        let day = "2026-12-26"
        let directory = DailyReportStore.shared.directory(for: day)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var report = DailyReportBuilder.build(inputs: DailyReportInputs(), now: Date())
        report.topViewed = [DailyReportDish(name: "<b>Spam & Eggs</b>", count: 3, detail: "3 tables opened it", image: nil)]
        try JSONEncoder().encode(report).write(to: directory.appendingPathComponent("report.json"))
        try Data("fake video".utf8).write(to: directory.appendingPathComponent("report.mp4"))
        try DailyReportStore.shared.upsert(DailyReportRecord(day: day, token: "good-token", status: "built", error: nil, builtAt: "x",
                                                              emailedAt: nil, expiresAt: "2999-01-01T00:00:00Z", seconds: 90))
        try DailyReportStore.shared.upsert(DailyReportRecord(day: "2026-11-01", token: "old-token", status: "built", error: nil, builtAt: "x",
                                                              emailedAt: nil, expiresAt: "2026-12-01T00:00:00Z", seconds: 90))
        try app.test(.GET, "r/good-token") { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.headers.first(name: .cacheControl), "no-store")
            XCTAssertEqual(res.headers.first(name: "X-Robots-Tag"), "noindex, nofollow")
            XCTAssertTrue(res.body.string.contains("&lt;b&gt;Spam &amp; Eggs&lt;/b&gt;"))
            XCTAssertFalse(res.body.string.contains("<b>Spam"))
            XCTAssertTrue(res.body.string.contains("/r/good-token/report.mp4"))
        }
        try app.test(.GET, "r/good-token/report.mp4") { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertEqual(res.headers.first(name: .cacheControl), "no-store")
        }
        try app.test(.GET, "r/good-token/report.json") { res in XCTAssertEqual(res.status, .notFound) }
        try app.test(.GET, "r/nope") { res in XCTAssertEqual(res.status, .notFound) }
        try app.test(.GET, "r/old-token") { res in XCTAssertEqual(res.status, .notFound) }
        try app.test(.GET, "r/old-token/report.mp4") { res in XCTAssertEqual(res.status, .notFound) }
    }

    func testDailyReportAdminRoutes() throws {
        try app.test(.GET, "api/daily-reports") { res in XCTAssertTrue([.unauthorized, .forbidden].contains(res.status)) }
        try app.test(.POST, "api/daily-reports/build") { res in XCTAssertTrue([.unauthorized, .forbidden].contains(res.status)) }
        let cookie = try bootstrapAdminCookie()
        try app.test(.GET, "api/daily-reports", headers: ["Cookie": cookie]) { res in
            XCTAssertEqual(res.status, .ok)
            XCTAssertTrue(res.body.string.contains("\"enabled\":true"))
        }
        try app.test(.PUT, "api/daily-reports/settings", headers: ["Cookie": cookie, "Content-Type": "application/json"],
                     body: ByteBuffer(string: #"{"enabled":true,"recipients":["not an email"]}"#)) { res in
            XCTAssertEqual(res.status, .badRequest)
        }
        try app.test(.PUT, "api/daily-reports/settings", headers: ["Cookie": cookie, "Content-Type": "application/json"],
                     body: ByteBuffer(string: #"{"enabled":false,"recipients":[" Owner@Example.com "]}"#)) { res in
            XCTAssertEqual(res.status, .ok)
        }
        XCTAssertEqual(DailyReportStore.shared.settings(), DailyReportSettings(enabled: false, recipients: ["owner@example.com"]))
    }

    func testTableHelpReachesStaffAndClearsOnDone() throws {
        let (admin, employee) = try makeAdminAndSecondAccount(username: "help", password: "password123", role: "employee")
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        let ask = ByteBuffer(string: #"{"table":"84","kind":"check"}"#)
        try app.test(.GET, "api/service-requests/available") { XCTAssertFalse(try $0.content.decode(ServiceRequestAvailability.self).available) }
        try app.test(.POST, "api/service-requests", headers: json, body: ask) { XCTAssertEqual($0.status, .serviceUnavailable) }

        try app.test(.GET, "api/service-requests/open") { XCTAssertEqual($0.status, .unauthorized) }
        try app.test(.GET, "api/service-requests/open", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .ok) }
        try app.test(.GET, "api/service-requests/available") { XCTAssertTrue(try $0.content.decode(ServiceRequestAvailability.self).available) }

        var id = ""
        try app.test(.POST, "api/service-requests", headers: json, body: ask) { res in
            XCTAssertEqual(res.status, .created)
            id = try res.content.decode(ServiceRequestStatus.self).id
        }
        try app.test(.POST, "api/service-requests", headers: json, body: ByteBuffer(string: #"{"table":"nope","kind":"check"}"#)) {
            XCTAssertEqual($0.status, .badRequest)
        }
        try app.test(.GET, "api/service-requests/\(id)") { XCTAssertEqual(try $0.content.decode(ServiceRequestStatus.self).status, "open") }
        try app.test(.GET, "api/service-requests/open", headers: ["Cookie": employee]) { res in
            let open = try res.content.decode([OpenServiceRequest].self)
            XCTAssertEqual(open.map(\.table), ["84"])
            XCTAssertEqual(open.first?.section, "deck")
            XCTAssertEqual(open.first?.label, "The check")
        }
        try app.test(.POST, "api/service-requests/\(id)/done") { XCTAssertEqual($0.status, .unauthorized) }
        try app.test(.POST, "api/service-requests/\(id)/done", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .ok) }
        try app.test(.GET, "api/service-requests/\(id)") { XCTAssertEqual(try $0.content.decode(ServiceRequestStatus.self).status, "done") }

        let off = ByteBuffer(string: #"{"enabled":false}"#)
        try app.test(.PUT, "api/service-requests/settings", headers: ["Content-Type": "application/json", "Cookie": employee], body: off) {
            XCTAssertEqual($0.status, .forbidden)
        }
        try app.test(.PUT, "api/service-requests/settings", headers: ["Content-Type": "application/json", "Cookie": admin], body: off) {
            XCTAssertEqual($0.status, .ok)
        }
        try app.test(.GET, "api/service-requests/available") { XCTAssertFalse(try $0.content.decode(ServiceRequestAvailability.self).available) }
    }

    func testLowRatingFromATableAlertsStaffUntilHandled() throws {
        let (_, employee) = try makeAdminAndSecondAccount(username: "unhappy", password: "password123", role: "employee")
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        try app.test(.GET, "api/service-requests/open", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .ok) }
        let cases: [(String, Bool)] = [
            (#"{"category":"service","rating":2,"message":"Waited 30 min for drinks","table":"84","contactEmail":"sad@example.com"}"#, true),
            (#"{"category":"food","rating":1,"message":"From home","contactEmail":"x@example.com"}"#, false),
            (#"{"category":"food","rating":5,"message":"Great","table":"85"}"#, false),
            (#"{"category":"food","rating":1,"message":"Made-up table","table":"999"}"#, false),
        ]
        for (body, alerted) in cases {
            try app.test(.POST, "api/feedback", headers: json, body: ByteBuffer(string: body)) { res in
                XCTAssertEqual(try res.content.decode(FeedbackReceipt.self).managerAlerted, alerted, body)
            }
        }
        try app.test(.GET, "api/feedback/unhappy-alerts") { XCTAssertEqual($0.status, .unauthorized) }
        var id = ""
        try app.test(.GET, "api/feedback/unhappy-alerts", headers: ["Cookie": employee]) { res in
            let alerts = try res.content.decode([UnhappyGuestAlert].self)
            XCTAssertEqual(alerts.map(\.table), ["84"])
            XCTAssertEqual(alerts.first?.message, "Waited 30 min for drinks")
            XCTAssertFalse(res.body.string.contains("sad@example.com"), "staff phones never see the guest's email")
            id = alerts.first?.id ?? ""
        }
        try app.test(.POST, "api/feedback/\(id)/alert-handled", headers: ["Cookie": employee]) { XCTAssertEqual($0.status, .ok) }
        try app.test(.GET, "api/feedback/unhappy-alerts", headers: ["Cookie": employee]) {
            XCTAssertTrue(try $0.content.decode([UnhappyGuestAlert].self).isEmpty)
        }
    }

    func testVisitsCountDeviceLanguages() throws {
        let json: HTTPHeaders = ["Content-Type": "application/json"]
        for body in [
            #"{"source":"qr","landing":"/menu","language":"es-mx"}"#,
            #"{"source":"qr","landing":"/menu","language":"en-US"}"#,
            #"{"source":"google","landing":"/","language":"es-MX"}"#,
            #"{"source":"direct","landing":"/","language":"<b>"}"#,
        ] {
            try app.test(.POST, "api/analytics/visit", headers: json, body: ByteBuffer(string: body)) { XCTAssertEqual($0.status, .ok) }
        }
        AnalyticsStore.shared.flush()
        let summary = try AnalyticsStore.shared.summary(days: 1)
        XCTAssertEqual(summary.languages.first, LabelCount(label: "es-MX", count: 2))
        XCTAssertEqual(Set(summary.languages.map(\.label)), ["es-MX", "en-US", "unknown"])
        XCTAssertEqual(Set(summary.qrLanguages.map(\.label)), ["es-MX", "en-US"])
    }

}


struct DefaultUserAgentMiddleware: AsyncMiddleware {
    static let phone = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        if request.headers.first(name: .userAgent) == nil {
            request.headers.replaceOrAdd(name: .userAgent, value: Self.phone)
        }
        return try await next.respond(to: request)
    }
}
