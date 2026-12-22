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
        case webhook = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
        case wrong = "wrong-key-0d3b8f1c6a2e49758b04c9d7e1f3a562"
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    /// Makes the same thing of every key, as an identifier would whose
    /// database had failed.
    private struct Always: CallerIdentifying {
        let check: CallerCheck
        func identify(scope: AppAuthenticator.Scope, header: String?) async -> CallerCheck { check }
    }

    /// A route as the router lists it, and an address a client could call.
    private struct Route: Sendable, CustomStringConvertible {
        let method: HTTPRequest.Method
        let path: String
        let uri: String
        var description: String { "\(method) \(path)" }

        init(_ route: Router<BasicRequestContext>.RouteDescription) {
            let parts = route.path.components.map(\.description)
            method = route.method
            path = "/" + parts.joined(separator: "/")
            uri = "/" + parts.map { $0.hasPrefix("{") ? "test-value" : $0 }.joined(separator: "/")
        }
    }

    /// Everything a caller can tell two answers apart by.
    private struct Answer: Equatable {
        let status: HTTPResponse.Status
        let headers: [String]
        let body: String
        let isStored: Bool

        init(_ response: TestResponse) {
            status = response.status
            headers = response.headers.map { "\($0.name): \($0.value)" }.sorted()
            body = String(buffer: response.body)
            isStored = response.headers[.cacheControl] != "no-store"
        }
    }

    /// No store is supplied, so a route that lets a caller in goes on to say
    /// what it lacks. Who is asking has to be settled before that.
    private static func router(
        appWriteAPIKey: String? = Key.appWrite.rawValue, notificationWriteAPIKey: String? = Key.notificationWrite.rawValue,
        callers: (any CallerIdentifying)? = nil
    ) -> Router<BasicRequestContext> {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Key.webhook.rawValue),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Key.read.rawValue, appWriteAPIKey: appWriteAPIKey,
            notificationWriteAPIKey: notificationWriteAPIKey, contentPublishAPIKey: Key.contentPublish.rawValue,
            callers: callers)
    }

    /// The routes that are nobody's as a player. Every other route is.
    private static let otherRoutes: Set<String> = [
        "GET /health", "POST /webhooks/hevy", "POST /content", "GET /health/report", "GET /reconciliation"
    ]

    private static func playerRoutes(of router: Router<BasicRequestContext>) -> [Route] {
        router.routes.map(Route.init).filter { !otherRoutes.contains($0.description) }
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
        #expect(routes.count == 82, "check the new route's key, then change this number")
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
}
