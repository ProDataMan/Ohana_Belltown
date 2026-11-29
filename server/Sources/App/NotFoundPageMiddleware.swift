import Vapor

/// A person (a browser asking for a web page) who follows a dead link gets
/// pages/404.html, with Yoshi shrugging and links back to the menu, instead
/// of Vapor's bare JSON error. Still a real 404 status, so search engines
/// drop the address. API calls, uploads and missing files (images, scripts)
/// keep the plain 404.
struct NotFoundPageMiddleware: AsyncMiddleware {
    let publicDirectory: String

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            let response = try await next.respond(to: request)
            guard response.status == .notFound, wantsPage(request) else { return response }
            return try await page(for: request)
        } catch let error as AbortError where error.status == .notFound {
            guard wantsPage(request) else { throw error }
            return try await page(for: request)
        }
    }

    func wantsPage(_ request: Request) -> Bool {
        guard request.method == .GET || request.method == .HEAD else { return false }
        let path = request.url.path
        if path.hasPrefix("/api/") || path.hasPrefix("/uploads/") { return false }
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        if last.contains("."), !last.hasSuffix(".html") { return false }
        let accept = request.headers.first(name: .accept) ?? ""
        return accept.contains("text/html")
    }

    private func page(for request: Request) async throws -> Response {
        let response = try await request.fileio.asyncStreamFile(at: publicDirectory + "pages/404.html")
        response.status = .notFound
        return response
    }
}
