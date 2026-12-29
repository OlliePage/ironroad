import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Collection log route")
struct CollectionLogRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingCollectionLog: CollectionLogStore {
        let payload: CollectionLogPayload
        private(set) var users: [UserID] = []

        init(payload: CollectionLogPayload) {
            self.payload = payload
        }

        func collectionLog(for user: UserID) -> CollectionLogPayload {
            users.append(user)
            return payload
        }
    }

    private struct UnavailableCollectionLog: CollectionLogStore {
        struct Unavailable: Error {}
        func collectionLog(for user: UserID) async throws -> CollectionLogPayload {
            throw Unavailable()
        }
    }

    private static let sample = CollectionLog.build(
        templates: [
            CollectionLogTemplate(
                id: "bench", title: "Bench Press", muscleGroup: "chest",
                skill: .chest, isCustom: false
            ),
            CollectionLogTemplate(
                id: "row", title: "Barbell Row", muscleGroup: "upper_back",
                skill: .back, isCustom: false
            )
        ],
        statistics: [
            "bench": CollectionLogTemplateStatistics(
                sessions: 12,
                bestEstimatedOneRepMaxKilograms: 110,
                lifetimeVolumeKilograms: 24_000,
                firstLoggedAt: Date(timeIntervalSince1970: 1_788_000_000)
            )
        ]
    )

    private func makeApplication(
        collectionLog: (any CollectionLogStore)?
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
            collectionLog: collectionLog
        ))
    }

    @Test("The log is served to the read key, decodes, and is read for the resolved account")
    func servesTheLog() async throws {
        let store = RecordingCollectionLog(payload: Self.sample)
        try await makeApplication(collectionLog: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/collection-log",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            let decoder = JSONDecoder()
            let payload = try decoder.decode(
                CollectionLogPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload == Self.sample)
            #expect(payload.filled == 1)
            #expect(payload.total == 2)
            #expect(payload.groups.first { $0.key == "chest" }?.entries.first?.tier == 2)
        }
        #expect(await store.users == [.owner])
    }

    @Test("Without the read key the log is refused")
    func requiresTheReadKey() async throws {
        let store = RecordingCollectionLog(payload: Self.sample)
        try await makeApplication(collectionLog: store).test(.router) { client in
            let missing = try await client.execute(uri: "/collection-log", method: .get)
            #expect(missing.status == .unauthorized)
            let wrong = try await client.execute(
                uri: "/collection-log",
                method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            )
            #expect(wrong.status == .unauthorized)
        }
        #expect(await store.users.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503")
    func unavailableAnswers503() async throws {
        try await makeApplication(collectionLog: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/collection-log",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
        try await makeApplication(collectionLog: UnavailableCollectionLog()).test(.router) { client in
            let response = try await client.execute(
                uri: "/collection-log",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }
}
