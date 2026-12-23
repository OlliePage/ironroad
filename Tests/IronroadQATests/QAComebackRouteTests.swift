import Foundation
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import IronroadServer
import Logging
import Testing

@testable import IronroadQA

@Suite("Comeback bonus through the composed server")
struct QAComebackRouteTests {
    /// Two gym workouts eight days apart, sent as Hevy sends them, the second
    /// with a row on the rowing machine in it.
    @Test("A session after eight days off says why it paid double on its result, in the Log and on its receipt", arguments: [true, false])
    func theReturnNamesItsBonus(switchedOn: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qa-comeback-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { Date(timeIntervalSince1970: 1_800_000_000) })
        let stash = FixtureStash(directory: root.appendingPathComponent("stash"))
        let database = try IronroadDatabase.inMemory()
        try await SQLiteComebackStore(database: database).configure(enabled: switchedOn, at: clock.now())
        let stores = SQLiteStoreSet(database: database, user: .owner,
            energyXPDeadlinePolicy: .default, workoutXPFinalizationPolicy: .immediateNeutral,
            now: clock.now, projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: stash.refreshExerciseTemplates)
        let secret = "Bearer comeback-route-qa-secret-32-characters"
        let readKey = "comeback-route-qa-read-key-32-characters"
        let settings = ServerSettings(webhookSecret: secret, webhookPath: "/webhooks/hevy",
            readAPIKey: readKey, appWriteAPIKey: "comeback-route-qa-write-key-32-characters",
            bodyMassKilograms: 80, failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default, archiveDirectory: root.appendingPathComponent("archive"),
            workoutImportIntervalSeconds: 0, activityScoringEnabled: true)
        let composition = try await ServerComposition.build(stores: stores.stores, settings: settings,
            fetchWorkout: stash.fetchWorkout, currentUser: SingleOwnerUserResolver(),
            fetchWorkouts: { try stash.workouts(page: $0, pageSize: $1) },
            now: clock.now, logger: Logger(label: "test.comeback-routes"))
        let runner = composition.runner
        QADevRoutes.mount(on: composition.router, clock: clock, stash: stash,
            ingestLedger: stores.ingestLedger, energyXPTimeouts: stores.workoutEnergyXP,
            sweepBatchLimit: WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: secret), workoutImport: composition.workoutImport)

        let templates = [
            HevyExerciseTemplate(id: "t1", title: "Bench press", type: "weight_reps", primaryMuscleGroup: .chest,
                                 secondaryMuscleGroups: [.triceps], isCustom: false),
            HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration", primaryMuscleGroup: .cardio,
                                 secondaryMuscleGroups: [], isCustom: false)
        ]
        @Sendable func workout(_ id: String) -> HevyWorkout {
            let formatter = ISO8601DateFormatter(), end = clock.now().addingTimeInterval(-60)
            return HevyWorkout(id: id, title: "Gym", startTime: formatter.string(from: end.addingTimeInterval(-3_600)),
                endTime: formatter.string(from: end), exercises: [
                    HevyExercise(title: "Bench press", exerciseTemplateID: "t1", sets: [HevySet(type: .normal, weightKg: 50, reps: 8)]),
                    HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                                 sets: [HevySet(type: .normal, distanceMeters: 1_000, durationSeconds: 300)])
                ])
        }

        try await Application(router: composition.router).test(.router) { client in
            try await client.execute(uri: "/dev/hevy/exercise-templates", method: .put,
                headers: [.authorization: secret, .contentType: "application/json"],
                body: ByteBuffer(bytes: try FixtureCodec.encode(templates))) { response in
                #expect(response.status == .ok)
            }
            for id in ["first", "return"] {
                if id == "return" { try clock.advance(by: 8 * 86_400) }
                try await client.execute(uri: "/dev/hevy/workouts", method: .post,
                    headers: [.authorization: secret, .contentType: "application/json"],
                    body: ByteBuffer(bytes: try FixtureCodec.encode(workout(id)))) { response in
                    #expect(response.status == .ok)
                }
                try await client.execute(uri: "/webhooks/hevy", method: .post,
                    headers: [.authorization: secret], body: ByteBuffer(string: #"{"workoutId":"\#(id)"}"#)) { response in
                    #expect(response.status == .ok)
                }
                await runner.drain()
            }

            func read(_ uri: String, extras: Bool = false) async throws -> Data {
                var headers: HTTPFields = [.authorization: readKey]
                if extras { headers[.init("X-Ironroad-Outcome-Extras")!] = "1" }
                return try await client.execute(uri: uri, method: .get, headers: headers) { response in
                    #expect(response.status == .ok)
                    return Data(buffer: response.body)
                }
            }
            func lines(_ bonuses: [SessionBonus]) -> [String] { bonuses.map { "\($0.name), \($0.figure)" } }
            let named = switchedOn ? ["Comeback bonus, 2× XP"] : []

            // The result, for an app that asks for it, and as an older one reads it.
            let results = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: try await read("/outcomes?state=unseen", extras: true))
            let returned = try #require(results.outcomes.first { $0.sourceWorkoutID == "return" })
            #expect(lines(returned.bonuses) == named)
            #expect(results.outcomes.filter { $0.sourceWorkoutID == "first" }.map { lines($0.bonuses) } == [[]])
            let older = try await read("/outcomes?state=unseen")
            #expect(!String(decoding: older, as: UTF8.self).lowercased().contains("comeback"))
            #expect(try APIJSONCoding.decode(WorkoutOutcomeListPayload.self, from: older).outcomes.map(\.totalXP) == results.outcomes.map(\.totalXP))

            // The Log.
            let log = try JSONDecoder().decode(WorkoutListPayload.self, from: try await read("/workouts")).workouts
            #expect(log.map(\.id) == ["return", "first"])
            #expect(log.map { lines($0.bonuses) } == [named, []])

            // The workout's page, and the receipt of the row inside it.
            let page = try JSONDecoder().decode(WorkoutDetailPayload.self, from: try await read("/workouts/return"))
            #expect(lines(page.bonuses) == named)
            let receipt = try #require(page.activities?.first)
            #expect(lines(receipt.bonuses) == named)
            let steps = try #require(receipt.working(bonus: nil)).steps.map(\.text)
            #expect(steps.contains("Comeback bonus, × 2") == switchedOn)
            if !switchedOn {
                for uri in ["/workouts", "/workouts/return"] {
                    #expect(!String(decoding: try await read(uri), as: UTF8.self).lowercased().contains("comeback"), "\(uri)")
                }
            }
        }
    }
}
