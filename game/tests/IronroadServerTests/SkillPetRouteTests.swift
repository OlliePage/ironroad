import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Skill pets route")
struct SkillPetRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingSkillPets: SkillPetStore {
        let payload: SkillPetsPayload
        private(set) var users: [UserID] = []

        init(payload: SkillPetsPayload) {
            self.payload = payload
        }

        func pets(for user: UserID) -> SkillPetsPayload {
            users.append(user)
            return payload
        }
    }

    private struct UnavailableSkillPets: SkillPetStore {
        struct Unavailable: Error {}
        func pets(for user: UserID) async throws -> SkillPetsPayload {
            throw Unavailable()
        }
    }

    private static let sample = SkillPetsPayload(
        pets: Skill.allCases.map { skill in
            SkillPetPayload(
                skill: skill.rawValue,
                owned: skill == .chest,
                acquiredAt: skill == .chest ? Date(timeIntervalSince1970: 1_788_000_000) : nil,
                sourceWorkoutID: skill == .chest ? "w1" : nil,
                cumulativeProbability: skill == .chest ? 1 : 0.02
            )
        },
        owned: 1
    )

    private func makeApplication(
        skillPets: (any SkillPetStore)?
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
            skillPets: skillPets
        ))
    }

    @Test("Pets are served to the read key, decode, and are read for the resolved account")
    func servesPets() async throws {
        let store = RecordingSkillPets(payload: Self.sample)
        try await makeApplication(skillPets: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/pets",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            let decoder = JSONDecoder()
            let payload = try decoder.decode(
                SkillPetsPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload == Self.sample)
            #expect(payload.pets.count == Skill.allCases.count)
            #expect(payload.owned == 1)
        }
        #expect(await store.users == [.owner])
    }

    @Test("Without the read key, pets are refused")
    func requiresTheReadKey() async throws {
        let store = RecordingSkillPets(payload: Self.sample)
        try await makeApplication(skillPets: store).test(.router) { client in
            let missing = try await client.execute(uri: "/pets", method: .get)
            #expect(missing.status == .unauthorized)
            let wrong = try await client.execute(
                uri: "/pets",
                method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            )
            #expect(wrong.status == .unauthorized)
        }
        #expect(await store.users.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503")
    func unavailableAnswers503() async throws {
        try await makeApplication(skillPets: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/pets",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
        try await makeApplication(skillPets: UnavailableSkillPets()).test(.router) { client in
            let response = try await client.execute(
                uri: "/pets",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }
}
