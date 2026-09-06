import Foundation

/// The pure fold that turns a user's raw, versioned stream — Hevy workouts
/// and HealthKit-derived awards, each stamped with the `ScoringVersion` it
/// happened under — into every downstream row today's live ingest writes:
/// `xp_event`, `muscle_memory_event`, `workout_set_xp`, `skill_decay_event`,
/// `rolling_best` and the Move Points a workout banked.
///
/// No I/O, no clock of its own (`evaluateDecayThrough` is supplied), no
/// randomness: the same stream always folds to the same `ProjectionState`
/// (`ProjectionTests.replayIsDeterministic`), and folding does not depend on
/// the order entries arrive in the input array — only on their
/// `(occurredAt, id)` order, which `replay` establishes itself
/// (`ProjectionTests.replayIsPathIndependent`).
///
/// `docs/product/2026-09-06-grill-session-decisions.md` decision 5 is why
/// this exists at all: a workout is scored under the rules that were current
/// when it happened, never rewritten by a later tuning pass, and a
/// correction (an edited Hevy set, a fixed body-mass reading) replays the
/// whole honest history forward rather than patching one row in place.
public enum Projection {

    /// A version the caller's registry does not resolve. `replay` never
    /// guesses a fallback — an unknown `scoring_version` on a row is a data
    /// integrity failure, not a scoring decision.
    public enum Error: Swift.Error, Sendable, Equatable {
        case unsupportedScoringVersion(Int)
    }

    /// Folds `stream` into the state every projection table is materialised
    /// from.
    ///
    /// - Parameters:
    ///   - stream: Every workout and derived award for one user, in any
    ///     order — `replay` sorts by `(occurredAt, id)` itself.
    ///   - versions: The `ScoringVersion` registry, keyed by id
    ///     (`ScoringVersion.registry` in production). Each entry is scored
    ///     under *its own* stamped version, read from this map, never a
    ///     global "current" default.
    ///   - evaluateDecayThrough: The instant Atrophy's decay is evaluated
    ///     through, once the stream itself is exhausted — the pure
    ///     equivalent of "now" for `SQLiteSkillDecayStore.evaluate`.
    public static func replay(
        stream: [ProjectionEntry],
        versions: [Int: ScoringVersion],
        evaluateDecayThrough: Date
    ) throws -> ProjectionState {
        let sorted = stream.sorted { lhs, rhs in
            (lhs.occurredAt, lhs.id) < (rhs.occurredAt, rhs.id)
        }

        var fold = Fold(versions: versions)

        for entry in sorted {
            switch entry {
            case .workout(let workout):
                try fold.apply(workout: workout)
            case .derivedAward(let award):
                try fold.apply(derivedAward: award)
            }
        }

        fold.finishDecay(through: evaluateDecayThrough)

        return fold.state()
    }
}

// MARK: - Stream entries

/// One row of the raw stream `Projection.replay` folds. Sorted by
/// `(occurredAt, id)` before folding, so the array's own order never matters.
public enum ProjectionEntry: Sendable, Equatable {
    case workout(WorkoutEntry)
    case derivedAward(DerivedAwardEntry)

    var id: String {
        switch self {
        case .workout(let entry): entry.id
        case .derivedAward(let entry): entry.id
        }
    }

    var occurredAt: Date {
        switch self {
        case .workout(let entry): entry.occurredAt
        case .derivedAward(let entry): entry.occurredAt
        }
    }
}

