import Vapor

struct PhoneRequest: Content {
    var phone: String
}

struct LoyaltyReferralRequest: Content {
    var phone: String
    var referrerPhone: String
}

struct RedeemRequest: Content {
    var phone: String
    var menuItemId: String
}

struct RedemptionCapRequest: Content {
    var maxRedemptionPrice: Double
}

struct RedemptionCapResponse: Content {
    var maxRedemptionPrice: Double
}

struct BonusClaimRequest: Content {
    var phone: String
    var type: String
    var content: String
    var note: String?
    var menuItemId: String?
    var menuItemName: String?
    /// "OK to show my photo on Ohana's website."
    var featureConsent: Bool?
}

struct WallToggleRequest: Content {
    var show: Bool
}

struct BonusReviewRequest: Content {
    var approve: Bool
}

struct TableOrderRequest: Content {
    var tableId: String
    var itemName: String
    var itemId: String?
    var section: String?
    var modifiers: [String]?
    var deviceId: String?
}

struct CancelOrderRequest: Content {
    var reason: String?
}

struct TableOrdersDashboard: Content {
    var needsEntry: [TableOrderEntry]
    var awaitingDelivery: [TableOrderEntry]
    var readyCount: Int
}

struct StaffRewardAwardRequest: Content {
    var staffId: String
    var category: String
    var note: String?
}

struct StaffRewardSelfReportRequest: Content {
    var category: String
    var note: String?
}

struct StaffRewardRedeemRequest: Content {
    var catalogItemId: String
    var note: String?
}

struct StaffSocialRequestSubmission: Content {
    var link: String
    var note: String?
}

struct StaffRewardReviewRequest: Content {
    var approve: Bool
}

struct FeedbackSubmission: Content {
    var category: String
    var rating: Int?
    var message: String
    var page: String?
    var contactEmail: String?
    /// The table from the QR card, when sent during a table visit.
    var table: String?
}

/// What the guest gets back: their submission, and whether a manager was
/// told right away (a low rating from a table while staff are listening).
struct FeedbackReceipt: Content {
    var id: String
    var managerAlerted: Bool
}

struct FeedbackUnacknowledgedCount: Content {
    var count: Int
}

struct CompetitorUnreviewedPhotoCount: Content {
    var count: Int
}

struct MarkPhotoReviewedRequest: Content {
    var url: String
}

struct CompetitorRestaurantSelectionRequest: Content {
    var name: String
    var placeId: String
    var address: String?
}

struct CompetitorPhotoInboxRequest: Content {
    var url: String
}

struct CompetitorPhotoInboxEntry: Content {
    var url: String
    var addedAt: String
    var uploadedByName: String?
}

struct WaitlistJoinRequest: Content {
    var name: String
    var phone: String
    var partySize: Int
    var note: String?
}

struct ItemViewRequest: Content {
    var name: String
    var table: String?
}

struct ScanLatencyRequest: Content {
    var seconds: Double
}

struct ScanSessionRequest: Content {
    var seconds: Double
}

struct SearchQueryRequest: Content {
    var query: String
}

struct ScrollDepthRequest: Content {
    var section: String
    var buckets: [Int]
}

struct MenuItemEngagementRequest: Content {
    var itemName: String
    var clickType: String
    var deviceId: String?
}

struct QRVisitEventRequest: Content {
    var visitId: String
    var deviceId: String
    var type: String
    var table: String?
    var source: String?
    var page: String?
    var itemName: String?
    var query: String?
    var resultCount: Int?
}

struct PosStatusResponse: Content {
    var apiConfigured: Bool
    var partnerKeySet: Bool
    var lastSync: PosSyncStatus?
}

struct PosSyncRequest: Content {
    var from: String?
    var to: String?
}

struct PosOrderRow: Content {
    var order: PosOrderBrief
    var id: String
    var source: String
    var table: String?
    var room: String?
    var onFloorMap: Bool
    var qrVisits: Int
}

struct WaitlistSeatRequest: Content {
    var table: String
}

struct PageviewRequest: Content {
    var path: String
}

struct SiteVisitRequest: Content {
    var source: String
    var landing: String
    var campaign: String?
    var deviceId: String?
    /// `navigator.language`.
    var language: String?
}

struct SiteActionRequest: Content {
    var action: String
    var page: String
    var source: String?
}

struct MenuItemImpressionsRequest: Content {
    var itemNames: [String]
    var deviceId: String?
}

struct DwellRequest: Content {
    var path: String
    var seconds: Double
}

struct MenuItemUpdateRequest: Content {
    var name: String
    var description: String?
    var price: Double?
    var images: [String]
    var tags: [String]
    var featured: Bool
    var available: Bool
    var happyHour: Bool
    var modifiers: [MenuItemModifier]?
    var choiceGroups: [MenuItemChoiceGroup]?
    var requiresModifierSelection: Bool?
    /// Nil leaves the item's scan-popup pitch as it is (older editor
    /// pages don't send it); an empty string clears it.
    var scanPitch: String?
    /// Nil leaves it as it is (older editor pages don't send it).
    var lateNight: Bool?
}

