import Vapor

// The daily video report's schedule, storage, private links and email.
// See DailyReport.swift for the numbers and Tools/daily-report/render.py for
// the video.
//
// Every day, Pacific time:
//   10:30  reminder to upload yesterday's Heartland tickets, only if none
//          are imported yet
//   11:30  build: report.json, then the video, MP3 and poster
//   12:00  email the private link (or say the video couldn't be built)
// Checked every 10 minutes like WeeklyDigest, so a redeploy around those
// times makes a step late, never skipped or doubled.

struct DailyReportSettings: Codable, Content, Equatable {
    var enabled: Bool = true
    /// Empty: every active admin with an email address.
    var recipients: [String] = []
}

struct DailyReportRecord: Codable, Content, Equatable {
    var day: String
    var token: String
    /// "built" or "failed". A failed report still has its page, with the
    /// numbers and no video.
    var status: String
    var error: String?
    var builtAt: String
    var emailedAt: String?
    var expiresAt: String
    var seconds: Double?
}

private struct DailyReportState: Codable {
    var settings = DailyReportSettings()
    var records: [DailyReportRecord] = []
    var remindedDay: String?
}

final class DailyReportStore: @unchecked Sendable {
    static let shared = DailyReportStore()
    static let keepDays = 30

    private let lock = NSLock()
    private var root = URL(fileURLWithPath: "Data/daily-reports")
    private var state = DailyReportState()
    private var loaded = false

    func configure(dataDirectory: String) {
        lock.lock()
        defer { lock.unlock() }
        root = URL(fileURLWithPath: dataDirectory).appendingPathComponent("daily-reports")
        loaded = false
        state = DailyReportState()
    }

    private var stateURL: URL { root.appendingPathComponent("state.json") }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = FileManager.default.contents(atPath: stateURL.path),
           let decoded = try? JSONDecoder().decode(DailyReportState.self, from: data) {
            state = decoded
        }
    }

    private func persist() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: stateURL, options: .atomic)
    }

    func directory(for day: String) -> URL {
        lock.lock()
        defer { lock.unlock() }
        return root.appendingPathComponent(day)
    }

    func settings() -> DailyReportSettings {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return state.settings
    }

    func saveSettings(_ settings: DailyReportSettings) throws {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        state.settings = settings
        try persist()
    }

    func record(day: String) -> DailyReportRecord? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return state.records.first { $0.day == day }
    }

    func all() -> [DailyReportRecord] {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return state.records.sorted { $0.day > $1.day }
    }

    func upsert(_ record: DailyReportRecord) throws {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        state.records.removeAll { $0.day == record.day }
        state.records.append(record)
        try persist()
    }

    /// The report a link points at, or nil when unknown or expired.
    func link(token: String, now: Date = Date()) -> DailyReportRecord? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        guard let record = state.records.first(where: { $0.token == token }),
              let expires = ISO8601DateFormatter().date(from: record.expiresAt), expires > now else { return nil }
        return record
    }

    func remindedDay() -> String? {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        return state.remindedDay
    }

    func setRemindedDay(_ day: String) throws {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        state.remindedDay = day
        try persist()
    }

    /// Deletes expired reports and their files.
    func prune(now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        loadIfNeeded()
        let iso = ISO8601DateFormatter()
        let expired = state.records.filter { (iso.date(from: $0.expiresAt) ?? .distantPast) <= now }
        guard !expired.isEmpty else { return }
        for record in expired {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(record.day))
        }
        state.records.removeAll { record in expired.contains { $0.day == record.day } }
        try? persist()
    }

    static func newToken() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum DailyReportPhase: Equatable {
    case remind, build, email
}

enum DailyReportJob {
    static let remindAt = 10 * 60 + 30
    static let buildAt = 11 * 60 + 30
    static let emailAt = 12 * 60
    static let renderTimeout: TimeInterval = 600

