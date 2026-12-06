import Vapor

/// "Site last updated" on the home page, from real dates instead of a
/// hand-typed one: the later of
/// - the commit date of the code that's running (the deploy workflow passes
///   it in as SITE_UPDATED_AT; locally, the server program's own build time),
/// - the last menu change staff made (Menu.lastUpdated, a yyyy-MM-dd date).
struct SiteUpdatedResponse: Content {
    /// ISO 8601 date-time.
    var updatedAt: String
}

enum SiteUpdated {
    static func deployedAt() -> Date? {
        if let raw = Environment.get("SITE_UPDATED_AT")?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return ISO8601DateFormatter().date(from: raw)
        }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        return (try? FileManager.default.attributesOfItem(atPath: executable.path))?[.modificationDate] as? Date
    }

    /// A menu date (yyyy-MM-dd, UTC) as noon UTC that day.
    static func menuChangedAt(_ day: String) -> Date? {
        ISO8601DateFormatter().date(from: "\(day)T12:00:00Z")
    }

    static func latest(deployedAt: Date?, menuDay: String?) -> Date? {
        [deployedAt, menuDay.flatMap(menuChangedAt)].compactMap { $0 }.max()
    }

    static func response() -> SiteUpdatedResponse? {
        let menuDay = try? MenuStore.shared.get().lastUpdated
        guard let date = latest(deployedAt: deployedAt(), menuDay: menuDay) else { return nil }
        return SiteUpdatedResponse(updatedAt: ISO8601DateFormatter().string(from: date))
    }
}
