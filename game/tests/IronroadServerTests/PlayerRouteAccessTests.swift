import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

/// Which key opens each route, read off the router itself, so a route added
/// tomorrow is held to the same rules with no list here to forget.
///
/// A phone will read 401 as "signed out" and 503 as "try later"
/// (`docs/superpowers/specs/2026-12-22-sign-in-design.md`, section 3), so a
/// 401 for anything but a key that is no good would sign a player out.
@Suite("Who may open each route")
struct PlayerRouteAccessTests {
    private enum Key: String, CaseIterable, Sendable {
        case read = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
        case appWrite = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
        case notificationWrite = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"
        case contentPublish = "publish-key-7c3a92d15e08b46f8ac1de70b95c4f21"
        case `operator` = "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42"
        case webhook = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
        case wrong = "wrong-key-0d3b8f1c6a2e49758b04c9d7e1f3a562"
    }

    private typealias Route = ListedRoute
    private typealias Answer = RouteAnswer

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    /// Only here so that `/content` gets as far as looking at the key.
    private struct NoContent: ContentStore {
        func publish(_ document: ContentDocument, at date: Date) async throws -> ContentPublishReceipt { throw CancellationError() }
    }

    /// Makes the same thing of every key, as an identifier would whose
    /// database had failed.
    private struct Always: CallerIdentifying {
        let check: CallerCheck
        func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck { check }
    }

    /// Keeps the cost each request was counted at, and what it would be from a Watch.
    private actor Costs: CallerIdentifying {
        private(set) var last: RequestCost?
        private(set) var lastFromAWatch: WatchCost?
        func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck {
            (last, lastFromAWatch) = (cost, watch)
            return .unavailable
        }
    }

