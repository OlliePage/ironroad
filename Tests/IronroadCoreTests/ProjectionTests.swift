import Foundation
import Testing

@testable import IronroadCore

// MARK: - Fixture helpers

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let secondsPerDay: Double = 86_400
private let versions = ScoringVersion.registry

private func daysAfterEpoch(_ days: Double) -> Date {
    epoch.addingTimeInterval(days * secondsPerDay)
}

private func close(
    _ actual: Double?,
    _ expected: Double,
    tolerance: Double = 1e-9,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(actual != nil, sourceLocation: sourceLocation)
    guard let actual else { return }
    #expect(
        abs(actual - expected) <= tolerance,
        "Expected \(expected), got \(actual)",
        sourceLocation: sourceLocation
    )
}

private func normalSet(weight: Double, reps: Double) -> LiftingXP.Set {
    .init(weightKilograms: weight, repetitions: reps, kind: .normal)
}

private func exercise(
    id: String,
    sets: [LiftingXP.Set],
    attribution: [LiftingXP.Attribution] = [.init(skill: .chest, share: 1)]
) -> LiftingXP.Exercise {
    .init(id: id, sets: sets, attribution: attribution)
}

private func workoutEntry(
    id: String,
    occurredAt: Date,
    scoringVersion: Int = ScoringVersion.v1.id,
    exercises: [LiftingXP.Exercise],
    energyMultiplier: Double? = 1.0,
    deleted: Bool = false,
    frozen: FrozenWorkoutRecord? = nil
) -> WorkoutEntry {
    WorkoutEntry(
        id: id,
        occurredAt: occurredAt,
        scoringVersion: scoringVersion,
        exercises: exercises,
        energyMultiplier: energyMultiplier,
        bodyMassKilograms: scoringVersion == ScoringVersion.v2.id ? 80 : nil,
        deleted: deleted,
        frozen: frozen
    )
}

private func workout(
    id: String,
    occurredAt: Date,
    scoringVersion: Int = ScoringVersion.v1.id,
    exercises: [LiftingXP.Exercise],
    energyMultiplier: Double? = 1.0,
    deleted: Bool = false,
    frozen: FrozenWorkoutRecord? = nil
) -> ProjectionEntry {
    .workout(workoutEntry(
        id: id, occurredAt: occurredAt, scoringVersion: scoringVersion, exercises: exercises,
        energyMultiplier: energyMultiplier, deleted: deleted, frozen: frozen
    ))
}

/// A 40-entry synthetic stream mixing lifting workouts and derived awards
/// across a mundane skill rotation, used by the tests that only care that
/// folding is deterministic and order-independent, not about its numbers.
private func syntheticStream(count: Int = 40, scoringVersion: Int = ScoringVersion.v2.id) -> [ProjectionEntry] {
    let liftingSkills: [Skill] = [.chest, .back, .quads, .shoulders]
    return (0..<count).map { i in
        if i % 6 == 5 {
            return .derivedAward(DerivedAwardEntry(
                id: "award-\(i)",
                occurredAt: daysAfterEpoch(Double(i) * 2),
                scoringVersion: scoringVersion,
                xpBySkill: [.prayer: 300 + Double(i) * 7, .endurance: 150 + Double(i) * 3],
                source: "healthkit.mindful-minutes"
            ))
        }
        let skill = liftingSkills[i % liftingSkills.count]
        return workout(
            id: "workout-\(i)",
            occurredAt: daysAfterEpoch(Double(i) * 2),
            scoringVersion: scoringVersion,
            exercises: [exercise(
                id: "exercise-\(skill.rawValue)",
                sets: [normalSet(weight: 80 + Double(i % 7), reps: 5)],
                attribution: [.init(skill: skill, share: 1)]
            )],
            energyMultiplier: i % 9 == 0 ? nil : 1.0
        )
    }
}

/// `Projection.replay`: the pure fold that turns a raw, versioned stream into
/// every projection row today's live ingest writes. Every test here builds
/// its own stream and checks the fold's output directly — no database, no
/// clock, nothing but `Projection.replay` itself.
@Suite("Projection replay")
struct ProjectionTests {

    @Test("Two runs over the same stream give equal states")
    func replayIsDeterministic() throws {
        let stream = syntheticStream()
        let horizon = daysAfterEpoch(200)

        let first = try Projection.replay(stream: stream, versions: versions, evaluateDecayThrough: horizon)
        let second = try Projection.replay(stream: stream, versions: versions, evaluateDecayThrough: horizon)

        #expect(first == second)
    }

