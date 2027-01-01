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
/// `(occurredAt, energyFloorRank, id, typeOrder)` order, which `replay` establishes itself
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
        case invalidEntry
    }

    /// A chronological, append-only projection for calibration and other
    /// callers that already own an ordered source stream. It retains the
    /// fold's running state, rather than repeatedly replaying a prefix. If
    /// an `append` throws, discard this accumulator: deeper scoring
    /// validation can have advanced part of the fold before it reports its
    /// error, so neither its subsequent snapshots nor its non-throwing
    /// current-state accessors are defined after that point.
    public struct Accumulator {
        private var fold: Fold
        private var lastEntry: ProjectionEntry?
        private let versions: [Int: ScoringVersion]

        public init(versions: [Int: ScoringVersion], captureWorkoutID: String? = nil) {
            self.versions = versions
            fold = Fold(versions: versions, captureWorkoutID: captureWorkoutID)
        }

        /// Atrophy's manual pause, as effective intervals
        /// (`SkillDecay.effectiveIntervals`): stretches during which no
        /// skill's decay clock advances. Set before folding so the
        /// interleaved decay a later entry reads against honours them too.
        public var decayPauses: [SkillDecay.PauseInterval] {
            get { fold.decayPauses }
            set { fold.decayPauses = newValue }
        }

        /// The fading speeds this player has had, in date order
        /// (`SkillDecay.SpeedChange`). Set before folding, like the pauses.
        public var decaySpeeds: [SkillDecay.SpeedChange] {
            get { fold.decaySpeeds }
            set { fold.decaySpeeds = newValue }
        }

        /// From when a level lost is noted. Nil notes none.
        public var levelFallsSince: Date? {
            get { fold.levelFallsSince }
            set { fold.levelFallsSince = newValue }
        }

        /// Whether every change to a skill's XP is kept, for `ProjectionState.bestsHeld`.
        public var keepsXPChanges: Bool {
            get { fold.xpChanges != nil }
            set { fold.xpChanges = newValue ? fold.xpChanges ?? [] : nil }
        }

        /// Folds one source row. Entries must be supplied in non-decreasing
        /// `(occurredAt, energyFloorRank, id, typeOrder)` order; batch callers should use
        /// `Projection.replay`, which establishes that order itself. If this
        /// method throws, discard the accumulator rather than trying another
        /// append or reading its state.
        public mutating func append(_ entry: ProjectionEntry) throws {
            guard entry.occurredAt.timeIntervalSince1970.isFinite, !entry.id.isEmpty else {
                throw Error.invalidEntry
            }
            if let lastEntry, entry.precedes(lastEntry) {
                throw Error.invalidEntry
            }

            switch entry {
            case .workout(let workout):
                guard versions[workout.scoringVersion] != nil else {
                    throw Error.unsupportedScoringVersion(workout.scoringVersion)
                }
            case .derivedAward(let award):
                guard versions[award.scoringVersion] != nil else {
                    throw Error.unsupportedScoringVersion(award.scoringVersion)
                }
            case .grant:
                break
            }

            switch entry {
            case .workout(let workout):
                try fold.apply(workout: workout)
            case .derivedAward(let award):
                try fold.apply(derivedAward: award)
            case .grant(let grant):
                try fold.apply(grant: grant)
            }
            lastEntry = entry
        }

        /// Materialises a report at an explicit instant. Decay evaluation is
        /// performed on a copy, leaving this accumulator ready to append its
        /// next chronological row.
        public func snapshot(evaluateDecayThrough: Date) throws -> ProjectionState {
            guard evaluateDecayThrough.timeIntervalSince1970.isFinite else { throw Error.invalidEntry }
            var snapshot = fold
            snapshot.finishDecay(through: evaluateDecayThrough)
            let state = snapshot.state(at: evaluateDecayThrough)
            try WorkoutScoring.validate(totals: state.totals)
            return state
        }

        /// The totals held by the live fold, before a report-time decay pass.
        public var currentTotals: [Skill: SkillTotals] { fold.currentTotals() }

        /// The rolling exercise bests held by the live fold.
        public var rollingBests: [String: LiftingXP.RollingBest] { fold.rollingBests }

        /// The latest base-XP row emitted by a workout or derived award.
        public var lastBaseAward: ProjectedBaseAward? { fold.baseAwards.last }

        /// The latest Move Points row emitted by a workout or derived award.
        public var lastMovePointAward: ProjectedMovePointAward? { fold.movePointAwards.last }

        /// The most recent non-frozen workout calculation, retained so a
        /// calibration runner can inspect its ordered inputs without scoring
        /// the workout a second time.
        public var lastWorkoutScoringResult: WorkoutScoring.Result? { fold.lastWorkoutScoringResult }

        /// Reads effective totals at a supplied instant without materialising
        /// any report rows or replaying the append-only prefix.
        public func totals(evaluateDecayThrough: Date) throws -> [Skill: SkillTotals] {
            guard evaluateDecayThrough.timeIntervalSince1970.isFinite else { throw Error.invalidEntry }
            var projected = fold
            // `finishDecay` appends rows. Dropping only that output array
            // first prevents a per-event dated-total request from copying the
            // accumulated report history under copy-on-write.
            projected.decayEventRows = []
            projected.finishDecay(through: evaluateDecayThrough)
            let totals = projected.currentTotals()
            try WorkoutScoring.validate(totals: totals)
            return totals
        }
    }

    /// Folds `stream` into the state every projection table is materialised
    /// from.
    ///
    /// - Parameters:
    ///   - stream: Every workout and derived award for one user, in any
    ///     order — `replay` sorts by `(occurredAt, energyFloorRank, id, typeOrder)` itself.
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
        evaluateDecayThrough: Date,
        decayPauses: [SkillDecay.PauseInterval] = [],
        decaySpeeds: [SkillDecay.SpeedChange] = [],
        captureWorkoutID: String? = nil,
        levelFallsSince: Date? = nil
    ) throws -> ProjectionState {
        guard evaluateDecayThrough.timeIntervalSince1970.isFinite else { throw Error.invalidEntry }
        return try folded(stream: stream, versions: versions, decayPauses: decayPauses, decaySpeeds: decaySpeeds,
                          captureWorkoutID: captureWorkoutID, levelFallsSince: levelFallsSince)
            .snapshot(evaluateDecayThrough: evaluateDecayThrough)
    }

    /// `replay` before its last step, for a caller that also asks what more training would do.
    public static func folded(
        stream: [ProjectionEntry],
        versions: [Int: ScoringVersion],
        decayPauses: [SkillDecay.PauseInterval] = [],
        decaySpeeds: [SkillDecay.SpeedChange] = [],
        captureWorkoutID: String? = nil,
        levelFallsSince: Date? = nil,
        keepsXPChanges: Bool = false
    ) throws -> Accumulator {
        let sorted = stream.sorted { lhs, rhs in
            lhs.precedes(rhs)
        }

        var accumulator = Accumulator(versions: versions, captureWorkoutID: captureWorkoutID)
        accumulator.decayPauses = decayPauses
        accumulator.decaySpeeds = decaySpeeds
        accumulator.levelFallsSince = levelFallsSince
        accumulator.keepsXPChanges = keepsXPChanges

        for entry in sorted {
            try accumulator.append(entry)
        }

        return accumulator
    }
}

