import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Strength standards route")
struct StrengthStandardsRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingStrengthStandards: StrengthStandardsStore {
        let payload: StrengthStandardsPayload
        private(set) var users: [UserID] = []

        init(payload: StrengthStandardsPayload) {
            self.payload = payload
        }

        func strengthStandards(for user: UserID) -> StrengthStandardsPayload {
            users.append(user)
            return payload
        }
    }

    private struct UnavailableStrengthStandards: StrengthStandardsStore {
        struct Unavailable: Error {}
        func strengthStandards(for user: UserID) async throws -> StrengthStandardsPayload {
            throw Unavailable()
        }
    }

    private static let sample = StrengthStandardsPayload(
        standards: StrengthStandardsRegistry.standards.map { standard in
            StrengthStandards.evaluate(
                standard,
                observations: [],
                bodyMass: { _ in nil }
            )
        }
    )

    private func makeApplication(
        strengthStandards: (any StrengthStandardsStore)?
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
            strengthStandards: strengthStandards
        ))
    }

    @Test("The report is served to the read key, decodes, and is read for the resolved account")
    func servesTheReport() async throws {
        let store = RecordingStrengthStandards(payload: Self.sample)
        try await makeApplication(strengthStandards: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/strength-standards",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            let decoder = JSONDecoder()
            let payload = try decoder.decode(
                StrengthStandardsPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload == Self.sample)
            #expect(payload.standards.count == 5)
        }
        #expect(await store.users == [.owner])
    }

    @Test("Without the read key the report is refused")
    func requiresTheReadKey() async throws {
        let store = RecordingStrengthStandards(payload: Self.sample)
        try await makeApplication(strengthStandards: store).test(.router) { client in
            let missing = try await client.execute(uri: "/strength-standards", method: .get)
            #expect(missing.status == .unauthorized)
            let wrong = try await client.execute(
                uri: "/strength-standards",
                method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            )
            #expect(wrong.status == .unauthorized)
        }
        #expect(await store.users.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503")
    func unavailableAnswers503() async throws {
        try await makeApplication(strengthStandards: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/strength-standards",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
        try await makeApplication(strengthStandards: UnavailableStrengthStandards()).test(.router) { client in
            let response = try await client.execute(
                uri: "/strength-standards",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }
}