    @Test("Folding does not depend on the order entries are supplied in")
    func replayIsPathIndependent() throws {
        let stream = syntheticStream()
        let horizon = daysAfterEpoch(200)

        // "The stream truncated at entry k, then the full stream": present
        // the same 40 entries with the first k moved to the end of the
        // input array instead of the front. `replay` sorts by
        // `(occurredAt, id)` itself, so the fold must not care.
        let sorted = stream.sorted { ($0.occurredAt, $0.id) < ($1.occurredAt, $1.id) }
        let k = sorted.count / 2
        let truncatedThenFull = Array(sorted[k...]) + Array(sorted[..<k])
        #expect(truncatedThenFull.count == stream.count)

        let baseline = try Projection.replay(stream: stream, versions: versions, evaluateDecayThrough: horizon)
        let reordered = try Projection.replay(
            stream: truncatedThenFull, versions: versions, evaluateDecayThrough: horizon
        )

        #expect(baseline == reordered)

        // The rows dated at or after entry k in particular, called out
        // because they are the ones a naive array-order-sensitive fold
        // would be most likely to get wrong (having "seen" the tail early).
        let cutoff = sorted[k].occurredAt
        #expect(
            baseline.xpEvents.filter { $0.occurredAt >= cutoff }
                == reordered.xpEvents.filter { $0.occurredAt >= cutoff }
        )
        let cutoffDay = Int((cutoff.timeIntervalSince1970 / secondsPerDay).rounded(.down))
        #expect(
            baseline.decayEvents.filter { $0.evaluatedDay >= cutoffDay }
                == reordered.decayEvents.filter { $0.evaluatedDay >= cutoffDay }
        )
    }

    @Test("A v1 stream reproduces LiftingXP.calculate and today's attribution exactly, with no P")
    func v1EntriesMatchTodaysScoring() throws {
        let attribution: [LiftingXP.Attribution] = [
            .init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.33)
        ]
        let ex1 = exercise(id: "bench", sets: [normalSet(weight: 90, reps: 5)], attribution: attribution)
        let date1 = epoch
        let ex2 = exercise(id: "bench", sets: [normalSet(weight: 95, reps: 5)], attribution: attribution)
        let date2 = daysAfterEpoch(3)

        let state = try Projection.replay(
            stream: [
                workout(id: "w1", occurredAt: date1, exercises: [ex1]),
                workout(id: "w2", occurredAt: date2, exercises: [ex2])
            ],
            versions: versions,
            evaluateDecayThrough: date2
        )

        let directFirst = try LiftingXP.calculate(exercises: [ex1], at: date1, constants: .default)
        let bestAfterFirst = directFirst.rollingBestsByExerciseID["bench"]
        let ex2WithBest = LiftingXP.Exercise(
            id: "bench", sets: ex2.sets, attribution: ex2.attribution, rollingBest: bestAfterFirst
        )
        let directSecond = try LiftingXP.calculate(exercises: [ex2WithBest], at: date2, constants: .default)

        func credited(workoutID: String, skill: Skill) -> Double? {
            state.xpEvents.first { $0.workoutID == workoutID && $0.skill == skill }?.xp
        }

        close(credited(workoutID: "w1", skill: .chest), directFirst.xpBySkill[.chest] ?? -1)
        close(credited(workoutID: "w1", skill: .triceps), directFirst.xpBySkill[.triceps] ?? -1)
        close(credited(workoutID: "w2", skill: .chest), directSecond.xpBySkill[.chest] ?? -1)
        close(credited(workoutID: "w2", skill: .triceps), directSecond.xpBySkill[.triceps] ?? -1)
    }

    @Test("P reads the level held before this entry, not the level it reaches after")
    func levelMultiplierUsesTheLevelBeforeTheEntry() throws {
        // Bring prayer to exactly the level-50 threshold under v1, where P
        // is always 1 — an exact setup, uncomplicated by the multiplier
        // it is about to probe.
        let thresholdXP = Double(LevelCurve.xp(forLevel: 50))
        let setup = DerivedAwardEntry(
            id: "setup", occurredAt: epoch, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.prayer: thresholdXP], source: "healthkit.mindful-minutes"
        )
        let probeBaseXP = 1_000.0
        let probe = DerivedAwardEntry(
            id: "probe", occurredAt: daysAfterEpoch(1), scoringVersion: ScoringVersion.v2.id,
            xpBySkill: [.prayer: probeBaseXP], source: "healthkit.mindful-minutes"
        )

        let state = try Projection.replay(
            stream: [.derivedAward(setup), .derivedAward(probe)],
            versions: versions,
            evaluateDecayThrough: daysAfterEpoch(1)
        )

        let probeXP = state.xpEvents.first { $0.workoutID == "probe" && $0.skill == .prayer }?.xp
        // The formula's own arithmetic (ScoringVersionTests.levelMultiplierShape
        // pins the same figure) — not the brief's rounded "3.31" prose.
        let expectedFactor = ScoringVersion.v2.levelMultiplier(forLevel: 50)
        #expect(abs(expectedFactor - 3.2957) < 0.001)

        close(probeXP, probeBaseXP * expectedFactor, tolerance: 1e-6)
        // Explicitly not the naive "level after this entry's own XP" 10x.
        #expect(abs((probeXP ?? 0) - probeBaseXP * 10) > 1)
    }

    @Test("Prayer and flexibility take P under v2; endurance and conditioning do not")
    func prayerAndFlexibilityTakePUnderV2AndCardioDoesNot() throws {
        let thresholdXP = Double(LevelCurve.xp(forLevel: 50))
        let setup = DerivedAwardEntry(
            id: "setup", occurredAt: epoch, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [
                .prayer: thresholdXP, .flexibility: thresholdXP,
                .endurance: thresholdXP, .conditioning: thresholdXP
            ],
            source: "healthkit.mindful-minutes"
        )
        let probeXP = 500.0
        let probe = DerivedAwardEntry(
            id: "probe", occurredAt: daysAfterEpoch(1), scoringVersion: ScoringVersion.v2.id,
            xpBySkill: [
                .prayer: probeXP, .flexibility: probeXP, .endurance: probeXP, .conditioning: probeXP
            ],
            source: "healthkit.mindful-minutes"
        )

        let state = try Projection.replay(
            stream: [.derivedAward(setup), .derivedAward(probe)],
            versions: versions,
            evaluateDecayThrough: daysAfterEpoch(1)
        )

        let factor = ScoringVersion.v2.levelMultiplier(forLevel: 50)
        func credited(_ skill: Skill) -> Double? {
            state.xpEvents.first { $0.workoutID == "probe" && $0.skill == skill }?.xp
        }

        close(credited(.prayer), probeXP * factor, tolerance: 1e-6)
        close(credited(.flexibility), probeXP * factor, tolerance: 1e-6)
        close(credited(.endurance), probeXP)
        close(credited(.conditioning), probeXP)
    }

    @Test("Under v4 endurance and conditioning take P too, at the skill's own level")
    func cardioTakesPUnderV4() throws {
        // Decision 39: from v4 the two cardio skills join the multiplier's
        // list. The phone submits base XP; the projection multiplies it by
        // P at the level the skill held before the entry, exactly as it
        // does for prayer.
        let thresholdXP = Double(LevelCurve.xp(forLevel: 50))
        let setup = DerivedAwardEntry(
            id: "setup", occurredAt: epoch, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.endurance: thresholdXP, .conditioning: thresholdXP, .prayer: thresholdXP],
            source: "healthkit.workout.endurance"
        )
        let probeXP = 500.0
        let probe = DerivedAwardEntry(
            id: "probe", occurredAt: daysAfterEpoch(1), scoringVersion: ScoringVersion.v4.id,
            xpBySkill: [.endurance: probeXP, .conditioning: probeXP, .prayer: probeXP],
            source: "healthkit.workout.endurance"
        )

        let state = try Projection.replay(
            stream: [.derivedAward(setup), .derivedAward(probe)],
            versions: versions,
            evaluateDecayThrough: daysAfterEpoch(1)
        )

        let factor = ScoringVersion.v4.levelMultiplier(forLevel: 50)
        func credited(_ skill: Skill) -> Double? {
            state.xpEvents.first { $0.workoutID == "probe" && $0.skill == skill }?.xp
        }
        close(credited(.endurance), probeXP * factor, tolerance: 1e-6)
        close(credited(.conditioning), probeXP * factor, tolerance: 1e-6)
        close(credited(.prayer), probeXP * factor, tolerance: 1e-6)
    }

    @Test("A workout with a pending Energy outcome contributes nothing")
    func pendingEnergyContributesNothing() throws {
        let ex = exercise(id: "bench", sets: [normalSet(weight: 90, reps: 5)])
        let state = try Projection.replay(
            stream: [workout(id: "pending", occurredAt: epoch, exercises: [ex], energyMultiplier: nil)],
            versions: versions,
            evaluateDecayThrough: epoch
        )

        #expect(state.xpEvents.contains { $0.xp > 0 })
        #expect(state.setXP.contains { $0.xp > 0 })
        #expect(state.muscleMemoryEvents.isEmpty)
        #expect(state.movePointAwards.isEmpty)
        #expect(state.totals[.chest]?.total == 0)

        // Rolling bests are independent of the Energy outcome.
        #expect(state.rollingBests["bench"] != nil)
    }

    @Test("A derived award (an activity) with a pending Energy outcome credits nothing yet")
    func derivedEntryWithPendingEnergyCreditsNothingYet() throws {
        let pending = DerivedAwardEntry(
            id: "activity-pending", occurredAt: epoch, scoringVersion: ScoringVersion.v6.id,
            xpBySkill: [.endurance: 500], source: "activity-hevy", energyMultiplier: nil
        )
        let pendingState = try Projection.replay(
            stream: [.derivedAward(pending)], versions: versions, evaluateDecayThrough: epoch
        )
        #expect((pendingState.totals[.endurance]?.total ?? 0) == 0)
        #expect(pendingState.movePointAwards.isEmpty)

        let half = DerivedAwardEntry(
            id: "activity-half", occurredAt: epoch, scoringVersion: ScoringVersion.v6.id,
            xpBySkill: [.endurance: 500], source: "activity-hevy", energyMultiplier: 0.5
        )
        let halfState = try Projection.replay(
            stream: [.derivedAward(half)], versions: versions, evaluateDecayThrough: epoch
        )
        let factor = ScoringVersion.v6.levelMultiplier(forLevel: 1)
        close(halfState.totals[.endurance]?.total, 500 * 0.5 * factor, tolerance: 1e-6)
        #expect(!halfState.movePointAwards.isEmpty)
    }

    @Test("A deleted workout contributes nothing and its sets never touch rolling bests")
    func deletedWorkoutContributesNothingAndBestsIgnoreIt() throws {
        let baseline = exercise(id: "bench", sets: [normalSet(weight: 100, reps: 5)])
        let w1 = workout(id: "w1", occurredAt: epoch, exercises: [baseline])

        // A mistyped, much heavier set on the deleted entry: if it leaked
        // into the rolling best, the later session's intensity — and XP —
        // would collapse.
        let deletedExercise = exercise(id: "bench", sets: [normalSet(weight: 500, reps: 5)])
        let w2 = workout(
            id: "w2", occurredAt: daysAfterEpoch(1), exercises: [deletedExercise], deleted: true
        )

        let laterExercise = exercise(id: "bench", sets: [normalSet(weight: 100, reps: 5)])
        let w3 = workout(id: "w3", occurredAt: daysAfterEpoch(2), exercises: [laterExercise])

        let horizon = daysAfterEpoch(2)
        let withDeleted = try Projection.replay(
            stream: [w1, w2, w3], versions: versions, evaluateDecayThrough: horizon
        )
        let withoutDeleted = try Projection.replay(
            stream: [w1, w3], versions: versions, evaluateDecayThrough: horizon
        )

        #expect(withDeleted.xpEvents.filter { $0.workoutID == "w2" }.isEmpty)
        #expect(withDeleted.setXP.filter { $0.workoutID == "w2" }.isEmpty)
        #expect(withDeleted.movePointAwards.filter { $0.workoutID == "w2" }.isEmpty)

        let w3WithDeleted = withDeleted.xpEvents.first { $0.workoutID == "w3" }?.xp
        let w3WithoutDeleted = withoutDeleted.xpEvents.first { $0.workoutID == "w3" }?.xp
        close(w3WithDeleted, w3WithoutDeleted ?? -1)
    }

    @Test("A corrected replay heals a mistyped weight's intensity and XP (decision 4)")
    func mistypedWeightCorrected() throws {
        // A baseline session establishing a true rolling best of ~147.23 kg
        // e1RM (126.2 kg × 5 reps): `docs/product/2026-09-06-grill-session
        // -decisions.md`'s worked example, reconstructed with concrete
        // numbers rather than the doc's rounded illustration.
        let baselineExercise = exercise(id: "bench", sets: [normalSet(weight: 126.2, reps: 5)])
        let baselineDate = epoch

        // The typo: 300 kg logged instead of the intended 100 kg. Epley
        // puts its e1RM at exactly 350, matching the doc's "sets e1RM_best
        // to 350".
        let mistyped = exercise(id: "bench", sets: [normalSet(weight: 300, reps: 5)])
        let corrected = exercise(id: "bench", sets: [normalSet(weight: 100, reps: 5)])
        let middleDate = daysAfterEpoch(1)

        let laterReps = 5.0
        let laterExercise = exercise(id: "bench", sets: [normalSet(weight: 100, reps: laterReps)])
        let laterDate = daysAfterEpoch(2)

        func stream(middle: LiftingXP.Exercise) -> [ProjectionEntry] {
            [
                workout(id: "baseline", occurredAt: baselineDate, exercises: [baselineExercise]),
                workout(id: "middle", occurredAt: middleDate, exercises: [middle]),
                workout(id: "later", occurredAt: laterDate, exercises: [laterExercise])
            ]
        }

        let buggy = try Projection.replay(
            stream: stream(middle: mistyped), versions: versions, evaluateDecayThrough: laterDate
        )
        let fixed = try Projection.replay(
            stream: stream(middle: corrected), versions: versions, evaluateDecayThrough: laterDate
        )
        // A stream that never had the typo at all — the corrected middle
        // entry replayed from a fresh fold, not carried over from the buggy
        // one, so this genuinely never saw the error.
        let neverErred = try Projection.replay(
            stream: stream(middle: corrected), versions: versions, evaluateDecayThrough: laterDate
        )

        let buggyLater = buggy.setXP.first { $0.workoutID == "later" }
        let fixedLater = fixed.setXP.first { $0.workoutID == "later" }
        let neverErredLater = neverErred.setXP.first { $0.workoutID == "later" }

        // Recover intensity from XP = reps × scale × I^exponent (v1's
        // named constants), rather than exposing intensity as a return
        // value the fold does not otherwise need.
        let scale = LiftingXP.Constants.default.workingSetScale
        let exponent = LiftingXP.Constants.default.intensityExponent
        func intensity(fromXP xp: Double) -> Double {
            pow(xp / (laterReps * scale), 1 / exponent)
        }

        let buggyI = intensity(fromXP: buggyLater?.xp ?? 0)
        let fixedI = intensity(fromXP: fixedLater?.xp ?? 0)

        #expect(abs(buggyI - 0.286) < 0.001, "buggy I was \(buggyI)")
        #expect(abs(fixedI - 0.679) < 0.001, "fixed I was \(fixedI)")
        close(fixedLater?.xp ?? -1, neverErredLater?.xp ?? -2, tolerance: 1.0)
    }

    @Test("A v1 entry after a v2 entry still scores at v1's scale, regardless of history")
    func stampedVersionWins() throws {
        let ex1 = exercise(id: "bench", sets: [normalSet(weight: 200, reps: 5)])
        let ex2 = exercise(id: "bench", sets: [normalSet(weight: 100, reps: 5)])

        let state = try Projection.replay(
            stream: [
                workout(id: "early-v2", occurredAt: epoch, scoringVersion: ScoringVersion.v2.id, exercises: [ex1]),
                workout(
                    id: "later-v1", occurredAt: daysAfterEpoch(1),
                    scoringVersion: ScoringVersion.v1.id, exercises: [ex2]
                )
            ],
            versions: versions,
            evaluateDecayThrough: daysAfterEpoch(1)
        )

        let directFirst = try LiftingXP.calculate(
            exercises: [ex1], at: epoch, constants: ScoringVersion.v2.lifting
        )
        let bestAfterFirst = directFirst.rollingBestsByExerciseID["bench"]
        let ex2WithBest = LiftingXP.Exercise(
            id: "bench", sets: ex2.sets, attribution: ex2.attribution, rollingBest: bestAfterFirst
        )
        let directSecond = try LiftingXP.calculate(
            exercises: [ex2WithBest], at: daysAfterEpoch(1), constants: ScoringVersion.v1.lifting
        )

        let w2XP = state.xpEvents.first { $0.workoutID == "later-v1" && $0.skill == .chest }?.xp
        close(w2XP, directSecond.xpBySkill[.chest] ?? -1)

        // v1's scale is 100, v2's is 250 — if the fold had used v2's scale
        // for the second entry (because it followed a v2 one), this figure
        // would be roughly 2.5x too high.
        #expect(ScoringVersion.v1.lifting.workingSetScale == 100)
        #expect(ScoringVersion.v2.lifting.workingSetScale == 250)
    }

    @Test("A decay pause stops the projection's clock: rows resume shifted by the pause, and a pause over the whole gap writes none")
    func decayPauseShiftsTheProjectedRows() throws {
        // Atrophy's manual pause (`docs/superpowers/specs/2026-09-15-decay-pause-design.md`)
        // reaches the projection through `Projection.replay(decayPauses:)`,
        // the path every account with recorded history decays along.
        let feedXP = 200_000.0
        let feedDate = epoch
        let award = DerivedAwardEntry(
            id: "feed", occurredAt: feedDate, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.prayer: feedXP], source: "healthkit.mindful-minutes"
        )

        // Paused from day 10 to day 20, evaluated at day 40: effective
        // elapsed time is 30 days, so the total removed equals an unpaused
        // replay evaluated at day 30.
        let pause = SkillDecay.PauseInterval(start: daysAfterEpoch(10), end: daysAfterEpoch(20))
        let paused = try Projection.replay(
            stream: [.derivedAward(award)], versions: versions,
            evaluateDecayThrough: daysAfterEpoch(40), decayPauses: [pause]
        )
        let unpausedAtThirty = try Projection.replay(
            stream: [.derivedAward(award)], versions: versions, evaluateDecayThrough: daysAfterEpoch(30)
        )
        let pausedRemoved = paused.decayEvents.filter { $0.skill == .prayer }.reduce(0.0) { $0 + $1.xpRemoved }
        let unpausedRemoved = unpausedAtThirty.decayEvents.filter { $0.skill == .prayer }
            .reduce(0.0) { $0 + $1.xpRemoved }
        #expect(abs(pausedRemoved - unpausedRemoved) < 1e-6)
        #expect(abs((paused.totals[.prayer]?.decayed ?? 0) - unpausedRemoved) < 1e-6)

        // No row is dated inside the pause: the clock stood still there.
        let pausedDays = Set(paused.decayEvents.filter { $0.skill == .prayer }.map(\.evaluatedDay))
        let firstPausedDay = Int((daysAfterEpoch(10).timeIntervalSince1970 / secondsPerDay).rounded(.down))
        let lastPausedDay = Int((daysAfterEpoch(20).timeIntervalSince1970 / secondsPerDay).rounded(.down))
        // Grace is 7 days, so rows before the pause exist; rows for the
        // paused days themselves may exist only when they remove nothing.
        let removedInsidePause = paused.decayEvents
            .filter { $0.skill == .prayer && $0.evaluatedDay >= firstPausedDay && $0.evaluatedDay < lastPausedDay }
            .reduce(0.0) { $0 + $1.xpRemoved }
        #expect(removedInsidePause == 0)
        #expect(!pausedDays.isEmpty)

        // A pause covering the whole gap past grace writes no removal at
        // all: 7 days of grace, then paused until the evaluation instant.
        let wholeGap = SkillDecay.PauseInterval(start: daysAfterEpoch(1), end: daysAfterEpoch(40))
        let stopped = try Projection.replay(
            stream: [.derivedAward(award)], versions: versions,
            evaluateDecayThrough: daysAfterEpoch(40), decayPauses: [wholeGap]
        )
        let stoppedRemoved = stopped.decayEvents.filter { $0.skill == .prayer }.reduce(0.0) { $0 + $1.xpRemoved }
        #expect(stoppedRemoved == 0)
        #expect((stopped.totals[.prayer]?.decayed ?? 0) == 0)
    }

    @Test("Decay rows match SkillDecay.amountToRemove, day for day, across a 60-day gap")
    func decayEventsMatchTheNightlyService() throws {
        let feedXP = 200_000.0
        let feedDate = epoch
        let horizon = daysAfterEpoch(60)

        let award = DerivedAwardEntry(
            id: "feed", occurredAt: feedDate, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.prayer: feedXP], source: "healthkit.mindful-minutes"
        )
        let state = try Projection.replay(
            stream: [.derivedAward(award)], versions: versions, evaluateDecayThrough: horizon
        )

        // v1 has no P, so the credited peak equals the fed amount exactly —
        // this mirrors `SQLiteSkillDecayStore`'s private `evaluateOneSkill`
        // precisely, day by day.
        let rules = ScoringVersion.v1.decay.group(for: .prayer)
        let peakXP = feedXP
        let graceEndInstant = feedDate.addingTimeInterval(rules.graceDays * secondsPerDay)
        let firstDayPastGrace = Int((graceEndInstant.timeIntervalSince1970 / secondsPerDay).rounded(.down))
        let endDay = Int((horizon.timeIntervalSince1970 / secondsPerDay).rounded(.down))

        var decayedSoFar = 0.0
        var expected: [(day: Int, amount: Double)] = []
        for day in firstDayPastGrace...endDay {
            let checkpoint = day == endDay
                ? horizon
                : Date(timeIntervalSince1970: Double(day + 1) * secondsPerDay)
            let currentTotal = max(0, peakXP - decayedSoFar)
            let amount = SkillDecay.amountToRemove(
                currentTotal: currentTotal, peakXP: peakXP, lastFedAt: feedDate,
                evaluatedAt: checkpoint, rules: rules
            )
            expected.append((day, amount))
            decayedSoFar += amount
        }

        let prayerDecay = state.decayEvents
            .filter { $0.skill == .prayer }
            .sorted { $0.evaluatedDay < $1.evaluatedDay }

        #expect(prayerDecay.count == expected.count)
        for (row, want) in zip(prayerDecay, expected) {
            #expect(row.evaluatedDay == want.day)
            close(row.xpRemoved, want.amount)
        }
    }

    @Test("A derived award banks Move Points from its base XP")
    func derivedAwardsBankMovePoints() throws {
        let award = DerivedAwardEntry(
            id: "mindful", occurredAt: epoch, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.prayer: 3_000], source: "healthkit.mindful-minutes"
        )
        let state = try Projection.replay(
            stream: [.derivedAward(award)], versions: versions, evaluateDecayThrough: epoch
        )

        let mp = state.movePointAwards.first { $0.workoutID == "mindful" }
        #expect(mp?.movePoints == Journey.movePoints(baseSessionXP: 3_000, multiplier: 1))
    }

    @Test("Muscle memory pays double while a skill sits below a level it has held")
    func muscleMemoryPaysBelowAHeldPeak() throws {
        let peakXP = Double(LevelCurve.xp(forLevel: 20))
        let setup = DerivedAwardEntry(
            id: "setup", occurredAt: epoch, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.prayer: peakXP], source: "healthkit.mindful-minutes"
        )

        // Well past prayer's v1 grace (14 days) and several half-lives (56
        // days), so the running total sits well below the peak without
        // `peakLevel` itself moving — decay never touches `earned`.
        let laterDate = daysAfterEpoch(200)
        let topUpBaseXP = 100.0
        let topUp = DerivedAwardEntry(
            id: "top-up", occurredAt: laterDate, scoringVersion: ScoringVersion.v1.id,
            xpBySkill: [.prayer: topUpBaseXP], source: "healthkit.mindful-minutes"
        )

        let state = try Projection.replay(
            stream: [.derivedAward(setup), .derivedAward(topUp)],
            versions: versions,
            evaluateDecayThrough: laterDate
        )

        let bonus = state.muscleMemoryEvents.first { $0.workoutID == "top-up" && $0.skill == .prayer }?.xpBonus
        // The gap back to the held peak is far larger than this session's
        // XP, so the whole of it pays the multiplier: bonus == base XP
        // (multiplier 2, (2-1) × 100).
        close(bonus, topUpBaseXP)
    }

    @Test("Muscle memory prices on base XP, before P and before a partial Energy multiplier — ruling A")
    func muscleMemoryPricesBeforeEnergyAndP() throws {
        // A frozen entry sets chest's earned XP to exactly the level-20
        // threshold — a held peak, established without going through `P`
        // or the Energy multiplier at all, so this setup step cannot itself
        // be the thing under test.
        let peakXP = Double(LevelCurve.xp(forLevel: 20))
        let setup = workout(
            id: "setup", occurredAt: epoch,
            exercises: [exercise(id: "bench", sets: [normalSet(weight: 100, reps: 5)], attribution: [])],
            frozen: FrozenWorkoutRecord(setXP: [
                .init(exerciseIndex: 0, setIndex: 0, skill: .chest, xp: peakXP)
            ])
        )

        // Well past lifting's v1 grace (21 days) and several half-lives (28
        // days), so the running total sits far enough below the peak that
        // the whole of the top-up session's base XP falls inside the
        // doubling gap, regardless of the exact decay amount.
        let laterDate = daysAfterEpoch(200)
        let topUpExercise = exercise(id: "row", sets: [normalSet(weight: 80, reps: 5)])
        let topUp = workoutEntry(
            id: "top-up", occurredAt: laterDate, exercises: [topUpExercise],
            energyMultiplier: 0.75
        )

        let state = try Projection.replay(
            stream: [setup, .workout(topUp)],
            versions: versions,
            evaluateDecayThrough: laterDate
        )

        // "What today's pipeline produces": `writeAward` prices the bonus
        // in the same transaction as `LiftingXP.calculate`'s own raw
        // output, before Energy is even known (it is applied later, at read
        // time, by the same projection `xp_event` itself reads under) — so
        // the reference bonus here is computed directly from the raw,
        // unattributed-by-P, unscaled-by-Energy base XP, then scaled by
        // 0.75 alone.
        let topUpBaseXP = try #require(
            try LiftingXP.calculate(exercises: [topUpExercise], at: laterDate, constants: .default)
                .xpBySkill[.chest]
        )
        let rawBonus = MuscleMemory.bonus(
            baseXP: topUpBaseXP, total: 0, peakLevel: 20, rules: .default
        )
        // The gap back to the peak (roughly 3,600 XP, per the decay
        // constants above) is far larger than `topUpBaseXP` (~340), so the
        // whole base pays the multiplier and `total`'s exact decayed value
        // does not change the answer — `rawBonus == topUpBaseXP` either way.
        close(rawBonus, topUpBaseXP)

        let bonus = state.muscleMemoryEvents.first { $0.workoutID == "top-up" && $0.skill == .chest }?.xpBonus
        close(bonus, rawBonus)

        // And explicitly not priced on the P/Energy-scaled `finalXP`: v1 has
        // no `P` (coefficient 0), so the only way this could differ from
        // the raw-priced answer is if Energy had already been folded in —
        // which would give `rawBonus` unscaled (0.75× too high).
        #expect(abs((bonus ?? 0) - rawBonus * 0.75) > 1)
    }

    @Test("A frozen entry replays its recorded XP byte for byte")
    func frozenEntriesReproduceTheirRecordedXP() throws {
        let recorded: [FrozenSetXP] = [
            .init(exerciseIndex: 0, setIndex: 0, skill: .chest, xp: 123.456),
            .init(exerciseIndex: 0, setIndex: 1, skill: .chest, xp: 98.7),
            .init(exerciseIndex: 1, setIndex: 0, skill: .back, xp: 55.0)
        ]
        let frozenExercises = [
            exercise(
                id: "bench",
                sets: [normalSet(weight: 90, reps: 5), normalSet(weight: 92, reps: 5)],
                attribution: []
            ),
            exercise(id: "row", sets: [normalSet(weight: 60, reps: 8)], attribution: [])
        ]

        let state = try Projection.replay(
            stream: [workout(
                id: "legacy", occurredAt: epoch, exercises: frozenExercises,
                frozen: FrozenWorkoutRecord(setXP: recorded)
            )],
            versions: versions,
            evaluateDecayThrough: epoch
        )

        let chestXP = state.xpEvents.first { $0.workoutID == "legacy" && $0.skill == .chest }?.xp
        let backXP = state.xpEvents.first { $0.workoutID == "legacy" && $0.skill == .back }?.xp
        #expect(chestXP == 123.456 + 98.7)
        #expect(backXP == 55.0)

        func sortKey(_ row: (exerciseIndex: Int, setIndex: Int, skill: Skill)) -> (Int, Int, String) {
            (row.exerciseIndex, row.setIndex, row.skill.rawValue)
        }
        let emitted = state.setXP.filter { $0.workoutID == "legacy" }
            .sorted { sortKey(($0.exerciseIndex, $0.setIndex, $0.skill)) < sortKey(($1.exerciseIndex, $1.setIndex, $1.skill)) }
        let want = recorded
            .sorted { sortKey(($0.exerciseIndex, $0.setIndex, $0.skill)) < sortKey(($1.exerciseIndex, $1.setIndex, $1.skill)) }

        #expect(emitted.count == want.count)
        for (got, expected) in zip(emitted, want) {
            #expect(got.exerciseIndex == expected.exerciseIndex)
            #expect(got.setIndex == expected.setIndex)
            #expect(got.skill == expected.skill)
            #expect(got.xp == expected.xp)
        }
    }

    @Test("A frozen entry's sets still feed the rolling best a later session divides against")
    func frozenEntriesStillFeedRollingBests() throws {
        let frozenExercises = [exercise(id: "bench", sets: [normalSet(weight: 150, reps: 5)], attribution: [])]
        let laterExercise = exercise(id: "bench", sets: [normalSet(weight: 100, reps: 5)])

        let state = try Projection.replay(
            stream: [
                workout(
                    id: "legacy", occurredAt: epoch, exercises: frozenExercises,
                    frozen: FrozenWorkoutRecord(setXP: [
                        .init(exerciseIndex: 0, setIndex: 0, skill: .chest, xp: 999)
                    ])
                ),
                workout(id: "later", occurredAt: daysAfterEpoch(1), exercises: [laterExercise])
            ],
            versions: versions,
            evaluateDecayThrough: daysAfterEpoch(1)
        )

        let directFrozen = try LiftingXP.calculate(exercises: frozenExercises, at: epoch, constants: .default)
        let bestAfterFrozen = directFrozen.rollingBestsByExerciseID["bench"]
        let laterWithBest = LiftingXP.Exercise(
            id: "bench", sets: laterExercise.sets, attribution: laterExercise.attribution,
            rollingBest: bestAfterFrozen
        )
        let directLater = try LiftingXP.calculate(
            exercises: [laterWithBest], at: daysAfterEpoch(1), constants: .default
        )

        let laterXP = state.xpEvents.first { $0.workoutID == "later" && $0.skill == .chest }?.xp
        close(laterXP, directLater.xpBySkill[.chest] ?? -1)
    }

    @Test("An unknown scoring version throws rather than guessing a fallback")
    func unknownScoringVersionThrows() throws {
        let ex = exercise(id: "bench", sets: [normalSet(weight: 90, reps: 5)])
        let unknownID = versions.keys.max()! + 1
        let entry = workout(id: "w1", occurredAt: epoch, scoringVersion: unknownID, exercises: [ex])

        #expect(throws: Projection.Error.unsupportedScoringVersion(unknownID)) {
            try Projection.replay(stream: [entry], versions: versions, evaluateDecayThrough: epoch)
        }
    }
}