// MARK: - Stream entries

/// One row of the raw stream `Projection.replay` folds. Sorted by
/// `(occurredAt, energyFloorRank, id, typeOrder)` before folding, so the array's own order never matters.
public enum ProjectionEntry: Sendable, Equatable {
    case workout(WorkoutEntry)
    case derivedAward(DerivedAwardEntry)
    case grant(GrantedXPEntry)

    public func precedes(_ other: ProjectionEntry) -> Bool {
        (occurredAt, energyFloorRank, id, typeOrder) < (other.occurredAt, other.energyFloorRank, other.id, other.typeOrder)
    }

    public var id: String {
        switch self {
        case .workout(let entry): entry.id
        case .derivedAward(let entry): entry.id
        case .grant(let entry): entry.id
        }
    }

    public var occurredAt: Date {
        switch self {
        case .workout(let entry): entry.occurredAt
        case .derivedAward(let entry): entry.occurredAt
        case .grant(let entry): entry.occurredAt
        }
    }

    private var energyFloorRank: Int {
        if case .grant(let grant) = self, grant.isEnergyFloor { return 1 }
        return 0
    }

    var typeOrder: Int {
        switch self { case .grant: 0; case .derivedAward: 1; case .workout: 2 }
    }
}

/// Immutable lamps/world grants participate in the dated running state but
/// are never regraded or emitted as replacement rows.
public struct GrantedXPEntry: Sendable, Equatable {
    public let id: String
    public let occurredAt: Date
    public let xpBySkill: [Skill: Double]

    public let isEnergyFloor: Bool