/// A `workout_log` row plus the sets, attribution and outcome the fold needs
/// to reproduce (or, if frozen, replay) its scoring.
public struct WorkoutEntry: Sendable, Equatable {
    public let id: String
    public let occurredAt: Date
    public let scoringVersion: Int
    /// The workout's exercises. Attribution already sits on each exercise
    /// (`LiftingXP.Attribution`, absolute shares as ingest wrote them —
    /// `mistypedWeightCorrected` and `stampedVersionWins` exercise this).
    /// For a `frozen` entry these still carry sets (so rolling bests still
    /// update) but empty `attribution` — the frozen record below, not
    /// `LiftingXP.calculate`, is what supplies its XP.
    public let exercises: [LiftingXP.Exercise]
    /// The workout's *terminal* Energy multiplier, or `nil` while its Energy
    /// outcome is still pending. `nil` behaves as zero for XP — "as today's
    /// SQL does" — and, per `Journey.movePoints`'s own contract, a pending
    /// workout never reaches Move Points at all: no award is emitted for it.
    public let energyMultiplier: Double?
    /// Unused until the strength term lands (S2); carried so the type is
    /// stable across that follow-on plan rather than growing a new
    /// initializer parameter then.
    public let bodyMassKilograms: Double?
    /// A deleted workout emits nothing and updates nothing — not even
    /// rolling bests — as if it had never been in the stream.
    public let deleted: Bool
    /// Non-nil marks this a **frozen** entry: the controller ruling
    /// (2026-09-06, superseding the plan's backfill decision) that a
    /// workout with no `workout_exercise_attribution` rows — every workout
    /// scored before `v23-scoring-version` — cannot have its per-skill or
    /// per-set XP safely recovered, so it is replayed exactly as recorded
    /// instead of recomputed. `nil` means an ordinary, recomputable entry.
    public let frozen: FrozenWorkoutRecord?

    public init(
        id: String,
        occurredAt: Date,
        scoringVersion: Int,
        exercises: [LiftingXP.Exercise],
        energyMultiplier: Double?,
        bodyMassKilograms: Double?,
        deleted: Bool,
        frozen: FrozenWorkoutRecord? = nil
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.scoringVersion = scoringVersion
        self.exercises = exercises
        self.energyMultiplier = energyMultiplier
        self.bodyMassKilograms = bodyMassKilograms
        self.deleted = deleted
        self.frozen = frozen
    }
}

/// A frozen workout's recorded scoring, carried verbatim: the fold does not
/// run `LiftingXP.calculate` for it, does not apply `P`, and does not apply
/// the Energy multiplier beyond what is already baked into these numbers —
/// it re-emits them exactly (`ProjectionTests.frozenEntriesReproduceTheirRecordedXP`).
public struct FrozenWorkoutRecord: Sendable, Equatable {
    /// The workout's recorded `workout_set_xp` rows, re-emitted unchanged.
    public let setXP: [FrozenSetXP]

    public init(setXP: [FrozenSetXP]) {
        self.setXP = setXP
    }

    /// `setXP`'s `xp`, summed by skill — the recorded per-skill total the
    /// fold emits as this entry's `xp_event` rows.
    public var xpBySkill: [Skill: Double] {
        setXP.reduce(into: [:]) { totals, row in
            totals[row.skill, default: 0] += row.xp
        }
    }
}

/// One recorded set-level XP row from before `v23-scoring-version`, in the
/// shape `workout_set_xp` already stores it.
public struct FrozenSetXP: Sendable, Equatable {
    public let exerciseIndex: Int
    public let setIndex: Int
    public let skill: Skill
    public let xp: Double

    public init(exerciseIndex: Int, setIndex: Int, skill: Skill, xp: Double) {
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.skill = skill
        self.xp = xp
    }
}

/// A `derived_award` row: HealthKit-sourced XP the phone already computed,
/// submitted once per skill. Never subject to the Energy multiplier — no
/// `recovery_energy_xp_outcome` row is ever written for a derived award's
/// `workout_id` — but `P` still applies to whichever of its skills take it
/// (`ProjectionTests.prayerAndFlexibilityTakePUnderV2AndCardioDoesNot`).
public struct DerivedAwardEntry: Sendable, Equatable {
    public let id: String
    public let occurredAt: Date
    public let scoringVersion: Int
    public let xpBySkill: [Skill: Double]
    public let source: String

    public init(
        id: String,
        occurredAt: Date,
        scoringVersion: Int,
        xpBySkill: [Skill: Double],
        source: String
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.scoringVersion = scoringVersion
        self.xpBySkill = xpBySkill
        self.source = source
    }
}

// MARK: - Projected rows

/// The `xp_event` row this fold would write: already final — `P` and the
/// Energy multiplier are both baked in, so nothing downstream re-scales it.
public struct ProjectedXPEvent: Sendable, Equatable {
    public let workoutID: String
    public let skill: Skill
    public let xp: Double
    public let kind: XPKind
    public let occurredAt: Date

    public init(workoutID: String, skill: Skill, xp: Double, kind: XPKind, occurredAt: Date) {
        self.workoutID = workoutID
        self.skill = skill
        self.xp = xp
        self.kind = kind
        self.occurredAt = occurredAt
    }
}