    /// No store is supplied, so a route that lets a caller in goes on to say
    /// what it lacks. Who is asking has to be settled before that.
    private static func router(
        appWriteAPIKey: String? = Key.appWrite.rawValue, notificationWriteAPIKey: String? = Key.notificationWrite.rawValue,
        operatorAPIKey: String? = Key.operator.rawValue, callers: (any CallerIdentifying)? = nil
    ) -> Router<BasicRequestContext> {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Key.webhook.rawValue),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Key.read.rawValue, appWriteAPIKey: appWriteAPIKey,
            notificationWriteAPIKey: notificationWriteAPIKey, contentPublishAPIKey: Key.contentPublish.rawValue,
            operatorAPIKey: operatorAPIKey, callers: callers, content: NoContent())
    }

    /// The routes that are nobody's as a player, and the keys that open each.
    /// Every other route is a player's.
    ///
    /// The shared read key opens the two reports until the shared keys are
    /// turned off. It never opened the summary, so nothing has to be taken
    /// away from it there.
    private static let otherRoutes: [String: Set<Key>] = [
        "GET /health": Set(Key.allCases), "POST /webhooks/hevy": [.webhook], "POST /content": [.contentPublish],
        "GET /health/report": [.operator, .read], "GET /reconciliation": [.operator, .read],
        "GET /operator/summary": [.operator],
        // How a player gets their keys, so they answer without one.
        "POST /auth/apple/challenge": Set(Key.allCases), "POST /auth/apple/sign-in": Set(Key.allCases)
    ]

    private static func playerRoutes(of router: Router<BasicRequestContext>) -> [Route] {
        router.routes.map(Route.init).filter { otherRoutes[$0.description] == nil }
    }

    /// The one key that opens a player's route: the read key to read, the app
    /// write key to change anything, and the notification key for a device's
    /// registration and for marking a result as seen.
    private static func key(for route: Route) -> Key {
        if route.path.hasPrefix("/devices/") || route.path == "/outcomes/{eventID}/seen" { return .notificationWrite }
        // Resuming a fight hands back its seed, so it takes the key that can
        // send the plays.
        if route.path == "/fights/open" { return .appWrite }
        return route.method == .get ? .read : .appWrite
    }

    @Test("A player's route opens to its own key alone, and refuses no key and every other key in the same words")
    func onlyItsOwnKeyOpensARoute() async throws {
        let router = Self.router()
        let routes = Self.playerRoutes(of: router)
        // The design takes the number of player routes from here.
        #expect(routes.count == 139, "check the changed routes and their keys before updating this count")
        try await Application(router: router).test(.router) { client in
            for route in routes {
                func answer(to key: Key?) async throws -> Answer {
                    Answer(try await client.execute(uri: route.uri, method: route.method,
                        headers: key.map { [.authorization: $0.rawValue] } ?? [:]))
                }
                let refused = try await answer(to: nil)
                #expect(refused.status == .unauthorized, "\(route) with no key")
                for key in Key.allCases where key != Self.key(for: route) {
                    #expect(try await answer(to: key) == refused, "\(route) with the \(key) key")
                }
                #expect(!refused.isStored, "\(route) refused")
                let opened = try await answer(to: Self.key(for: route))
                #expect(opened.status != .unauthorized, "\(route) with its own key")
                #expect(!opened.isStored, "\(route) opened")
            }
        }
    }

    @Test("The operator's key opens the two reports and the summary, and no other key opens the summary")
    func theOperatorsRoutes() async throws {
        let router = Self.router()
        let routes = router.routes.map(Route.init).filter { Self.otherRoutes[$0.description] != nil }
        #expect(Set(routes.map(\.description)) == Set(Self.otherRoutes.keys))
        try await Application(router: router).test(.router) { client in
            for route in routes {
                for key in Key.allCases {
                    let answer = Answer(try await client.execute(uri: route.uri, method: route.method,
                        headers: [.authorization: key.rawValue]))
                    let opens = Self.otherRoutes[route.description]?.contains(key) == true
                    #expect((answer.status != .unauthorized) == opens, "\(route) with the \(key) key")
                }
            }
            for uri in ["/health/report", "/reconciliation", "/operator/summary"] {
                #expect(try await client.execute(uri: uri, method: .get).status == .unauthorized, "\(uri) with no key")
            }
            // One player's record is in it, so nothing on the way may keep a copy.
            for headers: HTTPFields in [[:], [.authorization: Key.operator.rawValue]] {
                #expect(!Answer(try await client.execute(uri: "/operator/summary", method: .get, headers: headers)).isStored)
            }
        }
    }

    @Test("A server with no operator key says so, and its reports open to the read key as they always have")
    func noOperatorKey() async throws {
        try await Application(router: Self.router(operatorAPIKey: nil)).test(.router) { client in
            for headers: HTTPFields in [[:], [.authorization: Key.operator.rawValue], [.authorization: Key.read.rawValue]] {
                let answer = Answer(try await client.execute(uri: "/operator/summary", method: .get, headers: headers))
                #expect(answer.status == .serviceUnavailable)
                #expect(answer.body.contains(#""code":"operator_unavailable""#))
                #expect(!answer.isStored)
            }
            for uri in ["/health/report", "/reconciliation"] {
                #expect(try await client.execute(uri: uri, method: .get,
                    headers: [.authorization: Key.read.rawValue]).status == .serviceUnavailable, "\(uri) opens, with no store to read")
                #expect(try await client.execute(uri: uri, method: .get,
                    headers: [.authorization: Key.operator.rawValue]).status == .unauthorized, "\(uri)")
            }
        }
    }

    @Test("A key the server was never given is the server's fault, so its routes say 503 to everyone")
    func anUnsetKeyIsNotTheCallersFault() async throws {
        let router = Self.router(appWriteAPIKey: nil, notificationWriteAPIKey: nil)
        let routes = Self.playerRoutes(of: router).filter { Self.key(for: $0) != .read }
        #expect(!routes.isEmpty)
        try await Application(router: router).test(.router) { client in
            for route in routes {
                for headers: HTTPFields in [[:], [.authorization: Self.key(for: route).rawValue]] {
                    let answer = Answer(try await client.execute(uri: route.uri, method: route.method, headers: headers))
                    #expect(answer.status == .serviceUnavailable, "\(route)")
                    #expect(!answer.isStored, "\(route)")
                }
            }
        }
    }

    @Test("When the server cannot look a key up, every player's route says 503, and never that the key is wrong")
    func aDatabaseFaultIsNotTheCallersFault() async throws {
        let router = Self.router(callers: Always(check: .unavailable))
        let routes = Self.playerRoutes(of: router)
        try await Application(router: router).test(.router) { client in
            for route in routes {
                let answer = Answer(try await client.execute(uri: route.uri, method: route.method,
                    headers: [.authorization: Self.key(for: route).rawValue]))
                #expect(answer.status == .serviceUnavailable, "\(route)")
                // The phone takes `diaries_unavailable` to mean the diaries
                // are switched off, so a fault must not borrow a route's code.
                #expect(answer.body.isEmpty || answer.body.contains(#""code":"service_unavailable""#), "\(route)")
                #expect(!answer.isStored, "\(route)")
            }
        }
    }

    @Test("A player over the limit is told to come back in a minute, on every player's route")
    func tooManyRequests() async throws {
        let router = Self.router(callers: Always(check: .tooMany))
        let routes = Self.playerRoutes(of: router)
        try await Application(router: router).test(.router) { client in
            for route in routes {
                let answer = Answer(try await client.execute(uri: route.uri, method: route.method,
                    headers: [.authorization: Self.key(for: route).rawValue]))
                #expect(answer.status == .tooManyRequests, "\(route)")
                #expect(answer.headers.contains("Retry-After: 60"), "\(route)")
                #expect(!answer.isStored, "\(route)")
            }
        }
    }

    /// Each of these replays the player's whole history while it holds the
    /// database's one write slot, so they have a lower limit.
    @Test("Only the routes that replay a player's history count as replays")
    func replays() async throws {
        let costs = Costs()
        let router = Self.router(callers: costs)
        let routes = Self.playerRoutes(of: router)
        try await Application(router: router).test(.router) { client in
            var replays: Set<String> = []
            for route in routes {
                _ = try await client.execute(uri: route.uri, method: route.method)
                if await costs.last == .replay { replays.insert(route.description) }
            }
            #expect(replays == ["POST /awards/derived", "POST /activities/health", "POST /train/workouts",
                                "GET /my-data/{kind}", "GET /my-data/{kind}/{item}",
                                "DELETE /my-data/{kind}", "DELETE /my-data/{kind}/{item}"])
        }
    }

    /// A Watch has less of everything. Three of these are ordinary from an
    /// iPhone and replay the history all the same.
    @Test("What a Watch may do counts as this, and every other route is shut to it")
    func watchCosts() async throws {
        let costs = Costs()
        let router = Self.router(callers: costs)
        let routes = Self.playerRoutes(of: router)
        try await Application(router: router).test(.router) { client in
            var open: [String: WatchCost] = [:]
            for route in routes {
                _ = try await client.execute(uri: route.uri, method: route.method)
                open[route.description] = await costs.lastFromAWatch
            }
            #expect(open == [
                "POST /auth/sign-out": .ordinary,
                "POST /drops/{workoutID}/open": .ordinary, "POST /bag/lamps/spend": .ordinary,
                "PUT /bag/worn/{slot}": .ordinary, "PUT /equipment/slots/{slot}": .ordinary,
                "POST /equipment-discoveries/{id}/action": .ordinary, "POST /bag/drink": .ordinary,
                "POST /events/{eventID}/complete": .ordinary, "POST /diaries/outings": .replay,
                "POST /diaries/seen": .ordinary, "POST /diaries/{diary}/{tier}/claim": .ordinary,
                "PUT /notification-preferences": .ordinary, "PUT /rival": .ordinary, "POST /rival/meet": .ordinary,
                "POST /rival/wager": .ordinary,
                "POST /activities/health": .replay, "POST /activities/questions/{recordID}/answer": .replay,
                "POST /body-mass": .replay,
                "POST /forecast/routines/refresh": .hevy, "POST /train/workouts": .replay,
                "POST /activities/track": .ordinary, "POST /activities/races": .ordinary
            ])
        }
    }

    @Test("A live Watch key on a route that is shut to it is told so, in the shape of the route's own refusals")
    func notAllowed() async throws {
        let refusing = Self.router(), router = Self.router(callers: Always(check: .notAllowed))
        let routes = Self.playerRoutes(of: router)
        let bare = try await Application(router: refusing).test(.router) { client in
            var bare: Set<String> = []
            for route in routes where try await client.execute(uri: route.uri, method: route.method).body.readableBytes == 0 {
                bare.insert(route.description)
            }
            return bare
        }
        #expect(!bare.isEmpty && bare.count < routes.count)
        try await Application(router: router).test(.router) { client in
            for route in routes {
                let answer = Answer(try await client.execute(uri: route.uri, method: route.method))
                #expect(answer.status == .forbidden, "\(route)")
                #expect(!answer.isStored, "\(route)")
                #expect(answer.body.contains(#""code":"key_not_allowed""#) == !bare.contains(route.description), "\(route)")
                #expect(answer.body.isEmpty == bare.contains(route.description), "\(route)")
            }
        }
    }

    /// The reports are the owner's business: one tells of the server's own
    /// health, and the other of the owner's Hevy account.
    @Test("A player's own read key opens neither report, and the shared read key opens both while there is one")
    func reportsAreNotPlayers() async throws {
        for (check, opens) in [
            (CallerCheck.caller(Caller(user: .owner, signInID: nil)), true),
            (.caller(Caller(user: .owner, signInID: "a sign-in")), false),
            // A Watch key that a shared key made has no sign-in either.
            (.caller(Caller(user: .owner, signInID: nil, isWatch: true)), false), (.notAllowed, false),
            (.unavailable, false), (.tooMany, false), (.mismatch, false), (.missing, false)
        ] {
            try await Application(router: Self.router(callers: Always(check: check))).test(.router) { client in
                for uri in ["/health/report", "/reconciliation"] {
                    let status = try await client.execute(uri: uri, method: .get,
                        headers: [.authorization: Key.wrong.rawValue]).status
                    #expect((status != .unauthorized) == opens, "\(uri) for \(check)")
                    #expect(try await client.execute(uri: uri, method: .get,
                        headers: [.authorization: Key.operator.rawValue]).status != .unauthorized, "\(uri) for the operator")
                }
            }
        }
    }
}
