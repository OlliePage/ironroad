import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing

@testable import IronroadServer

@Suite("Quests route")
struct QuestRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingClueScrolls: ClueScrollStore {
        let payload: QuestsPayload
        private(set) var requests: [(date: Date, user: UserID)] = []

        init(payload: QuestsPayload = QuestsPayload(active: [], completed: [], perished: [])) {
            self.payload = payload
        }

        func quests(at date: Date, for user: UserID) -> QuestsPayload {
            requests.append((date, user))
            return payload
        }
    }

    private struct UnavailableClueScrolls: ClueScrollStore {
        struct Unavailable: Error {}
        func quests(at date: Date, for user: UserID) async throws -> QuestsPayload {
            throw Unavailable()
        }
    }

    private func makeApplication(
        clueScrolls: (any ClueScrollStore)?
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
            clueScrolls: clueScrolls,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private static let samplePayload = QuestsPayload(
        active: [
            ClueScrollPayload(
                id: "1", template: "sets_on_skill", conditionText: "Log 10 scored sets for Chest in one sitting",
                skill: "chest", target: 10, progress: 4,
                issuedAt: Date(timeIntervalSince1970: 1_788_000_000),
                expiresAt: Date(timeIntervalSince1970: 1_788_604_800),
                daysRemaining: 4, completedAt: nil, completedWorkoutID: nil,
                reward: [SessionDropItemPayload(itemID: "fragment_iron_frame", quantity: 2)]
            )
        ],
        completed: [],
        perished: []
    )

    @Test("GET /quests serves the read key, decodes, and reads for the resolved account")
    func servesQuests() async throws {
        let store = RecordingClueScrolls(payload: Self.samplePayload)
        try await makeApplication(clueScrolls: store).test(.router) { client in
            try await client.execute(uri: "/quests", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: QuestsPayload.self)
                #expect(payload == Self.samplePayload)
            }
        }
        let requests = await store.requests
        #expect(requests.map(\.user) == [.owner])
        #expect(requests.map(\.date) == [Self.instant])
    }

    @Test("Without the read key, GET /quests is refused")
    func requiresTheReadKey() async throws {
        let store = RecordingClueScrolls(payload: Self.samplePayload)
        try await makeApplication(clueScrolls: store).test(.router) { client in
            try await client.execute(uri: "/quests", method: .get) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(
                uri: "/quests", method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.requests.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503")
    func unavailableAnswers503() async throws {
        try await makeApplication(clueScrolls: nil).test(.router) { client in
            try await client.execute(uri: "/quests", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        try await makeApplication(clueScrolls: UnavailableClueScrolls()).test(.router) { client in
            try await client.execute(uri: "/quests", method: .get, headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