    public init(id: String, occurredAt: Date, xpBySkill: [Skill: Double], isEnergyFloor: Bool = false) {
        self.id = id; self.occurredAt = occurredAt; self.xpBySkill = xpBySkill
        self.isEnergyFloor = isEnergyFloor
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
    /// Immutable surprise-weekend factor. Legacy entries default to neutral.
    public let trainingMultiplier: Double
    /// Immutable comeback factor, kept apart so a receipt can name each.
    public let comebackMultiplier: Double
    /// What a drink left waiting for this workout (`ItemDrinking`), fixed when
    /// it was first scored. It raises the award's lifting XP only.
    public let drinkMultiplier: Double
    /// The dated mass used for both effective bodyweight load and S.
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
    public let modifiersByExerciseID: [String: [Skill: Double]]
    public let sourceCoordinatesByExerciseID: [String: [WorkoutSetCoordinate]]

    public init(
        id: String,
        occurredAt: Date,
        scoringVersion: Int,
        exercises: [LiftingXP.Exercise],
        energyMultiplier: Double?,
        bodyMassKilograms: Double?,
        deleted: Bool,
        frozen: FrozenWorkoutRecord? = nil,
        modifiersByExerciseID: [String: [Skill: Double]] = [:],
        sourceCoordinatesByExerciseID: [String: [WorkoutSetCoordinate]] = [:],
        trainingMultiplier: Double = 1,
        comebackMultiplier: Double = 1,
        drinkMultiplier: Double = 1
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.scoringVersion = scoringVersion
        self.exercises = exercises
        self.energyMultiplier = energyMultiplier
        self.trainingMultiplier = trainingMultiplier
        self.comebackMultiplier = comebackMultiplier
        self.drinkMultiplier = drinkMultiplier
        self.bodyMassKilograms = bodyMassKilograms
        self.deleted = deleted
        self.frozen = frozen
        self.modifiersByExerciseID = modifiersByExerciseID
        self.sourceCoordinatesByExerciseID = sourceCoordinatesByExerciseID
    }
}

/// A frozen workout's recorded scoring, carried verbatim: the fold does not
/// reprice P or muscle memory. Source XP and bonuses remain pre-Energy;
/// only the running totals apply the recorded Energy multiplier.
public struct FrozenWorkoutRecord: Sendable, Equatable {
    /// The workout's recorded `workout_set_xp` rows, re-emitted unchanged.
    public let setXP: [FrozenSetXP]
    public let xpBySkill: [Skill: Double]
    public let rawMuscleMemoryBonus: [Skill: Double]
    public let baseXPBeforeP: Double?
    public let unmodifiedBaseXP: Double?

    public init(setXP: [FrozenSetXP]) {
        self.setXP = setXP
        self.xpBySkill = setXP.reduce(into: [:]) { $0[$1.skill, default: 0] += $1.xp }
        self.rawMuscleMemoryBonus = [:]
        self.baseXPBeforeP = self.xpBySkill.total
        self.unmodifiedBaseXP = nil
    }

    public init(setXP: [FrozenSetXP], xpBySkill: [Skill: Double], rawMuscleMemoryBonus: [Skill: Double],
                baseXPBeforeP: Double?, unmodifiedBaseXP: Double?) {
        self.setXP = setXP
        self.xpBySkill = xpBySkill
        self.rawMuscleMemoryBonus = rawMuscleMemoryBonus
        self.baseXPBeforeP = baseXPBeforeP
        self.unmodifiedBaseXP = unmodifiedBaseXP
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
    /// Stage 4 addendum Task A3: a Hevy-founded activity takes its workout's
    /// Energy tier and keeps it through links (owner decision 1); a
    /// Health-founded activity, and every legacy Health-sourced derived
    /// award, stays at the neutral `1`. `nil` means pending, exactly as a
    /// workout's own `energyMultiplier` does: credited as zero, and no Move
    /// Points, until the Hevy workout's Energy outcome turns terminal.
    public let energyMultiplier: Double?
    /// Immutable surprise-weekend factor. Legacy entries default to neutral.
    public let trainingMultiplier: Double
    /// Immutable comeback factor, kept apart so a receipt can name each.
    public let comebackMultiplier: Double
    /// What the player had on when it was first recorded, in its slots. What
    /// they put on afterwards never reaches back to it.
    public let worn: [WornSlot: ItemID]
    /// Nil for a mindful sitting, and for an award from before activities.
    public let activity: ActivityType?

    public init(
        id: String,
        occurredAt: Date,
        scoringVersion: Int,
        xpBySkill: [Skill: Double],
        source: String,
        energyMultiplier: Double? = 1,
        trainingMultiplier: Double = 1,
        comebackMultiplier: Double = 1,
        worn: [WornSlot: ItemID] = [:],
        activity: ActivityType? = nil
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.scoringVersion = scoringVersion
        self.xpBySkill = xpBySkill
        self.source = source
        self.energyMultiplier = energyMultiplier
        self.trainingMultiplier = trainingMultiplier
        self.comebackMultiplier = comebackMultiplier
        self.worn = worn
        self.activity = activity
    }
}

// MARK: - Projected rows

/// The `xp_event` source row: progression includes P and excludes Energy.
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

/// The raw `muscle_memory_event` row, priced before P and Energy. The
/// persistence reader applies Energy exactly once, including pending zero.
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
    public enum CoordinateSpace: Sendable, Equatable { case source, adapted }
    public let coordinateSpace: CoordinateSpace
    public var coordinate: WorkoutSetCoordinate { .init(exerciseIndex: exerciseIndex, setIndex: setIndex) }