/// **Not** the `muscle_memory_event` row as that table stores it today: the
/// live column holds the *raw* bonus (priced pre-`P`, pre-Energy — ruling A,
/// controller, 2026-09-06), and `readTotals` re-applies the Energy
/// projection at read time, the same way it does for `xp_event`. `xpBonus`
/// here is already Energy-scaled (never `P`-scaled — see `Fold.credit`'s own
/// doc comment), matching `ProjectedXPEvent.xp`'s "already final" contract
/// so both can be summed straight into a total without a second projection
/// pass. A materialiser that writes `xpBonus` straight into
/// `muscle_memory_event.xp_bonus` unchanged would therefore double-scale it
/// by Energy the next time `readTotals` runs (Task 4: divide back out first,
/// or stop the column ever being read through that projection again).
public struct ProjectedMuscleMemoryEvent: Sendable, Equatable {
    public let workoutID: String
    public let skill: Skill
    public let xpBonus: Double
    public let occurredAt: Date

    public init(workoutID: String, skill: Skill, xpBonus: Double, occurredAt: Date) {
        self.workoutID = workoutID
        self.skill = skill
        self.xpBonus = xpBonus
        self.occurredAt = occurredAt
    }
}

/// The `workout_set_xp` row this fold would write: one set's contribution to
/// one skill, before it is summed into that skill's `ProjectedXPEvent`.
public struct ProjectedSetXP: Sendable, Equatable {
    public let workoutID: String
    public let exerciseIndex: Int
    public let setIndex: Int
    public let skill: Skill
    public let xp: Double

    public init(
        workoutID: String, exerciseIndex: Int, setIndex: Int, skill: Skill, xp: Double
    ) {
        self.workoutID = workoutID
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.skill = skill
        self.xp = xp
    }
}

/// The `skill_decay_event` row this fold would write: one skill, one UTC
/// calendar day past grace, and the XP Atrophy removed that day.
public struct ProjectedDecayEvent: Sendable, Equatable {
    public let skill: Skill
    public let evaluatedDay: Int
    public let xpRemoved: Double

    public init(skill: Skill, evaluatedDay: Int, xpRemoved: Double) {
        self.skill = skill
        self.evaluatedDay = evaluatedDay
        self.xpRemoved = xpRemoved
    }
}

/// One workout or derived award's contribution to the Move Points balance
/// (`Journey.Award`, projected rather than read live).
public struct ProjectedMovePointAward: Sendable, Equatable {
    public let workoutID: String
    public let movePoints: Int

    public init(workoutID: String, movePoints: Int) {
        self.workoutID = workoutID
        self.movePoints = movePoints
    }
}

/// Everything one call to `Projection.replay` produces.
public struct ProjectionState: Sendable, Equatable {
    public let xpEvents: [ProjectedXPEvent]
    public let muscleMemoryEvents: [ProjectedMuscleMemoryEvent]
    public let setXP: [ProjectedSetXP]
    public let decayEvents: [ProjectedDecayEvent]
    public let rollingBests: [String: LiftingXP.RollingBest]
    public let movePointAwards: [ProjectedMovePointAward]
    /// Every skill's final totals — the same struct `/skills` reads live.
    /// `granted` is always zero: grants (lamps, QA gifts) are not part of
    /// the replayed stream and are added back by the materialisation layer,
    /// which alone knows about them (constraints.md: "world state never
    /// replays").
    public let totals: [Skill: SkillTotals]

    public init(
        xpEvents: [ProjectedXPEvent],
        muscleMemoryEvents: [ProjectedMuscleMemoryEvent],
        setXP: [ProjectedSetXP],
        decayEvents: [ProjectedDecayEvent],
        rollingBests: [String: LiftingXP.RollingBest],
        movePointAwards: [ProjectedMovePointAward],
        totals: [Skill: SkillTotals]
    ) {
        self.xpEvents = xpEvents
        self.muscleMemoryEvents = muscleMemoryEvents
        self.setXP = setXP
        self.decayEvents = decayEvents
        self.rollingBests = rollingBests
        self.movePointAwards = movePointAwards
        self.totals = totals
    }
}

// MARK: - The fold itself

/// The fold's running state, private to this file. A `struct` rather than a
/// class purely for value semantics during development; `replay` owns the
/// only instance and mutates it in place across one pass over the sorted
/// stream.
private struct Fold {
    let versions: [Int: ScoringVersion]