    /// What's due now for the report on the business day before `now`.
    static func phases(now: Date, record: DailyReportRecord?, remindedDay: String?, hasTickets: Bool) -> [DailyReportPhase] {
        let cal = DailyReportBuilder.calendar
        let minutes = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let day = DailyReportBuilder.businessDay(endingBefore: now).key
        var due: [DailyReportPhase] = []
        if minutes >= remindAt && minutes < buildAt && !hasTickets && remindedDay != day && record == nil {
            due.append(.remind)
        }
        if minutes >= buildAt && record == nil {
            due.append(.build)
        }
        if minutes >= emailAt && record != nil && record?.emailedAt == nil {
            due.append(.email)
        }
        return due
    }

    // MARK: Running

    private actor Gate {
        var busy = false
        func enter() -> Bool { if busy { return false }; busy = true; return true }
        func leave() { busy = false }
    }
    private static let gate = Gate()

    static func isBuilding() async -> Bool { await gate.busy }

    static func schedule(_ app: Application) {
        app.eventLoopGroup.next().scheduleRepeatedTask(initialDelay: .minutes(2), delay: .minutes(FeedbackDigest.checkIntervalMinutes)) { _ in
            let promise = app.eventLoopGroup.next().makePromise(of: Void.self)
            promise.completeWithTask { await runIfDue(app) }
        }
    }

    static func runIfDue(_ app: Application, now: Date = Date()) async {
        let store = DailyReportStore.shared
        guard store.settings().enabled else { return }
        store.prune(now: now)
        let day = DailyReportBuilder.businessDay(endingBefore: now)
        let hasTickets = !PosOrderStore.shared.orders(from: day.start, to: day.end).isEmpty
        let due = phases(now: now, record: store.record(day: day.key), remindedDay: store.remindedDay(), hasTickets: hasTickets)
        if due.contains(.remind) {
            try? store.setRemindedDay(day.key)
            await sendReminder(app, day: day.key)
        }
        if due.contains(.build) {
            _ = await buildNow(app, now: now)
        }
        // Check again after a build, so a late build (after noon) emails at once.
        if let record = store.record(day: day.key),
           phases(now: now, record: record, remindedDay: day.key, hasTickets: true).contains(.email) {
            await email(app, record: record)
        }
    }

