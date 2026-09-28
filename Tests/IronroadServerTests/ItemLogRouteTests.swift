import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Item log route")
struct ItemLogRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingItemLog: ItemLogStore {
        let payload: ItemLogPayload
        private(set) var users: [UserID] = []

        init(payload: ItemLogPayload) {
            self.payload = payload
        }

        func itemLog(for user: UserID) -> ItemLogPayload {
            users.append(user)
            return payload
        }
    }

    private struct UnavailableItemLog: ItemLogStore {
        struct Unavailable: Error {}
        func itemLog(for user: UserID) async throws -> ItemLogPayload {
            throw Unavailable()
        }
    }

    private static let sample = ItemLogBook.payload(counts: ["moor_cudgel": 3, "lamp_lesser": 1])

    private func makeApplication(
        itemLog: (any ItemLogStore)?
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            itemLog: itemLog
        ))
    }

    @Test("The item log is served to the read key, decodes, and is read for the resolved account")
    func servesItemLog() async throws {
        let store = RecordingItemLog(payload: Self.sample)
        try await makeApplication(itemLog: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/item-log",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            let decoder = JSONDecoder()
            let payload = try decoder.decode(ItemLogPayload.self, from: Data(buffer: response.body))
            #expect(payload == Self.sample)
            #expect(payload.obtainedCount == 2)
        }
        #expect(await store.users == [.owner])
    }

    @Test("Without the read key, the item log is refused")
    func requiresTheReadKey() async throws {
        let store = RecordingItemLog(payload: Self.sample)
        try await makeApplication(itemLog: store).test(.router) { client in
            let missing = try await client.execute(uri: "/item-log", method: .get)
            #expect(missing.status == .unauthorized)
            let wrong = try await client.execute(
                uri: "/item-log",
                method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            )
            #expect(wrong.status == .unauthorized)
        }
        #expect(await store.users.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503")
    func unavailableAnswers503() async throws {
        try await makeApplication(itemLog: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/item-log",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
        try await makeApplication(itemLog: UnavailableItemLog()).test(.router) { client in
            let response = try await client.execute(
                uri: "/item-log",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }
}
