import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import IronroadCore
import NIOCore
import Testing

@testable import IronroadServer

@Suite("Fading speed routes")
struct DecaySpeedRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let instant = Date(timeIntervalSince1970: 1_704_067_200)

    private actor Store: DecaySpeedStore {
        var chosen: [SkillDecay.Speed] = []
        func current(at now: Date, for user: UserID) async throws -> DecaySpeedPayload { .init(speed: chosen.last ?? .normal, startsAt: now) }
        func choose(_ speed: SkillDecay.Speed, at now: Date, for user: UserID) async throws -> DecaySpeedPayload {
            chosen.append(speed)
            return .init(speed: speed, startsAt: now)
        }
    }

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private func send(_ method: HTTPRequest.Method, key: String, body: String? = nil, to store: Store?) async throws -> (HTTPResponse.Status, DecaySpeedPayload?) {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        let router = WebhookRouter.build(
            ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey, decaySpeed: store, now: { Self.instant })
        return try await Application(router: router).test(.router) { client in
            try await client.execute(uri: "/decay/speed", method: method, headers: [.authorization: key],
                                     body: body.map(ByteBuffer.init(string:))) { response in
                (response.status, try? APIJSONCoding.decode(DecaySpeedPayload.self, from: Data(response.body.readableBytesView)))
            }
        }
    }

    @Test("The speed is read with the read key and changed with the write key")
    func readsAndChanges() async throws {
        let store = Store()
        #expect(try await send(.get, key: Self.readKey, to: store) == (.ok, DecaySpeedPayload(speed: .normal, startsAt: Self.instant)))
        #expect(try await send(.put, key: Self.writeKey, body: #"{"speed":"hard"}"#, to: store)
            == (.ok, DecaySpeedPayload(speed: .hard, startsAt: Self.instant)))
        #expect(await store.chosen == [.hard])
    }

    @Test("A wrong key, an unknown speed or anything extra changes nothing",
          arguments: [(readKey, #"{"speed":"hard"}"#, 401), (writeKey, #"{"speed":"brutal"}"#, 400), (writeKey, #"{"speed":"hard","x":1}"#, 400),
                      (writeKey, "", 400)])
    func refuses(key: String, body: String, status: Int) async throws {
        let store = Store()
        #expect(try await send(.put, key: key, body: body, to: store).0.code == status)
        #expect(await store.chosen.isEmpty)
    }

    @Test("A server without the store says so")
    func unavailable() async throws {
        #expect(try await send(.get, key: Self.readKey, to: nil).0 == .serviceUnavailable)
    }
}
