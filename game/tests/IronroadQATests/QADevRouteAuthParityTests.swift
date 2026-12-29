import Foundation
import Hummingbird
import HummingbirdTesting
import Testing
import IronroadServer

@testable import IronroadQA

/// The `/dev` routes are hosted publicly now (`docs/operations/dev-server.md`), so the one
/// thing standing between them and anyone on the internet is the webhook secret in
/// `Authorization`. This suite proves the two properties the design calls for
/// (`docs/superpowers/specs/2026-09-06-dev-server-design.md`, "Hardened `/dev`
/// authentication"): a caller cannot tell a missing key from a wrong one, and the
/// destructive `reset` command has no route to reach it over HTTP at all.
///
/// The route list is never hand-typed. `Router<Context>.routes` (Hummingbird 2.26.0,
/// `Router+validation.swift`) reads the router's own trie, so a route added to
/// `QADevRoutes.mount` or `QAProjectionRoutes.mount` without a matching update here still
/// gets exercised — there is no separate list to forget to update.
@Suite("QA dev routes: auth parity and no reset route")
struct QADevRouteAuthParityTests {
    private static let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let wrongSecret = "Bearer wrong"

    /// Every current `/dev` route mounts on this router, exactly as
    /// `QADevClockRouteTests.makeFixture()` and `QADevFixtureRouteTests.makeFixture()` mount
    /// them, so `router.routes` reports the same routes a real deployment serves. The optional
    /// dependencies (`workoutImport`, `projection`, `scoringProcessor`, `workoutHistory`,
    /// `skillDecay`, `decayDigest`) are left `nil`: every route's `isAuthenticated` guard runs
    /// before any of them is consulted, so this suite never needs a working implementation of
    /// any of them — only `UnreachedTimeoutStore` below stands in for the one dependency an
    /// authenticated-but-otherwise-empty request could theoretically reach, and it throws if
    /// that ever happens.
    private static func makeRouter() throws -> Router<BasicRequestContext> {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("QADevRouteAuthParityTests-\(UUID().uuidString)", isDirectory: true)
        let clock = try QAClock(
            stateFile: root.appendingPathComponent("clock.json"),
            wallClock: { Date(timeIntervalSince1970: 1_700_000_000) }
        )
        let stash = FixtureStash(directory: root.appendingPathComponent("stash", isDirectory: true))

        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(
            on: router,
            clock: clock,
            stash: stash,
            ingestLedger: InMemoryIngestLedger(),
            energyXPTimeouts: UnreachedTimeoutStore(),
            sweepBatchLimit: 1,
            authenticator: WebhookAuthenticator(expectedHeader: secret)
        )
        return router
    }

    /// `RouterPath.Element.description` renders a captured segment (`:workoutID`) as
    /// `"{workoutID}"` — the only shape a `/dev` route uses for a parameter today
    /// (`/dev/ingest/:workoutID`). Substituting a literal there turns any route
    /// `router.routes` reports, static or parameterised, into a concrete URI a test client can
    /// call, without reaching into Hummingbird's internal trie representation to do it.
    private static func concretePath(for path: RouterPath) -> String {
        "/" + path.components.map { element in
            let text = element.description
            return (text.hasPrefix("{") && text.hasSuffix("}")) ? "test-value" : text
        }.joined(separator: "/")
    }

    /// What "byte-identical" is checked against: status, header *name and value* pairs sorted
    /// so registration order cannot cause a false mismatch, and the body's bytes. Two
    /// `Response(status: .unauthorized)` values built by the same guard produce identical
    /// values here — this is what the parity test below actually compares.
    private struct ResponseFingerprint: Equatable {
        let status: HTTPResponse.Status
        let headerLines: [String]
        let body: Data

        init(_ response: TestResponse) {
            self.status = response.status
            self.headerLines = response.headers.map { "\($0.name): \($0.value)" }.sorted()
            self.body = Data(buffer: response.body)
        }
    }

    @Test("Every /dev route refuses a missing key exactly as it refuses a wrong one, and never refuses the correct one")
    func missingAndWrongKeyAreIndistinguishable() async throws {
        let router = try Self.makeRouter()
        let routes = router.routes
        // A canary, not the source of truth: `docs/operations/dev-server.md` names the count
        // in prose, so a change here is the signal to update it there too.
        #expect(routes.count == 12, "docs/operations/dev-server.md's route count must move with this")

        // `Router<Context>.RouteDescription` is not `Sendable` across module
        // boundaries, so it cannot be captured inside the `@Sendable` closure
        // `application.test(.router)` requires below. Reducing to a plain
        // `(HTTPRequest.Method, String)` pair — both genuinely `Sendable` —
        // before entering it keeps the derivation from the router while
        // satisfying strict concurrency checking.
        let routeDescriptors: [(method: HTTPRequest.Method, uri: String)] = routes.map {
            (method: $0.method, uri: Self.concretePath(for: $0.path))
        }

        let application = Application(router: router)
        try await application.test(.router) { client in
            for route in routeDescriptors {
                let uri = route.uri
                let label = "\(route.method) \(uri)"

                let missing = ResponseFingerprint(
                    try await client.execute(uri: uri, method: route.method)
                )
                let wrong = ResponseFingerprint(
                    try await client.execute(
                        uri: uri,
                        method: route.method,
                        headers: [.authorization: Self.wrongSecret]
                    )
                )
                let authenticated = ResponseFingerprint(
                    try await client.execute(
                        uri: uri,
                        method: route.method,
                        headers: [.authorization: Self.secret]
                    )
                )

                #expect(missing.status == .unauthorized, "\(label) with no header")
                #expect(wrong.status == .unauthorized, "\(label) with a wrong header")
                #expect(missing == wrong, "\(label): missing- and wrong-key refusals must be byte-identical")
                #expect(authenticated.status != .unauthorized, "\(label) with the correct key must not be refused")
            }
        }
    }

    @Test("No /dev route can reach the destructive reset — it stays CLI-only")
    func noResetRouteExists() throws {
        // `reset` (game/sources/ironroad-qa/ResetCommand.swift) is invoked only from
        // `ironroad-qa`'s own entrypoint, against the local filesystem and a `QAServerClient`
        // health probe — nothing under `game/sources/IronroadQA`'s `mount` functions calls it, and
        // this is the structural proof: whatever the router actually serves, none of it names
        // "reset".
        let router = try Self.makeRouter()
        let resetLike = router.routes.filter { $0.path.description.lowercased().contains("reset") }
        #expect(resetLike.isEmpty, "found a route that could reach reset: \(resetLike)")
    }
}

/// `/dev/clock/advance` and `/dev/clock/set` are the only two routes this suite mounts that
/// could reach the sweep at all, and only once a body has decoded — every request this suite
/// sends is bodyless, so decoding fails first and the sweep never runs. This stub exists only
/// so `QADevRoutes.mount` has something to hold; a call reaching it would mean one of those
/// routes stopped decoding before sweeping, which this suite would then want to know about.
private actor UnreachedTimeoutStore: WorkoutEnergyXPTimeoutStore {
    private struct UnexpectedCall: Error {}

    func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
        throw UnexpectedCall()
    }
}