    public init(
        workoutID: String, exerciseIndex: Int, setIndex: Int, skill: Skill, xp: Double,
        coordinateSpace: CoordinateSpace = .adapted
    ) {
        self.workoutID = workoutID
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
        self.skill = skill
        self.xp = xp
        self.coordinateSpace = coordinateSpace
    }
}

/// The `skill_decay_event` row this fold would write: one skill, one UTC
/// calendar day past grace, and the XP Atrophy removed that day.
public struct ProjectedDecayEvent: Sendable, Equatable {
    public let skill: Skill
    public let evaluatedDay: Int
    public let xpRemoved: Double
    public let occurredAt: Date?

    public init(skill: Skill, evaluatedDay: Int, xpRemoved: Double, occurredAt: Date? = nil) {
        self.skill = skill
        self.evaluatedDay = evaluatedDay
        self.xpRemoved = xpRemoved
        self.occurredAt = occurredAt
    }
}

/// One level a skill lost to atrophy, noted only for a caller that asks.
public struct ProjectedLevelFall: Sendable, Equatable {
    public let skill: Skill
    public let evaluatedDay: Int
    /// The level lost.
    public let level: Int
    public let lastFedAt: Date
}

public struct ProjectedSetState: Sendable, Equatable {
    public let workoutID: String
    public let coordinate: WorkoutSetCoordinate
    public let isScored: Bool
    public let message: String?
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

public struct ProjectedBaseAward: Sendable, Equatable {
    public let workoutID: String
    public let baseXPBeforeP: Double?
    public let unmodifiedBaseXP: Double?
    /// What this workout's outfit find is judged on. Nil unless its scoring
    /// version is gear-led.
    public var outfitFindBasis: OutfitFindBasis? = nil
    /// What an activity's skills were graded at, for its receipt to name. Nil
    /// for a workout, whose calculation receipt keeps its own.
    public var gradedLevels: [Skill: GradedLevel]? = nil
}

/// Everything one call to `Projection.replay` produces.
/// Optional observation from the authoritative fold, before crediting this workout.
/// Captured only on request; replay and scoring semantics are unchanged.
public struct WorkoutCalculationTrace: Sendable, Equatable {
    public let workout: WorkoutEntry
    public let exercises: [LiftingXP.Exercise]
    public let totalsBefore: [Skill: SkillTotals]
    public let result: WorkoutScoring.Result
}

public struct ProjectionState: Sendable, Equatable {
    public let workoutCalculation: WorkoutCalculationTrace?
    public let xpEvents: [ProjectedXPEvent]
    public let muscleMemoryEvents: [ProjectedMuscleMemoryEvent]
    public let setXP: [ProjectedSetXP]
    public let decayEvents: [ProjectedDecayEvent]
    /// Levels lost after `levelFallsSince`, oldest first. Empty unless that was given.
    public let levelFalls: [ProjectedLevelFall]
    /// Up to and including now. Nil unless the changes were kept.
    public let bestsHeld: HeadlineNumbers.BestsHeld?
    public let rollingBests: [String: LiftingXP.RollingBest]
    public let movePointAwards: [ProjectedMovePointAward]
    public let baseAwards: [ProjectedBaseAward]
    public let setStates: [ProjectedSetState]
    /// Every skill's effective totals, including the immutable dated grants.
    public let totals: [Skill: SkillTotals]
    /// Observed grace ends from this fold's last-fed version and effective pauses.
    /// This does not change the fold or emit any ledger rows.
    public let decayStartsAt: [Skill: Date]
    /// When each skill next loses a level if it goes untrained. Absent for one
    /// that cannot fall, and before the player's first fading speed.
    public let dropDates: [Skill: [Date]]

