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

    /// Fixed rather than `Date.init`, so every deadline this test computes is
    /// exact arithmetic on a literal, not a value that drifts with however
    /// long the test happens to take to run — the same technique
    /// `QADevClockRouteTests` uses to reconstruct a clock after "restart".
    private static let wall = Date(timeIntervalSince1970: 1_800_000_000)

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
                refreshExerciseTemplates: stash.refreshExerciseTemplates
            )
            let processor = ScoringWorkoutProcessor(
                fetchWorkout: stash.fetchWorkout,
                templates: storeSet.exerciseTemplates,
                scoreStore: storeSet.workoutScores,
                configuration: BodyweightConfiguration(bodyMassKilograms: 80)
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
            refreshExerciseTemplates: stash.refreshExerciseTemplates
        )
        let processor2 = ScoringWorkoutProcessor(
            fetchWorkout: stash.fetchWorkout,
            templates: storeSet2.exerciseTemplates,
            scoreStore: storeSet2.workoutScores,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        // Replay B, through the second set. Its deadline is measured from the
        // *advanced* instant t1, not from `wall` — the assertion that fails
        // if `QAClock`'s offset never made it to disk.
        let workoutB = try FixtureReplay.rewrite(
            Self.sample, endingAt: clock2.current(), id: FixtureReplay.mintID()
        )
        let workoutBID = try #require(workoutB.id)
        try stash.store(workoutB)
        try await processor2.process(workoutID: workoutBID)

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
        // parameter and never touches the store's own clock. No earlier test
        // submits a claim through a `SQLiteStoreSet`-built store, so deleting
        // `now: now` from `SQLiteStoreSet.swift` leaves every existing test
        // green. A fourth, zero-XP replay closes that gap by submitting a
        // genuine claim through `apply` once its deadline has elapsed.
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

        try clock2.advance(by: 86_400)
        let t2 = clock2.current()
        #expect(t2 == t0.addingTimeInterval(259_200))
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
        // The assertion the review's gap is about. `apply`'s own `now()` —
        // not the sweep's explicit `at:` parameter — must see the persisted,
        // advanced clock (t2 = wall + 259_200) in order to recognise D's
        // deadline has elapsed and take the neutral-finalisation branch. Were
        // `SQLiteStoreSet` no longer threading its clock into this store,
        // `now()` would fall back to the real wall clock instead: as of this
        // writing (2026-09-03) that reads roughly 1.788e9, comfortably behind
        // every deadline this test computes (>= 1.8e9), so the boundary check
        // would never trigger and this claim would instead be scored as an
        // ordinary in-window submission — `.applied` with `preWorkoutBalance`
        // 100 scoring `.freshLegs`, not `.neutralUnavailable`.
        #expect(outcomeD.status == .neutralUnavailable)
        #expect(outcomeD.tier == nil)
        #expect(outcomeD.multiplier == RecoveryEnergyXPMultiplier(numerator: 1, denominator: 1))
        #expect(outcomeD.awardedXP == 0)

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
