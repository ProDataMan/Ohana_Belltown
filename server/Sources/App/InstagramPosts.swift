import Vapor

/// The "Latest on Instagram" posts on the home page, picked by staff on
/// /instagram-admin.html by pasting post links. Shown with Instagram's own
/// embed, so no Instagram login or API key is needed.
struct InstagramPostsData: Codable, Content, Equatable {
    /// Post or reel links, newest first: https://www.instagram.com/p/<code>/
    var posts: [String]

    static let maxPosts = 6

    /// The clean permalink for a pasted post/reel link, or nil if it isn't one.
    static func permalink(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let host = url.host?.lowercased(),
              host == "instagram.com" || host == "www.instagram.com" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        // /p/<code>, /reel/<code>, or /<account>/p/<code>
        guard let kindIndex = parts.firstIndex(where: { $0 == "p" || $0 == "reel" }), kindIndex + 1 < parts.count else { return nil }
        let code = parts[kindIndex + 1]
        guard !code.isEmpty, code.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
        return "https://www.instagram.com/\(parts[kindIndex])/\(code)/"
    }
}

final class InstagramPostsStore: @unchecked Sendable {
    static let shared = InstagramPostsStore()

    private let lock = NSLock()
    private var fileURL = URL(fileURLWithPath: "Data/instagram-posts.json")
    private var data = InstagramPostsData(posts: [])
    private var loaded = false

    func configure(dataDirectory: String) {
        lock.lock()
        defer { lock.unlock() }
        fileURL = URL(fileURLWithPath: dataDirectory).appendingPathComponent("instagram-posts.json")
        loaded = false
    }

    func get() -> InstagramPostsData {
        lock.lock()
        defer { lock.unlock() }
        if !loaded {
            if let raw = FileManager.default.contents(atPath: fileURL.path),
               let stored = try? JSONDecoder().decode(InstagramPostsData.self, from: raw) {
                data = stored
            }
            loaded = true
        }
        return data
    }

    @discardableResult
    func save(_ incoming: InstagramPostsData) throws -> InstagramPostsData {
        var cleaned: [String] = []
        for raw in incoming.posts where !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let link = InstagramPostsData.permalink(raw) else {
                throw Abort(.badRequest, reason: "\"\(raw)\" isn't an Instagram post link. Open the post, tap ⋯ → Copy link, and paste that.")
            }
            if !cleaned.contains(link) { cleaned.append(link) }
        }
        guard cleaned.count <= InstagramPostsData.maxPosts else {
            throw Abort(.badRequest, reason: "Up to \(InstagramPostsData.maxPosts) posts.")
        }
        lock.lock()
        defer { lock.unlock() }
        data = InstagramPostsData(posts: cleaned)
        loaded = true
        try JSONEncoder().encode(data).write(to: fileURL, options: .atomic)
        return data
    }
}