func routes(_ app: Application) throws {
    registerDailyReportRoutes(app)
    registerServiceRequestRoutes(app)
    try registerAuthRoutes(app)
    try registerCustomerAuthRoutes(app)
    try registerOAuthRoutes(app)

    app.get("healthz") { _ in "ok" }

    // QR-code smart landing: sends whoever scans the table-card straight to
    // Happy Hour during the window, otherwise the full menu. A per-table QR
    // also carries a `table` id, which rides along on the redirect so the
    // menu page can show a per-item Order button tied to that table.
    app.get("scan") { req in
        let isHappyHourCard = req.query[String.self, at: "hh"] == "1"
        let now = BusinessHoursCalculator.build(data: BusinessHoursStore.shared.get()).now
        var target = scanLanding(isHappyHourCard: isHappyHourCard, happyHourNow: now.happyHourNow, barOnly: now.open && !now.kitchenOpen)

        // Recorded here, not on whatever page it redirects to — this fires
        // on every real QR scan regardless of what the guest does next
        // (browse only, or actually place an order), which is the only way
        // to report "which tables are using the QR menu" at all: an
        // order-based report misses everyone who scanned and just browsed.
        let scannedTable = req.query[String.self, at: "table"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        // Link previews of a QR URL and staff testing a card aren't scans.
        if !(req.query[String.self, at: "staffPreview"] == "1" && (try? requireStaffAccess(req)) != nil) && !shouldSkipAnalytics(req) {
            AnalyticsStore.shared.recordQRScan(
                table: (scannedTable?.isEmpty ?? true) ? AnalyticsStore.genericScanLabel : scannedTable!,
                destination: target == "/happy-hour" ? "happy-hour" : target == "/drinks" ? "drinks" : "menu"
            )
        }

        // `qr=1` tells the visit tracker in nav.js that this page load is a
        // fresh scan (it strips the flag from the address bar right away, so
        // a reload doesn't count as another scan).
        var queryParts: [String] = ["qr=1"]
        if req.query[String.self, at: "staffPreview"] == "1", (try? requireStaffAccess(req)) != nil {
            queryParts.append("staffPreview=1")
        }
        if isHappyHourCard {
            queryParts.append("card=hh")
        }
        if let table = scannedTable, !table.isEmpty,
           let encoded = table.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            queryParts.append("table=\(encoded)")
        }
        // The front-door "browse the menu while you wait" QR — real prices,
        // still no table, so no ordering UI unlocks. See getPriceViewFlag()
        // in menu-section.js.
        if req.query[String.self, at: "prices"] == "1" {
            queryParts.append("prices=1")
        }
        target += "?" + queryParts.joined(separator: "&")
        return req.redirect(to: target, redirectType: .normal)
    }

    // The restaurant's hours, worked out for right now — see BusinessHours.swift.
    app.get("api", "hours") { _ throws -> BusinessHoursPublic in
        let specials = (try? MenuStore.shared.get().categories.flatMap(\.items).filter { $0.featured && $0.available != false }.map(\.name)) ?? []
        var seen = Set<String>()
        var hours = BusinessHoursCalculator.build(
            data: BusinessHoursStore.shared.get(), specials: specials.filter { seen.insert($0).inserted }
        )
        hours.todayDeals = DailySpecialsStore.shared.publicView().today
        hours.reservationsEnabled = ReservationStore.shared.getSettings().enabled
        return hours
    }

    // Shareable dish and deal pages with link previews — see SharePages.swift.
    app.get("dish", ":id") { req throws -> Response in
        guard let id = req.parameters.get("id"), let location = try? MenuStore.shared.findItem(id: id) else {
            return req.redirect(to: "/menu")
        }
        return SharePages.dish(location, id: id, query: req.url.query)
    }

    app.get("deal", ":id") { req throws -> Response in
        guard let id = req.parameters.get("id"),
              let deal = DailySpecialsStore.shared.get().specials.first(where: { $0.id == id && $0.active }) else {
            return req.redirect(to: "/specials")
        }
        return SharePages.deal(deal, menu: try? MenuStore.shared.get())
    }

    // A performer's night: share preview and .ics calendar entry.
    app.get("event", ":id") { req throws -> Response in
        guard let id = req.parameters.get("id"),
              let booking = try EntertainmentStore.shared.all().first(where: { $0.id == id }) else {
            return req.redirect(to: "/entertainment")
        }
        return SharePages.event(booking, query: req.url.query)
    }

    app.get("event", ":id", "calendar.ics") { req throws -> Response in
        guard let id = req.parameters.get("id"),
              let booking = try EntertainmentStore.shared.all().first(where: { $0.id == id }),
              let response = SharePages.calendar(booking) else {
            throw Abort(.notFound)
        }
        return response
    }

    // Day-of-week deals (Musubi Monday, Taco Tuesday) — see DailySpecials.swift.
    app.get("api", "daily-specials") { _ -> DailySpecialsPublic in
        DailySpecialsStore.shared.publicView()
    }

    app.get("api", "daily-specials", "edit") { req throws -> DailySpecialsData in
        try requireAdmin(req)
        return DailySpecialsStore.shared.get()
    }

    app.put("api", "daily-specials") { req throws -> DailySpecialsData in
        try requireAdmin(req)
        return try DailySpecialsStore.shared.save(try req.content.decode(DailySpecialsData.self))
    }

    // "Latest on Instagram" on the home page (InstagramPosts.swift).
    app.get("api", "instagram-posts") { _ -> InstagramPostsData in
        InstagramPostsStore.shared.get()
    }

    app.put("api", "instagram-posts") { req throws -> InstagramPostsData in
        _ = try requireStaffAccess(req)
        return try InstagramPostsStore.shared.save(try req.content.decode(InstagramPostsData.self))
    }

    // What /hours-admin.html edits.
    app.get("api", "hours", "edit") { req throws -> BusinessHoursData in
        try requireAdmin(req)
        return BusinessHoursStore.shared.get()
    }

    app.put("api", "hours") { req throws -> BusinessHoursData in
        try requireAdmin(req)
        return try BusinessHoursStore.shared.save(try req.content.decode(BusinessHoursData.self))
    }

    app.get("api", "menu") { _ throws -> Menu in
        try MenuStore.shared.get()
    }

    app.put("api", "menu") { req throws -> Menu in
        try requireStaffAccess(req)
        let incoming = try req.content.decode(Menu.self)
        return try MenuStore.shared.save(incoming)
    }

    // Reusable add-on definitions staff pick from when adding a modifier to
    // any item, instead of retyping the same name/price every time.
    app.get("api", "additions-catalog") { req throws -> [AdditionCatalogItem] in
        try requireStaffAccess(req)
        return try MenuStore.shared.additionsCatalog()
    }

    app.put("api", "additions-catalog") { req throws -> [AdditionCatalogItem] in
        try requireStaffAccess(req)
        let items = try req.content.decode([AdditionCatalogItem].self)
        return try MenuStore.shared.saveAdditionsCatalog(items)
    }

    // One-click "scan the menu for add-ons already written into item
    // descriptions" — seeds the shared catalog and adds matching modifiers
    // to whichever known items don't already have them. Idempotent.
    app.post("api", "menu", "seed-additions") { req throws -> SeedAdditionsResult in
        try requireStaffAccess(req)
        return try MenuStore.shared.seedCommonAdditions()
    }

    app.get("api", "menu", "items", ":id") { req throws -> MenuItemLocation in
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        return try MenuStore.shared.findItem(id: id)
    }

    app.on(.PATCH, "api", "menu", "items", ":id") { req throws -> MenuItem in
        let staff = try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let body = try req.content.decode(MenuItemUpdateRequest.self)
        let before = try? MenuStore.shared.findItem(id: id).item
        let updated = try MenuStore.shared.updateItem(id: id) { item in
            item.name = body.name
            item.description = body.description
            item.price = body.price
            item.images = body.images
            item.tags = body.tags
            item.featured = body.featured
            item.available = body.available
            item.modifiers = body.modifiers ?? []
            item.happyHour = body.happyHour
            item.choiceGroups = body.choiceGroups ?? []
            item.requiresModifierSelection = body.requiresModifierSelection ?? false
            if let pitch = body.scanPitch?.trimmingCharacters(in: .whitespacesAndNewlines) {
                item.scanPitch = pitch.isEmpty ? nil : String(pitch.prefix(300))
            }
            if let lateNight = body.lateNight { item.lateNight = lateNight }
        }
        StaffRewardsStore.shared.awardForMenuEdit(staffId: staff.id, before: before, after: updated)
        return updated
    }

    app.on(.DELETE, "api", "menu", "items", ":id") { req throws -> HTTPStatus in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        try MenuStore.shared.deleteItem(id: id)
        return .noContent
    }

    // maxSize raised from the original 8mb — real phone photos (especially
    // newer high-res cameras) routinely land in the 8-15mb range and were
    // getting a bare 413, which is what staff were seeing as "upload failed."
    app.on(.POST, "api", "upload", body: .collect(maxSize: "20mb")) { req async throws -> UploadResponse in
        let upload = try req.content.decode(ImageUpload.self)
        let allowedExtensions = ["jpg", "jpeg", "png", "webp", "gif", "heic", "heif"]
        let ext = (upload.image.extension ?? "").lowercased()
        guard allowedExtensions.contains(ext) else {
            throw Abort(.unsupportedMediaType, reason: "Only jpg, png, webp, gif, or heic/heif images are allowed.")
        }
        guard let data = upload.image.data.getData(
            at: upload.image.data.readerIndex,
            length: upload.image.data.readableBytes
        ) else {
            throw Abort(.badRequest)
        }
        // Shared by staff menu-photo uploads and anonymous customer
        // loyalty-bonus-claim photos — record whoever's actually logged in,
        // nil for a guest, rather than requiring login on a route customers
        // also use.
        let uploaderName = (try? currentUser(req)).flatMap { $0 }?.displayName

        // iPhones default to saving photos as HEIC, which no major browser
        // can render — convert to JPEG rather than save+link a file that
        // would just show up broken everywhere it's used.
        if ext == "heic" || ext == "heif" {
            let sourceFilename = UUID().uuidString + "." + ext
            let sourcePath = Uploads.directory + sourceFilename
            try data.write(to: URL(fileURLWithPath: sourcePath))
            let jpegFilename = UUID().uuidString + ".jpg"
            let jpegPath = Uploads.directory + jpegFilename
            let converted = try await ImageOptimizer.convertHEICToJPEG(sourcePath: sourcePath, outputPath: jpegPath, on: req.application)
            try? FileManager.default.removeItem(atPath: sourcePath)
            guard converted else {
                throw Abort(.unprocessableEntity, reason: "This photo couldn't be converted — try a JPEG or PNG instead.")
            }
            UploadMetadataStore.shared.record(filename: jpegFilename, uploadedByName: uploaderName)
            return UploadResponse(url: "/uploads/\(jpegFilename)")
        }

        let filename = UUID().uuidString + "." + ext
        let path = Uploads.directory + filename
        try data.write(to: URL(fileURLWithPath: path))
        if ImageOptimizer.optimizableExtensions.contains(ext) {
            try await ImageOptimizer.optimize(at: path, on: req.application)
        }
        UploadMetadataStore.shared.record(filename: filename, uploadedByName: uploaderName)
        return UploadResponse(url: "/uploads/\(filename)")
    }

    app.get("uploads", ":filename") { req async throws -> Response in
        guard let filename = req.parameters.get("filename"), !filename.contains("..") else {
            throw Abort(.badRequest)
        }
        // `?w=480` / `?w=960` serve a resized copy (see UploadVariants);
        // anything else, or a file that can't be resized, gets the original.
        var path = Uploads.directory + filename
        // A deleted or never-uploaded photo is a 404, not the 500 that
        // streaming a missing file would otherwise produce.
        guard FileManager.default.fileExists(atPath: path) else {
            throw Abort(.notFound)
        }
        if let width = req.query[Int.self, at: "w"],
           let variant = await UploadVariants.path(for: filename, width: width) {
            path = variant
        }
        let response = try await req.fileio.asyncStreamFile(at: path)
        // Uploads are write-once: every upload gets a fresh UUID filename and
        // is optimized before its URL is handed out, and nothing rewrites one
        // in place afterward. So browsers can keep them for good instead of
        // re-checking with the server on every view (NoCacheMiddleware
        // leaves an existing Cache-Control alone).
        if response.status == .ok || response.status == .partialContent {
            response.headers.replaceOrAdd(name: .cacheControl, value: "public, max-age=31536000, immutable")
        }
        return response
    }

    // A separate route from /api/upload rather than widening that one's size
    // limit — images should stay capped tight (20mb), video needs much more
    // room. Staff-only (unlike the photo upload, which anonymous customers
    // also use for loyalty bonus claims) since the only current caller is
    // entertainment-admin.html. Served back by the same /uploads/:filename
    // route above — Vapor's asyncStreamFile handles Range requests, so
    // <video> seeking works without any extra code.
    app.on(.POST, "api", "upload-video", body: .collect(maxSize: "200mb")) { req async throws -> UploadResponse in
        let staffUser = try requireLogin(req)
        let upload = try req.content.decode(VideoUpload.self)
        let allowedExtensions = ["mp4", "mov", "webm", "m4v"]
        let ext = (upload.video.extension ?? "").lowercased()
        guard allowedExtensions.contains(ext) else {
            throw Abort(.unsupportedMediaType, reason: "Only mp4, mov, webm, or m4v videos are allowed.")
        }
        guard let data = upload.video.data.getData(
            at: upload.video.data.readerIndex,
            length: upload.video.data.readableBytes
        ) else {
            throw Abort(.badRequest)
        }
        let filename = UUID().uuidString + "." + ext
        let path = Uploads.directory + filename
        try data.write(to: URL(fileURLWithPath: path))
        UploadMetadataStore.shared.record(filename: filename, uploadedByName: staffUser.displayName)
        return UploadResponse(url: "/uploads/\(filename)")
    }

    // Backs the click-to-preview detail panel on the menu photo editors
    // (edit.html / edit-item.html) — resolution and file size are read live
    // off the file itself (no need to store them), date/uploader come from
    // UploadMetadataStore and are simply absent for anything uploaded before
    // that store existed.
    app.get("api", "uploads", ":filename", "info") { req async throws -> UploadInfo in
        try requireStaffAccess(req)
        guard let filename = req.parameters.get("filename"), !filename.contains("..") else {
            throw Abort(.badRequest)
        }
        let path = Uploads.directory + filename
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
            throw Abort(.notFound)
        }
        let sizeBytes = (attributes[.size] as? Int) ?? 0
        let dimensions = try await ImageOptimizer.dimensions(at: path, on: req.application)
        let metadata = UploadMetadataStore.shared.entry(for: filename)
        return UploadInfo(
            filename: filename,
            sizeBytes: sizeBytes,
            width: dimensions?.width,
            height: dimensions?.height,
            uploadedAt: metadata?.uploadedAt,
            uploadedByName: metadata?.uploadedByName
        )
    }

    app.on(.DELETE, "api", "uploads", ":filename") { req throws -> HTTPStatus in
        try requireStaffAccess(req)
        guard let filename = req.parameters.get("filename"), !filename.contains("..") else {
            throw Abort(.badRequest)
        }
        // Refuse to delete a photo still in use — callers must repoint every
        // referencing menu item at a replacement first (see MenuStore.get()).
        let url = "/uploads/\(filename)"
        let menu = try MenuStore.shared.get()
        let stillReferenced = menu.categories.contains { category in
            category.items.contains { $0.images.contains(url) }
        }
        guard !stillReferenced else {
            throw Abort(.conflict, reason: "This photo is still used by a menu item — remove or repoint it first.")
        }
        let path = Uploads.directory + filename
        guard FileManager.default.fileExists(atPath: path) else {
            throw Abort(.notFound)
        }
        try FileManager.default.removeItem(atPath: path)
        return .noContent
    }

    registerPlacesPhotoRoutes(app)

    app.get("api", "events") { _ throws -> EventsList in
        try EventsStore.shared.get()
    }

    app.put("api", "events") { req throws -> EventsList in
        let admin = try requireAdmin(req)
        let beforeIds = Set((try? EventsStore.shared.get().events.map(\.id)) ?? [])
        let incoming = try req.content.decode(EventsList.self)
        let saved = try EventsStore.shared.save(incoming)
        if saved.events.contains(where: { !beforeIds.contains($0.id) }) {
            try? StaffRewardsStore.shared.award(staffId: admin.id, category: "event", note: nil, awardedBy: nil)
        }
        return saved
    }

    // Entertainment bookings, covering all 7 nights — public read (so each
    // /entertainment/<day> page can show who's playing), any logged-in staff
    // can write (not admin-only, matching menu editing/swag — booking a
    // performer isn't necessarily an admin account). Which night a booking
    // belongs to is derived from its date, not stored separately.
    app.get("api", "entertainment") { _ throws -> [EntertainmentBooking] in
        try EntertainmentStore.shared.all()
    }

    app.get("api", "entertainment", "upcoming") { req throws -> [EntertainmentBooking] in
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        let today = formatter.string(from: Date())
        let upcoming = try EntertainmentStore.shared.upcoming(from: today)
        guard let weekday = req.query[String.self, at: "weekday"]?.lowercased() else {
            return upcoming
        }
        return upcoming.filter { EntertainmentStore.weekday(of: $0.date) == weekday }
    }

    app.post("api", "entertainment") { req throws -> EntertainmentBooking in
        let user = try requireLogin(req)
        let body = try req.content.decode(EntertainmentBookingRequest.self)
        try requireWithinEntertainmentProviderWindow(user: user, dateStr: body.date)
        return try EntertainmentStore.shared.create(body)
    }

    app.put("api", "entertainment", ":id") { req throws -> EntertainmentBooking in
        let user = try requireLogin(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let body = try req.content.decode(EntertainmentBookingRequest.self)
        // Both the entry's existing date and whatever new date is being
        // moved to must fall in the window — otherwise an entertainmentProvider
        // could edit an out-of-window entry they can't see going in, or move
        // an in-window one out past their own booking horizon.
        if let existing = try EntertainmentStore.shared.all().first(where: { $0.id == id }) {
            try requireWithinEntertainmentProviderWindow(user: user, dateStr: existing.date)
        }
        try requireWithinEntertainmentProviderWindow(user: user, dateStr: body.date)
        return try EntertainmentStore.shared.update(id: id, body)
    }

    app.delete("api", "entertainment", ":id") { req throws -> HTTPStatus in
        let user = try requireLogin(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        if let existing = try EntertainmentStore.shared.all().first(where: { $0.id == id }) {
            try requireWithinEntertainmentProviderWindow(user: user, dateStr: existing.date)
        }
        try EntertainmentStore.shared.delete(id: id)
        return .ok
    }

    // Staff rewards: a punch card earned by keeping the site itself up to
    // date (photos, prices, specials on menu-item edits; new events), plus
    // manual admin grants for anything that can't be auto-detected (a
    // social media post, going above and beyond, etc.).
    app.get("api", "staff-rewards", "me") { req throws -> StaffRewardStatus in
        let staff = try requireStaffAccess(req)
        return try StaffRewardsStore.shared.status(staffId: staff.id)
    }

    app.get("api", "staff-rewards") { req throws -> [StaffRewardCard] in
        try requireAdmin(req)
        return try StaffRewardsStore.shared.allCards()
    }

    app.get("api", "staff-rewards", "events") { req throws -> [StaffRewardEvent] in
        try requireAdmin(req)
        let limit = req.query[Int.self, at: "limit"] ?? 50
        return try StaffRewardsStore.shared.recentEvents(limit: limit)
    }

    // The reward catalog — what points can actually be redeemed for. Staff
    // can see it (so they know what they're saving toward); only an admin
    // can change what's in it or set/update a point cost.
    app.get("api", "staff-rewards", "catalog") { req throws -> [RewardCatalogItem] in
        try requireStaffAccess(req)
        return try StaffRewardsStore.shared.catalog()
    }

    app.put("api", "staff-rewards", "catalog") { req throws -> [RewardCatalogItem] in
        try requireAdmin(req)
        let items = try req.content.decode([RewardCatalogItem].self)
        return try StaffRewardsStore.shared.saveCatalog(items)
    }

    // How many points each category is worth — staff can see it (it's
    // already shown throughout the rewards pages); only an admin can change it.
    app.get("api", "staff-rewards", "point-values") { req throws -> [String: Int] in
        try requireStaffAccess(req)
        return try StaffRewardsStore.shared.pointValues()
    }

    app.put("api", "staff-rewards", "point-values") { req throws -> [String: Int] in
        try requireAdmin(req)
        let values = try req.content.decode([String: Int].self)
        return try StaffRewardsStore.shared.savePointValues(values)
    }

    app.post("api", "staff-rewards", "log") { req throws -> StaffRewardStatus in
        let staff = try requireStaffAccess(req)
        let body = try req.content.decode(StaffRewardSelfReportRequest.self)
        return try StaffRewardsStore.shared.selfReport(staffId: staff.id, category: body.category, note: body.note)
    }

    // Social media posts can't be auto-detected, so instead of an instant
    // self-report they go through a request/approval queue (mirroring the
    // customer loyalty bonus-request flow above) — a link is required, and
    // no points land until an admin approves it.
    app.post("api", "staff-rewards", "social-requests") { req throws -> StaffSocialRequest in
        let staff = try requireStaffAccess(req)
        let body = try req.content.decode(StaffSocialRequestSubmission.self)
        return try StaffRewardsStore.shared.submitSocialRequest(staffId: staff.id, link: body.link, note: body.note)
    }

    app.get("api", "staff-rewards", "social-requests") { req throws -> [StaffSocialRequest] in
        try requireAdmin(req)
        return try StaffRewardsStore.shared.allSocialRequests()
    }

    app.post("api", "staff-rewards", "social-requests", ":id", "review") { req throws -> StaffSocialRequest in
        let admin = try requireAdmin(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let body = try req.content.decode(StaffRewardReviewRequest.self)
        return try StaffRewardsStore.shared.reviewSocialRequest(id: id, approve: body.approve, reviewerId: admin.id)
    }

    app.post("api", "staff-rewards", "award") { req throws -> StaffRewardStatus in
        let admin = try requireAdmin(req)
        let body = try req.content.decode(StaffRewardAwardRequest.self)
        return try StaffRewardsStore.shared.award(
            staffId: body.staffId, category: body.category, note: body.note, awardedBy: admin.id
        )
    }

    app.post("api", "staff-rewards", ":staffId", "redeem") { req throws -> StaffRewardStatus in
        try requireAdmin(req)
        guard let staffId = req.parameters.get("staffId") else { throw Abort(.badRequest) }
        let body = try req.content.decode(StaffRewardRedeemRequest.self)
        return try StaffRewardsStore.shared.redeem(staffId: staffId, catalogItemId: body.catalogItemId, note: body.note)
    }

    // Competitor menu-price comparison — entirely staff-curated (there's no
    // reliable live API for a competitor's actual published prices), admin
    // only since this is competitive pricing strategy, same gating as
    // /analytics.html itself.
    // Sources the restaurant list from Google Maps' own Nearby Search instead
    // of asking staff to type a name/address by hand — Google just doesn't
    // expose a competitor's actual menu prices, so that part still needs a
    // person to look at the competitor's own site/menu.
    app.get("api", "competitor-pricing", "nearby-restaurants") { req async throws -> [NearbyRestaurantCandidate] in
        try requireAdmin(req)
        guard let apiKey = Environment.get("GOOGLE_PLACES_API_KEY"), let placeId = Environment.get("GOOGLE_PLACE_ID") else {
            return []
        }
        let radiusMiles = req.query[Double.self, at: "radiusMiles"] ?? 3.0
        return try await CompetitorPricingStore.shared.nearbyRestaurants(client: req.client, apiKey: apiKey, placeId: placeId, radiusMiles: radiusMiles)
    }

    // The Quick Upload page's own "which restaurant am I at" picker —
    // anchored to the staff member's actual GPS position (sent by the
    // browser's geolocation API), not Ohana's fixed location like the
    // lookup above. A tight default radius since they're standing at the
    // table, not scanning the neighborhood.
    app.get("api", "competitor-pricing", "nearby-restaurants-by-location") { req async throws -> [NearbyRestaurantCandidate] in
        try requireAdmin(req)
        guard let latitude = req.query[Double.self, at: "lat"], let longitude = req.query[Double.self, at: "lng"] else {
            throw Abort(.badRequest, reason: "lat and lng are required.")
        }
        guard let apiKey = Environment.get("GOOGLE_PLACES_API_KEY") else {
            return []
        }
        let radiusMiles = req.query[Double.self, at: "radiusMiles"] ?? 0.5
        return try await CompetitorPricingStore.shared.nearbyRestaurants(
            client: req.client, apiKey: apiKey, latitude: latitude, longitude: longitude, radiusMiles: radiusMiles
        )
    }

    app.get("api", "competitor-pricing", "restaurants") { req throws -> Response in
        try requireAdmin(req)
        return try CompetitorPricingStore.shared.restaurantsResponse()
    }

    app.post("api", "competitor-pricing", "restaurants", "select") { req throws -> CompetitorRestaurant in
        try requireAdmin(req)
        let body = try req.content.decode(CompetitorRestaurantSelectionRequest.self)
        return try CompetitorPricingStore.shared.findOrCreateRestaurant(name: body.name, placeId: body.placeId, address: body.address)
    }

    app.post("api", "competitor-pricing", "restaurants", ":restaurantId", "photos") { req throws -> CompetitorRestaurant in
        try requireAdmin(req)
        let body = try req.content.decode(CompetitorPhotoInboxRequest.self)
        guard let id = req.parameters.get("restaurantId") else { throw Abort(.badRequest) }
        return try CompetitorPricingStore.shared.attachPhoto(url: body.url, restaurantId: id)
    }

    app.put("api", "competitor-pricing", "restaurants") { req throws -> Response in
        try requireAdmin(req)
        guard let revision = req.headers.first(name: "If-Match") else {
            throw Abort(.preconditionRequired, reason: "Load the restaurant list first and send its ETag in If-Match.")
        }
        let items = try req.content.decode([CompetitorRestaurant].self)
        try CompetitorPricingStore.shared.saveRestaurants(items, expectedRevision: revision)
        return try CompetitorPricingStore.shared.restaurantsResponse()
    }

    app.get("api", "competitor-pricing", "groups") { req throws -> [MenuPriceComparisonGroup] in
        try requireAdmin(req)
        return try CompetitorPricingStore.shared.groups()
    }

    app.put("api", "competitor-pricing", "groups") { req throws -> [MenuPriceComparisonGroup] in
        try requireAdmin(req)
        let items = try req.content.decode([MenuPriceComparisonGroup].self)
        return try CompetitorPricingStore.shared.saveGroups(items)
    }

    app.get("api", "competitor-pricing", "entries") { req throws -> [CompetitorPriceEntry] in
        try requireAdmin(req)
        return try CompetitorPricingStore.shared.entries()
    }

    app.put("api", "competitor-pricing", "entries") { req throws -> [CompetitorPriceEntry] in
        try requireAdmin(req)
        let items = try req.content.decode([CompetitorPriceEntry].self)
        return try CompetitorPricingStore.shared.saveEntries(items)
    }

    app.get("api", "competitor-pricing", "report") { req throws -> [CompetitorPriceReportRow] in
        try requireAdmin(req)
        return try CompetitorPricingStore.shared.report()
    }

    // Drives the site-wide staff notification badge (nav.js) telling the
    // owner there are competitor menu photos still waiting to be read
    // (by a future Claude session, or by hand) for prices/dishes.
    app.get("api", "competitor-pricing", "unreviewed-photo-count") { req throws -> CompetitorUnreviewedPhotoCount in
        try requireAdmin(req)
        return CompetitorUnreviewedPhotoCount(count: CompetitorPhotoReviewStore.shared.unreviewedCount())
    }

    app.get("api", "competitor-pricing", "photos", "unreviewed") { req throws -> [String] in
        try requireAdmin(req)
        return CompetitorPhotoReviewStore.shared.unreviewedURLs()
    }

    app.post("api", "competitor-pricing", "photos", "mark-reviewed") { req throws -> HTTPStatus in
        let user = try requireAdmin(req)
        let body = try req.content.decode(MarkPhotoReviewedRequest.self)
        CompetitorPhotoReviewStore.shared.markReviewed(url: body.url, reviewedByName: user.displayName)
        return .noContent
    }

    // The quick-capture flow: a photo taken on the spot at another
    // restaurant, uploaded (via the shared /api/upload) with no restaurant
    // chosen at all. This just registers that URL as "needs triage" — a
    // human or a future Claude session identifies the restaurant and prices
    // later, from /competitor-pricing-upload.html's inbox list or by being
    // asked directly to go through it.
    app.post("api", "competitor-pricing", "photos", "inbox") { req throws -> HTTPStatus in
        let user = try requireAdmin(req)
        let body = try req.content.decode(CompetitorPhotoInboxRequest.self)
        guard body.url.hasPrefix("/uploads/"), !body.url.contains("..") else {
            throw Abort(.badRequest)
        }
        CompetitorPhotoReviewStore.shared.recordInboxUpload(url: body.url, uploadedByName: user.displayName)
        return .noContent
    }

    app.get("api", "competitor-pricing", "photos", "inbox") { req throws -> [CompetitorPhotoInboxEntry] in
        try requireAdmin(req)
        return CompetitorPhotoReviewStore.shared.unassignedEntries().map {
            CompetitorPhotoInboxEntry(url: $0.url, addedAt: $0.entry.addedAt, uploadedByName: $0.entry.uploadedByName)
        }
    }

    // Whether ANTHROPIC_API_KEY is set — a separate credential from any
    // claude.ai chat subscription. The client uses this to decide whether
    // to show the "Extract Items with AI" button at all, same as how the
    // Apple/Facebook Sign-In buttons stay hidden until configured.
    app.get("api", "competitor-pricing", "ai-extraction-status") { req throws -> AIExtractionStatus in
        try requireAdmin(req)
        return AIExtractionStatus(available: Environment.get("ANTHROPIC_API_KEY") != nil)
    }

    app.post("api", "competitor-pricing", "extract-menu") { req async throws -> AnthropicMenuExtraction.ExtractionResult in
        try requireAdmin(req)
        guard let apiKey = Environment.get("ANTHROPIC_API_KEY") else {
            throw AnthropicMenuExtraction.ExtractionError.notConfigured
        }
        let body = try req.content.decode(MenuExtractionRequest.self)
        guard body.photoUrl.hasPrefix("/uploads/"), !body.photoUrl.contains("..") else {
            throw Abort(.badRequest)
        }
        let filename = String(body.photoUrl.dropFirst("/uploads/".count))
        let path = Uploads.directory + filename
        guard let imageData = FileManager.default.contents(atPath: path) else {
            throw Abort(.notFound, reason: "Photo not found.")
        }
        let ext = filename.split(separator: ".").last.map(String.init)?.lowercased() ?? ""
        let items = try await AnthropicMenuExtraction.extractItems(
            client: req.client, apiKey: apiKey, imageData: imageData, mediaType: AnthropicMenuExtraction.mediaType(forExtension: ext)
        )
        return AnthropicMenuExtraction.ExtractionResult(items: items)
    }

    // MARK: - Swag / Shop

    app.get("api", "swag", "products") { req throws -> [SwagProduct] in
        try SwagStore.shared.list()
    }

    app.put("api", "swag", "products") { req throws -> [SwagProduct] in
        try requireStaffAccess(req)
        let items = try req.content.decode([SwagProduct].self)
        return try SwagStore.shared.save(items)
    }

    // Whether Square's checkout credentials are set — the Shop page uses
    // this to decide whether to offer checkout at all, same "hidden until
    // configured" pattern as AI menu extraction / Apple / Facebook sign-in.
    app.get("api", "swag", "checkout-status") { req throws -> SquareCheckoutStatus in
        let accessToken = Environment.get("SQUARE_ACCESS_TOKEN")
        let locationId = Environment.get("SQUARE_LOCATION_ID")
        return SquareCheckoutStatus(available: accessToken?.isEmpty == false && locationId?.isEmpty == false)
    }

    // Creates a pending SwagOrder from the customer's cart, then a Square
    // Checkout payment link for it, and hands back the URL to redirect to.
    // Requires a scanned table (same as food ordering) so staff know where
    // to deliver it once it's paid.
    app.post("api", "swag", "checkout") { req async throws -> SwagCheckoutResponse in
        guard let accessToken = Environment.get("SQUARE_ACCESS_TOKEN"), !accessToken.isEmpty,
              let locationId = Environment.get("SQUARE_LOCATION_ID"), !locationId.isEmpty else {
            throw SwagError.checkoutNotConfigured
        }
        let body = try req.content.decode(SwagCheckoutRequest.self)
        let tableId = body.tableId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tableId.isEmpty, !body.items.isEmpty else {
            throw Abort(.badRequest, reason: "A table and at least one item are required.")
        }

        let productsById = Dictionary(uniqueKeysWithValues: try SwagStore.shared.list().map { ($0.id, $0) })
        var orderItems: [SwagOrderItem] = []
        for requested in body.items {
            guard requested.quantity > 0 else { continue }
            guard let product = productsById[requested.productId], product.available else {
                throw Abort(.badRequest, reason: "One of the items in your cart is no longer available.")
            }
            orderItems.append(SwagOrderItem(productId: product.id, name: product.name, price: product.price, quantity: requested.quantity))
        }
        guard !orderItems.isEmpty else { throw SwagError.emptyCart }

        let customerId = try? currentCustomer(req)?.id
        let order = try SwagOrdersStore.shared.createPendingOrder(tableId: tableId, customerId: customerId, items: orderItems)

        let base = PublicBaseURL.get()
        let encodedTable = tableId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? tableId
        let link = try await SquareCheckout.createPaymentLink(
            client: req.client, accessToken: accessToken, locationId: locationId, orderId: order.id,
            items: orderItems.map { SquareCheckout.LineItemInput(name: $0.name, quantity: $0.quantity, priceCents: Int(($0.price * 100).rounded())) },
            metadata: ["tableId": tableId],
            redirectURL: "\(base)/shop?table=\(encodedTable)&checkout=success"
        )
        try SwagOrdersStore.shared.attachSquareOrderId(orderId: order.id, squareOrderId: link.squareOrderId)
        return SwagCheckoutResponse(checkoutURL: link.url)
    }

    // Square calls this once a payment actually completes — this is the
    // only place a SwagOrder/GiftCardOrder gets marked "paid," never the
    // client redirect (a customer can land on the success URL without
    // actually having paid, e.g. by hitting back). Verifies the raw body
    // against Square's signature so this can't be spoofed by a random POST.
    // The notification URL used for the signature must exactly match what's
    // configured for this webhook subscription in the Square Developer
    // Dashboard. Despite the "swag" in the path, this single subscription
    // now services both Swag and Gift Card payments — Square only lets you
    // subscribe a given event type once per notification URL, and both
    // features fire the same payment.updated event, so splitting them into
    // two endpoints would just mean two webhook subscriptions to keep in
    // sync instead of one. The order id is checked against both stores;
    // whichever one actually has it wins.
    app.on(.POST, "api", "swag", "square-webhook", body: .collect(maxSize: "1mb")) { req async throws -> HTTPStatus in
        guard let signatureKey = Environment.get("SQUARE_WEBHOOK_SIGNATURE_KEY") else {
            throw Abort(.serviceUnavailable)
        }
        guard let signatureHeader = req.headers.first(name: "x-square-hmacsha256-signature") else {
            throw Abort(.badRequest)
        }
        guard let bodyBuffer = req.body.data,
              let payload = bodyBuffer.getString(at: bodyBuffer.readerIndex, length: bodyBuffer.readableBytes) else {
            throw Abort(.badRequest)
        }
        let notificationURL = "\(PublicBaseURL.get())/api/swag/square-webhook"
        guard SquareCheckout.verifyWebhookSignature(payload: payload, notificationURL: notificationURL, signatureHeader: signatureHeader, signatureKey: signatureKey) else {
            throw Abort(.unauthorized)
        }
        let event = try JSONDecoder().decode(SquareWebhookEvent.self, from: Data(payload.utf8))
        if event.type == "payment.updated", let payment = event.data.object.payment,
           payment.status == "COMPLETED", let squareOrderId = payment.order_id {
            try SwagOrdersStore.shared.markPaidIfPresent(squareOrderId: squareOrderId)
            try GiftCardOrdersStore.shared.markPaidIfPresent(squareOrderId: squareOrderId)
        }
        return .ok
    }

    app.get("api", "swag", "orders") { req throws -> [SwagOrder] in
        try requireStaffAccess(req)
        return try SwagOrdersStore.shared.all()
    }

    app.post("api", "swag", "orders", ":id", "deliver") { req throws -> SwagOrder in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        return try SwagOrdersStore.shared.markDelivered(id: id)
    }

    // MARK: - Gift Cards

    // Ohana already sells physical gift cards in person — this doesn't call
    // Square's Gift Card API to create/activate one, it just collects
    // payment online. Deliberately not tied to a table (unlike swag): most
    // gift cards are bought as a gift, not while dining in, so staff follow
    // up directly with the buyer using the contact info collected here.
    // Shares SQUARE_ACCESS_TOKEN/SQUARE_LOCATION_ID with swag checkout, so
    // reuses the same GET /api/swag/checkout-status the Shop page already
    // checks — it's really just "is Square configured," not swag-specific.
    app.post("api", "gift-cards", "checkout") { req async throws -> GiftCardCheckoutResponse in
        guard let accessToken = Environment.get("SQUARE_ACCESS_TOKEN"), !accessToken.isEmpty,
              let locationId = Environment.get("SQUARE_LOCATION_ID"), !locationId.isEmpty else {
            throw SwagError.checkoutNotConfigured
        }
        let body = try req.content.decode(GiftCardCheckoutRequest.self)
        let buyerName = body.buyerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let buyerEmail = body.buyerEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !buyerName.isEmpty, !buyerEmail.isEmpty else {
            throw Abort(.badRequest, reason: "Your name and email are required.")
        }
        guard (giftCardMinAmount...giftCardMaxAmount).contains(body.amount) else {
            throw GiftCardError.invalidAmount
        }
        let trimmedRecipientName = body.recipientName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let recipientName = (trimmedRecipientName?.isEmpty ?? true) ? nil : trimmedRecipientName
        let trimmedNote = body.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote

        let customerId = try? currentCustomer(req)?.id
        let order = try GiftCardOrdersStore.shared.createPendingOrder(
            amount: body.amount, buyerName: buyerName, buyerEmail: buyerEmail,
            recipientName: recipientName, note: note, customerId: customerId
        )

        let base = PublicBaseURL.get()
        let link = try await SquareCheckout.createPaymentLink(
            client: req.client, accessToken: accessToken, locationId: locationId, orderId: order.id,
            items: [SquareCheckout.LineItemInput(name: "Ohana Belltown Gift Card", quantity: 1, priceCents: Int((body.amount * 100).rounded()))],
            metadata: ["buyerEmail": buyerEmail],
            redirectURL: "\(base)/gift-cards?checkout=success"
        )
        try GiftCardOrdersStore.shared.attachSquareOrderId(orderId: order.id, squareOrderId: link.squareOrderId)
        return GiftCardCheckoutResponse(checkoutURL: link.url)
    }

    app.get("api", "gift-cards", "orders") { req throws -> [GiftCardOrder] in
        try requireStaffAccess(req)
        return try GiftCardOrdersStore.shared.all()
    }

    app.post("api", "gift-cards", "orders", ":id", "fulfill") { req throws -> GiftCardOrder in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        return try GiftCardOrdersStore.shared.markFulfilled(id: id)
    }

    app.post("api", "loyalty", "lookup") { req throws -> LoyaltyStatus in
        let body = try req.content.decode(PhoneRequest.self)
        return try LoyaltyStore.shared.lookup(phone: body.phone)
    }

    app.post("api", "loyalty", "referral") { req throws -> LoyaltyStatus in
        let body = try req.content.decode(LoyaltyReferralRequest.self)
        return try LoyaltyStore.shared.setReferrer(phone: body.phone, referrerPhone: body.referrerPhone)
    }

    app.post("api", "loyalty", "bonus-request") { req throws -> BonusRequest in
        let body = try req.content.decode(BonusClaimRequest.self)
        guard ["photo", "social", "receipt"].contains(body.type) else {
            throw Abort(.badRequest, reason: "type must be 'photo', 'social', or 'receipt'")
        }
        // A photo needs a dish to land in once approved; a social tag isn't
        // always about one specific dish, so it's optional there.
        if body.type == "photo" {
            guard let menuItemId = body.menuItemId, !menuItemId.isEmpty else {
                throw Abort(.badRequest, reason: "Please select which dish this photo is of.")
            }
        }
        return try LoyaltyStore.shared.submitBonusRequest(
            phone: body.phone, type: body.type, content: body.content, note: body.note,
            menuItemId: body.menuItemId, menuItemName: body.menuItemName,
            featureConsent: body.featureConsent ?? false
        )
    }

    // Staff's "Post on page" checkbox for an approved guest photo.
    app.post("api", "loyalty", "bonus-requests", ":id", "wall") { req throws -> BonusRequest in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        return try LoyaltyStore.shared.setOnWall(id: id, show: try req.content.decode(WallToggleRequest.self).show)
    }

    // The guest photo wall (Gallery and home page) — photos and dish names
    // only, never who sent them.
    app.get("api", "guest-photos") { _ throws -> [GuestWallPhoto] in
        try LoyaltyStore.shared.wallPhotos()
    }

    app.post("api", "loyalty", "punch") { req throws -> LoyaltyStatus in
        try requireStaffAccess(req)
        let body = try req.content.decode(PhoneRequest.self)
        let status = try LoyaltyStore.shared.addPunch(phone: body.phone)
        LoyaltyEmails.rewardReadyIfJustFilled(status, app: req.application)
        return status
    }

    app.post("api", "loyalty", "redeem") { req throws -> LoyaltyStatus in
        try requireStaffAccess(req)
        let body = try req.content.decode(RedeemRequest.self)
        return try LoyaltyStore.shared.redeem(phone: body.phone, menuItemId: body.menuItemId)
    }

    app.get("api", "loyalty", "redemption-cap") { req throws -> RedemptionCapResponse in
        RedemptionCapResponse(maxRedemptionPrice: try LoyaltyStore.shared.redemptionCap())
    }

    app.put("api", "loyalty", "redemption-cap") { req throws -> RedemptionCapResponse in
        try requireAdmin(req)
        let body = try req.content.decode(RedemptionCapRequest.self)
        guard body.maxRedemptionPrice > 0 else {
            throw Abort(.badRequest, reason: "Redemption cap must be greater than $0.")
        }
        return RedemptionCapResponse(maxRedemptionPrice: try LoyaltyStore.shared.setRedemptionCap(body.maxRedemptionPrice))
    }

    app.get("api", "loyalty", "customers") { req throws -> [LoyaltyCustomer] in
        try requireStaffAccess(req)
        return try LoyaltyStore.shared.allCustomers()
    }

    app.get("api", "loyalty", "bonus-requests") { req throws -> [BonusRequest] in
        try requireStaffAccess(req)
        return try LoyaltyStore.shared.allBonusRequests()
    }

    app.post("api", "loyalty", "bonus-requests", ":id", "review") { req throws -> BonusRequest in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let body = try req.content.decode(BonusReviewRequest.self)
        return try LoyaltyStore.shared.reviewBonusRequest(id: id, approve: body.approve)
    }

    app.post("api", "waitlist", "join") { req throws -> WaitlistEntry in
        let body = try req.content.decode(WaitlistJoinRequest.self)
        guard body.partySize > 0 else {
            throw Abort(.badRequest, reason: "Party size must be at least 1.")
        }
        return try WaitlistStore.shared.join(
            name: body.name, phone: body.phone, partySize: body.partySize, note: body.note
        )
    }

    // A guest's own place in line (the link they get after joining).
    app.get("waitlist", ":token") { req async throws -> Response in
        try await serveStatic(req, file: "pages/waitlist-status.html")
    }

    app.get("api", "waitlist", "guest", ":token") { req throws -> WaitlistGuestView in
        try WaitlistStore.shared.guestView(token: req.parameters.get("token") ?? "")
    }

    app.post("api", "waitlist", "guest", ":token", "leave") { req throws -> WaitlistGuestView in
        let token = req.parameters.get("token") ?? ""
        try WaitlistStore.shared.leave(token: token)
        return try WaitlistStore.shared.guestView(token: token)
    }

    app.get("api", "waitlist") { req throws -> [WaitlistEntry] in
        try requireStaffAccess(req)
        return try WaitlistStore.shared.active()
    }

    // MARK: Reservations (Reservations.swift)

    // A guest's own reservation page, from the link in their confirmation.
    app.get("reservation", ":token") { req async throws -> Response in
        try await serveStatic(req, file: "pages/reservation-manage.html")
    }

    app.get("api", "reservations", "config") { _ -> ReservationConfigPublic in
        let settings = ReservationStore.shared.getSettings()
        return ReservationConfigPublic(
            enabled: settings.enabled, maxPartyOnline: settings.maxPartyOnline,
            maxDaysAhead: settings.maxDaysAhead, today: BusinessHoursCalculator.dayKey(Date())
        )
    }

    app.get("api", "reservations", "availability") { req throws -> ReservationAvailability in
        let date = req.query[String.self, at: "date"] ?? ""
        let party = min(max(req.query[Int.self, at: "party"] ?? 2, 1), 60)
        let forStaff = req.query[String.self, at: "staff"] == "1" && (try? currentUser(req)) != nil
        if !forStaff && !ReservationStore.shared.getSettings().enabled {
            throw ReservationError.bookingOff
        }
        return ReservationStore.shared.availability(date: date, partySize: party, forStaff: forStaff)
    }

    app.post("api", "reservations") { req throws -> ReservationPublic in
        let body = try req.content.decode(ReservationBookRequest.self)
        let reservation = try ReservationStore.shared.book(body, byStaff: false)
        ReservationEmails.send(ReservationEmails.confirmation(reservation), for: reservation, app: req.application)
        return ReservationPublic(reservation)
    }

    app.get("api", "reservations", "manage", ":token") { req throws -> ReservationPublic in
        ReservationPublic(try ReservationStore.shared.find(token: req.parameters.get("token") ?? ""))
    }

    app.post("api", "reservations", "manage", ":token", "cancel") { req throws -> ReservationPublic in
        let reservation = try ReservationStore.shared.cancelByGuest(token: req.parameters.get("token") ?? "")
        ReservationEmails.send(ReservationEmails.cancelled(reservation), for: reservation, app: req.application)
        return ReservationPublic(reservation)
    }

    app.get("api", "reservations", "manage", ":token", "calendar.ics") { req throws -> Response in
        let reservation = try ReservationStore.shared.find(token: req.parameters.get("token") ?? "")
        guard let ics = ReservationEmails.calendar(reservation) else { throw Abort(.notFound) }
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "text/calendar; charset=utf-8")
        headers.add(name: .contentDisposition, value: "attachment; filename=\"ohana-reservation.ics\"")
        return Response(status: .ok, headers: headers, body: .init(string: ics))
    }

    // Staff: one day's book, the next two weeks, alerts, and changes.
    app.get("api", "reservations", "day") { req throws -> [Reservation] in
        try requireStaffAccess(req)
        return try ReservationStore.shared.list(date: req.query[String.self, at: "date"] ?? BusinessHoursCalculator.dayKey(Date()))
    }

    app.get("api", "reservations", "upcoming") { req throws -> [ReservationDaySummary] in
        try requireStaffAccess(req)
        return try ReservationStore.shared.upcoming(days: min(max(req.query[Int.self, at: "days"] ?? 14, 1), 60))
    }

    app.get("api", "reservations", "staff-summary") { req throws -> ReservationStaffSummary in
        try requireStaffAccess(req)
        return try ReservationStore.shared.staffSummary()
    }

    app.post("api", "reservations", "staff") { req throws -> Reservation in
        try requireStaffAccess(req)
        let body = try req.content.decode(ReservationBookRequest.self)
        let reservation = try ReservationStore.shared.book(body, byStaff: true)
        ReservationEmails.send(ReservationEmails.confirmation(reservation), for: reservation, app: req.application)
        return reservation
    }

    app.post("api", "reservations", ":id", "status") { req throws -> Reservation in
        try requireStaffAccess(req)
        let body = try req.content.decode(ReservationStatusRequest.self)
        var table: String? = nil
        if body.status == "seated", let raw = body.table, !raw.isEmpty {
            guard let key = PosMatching.tableKey(raw), TableMap.entries.contains(where: { $0.id == key }) else {
                throw Abort(.badRequest, reason: "Pick a table from the floor map.")
            }
            table = key
        }
        let id = req.parameters.get("id") ?? ""
        let before = try ReservationStore.shared.find(id: id)
        let reservation = try ReservationStore.shared.setStatus(id: id, status: body.status, table: table)
        // A request staff just approved: now tell the guest they're booked.
        if body.status == "confirmed", before.status == "requested" {
            ReservationEmails.send(ReservationEmails.confirmation(reservation), for: reservation, app: req.application)
        }
        if body.status == "cancelled", before.status != "cancelled" {
            ReservationEmails.send(ReservationEmails.cancelled(reservation), for: reservation, app: req.application)
        }
        return reservation
    }

    app.get("api", "reservations", "settings") { req throws -> ReservationSettings in
        try requireStaffAccess(req)
        return ReservationStore.shared.getSettings()
    }

    app.put("api", "reservations", "settings") { req throws -> ReservationSettings in
        try requireAdmin(req)
        return try ReservationStore.shared.saveSettings(try req.content.decode(ReservationSettings.self))
    }

    // Everyone who joined in the last N days (default 30, up to the 120 kept)
    // and what happened: seated, texted, removed, or nobody acted before it
    // aged off the list.
    // The Monday report (WeeklyDigest), readable on Staff home by admins,
    // since the email only goes out once Resend is fully set up.
    app.get("api", "reports", "daily") { req throws -> Response in
        try requireAdmin(req)
        let response = Response(status: .ok)
        response.headers.replaceOrAdd(name: .cacheControl, value: "no-store")
        try response.content.encode(DailyBriefing.render(now: Date()))
        return response
    }

    app.get("api", "reports", "weekly") { req throws -> [String: String] in
        try requireAdmin(req)
        return ["text": try WeeklyDigest.render(now: Date())]
    }

    // The home page's "Site last updated" date (see SiteUpdated).
    app.get("api", "site-updated") { _ throws -> SiteUpdatedResponse in
        guard let response = SiteUpdated.response() else { throw Abort(.notFound) }
        return response
    }

    app.get("api", "waitlist", "history") { req throws -> [WaitlistEntry] in
        try requireStaffAccess(req)
        let days = min(max(req.query[Int.self, at: "days"] ?? 30, 1), WaitlistStore.retentionDays)
        return try WaitlistStore.shared.history(days: days)
    }

    app.post("api", "waitlist", ":id", "notify") { req throws -> WaitlistEntry in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        return try WaitlistStore.shared.markNotified(id: id)
    }

    // Seated, and at which table (a floor-map id).
    app.post("api", "waitlist", ":id", "seat") { req throws -> WaitlistEntry in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let body = try req.content.decode(WaitlistSeatRequest.self)
        guard let table = PosMatching.tableKey(body.table), TableMap.entries.contains(where: { $0.id == table }) else {
            throw Abort(.badRequest, reason: "Pick a table from the floor map.")
        }
        return try WaitlistStore.shared.markSeated(id: id, table: table)
    }

    app.post("api", "waitlist", ":id", "remove") { req throws -> WaitlistEntry in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        return try WaitlistStore.shared.remove(id: id)
    }

    // A "table order" just flags staff that a dine-in guest tapped Order next
    // to a menu item while scanned in from a numbered table — not routed
    // through ChowNow or any payment system, just a heads-up to go take it.
    // Lifecycle: pending (just placed) -> entered (staff checked with the
    // table and entered it into the order system) -> delivered.
    app.post("api", "table-orders") { req throws -> TableOrderEntry in
        if req.headers.first(name: "Referer").map({ $0.contains("staffPreview=1") }) == true {
            throw Abort(.forbidden, reason: "Preview cannot place orders.")
        }
        let body = try req.content.decode(TableOrderRequest.self)
        let trimmedTableId = body.tableId.trimmingCharacters(in: .whitespacesAndNewlines)
        let itemName = body.itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        let customer = try? currentCustomer(req)
        // A blank tableId means "no QR scan" — only a signed-in customer can
        // place a table-less pickup order this way; a guest with no table
        // has no way for staff to find/identify their order.
        let tableId: String
        if trimmedTableId.isEmpty {
            guard customer != nil else {
                throw Abort(.badRequest, reason: "Table ID and item name are required.")
            }
            tableId = "pickup"
        } else {
            tableId = trimmedTableId
        }
        guard !itemName.isEmpty else {
            throw Abort(.badRequest, reason: "Table ID and item name are required.")
        }
        let trimmedDeviceId = body.deviceId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceId = (trimmedDeviceId?.isEmpty ?? true) ? nil : trimmedDeviceId
        let entry = try TableOrdersStore.shared.place(
            tableId: tableId, itemName: itemName, itemId: body.itemId, section: body.section, customerId: customer?.id,
            deviceId: deviceId, customerName: customer?.preferredName, customerPhotoURL: customer?.photoURL,
            modifiers: body.modifiers ?? []
        )
        Task { await LightNotifier.shared.notifyPlaced(entry) }
        return entry
    }

    app.get("api", "table-map") { _ throws -> [TableMapEntry] in
        TableMap.entries
    }

    app.get("api", "table-orders", "dashboard") { req throws -> TableOrdersDashboard in
        try requireStaffAccess(req)
        return try TableOrdersDashboard(
            needsEntry: TableOrdersStore.shared.needsEntry(),
            awaitingDelivery: TableOrdersStore.shared.awaitingDelivery(),
            readyCount: TableOrdersStore.shared.readyForDeliveryCount()
        )
    }

    app.post("api", "table-orders", ":id", "enter") { req throws -> TableOrderEntry in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let staffOnDuty = try StaffingStore.shared.get().staffOnDuty
        let entry = try TableOrdersStore.shared.markEntered(id: id, staffOnDuty: staffOnDuty)
        Task { await LightNotifier.shared.notifyEntered(entry) }
        return entry
    }

    // Public — either staff (from the admin queue) or the customer
    // themselves (a "Mark Received" tap on the menu page) can confirm this.
    app.post("api", "table-orders", ":id", "deliver") { req throws -> TableOrderEntry in
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let entry = try TableOrdersStore.shared.markDelivered(id: id)
        Task { await LightNotifier.shared.notifyDelivered(entry) }
        // Best-effort automatic sushi punch — never blocks delivery itself.
        // entry.section is the menu section (window.MENU_SECTION), not the
        // table's physical floor-map section, so this only fires for real
        // /sushi-page items regardless of which table ordered them.
        if entry.section == "sushi", let customerId = entry.customerId,
           let customer = try? CustomerUserStore.shared.find(id: customerId),
           let phone = customer.loyaltyPhone {
            if (try? LoyaltyStore.shared.addAutomaticSushiPunchIfNeeded(phone: phone)) == true,
               let status = try? LoyaltyStore.shared.lookup(phone: phone) {
                LoyaltyEmails.rewardReadyIfJustFilled(status, app: req.application)
            }
        }
        return entry
    }

    // Staff-only — a server talked to the table and they no longer want
    // this item, whether it's still waiting to be entered or already
    // cooking. Refuses (409) once it's been delivered; that's a different
    // situation than this handles. Not public like deliver is, since a
    // guest shouldn't be able to cancel their own order out from under
    // themselves via the same button that marks it received.
    app.post("api", "table-orders", ":id", "cancel") { req throws -> TableOrderEntry in
        try requireStaffAccess(req)
        guard let id = req.parameters.get("id") else { throw Abort(.badRequest) }
        let body = try? req.content.decode(CancelOrderRequest.self)
        let entry = try TableOrdersStore.shared.cancel(id: id, reason: body?.reason)
        Task { await LightNotifier.shared.notifyCancelled(entry) }
        return entry
    }

    // Lets staff confirm whether the physical station lights are actually
    // wired up (TUYA_* configured) without exposing the credentials
    // themselves — no secrets in the response, just booleans/ids/hex colors.
    app.get("api", "table-orders", "lights") { req async throws -> LightStationsStatus in
        try requireStaffAccess(req)
        return await LightNotifier.shared.status()
    }

    // Public, deliberately — this is the whole point: a guest who never
    // signs in can still see their own past orders from this browser, via
    // /order-history.html. The device id is a random UUID the browser
    // generated itself (getDeviceId() in menu-section.js); knowing the
    // exact id is the only thing that can look its orders up, same trust
    // model as any capability-style token/link.
    app.get("api", "table-orders", "device-history") { req throws -> [TableOrderEntry] in
        guard let deviceId = req.query[String.self, at: "deviceId"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !deviceId.isEmpty else {
            throw Abort(.badRequest, reason: "deviceId is required.")
        }
        return try TableOrdersStore.shared.ordersForDevice(deviceId: deviceId)
    }

    // Admin-only — both are analytics.html data, and that page itself is
    // already admin-gated; this keeps the API from being a back door for a
    // non-admin employee who calls it directly.
    app.get("api", "table-orders", "delivery-stats") { req throws -> DeliveryStatsSummary in
        try requireAdmin(req)
        let days = req.query[Int.self, at: "days"] ?? 30
        return try TableOrdersStore.shared.deliveryStats(days: days)
    }

    app.get("api", "table-orders", "occupancy-stats") { req throws -> TableOccupancyStatsSummary in
        try requireAdmin(req)
        let days = req.query[Int.self, at: "days"] ?? 30
        return try TableOrdersStore.shared.tableOccupancyStats(days: days)
    }

    app.get("api", "table-orders", "staffing") { req throws -> StaffingConfig in
        try requireStaffAccess(req)
        return try StaffingStore.shared.get()
    }

    app.post("api", "table-orders", "staffing") { req throws -> StaffingConfig in
        try requireStaffAccess(req)
        let body = try req.content.decode(StaffingConfig.self)
        return try StaffingStore.shared.setStaffOnDuty(body.staffOnDuty)
    }

    // Public — menu-section.js reads this before its first render to decide
    // whether ordering UI belongs on the page at all (see OrderSystemSettings.swift).
    app.get("api", "order-system", "phase") { req throws -> OrderSystemConfig in
        try OrderSystemStore.shared.get()
    }

    // Admin-only — this is a whole-site rollout decision, not a routine
    // staffing number, so it gets the same bar as the loyalty redemption cap.
    app.put("api", "order-system", "phase") { req throws -> OrderSystemConfig in
        try requireAdmin(req)
        let body = try req.content.decode(OrderSystemConfig.self)
        return try OrderSystemStore.shared.setPhase(body.phase)
    }

    // Feedback: a widget on every public page lets a guest leave feedback on
    // the website, food, or service without needing an account.
    app.post("api", "feedback") { req throws -> FeedbackReceipt in
        let body = try req.content.decode(FeedbackSubmission.self)
        let message = body.message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else {
            throw Abort(.badRequest, reason: "Feedback message can't be empty.")
        }
        let category = ["website", "food", "service", "other"].contains(body.category) ? body.category : "other"
        if let rating = body.rating {
            guard (1...5).contains(rating) else {
                throw Abort(.badRequest, reason: "Rating must be between 1 and 5.")
            }
        }
        // A logged-in customer or staff member's account email is more
        // trustworthy than a free-text field, so it wins over whatever
        // (if anything) was typed into the optional email box.
        let loggedInEmail = try currentCustomer(req)?.email ?? currentUser(req)?.email
        let table = ServiceRequestStore.knownTable(body.table)?.id
        let entry = try FeedbackStore.shared.submit(
            category: category, rating: body.rating, message: String(message.prefix(4000)),
            page: body.page, contactEmail: loggedInEmail ?? body.contactEmail, table: table
        )
        return FeedbackReceipt(
            id: entry.id,
            managerAlerted: FeedbackStore.isUnhappyAlert(entry) && ServiceRequestStore.shared.staffListening()
        )
    }

    // Low ratings from a table in the last two hours, for every staff
    // device (not outside performers): table, stars, category and the
    // guest's words — never their email.
    app.get("api", "feedback", "unhappy-alerts") { req throws -> [UnhappyGuestAlert] in
        try requireStaffAccess(req)
        return try FeedbackStore.shared.unhappyAlerts()
    }

    app.post("api", "feedback", ":id", "alert-handled") { req throws -> HTTPStatus in
        let user = try requireStaffAccess(req)
        guard let id = req.parameters.get("id"),
              try FeedbackStore.shared.markAlertHandled(id: id, by: user.username) != nil else {
            throw Abort(.notFound, reason: "That feedback no longer exists.")
        }
        return .ok
    }

    // Admin-only, same reasoning as delivery-stats/occupancy-stats above —
    // reading the actual feedback content/list is analytics.html's job.
    // unacknowledged-count stays open to any staff member below: it only
    // exposes a bare number, and drives the site-wide "N new feedback"
    // badge every logged-in staff member sees, not just admins.
    app.get("api", "feedback") { req throws -> [FeedbackEntry] in
        try requireAdmin(req)
        let days = req.query[Int.self, at: "days"] ?? 30
        return try FeedbackStore.shared.recent(days: days)
    }

    app.get("api", "feedback", "unacknowledged-count") { req throws -> FeedbackUnacknowledgedCount in
        try requireStaffAccess(req)
        return FeedbackUnacknowledgedCount(count: try FeedbackStore.shared.unacknowledgedCount())
    }

    app.post("api", "feedback", "acknowledge-all") { req throws -> HTTPStatus in
        try requireAdmin(req)
        try FeedbackStore.shared.acknowledgeAll()
        return .ok
    }

    app.post("api", "feedback", ":id", "acknowledge") { req throws -> FeedbackEntry in
        try requireAdmin(req)
        guard let id = req.parameters.get("id"),
              let entry = try FeedbackStore.shared.acknowledge(id: id) else {
            throw Abort(.notFound, reason: "That feedback no longer exists.")
        }
        return entry
    }

    func serveStatic(_ req: Request, file: String) async throws -> Response {
        let path = req.application.directory.publicDirectory + file
        return try await req.fileio.asyncStreamFile(at: path)
    }

    let cleanPages: [(String, String)] = [
        ("menu", "pages/menu.html"),
        ("sushi", "pages/sushi.html"),
        ("drinks", "pages/drinks.html"),
        ("happy-hour", "pages/happy-hour.html"),
        ("local", "pages/local.html"),
        ("entertainment", "pages/entertainment.html"),
        ("about", "pages/about.html"),
        ("catering", "pages/catering.html"),
        ("contact", "pages/contact.html"),
        ("rewards", "pages/rewards.html"),
        ("specials", "pages/specials.html"),
        ("gallery", "pages/gallery.html"),
        ("privacy", "pages/privacy.html"),
        ("terms", "pages/terms.html"),
        ("waitlist", "pages/waitlist.html"),
        ("reservations", "pages/reservations.html"),
        ("faq", "pages/faq.html"),
        ("shop", "pages/shop.html"),
        ("gift-cards", "pages/gift-cards.html"),
        ("order-history", "pages/order-history.html"),
        ("data-deletion-status", "pages/data-deletion-status.html"),
    ]
    for (route, file) in cleanPages {
        app.get(PathComponent(stringLiteral: route)) { req in
            try await serveStatic(req, file: file)
        }
    }

    // One shared page (pages/entertainment-night.html) for all 7 nights —
    // the client-side script reads which day from the URL itself
    // (location.pathname), same pattern as window.MENU_SECTION on the
    // shared menu pages, rather than needing 7 near-identical HTML files.
    let validWeekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    app.get("entertainment", ":weekday") { req async throws -> Response in
        guard let weekday = req.parameters.get("weekday"), validWeekdays.contains(weekday) else {
            throw Abort(.notFound)
        }
        return try await serveStatic(req, file: "pages/entertainment-night.html")
    }

    let staffPages: [(String, String, Bool)] = [
        ("edit.html", "staff/edit.html", false),
        ("edit-item.html", "staff/edit-item.html", false),
        ("loyalty-admin.html", "staff/loyalty-admin.html", false),
        ("waitlist-admin.html", "staff/waitlist-admin.html", false),
        ("table-orders-admin.html", "staff/table-orders-admin.html", false),
        ("events-admin.html", "staff/events-admin.html", true),
        ("entertainment-admin.html", "staff/entertainment-admin.html", false),
        ("account.html", "staff/account.html", false),
        ("change-password.html", "staff/change-password.html", false),
        ("create-account.html", "staff/create-account.html", true),
        ("manage-users.html", "staff/manage-users.html", true),
        ("analytics.html", "staff/analytics.html", true),
        ("qr-visits.html", "staff/qr-visits.html", true),
        ("qr-insights.html", "staff/qr-insights.html", true),
        ("pos-orders.html", "staff/pos-orders.html", true),
        ("daily-reports.html", "staff/daily-reports.html", true),
        ("hours-admin.html", "staff/hours-admin.html", true),
        ("daily-specials-admin.html", "staff/daily-specials-admin.html", true),
        ("instagram-admin.html", "staff/instagram-admin.html", false),
        ("yoshi-print.html", "staff/yoshi-print.html", false),
        ("training.html", "staff/training.html", false),
        ("reservations-admin.html", "staff/reservations-admin.html", false),
        ("staff-rewards-admin.html", "staff/staff-rewards-admin.html", true),
        ("competitor-pricing-admin.html", "staff/competitor-pricing-admin.html", true),
        ("competitor-pricing-upload.html", "staff/competitor-pricing-upload.html", true),
        ("competitor-pricing-findings.html", "staff/competitor-pricing-findings.html", true),
        ("swag-admin.html", "staff/swag-admin.html", false),
        ("gift-cards-admin.html", "staff/gift-cards-admin.html", false),
        ("help.html", "staff/help.html", false),
    ]
    // Staff home: every staff page this person can open, grouped by job
    // (Tonight, Promote, Reports, Store, Team), with live counts. Where
    // staff land after logging in.
    app.get("staff") { req in
        try await serveStaffPage(req, file: "staff/staff-home.html")
    }

    for (route, file, adminOnly) in staffPages {
        app.get(PathComponent(stringLiteral: route)) { req in
            try await serveStaffPage(req, file: file, adminOnly: adminOnly)
        }
    }

    app.get("api", "analytics", "summary") { req throws -> AnalyticsSummary in
        try requireAdmin(req)
        let days = req.query[Int.self, at: "days"] ?? 30
        return try AnalyticsStore.shared.summary(days: days)
    }

    app.post("api", "analytics", "item-view") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(ItemViewRequest.self)
        let name = body.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .ok }
        let table = body.table?.trimmingCharacters(in: .whitespacesAndNewlines)
        AnalyticsStore.shared.recordItemView(name: name, table: (table?.isEmpty ?? true) ? nil : table)
        return .ok
    }

    // How long from a fresh `/scan` landing to the first tap on any item
    // card in that session — fired once per scan session client-side.
    app.post("api", "analytics", "scan-latency") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(ScanLatencyRequest.self)
        AnalyticsStore.shared.recordScanToFirstTap(seconds: body.seconds)
        return .ok
    }

    // Total time a scan session held someone's attention before the tab was
    // hidden/closed — fired once per scan session client-side, from nav.js.
    app.post("api", "analytics", "scan-session") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(ScanSessionRequest.self)
        AnalyticsStore.shared.recordScanSession(seconds: body.seconds)
        return .ok
    }

    // Menu search box text — short/noise queries already filtered client-side,
    // trimmed/lowercased/length-checked again here since this is a public,
    // unauthenticated endpoint.
    app.post("api", "analytics", "search-query") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(SearchQueryRequest.self)
        let query = body.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard query.count >= 2, query.count <= 80 else { return .ok }
        AnalyticsStore.shared.recordSearchQuery(query)
        return .ok
    }

    // Deepest scroll threshold(s) reached on a page view, flushed once at
    // tab-hide/close — see the scroll-depth tracker in nav.js.
    app.post("api", "analytics", "scroll-depth") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(ScrollDepthRequest.self)
        let section = body.section.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !section.isEmpty else { return .ok }
        for bucket in body.buckets.prefix(4) where [25, 50, 75, 100].contains(bucket) {
            AnalyticsStore.shared.recordScrollDepth(section: section, bucket: bucket)
        }
        return .ok
    }

    app.post("api", "analytics", "dwell") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(DwellRequest.self)
        AnalyticsStore.shared.recordDwell(path: body.path, seconds: body.seconds)
        return .ok
    }

    // A page view, reported by the page's own script (nav.js) so bots that
    // don't run JavaScript aren't counted. See AnalyticsMiddleware.
    app.post("api", "analytics", "pageview") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(PageviewRequest.self)
        guard let path = AnalyticsStore.cleanPath(body.path) else { return .ok }
        AnalyticsStore.shared.recordView(path: path, userAgent: req.headers[.userAgent].first)
        return .ok
    }

    // The first page of a browser tab session — where the visit came from
    // (see the source tracker in nav.js). Public and unauthenticated, so
    // every field is checked and capped.
    app.post("api", "analytics", "visit") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(SiteVisitRequest.self)
        guard let source = AnalyticsStore.cleanLabel(body.source), let landing = AnalyticsStore.cleanPath(body.landing) else {
            return .ok
        }
        let visitorId = body.deviceId.flatMap { QRVisitStore.isValidId($0) ? $0 : nil }
        AnalyticsStore.shared.recordVisit(
            source: source, landing: landing, campaign: AnalyticsStore.cleanLabel(body.campaign), visitorId: visitorId,
            language: AnalyticsStore.cleanLanguage(body.language)
        )
        return .ok
    }

    // A tap on "Order Online", a phone number, directions, email, or a
    // social link — see the action tracker in nav.js.
    app.post("api", "analytics", "action") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(SiteActionRequest.self)
        guard AnalyticsStore.isKnownAction(body.action), let page = AnalyticsStore.cleanPath(body.page) else { return .ok }
        AnalyticsStore.shared.recordAction(body.action, page: page, source: AnalyticsStore.cleanLabel(body.source) ?? "unknown")
        return .ok
    }

    // A tap on an item's photo or on the rest of its card (which opens the
    // detail modal) — attributed to the same per-browser deviceId order
    // history already uses, plus customerId when signed in. Deliberately a
    // separate store from the anonymous item-view counter above; see
    // MenuItemEngagementStore's doc comment for why.
    app.post("api", "analytics", "menu-item-engagement") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(MenuItemEngagementRequest.self)
        let itemName = body.itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceId = body.deviceId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !itemName.isEmpty, !deviceId.isEmpty,
              let clickType = MenuItemEngagementStore.ClickType(rawValue: body.clickType) else {
            return .ok
        }
        let customerId = try? currentCustomer(req)?.id
        try MenuItemEngagementStore.shared.record(
            menuItemName: itemName, clickType: clickType, deviceId: deviceId, customerId: customerId
        )
        return .ok
    }

    // Staff-facing breakdown of the above: click totals and unique
    // visitor counts per item, split by photo vs. details taps.
    app.get("api", "analytics", "menu-item-engagement") { req throws -> [MenuItemEngagementCount] in
        try requireAdmin(req)
        let days = req.query[Int.self, at: "days"] ?? 30
        return try MenuItemEngagementStore.shared.summary(days: days)
    }

    // One step of a QR-originated visit — see QRVisitStore. Public and
    // unauthenticated (guests aren't signed in), so every field is validated
    // and length-capped, and the timestamp is the server's.
    app.post("api", "analytics", "qr-visit-event") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(QRVisitEventRequest.self)
        let isStart = body.type == QRVisitStore.EventType.start.rawValue
        let userAgent = req.headers[.userAgent].first
        let source = QRVisitStore.clean(body.source, maxLength: 20)
        var page = QRVisitStore.clean(body.page, maxLength: 200)
        if let current = page, !current.hasPrefix("/") { page = nil }
        QRVisitStore.shared.record(QRVisitEvent(
            visitId: body.visitId,
            deviceId: body.deviceId,
            customerId: try? currentCustomer(req)?.id,
            table: QRVisitStore.clean(body.table, maxLength: 20),
            source: isStart ? source.flatMap { QRVisitStore.sources.contains($0) ? $0 : nil } : nil,
            device: isStart
                ? "\(AnalyticsStore.operatingSystem(from: userAgent)) · \(AnalyticsStore.browserName(from: userAgent))"
                : nil,
            type: body.type,
            page: page,
            itemName: QRVisitStore.clean(body.itemName, maxLength: 200),
            query: QRVisitStore.clean(body.query, maxLength: 80)?.lowercased(),
            resultCount: body.resultCount.flatMap { (0...10_000).contains($0) ? $0 : nil },
            at: ISO8601DateFormatter().string(from: Date())
        ))
        return .ok
    }

    // The staff QR visit report (qr-visits.html): every QR visit that
    // started on `date` (YYYY-MM-DD, restaurant time; default today),
    // optionally only one table's.
    app.get("api", "analytics", "qr-visits") { req throws -> [QRVisitSummary] in
        try requireAdmin(req)
        let (from, to) = try qrVisitDayRange(req)
        let table = QRVisitStore.clean(req.query[String.self, at: "table"], maxLength: 20)
        // Tickets can close up to a few hours after the day's last scan.
        let orders = PosOrderStore.shared.orders(from: from.addingTimeInterval(-6 * 3600), to: to.addingTimeInterval(6 * 3600))
        return QRVisitStore.shared.visits(from: from, to: to, table: table).map { visit in
            var visit = visit
            visit.posOrders = PosMatching.orders(for: visit, in: orders).map(PosOrderBrief.init)
            return visit
        }
    }

    // Aggregate QR reporting over the last `days` days (default 30, max
    // 120, the retention window) for /qr-insights.html.
    app.get("api", "analytics", "qr-insights") { req throws -> QRInsights in
        try requireAdmin(req)
        let days = min(max(req.query[Int.self, at: "days"] ?? 30, 1), QRVisitStore.retentionDays)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = HappyHourSchedule.pacific
        let to = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
        let from = calendar.date(byAdding: .day, value: -days, to: to) ?? to
        var insights = QRInsightsBuilder.build(
            visits: QRVisitStore.shared.visits(from: from, to: to), from: from, to: to,
            menu: try? MenuStore.shared.get(),
            orders: PosOrderStore.shared.orders(from: from.addingTimeInterval(-6 * 3600), to: to.addingTimeInterval(6 * 3600))
        )
        let lastWeekStart = calendar.date(byAdding: .day, value: -QRInsightsBuilder.quietWindowDays, to: to) ?? from
        insights.quietTables = QRInsightsBuilder.quietTables(lastWeek: QRVisitStore.shared.visits(from: lastWeekStart, to: to))
        insights.seating = QRInsightsBuilder.seating(
            parties: (try? WaitlistStore.shared.seated(from: from, to: to)) ?? [],
            visits: QRVisitStore.shared.visits(from: from, to: to.addingTimeInterval(2 * 3600))
        )
        return insights
    }

    // MARK: - POS orders (Heartland), for comparing QR visits with what was ordered

    app.get("api", "pos", "status") { req throws -> PosStatusResponse in
        try requireAdmin(req)
        return PosStatusResponse(apiConfigured: HeartlandSync.isConfigured, partnerKeySet: HeartlandSync.partnerKey != nil,
                                 lastSync: PosOrderStore.shared.lastSync())
    }

    // Pull a date range from Heartland now (default: the last 2 business
    // days, same as the 4:30am daily sync).
    app.post("api", "pos", "sync") { req async throws -> PosSyncStatus in
        try requireAdmin(req)
        let body = try? req.content.decode(PosSyncRequest.self)
        let defaults = HeartlandSync.recentBusinessDays(2)
        let from = body?.from ?? defaults.0
        let to = body?.to ?? defaults.1
        do {
            try await HeartlandSync.sync(client: req.client, from: from, to: to)
        } catch {
            throw Abort(.badGateway, reason: "\(error)")
        }
        return PosOrderStore.shared.lastSync() ?? PosSyncStatus(at: "", source: "heartland-api", from: from, to: to, ordersImported: 0, error: nil)
    }

    // CSV upload: the request body is the CSV file's text.
    app.on(.POST, "api", "pos", "import-csv", body: .collect(maxSize: "10mb")) { req throws -> PosCSVImport.Result in
        try requireAdmin(req)
        guard let buffer = req.body.data, case let text = String(buffer: buffer), !text.isEmpty else {
            throw Abort(.badRequest, reason: "Choose a CSV file to upload.")
        }
        do {
            return try PosCSVImport.run(csv: text)
        } catch let error as PosCSVImport.ImportError {
            throw Abort(.badRequest, reason: error.description)
        }
    }

    // Menu engineering over the last `days` days of imported tickets.
    app.get("api", "pos", "menu-engineering") { req throws -> MenuEngineeringReport in
        try requireAdmin(req)
        let days = min(max(req.query[Int.self, at: "days"] ?? 30, 1), PosOrderStore.retentionDays)
        let to = Date()
        let from = to.addingTimeInterval(-Double(days) * 86_400)
        var qrViews: [String: Int] = [:]
        for visit in QRVisitStore.shared.visits(from: from, to: to) {
            visit.detailViews.forEach { qrViews[$0.itemName, default: 0] += $0.count }
        }
        return MenuEngineering.build(orders: PosOrderStore.shared.orders(from: from, to: to), from: from, to: to, qrViews: qrViews)
    }

    // Imported tickets for one day (restaurant time), with how many QR
    // visits each lines up with.
    app.get("api", "pos", "orders") { req throws -> [PosOrderRow] in
        try requireAdmin(req)
        let (from, to) = try qrVisitDayRange(req)
        let orders = PosOrderStore.shared.orders(from: from, to: to)
        let visits = QRVisitStore.shared.visits(from: from.addingTimeInterval(-6 * 3600), to: to)
        return orders.map { order in
            let matched = visits.filter { PosMatching.orders(for: $0, in: [order]).isEmpty == false }
            return PosOrderRow(
                order: PosOrderBrief(order), id: order.id, source: order.source, table: order.table, room: order.room,
                onFloorMap: order.table.map { table in TableMap.entries.contains { $0.id == table } } ?? false,
                qrVisits: matched.count
            )
        }
    }

    // Same window as above, one row per event, for lining visits up against
    // a POS export in a spreadsheet.
    app.get("api", "analytics", "qr-visits.csv") { req throws -> Response in
        try requireAdmin(req)
        let (from, to) = try qrVisitDayRange(req)
        let table = QRVisitStore.clean(req.query[String.self, at: "table"], maxLength: 20)
        let local = DateFormatter()
        local.timeZone = TimeZone(identifier: "America/Los_Angeles")
        local.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let iso = ISO8601DateFormatter()
        func field(_ value: String?) -> String {
            let text = value ?? ""
            // A leading =, +, -, or @ would run as a formula in Excel/Sheets.
            let safe = text.first.map { "=+-@".contains($0) } == true ? "'" + text : text
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var tableByVisit: [String: String] = [:]
        var lines = ["time,table,visit,device_id,customer_id,event,page,item,search"]
        for event in QRVisitStore.shared.events(from: from, to: to, table: table) {
            if let eventTable = event.table { tableByVisit[event.visitId] = eventTable }
            let time = iso.date(from: event.at).map { local.string(from: $0) } ?? event.at
            lines.append([
                field(time), field(event.table ?? tableByVisit[event.visitId]), field(event.visitId),
                field(event.deviceId), field(event.customerId), field(event.type), field(event.page),
                field(event.itemName), field(event.query),
            ].joined(separator: ","))
        }
        let date = req.query[String.self, at: "date"] ?? "today"
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "text/csv; charset=utf-8")
        headers.add(name: .contentDisposition, value: "attachment; filename=\"qr-visits-\(date).csv\"")
        return Response(status: .ok, headers: headers, body: .init(string: lines.joined(separator: "\n") + "\n"))
    }

    // A batch of item cards that scrolled into view — the client queues
    // these and flushes periodically rather than firing one request per
    // card, since a full menu is 200+ items. Capped defensively; a real
    // menu page never approaches this many distinct items at once.
    app.post("api", "analytics", "menu-item-impressions") { req throws -> HTTPStatus in
        if shouldSkipAnalytics(req) { return .ok }
        let body = try req.content.decode(MenuItemImpressionsRequest.self)
        let deviceId = body.deviceId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let itemNames = body.itemNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(500)
        guard !deviceId.isEmpty, !itemNames.isEmpty else { return .ok }
        let customerId = try? currentCustomer(req)?.id
        try MenuItemEngagementStore.shared.recordBatch(
            menuItemNames: Array(itemNames), clickType: .impression, deviceId: deviceId, customerId: customerId
        )
        return .ok
    }

    // Tap rate (taps ÷ impressions) per item — the "most-tapped relative to
    // how often it's shown" view, not just a raw click count.
    app.get("api", "analytics", "menu-item-tap-rate") { req throws -> [MenuItemTapRate] in
        try requireAdmin(req)
        let days = req.query[Int.self, at: "days"] ?? 30
        return try MenuItemEngagementStore.shared.tapRateSummary(days: days)
    }

    // Most-viewed items over a rolling window, cross-referenced against the
    // live menu so removed or 86'd items never show up here. This is a
    // "what are people looking at" signal, not a sales figure — there's no
    // real order data available to this site (ordering happens via ChowNow).
    app.get("api", "analytics", "popular-items") { req throws -> [MenuItem] in
        let days = req.query[Int.self, at: "days"] ?? 30
        let limit = req.query[Int.self, at: "limit"] ?? 6
        let candidateNames = try AnalyticsStore.shared.topItemNames(days: days, limit: limit * 3)
        let menu = try MenuStore.shared.get()
        var results: [MenuItem] = []
        for name in candidateNames {
            guard results.count < limit else { break }
            for category in menu.categories {
                if let item = category.items.first(where: { $0.name == name && $0.available != false }) {
                    results.append(item)
                    break
                }
            }
        }
        return results
    }

    let legacyRedirects: [(String, String)] = [
        ("menu.html", "/menu"),
        ("sushi.html", "/sushi"),
        ("drinks.html", "/drinks"),
        ("happy-hour.html", "/happy-hour"),
        ("local.html", "/local"),
        ("about-ohanas.html", "/about"),
        ("contact.html", "/contact"),
    ]
    for (legacyPath, target) in legacyRedirects {
        app.get(PathComponent(stringLiteral: legacyPath)) { req in
            req.redirect(to: target, redirectType: .permanent)
        }
    }
}

