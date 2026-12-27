import Foundation
import GRDB
import HevyKit
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import IronroadServer
import Logging
import Testing

@testable import IronroadQA

/// End-to-end over the real QA composition — the same wiring
/// `ironroad-qa serve` builds — so a stashed workout is proven to travel
/// webhook → ingest → scorer → ledger through the genuine pipeline, not a
/// stand-in for it. `QADevClockRouteTests` proves the three clock routes in
/// isolation against a `RecordingTimeoutStore`; this suite is the
/// complementary proof that the fixture-and-ingest routes hold up once every
/// route is mounted on one router over one real `ServerComposition`.
@Suite("QA dev fixture and ingest routes")
struct QADevFixtureRouteTests {
    private static let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let webhookPath = "/webhooks/hevy"
    private static let wall = Date(timeIntervalSince1970: 1_700_000_000)

    /// The production sweep's own batch limit — see `QADevClockRouteTests`'
    /// identical comment for why a bare `100` here would drift silently.
    private static let sweepBatchLimit = WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit

    /// The exact workout JSON and exercise template from
    /// `FixtureRoundTripTests` (Task 9) — the shape already pinned there as
    /// fixture-faithful, so this suite proves the real routes against a
    /// workout already proven to score, rather than a hand-picked simpler
    /// one that might hide a gap.
    private static let workoutID = "b459cba5-cd6d-463c-abd6-54f8eafcadcb"
    private static let workoutJSON = """
    {
      "id": "b459cba5-cd6d-463c-abd6-54f8eafcadcb",
      "title": "Morning Workout 💪",
      "routine_id": "route-1",
      "description": "felt strong",
      "start_time": "2021-09-14T12:00:00Z",
      "end_time": "2021-09-14T13:05:00Z",
      "updated_at": "2021-09-14T13:06:00Z",
      "created_at": "2021-09-14T13:06:00Z",
      "exercises": [
        {
          "index": 0,
          "title": "Bench Press (Barbell)",
          "notes": null,
          "exercise_template_id": "79D0BB3A",
          "superset_id": 7,
          "sets": [
            { "index": 0, "type": "warmup", "weight_kg": 60, "reps": 10,
              "distance_meters": null, "duration_seconds": null,
              "rpe": null, "custom_metric": null },
            { "index": 1, "type": "normal", "weight_kg": 100, "reps": 5,
              "distance_meters": null, "duration_seconds": null,
              "rpe": 9.5, "custom_metric": null }
          ]
        }
      ]
    }
    """