    public init(
        xpEvents: [ProjectedXPEvent],
        muscleMemoryEvents: [ProjectedMuscleMemoryEvent],
        setXP: [ProjectedSetXP],
        decayEvents: [ProjectedDecayEvent],
        rollingBests: [String: LiftingXP.RollingBest],
        movePointAwards: [ProjectedMovePointAward],
        totals: [Skill: SkillTotals],
        baseAwards: [ProjectedBaseAward] = [],
        setStates: [ProjectedSetState] = [],
        workoutCalculation: WorkoutCalculationTrace? = nil,
        decayStartsAt: [Skill: Date] = [:],
        dropDates: [Skill: [Date]] = [:],
        levelFalls: [ProjectedLevelFall] = [],
        bestsHeld: HeadlineNumbers.BestsHeld? = nil
    ) {
        self.levelFalls = levelFalls
        self.bestsHeld = bestsHeld
        self.xpEvents = xpEvents
        self.muscleMemoryEvents = muscleMemoryEvents
        self.setXP = setXP
        self.decayEvents = decayEvents
        self.rollingBests = rollingBests
        self.movePointAwards = movePointAwards
        self.totals = totals
        self.baseAwards = baseAwards
        self.setStates = setStates
        self.workoutCalculation = workoutCalculation
        self.decayStartsAt = decayStartsAt
        self.dropDates = dropDates
    }
}

// MARK: - The fold itself

/// The fold's running state, private to this file. A `struct` rather than a
/// class purely for value semantics during development; `replay` owns the
/// only instance and mutates it in place across one pass over the sorted
/// stream.
private struct Fold {
    let versions: [Int: ScoringVersion]
    var captureWorkoutID: String? = nil
    var workoutCalculation: WorkoutCalculationTrace?
    /// Effective pause intervals (see `Projection.Accumulator.decayPauses`).
    var decayPauses: [SkillDecay.PauseInterval] = []
    var decaySpeeds: [SkillDecay.SpeedChange] = []

    // Effective earned + granted determines the peak, independently of MM.
    var earnedXP: [Skill: Double] = [:]
    var grantedXP: [Skill: Double] = [:]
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
    /// The instant each skill's fading has been taken up to.
    var fadedThrough: [Skill: Date] = [:]

    var rollingBests: [String: LiftingXP.RollingBest] = [:]

    var xpEvents: [ProjectedXPEvent] = []
    var muscleMemoryEvents: [ProjectedMuscleMemoryEvent] = []
    var setXPRows: [ProjectedSetXP] = []
    var decayEventRows: [ProjectedDecayEvent] = []
    var levelFallsSince: Date?
    var levelFalls: [ProjectedLevelFall] = []
    var xpChanges: [HeadlineNumbers.XPChange]?
    var movePointAwards: [ProjectedMovePointAward] = []
    var baseAwards: [ProjectedBaseAward] = []
    var setStates: [ProjectedSetState] = []
    var lastWorkoutScoringResult: WorkoutScoring.Result?

    private static let secondsPerDay: Double = 86_400

    // MARK: Workout entries