    /// Builds the report for the business day before `now`, replacing any
    /// earlier build of that day (keeping its link). Nil if a build is
    /// already running.
    @discardableResult
    static func buildNow(_ app: Application, now: Date = Date()) async -> DailyReportRecord? {
        guard await gate.enter() else { return nil }
        defer { Task { await gate.leave() } }
        let store = DailyReportStore.shared
        let day = DailyReportBuilder.businessDay(endingBefore: now)
        let directory = store.directory(for: day.key)
        let existing = store.record(day: day.key)
        let iso = ISO8601DateFormatter()
        let expires = DailyReportBuilder.calendar.date(byAdding: .day, value: DailyReportStore.keepDays, to: day.start)!
        var record = DailyReportRecord(
            day: day.key, token: existing?.token ?? DailyReportStore.newToken(), status: "failed", error: nil,
            builtAt: iso.string(from: now), emailedAt: existing?.emailedAt, expiresAt: iso.string(from: expires), seconds: nil
        )
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let report = DailyReportBuilder.build(now: now)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let jsonURL = directory.appendingPathComponent("report.json")
            try encoder.encode(report).write(to: jsonURL, options: .atomic)
            let result = await render(app, json: jsonURL, into: directory)
            if result.ok {
                record.status = "built"
                record.seconds = result.seconds
            } else {
                record.error = result.error
                app.logger.error("Daily report render failed for \(day.key): \(result.error ?? "unknown")")
            }
        } catch {
            record.error = "\(error)"
            app.logger.error("Daily report failed for \(day.key): \(error)")
        }
        try? store.upsert(record)
        return record
    }

    private final class TimeoutFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.lock(); value = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    }

    private struct RenderResult {
        var ok: Bool
        var error: String?
        var seconds: Double?
    }

    static func toolPaths(_ app: Application) -> (python: String, tool: String, voice: String, ffmpeg: String?) {
        let base = app.directory.workingDirectory + "Tools/daily-report/"
        return (
            Environment.get("DAILY_REPORT_PYTHON") ?? "python3",
            Environment.get("DAILY_REPORT_TOOL") ?? base + "render.py",
            Environment.get("DAILY_REPORT_VOICE") ?? base + "voices/en_US-lessac-medium.onnx",
            Environment.get("DAILY_REPORT_FFMPEG")
        )
    }

    private static func render(_ app: Application, json: URL, into directory: URL) async -> RenderResult {
        let paths = toolPaths(app)
        guard FileManager.default.fileExists(atPath: paths.tool) else {
            return RenderResult(ok: false, error: "Video tool not found at \(paths.tool)")
        }
        let arguments = [paths.tool, json.path, directory.path, "--voice", paths.voice, "--images", app.directory.publicDirectory]
            + (paths.ffmpeg.map { ["--ffmpeg", $0] } ?? [])
        let logURL = directory.appendingPathComponent("render.log")
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
                // Low priority, so the website stays quick while it renders.
                process.arguments = ["nice", "-n", "10", paths.python] + arguments
                _ = FileManager.default.createFile(atPath: logURL.path, contents: nil)
                guard let log = try? FileHandle(forWritingTo: logURL) else {
                    continuation.resume(returning: RenderResult(ok: false, error: "Couldn't write render.log"))
                    return
                }
                process.standardOutput = log
                process.standardError = log
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: RenderResult(ok: false, error: "Couldn't start the video tool: \(error)"))
                    return
                }
                let timedOut = TimeoutFlag()
                let timer = DispatchWorkItem {
                    if process.isRunning {
                        timedOut.set()
                        process.terminate()
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + renderTimeout, execute: timer)
                process.waitUntilExit()
                timer.cancel()
                try? log.close()
                let output = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
                let video = directory.appendingPathComponent("report.mp4")
                if process.terminationStatus == 0 && FileManager.default.fileExists(atPath: video.path) {
                    let summary = output.split(separator: "\n").last.flatMap { try? JSONDecoder().decode([String: Double].self, from: Data($0.utf8)) }
                    continuation.resume(returning: RenderResult(ok: true, error: nil, seconds: summary?["seconds"]))
                } else {
                    let reason: String
                    if timedOut.isSet {
                        reason = "Video build took over 10 minutes and was stopped."
                    } else if process.terminationReason == .uncaughtSignal {
                        reason = "Video build was stopped by the system (signal \(process.terminationStatus)), most likely out of memory."
                    } else {
                        reason = output.split(separator: "\n").filter { !$0.contains("Warning") && !$0.contains("from piper") }.suffix(3).joined(separator: " ")
                    }
                    continuation.resume(returning: RenderResult(ok: false, error: reason.isEmpty ? "Video tool exited with \(process.terminationStatus)" : reason))
                }
            }
        }
    }

    // MARK: Email

    static func recipients() -> [String] {
        let configured = DailyReportStore.shared.settings().recipients.filter { $0.contains("@") }
        if !configured.isEmpty { return configured }
        return ((try? UserStore.shared.all()) ?? []).filter { $0.role == .admin && $0.active }.compactMap(\.email)
    }

    static func link(_ record: DailyReportRecord) -> String {
        PublicBaseURL.get() + "/r/" + record.token
    }

    static func loadReport(_ record: DailyReportRecord) -> DailyReportData? {
        let url = DailyReportStore.shared.directory(for: record.day).appendingPathComponent("report.json")
        return FileManager.default.contents(atPath: url.path).flatMap { try? JSONDecoder().decode(DailyReportData.self, from: $0) }
    }

    static func email(_ app: Application, record: DailyReportRecord) async {
        var record = record
        let report = loadReport(record)
        let dayLabel = report?.dayLabel ?? record.day
        let url = link(record)
        var lines = ["Aloha! Here's the Ohana report for \(dayLabel).", ""]
        for stat in (report?.glance ?? []).prefix(4) {
            lines.append("• \(stat.label): \(stat.value)" + (stat.change.map { $0 == "same" ? "" : " (\($0) vs last \(report?.weekday ?? "week"))" } ?? ""))
        }
        lines.append("")
        if record.status == "built" {
            let minutes = record.seconds.map { max(1, Int(($0 / 60).rounded())) }
            lines.append("Watch the video\(minutes.map { " (about \($0) min)" } ?? ""), or read the numbers under it:")
        } else {
            lines.append("Today's video couldn't be built, but the numbers are on the page:")
        }
        lines.append(url)
        lines.append("")
        lines.append("The link is private and works for 30 days. Forward it to anyone who should see it.")
        let body = lines.joined(separator: "\n")
        let html = """
        <div style="font-family:-apple-system,Segoe UI,sans-serif;max-width:480px;color:#241b2e">
        <p>Aloha! Here's the Ohana report for <strong>\(SharePages.escape(dayLabel))</strong>.</p>
        \(record.status == "built" ? "<p><a href=\"\(url)\"><img src=\"\(url)/poster.jpg\" alt=\"Play the report\" width=\"270\" style=\"border-radius:16px;border:1px solid #ece1d3\"></a></p>" : "<p>Today's video couldn't be built, but the numbers are on the page.</p>")
        <ul>\((report?.glance ?? []).prefix(4).map { "<li>\(SharePages.escape($0.label)): <strong>\(SharePages.escape($0.value))</strong></li>" }.joined())</ul>
        <p><a href="\(url)" style="display:inline-block;background:#ff2f8f;color:#fff;padding:12px 20px;border-radius:999px;text-decoration:none;font-weight:700">Open the report</a></p>
        <p style="color:#6b5f75;font-size:13px">Private link, works for 30 days.</p>
        </div>
        """
        let sender = EmailSenderFactory.make(client: app.client, logger: app.logger)
        for address in recipients() {
            do {
                try await sender.send(to: address, subject: "Ohana daily report: \(dayLabel)", body: body, html: html)
            } catch {
                app.logger.error("Daily report email to an admin failed: \(error)")
            }
        }
        record.emailedAt = ISO8601DateFormatter().string(from: Date())
        try? DailyReportStore.shared.upsert(record)
    }

    static func sendReminder(_ app: Application, day: String) async {
        let body = """
        Aloha! No Heartland tickets are on the website yet for \(day), so today's noon report won't have sales in it.

        To add them (about 2 minutes):
        1. In Heartland (Genius), open Reports and run a ticket or item report for \(day).
        2. Export it as CSV.
        3. Upload it at \(PublicBaseURL.get())/pos-orders.html

        Upload before 11:30am and the report will include sales, top sellers and what to stock up on.
        """
        let sender = EmailSenderFactory.make(client: app.client, logger: app.logger)
        for address in recipients() {
            try? await sender.send(to: address, subject: "Upload yesterday's Heartland tickets by 11:30", body: body)
        }
    }

    // MARK: The private page

    static func page(record: DailyReportRecord, report: DailyReportData?) -> String {
        let e = SharePages.escape
        let base = "/r/\(record.token)"
        var html = """
        <!doctype html><html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="robots" content="noindex, nofollow">
        <title>Ohana daily report: \(e(report?.dayLabel ?? record.day))</title>
        <style>
        body{margin:0;background:#fbf6ee;color:#241b2e;font:17px/1.45 -apple-system,"Segoe UI",system-ui,sans-serif}
        main{max-width:560px;margin:0 auto;padding:16px}
        h1{font-size:24px;margin:8px 0 4px}h2{font-size:19px;margin:22px 0 6px;color:#4b2e83}
        .muted{color:#6b5f75}.card{background:#fff;border:1px solid #ece1d3;border-radius:16px;padding:12px 16px;margin:10px 0}
        video{width:100%;border-radius:18px;background:#14101c;aspect-ratio:9/16}
        table{width:100%;border-collapse:collapse}td{padding:6px 0;border-bottom:1px solid #f1e8dc}td:last-child{text-align:right;font-weight:700}
        .up{color:#16803d}.down{color:#dc0066}a{color:#dc0066}ul{padding-left:20px;margin:6px 0}
        </style></head><body><main>
        <h1>Ohana daily report</h1>
        <div class="muted">\(e(report?.dayLabel ?? record.day))</div>
        """
        if record.status == "built" {
            html += """
            <p><video controls playsinline preload="metadata" poster="\(base)/poster.jpg" src="\(base)/report.mp4"></video></p>
            <p><a href="\(base)/report.mp3">Listen to the audio only</a> (handy while driving)</p>
            """
        } else {
            html += "<p class=\"card\">The video for this day couldn't be built. The numbers are below.</p>"
        }
        guard let r = report else { return html + "</main></body></html>" }
        func items(_ list: [String]) -> String { "<ul>" + list.map { "<li>\(e($0))</li>" }.joined() + "</ul>" }
        html += "<h2>At a glance</h2><div class=\"card\"><table>"
        for stat in r.glance {
            let change = stat.change.map { $0 == "same" ? "" : " <span class=\"\($0.hasPrefix("-") ? "down" : "up")\">\(e($0))</span>" } ?? ""
            html += "<tr><td>\(e(stat.label))<br><span class=\"muted\">\(e(stat.previous ?? ""))</span></td><td>\(e(stat.value))\(change)</td></tr>"
        }
        html += "</table></div>"
        if !r.notes.isEmpty { html += items(r.notes) }
        let hours = r.ticketsByHour.isEmpty ? r.qrByHour : r.ticketsByHour
        if let peak = r.peakHourLabel {
            html += "<h2>When it was busy</h2><p>Peak: <strong>\(e(peak))</strong> (\(r.ticketsByHour.isEmpty ? "QR visits" : "tickets opened")). "
            html += hours.filter { $0.count > 0 }.map { "\(e($0.label)) \($0.count)" }.joined(separator: " · ") + "</p>"
        }
        func dishes(_ title: String, _ list: [DailyReportDish]) {
            guard !list.isEmpty else { return }
            html += "<h2>\(e(title))</h2>" + items(list.map { "\($0.name): \($0.detail)" })
        }
        dishes("Top sellers", r.topOrdered)
        dishes("Most opened on the QR menu", r.topViewed)
        dishes("On the rise", r.rising)
        dishes("Stock up on (last 7 days)", r.stockUp)
        if !r.rotation.isEmpty { html += "<h2>Not opened or ordered in 14 days</h2>" + items(r.rotation) }
        if !r.noPhotoViewed.isEmpty { html += "<h2>Getting looks, but no photo</h2>" + items(r.noPhotoViewed) }
        if !r.emptySearches.isEmpty { html += "<h2>Searches that found nothing (7 days)</h2>" + items(r.emptySearches.map { "\"\($0.label)\" ×\($0.count)" }) }
        if !r.quietTables.isEmpty { html += "<h2>No scans all week</h2><p>\(e(r.quietTables.joined(separator: ", ")))</p>" }
        if r.mood.feedbackCount > 0 || r.mood.reviewPromptShown > 0 {
            var mood: [String] = []
            if r.mood.feedbackCount > 0 { mood.append("\(r.mood.feedbackCount) feedback" + (r.mood.averageRating.map { String(format: ", %.1f stars", $0) } ?? "")) }
            if r.mood.reviewPromptShown > 0 { mood.append("Google review card: \(r.mood.reviewPromptShown) shown, \(r.mood.reviewPromptTapped) tapped (7 days)") }
            html += "<h2>How guests felt</h2>" + items(mood)
        }
        if let special = r.special { html += "<h2>Try this special</h2><div class=\"card\"><strong>\(e(special.title))</strong><br>\(e(special.reason))</div>" }
        var next: [String] = []
        if let today = r.todayHours { next.append(today) }
        next += r.todayDeals
        for day in r.ahead where day.parties > 0 { next.append("\(day.label): \(day.parties) bookings, \(day.covers) guests") }
        next += r.largeParties.map { "Large party: \($0.size) guests, \($0.when)" }
        if !next.isEmpty { html += "<h2>Next 24 hours</h2>" + items(next) }
        html += "<p class=\"muted\">Private link. Works until \(e(String(record.expiresAt.prefix(10)))). Numbers are aggregates only.</p></main></body></html>"
        return html
    }

    static func privateHeaders(_ response: Response) {
        response.headers.replaceOrAdd(name: .cacheControl, value: "no-store")
        response.headers.replaceOrAdd(name: "X-Robots-Tag", value: "noindex, nofollow")
        response.headers.replaceOrAdd(name: "Referrer-Policy", value: "no-referrer")
    }
}