    private static let template = HevyExerciseTemplate(
        id: "79D0BB3A",
        title: "Bench Press (Barbell)",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps],
        isCustom: false
    )

    /// Everything one test needs: a mounted router over a real
    /// `ServerComposition`, plus direct handles onto the store set and
    /// database a test needs to assert against state no `/dev` route
    /// exposes (`skillXP.totals`, a raw `xp_award` count).
    ///
    /// `@unchecked Sendable` for the same reason as `QADevClockRouteTests.Fixture`:
    /// every field is a `let` set once here and never mutated afterwards.
    private struct Fixture: @unchecked Sendable {
        let router: Router<BasicRequestContext>
        let runner: DetachedBackgroundRunner
        let storeSet: SQLiteStoreSet
        let database: IronroadDatabase
        let stashDirectory: URL
    }

    private static func makeFixture() async throws -> Fixture {
        let temporaryDirectory = ProcessInfo.processInfo.environment["TMPDIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        } ?? FileManager.default.temporaryDirectory
        let root = temporaryDirectory
            .appendingPathComponent("QADevFixtureRouteTests-\(UUID().uuidString)", isDirectory: true)
        let stashDirectory = root.appendingPathComponent("stash", isDirectory: true)
        let stash = FixtureStash(directory: stashDirectory)
        let clock = try QAClock(stateFile: root.appendingPathComponent("clock.json"), wallClock: { wall })
        let database = try IronroadDatabase.inMemory()
        let storeSet = SQLiteStoreSet(
            database: database,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            now: clock.now,
            projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: stash.refreshExerciseTemplates
        )
        let settings = ServerSettings(
            webhookSecret: secret,
            webhookPath: webhookPath,
            readAPIKey: "test-read-key-at-least-32-characters",
            appWriteAPIKey: "test-write-key-at-least-32-characters",
            bodyMassKilograms: 80,
            failedIngestRetryInterval: .seconds(300),
            energyXPDeadlinePolicy: .default,
            archiveDirectory: root.appendingPathComponent("archive", isDirectory: true),
            activityScoringEnabled: true
        )
        let composition = try await ServerComposition.build(
            stores: storeSet.stores,
            settings: settings,
            fetchWorkout: stash.fetchWorkout,
            currentUser: SingleOwnerUserResolver(),
            now: clock.now,
            logger: Logger(label: "test.qa-dev-fixture")
        )
        QADevRoutes.mount(
            on: composition.router,
            clock: clock,
            stash: stash,
            ingestLedger: storeSet.ingestLedger,
            energyXPTimeouts: storeSet.workoutEnergyXP,
            sweepBatchLimit: sweepBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: secret)
        )

        return Fixture(
            router: composition.router,
            runner: composition.runner,
            storeSet: storeSet,
            database: database,
            stashDirectory: stashDirectory
        )
    }

    /// PUTs the sample template library and POSTs the sample workout, both
    /// expected to succeed — the two setup steps every test below except the
    /// "unstashed identifier" and "missing secret" ones share.
    private static func stashTemplateAndWorkout(client: any TestClientProtocol) async throws {
        try await client.execute(
            uri: "/dev/hevy/exercise-templates",
            method: .put,
            headers: [.authorization: secret, .contentType: "application/json"],
            body: ByteBuffer(data: try JSONEncoder().encode([template]))
        ) { response in
            #expect(response.status == .ok)
            let payload = try QADevJSON.decoder().decode(
                QAStashedTemplatesPayload.self,
                from: Data(buffer: response.body)
            )
            #expect(payload.count == 1)
        }

        try await client.execute(
            uri: "/dev/hevy/workouts",
            method: .post,
            headers: [.authorization: secret, .contentType: "application/json"],
            body: ByteBuffer(string: workoutJSON)
        ) { response in
            #expect(response.status == .ok)
            let payload = try QADevJSON.decoder().decode(
                QAStashedWorkoutPayload.self,
                from: Data(buffer: response.body)
            )
            #expect(payload.workoutID == workoutID)
        }
    }

    private static func fireWebhook(client: any TestClientProtocol, workoutID id: String) async throws {
        try await client.execute(
            uri: webhookPath,
            method: .post,
            headers: [.authorization: secret, .contentType: "application/json"],
            body: ByteBuffer(string: #"{"workoutId":"\#(id)"}"#)
        ) { response in
            #expect(response.status == .ok)
        }
    }

    /// Every workout `ScoringWorkoutProcessor.process` commits opens a
    /// pending Energy XP challenge (`SQLiteRecoveryEnergyWorkoutDebitStore`'s
    /// `writeRecoveryEnergyWorkoutDebit` inserts the outcome row
    /// unconditionally), and `readTotals`'s
    /// `recoveryEnergyXPProgressionProjectionSQL` zeroes every `earned` row
    /// while its outcome stays `pending` — `FixtureRoundTripTests` hits the
    /// identical gate and resolves it with a submitted attestation instead.
    /// Advancing the already-mounted QA clock past
    /// `WorkoutEnergyXPDeadlinePolicy.default.gracePeriodSeconds` lets the
    /// same sweep the clock routes drive on every move finalise the
    /// challenge as `neutralUnavailable` (multiplier 1/1, verified directly
    /// against `finalizeNeutralUnavailable`'s SQL), releasing the full
    /// award without a phone ever attesting to anything — proving the
    /// finding through the rig's own routes rather than reaching around
    /// them into the store.
    private static func advancePastEnergyXPDeadline(client: any TestClientProtocol) async throws {
        let seconds = WorkoutEnergyXPDeadlinePolicy.default.gracePeriodSeconds + 1
        try await client.execute(
            uri: "/dev/clock/advance",
            method: .post,
            headers: [.authorization: secret, .contentType: "application/json"],
            body: ByteBuffer(string: #"{"seconds": \#(seconds)}"#)
        ) { response in
            #expect(response.status == .ok)
        }
    }

    private static func xpAwardCount(in database: IronroadDatabase) async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award") ?? 0
        }
    }

    @Test("A stashed workout scores once through the real webhook")
    func stashedWorkoutScoresOnceThroughRealWebhook() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await Self.stashTemplateAndWorkout(client: client)
            try await Self.fireWebhook(client: client, workoutID: Self.workoutID)
        }

        await fixture.runner.drain()

        try await application.test(.router) { client in
            try await Self.advancePastEnergyXPDeadline(client: client)

            try await client.execute(
                uri: "/dev/ingest/\(Self.workoutID)",
                method: .get,
                headers: [.authorization: Self.secret]
            ) { response in
                #expect(response.status == .ok)
                let payload = try QADevJSON.decoder().decode(
                    QAIngestStatusPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.state == .completed)
            }
        }

        let totals = try await fixture.storeSet.skillXP.totals(for: .owner)
        let chest = try #require(totals.first { $0.skill == .chest })
        #expect(chest.earned > 0)

        #expect(try await Self.xpAwardCount(in: fixture.database) == 1)
    }

    @Test("A workout still scores from the saved exercise list when Hevy cannot be read")
    func aWorkoutScoresFromTheSavedList() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await Self.stashTemplateAndWorkout(client: client)
            try await Self.fireWebhook(client: client, workoutID: Self.workoutID)
        }
        await fixture.runner.drain()
        let awardsBefore = try await Self.xpAwardCount(in: fixture.database)

        // With the file gone the rig's refresh throws, as Hevy's list does when it
        // cannot be read. Two days on, every saved row is past its 24 hours.
        try FileManager.default.removeItem(at: FixtureCodec.exerciseTemplatesURL(in: fixture.stashDirectory))
        let second = Self.workoutJSON
            .replacingOccurrences(of: Self.workoutID, with: "second-workout")
            .replacingOccurrences(of: "2021-09-14", with: "2021-09-16")

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/clock/advance",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds": 172800}"#)
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(
                uri: "/dev/hevy/workouts",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: second)
            ) { response in
                #expect(response.status == .ok)
            }
            try await Self.fireWebhook(client: client, workoutID: "second-workout")
        }
        await fixture.runner.drain()

        let status = try await fixture.storeSet.ingestLedger.status(workoutID: "second-workout")
        guard case .completed = status else {
            Issue.record("expected the second workout to be completed, got \(String(describing: status))")
            return
        }
        #expect(try await Self.xpAwardCount(in: fixture.database) > awardsBefore)
    }

    @Test("A second webhook for the same identifier awards nothing")
    func secondWebhookForSameIdentifierAwardsNothing() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await Self.stashTemplateAndWorkout(client: client)
            try await Self.fireWebhook(client: client, workoutID: Self.workoutID)
        }
        await fixture.runner.drain()

        try await application.test(.router) { client in
            try await Self.advancePastEnergyXPDeadline(client: client)
        }

        let totalsAfterFirst = try await fixture.storeSet.skillXP.totals(for: .owner)
        let chestAfterFirst = try #require(totalsAfterFirst.first { $0.skill == .chest })
        #expect(chestAfterFirst.earned > 0)
        #expect(try await Self.xpAwardCount(in: fixture.database) == 1)

        // The repeat delivery: same identifier, no re-stash.
        try await application.test(.router) { client in
            try await Self.fireWebhook(client: client, workoutID: Self.workoutID)
        }
        await fixture.runner.drain()

        let totalsAfterSecond = try await fixture.storeSet.skillXP.totals(for: .owner)
        let chestAfterSecond = try #require(totalsAfterSecond.first { $0.skill == .chest })
        #expect(chestAfterSecond.earned == chestAfterFirst.earned)
        #expect(try await Self.xpAwardCount(in: fixture.database) == 1)
    }

    @Test("A webhook for an unstashed identifier fails loudly")
    func webhookForUnstashedIdentifierFailsLoudly() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await Self.fireWebhook(client: client, workoutID: "ghost")
        }
        await fixture.runner.drain()

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/ingest/ghost",
                method: .get,
                headers: [.authorization: Self.secret]
            ) { response in
                #expect(response.status == .ok)
                let payload = try QADevJSON.decoder().decode(
                    QAIngestStatusPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.state == .failed)
                let error = try #require(payload.error)
                #expect(error.contains("ghost"))
                #expect(error.contains("No stashed workout"))
            }
        }

        #expect(try await Self.xpAwardCount(in: fixture.database) == 0)
    }

    private static func putRoutines(
        client: any TestClientProtocol, _ body: Data, secret: String? = secret
    ) async throws -> (status: HTTPResponse.Status, count: Int?) {
        var headers: HTTPFields = [.contentType: "application/json"]
        if let secret { headers[.authorization] = secret }
        return try await client.execute(
            uri: "/dev/hevy/routines", method: .put, headers: headers, body: ByteBuffer(data: body)
        ) { response in
            let payload = try? QADevJSON.decoder().decode(QAStashedRoutinesPayload.self, from: Data(buffer: response.body))
            return (response.status, payload?.count)
        }
    }

    @Test("The routine library is replaced whole, and an empty or unauthenticated one changes nothing")
    func stashedRoutines() async throws {
        let fixture = try await Self.makeFixture()
        let file = FixtureCodec.routinesURL(in: fixture.stashDirectory)
        let eight = RoutineFixture(routines: (1...8).map { HevyRoutine(id: "r\($0)", title: "Routine \($0)") }, folders: [])
        let one = RoutineFixture(routines: [HevyRoutine(id: "r9", title: "Routine 9")], folders: [])

        try await Application(router: fixture.router).test(.router) { client in
            let refused = try await Self.putRoutines(client: client, FixtureCodec.encode(eight), secret: nil)
            #expect(refused.status == .unauthorized)
            #expect(!FileManager.default.fileExists(atPath: file.path))

            let stored = try await Self.putRoutines(client: client, FixtureCodec.encode(eight))
            #expect(stored.status == .ok && stored.count == 8)

            let replaced = try await Self.putRoutines(client: client, FixtureCodec.encode(one))
            #expect(replaced.status == .ok && replaced.count == 1)

            let empty = try await Self.putRoutines(client: client, Data(#"{"routines":[],"routine_folders":[]}"#.utf8))
            #expect(empty.status == .badRequest)
        }
        #expect(try FixtureCodec.decodeRoutines(Data(contentsOf: file)) == one)
    }

    @Test("Fixture routes refuse a missing or wrong secret")
    func fixtureRoutesRefuseMissingOrWrongSecret() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            let requests: [(HTTPRequest.Method, String)] = [
                (.post, "/dev/hevy/workouts"),
                (.put, "/dev/hevy/exercise-templates"),
                (.get, "/dev/ingest/\(Self.workoutID)")
            ]
            for (method, path) in requests {
                try await client.execute(
                    uri: path,
                    method: method,
                    body: ByteBuffer(string: Self.workoutJSON)
                ) { response in
                    #expect(response.status == .unauthorized, "\(method) \(path) with no header")
                }
                try await client.execute(
                    uri: path,
                    method: method,
                    headers: [.authorization: "Bearer wrong"],
                    body: ByteBuffer(string: Self.workoutJSON)
                ) { response in
                    #expect(response.status == .unauthorized, "\(method) \(path) with a wrong header")
                }
            }
        }

        #expect(try await Self.xpAwardCount(in: fixture.database) == 0)
    }

    @Test("A workout without an identifier is refused")
    func workoutWithoutIdentifierIsRefused() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/hevy/workouts",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                // `"exercises":[]` is load-bearing: without it, `{"title":"no
                // id"}` carries neither `id` nor `exercises` at all, which
                // `FixtureCodec.decodeWorkout` itself refuses as
                // `.notAWorkout` — a 400 from the route's *decode* catch
                // (`QADevRoutes.swift`), never reaching the `guard let id =
                // workout.id` this test is named for. An empty `exercises`
                // array decodes cleanly, so the id check is what actually
                // runs and refuses.
                body: ByteBuffer(string: #"{"title":"no id","exercises":[]}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }

        let workoutsDirectory = fixture.stashDirectory
            .appendingPathComponent(FixtureStash.Constants.default.workoutsDirectoryName, isDirectory: true)
        #expect(!FileManager.default.fileExists(atPath: workoutsDirectory.path))
        #expect(try await Self.xpAwardCount(in: fixture.database) == 0)
    }

    @Test("A non-canonical workout id is refused before anything is written")
    func nonCanonicalWorkoutIDIsRefused() async throws {
        // "W1" folds onto the same file as "w1" on macOS's default
        // case-insensitive APFS; the NFD spelling of "café" folds onto its
        // NFC spelling on the same volume. Both are refused before
        // `FixtureStash.store` is ever called, so neither can silently
        // collide with a workout stashed under the other spelling.
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        let nonCanonicalWorkouts = [
            #"{"id":"W1","start_time":"2026-09-01T10:00:00Z"}"#,
            "{\"id\":\"cafe\u{0301}\",\"start_time\":\"2026-09-01T10:00:00Z\"}"
        ]

        try await application.test(.router) { client in
            for body in nonCanonicalWorkouts {
                try await client.execute(
                    uri: "/dev/hevy/workouts",
                    method: .post,
                    headers: [.authorization: Self.secret, .contentType: "application/json"],
                    body: ByteBuffer(string: body)
                ) { response in
                    #expect(response.status == .badRequest, "body: \(body)")
                }
            }
        }

        let workoutsDirectory = fixture.stashDirectory
            .appendingPathComponent(FixtureStash.Constants.default.workoutsDirectoryName, isDirectory: true)
        #expect(!FileManager.default.fileExists(atPath: workoutsDirectory.path))
    }

    @Test("Ingest status for an unknown workout is 404")
    func ingestStatusForUnknownWorkoutIs404() async throws {
        let fixture = try await Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/ingest/never-stashed",
                method: .get,
                headers: [.authorization: Self.secret]
            ) { response in
                #expect(response.status == .notFound)
            }
        }
    }
}