    mutating func apply(workout: WorkoutEntry) throws {
        lastWorkoutScoringResult = nil
        guard let version = versions[workout.scoringVersion] else {
            throw Projection.Error.unsupportedScoringVersion(workout.scoringVersion)
        }
        guard !workout.deleted else { return }
        if let energy = workout.energyMultiplier {
            guard energy.isFinite, energy >= 0 else { throw Projection.Error.invalidEntry }
        }
        guard [1.0, BonusWeekend.multiplier].contains(workout.trainingMultiplier),
              [1.0, Comeback.multiplier].contains(workout.comebackMultiplier),
              workout.drinkMultiplier.isFinite, workout.drinkMultiplier >= 1 else { throw Projection.Error.invalidEntry }
        func factor(_ skill: Skill) -> Double {
            workout.trainingMultiplier * workout.comebackMultiplier * (skill.isLifting ? workout.drinkMultiplier : 1)
        }
        let energy = workout.energyMultiplier ?? 0
        let touched = Set(workout.exercises.flatMap { $0.attribution.map(\.skill) })
            .union(workout.frozen?.xpBySkill.keys.map { $0 } ?? [])
            .union(workout.frozen?.rawMuscleMemoryBonus.keys.map { $0 } ?? [])
        for skill in touched.sorted(by: { $0.rawValue < $1.rawValue }) {
            advanceDecay(skill, upTo: workout.occurredAt)
        }
        let exercises = workout.exercises.map { exercise in
            LiftingXP.Exercise(id: exercise.id, sets: exercise.sets, attribution: exercise.attribution,
                               rollingBest: rollingBests[exercise.id])
        }
        let base: Double?
        let unmodified: Double?
        var geared: Double?
        if let frozen = workout.frozen {
            guard frozen.xpBySkill.values.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  frozen.rawMuscleMemoryBonus.values.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  frozen.setXP.allSatisfy({ $0.xp.isFinite && $0.xp >= 0 && $0.exerciseIndex >= 0 && $0.setIndex >= 0 })
            else { throw Projection.Error.invalidEntry }
            let bestResult = try LiftingXP.calculate(exercises: exercises, at: workout.occurredAt, constants: version.lifting)
            rollingBests.merge(bestResult.rollingBestsByExerciseID) { _, new in new }
            for skill in Set(frozen.xpBySkill.keys).union(frozen.rawMuscleMemoryBonus.keys).sorted(by: { $0.rawValue < $1.rawValue }) {
                credit(skill: skill, progressionBeforeEnergy: frozen.xpBySkill[skill],
                       rawBonus: frozen.rawMuscleMemoryBonus[skill] ?? 0, energy: energy,
                       workoutID: workout.id, occurredAt: workout.occurredAt, scoringVersion: version.id)
            }
            setXPRows += frozen.setXP.map {
                ProjectedSetXP(workoutID: workout.id, exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex,
                               skill: $0.skill, xp: $0.xp, coordinateSpace: .source)
            }
            base = frozen.baseXPBeforeP
            unmodified = frozen.unmodifiedBaseXP
        } else {
            let result = try WorkoutScoring.calculate(
                exercises: exercises, at: workout.occurredAt, version: version,
                totalsBefore: currentTotals(), bodyMassKilograms: workout.bodyMassKilograms,
                modifiersByExerciseID: workout.modifiersByExerciseID,
                // Only a lifting skill can be neglected, so a drink counts. Pending
                // Energy is graded as normal until it is known.
                creditedMultiplier: workout.trainingMultiplier * workout.comebackMultiplier * workout.drinkMultiplier
                    * (workout.energyMultiplier ?? 1)
            )
            lastWorkoutScoringResult = result
            if captureWorkoutID == workout.id {
                workoutCalculation = WorkoutCalculationTrace(workout: workout, exercises: exercises,
                    totalsBefore: currentTotals(), result: result)
            }
            rollingBests.merge(result.progressionBeforeEnergy.rollingBestsByExerciseID) { _, new in new }
            for skill in result.progressionBeforeEnergy.xpBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                credit(skill: skill, progressionBeforeEnergy: result.progressionBeforeEnergy.xpBySkill[skill].map { $0 * factor(skill) },
                       rawBonus: (result.rawMuscleMemoryBonus[skill] ?? 0) * factor(skill), energy: energy,
                       workoutID: workout.id, occurredAt: workout.occurredAt, scoringVersion: version.id)
            }
            let positions = Dictionary(uniqueKeysWithValues: workout.exercises.enumerated().map { ($1.id, $0) })
            for row in result.progressionBeforeEnergy.setResults {
                let source = workout.sourceCoordinatesByExerciseID[row.exerciseID]
                    .flatMap { $0.indices.contains(row.setIndex) ? $0[row.setIndex] : nil }
                if let source {
                    setStates.append(ProjectedSetState(workoutID: workout.id, coordinate: source,
                                                        isScored: row.isScored, message: row.message))
                }
                for skill in row.xpBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                    setXPRows.append(ProjectedSetXP(
                        workoutID: workout.id, exerciseIndex: source?.exerciseIndex ?? positions[row.exerciseID]!,
                        setIndex: source?.setIndex ?? row.setIndex, skill: skill, xp: row.xpBySkill[skill]! * factor(skill),
                        coordinateSpace: source == nil ? .adapted : .source
                    ))
                }
            }
            base = result.journeyBaseXP
            unmodified = result.unmodified.xpBySkill.total
            if version.gearLed != nil { geared = result.gearedXP }
        }
        for value in [base, unmodified, geared].compactMap({ $0 }) {
            guard value.isFinite, value >= 0 else { throw Projection.Error.invalidEntry }
        }
        baseAwards.append(ProjectedBaseAward(
            workoutID: workout.id, baseXPBeforeP: base, unmodifiedBaseXP: unmodified,
            outfitFindBasis: geared.map { .init(gearedXP: $0, bestLiftingLevel: bestLiftingLevel()) }
        ))
        if let base, let energy = workout.energyMultiplier {
            movePointAwards.append(ProjectedMovePointAward(
                workoutID: workout.id, movePoints: Journey.movePoints(baseSessionXP: base, multiplier: energy)
            ))
        }
    }

