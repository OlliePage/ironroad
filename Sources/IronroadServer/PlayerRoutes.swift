import Hummingbird

/// Registers the routes that belong to a player, and is the one place that
/// asks who is calling.
///
/// A handler is given the `Caller` and never sees a key, so no route can
/// answer before that is settled, or check a key and lose track of whose it is.
///
/// Each route has one kind of key. It is shut to a Watch's own key unless its
/// own line says `watch:`, which is also what such a request counts as. The list
/// is in `docs/superpowers/specs/2026-12-26-watch-key-design.md`, and
/// `WatchKeyRouteTests` holds it.
struct PlayerRoutes {
    typealias Handler = @Sendable (Request, BasicRequestContext, Caller) async -> Response

    /// How a route words a refusal. Installed apps already receive these, so
    /// each route keeps the body it has always sent.
    enum Refusal: Sendable {
        /// The status alone.
        case bare
        /// The usual error body, with these words for a key that is no good.
        case saying(String)

        static let standard = saying("The supplied credential is not authorised for this route.")

        fileprivate func answer(_ status: HTTPResponse.Status, code: String, message: String? = nil) -> Response {
            switch self {
            case .bare: Response(status: status)
            case .saying(let words): apiError(status, code: code, message: message ?? words)
            }
        }
    }

    let router: Router<BasicRequestContext>
    let callers: any CallerIdentifying
    /// Counts what each player's requests cost the server. Nil measures nothing.
    var meter: UsageMeter?

    func get(
        _ path: RouterPath, _ scope: AppAuthenticator.Scope, cost: RequestCost = .ordinary, watch: WatchCost? = nil,
        refusal: Refusal = .standard, _ handler: @escaping Handler
    ) {
        add(.get, path, scope, cost, watch, refusal, handler)
    }

    func post(
        _ path: RouterPath, _ scope: AppAuthenticator.Scope, cost: RequestCost = .ordinary, watch: WatchCost? = nil,
        refusal: Refusal = .standard, _ handler: @escaping Handler
    ) {
        add(.post, path, scope, cost, watch, refusal, handler)
    }

    func put(
        _ path: RouterPath, _ scope: AppAuthenticator.Scope, watch: WatchCost? = nil, refusal: Refusal = .standard,
        _ handler: @escaping Handler
    ) {
        add(.put, path, scope, .ordinary, watch, refusal, handler)
    }

    func delete(
        _ path: RouterPath, _ scope: AppAuthenticator.Scope, cost: RequestCost = .ordinary, watch: WatchCost? = nil,
        refusal: Refusal = .standard, _ handler: @escaping Handler
    ) {
        add(.delete, path, scope, cost, watch, refusal, handler)
    }

    private func add(
        _ method: HTTPRequest.Method, _ path: RouterPath, _ scope: AppAuthenticator.Scope, _ cost: RequestCost,
        _ watch: WatchCost?, _ refusal: Refusal, _ handler: @escaping Handler
    ) {
        router.on(path, method: method) { [callers, meter] request, context -> Response in
            var response: Response
            switch await callers.identify(scope: scope, cost: cost, watch: watch, header: request.headers[.authorization]) {
            case .caller(let caller):
                if let meter {
                    response = await meter.request(from: caller.user, sentBytes: { $0.body.contentLength ?? 0 }) {
                        await handler(request, context, caller)
                    }
                } else {
                    response = await handler(request, context, caller)
                }
            case .missing, .mismatch:
                response = refusal.answer(.unauthorized, code: "unauthorized")
            case .notAllowed:
                response = refusal.answer(.forbidden, code: "key_not_allowed", message: "A Watch may not do this.")
            case .unavailable:
                response = refusal.answer(.serviceUnavailable, code: "service_unavailable",
                    message: "The service is temporarily unavailable.")
            case .tooMany:
                response = refusal.answer(.tooManyRequests, code: "too_many_requests",
                    message: "There have been too many requests. Try again in a minute.")
                response.headers[.retryAfter] = "60"
            }
            // Every answer here is one player's own, so nothing between the
            // server and their phone may keep a copy.
            response.headers[.cacheControl] = "no-store"
            return response
        }
    }
}
