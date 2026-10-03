import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Workout history routes")
struct WorkoutHistoryRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let date = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private struct StubHistory: WorkoutHistoryStore {
        let summaries: [WorkoutSummaryPayload]
        let details: [String: WorkoutDetailPayload]

        func recentWorkouts(limit: Int, for user: UserID) async throws -> [WorkoutSummaryPayload] {
            Array(summaries.prefix(limit))
        }

        func workout(id: String, for user: UserID) async throws -> WorkoutDetailPayload? {
            details[id]
        }
    }

    private struct UnavailableHistory: WorkoutHistoryStore {
        struct Unavailable: Error {}
        func recentWorkouts(limit: Int, for user: UserID) async throws -> [WorkoutSummaryPayload] {
            throw Unavailable()
        }
        func workout(id: String, for user: UserID) async throws -> WorkoutDetailPayload? {
            throw Unavailable()
        }
    }

    private func makeApplication(
        history: (any WorkoutHistoryStore)?, appWriteKey: String? = nil,
        xpPolicy: WorkoutXPPolicyPayload? = nil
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
            appWriteAPIKey: appWriteKey,
            workoutHistory: history,
            workoutXPPolicy: xpPolicy
        ))
    }

    private actor RemovalHistory: WorkoutHistoryStore {
        var users: [UserID] = []
        func recentWorkouts(limit: Int, for user: UserID) async throws -> [WorkoutSummaryPayload] { [] }
        func workout(id: String, for user: UserID) async throws -> WorkoutDetailPayload? { nil }
        func removeWorkout(id: String, for user: UserID) async throws -> Bool {
            users.append(user)
            return id == "w1"
        }
    }

    @Test("Removal requires the app write key and returns a retry-safe response")
    func removalAuthorization() async throws {
        let history = RemovalHistory()
        try await makeApplication(history: history, appWriteKey: "write-key").test(.router) { client in
            for key in ["", Self.readKey, Self.webhookSecret] {
                try await client.execute(uri: "/workouts/w1", method: .delete, headers: [.authorization: key]) {
                    #expect($0.status == .unauthorized)
                }
            }
            #expect(await history.users.isEmpty)
            for _ in 0..<2 {
                try await client.execute(uri: "/workouts/w1", method: .delete, headers: [.authorization: "write-key"]) {
                    #expect($0.status == .noContent)
                }
            }
            try await client.execute(uri: "/workouts/missing", method: .delete, headers: [.authorization: "write-key"]) {
                #expect($0.status == .notFound)
            }
            #expect(await history.users == [.owner, .owner, .owner])
        }
    }

    private static func fixture() -> WorkoutDetailPayload {
        WorkoutDetailPayload(
            id: "w1",
            title: "Push Day",
            startedAt: date.addingTimeInterval(-3_600),
            endedAt: date,
            attributions: [.init(skill: .chest, xp: 100)],
            exercises: [WorkoutExercisePayload(
                index: 0,
                title: "Bench Press",
                templateID: "bench",
                sets: [WorkoutSetPayload(
                    index: 0,
                    type: "normal",
                    weightKilograms: 100,
                    repetitions: 5,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: 8,
                    attributions: [.init(skill: .chest, xp: 100)],
                    isScored: true,
                    message: nil
                )]
            )],
            detailsAvailable: true,
            detailMessage: nil
        )
    }

    private static func store() -> StubHistory {
        let detail = fixture()
        let summary = WorkoutSummaryPayload(
            id: detail.id,
            title: detail.title,
            startedAt: detail.startedAt,
            endedAt: detail.endedAt,
            exerciseCount: detail.exercises.count,
            attributions: detail.attributions,
            detailsAvailable: true
        )
        return StubHistory(summaries: [summary], details: [detail.id: detail])
    }

    @Test("List and detail return the shared wire contracts")
    func listAndDetail() async throws {
        try await makeApplication(history: Self.store()).test(.router) { client in
            try await client.execute(
                uri: "/workouts",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                #expect(response.headers[.contentType] == "application/json")
                let payload = try JSONDecoder().decode(
                    WorkoutListPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.workouts.map(\.id) == ["w1"])
                #expect(payload.workouts[0].totalXP == 100)
            }

            try await client.execute(
                uri: "/workouts/w1",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(
                    WorkoutDetailPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload == Self.fixture())
                #expect(payload.exercises[0].sets[0].totalXP == payload.totalXP)
            }
        }
    }

    @Test("The list publishes the deployment's XP policy, and omits it when none is given (audit PC7)")
    func listPublishesThePolicy() async throws {
        let neutral = WorkoutXPPolicyPayload.published(policy: .immediateNeutral)
        try await makeApplication(history: Self.store(), xpPolicy: neutral).test(.router) { client in
            try await client.execute(
                uri: "/workouts", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                let payload = try JSONDecoder().decode(
                    WorkoutListPayload.self, from: Data(buffer: response.body)
                )
                #expect(payload.xpPolicy == neutral)
                #expect(payload.xpPolicy?.isNeutral == true)
            }
        }
        try await makeApplication(history: Self.store()).test(.router) { client in
            try await client.execute(
                uri: "/workouts", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                let body = String(decoding: Data(buffer: response.body), as: UTF8.self)
                #expect(!body.contains("xpPolicy"))
            }
        }
    }

    @Test("Both workout endpoints require the separate read key")
    func authentication() async throws {
        try await makeApplication(history: Self.store()).test(.router) { client in
            for uri in ["/workouts", "/workouts/w1"] {
                for key in [nil, "wrong-key", Self.webhookSecret] {
                    var headers = HTTPFields()
                    if let key { headers[.authorization] = key }
                    try await client.execute(
                        uri: uri,
                        method: .get,
                        headers: headers
                    ) { response in
                        #expect(response.status == .unauthorized)
                    }
                }
            }
        }
    }

    @Test("A missing workout is a normal not-found response")
    func missingWorkout() async throws {
        try await makeApplication(history: Self.store()).test(.router) { client in
            try await client.execute(
                uri: "/workouts/missing",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .notFound)
            }
        }
    }

    @Test("A history outage is loud and retryable")
    func outage() async throws {
        try await makeApplication(history: UnavailableHistory()).test(.router) { client in
            for uri in ["/workouts", "/workouts/w1"] {
                try await client.execute(
                    uri: uri,
                    method: .get,
                    headers: [.authorization: Self.readKey]
                ) { response in
                    #expect(response.status == .serviceUnavailable)
                }
            }
        }
    }
}
