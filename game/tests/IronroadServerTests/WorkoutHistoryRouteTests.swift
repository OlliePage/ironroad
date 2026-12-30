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
        history: (any WorkoutHistoryStore)?, appWriteKey: String? = nil, liftRecords: (any LiftRecordsStore)? = nil, liftHistoryEnabled: Bool = false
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
            workoutHistory: history, liftRecords: liftRecords, liftHistoryEnabled: liftHistoryEnabled
        ))
    }

    private actor RecordingPersonalBests: LiftRecordsStore {
        var calls: [([String], Bool, UserID)] = []
        let best = WorkoutNewBestPayload(key: "bench", name: "Bench Press", skill: .chest, templateID: "bench",
            exerciseIndex: 0, setIndex: 0, weightKilograms: 100, repetitions: 5,
            previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
        func newBests(workoutIDs: [String], historyEnabled: Bool, for user: UserID) -> [String: [WorkoutNewBestPayload]] {
            calls.append((workoutIDs, historyEnabled, user))
            return ["w1": [best]]
        }
        func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) -> SkillLiftsPayload {
            .init(skill: skill, lifts: [], tried: 0, total: 0, history: .init(state: .complete, workoutsCounted: 0, countedFrom: nil))
        }
        func workoutCounts(workoutID: String, historyEnabled: Bool, for user: UserID) -> WorkoutLiftCountsPayload? { nil }
        func liftSessions(_ skill: Skill, key: String, historyEnabled: Bool, for user: UserID) -> LiftSessionsPayload? { nil }
    }

    @Test func personalBestListUsesOneFoldAndDetailCarriesEvidenceWithoutChangingXP() async throws {
        let records = RecordingPersonalBests()
        let weekend = BonusWeekend(startsAt: Self.date)
        let detail = Self.fixture(bonusWeekend: weekend)
        let summaries = ["w1", "w2"].map { WorkoutSummaryPayload(id: $0, title: "Workout", startedAt: nil,
            endedAt: Self.date, exerciseCount: 1, attributions: detail.attributions, detailsAvailable: true, bonusWeekend: weekend) }
        let history = StubHistory(summaries: summaries, details: ["w1": detail])
        try await makeApplication(history: history, liftRecords: records, liftHistoryEnabled: true).test(.router) { client in
            let unauthorized = try await client.execute(uri: "/workouts", method: .get)
            #expect(unauthorized.status == .unauthorized)
            #expect(await records.calls.isEmpty)
            let list = try await client.execute(uri: "/workouts", method: .get, headers: [.authorization: Self.readKey])
            let rows = try JSONDecoder().decode(WorkoutListPayload.self, from: Data(buffer: list.body)).workouts
            #expect(rows.map(\.hasNewBest) == [true, false])
            #expect(rows.allSatisfy { $0.bonusWeekend == weekend })
            #expect(rows.map(\.totalXP) == summaries.map(\.totalXP))
            #expect(await records.calls.count == 1)
            let response = try await client.execute(uri: "/workouts/w1", method: .get, headers: [.authorization: Self.readKey])
            let payload = try JSONDecoder().decode(WorkoutDetailPayload.self, from: Data(buffer: response.body))
            #expect(payload.newBests?.first?.previousEstimatedOneRepMaxKilograms == 110)
            let shown = try #require(payload.presentableNewBests.first)
            #expect(rows.map(\.bestSet) == [shown.best, nil])
            #expect(payload.bonusWeekend == weekend)
            #expect(payload.totalXP == detail.totalXP && payload.exercises == detail.exercises)
        }
        let calls = await records.calls
        #expect(calls.map { $0.0 } == [["w1", "w2"], ["w1"]])
        #expect(calls.allSatisfy { $0.1 && $0.2 == .owner })
    }

    private actor EditedHistory: WorkoutHistoryStore {
        let summaries: [WorkoutSummaryPayload]
        let frozen: Set<String>
        var asked: [([String], UserID)] = []
        init(summaries: [WorkoutSummaryPayload], frozen: Set<String>) {
            self.summaries = summaries
            self.frozen = frozen
        }
        func recentWorkouts(limit: Int, for user: UserID) -> [WorkoutSummaryPayload] { summaries }
        func workout(id: String, for user: UserID) -> WorkoutDetailPayload? { nil }
        func frozenWorkoutIDs(among ids: [String], for user: UserID) -> Set<String> {
            asked.append((ids, user))
            return frozen.intersection(ids)
        }
    }

    private struct FixedPersonalBests: LiftRecordsStore {
        let bests: [String: [WorkoutNewBestPayload]]
        func newBests(workoutIDs: [String], historyEnabled: Bool, for user: UserID) -> [String: [WorkoutNewBestPayload]] { bests }
        func skillLifts(_ skill: Skill, historyEnabled: Bool, for user: UserID) -> SkillLiftsPayload {
            .init(skill: skill, lifts: [], tried: 0, total: 0, history: .init(state: .complete, workoutsCounted: 0, countedFrom: nil))
        }
        func workoutCounts(workoutID: String, historyEnabled: Bool, for user: UserID) -> WorkoutLiftCountsPayload? { nil }
        func liftSessions(_ skill: Skill, key: String, historyEnabled: Bool, for user: UserID) -> LiftSessionsPayload? { nil }
    }

    /// The page shows a workout edited after scoring as it was, without its
    /// best, so the row's rosette pointed at a page that never explained it.
    @Test func aRowClaimsABestOnlyWhenItsOwnPageWouldShowIt() async throws {
        func best(_ previous: Double) -> WorkoutNewBestPayload {
            .init(key: "bench", name: "Bench Press", skill: .chest, templateID: "bench", exerciseIndex: 0, setIndex: 0,
                  weightKilograms: 100, repetitions: 5,
                  previousEstimatedOneRepMaxKilograms: previous, estimatedOneRepMaxKilograms: 116.7)
        }
        // "level" carries a figure the page refuses: it does not improve on the one before it.
        // "summary" has no stored exercises, so its page could not name one.
        let summaries = ["edited", "kept", "level", "summary", "none"].map {
            WorkoutSummaryPayload(id: $0, title: "Workout", startedAt: nil, endedAt: Self.date, exerciseCount: 1,
                                  attributions: [], detailsAvailable: $0 != "summary")
        }
        let records = FixedPersonalBests(bests: ["edited": [best(110)], "kept": [best(110)],
                                                 "level": [best(116.7)], "summary": [best(110)]])
        func rows(_ history: any WorkoutHistoryStore) async throws -> [WorkoutSummaryPayload] {
            try await makeApplication(history: history, liftRecords: records, liftHistoryEnabled: true).test(.router) { client in
                let list = try await client.execute(uri: "/workouts", method: .get, headers: [.authorization: Self.readKey])
                #expect(list.status == .ok)
                return try JSONDecoder().decode(WorkoutListPayload.self, from: Data(buffer: list.body)).workouts
            }
        }
        let edited = EditedHistory(summaries: summaries, frozen: ["edited", "none"])
        let listed = try await rows(edited)
        #expect(listed.map(\.hasNewBest) == [false, true, false, false, false])
        #expect(listed.map(\.bestSet) == [nil, best(110), nil, nil, nil])
        let asked = await edited.asked
        #expect(asked.map { $0.0 } == [["edited", "kept"]], "asked once, and only about workouts with a best to show")
        #expect(asked.map { $0.1 } == [.owner])

        let without = EditedHistory(summaries: Array(summaries.suffix(1)), frozen: ["none"])
        #expect(try await rows(without).map(\.hasNewBest) == [false])
        #expect(await without.asked.isEmpty, "a list with no best reads no preserved originals")
    }

    @Test func listNamesTheFirstConfirmedSetInExerciseOrderWithoutGuessingBetweenConflictingSets() async throws {
        let first = WorkoutNewBestPayload(key: "bench", name: "Bench Press", skill: .chest, templateID: "bb",
            exerciseIndex: 0, setIndex: 2, weightKilograms: 80, repetitions: 9,
            previousEstimatedOneRepMaxKilograms: 101.3, estimatedOneRepMaxKilograms: 104,
            exerciseTitle: "Bench Press (Barbell)")
        let later = WorkoutNewBestPayload(key: "row", name: "Row", skill: .back, templateID: "row",
            exerciseIndex: 1, setIndex: 0, weightKilograms: 100, repetitions: 5,
            previousEstimatedOneRepMaxKilograms: 110, estimatedOneRepMaxKilograms: 116.7)
        let pending = RecoveryEnergyXPOutcomePayload(status: .pending, preWorkoutBalance: nil, tier: nil,
            multiplier: .init(numerator: 1, denominator: 1), formulaVersion: 1, baseXP: 120, awardedXP: 120)
        let rows = ["two", "pending", "conflict"].map {
            WorkoutSummaryPayload(id: $0, title: "Lift", startedAt: nil, endedAt: Self.date, exerciseCount: 2,
                attributions: [], detailsAvailable: true, recoveryEnergyXP: $0 == "pending" ? pending : nil)
        }
        let records = FixedPersonalBests(bests: ["two": [later, first], "pending": [first], "conflict": [first, first]])
        let history = StubHistory(summaries: rows, details: [:])
        try await makeApplication(history: history, liftRecords: records, liftHistoryEnabled: true).test(.router) { client in
            let list = try await client.execute(uri: "/workouts", method: .get, headers: [.authorization: Self.readKey])
            let entries = try JSONDecoder().decode(WorkoutListPayload.self, from: Data(buffer: list.body)).workouts
            #expect(entries.map(\.hasNewBest) == [true, true, true])
            #expect(entries.map(\.bestSet) == [first, nil, nil])
        }
    }

    private struct FrozenHistory: WorkoutHistoryStore {
        let detail: WorkoutDetailPayload
        func recentWorkouts(limit: Int, for user: UserID) -> [WorkoutSummaryPayload] { [] }
        func workout(id: String, for user: UserID) -> WorkoutDetailPayload? { detail }
        func workout(id: String, frozenOriginal: Bool, for user: UserID) -> WorkoutDetailPayload? { detail }
    }

    @Test func personalBestEvidenceIsOmittedFromFrozenOriginalDetail() async throws {
        let records = RecordingPersonalBests()
        let weekend = BonusWeekend(startsAt: Self.date)
        var original = Self.fixture(bonusWeekend: weekend, frozenOriginal: true)
        original.newBests = [await records.best]
        let history = FrozenHistory(detail: original)
        try await makeApplication(history: history, liftRecords: records, liftHistoryEnabled: true).test(.router) { client in
            for uri in ["/workouts/w1?history=original", "/workouts/w1"] {
                let response = try await client.execute(uri: uri, method: .get,
                    headers: [.authorization: Self.readKey])
                #expect(response.status == .ok)
                let payload = try JSONDecoder().decode(WorkoutDetailPayload.self, from: Data(buffer: response.body))
                #expect(payload.newBests == nil)
                #expect(payload.bonusWeekend == weekend)
                #expect(payload.totalXP == history.detail.totalXP && payload.exercises == history.detail.exercises)
            }
        }
        #expect(await records.calls.isEmpty)
    }

    @Test func unsupportedFrozenHistoryDoesNotReturnLiveDetail() async throws {
        let history = StubHistory(summaries: [], details: [:])
        try await makeApplication(history: history).test(.router) { client in
            try await client.execute(uri: "/workouts/w1?history=original", method: .get,
                headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .badRequest)
            }
        }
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

    private static func fixture(bonusWeekend: BonusWeekend? = nil, frozenOriginal: Bool? = nil) -> WorkoutDetailPayload {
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
            detailMessage: nil, bonusWeekend: bonusWeekend, frozenOriginal: frozenOriginal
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