    mutating func apply(derivedAward award: DerivedAwardEntry) throws {
        guard let version = versions[award.scoringVersion] else {
            throw Projection.Error.unsupportedScoringVersion(award.scoringVersion)
        }
        if let multiplier = award.energyMultiplier {
            guard multiplier.isFinite, multiplier >= 0 else { throw Projection.Error.invalidEntry }
        }
        guard [1.0, BonusWeekend.multiplier].contains(award.trainingMultiplier),
              [1.0, Comeback.multiplier].contains(award.comebackMultiplier) else { throw Projection.Error.invalidEntry }
        let factor = award.trainingMultiplier * award.comebackMultiplier
        let energy = award.energyMultiplier ?? 0
        for skill in award.xpBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            advanceDecay(skill, upTo: award.occurredAt)
        }
        let before = currentTotals()
        let graded = try WorkoutScoring.grade(
            baseXPBySkill: award.xpBySkill, version: version, totalsBefore: before,
            creditedMultiplier: factor * (award.energyMultiplier ?? 1),
            gear: version.gearMultipliers(worn: award.worn, activity: award.activity, totalsBefore: before))
        for skill in graded.progressionBeforeEnergy.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            credit(skill: skill, progressionBeforeEnergy: graded.progressionBeforeEnergy[skill].map { $0 * factor },
                   rawBonus: (graded.rawMuscleMemoryBonus[skill] ?? 0) * factor, energy: energy,
                   workoutID: award.id, occurredAt: award.occurredAt, scoringVersion: version.id)
        }
        let base = award.xpBySkill.total
        baseAwards.append(ProjectedBaseAward(workoutID: award.id, baseXPBeforeP: base, unmodifiedBaseXP: base,
                                             gradedLevels: graded.levels))
        if award.energyMultiplier != nil {
            movePointAwards.append(ProjectedMovePointAward(workoutID: award.id, movePoints: Journey.movePoints(baseSessionXP: base, multiplier: energy)))
        }
    }

    mutating func apply(grant: GrantedXPEntry) throws {
        guard grant.xpBySkill.values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw Projection.Error.invalidEntry }
        for skill in grant.xpBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            advanceDecay(skill, upTo: grant.occurredAt)
            grantedXP[skill, default: 0] += grant.xpBySkill[skill]!
            xpChanges?.append(.init(at: grant.occurredAt, skill: skill, xp: grant.xpBySkill[skill]!))
        }
    }

    /// Persist the source amounts while crediting only their effective value.
    /// Pending source rows still reset training grace, as the SQL reader does.
    private mutating func credit(
        skill: Skill, progressionBeforeEnergy: Double?, rawBonus: Double, energy: Double,
        workoutID: String, occurredAt: Date, scoringVersion: Int
    ) {
        if let progressionBeforeEnergy {
            earnedXP[skill, default: 0] += progressionBeforeEnergy * energy
            xpChanges?.append(.init(at: occurredAt, skill: skill, xp: progressionBeforeEnergy * energy))
            xpEvents.append(ProjectedXPEvent(workoutID: workoutID, skill: skill, xp: progressionBeforeEnergy,
                                             kind: .earned, occurredAt: occurredAt))
            lastFedAt[skill] = occurredAt
            lastFedVersion[skill] = scoringVersion
        }
        if rawBonus > 0 {
            muscleMemoryXP[skill, default: 0] += rawBonus * energy
            xpChanges?.append(.init(at: occurredAt, skill: skill, xp: rawBonus * energy))
            muscleMemoryEvents.append(ProjectedMuscleMemoryEvent(workoutID: workoutID, skill: skill,
                                                                  xpBonus: rawBonus, occurredAt: occurredAt))
        }
    }

    fileprivate func currentTotals() -> [Skill: SkillTotals] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { skill in
            (skill, SkillTotals(skill: skill, earned: earnedXP[skill] ?? 0, granted: grantedXP[skill] ?? 0,
                               decayed: decayedXP[skill] ?? 0, muscleMemory: muscleMemoryXP[skill] ?? 0))
        })
    }

    private func total(for skill: Skill) -> Double {
        currentTotals()[skill]!.total
    }

    private func bestLiftingLevel() -> Int {
        currentTotals().values.filter(\.skill.isLifting).map(\.peakLevel).max() ?? LevelCurve.minimumLevel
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
    /// using the canonical per-day checkpoint rule (every day but the
    /// last evaluated at its own end; the last evaluated at `upTo` itself,
    /// since it may be only partway through), so the two are byte-for-byte
    /// identical for the same raw history and instant. The nightly SQLite
    /// store materializes this fold instead of freezing prior partial days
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
        let peakXP = (earnedXP[skill] ?? 0) + (grantedXP[skill] ?? 0)
        guard peakXP.isFinite, peakXP > 0 else { return }
        guard let versionID = lastFedVersion[skill], let version = versions[versionID] else {
            return
        }
        let rules = version.decay.group(for: skill)

        // Atrophy's manual pause and the chosen speed both decide when the
        // wait ends, and both count again at every checkpoint below: the same
        // arithmetic `legacyDecayPlan` applies, so the two still write
        // byte-identical rows for the same history.
        let fadingStartsAt = SkillDecay.fadingStartsAt(
            lastFedAt: fedAt, base: rules, speeds: decaySpeeds, pausedIntervals: decayPauses
        )
        guard fadingStartsAt < upTo else { return }
        let firstDayPastGrace = epochDay(fadingStartsAt)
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
            let amount = SkillDecay.amountToRemove(
                peakXP: peakXP,
                decayedXP: decayedSoFar,
                muscleMemoryXP: muscleMemoryXP[skill] ?? 0,
                lastFedAt: fedAt,
                from: max(fedAt, fadedThrough[skill] ?? fedAt),
                to: checkpoint,
                base: rules,
                speeds: decaySpeeds,
                pausedIntervals: decayPauses
            )
            decayEventRows.append(
                ProjectedDecayEvent(skill: skill, evaluatedDay: day, xpRemoved: amount, occurredAt: checkpoint)
            )
            if let levelFallsSince, amount > 0, checkpoint > levelFallsSince {
                let held = peakXP + (muscleMemoryXP[skill] ?? 0) - decayedSoFar
                // One for each level, so that a day read twice names the first the same.
                for level in stride(from: SkillTotals.level(forTotal: held), to: SkillTotals.level(forTotal: held - amount), by: -1) {
                    levelFalls.append(ProjectedLevelFall(skill: skill, evaluatedDay: day, level: level, lastFedAt: fedAt))
                }
            }
            decayedSoFar += amount
            if amount > 0 { xpChanges?.append(.init(at: checkpoint, skill: skill, xp: -amount)) }
            lastEvaluatedDecayDay[skill] = day
            fadedThrough[skill] = checkpoint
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

    private func rulesInForce(for skill: Skill, at date: Date) -> SkillDecay.GroupRules? {
        guard let id = lastFedVersion[skill], let version = versions[id] else { return nil }
        return SkillDecay.rules(at: date, base: version.decay.group(for: skill), speeds: decaySpeeds)
    }

    private func epochDay(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 / Self.secondsPerDay).rounded(.down))
    }

    // MARK: Output

    func state(at date: Date) -> ProjectionState {
        let totals = Skill.allCases.reduce(into: [Skill: SkillTotals]()) { result, skill in
            result[skill] = SkillTotals(
                skill: skill,
                earned: earnedXP[skill] ?? 0,
                granted: grantedXP[skill] ?? 0,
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
            totals: totals,
            baseAwards: baseAwards,
            setStates: setStates,
            workoutCalculation: workoutCalculation,
            decayStartsAt: lastFedAt.reduce(into: [:]) { dates, row in
                guard let rules = rulesInForce(for: row.key, at: date) else { return }
                dates[row.key] = SkillDecay.graceEndInstant(lastFedAt: row.value,
                    graceDays: rules.graceDays, pausedIntervals: decayPauses)
            },
            dropDates: lastFedAt.reduce(into: [:]) { dates, row in
                guard let first = decaySpeeds.first, first.startsAt <= date,
                      let rules = rulesInForce(for: row.key, at: date), let held = totals[row.key] else { return }
                dates[row.key] = SkillDecay.drops(currentTotal: held.total,
                    peakXP: held.earned + held.granted, lastFedAt: row.value, now: date, rules: rules, pausedIntervals: decayPauses)
            },
            levelFalls: levelFalls.sorted { $0.evaluatedDay < $1.evaluatedDay },
            // A skill's fading is only reached when it is next trained, so these are not in order yet.
            bestsHeld: xpChanges.map { changes in HeadlineNumbers.bestsHeld(changes.sorted { $0.at < $1.at }) }
        )
    }
}