    // Per-skill running totals. `earned` is also, by construction, the
    // skill's all-time peak: nothing in this fold ever lowers it (a deleted
    // workout is skipped outright, never subtracted), which is exactly
    // `SkillTotals.peakLevel`'s "earned + granted, ignoring decay" — granted
    // stays zero throughout, so `earned` alone is that peak.
    var earnedXP: [Skill: Double] = [:]
    var muscleMemoryXP: [Skill: Double] = [:]
    var decayedXP: [Skill: Double] = [:]

    // Atrophy's per-skill anchor: when the skill was last fed, under which
    // scoring version's decay rules the *next* gap should be judged, and the
    // last UTC day a decay row has already been emitted for — mirroring
    // `SQLiteSkillDecayStore.evaluate`'s `lastFedAt` / `lastEvaluatedDay`
    // exactly, so the two produce byte-identical rows for the same gap.
    var lastFedAt: [Skill: Date] = [:]
    var lastFedVersion: [Skill: Int] = [:]
    var lastEvaluatedDecayDay: [Skill: Int] = [:]

    var rollingBests: [String: LiftingXP.RollingBest] = [:]

    var xpEvents: [ProjectedXPEvent] = []
    var muscleMemoryEvents: [ProjectedMuscleMemoryEvent] = []
    var setXPRows: [ProjectedSetXP] = []
    var decayEventRows: [ProjectedDecayEvent] = []
    var movePointAwards: [ProjectedMovePointAward] = []

    private static let secondsPerDay: Double = 86_400

    // MARK: Workout entries

    mutating func apply(workout: WorkoutEntry) throws {
        guard let version = versions[workout.scoringVersion] else {
            throw Projection.Error.unsupportedScoringVersion(workout.scoringVersion)
        }

        // "A deleted workout emits nothing and updates nothing" — skipped
        // outright, before it can touch rolling bests, decay anchors or
        // totals, exactly as if it had never been in the stream.
        guard !workout.deleted else { return }

        // Rolling bests update from `exercises` unconditionally — frozen,
        // pending Energy, or ordinary, e1RM needs no attribution and the
        // controller ruling is explicit that a frozen entry "still updates
        // the rolling bests from its sets".
        let exercisesForRollingBest = workout.exercises.map { exercise in
            LiftingXP.Exercise(
                id: exercise.id,
                sets: exercise.sets,
                attribution: exercise.attribution,
                rollingBest: rollingBests[exercise.id]
            )
        }
        let result = try LiftingXP.calculate(
            exercises: exercisesForRollingBest,
            at: workout.occurredAt,
            constants: version.lifting
        )
        for (exerciseID, best) in result.rollingBestsByExerciseID {
            rollingBests[exerciseID] = best
        }

        let exerciseIndexByID = Dictionary(
            uniqueKeysWithValues: workout.exercises.enumerated().map { ($1.id, $0) }
        )

        // Base (pre-`P`, pre-Energy) per-skill and per-set XP: either what
        // `LiftingXP.calculate` + attribution just produced, or — for a
        // frozen entry — exactly what history already recorded.
        let baseXPBySkill: [Skill: Double]
        let baseSetRows: [(exerciseIndex: Int, setIndex: Int, skill: Skill, xp: Double)]
        if let frozen = workout.frozen {
            baseXPBySkill = frozen.xpBySkill
            baseSetRows = frozen.setXP.map {
                (exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex, skill: $0.skill, xp: $0.xp)
            }
        } else {
            baseXPBySkill = result.xpBySkill
            baseSetRows = result.setResults.flatMap { setResult in
                setResult.xpBySkill
                    .sorted { $0.key.rawValue < $1.key.rawValue }
                    .map { skill, xp in
                        (
                            exerciseIndex: exerciseIndexByID[setResult.exerciseID] ?? -1,
                            setIndex: setResult.setIndex,
                            skill: skill,
                            xp: xp
                        )
                    }
            }
        }

        // A frozen entry takes no `P` and no Energy multiplier beyond what
        // is recorded: the per-skill factor is the identity. An ordinary
        // entry applies `P` at the level held immediately before this entry
        // (ruling 1) and the workout's terminal Energy multiplier — `nil`
        // (pending) behaves as zero, "as today's SQL does". Decay is
        // advanced for every touched skill first, frozen or not — the
        // controller ruling is explicit that decay for the days a frozen
        // entry covers is "computed by the fold as normal".
        var factorBySkill: [Skill: Double] = [:]
        for skill in baseXPBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            advanceDecay(skill, upTo: workout.occurredAt)
            guard workout.frozen == nil else {
                factorBySkill[skill] = 1
                continue
            }
            let level = levelForXP(total(for: skill))
            let p = version.skillsTakingLevelMultiplier.contains(skill)
                ? version.levelMultiplier(forLevel: level)
                : 1
            let energyFactor = workout.energyMultiplier ?? 0
            factorBySkill[skill] = p * energyFactor
        }

