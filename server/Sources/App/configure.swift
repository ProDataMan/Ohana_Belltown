import Vapor

func configure(_ app: Application) throws {
    app.http.server.configuration.hostname = "0.0.0.0"
    app.http.server.configuration.port = Environment.get("PORT").flatMap(Int.init) ?? 8080

    let dataDirectory = Environment.get("DATA_DIR") ?? app.directory.workingDirectory + "Data"

    // First, so it can re-answer an over-long byte range from any file or
    // page as a full response. See LenientRangeMiddleware.
    app.middleware.use(LenientRangeMiddleware())
    app.middleware.use(NoCacheMiddleware())
    app.middleware.use(NotFoundPageMiddleware(publicDirectory: app.directory.publicDirectory))
    app.middleware.use(AnalyticsMiddleware())
    // File-backed rather than `.memory`, so logins survive a deploy/restart —
    // stored on the same DATA_DIR volume every other store already persists
    // to. See FileSessions.swift.
    FileSessionsStore.shared.configure(dataDirectory: dataDirectory)
    app.sessions.use { _ in FileSessions() }
    app.middleware.use(app.sessions.middleware)
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory, defaultFile: "index.html"))
    if app.environment != .testing {
        let oneDay: TimeInterval = 24 * 60 * 60
        app.eventLoopGroup.next().scheduleRepeatedTask(initialDelay: .minutes(5), delay: .hours(24)) { _ in
            FileSessionsStore.shared.pruneExpired(olderThan: 30 * oneDay)
        }
    }

    MenuStore.shared.configure(dataDirectory: dataDirectory, resourcesDirectory: app.directory.resourcesDirectory)
    Uploads.configure(dataDirectory: dataDirectory)
    UploadMetadataStore.shared.configure(dataDirectory: dataDirectory)
    PlacesPhotoCache.shared.configure(dataDirectory: dataDirectory)
    EventsStore.shared.configure(dataDirectory: dataDirectory)
    LoyaltyStore.shared.configure(dataDirectory: dataDirectory)
    UserStore.shared.configure(dataDirectory: dataDirectory)
    CustomerUserStore.shared.configure(dataDirectory: dataDirectory)
    DeletionReceiptStore.shared.configure(dataDirectory: dataDirectory)
    AnalyticsStore.shared.configure(dataDirectory: dataDirectory)
    WaitlistStore.shared.configure(dataDirectory: dataDirectory)
    ReservationStore.shared.configure(dataDirectory: dataDirectory)
    TableOrdersStore.shared.configure(dataDirectory: dataDirectory)
    StaffingStore.shared.configure(dataDirectory: dataDirectory)
    OrderSystemStore.shared.configure(dataDirectory: dataDirectory)
    FeedbackStore.shared.configure(dataDirectory: dataDirectory)
    ServiceRequestStore.shared.configure(dataDirectory: dataDirectory)
    StaffRewardsStore.shared.configure(dataDirectory: dataDirectory)
    CompetitorPricingStore.shared.configure(dataDirectory: dataDirectory)
    CompetitorPhotoReviewStore.shared.configure(dataDirectory: dataDirectory)
    SwagStore.shared.configure(dataDirectory: dataDirectory)
    SwagOrdersStore.shared.configure(dataDirectory: dataDirectory)
    GiftCardOrdersStore.shared.configure(dataDirectory: dataDirectory)
    EntertainmentStore.shared.configure(dataDirectory: dataDirectory)
    MenuItemEngagementStore.shared.configure(dataDirectory: dataDirectory)
    QRVisitStore.shared.configure(dataDirectory: dataDirectory)
    PosOrderStore.shared.configure(dataDirectory: dataDirectory)
    BusinessHoursStore.shared.configure(dataDirectory: dataDirectory)
    DailySpecialsStore.shared.configure(dataDirectory: dataDirectory)
    DailyReportStore.shared.configure(dataDirectory: dataDirectory)
    InstagramPostsStore.shared.configure(dataDirectory: dataDirectory)

    app.routes.defaultMaxBodySize = "10mb"

    if app.environment != .testing {
        // Parse the event logs (and migrate the legacy engagement file) and
        // pre-resize menu photos off the event loop at startup, so the first
        // guests after a deploy don't pay for either.
        DispatchQueue.global(qos: .utility).async {
            MenuItemEngagementStore.shared.warmUp()
            QRVisitStore.shared.warmUp()
        }
        Task.detached(priority: .background) {
            if let menu = try? MenuStore.shared.get() {
                await UploadVariants.prewarm(menu: menu)
            }
        }
        HeartlandSync.schedule(app)
        FeedbackDigest.schedule(app)
        WeeklyDigest.schedule(app)
        DailyReportJob.schedule(app)
        ReservationEmails.scheduleReminders(app)
        Task { await LightNotifier.shared.configureFromEnvironment() }
        LightNotifier.scheduleReadyPoll(app)
        // Pays a bonus punch to any customer whose birthday is today and who
        // has a linked rewards phone — idempotent per year, so running daily
        // (rather than trying to fire exactly at midnight) is fine.
        app.eventLoopGroup.next().scheduleRepeatedTask(initialDelay: .minutes(10), delay: .hours(24)) { _ in
            let promise = app.eventLoopGroup.next().makePromise(of: Void.self)
            promise.completeWithTask { await LoyaltyBirthdayBonus.runSweep(app) }
        }
        // A "pending"/"entered" order nobody ever entered or delivered used
        // to just silently drop off staff's queues once stale, with nothing
        // ever actually marking it resolved — harmless as a heads-up-only
        // queue, but a real liability once anything (e.g. charging a
        // table's card) might key off an order's status. Runs every 30
        // minutes so staleness becomes a real, visible "cancelled" state.
        app.eventLoopGroup.next().scheduleRepeatedTask(initialDelay: .minutes(5), delay: .minutes(30)) { _ in
            let promise = app.eventLoopGroup.next().makePromise(of: Void.self)
            promise.completeWithTask {
                guard let cancelled = try? TableOrdersStore.shared.cancelStaleOrders() else { return }
                for entry in cancelled {
                    await LightNotifier.shared.notifyCancelled(entry)
                }
            }
        }
    }

    try routes(app)
}
