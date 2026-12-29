import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Workout reconciliation route")
struct ReconciliationRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingReconciliation: ReconciliationStore {
        let payload: ReconciliationPayload
        private(set) var users: [UserID] = []

        init(payload: ReconciliationPayload) {
            self.payload = payload
        }

        func cursor(for user: UserID) -> ReconciliationCursor? { nil }
        func scoringFacts(workoutIDs: [String], for user: UserID) -> [String: ScoringFact] { [:] }
        func record(_ revisions: [WorkoutRevision], observedAt: Date, for user: UserID) {}
        func advanceCursor(to since: Date, lastPassAt: Date, for user: UserID) {}

        func list(for user: UserID) -> ReconciliationPayload {
            users.append(user)
            return payload
        }
    }

    private struct UnavailableReconciliation: ReconciliationStore {
        struct Unavailable: Error {}
        func cursor(for user: UserID) async throws -> ReconciliationCursor? { nil }
        func scoringFacts(workoutIDs: [String], for user: UserID) async throws -> [String: ScoringFact] { [:] }
        func record(_ revisions: [WorkoutRevision], observedAt: Date, for user: UserID) async throws {}
        func advanceCursor(to since: Date, lastPassAt: Date, for user: UserID) async throws {}
        func list(for user: UserID) async throws -> ReconciliationPayload {
            throw Unavailable()
        }
    }

    private static let sample = ReconciliationPayload(
        lastPassAt: Date(timeIntervalSince1970: 1_800_000_100),
        since: Date(timeIntervalSince1970: 1_800_000_000),
        revisions: [
            ReconciliationRevisionPayload(
                workoutID: "w1",
                kind: .edited,
                hevyUpdatedAt: Date(timeIntervalSince1970: 1_800_003_600),
                scoredAt: Date(timeIntervalSince1970: 1_800_000_000),
                observedAt: Date(timeIntervalSince1970: 1_800_000_100),
                title: "Push day",
                standingXP: 250
            )
        ]
    )

    private func makeApplication(
        reconciliation: (any ReconciliationStore)?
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
            reconciliation: reconciliation
        ))
    }

    @Test("Reconciliation is served to the read key, decodes, and is read for the resolved account")
    func servesReconciliation() async throws {
        let store = RecordingReconciliation(payload: Self.sample)
        try await makeApplication(reconciliation: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/reconciliation",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            // Decoded with the API decoder, not a bare `JSONDecoder()`, so a
            // regression back to `writeJSONEncodable`'s default numeric date
            // shape fails here rather than only in a client nobody runs in
            // this suite.
            let payload = try APIJSONCoding.decode(
                ReconciliationPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload == Self.sample)
        }
        #expect(await store.users == [.owner])
    }

    @Test("Without the read key, reconciliation is refused")
    func requiresTheReadKey() async throws {
        let store = RecordingReconciliation(payload: Self.sample)
        try await makeApplication(reconciliation: store).test(.router) { client in
            let missing = try await client.execute(uri: "/reconciliation", method: .get)
            #expect(missing.status == .unauthorized)
            let wrong = try await client.execute(
                uri: "/reconciliation",
                method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            )
            #expect(wrong.status == .unauthorized)
        }
        #expect(await store.users.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503")
    func unavailableAnswers503() async throws {
        try await makeApplication(reconciliation: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/reconciliation",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
        try await makeApplication(reconciliation: UnavailableReconciliation()).test(.router) { client in
            let response = try await client.execute(
                uri: "/reconciliation",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }
}
