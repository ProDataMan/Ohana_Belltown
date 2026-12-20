import Vapor

struct AppleCallbackBody: Content {
    var code: String?
    var state: String?
    var error: String?
    var user: String?
}

private func makeState(audience: String, mode: String) -> String {
    "\(UUID().uuidString):\(audience):\(mode)"
}

private func parseState(_ state: String) -> (csrf: String, audience: String, mode: String)? {
    let parts = state.split(separator: ":", maxSplits: 2).map(String.init)
    guard parts.count == 3 else { return nil }
    return (parts[0], parts[1], parts[2])
}

/// Wraps the part of an OAuth callback that can fail after the code/state
/// checks pass — a provider API hiccup, our own store, anything. Any throw
/// in here redirects to a friendly error page instead of letting Vapor's
/// raw error response reach the browser: undecorated, a full-page
/// navigation to an error response with no file extension in the URL gets
/// downloaded as a file instead of shown (this is exactly how a Facebook
/// Graph API content-type quirk once turned into a customer's browser
/// downloading "callback.json" mid-login — see
/// FacebookOAuth.decodeFacebookJSON's doc comment). Logged server-side so
/// the real cause is still diagnosable from the Container App logs.
private func oauthCallbackFallback(_ req: Request, errorRedirect: String, work: () async throws -> Response) async -> Response {
    do {
        return try await work()
    } catch {
        req.logger.error("OAuth callback failed: \(error)")
        return req.redirect(to: errorRedirect)
    }
}

private func finishStaffOAuth(_ req: Request, info: OAuthUserInfo, provider: OAuthProvider, mode: String) throws -> Response {
    if mode == "link" {
        let currentStaff = try requireLogin(req)
        try UserStore.shared.linkOAuth(id: currentStaff.id, provider: provider, providerId: info.providerId, pictureURL: info.pictureURL, email: info.email)
        return req.redirect(to: "/account.html")
    }
    guard let staff = try? UserStore.shared.findByOAuth(provider: provider, providerId: info.providerId) else {
        return req.redirect(to: "/login?error=not_linked")
    }
    if let pictureURL = info.pictureURL {
        try? UserStore.shared.setPhotoIfMissing(id: staff.id, pictureURL: pictureURL)
    }
    try? UserStore.shared.setEmailIfMissing(id: staff.id, email: info.email)
    req.session.data["userId"] = staff.id
    return req.redirect(to: "/logged-in")
}

