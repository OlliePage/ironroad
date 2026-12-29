import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import IronroadCore
import NIOCore
import Testing

@testable import IronroadServer

@Suite("Workout source routes")
struct WorkoutSourceRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let instant = Date(timeIntervalSince1970: 1_798_000_000)

    private actor Store: WorkoutSourceStore {
        private(set) var changes: [HevySwitch.Change] = []
        func hevy(for user: UserID) -> HevySwitch { HevySwitch(changes) }
        func setHevy(on: Bool, at date: Date, for user: UserID) -> HevySwitch {
            changes.append(.init(at: date, isOn: on))
            return HevySwitch(changes)
        }
        func leaveOut(workoutID: String, endedAt: Date, at date: Date, for user: UserID) {}
        func keepsHevys(for user: UserID) -> Bool { user != .owner }
    }

    /// Somebody who is not the owner, whatever key they send.
    private struct Friend: CallerIdentifying {
        let user: UserID
        func identify(scope: AppAuthenticator.Scope, cost: RequestCost, watch: WatchCost?, header: String?) async -> CallerCheck {
            .caller(Caller(user: user, signInID: "friend"))
        }
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private func send(_ method: HTTPRequest.Method, _ key: String, _ body: String? = nil, as callers: (any CallerIdentifying)? = nil,
                      to store: Store?) async throws -> (HTTPResponse.Status, String) {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey, callers: callers, workoutSources: store, now: { Self.instant })
        return try await Application(router: router).test(.router) { client in
            try await client.execute(uri: "/workout-sources", method: method, headers: [.authorization: key],
                                     body: body.map(ByteBuffer.init(string:))) { ($0.status, String(buffer: $0.body)) }
        }
    }

    private func hevy(_ body: String) throws -> WorkoutSourcesPayload.Hevy? {
        try APIJSONCoding.decode(WorkoutSourcesPayload.self, from: Data(body.utf8)).hevy
    }

    private static let off = #"{"schemaVersion":1,"hevy":{"isOn":false}}"#

    @Test("Hevy is on until it is switched off, and says when that was")
    func readsAndChanges() async throws {
        let store = Store()
        let first = try await send(.get, Self.readKey, to: store)
        #expect(first.0 == .ok)
        #expect(try hevy(first.1) == .init(isOn: true, changedAt: nil))
        let changed = try await send(.put, Self.writeKey, Self.off, to: store)
        #expect(changed.0 == .ok)
        #expect(try hevy(changed.1) == .init(isOn: false, changedAt: Self.instant))
        #expect(try await send(.get, Self.readKey, to: store).1 == changed.1)
    }

    @Test("A player whose Hevy is not read here has no switch, and cannot change the owner's")
    func aFriend() async throws {
        let store = Store()
        let answer = try await send(.get, "", as: Friend(user: try UserID("friend")), to: store)
        #expect(answer.0 == .ok)
        #expect(try hevy(answer.1) == nil)
        #expect(answer.1.contains(#""keepsHevys":true"#), "they can still delete what came from it")
        let refused = try await send(.put, "", Self.off, as: Friend(user: try UserID("friend")), to: store)
        #expect(refused.0 == .forbidden && refused.1.contains(#""code":"hevy_unavailable""#))
        #expect(await store.changes.isEmpty)
    }

    @Test("A wrong key or a body that is not plainly on or off changes nothing", arguments: [
        (readKey, off, 401), (writeKey, "{}", 400), (writeKey, "", 400), (writeKey, #"{"schemaVersion":2,"hevy":{"isOn":false}}"#, 400),
        (writeKey, #"{"schemaVersion":1,"hevy":{}}"#, 400), (writeKey, off + String(repeating: " ", count: 1_024), 413),
    ])
    func refuses(key: String, body: String, status: Int) async throws {
        let store = Store()
        #expect(try await send(.put, key, body, to: store).0.code == status)
        #expect(await store.changes.isEmpty)
    }

    @Test("A server without the store says so")
    func unavailable() async throws {
        #expect(try await send(.get, Self.readKey, to: nil).0 == .serviceUnavailable)
        #expect(try await send(.put, Self.writeKey, Self.off, to: nil).0 == .serviceUnavailable)
    }
}