func registerDailyReportRoutes(_ app: Application) {
    app.get("r", ":token") { req async throws -> Response in
        guard let token = req.parameters.get("token"), let record = DailyReportStore.shared.link(token: token) else { throw Abort(.notFound) }
        let response = Response(status: .ok, body: .init(string: DailyReportJob.page(record: record, report: DailyReportJob.loadReport(record))))
        response.headers.contentType = .html
        DailyReportJob.privateHeaders(response)
        return response
    }

    app.get("r", ":token", ":file") { req async throws -> Response in
        guard let token = req.parameters.get("token"), let file = req.parameters.get("file"),
              ["report.mp4", "report.mp3", "poster.jpg"].contains(file),
              let record = DailyReportStore.shared.link(token: token) else { throw Abort(.notFound) }
        let path = DailyReportStore.shared.directory(for: record.day).appendingPathComponent(file).path
        guard FileManager.default.fileExists(atPath: path) else { throw Abort(.notFound) }
        let response = try await req.fileio.asyncStreamFile(at: path)
        DailyReportJob.privateHeaders(response)
        return response
    }

    struct ReportsList: Content {
        var settings: DailyReportSettings
        var building: Bool
        var reports: [Entry]
        struct Entry: Content {
            var day: String
            var status: String
            var error: String?
            var builtAt: String
            var emailedAt: String?
            var expiresAt: String
            var seconds: Double?
            var url: String
        }
    }

    app.get("api", "daily-reports") { req async throws -> Response in
        try requireAdmin(req)
        let list = ReportsList(
            settings: DailyReportStore.shared.settings(),
            building: await DailyReportJob.isBuilding(),
            reports: DailyReportStore.shared.all().map {
                .init(day: $0.day, status: $0.status, error: $0.error, builtAt: $0.builtAt, emailedAt: $0.emailedAt,
                      expiresAt: $0.expiresAt, seconds: $0.seconds, url: DailyReportJob.link($0))
            }
        )
        let response = try await list.encodeResponse(for: req)
        response.headers.replaceOrAdd(name: .cacheControl, value: "no-store")
        return response
    }

    app.put("api", "daily-reports", "settings") { req throws -> DailyReportSettings in
        try requireAdmin(req)
        var settings = try req.content.decode(DailyReportSettings.self)
        settings.recipients = settings.recipients
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard settings.recipients.allSatisfy({ $0.contains("@") && $0.contains(".") && !$0.contains(" ") }) else {
            throw Abort(.badRequest, reason: "Each recipient needs to be an email address.")
        }
        guard settings.recipients.count <= 10 else { throw Abort(.badRequest, reason: "Up to 10 recipients.") }
        try DailyReportStore.shared.saveSettings(settings)
        return settings
    }

    // Builds the most recent business day's report in the background; the
    // staff page polls GET /api/daily-reports until `building` is false.
    app.post("api", "daily-reports", "build") { req async throws -> Response in
        try requireAdmin(req)
        guard !(await DailyReportJob.isBuilding()) else { throw Abort(.conflict, reason: "A report is already being built.") }
        let application = req.application
        Task.detached { await DailyReportJob.buildNow(application) }
        return Response(status: .accepted)
    }
}