func registerOAuthRoutes(_ app: Application) throws {
    let base = PublicBaseURL.get()

    // Shared post-login destination — figures out whether the current
    // session is staff or a customer and sends them to the right place.
    // Also what OAuth sign-ins land on, so both flows end up here.
    app.get("logged-in") { req -> Response in
        if (try? currentUser(req)) != nil {
            return req.redirect(to: "/staff")
        }
        if (try? currentCustomer(req)) != nil {
            return req.redirect(to: "/my-account.html")
        }
        return req.redirect(to: "/login")
    }

    // MARK: Google — one shared callback URL for both customers and staff,
    // dispatched by the `audience` embedded in `state`. This means only a
    // single redirect URI needs to be registered in Google Cloud Console.

    app.get("auth", "google", "customer") { req -> Response in
        let state = makeState(audience: "customer", mode: "signin")
        req.session.data["oauthState"] = state
        let url = try GoogleOAuth.authorizationURL(state: state, redirectURI: "\(base)/auth/google/callback")
        return req.redirect(to: url)
    }

    app.get("auth", "google", "staff") { req throws -> Response in
        let mode = req.query[String.self, at: "mode"] ?? "signin"
        if mode == "link" {
            try requireLogin(req)
        }
        let state = makeState(audience: "staff", mode: mode)
        req.session.data["oauthState"] = state
        let url = try GoogleOAuth.authorizationURL(state: state, redirectURI: "\(base)/auth/google/callback")
        return req.redirect(to: url)
    }

    app.get("auth", "google", "callback") { req async -> Response in
        guard let code = req.query[String.self, at: "code"],
              let state = req.query[String.self, at: "state"],
              state == req.session.data["oauthState"],
              let parsed = parseState(state) else {
            return req.redirect(to: "/login?error=oauth_failed")
        }
        req.session.data["oauthState"] = nil
        let errorRedirect = parsed.audience == "customer" ? "/account-login?error=oauth_failed" : "/login?error=oauth_failed"
        return await oauthCallbackFallback(req, errorRedirect: errorRedirect) {
            let info = try await GoogleOAuth.exchangeCodeAndFetchUser(
                code: code, redirectURI: "\(base)/auth/google/callback", client: req.client
            )

            if parsed.audience == "customer" {
                let customer = try CustomerUserStore.shared.findOrCreateFromOAuth(
                    provider: .google, providerId: info.providerId, email: info.email, displayName: info.displayName,
                    pictureURL: info.pictureURL, birthday: info.birthday
                )
                req.session.data["customerId"] = customer.id
                return req.redirect(to: "/logged-in")
            }
            return try finishStaffOAuth(req, info: info, provider: .google, mode: parsed.mode)
        }
    }

    // MARK: Facebook — one shared callback URL for both customers and staff,
    // same dispatch-by-state pattern as Google. Hidden in the UI until
    // FACEBOOK_OAUTH_APP_ID / FACEBOOK_OAUTH_APP_SECRET are configured.

    app.get("auth", "facebook", "customer") { req -> Response in
        let state = makeState(audience: "customer", mode: "signin")
        req.session.data["oauthState"] = state
        let url = try FacebookOAuth.authorizationURL(state: state, redirectURI: "\(base)/auth/facebook/callback")
        return req.redirect(to: url)
    }

    app.get("auth", "facebook", "staff") { req throws -> Response in
        let mode = req.query[String.self, at: "mode"] ?? "signin"
        if mode == "link" {
            try requireLogin(req)
        }
        let state = makeState(audience: "staff", mode: mode)
        req.session.data["oauthState"] = state
        let url = try FacebookOAuth.authorizationURL(state: state, redirectURI: "\(base)/auth/facebook/callback")
        return req.redirect(to: url)
    }

    app.get("auth", "facebook", "callback") { req async -> Response in
        guard let state = req.query[String.self, at: "state"],
              state == req.session.data["oauthState"],
              let parsed = parseState(state) else {
            return req.redirect(to: "/login?error=oauth_failed")
        }
        req.session.data["oauthState"] = nil
        let errorRedirect = parsed.audience == "customer" ? "/account-login?error=oauth_failed" : "/login?error=oauth_failed"
        guard let code = req.query[String.self, at: "code"], !code.isEmpty else {
            return req.redirect(to: errorRedirect)
        }
        return await oauthCallbackFallback(req, errorRedirect: errorRedirect) {
            let info = try await FacebookOAuth.exchangeCodeAndFetchUser(
                code: code, redirectURI: "\(base)/auth/facebook/callback", client: req.client
            )

            if parsed.audience == "customer" {
                let customer = try CustomerUserStore.shared.findOrCreateFromOAuth(
                    provider: .facebook, providerId: info.providerId, email: info.email, displayName: info.displayName,
                    pictureURL: info.pictureURL, birthday: info.birthday
                )
                req.session.data["customerId"] = customer.id
                return req.redirect(to: "/logged-in")
            }
            return try finishStaffOAuth(req, info: info, provider: .facebook, mode: parsed.mode)
        }
    }

    // MARK: Facebook — Data Deletion Request callback (Facebook Login →
    // Settings → Data Deletion Request URL). Facebook calls this directly,
    // server-to-server, when a user asks Facebook to have us delete their
    // data — no session or browser involved. Deletion happens synchronously,
    // so the status page we hand back is always accurate by the time the
    // user could visit it.

    struct FacebookDataDeletionRequestBody: Content {
        var signed_request: String
    }

    app.post("auth", "facebook", "data-deletion") { req throws -> Response in
        let body = try req.content.decode(FacebookDataDeletionRequestBody.self)
        let facebookUserId = try FacebookDataDeletion.parseUserId(signedRequest: body.signed_request)

        try CustomerUserStore.shared.deleteByFacebookId(facebookUserId)
        try UserStore.shared.unlinkFacebookId(facebookUserId)

        let confirmationCode = try DeletionReceiptStore.shared.issue()
        let res = Response(status: .ok)
        try res.content.encode(
            ["url": "\(base)/data-deletion-status?id=\(confirmationCode)", "confirmation_code": confirmationCode],
            as: .json
        )
        return res
    }

    app.get("api", "deletion-status") { req -> Response in
        let code = req.query[String.self, at: "id"] ?? ""
        let response = Response(status: .ok)
        response.headers.replaceOrAdd(name: .cacheControl, value: "no-store")
        try response.content.encode(["processed": DeletionReceiptStore.shared.contains(code)])
        return response
    }

    // MARK: Customer — Apple (hidden in the UI for now, kept working underneath)

    app.get("auth", "apple", "customer") { req -> Response in
        let state = makeState(audience: "customer", mode: "signin")
        req.session.data["oauthState"] = state
        let url = try AppleOAuth.authorizationURL(state: state, redirectURI: "\(base)/auth/apple/customer/callback")
        return req.redirect(to: url)
    }

    app.on(.POST, "auth", "apple", "customer", "callback") { req async throws -> Response in
        let body = try req.content.decode(AppleCallbackBody.self)
        guard let code = body.code, let state = body.state, state == req.session.data["oauthState"] else {
            return req.redirect(to: "/account-login?error=oauth_failed")
        }
        req.session.data["oauthState"] = nil
        return await oauthCallbackFallback(req, errorRedirect: "/account-login?error=oauth_failed") {
            let info = try await AppleOAuth.exchangeCodeAndFetchUser(
                code: code, redirectURI: "\(base)/auth/apple/customer/callback", userField: body.user, client: req.client
            )
            let customer = try CustomerUserStore.shared.findOrCreateFromOAuth(
                provider: .apple, providerId: info.providerId, email: info.email, displayName: info.displayName
            )
            req.session.data["customerId"] = customer.id
            return req.redirect(to: "/logged-in")
        }
    }

    // MARK: Staff — Apple (hidden in the UI for now, kept working underneath)

    app.get("auth", "apple", "staff") { req throws -> Response in
        let mode = req.query[String.self, at: "mode"] ?? "signin"
        if mode == "link" {
            try requireLogin(req)
        }
        let state = makeState(audience: "staff", mode: mode)
        req.session.data["oauthState"] = state
        let url = try AppleOAuth.authorizationURL(state: state, redirectURI: "\(base)/auth/apple/staff/callback")
        return req.redirect(to: url)
    }

    app.on(.POST, "auth", "apple", "staff", "callback") { req async throws -> Response in
        let body = try req.content.decode(AppleCallbackBody.self)
        guard let code = body.code, let state = body.state, state == req.session.data["oauthState"],
              let parsed = parseState(state) else {
            return req.redirect(to: "/login?error=oauth_failed")
        }
        req.session.data["oauthState"] = nil
        return await oauthCallbackFallback(req, errorRedirect: "/login?error=oauth_failed") {
            let info = try await AppleOAuth.exchangeCodeAndFetchUser(
                code: code, redirectURI: "\(base)/auth/apple/staff/callback", userField: body.user, client: req.client
            )
            return try finishStaffOAuth(req, info: info, provider: .apple, mode: parsed.mode)
        }
    }
}
