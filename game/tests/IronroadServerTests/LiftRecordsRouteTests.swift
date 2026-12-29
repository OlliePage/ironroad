import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Lift records route")
struct LiftRecordsRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private static let sampleLifts = SkillLiftsPayload(
        skill: .chest,
        lifts: [],
        tried: 0,
        total: 0,
        history: LiftHistoryStatusPayload(state: .complete, workoutsCounted: 0, countedFrom: nil)
    )

    private static let sampleCounts = WorkoutLiftCountsPayload(workoutID: "w1", lines: [])

    private static let sampleSessions = LiftSessionsPayload(
        skill: .biceps, key: "drag curl", name: "Drag Curl",
        sessions: [LiftSessionPayload(
            workoutID: "w1", endedAt: Date(timeIntervalSince1970: 1_790_000_000),
            sets: [LiftSessionSetPayload(mark: "BB", loadKind: .load, weightKilograms: 20, repetitions: 10)]
        )]
    )

    private actor RecordingLiftRecords: LiftRecordsStore {
        let liftsPayload: SkillLiftsPayload
        let countsPayload: WorkoutLiftCountsPayload?
        private(set) var skillCalls: [(Skill, Bool)] = []
        private(set) var countCalls: [(String, Bool)] = []
        private(set) var sessionCalls: [(Skill, String, Bool)] = []

        init(liftsPayload: SkillLiftsPayload, countsPayload: WorkoutLiftCountsPayload?) {
            self.liftsPayload = liftsPayload
            self.countsPayload = countsPayload
        }

        func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) -> SkillLiftsPayload {
            skillCalls.append((skill, historyEnabled))
            return liftsPayload
        }

        func workoutCounts(workoutID: String, historyEnabled: Bool, for user: UserID) -> WorkoutLiftCountsPayload? {
            countCalls.append((workoutID, historyEnabled))
            return countsPayload
        }

        func liftSessions(_ skill: Skill, key: String, historyEnabled: Bool, for user: UserID) -> LiftSessionsPayload? {
            sessionCalls.append((skill, key, historyEnabled))
            return key == LiftRecordsRouteTests.sampleSessions.key ? LiftRecordsRouteTests.sampleSessions : nil
        }
    }

    private struct UnavailableLiftRecords: LiftRecordsStore {
        struct Unavailable: Error {}
        func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) async throws -> SkillLiftsPayload {
            throw Unavailable()
        }
        func workoutCounts(workoutID: String, historyEnabled: Bool, for user: UserID) async throws -> WorkoutLiftCountsPayload? {
            throw Unavailable()
        }
        func liftSessions(_ skill: Skill, key: String, historyEnabled: Bool, for user: UserID) async throws -> LiftSessionsPayload? {
            throw Unavailable()
        }
    }

    private func makeApplication(
        liftRecords: (any LiftRecordsStore)?,
        liftHistoryEnabled: Bool = true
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
            liftRecords: liftRecords,
            liftHistoryEnabled: liftHistoryEnabled
        ))
    }

    @Test("A lifting skill's lifts are served to the read key and decode")
    func servesSkillLifts() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/skills/chest/lifts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            let payload = try JSONDecoder().decode(SkillLiftsPayload.self, from: Data(buffer: response.body))
            #expect(payload == Self.sampleLifts)
        }
        #expect(await store.skillCalls.map(\.0) == [.chest])
        #expect(await store.skillCalls.map(\.1) == [true])
    }

    @Test("Without the read key, skill lifts are refused")
    func requiresTheReadKey() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store).test(.router) { client in
            let response = try await client.execute(uri: "/skills/chest/lifts", method: .get)
            #expect(response.status == .unauthorized)
        }
        #expect(await store.skillCalls.isEmpty)
    }

    @Test("A non-lifting skill and an unknown skill both 404")
    func nonLiftingSkillNotFound() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store).test(.router) { client in
            let endurance = try await client.execute(
                uri: "/skills/endurance/lifts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(endurance.status == .notFound)
            let nonsense = try await client.execute(
                uri: "/skills/nonsense/lifts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(nonsense.status == .notFound)
        }
        #expect(await store.skillCalls.isEmpty)
    }

    @Test("A router without the store, or a store that fails, answers 503 for lifts")
    func unavailableLiftsAnswers503() async throws {
        try await makeApplication(liftRecords: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/skills/chest/lifts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
        try await makeApplication(liftRecords: UnavailableLiftRecords()).test(.router) { client in
            let response = try await client.execute(
                uri: "/skills/chest/lifts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }

    @Test("Workout counts are served and decode; a nil result 404s")
    func servesWorkoutCounts() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/workouts/w1/counts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            let payload = try JSONDecoder().decode(WorkoutLiftCountsPayload.self, from: Data(buffer: response.body))
            #expect(payload == Self.sampleCounts)
        }
        #expect(await store.countCalls.map(\.0) == ["w1"])
        #expect(await store.countCalls.map(\.1) == [true])

        let emptyStore = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: nil)
        try await makeApplication(liftRecords: emptyStore).test(.router) { client in
            let response = try await client.execute(
                uri: "/workouts/w2/counts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .notFound)
        }
    }

    @Test("Counts thread the same liftHistoryEnabled flag as lifts (review fix)")
    func countsThreadTheHistoryFlag() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store, liftHistoryEnabled: false).test(.router) { client in
            let response = try await client.execute(
                uri: "/workouts/w1/counts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
        }
        #expect(await store.countCalls.map(\.1) == [false])
    }

    @Test("A router without the store answers 503 for counts")
    func unavailableCountsAnswers503() async throws {
        try await makeApplication(liftRecords: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/workouts/w1/counts", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }

    @Test("A lift's sessions are served by its spaced key and decode; an unknown lift 404s")
    func servesLiftSessions() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store, liftHistoryEnabled: false).test(.router) { client in
            let response = try await client.execute(
                uri: "/skills/biceps/lifts/sessions?lift=drag%20curl", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            let payload = try JSONDecoder().decode(LiftSessionsPayload.self, from: Data(buffer: response.body))
            #expect(payload == Self.sampleSessions)

            let unknown = try await client.execute(
                uri: "/skills/biceps/lifts/sessions?lift=nonsense", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(unknown.status == .notFound)
        }
        #expect(await store.sessionCalls.map(\.1) == ["drag curl", "nonsense"])
        #expect(await store.sessionCalls.map(\.2) == [false, false])
    }

    @Test("Lift sessions need the read key, a lifting skill and a lift")
    func liftSessionsRefusals() async throws {
        let store = RecordingLiftRecords(liftsPayload: Self.sampleLifts, countsPayload: Self.sampleCounts)
        try await makeApplication(liftRecords: store).test(.router) { client in
            let anonymous = try await client.execute(uri: "/skills/biceps/lifts/sessions?lift=drag%20curl", method: .get)
            #expect(anonymous.status == .unauthorized)
            let cardio = try await client.execute(
                uri: "/skills/endurance/lifts/sessions?lift=drag%20curl", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(cardio.status == .notFound)
            let missing = try await client.execute(
                uri: "/skills/biceps/lifts/sessions", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(missing.status == .badRequest)
        }
        #expect(await store.sessionCalls.isEmpty)
        try await makeApplication(liftRecords: UnavailableLiftRecords()).test(.router) { client in
            let response = try await client.execute(
                uri: "/skills/biceps/lifts/sessions?lift=drag%20curl", method: .get, headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
        }
    }
}