/// `?date=YYYY-MM-DD` as a midnight-to-midnight window in restaurant time
/// (America/Los_Angeles), defaulting to today.
func qrVisitDayRange(_ req: Request) throws -> (Date, Date) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let start: Date
    if let raw = req.query[String.self, at: "date"] {
        let parser = DateFormatter()
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        guard let parsed = parser.date(from: raw) else {
            throw Abort(.badRequest, reason: "date must be YYYY-MM-DD.")
        }
        start = calendar.startOfDay(for: parsed)
    } else {
        start = calendar.startOfDay(for: Date())
    }
    let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    return (start, end)
}

/// Where a QR scan lands. The Happy Hour side of the card goes to the Happy
/// Hour menu while Happy Hour is on (by the opening hours, so not at 3pm on
/// a day we open at 4:30) and to the regular menu otherwise (Yoshi says
/// "It's not Happy Hour, brah!"; before this, 21 of the first 22 Happy
/// Hour-side scans came outside Happy Hour and landed on prices that didn't
/// apply). The table side always goes to the full menu; during Happy Hour,
/// Yoshi pops up there with "It's Happy Hour, brah! Do you want to see the
/// Happy Hour menu?" (menu-section.js). Each page also links boldly to the
/// menu of the card scanned (`card=hh`; see renderScanCardNotice).
/// Once the kitchen has closed but the bar is still open (`barOnly`), every
/// card lands on the drinks menu, and Yoshi tells menu-card scanners
/// "Sorry brah, the kitchen's closed!" (with a way to the food menu anyway).
func scanLanding(isHappyHourCard: Bool, happyHourNow: Bool, barOnly: Bool = false) -> String {
    if barOnly { return "/drinks" }
    return isHappyHourCard && happyHourNow ? "/happy-hour" : "/menu"
}
