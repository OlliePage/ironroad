import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence
import IronroadQA

/// The design's second key test: a training year can only simulate in
/// seconds if the QA clock's offset actually survives a restart, and if the
/// finalisation it drives touches exactly the rows whose deadlines have
/// elapsed. A snapshot cannot prove either claim — only a sequence that
/// commits, advances, sweeps, restarts and commits again can.
@Suite("The QA clock under a send-shaped replay")
struct ReplayClockTests {

    /// A floor under the derived `wall` below, so a wildly wrong system clock
    /// (for example a container booting with its clock unset, reading an
    /// epoch near zero) cannot produce a `wall` implausibly close to, or
    /// even before, real "now". This is the value this constant used to be
    /// hard-coded to.
    private static let minimumEpochSeconds: TimeInterval = 1_800_000_000

    /// How far ahead of real "now" `wall` is placed. Large enough that every
    /// deadline this test computes — the latest is C's, `wall + 259_200 +
    /// grace` (currently `wall + 345_600`; C is committed at `t2`, not at
    /// `wall`) — stays ahead of the real wall clock for the practical
    /// lifetime of this suite, not just at the moment this file was written.
    /// This closes a review finding on this test's first round: a `wall`
    /// fixed to a literal epoch guards the claim/deadline-boundary path (see
    /// `t2`, `attestationD`, below) only until real time catches up to it —
    /// after which the unwired-clock scenario this test exists to catch
    /// takes the same neutral-finalisation branch a correctly wired clock
    /// would, and the four `outcomeD.status`/`.tier`/`.multiplier`/
    /// `.awardedXP` assertions below pass regardless of the wiring (the
    /// `finalizedAt` assertion added further below to close that same
    /// finding does not, and needs no epoch lead to remain a genuine proof —
    /// see its own comment). Ten years comfortably outlives the first risk.
    private static let epochLeadSeconds: TimeInterval = 10 * 365 * 24 * 60 * 60

    /// Derived, not a literal — the previous version of this test hard-coded
    /// `wall` to `1_800_000_000`, and every deadline was exact arithmetic on
    /// that literal, but a fixed epoch is an expiry date: this test's
    /// central guard depends on real time staying behind it (see
    /// `epochLeadSeconds` above). `.rounded(.up)` keeps the result a whole
    /// number of seconds, so every later `addingTimeInterval` in this file
    /// remains exact integer arithmetic, exactly as it was against the old
    /// literal.
    private static let wall = Date(
        timeIntervalSince1970: max(
            Self.minimumEpochSeconds,
            (Date().timeIntervalSince1970 + Self.epochLeadSeconds).rounded(.up)
        )
    )

    /// The grace period this test measures every deadline against. Read from
    /// the real production default rather than restated as a bare literal,
    /// so this test cannot silently drift from what `SQLiteStoreSet` actually
    /// uses when the test passes `.default` below.
    private static let grace = WorkoutEnergyXPDeadlinePolicy.default.gracePeriodSeconds

    /// `ExpiredOutcomeSweep.drain`'s batch limit. Read from the same
    /// production default the periodic sweep uses, not a bare `100`.
    private static let sweepBatchLimit = WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit

    private static let benchTemplate = HevyExerciseTemplate(
        id: "bench-template",
        title: "Barbell Bench Press",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps],
        isCustom: false
    )

    /// The one captured session `send` would replay night after night. Real
    /// sets against a real template, so every replay of it earns real,
    /// non-zero chest and triceps XP — the totals assertion at the end needs
    /// that to be a non-degenerate comparison, not zero equalling zero.
    private static let sample = HevyWorkout(
        id: "captured-training-session",
        title: "Push Day",
        startTime: "2026-01-01T00:00:00Z",
        endTime: "2026-01-01T01:00:00Z",
        exercises: [
            HevyExercise(
                title: "Barbell Bench Press",
                exerciseTemplateID: "bench-template",
                sets: [
                    HevySet(type: .normal, weightKg: 100, reps: 5),
                    HevySet(type: .normal, weightKg: 95, reps: 7)
                ]
            )
        ]
    )

    /// A captured rest day: no exercises, so its base XP is 0 under any
    /// multiplier. Used only to drive the claim/deadline-boundary path in
    /// `SQLiteRecoveryEnergyXPStore.apply` below without perturbing the
    /// A-plus-B totals this test's final assertion computes — a workout with
    /// no `xp_event` rows is invisible to `SQLiteSkillXPStore.totals`
    /// (`SQLiteStores.swift`'s `readTotals` sums only `xp_event`, and this
    /// replay writes none).
    private static let restSample = HevyWorkout(
        id: "captured-rest-session",
        title: "Mobility",
        startTime: "2026-01-01T00:00:00Z",
        endTime: "2026-01-01T00:30:00Z",
        exercises: []
    )

    @Test("A send-shaped sequence finalises exactly the outcomes whose deadlines have passed, from a persisted clock")
    func sendShapedSequenceFinalisesExactlyElapsedDeadlines() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReplayClockTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let stateFile = root.appendingPathComponent("clock.json")
        let dbPath = root.appendingPathComponent("ironroad.sqlite").path
        let stash = FixtureStash(directory: root.appendingPathComponent("stash", isDirectory: true))
        try stash.storeExerciseTemplates([Self.benchTemplate])

        let t0 = Self.wall
        var workoutAID = ""

        // --- A scoring commit at t0, then an advance past the grace period
        // and a sweep that finalises it. Scoped in its own `do` block so the
        // database pool this phase opens is deallocated before the "restart"
        // below reopens the same file — the same pattern
        // `DatabaseTests.recoveryEnergyDebitMigration` uses to prove a
        // migration survives a real reopen, not merely a second handle held
        // open beside the first.
        do {
            let clock = try QAClock(stateFile: stateFile, wallClock: { Self.wall })
            #expect(clock.current() == t0)

            let database = try IronroadDatabase(path: dbPath)
            let storeSet = SQLiteStoreSet(
                database: database,
                user: .owner,
                energyXPDeadlinePolicy: .default,
                now: clock.now,
                projectionBodyMassResolver: { _, _, _ in 80 },
                refreshExerciseTemplates: stash.refreshExerciseTemplates
            )
            let processor = ScoringWorkoutProcessor(
                fetchWorkout: stash.fetchWorkout,
                templates: storeSet.exerciseTemplates,
                // Only initial persistence is historical; finalization retains
                // SQLiteStoreSet's actual clock-wired production store.
                scoreStore: LegacyPendingEnergyScoreStore(database: database, now: clock.now),
                configuration: BodyweightConfiguration(bodyMassKilograms: 80),
                // This protocol fixture never issues a clue scroll.
                dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
            )

            let workoutA = try FixtureReplay.rewrite(
                Self.sample, endingAt: clock.current(), id: FixtureReplay.mintID()
            )
            workoutAID = try #require(workoutA.id)
            try stash.store(workoutA)
            try await processor.process(workoutID: workoutAID)

            let challengeA = try #require(
                try await storeSet.workoutEnergyXP
                    .pendingChallenges(limit: 50, for: .owner).challenges
                    .first { $0.workoutID == workoutAID }
            )
            #expect(challengeA.deadlineAt == t0.addingTimeInterval(Self.grace))
            let persistedWorkoutAID = workoutAID
            let rawEarnedA = try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = ? AND kind = 'earned'",
                    arguments: [persistedWorkoutAID])!
            }
            #expect(rawEarnedA > 0)
            #expect(try await storeSet.skillXP.totals(for: .owner).allSatisfy { $0.earned == 0 },
                "historical pending awards must contribute no progression before finalization")
            #expect(try await storeSet.workoutOutcomes.unseen(limit: 50, for: .owner).outcomes.isEmpty,
                "the historical seed must not publish a terminal receipt")

            try clock.advance(by: 172_800)
            #expect(clock.current() == t0.addingTimeInterval(172_800))

            let drained = try await ExpiredOutcomeSweep.drain(
                storeSet.workoutEnergyXP, at: clock.current(), batchLimit: Self.sweepBatchLimit
            )
            #expect(drained == 1)

            let historyA = try #require(
                try await storeSet.workoutHistory.workout(id: workoutAID, for: .owner)
            )
            #expect(historyA.recoveryEnergyXP?.status == .neutralUnavailable)
        }

        // --- Restart: a second `QAClock` loads the offset this test's own
        // process never held in memory, and a second `SQLiteStoreSet` opens
        // the same database file fresh.
        let clock2 = try QAClock(stateFile: stateFile, wallClock: { Self.wall })
        #expect(clock2.offsetSeconds == 172_800)
        let t1 = clock2.current()
        #expect(t1 == t0.addingTimeInterval(172_800))

        let database2 = try IronroadDatabase(path: dbPath)
        let storeSet2 = SQLiteStoreSet(
            database: database2,
            user: .owner,
            energyXPDeadlinePolicy: .default,
            now: clock2.now,
            projectionBodyMassResolver: { _, _, _ in 80 },
            refreshExerciseTemplates: stash.refreshExerciseTemplates
        )
        let processor2 = ScoringWorkoutProcessor(
            fetchWorkout: stash.fetchWorkout,
            templates: storeSet2.exerciseTemplates,
            scoreStore: LegacyPendingEnergyScoreStore(database: database2, now: clock2.now),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        )

        // Replay B, through the second set. Its deadline is measured from the
        // *advanced* instant t1, not from `wall` — the assertion that fails
        // if `QAClock`'s offset never made it to disk.
        let workoutB = try FixtureReplay.rewrite(
            Self.sample, endingAt: clock2.current(), id: FixtureReplay.mintID()
        )
        let workoutBID = try #require(workoutB.id)
        try stash.store(workoutB)
        let templateID = try #require(Self.benchTemplate.id)
        let previousBest = try #require(try await storeSet2.workoutScores
            .bests(forExerciseIDs: [templateID])[templateID])
        try await processor2.process(workoutID: workoutBID)
        let repeatedBest = try #require(try await storeSet2.workoutScores
            .bests(forExerciseIDs: [templateID])[templateID])
        #expect(repeatedBest.peak == previousBest.peak)
        #expect(repeatedBest.referenceValue == previousBest.referenceValue)
        #expect(repeatedBest.lastObservation == t1)

        let challengeB = try #require(
            try await storeSet2.workoutEnergyXP
                .pendingChallenges(limit: 50, for: .owner).challenges
                .first { $0.workoutID == workoutBID }
        )
        #expect(challengeB.deadlineAt == t0.addingTimeInterval(172_800 + Self.grace))

        // --- Close the Task 4 review gap: `SQLiteStoreSet` threads its clock
        // into `SQLiteRecoveryEnergyXPStore`, but that store's own `now()` is
        // read only inside `apply` (`transactionNow = now()` in
        // `SQLiteRecoveryEnergyXPStore.swift`), never by the sweep above —
        // `finalizeExpired(at:limit:)` takes its instant as an explicit
        // parameter and never touches the store's own clock. Existing legacy
        // claims land inside their deadlines. Another earlier test,
        // `SQLiteRecoveryEnergyXPStoreTests.completeClaimAtDeadlineIsNeutral`,
        // does submit a claim exactly at its deadline — but against a
        // `SQLiteRecoveryEnergyXPStore` it constructs directly
        // (`database:now:`), bypassing `SQLiteStoreSet`'s wiring entirely,
        // so it cannot exercise the gap this replay closes. No earlier test
        // submits a claim *at or after* its deadline *through a
        // `SQLiteStoreSet`-built store*, which is the only shape that
        // actually exercises `apply`'s `now()`-dependent boundary check
        // (line ~204 of that file: `if transactionNow >= stored.deadlineAt`)
        // as `SQLiteStoreSet` itself wires it. So deleting `now: now` from
        // `SQLiteStoreSet.swift` leaves every existing test green. A fourth,
        // zero-XP replay closes that gap by submitting a genuine claim
        // through `apply` once its deadline has elapsed.
        let workoutD = try FixtureReplay.rewrite(
            Self.restSample, endingAt: clock2.current(), id: FixtureReplay.mintID()
        )
        let workoutDID = try #require(workoutD.id)
        try stash.store(workoutD)
        try await processor2.process(workoutID: workoutDID)

        let challengeD = try #require(
            try await storeSet2.workoutEnergyXP
                .pendingChallenges(limit: 50, for: .owner).challenges
                .first { $0.workoutID == workoutDID }
        )
        // D was committed at the same instant as B, so it shares B's deadline
        // exactly — both were t1 + grace.
        #expect(challengeD.deadlineAt == challengeB.deadlineAt)

        // Advance by exactly `Self.grace`, not a bare `86_400` restating it:
        // this step's entire point is to land `t2` exactly on B's and D's
        // deadline, and both are computed by the store from the same policy
        // `Self.grace` reads. A bare literal here would only coincidentally
        // match today and would fail opaquely (a plain date mismatch, not a
        // clue that the grace period changed) the day it did not.
        try clock2.advance(by: Self.grace)
        let t2 = clock2.current()
        #expect(t2 == t0.addingTimeInterval(172_800 + Self.grace))
        // D's (and B's) deadline has now been reached exactly, not merely
        // passed — the `>=` boundary in `apply`, not slack either side of it.
        #expect(t2 == challengeD.deadlineAt)

        let attestationD = RecoveryEnergyXPAttestationPayload(
            formulaVersion: challengeD.formulaVersion,
            evidenceVersion: challengeD.evidenceVersion,
            workoutID: challengeD.workoutID,
            challenge: challengeD.challenge,
            preWorkoutBalance: 100,
            energyRulesVersion: challengeD.energyRulesVersion,
            storeInstanceID: "replay-clock-late-claim",
            ledgerRevision: 1,
            workoutCursor: challengeD.requiredDebitCursor,
            computedAt: t2.addingTimeInterval(-1),
            evidenceStatus: .complete
        )
        let lateClaimResult = try await storeSet2.workoutEnergyXP.apply(attestationD, for: .owner)
        guard case .applied(let outcomeD) = lateClaimResult else {
            Issue.record("""
                Expected a claim submitted at D's own deadline to still resolve as \
                applied-neutral, got \(lateClaimResult)
                """)
            return
        }
        // `apply`'s own `now()` — not the sweep's explicit `at:` parameter —
        // must see the persisted, advanced clock (t2) in order to recognise
        // D's deadline has elapsed and take the neutral-finalisation branch.
        // What actually happens if `now: now` were deleted from
        // `SQLiteStoreSet`, verified by fault injection (see this task's fix
        // report) rather than assumed: `apply`'s `now()` would then read the
        // real wall clock. `epochLeadSeconds` above keeps real time behind
        // every deadline this test computes, so `transactionNow` would stay
        // below `stored.deadlineAt` (t2) and this claim would take the
        // *ordinary*, non-expired branch instead — which stamps
        // `finalized_at` at real time, before D's own `occurred_at` (t1,
        // when D was replayed). The rejection is not `game_event`'s CHECK
        // constraint: `SQLiteWorkoutOutcomeFinalizer` guards the identical
        // predicate in Swift, before its own `UPDATE game_event` ever runs
        // (`SQLiteWorkoutOutcomeFinalizer.swift:105-110`, `finalizedAt >=
        // shell.occurredAt`), and throws `.invalidEvent` there first — which
        // is exactly why the fault-injection run observed `.invalidEvent`
        // rather than a GRDB `DatabaseError`. The distinction matters to a
        // maintainer: a CHECK-constraint failure surfaces as a `DatabaseError`
        // and would send anyone debugging by the thrown error's type looking
        // at the database layer instead of this one. Either way `apply`
        // throws before returning anything. That specific failure mode
        // holds only while real time is behind t1; the four assertions below
        // would instead just see the ordinary branch's *real* tier (not
        // neutral) once real time passed t1 while still behind t2. Neither
        // failure mode is time-bounded within this file's working horizon,
        // but to make the guard robust to reasoning error rather than only
        // to today's arithmetic, the `finalizedAt` assertion further below
        // checks the persisted clock's actual stamped value — which fails
        // regardless of which branch ran, and does not depend on real time's
        // position relative to any deadline at all.
        #expect(outcomeD.status == .neutralUnavailable)
        #expect(outcomeD.tier == nil)
        #expect(outcomeD.multiplier == RecoveryEnergyXPMultiplier(numerator: 1, denominator: 1))
        #expect(outcomeD.awardedXP == 0)

        // The stronger, permanent proof: assert the persisted clock's actual
        // *value*, not merely which branch it caused `apply` to take.
        // `RecoveryEnergyXPOutcomePayload` (above) carries no `finalizedAt`,
        // so this reads the workout-outcome surface instead, where
        // `WorkoutOutcomePayload.finalizedAt` is `finalized_at` as written by
        // `outcomeFinalizer.finalizeWorkoutOutcome(..., finalizedAt:
        // transactionNow, ...)` inside `apply` — the exact value `now()`
        // produced for this call, on both of the branches that return
        // `.applied` (the only ones the `guard case .applied` above admits;
        // `.conflict`, `.invalid`, `.stale`, `.duplicate` and the
        // `recoveryUnavailable` `.pending` branch all return without
        // stamping anything). An unwired `now()` stamps real wall-clock
        // time here, which can only
        // equal the fixed `t2` this test computes by construction if
        // `now: now` is actually wired through — a coincidence with
        // probability indistinguishable from zero at any real date, so this
        // assertion needs no epoch lead to remain a genuine proof.
        let outcomesAfterD = try await storeSet2.workoutOutcomes.unseen(limit: 50, for: .owner)
        let outcomeDPayload = try #require(
            outcomesAfterD.outcomes.first { $0.workoutID == workoutDID }
        )
        #expect(outcomeDPayload.finalizedAt == t2)

        let historyD = try #require(
            try await storeSet2.workoutHistory.workout(id: workoutDID, for: .owner)
        )
        #expect(historyD.recoveryEnergyXP?.status == .neutralUnavailable)

        // --- Replay C at the same, already-advanced instant, before sweeping.
        let workoutC = try FixtureReplay.rewrite(
            Self.sample, endingAt: clock2.current(), id: FixtureReplay.mintID()
        )
        let workoutCID = try #require(workoutC.id)
        try stash.store(workoutC)
        try await processor2.process(workoutID: workoutCID)

        // B's deadline is exactly now; C's is tomorrow. D is no longer
        // pending (the claim above already finalised it), so this sweep must
        // find exactly one row: B.
        let drained2 = try await ExpiredOutcomeSweep.drain(
            storeSet2.workoutEnergyXP, at: clock2.current(), batchLimit: Self.sweepBatchLimit
        )
        #expect(drained2 == 1)

        let historyB = try #require(
            try await storeSet2.workoutHistory.workout(id: workoutBID, for: .owner)
        )
        #expect(historyB.recoveryEnergyXP?.status == .neutralUnavailable)
        let historyC = try #require(
            try await storeSet2.workoutHistory.workout(id: workoutCID, for: .owner)
        )
        #expect(historyC.recoveryEnergyXP?.status == .pending)

        // --- The clock refuses to move backwards even across the restart.
        #expect(throws: QAClock.ClockError.wouldMoveBackwards(current: t2, requested: Self.wall)) {
            try clock2.set(to: Self.wall)
        }

        // --- Totals reflect exactly A and B, at the neutral multiplier — and
        // therefore exclude C's, whose base XP `SQLiteSkillXPStore.totals`
        // projects as 0.0 while its outcome is still pending
        // (`recoveryEnergyXPProgressionProjectionSQL` in
        // `SQLiteRecoveryEnergyXPStore.swift`). Re-read through `storeSet2`
        // rather than reusing the earlier in-memory snapshot of A, so this
        // also confirms A's finalised trace actually persisted to disk
        // across the restart.
        let historyAFinal = try #require(
            try await storeSet2.workoutHistory.workout(id: workoutAID, for: .owner)
        )
        var expectedEarnedBySkill: [Skill: Double] = [:]
        for attribution in historyAFinal.attributions + historyB.attributions {
            let skill = try #require(Skill(rawValue: attribution.skill))
            expectedEarnedBySkill[skill, default: 0] += attribution.xp
        }

        let totals = try await storeSet2.skillXP.totals(for: .owner)
        var nonZeroSkillsCompared = 0
        for total in totals {
            let expected = expectedEarnedBySkill[total.skill] ?? 0
            #expect(abs(total.earned - expected) < 1e-8, "skill: \(total.skill)")
            if expected > 0 { nonZeroSkillsCompared += 1 }
        }
        // Not a comparison that could only ever pass by both sides being
        // zero: the bench press template's primary and secondary muscle
        // groups guarantee at least chest and triceps earned real XP twice
        // over (once from A, once from B).
        #expect(nonZeroSkillsCompared >= 2)

        let levelsBySkill = Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.level) })
        #expect(HeadlineNumbers.totalLevel(levelsBySkill: levelsBySkill) > 15)
    }
}
