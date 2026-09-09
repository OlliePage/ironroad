import Foundation
import Testing
import HevyKit
import IronroadCore
import IronroadServer
import IronroadPersistence

@testable import IronroadQA

/// The design's first key test: a captured-then-sent fixture must score
/// identically to what a live Hevy fetch would score, because the QA rig's
/// entire value rests on that equivalence holding. This suite processes the
/// same workout through two independent `ScoringWorkoutProcessor` instances
/// against two independent in-memory databases — one fed the in-memory
/// `HevyWorkout` directly, the other fed only through `FixtureCodec.encode`,
/// a write to a temporary directory, and `FixtureStash` reading it back
/// through `FixtureCodec.decodeWorkout` — and asserts every persisted result
/// the scorer produced is identical.
///
/// The scorer, not the codec, is the judge here: asserting that
/// `FixtureStash` returns what was stored would only prove the codec and the
/// stash agree with each other, not that a fixture is safe to score against.
@Suite("Fixture round trip")
struct FixtureRoundTripTests {

    // The exact workout JSON from `FixtureCodecTests.swift`'s
    // `fullWorkoutJSON`, so this proof exercises the very shape Task 8
    // already pinned as fixture-faithful, rather than a hand-picked,
    // simpler one that might hide an encoding difference.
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
          "exercise_template_id": "05293BCA",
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
        id: "05293BCA",
        title: "Bench Press (Barbell)",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps],
        isCustom: false
    )

    private static let instant = Date(timeIntervalSince1970: 1_800_000_000)

    /// A fresh, empty temporary directory for the fixture side's stash,
    /// mirroring `FixtureStashTests`' per-test isolation.
    private func temporaryStashDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FixtureRoundTripTests-\(UUID().uuidString)", isDirectory: true)
    }

    /// Resolves the Energy XP challenge `ScoringWorkoutProcessor.process`
    /// opens for every workout it scores, submitting a `preWorkoutBalance`
    /// attestation exactly as a genuine phone claim would.
    ///
    /// Without this, `skillXP.totals(for:)` reads 0 on both sides regardless
    /// of what was scored: `SQLiteStores.swift`'s
    /// `recoveryEnergyXPProgressionProjectionSQL` multiplies every
    /// `xp_event` by 0 while its outcome is `pending`, so comparing totals
    /// straight after `process(workoutID:)` compares zero to zero and
    /// proves nothing about the two pipelines agreeing. Resolving the
    /// challenge here releases the projection, so the totals comparison in
    /// the test below carries real weight.
    private func resolveEnergyXPChallenge(
        workoutID: String,
        in set: SQLiteStoreSet,
        at instant: Date
    ) async throws {
        let challenge = try #require(
            try await set.workoutEnergyXP
                .pendingChallenges(limit: 50, for: .owner)
                .challenges
                .first { $0.workoutID == workoutID }
        )
        let result = try await set.workoutEnergyXP.apply(
            RecoveryEnergyXPAttestationPayload(
                formulaVersion: challenge.formulaVersion,
                evidenceVersion: challenge.evidenceVersion,
                workoutID: challenge.workoutID,
                challenge: challenge.challenge,
                preWorkoutBalance: 100,
                energyRulesVersion: challenge.energyRulesVersion,
                storeInstanceID: "fixture-round-trip",
                ledgerRevision: 1,
                workoutCursor: challenge.requiredDebitCursor,
                computedAt: instant,
                evidenceStatus: .complete
            ),
            for: .owner
        )
        guard case .applied = result else {
            Issue.record(
                "Expected .applied resolving \(workoutID)'s Energy XP challenge, got \(result)"
            )
            return
        }
    }

    @Test("A captured-then-sent fixture scores identically to a live fetch")
    func capturedFixtureScoresIdenticallyToALiveFetch() async throws {
        let workout = try JSONDecoder().decode(
            HevyWorkout.self,
            from: Data(Self.workoutJSON.utf8)
        )
        let workoutID = try #require(workout.id)
        let instant = Self.instant

        // Database A: the live-fetch path. `fetchWorkout` hands back the
        // in-memory workout directly, exactly as a real `HevyClient` would
        // after its own JSON decode of a live response.
        let databaseA = try IronroadDatabase.inMemory()
        let setA = SQLiteStoreSet(
            database: databaseA,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            now: { instant },
            projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: { [Self.template] }
        )
        let processorA = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: setA.exerciseTemplates,
            scoreStore: setA.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 }
        )

        // Database B: the fixture path. `capture` is `FixtureCodec.encode`
        // plus a write to disk; `send` is a read plus
        // `FixtureCodec.decodeWorkout`. Reproducing exactly that sequence —
        // encode, write, read back, decode — is what makes this a proof
        // about capture-then-send, not merely about `FixtureStash.store`
        // echoing back its argument unchanged.
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let captured = try FixtureCodec.decodeWorkout(try FixtureCodec.encode(workout))
        try stash.store(captured)
        try stash.storeExerciseTemplates([Self.template])

        let databaseB = try IronroadDatabase.inMemory()
        let setB = SQLiteStoreSet(
            database: databaseB,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            now: { instant },
            projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: stash.refreshExerciseTemplates
        )
        let processorB = ScoringWorkoutProcessor(
            fetchWorkout: stash.fetchWorkout,
            templates: setB.exerciseTemplates,
            scoreStore: setB.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 }
        )

        try await processorA.process(workoutID: workoutID)
        try await processorB.process(workoutID: workoutID)

        // Resolve both workouts' Energy XP challenges before reading totals
        // — see `resolveEnergyXPChallenge`'s doc comment for why an
        // unresolved comparison would be vacuous.
        try await resolveEnergyXPChallenge(workoutID: workoutID, in: setA, at: instant)
        try await resolveEnergyXPChallenge(workoutID: workoutID, in: setB, at: instant)

        let totalsA = try await setA.skillXP.totals(for: .owner)
        let totalsB = try await setB.skillXP.totals(for: .owner)
        #expect(totalsA == totalsB)
        // A round trip that scored nothing at all would pass the equality
        // above vacuously (zero equals zero on both sides), so pin that
        // this workout actually released non-zero earned XP once its Energy
        // challenge resolved. The captured workout is from 2021, so the
        // current effective total may correctly have decayed to zero.
        #expect(totalsA.contains { $0.earned > 0 })

        let historyA = try await setA.workoutHistory.workout(id: workoutID, for: .owner)
        let historyB = try await setB.workoutHistory.workout(id: workoutID, for: .owner)
        #expect(historyA == historyB)
        #expect(historyA?.exercises.isEmpty == false)
        #expect((historyA?.totalXP ?? 0) > 0)

        let debitsA = try await setA.workoutEnergyDebits.debits(after: 0, limit: 50, for: .owner)
        let debitsB = try await setB.workoutEnergyDebits.debits(after: 0, limit: 50, for: .owner)
        #expect(debitsA == debitsB)
        #expect(debitsA.debits.isEmpty == false)
    }
}
