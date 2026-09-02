import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Workout Energy debit route")
struct RecoveryEnergyRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let date = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingDebits: WorkoutEnergyDebitStore {
        let page: RecoveryEnergyWorkoutDebitPagePayload
        private var recordedCalls: [(after: Int64, limit: Int)] = []

        init(page: RecoveryEnergyWorkoutDebitPagePayload) {
            self.page = page
        }

        func debits(
            after sequence: Int64,
            limit: Int,
            for user: UserID
        ) -> RecoveryEnergyWorkoutDebitPagePayload {
            recordedCalls.append((sequence, limit))
            guard page.debits.contains(where: { $0.sequence > sequence }) else {
                return RecoveryEnergyWorkoutDebitPagePayload(
                    debits: [],
                    nextCursor: sequence,
                    hasMore: false
                )
            }
            return page
        }

        func calls() -> [(after: Int64, limit: Int)] { recordedCalls }
    }

    private struct UnavailableDebits: WorkoutEnergyDebitStore {
        struct Unavailable: Error {}

        func debits(
            after sequence: Int64,
            limit: Int,
            for user: UserID
        ) async throws -> RecoveryEnergyWorkoutDebitPagePayload {
            throw Unavailable()
        }
    }

    private func makeApplication(
        debits: (any WorkoutEnergyDebitStore)?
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
            workoutEnergyDebits: debits
        ))
    }

    private static func fixturePage() -> RecoveryEnergyWorkoutDebitPagePayload {
        RecoveryEnergyWorkoutDebitPagePayload(
            debits: [RecoveryEnergyWorkoutDebitPayload(
                sequence: 9,
                workoutID: "w9",
                occurredAt: date,
                title: "Push Day",
                cost: 20,
                formulaVersion: 1
            )],
            nextCursor: 9,
            hasMore: true
        )
    }

    @Test("The authenticated route returns the versioned wire contract and defaults")
    func returnsContractAndDefaults() async throws {
        let store = RecordingDebits(page: Self.fixturePage())

        try await makeApplication(debits: store).test(.router) { client in
            try await client.execute(
                uri: "/energy/workout-debits",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                #expect(response.headers[.contentType] == "application/json")
                let page = try JSONDecoder().decode(
                    RecoveryEnergyWorkoutDebitPagePayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(page == Self.fixturePage())
            }
        }

        let call = try #require(await store.calls().last)
        #expect(call.after == 0)
        #expect(call.limit == 50)
    }

    @Test("Exact cursor and limit boundaries reach storage unchanged")
    func exactBoundaries() async throws {
        let store = RecordingDebits(page: Self.fixturePage())
        try await makeApplication(debits: store).test(.router) { client in
            for uri in [
                "/energy/workout-debits?after=0&limit=1",
                "/energy/workout-debits?after=9223372036854775807&limit=100"
            ] {
                try await client.execute(
                    uri: uri,
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .ok)
                }
            }
        }

        let calls = await store.calls()
        #expect(calls.count == 2)
        #expect(calls[0].after == 0)
        #expect(calls[0].limit == 1)
        #expect(calls[1].after == Int64.max)
        #expect(calls[1].limit == 100)
    }

    @Test("Malformed, duplicate, out-of-range, and unknown queries are rejected")
    func rejectsInvalidQueries() async throws {
        let store = RecordingDebits(page: Self.fixturePage())
        let invalidURIs = [
            "/energy/workout-debits?after=",
            "/energy/workout-debits?after=-1",
            "/energy/workout-debits?after=1.5",
            "/energy/workout-debits?after=9223372036854775808",
            "/energy/workout-debits?limit=",
            "/energy/workout-debits?limit=0",
            "/energy/workout-debits?limit=101",
            "/energy/workout-debits?limit=lots",
            "/energy/workout-debits?after=1&after=2",
            "/energy/workout-debits?limit=1&limit=2",
            "/energy/workout-debits?cursor=1"
        ]

        try await makeApplication(debits: store).test(.router) { client in
            for uri in invalidURIs {
                try await client.execute(
                    uri: uri,
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
        }
        #expect(await store.calls().isEmpty)
    }

    @Test("The route requires the app read key")
    func authentication() async throws {
        let store = RecordingDebits(page: Self.fixturePage())
        try await makeApplication(debits: store).test(.router) { client in
            for key in [nil, "wrong-key", Self.webhookSecret] {
                var headers = HTTPFields()
                if let key { headers[.authorization] = key }
                try await client.execute(
                    uri: "/energy/workout-debits",
                    method: .get,
                    headers: headers
                ) { response in
                    #expect(response.status == .unauthorized)
                }
            }
        }
        #expect(await store.calls().isEmpty)
    }

    @Test("A missing or unavailable store is loud and retryable")
    func unavailable() async throws {
        for store: (any WorkoutEnergyDebitStore)? in [nil, UnavailableDebits()] {
            try await makeApplication(debits: store).test(.router) { client in
                try await client.execute(
                    uri: "/energy/workout-debits",
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .serviceUnavailable)
                }
            }
        }
    }
}