extension Projection.Accumulator {
    /// A compact continuation for a private training simulation. Report rows,
    /// traces and the last exercise are outputs, never inputs to the next fold.
    /// The opening grant has a fading anchor but earns no XP or reward.
    struct TrainingCheckpoint: Codable, Sendable {
        struct Best: Codable, Sendable {
            let peak, reference: Double
            let date: Date
        }

        var earned, granted, memory, decayed: [Skill: Double]
        var fed, faded: [Skill: Date]
        var version, day: [Skill: Int]
        var bests: [String: Best]
    }

    init(checkpoint: TrainingCheckpoint) {
        self.init(versions: ScoringVersion.registry)
        fold.earnedXP = checkpoint.earned
        fold.grantedXP = checkpoint.granted
        fold.muscleMemoryXP = checkpoint.memory
        fold.decayedXP = checkpoint.decayed
        fold.lastFedAt = checkpoint.fed
        fold.fadedThrough = checkpoint.faded
        fold.lastFedVersion = checkpoint.version
        fold.lastEvaluatedDecayDay = checkpoint.day
        fold.rollingBests = checkpoint.bests.mapValues {
            .init(peak: $0.peak, referenceValue: $0.reference, lastObservation: $0.date)
        }
    }

    var trainingCheckpoint: TrainingCheckpoint {
        .init(earned: fold.earnedXP, granted: fold.grantedXP, memory: fold.muscleMemoryXP,
              decayed: fold.decayedXP, fed: fold.lastFedAt, faded: fold.fadedThrough,
              version: fold.lastFedVersion, day: fold.lastEvaluatedDecayDay,
              bests: fold.rollingBests.mapValues {
                  .init(peak: $0.peak, reference: $0.referenceValue, date: $0.lastObservation)
              })
    }
}