        // Ruling A (controller, 2026-09-06): muscle memory is priced on
        // `base` — before `P` and before the Energy multiplier — never on
        // `finalXP`. Today's live pipeline writes `muscle_memory_event` in
        // `writeAward`, which runs before the Energy outcome step even
        // exists in the same transaction, so it can only ever price the
        // bonus off the raw, unscaled XP `LiftingXP.calculate` returned;
        // `P` does not exist there at all. The bonus this fold credits
        // then carries the *same* Energy factor as the session's own XP
        // (matching `readTotals`'s read-time projection, which sums
        // `muscle_memory_event` under the identical Energy projection as
        // `xp_event`) but never `P` — there is no precedent either way for
        // `P` scaling the bonus, and the ruling's own instruction is to
        // keep it out, so it stays out rather than being guessed back in.
        for skill in baseXPBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            let base = baseXPBySkill[skill] ?? 0
            let finalXP = base * (factorBySkill[skill] ?? 1)
            let energyFactorForMuscleMemory = workout.frozen != nil ? 1 : (workout.energyMultiplier ?? 0)
            credit(
                skill: skill,
                baseXPForMuscleMemory: base,
                energyFactorForMuscleMemory: energyFactorForMuscleMemory,
                finalXP: finalXP,
                workoutID: workout.id,
                occurredAt: workout.occurredAt,
                scoringVersion: workout.scoringVersion,
                muscleMemoryRules: version.muscleMemory
            )
        }

        // A pending workout's set rows would all scale to zero anyway (the
        // Energy factor is zero), so they are omitted outright rather than
        // recorded as zero-value rows — "contributes nothing" means no rows,
        // not rows of nothing.
        if workout.frozen != nil || workout.energyMultiplier != nil {
            for row in baseSetRows {
                let factor = factorBySkill[row.skill] ?? 1
                setXPRows.append(ProjectedSetXP(
                    workoutID: workout.id,
                    exerciseIndex: row.exerciseIndex,
                    setIndex: row.setIndex,
                    skill: row.skill,
                    xp: row.xp * factor
                ))
            }
        }

        // Move Points: the entry's base (pre-`P`) set XP, after the
        // Energy multiplier — `Journey.movePoints`'s own contract is that a
        // pending workout must never reach it, so nothing is emitted while
        // `energyMultiplier` is nil. A frozen entry's recorded XP is already
        // final, so it prices Move Points at multiplier 1.
        if let frozen = workout.frozen {
            let baseSessionXP = frozen.xpBySkill.values.reduce(0, +)
            movePointAwards.append(ProjectedMovePointAward(
                workoutID: workout.id,
                movePoints: Journey.movePoints(baseSessionXP: baseSessionXP, multiplier: 1)
            ))
        } else if let energyMultiplier = workout.energyMultiplier {
            let baseSessionXP = baseXPBySkill.values.reduce(0, +)
            movePointAwards.append(ProjectedMovePointAward(
                workoutID: workout.id,
                movePoints: Journey.movePoints(
                    baseSessionXP: baseSessionXP, multiplier: energyMultiplier
                )
            ))
        }
    }

    // MARK: Derived award entries

    mutating func apply(derivedAward award: DerivedAwardEntry) throws {
        guard let version = versions[award.scoringVersion] else {
            throw Projection.Error.unsupportedScoringVersion(award.scoringVersion)
        }

        for skill in award.xpBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            advanceDecay(skill, upTo: award.occurredAt)
            let level = levelForXP(total(for: skill))
            let p = version.skillsTakingLevelMultiplier.contains(skill)
                ? version.levelMultiplier(forLevel: level)
                : 1
            let base = award.xpBySkill[skill] ?? 0
            let finalXP = base * p
            // Ruling A: priced on `base`, never `finalXP` — see the
            // matching comment in `apply(workout:)`. A derived award has no
            // Energy concept at all, so its bonus's Energy factor is 1.
            credit(
                skill: skill,
                baseXPForMuscleMemory: base,
                energyFactorForMuscleMemory: 1,
                finalXP: finalXP,
                workoutID: award.id,
                occurredAt: award.occurredAt,
                scoringVersion: award.scoringVersion,
                muscleMemoryRules: version.muscleMemory
            )
        }

        let baseSessionXP = award.xpBySkill.values.reduce(0, +)
        movePointAwards.append(ProjectedMovePointAward(
            workoutID: award.id,
            movePoints: Journey.movePoints(baseSessionXP: baseSessionXP, multiplier: 1)
        ))
    }

    // MARK: Shared per-skill bookkeeping

    /// Credits `finalXP` (already `P`- and Energy-scaled, or the frozen
    /// recorded amount) to `skill`, prices and appends its muscle-memory
    /// bonus against the *pre*-credit total and peak, appends the
    /// `xp_event` row (skipped when there is nothing to record — a pending
    /// workout contributes nothing, not a zero-value row), and resets the
    /// skill's decay anchor to this entry, regardless of whether it carried
    /// any XP: a session that happened resets grace even before its Energy
    /// outcome resolves, exactly as `xp_event.occurred_at` does today.
    ///
    /// The bonus itself is priced on `baseXPForMuscleMemory` — the session's
    /// raw, pre-`P`, pre-Energy XP for this skill, not `finalXP` — then
    /// scaled by `energyFactorForMuscleMemory` alone (ruling A, controller,
    /// 2026-09-06): today's live pipeline prices the bonus in `writeAward`
    /// before the Energy outcome even exists in the same transaction, off
    /// the raw XP `LiftingXP.calculate` returned, and only scales it by
    /// Energy later, at read time, under the identical projection `xp_event`
    /// itself reads under. `P` never enters the bonus at all.
    private mutating func credit(
        skill: Skill,
        baseXPForMuscleMemory: Double,
        energyFactorForMuscleMemory: Double,
        finalXP: Double,
        workoutID: String,
        occurredAt: Date,
        scoringVersion: Int,
        muscleMemoryRules: MuscleMemory.Rules
    ) {
        let preTotal = total(for: skill)
        let prePeakLevel = levelForXP(earnedXP[skill] ?? 0)

        let rawBonus = MuscleMemory.bonus(
            baseXP: baseXPForMuscleMemory, total: preTotal, peakLevel: prePeakLevel,
            rules: muscleMemoryRules
        )
        let bonus = rawBonus * energyFactorForMuscleMemory

        earnedXP[skill, default: 0] += finalXP
        if bonus > 0 {
            muscleMemoryXP[skill, default: 0] += bonus
        }
        // A session that happened resets grace even before its Energy
        // outcome resolves (or, for a frozen entry, regardless of `P`/Energy
        // never having applied) — the decay rules governing the *next* gap
        // are this entry's own stamped version, never a global default.
        lastFedAt[skill] = occurredAt
        lastFedVersion[skill] = scoringVersion

        if finalXP != 0 {
            xpEvents.append(ProjectedXPEvent(
                workoutID: workoutID, skill: skill, xp: finalXP, kind: .earned, occurredAt: occurredAt
            ))
        }
        if bonus > 0 {
            muscleMemoryEvents.append(ProjectedMuscleMemoryEvent(
                workoutID: workoutID, skill: skill, xpBonus: bonus, occurredAt: occurredAt
            ))
        }
    }

    /// `earned + muscleMemory - decayed`, floored at zero — `SkillTotals
    /// .total`'s formula with `granted` fixed at zero, computed from the
    /// fold's running state rather than through a `SkillTotals` instance so
    /// callers never pay for constructing one just to read a number.
    private func total(for skill: Skill) -> Double {
        let raw = (earnedXP[skill] ?? 0) + (muscleMemoryXP[skill] ?? 0) - (decayedXP[skill] ?? 0)
        guard raw.isFinite, !raw.isNaN else { return 0 }
        return max(0, raw)
    }

    private func levelForXP(_ xp: Double) -> Int {
        let maximumXP = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        guard xp.isFinite, xp > 0 else { return LevelCurve.minimumLevel }
        guard xp < maximumXP else { return LevelCurve.maximumLevel }
        return LevelCurve.level(forXP: Int(xp.rounded(.down)))
    }

    // MARK: Decay

    /// Advances `skill`'s decay from wherever it last stopped through
    /// `upTo`, appending one `ProjectedDecayEvent` per UTC day past grace —
    /// mirroring `SQLiteSkillDecayStore`'s private `evaluateOneSkill`
    /// exactly, including its per-day checkpoint rule (every day but the
    /// last evaluated at its own end; the last evaluated at `upTo` itself,
    /// since it may be only partway through), so the two are byte-for-byte
    /// identical for the same gap
    /// (`ProjectionTests.decayEventsMatchTheNightlyService`).
    ///
    /// This is also ruling 1's interleaving: called with `upTo` set to the
    /// *next* entry's `occurredAt` before that entry's own level (for `P`)
    /// or total (for muscle memory) is read, so both are read against a
    /// skill that has already decayed up to — and including, at that exact
    /// instant — the day the entry happens on. The one call after the loop
    /// (`finishDecay`) then only ever covers days after the stream's last
    /// entry, never re-walking a day this function already covered.
    private mutating func advanceDecay(_ skill: Skill, upTo: Date) {
        guard let fedAt = lastFedAt[skill] else { return }
        let peakXP = earnedXP[skill] ?? 0
        guard peakXP.isFinite, peakXP > 0 else { return }
        guard let versionID = lastFedVersion[skill], let version = versions[versionID] else {
            return
        }
        let rules = version.decay.group(for: skill)

        let elapsedDaysNow = max(0, upTo.timeIntervalSince(fedAt) / Self.secondsPerDay)
        guard elapsedDaysNow > rules.graceDays else { return }

        let graceEndInstant = fedAt.addingTimeInterval(rules.graceDays * Self.secondsPerDay)
        let firstDayPastGrace = epochDay(graceEndInstant)
        let endDay = epochDay(upTo)

        let startDay = max(
            firstDayPastGrace, (lastEvaluatedDecayDay[skill].map { $0 + 1 }) ?? firstDayPastGrace
        )
        guard startDay <= endDay else { return }

        var decayedSoFar = decayedXP[skill] ?? 0
        for day in startDay...endDay {
            let checkpoint = day == endDay
                ? upTo
                : Date(timeIntervalSince1970: Double(day + 1) * Self.secondsPerDay)
            let currentTotal = max(0, peakXP - decayedSoFar)
            let amount = SkillDecay.amountToRemove(
                currentTotal: currentTotal,
                peakXP: peakXP,
                lastFedAt: fedAt,
                evaluatedAt: checkpoint,
                rules: rules
            )
            decayEventRows.append(
                ProjectedDecayEvent(skill: skill, evaluatedDay: day, xpRemoved: amount)
            )
            decayedSoFar += amount
            lastEvaluatedDecayDay[skill] = day
        }
        decayedXP[skill] = decayedSoFar
    }

    /// The post-fold pass: every skill's decay caught up from wherever the
    /// stream left it through `evaluateDecayThrough`. Ruling 1: "the
    /// post-fold pass then only covers days after the last entry" — true by
    /// construction, since `advanceDecay` never re-walks a day
    /// `lastEvaluatedDecayDay` already covers.
    mutating func finishDecay(through evaluateDecayThrough: Date) {
        for skill in Skill.allCases {
            advanceDecay(skill, upTo: evaluateDecayThrough)
        }
    }

    private func epochDay(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 / Self.secondsPerDay).rounded(.down))
    }

    // MARK: Output

    func state() -> ProjectionState {
        let totals = Skill.allCases.reduce(into: [Skill: SkillTotals]()) { result, skill in
            result[skill] = SkillTotals(
                skill: skill,
                earned: earnedXP[skill] ?? 0,
                granted: 0,
                decayed: decayedXP[skill] ?? 0,
                muscleMemory: muscleMemoryXP[skill] ?? 0
            )
        }
        return ProjectionState(
            xpEvents: xpEvents,
            muscleMemoryEvents: muscleMemoryEvents,
            setXP: setXPRows,
            decayEvents: decayEventRows,
            rollingBests: rollingBests,
            movePointAwards: movePointAwards,
            totals: totals
        )
    }
}
