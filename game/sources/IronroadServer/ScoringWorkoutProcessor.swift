import IronroadCore
import Foundation
import HevyKit
import Logging

/// The persistence operation a scored workout requires.
///
/// XP and rolling-best state describe the same calculation and must be
/// committed atomically in production. Keeping that operation in one protocol
/// prevents a successful XP append followed by a failed best update from
/// stranding the workout in a permanently unretryable half-state.
public protocol WorkoutScoreStore: Sendable {
    func reingestionContext(workoutID: String, causeKey: String, at: Date) async throws -> WorkoutReingestionContext?
    func replaceWorkout(_ workout: WorkoutDetailPayload, scoringVersion: Int, attribution: [Int: [Skill: Double]],
                        scoringInput: WorkoutScoringInput, expectedSourceRevision: Int, causeKey: String, at: Date) async throws -> ProjectionRunReceipt?
    func markDeleted(workoutID: String, causeKey: String, at: Date) async throws -> ProjectionRunReceipt?
    func scoringContext(workoutID: String, at date: Date, exerciseIDs: [String]) async throws -> WorkoutScoringContext
    /// The Energy rules and effort reference that price a new workout's debit.
    func recoveryEnergyCostContext(workoutID: String, startedAt: Date?, occurredAt: Date) async throws -> RecoveryEnergyCostContext
    func bests(
        forExerciseIDs ids: [String]
    ) async throws -> [String: LiftingXP.RollingBest]

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest]
    ) async throws

    /// Commits the immutable drill-down in the same transaction as its XP
    /// award where the concrete store supports it.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload
    ) async throws

    /// Commits the immutable Energy debit beside the workout trace. Production
    /// stores must keep this in the same transaction as XP, history and bests.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit
    ) async throws

    /// Current server-authoritative ownership and loadout. Scoring reads this
    /// inside its serialization gate so a newly equipped item affects the next
    /// workout calculation, never a workout already in flight.
    func equipmentState() async throws -> EquipmentStatePayload

    /// The worn pieces of `ladder` that count at the player's best-ever
    /// levels. Read in the same gate, and only while the gear engine is on.
    func wornOutfit(from ladder: OutfitLadder) async throws -> [WornOutfitPiece]

    /// What the barbell in the player's hands raises (`Barbells`), read as
    /// `wornOutfit` is and under the same switch.
    func wornBarbellBoosts() async throws -> [EquipmentXPBoost]

    /// Production persists every winning equipment roll beside the award,
    /// trace, Energy debit and rolling bests. A retry can therefore never
    /// mint any of them twice.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop]
    ) async throws

    /// Production persists each skill's pet roll in the same transaction as
    /// everything else, keyed by skill so a retry can never draw or mint one
    /// twice. Returns the skills whose pet was newly won by this commit, in
    /// `Skill.allCases` order, so the caller can log a win without a second
    /// read; a store that does not implement pets (the fallback below, and
    /// every existing test double) always returns an empty array.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double]
    ) async throws -> [Skill]

    /// Production persists the session drop table's roll (`it-drop-table`)
    /// in the same transaction as everything else, after the pet rows.
    /// Nothing here spends or reveals a drop early — that is
    /// `SessionDropStore`'s `open`, on a later, separate request. A store
    /// that does not implement session drops (the fallback below, and every
    /// existing test double) writes nothing and still returns the pet wins,
    /// unaffected.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll]
    ) async throws -> [Skill]

    /// Production also judges every one of the user's active clue scrolls
    /// against this workout and, on a win, issues a new one — both inside
    /// the same transaction as everything else (`it-quests`). `clueScrollRoll`
    /// is the extra unit roll drawn after the session table, but only when
    /// it won: the processor has already checked it against `ClueScrollRules
    /// .chance(baseWorkoutXP:)` using the same unmodified `baseWorkoutXP`
    /// every other roll reads, so equipment can never improve these odds
    /// either. `nil` on a losing roll, or when the caller does not
    /// participate in clue scrolls at all (the fallback below, and every
    /// existing test double).
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll: Double?
    ) async throws -> [Skill]

    /// Everything the overload above did, plus `clueScrollChance` — the
    /// chance `clueScrollRoll` beat (fixer pass M4). A production store
    /// re-validates `clueScrollRoll < clueScrollChance` before persisting
    /// either, the same re-check every `sessionDrops` entry already gets,
    /// and persists both alongside the issued scroll for audit. `nil` for
    /// the fallback below (every caller that predates this re-check).
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll: Double?,
        clueScrollChance: Double?
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome)

    /// `v23-scoring-version`: production also stamps the version this
    /// workout was scored under (`scoringVersion`), persists the adapter's
    /// per-exercise attribution shares (`attribution`, keyed by source
    /// exercise index, written to `workout_exercise_attribution`), and
    /// persists every unit roll this commit drew (`unitRolls`, written to
    /// `session_drop_roll` in array order — the seven `SessionDropTable
    /// .default.entries` rolls, the fragment-set pick roll, then the
    /// clue-scroll roll), so a later replay (S1) can reuse them rather than
    /// drawing fresh ones. A store that does not implement this (the
    /// fallback below, and every existing test double) discards all three
    /// and behaves exactly as it did before this task.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll: Double?,
        clueScrollChance: Double?,
        scoringVersion: Int,
        attribution: [Int: [Skill: Double]],
        unitRolls: [Double]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome)

    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome)

    /// Activity scoring stage 2: founds each Hevy row's own activity award
    /// inside this same commit transaction, only under a version that
    /// carries activity rules. `activities` is empty for every workout that
    /// stamps `.v5` or earlier, so this is a no-op for every caller that
    /// predates activity scoring. A store that does not implement this (the
    /// fallback below) *throws* rather than silently discarding `activities`
    /// when non-empty — an award must never vanish into a default a real
    /// store forgot to override.
    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome)

    /// Saves every gear roll the workout drew (`gearRolls`, one per
    /// `gear_drop` item, won or not) so a won weapon becomes an unopened
    /// loot-box item and a replay can re-judge it. A store without loot
    /// (the fallback below, every test double) discards them, as it
    /// discards `sessionDrops`.
    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest], gearRolls: [GearDropRoll]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome)

    /// The source exercise indices this workout already founded an activity
    /// for. Read by a Hevy edit's reingest (`revision != nil`), which never
    /// founds a new activity of its own (D4: edits stay detection-only) but
    /// must still label those rows in `WorkoutAdapter`'s skip messages. `[]`
    /// for a store with no activity support (the fallback below).
    func activityExerciseIndices(workoutID: String) async throws -> Set<Int>
}

public enum ActivityAwardStoreError: Error, Sendable, Equatable {
    /// A store without activity support was asked to record one. Throwing
    /// keeps an award from vanishing into a default that discards it.
    case storeCannotRecordActivities
}

public struct WorkoutScoringContext: Sendable {
    public let totals: [Skill: SkillTotals]
    public let bests: [String: LiftingXP.RollingBest]
    public init(totals: [Skill: SkillTotals], bests: [String: LiftingXP.RollingBest]) {
        self.totals = totals; self.bests = bests
    }
}

public struct WorkoutReingestionContext: Sendable {
    public let version: ScoringVersion
    public let originalInput: WorkoutScoringInput
    public let modifiersByTemplateID: [String: [Skill: Double]]
    public let sourceRevision: Int

    public init(version: ScoringVersion, originalInput: WorkoutScoringInput, modifiersByTemplateID: [String: [Skill: Double]], sourceRevision: Int = 1) {
        self.version = version
        self.originalInput = originalInput
        self.modifiersByTemplateID = modifiersByTemplateID
        self.sourceRevision = sourceRevision
    }
}

public extension WorkoutScoreStore {
    func reingestionContext(workoutID: String, causeKey: String, at: Date) async throws -> WorkoutReingestionContext? {
        throw ProjectionOperationError.unavailable
    }
    func replaceWorkout(_ workout: WorkoutDetailPayload, scoringVersion: Int, attribution: [Int: [Skill: Double]],
                        scoringInput: WorkoutScoringInput, expectedSourceRevision: Int, causeKey: String, at: Date) async throws -> ProjectionRunReceipt? {
        throw ProjectionOperationError.unavailable
    }
    func markDeleted(workoutID: String, causeKey: String, at: Date) async throws -> ProjectionRunReceipt? {
        throw ProjectionOperationError.unavailable
    }
    func scoringContext(workoutID: String, at date: Date, exerciseIDs: [String]) async throws -> WorkoutScoringContext {
        WorkoutScoringContext(totals: [:], bests: try await bests(forExerciseIDs: exerciseIDs))
    }
    /// Stores without a rules history price every workout under v1.
    func recoveryEnergyCostContext(workoutID: String, startedAt: Date?, occurredAt: Date) async throws -> RecoveryEnergyCostContext {
        .v1
    }

    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commit(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
                         rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
                         equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
                         clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
                         scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls)
    }

    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        guard activities.isEmpty else { throw ActivityAwardStoreError.storeCannotRecordActivities }
        return try await commit(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
                                rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
                                equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
                                clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
                                scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls,
                                scoringInput: scoringInput, scoringResult: scoringResult)
    }

    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest], gearRolls _: [GearDropRoll]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commit(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
                         rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
                         equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
                         clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
                         scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls,
                         scoringInput: scoringInput, scoringResult: scoringResult, activities: activities)
    }

    func activityExerciseIndices(workoutID: String) async throws -> Set<Int> { [] }

    func equipmentState() async throws -> EquipmentStatePayload {
        .empty
    }

    func wornOutfit(from ladder: OutfitLadder) async throws -> [WornOutfitPiece] { [] }

    func wornBarbellBoosts() async throws -> [EquipmentXPBoost] { [] }

    /// Source-compatible fallback for test and legacy split stores. Production
    /// SQLite provides its own witness and persists all rows atomically.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout _: WorkoutDetailPayload
    ) async throws {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests
        )
    }

    /// Source-compatible fallback for non-production stores. The debit remains
    /// attached to `workout`, while SQLite overrides this to persist it.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit _: RecoveryEnergyWorkoutDebit
    ) async throws {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout
        )
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops _: [WorkoutEquipmentDrop]
    ) async throws {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit
        )
    }

    /// Source-compatible fallback for non-production stores. No pet is ever
    /// rolled here, so the equipment overload runs unchanged and every skill
    /// reports no win.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls _: [Skill: Double]
    ) async throws -> [Skill] {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops
        )
        return []
    }

    /// Source-compatible fallback for non-production stores. Nothing here
    /// writes a session drop; the pet overload runs unchanged and its own
    /// wins are returned untouched.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops _: [SessionDropRoll]
    ) async throws -> [Skill] {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls
        )
    }

    /// Source-compatible fallback for non-production stores. Nothing here
    /// issues or judges a clue scroll; the session-drops overload runs
    /// unchanged and its own wins are returned untouched.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll _: Double?
    ) async throws -> [Skill] {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops
        )
    }

    /// Source-compatible fallback for non-production stores and every
    /// caller that predates `clueScrollChance` (fixer pass M4): the
    /// unvalidated-chance overload above runs unchanged, and `clueScrollRoll`
    /// is discarded exactly as it always was by a store with no clue-scroll
    /// participation of its own — `.lost` regardless of whether a roll was
    /// actually passed, since a non-participating store has no real outcome
    /// to report.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll: Double?,
        clueScrollChance _: Double?
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        let pets = try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll
        )
        return (pets: pets, clueScrollOutcome: .lost)
    }

    /// Source-compatible fallback for non-production stores and every
    /// existing test double (`v23-scoring-version`): the overload above
    /// runs unchanged, discarding the version, the attribution and the unit
    /// rolls exactly as a store with no replay-support of its own always
    /// has.
    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double],
        sessionDrops: [SessionDropRoll],
        clueScrollRoll: Double?,
        clueScrollChance: Double?,
        scoringVersion _: Int,
        attribution _: [Int: [Skill: Double]],
        unitRolls _: [Double]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll,
            clueScrollChance: clueScrollChance
        )
    }
}

/// A fetched response that is unsafe to turn into append-only XP.
public enum ScoringWorkoutProcessorError: Error, Sendable, Equatable {
    case unregisteredScoringVersion
    case missingWorkoutID
    case workoutIDMismatch(expected: String, actual: String)
    case missingExercises(workoutID: String)
    case missingOrInvalidTimestamp(workoutID: String)
    case inconsistentSetTrace(exerciseID: String, setIndex: Int)
    case workoutHistoryDoesNotReconcile(skill: Skill)
    /// The workout stays as it was sent, and is tried again later. Without this
    /// it would be scored with nothing for the exercise, once and for all.
    case ownExerciseMissing(workoutID: String, templateID: String)
}

/// Fetches a Hevy workout, adapts it, scores it and commits the result.
public struct ScoringWorkoutProcessor: WorkoutProcessor {
    private let fetchWorkout: @Sendable (String) async throws -> HevyWorkout
    private let templates: any ExerciseTemplateProviding
    private let scoreStore: any WorkoutScoreStore
    private let configuration: BodyweightConfiguration
    /// The version a workout is stamped with, and scored under, when nothing
    /// has scored it before: `ServerSettings.scoringVersion` on a server. An
    /// edited workout keeps the version it already has. One value for both, so
    /// a stamp can never name rules that were not used (S1-projection ruling
    /// B, 2026-09-06).
    private let scoringVersion: ScoringVersion
    private let bodyMassKilogramsAt: (@Sendable (Date) async throws -> Double)?
    private let isRepeat: (@Sendable (_ workoutID: String, _ interval: DateInterval, _ sets: Int) async throws -> Bool)?
    private let leavesOut: (@Sendable (_ workoutID: String, _ endedAt: Date) async throws -> Bool)?
    private let dropRoll: @Sendable () -> Double
    private let gearRoll: @Sendable (ItemID) -> Double
    /// `it-quests`'s odds (fixer pass M2+M3): the one source of truth is
    /// `ServerSettings.clueScrollRules`, threaded here so this processor's
    /// own chance and `SQLiteClueScrollStore`'s cap/generation can never
    /// diverge by reading two different `ClueScrollRules` values.
    private let clueScrollRules: ClueScrollRules
    /// Whether the mixing ingredients roll beside the weapons.
    private let mixingEnabled: Bool
    /// The gear engine (`it-progression-contracts`), or nil while it is off.
    private let outfits: OutfitLadder?
    private let drawOutfit: @Sendable (OutfitLadder) -> OutfitDraw
    private let logger: Logger
    private let serialization = ScoringSerializationGate()
    /// `nt-diary-notices`: re-runs diary materialisation for this workout's
    /// owner after the score commit returns — never inside it, so a diary
    /// hiccup can never roll back or delay XP. `nil` (every existing call
    /// site) means no diary work runs here at all, exactly today's
    /// behaviour; production wires this to `stores.diaries.diaries(at:for:)`
    /// for the current user. A thrown error is logged and swallowed, the
    /// same "a bonus, never a condition of it" treatment lifting visitors
    /// already get just above this call site.
    private let diaryMaterialise: (@Sendable (Date) async throws -> Void)?

    /// Production initializer. Its store commits XP and rolling bests together.
    /// `isRepeat` says whether a workout from Hevy is its copy of one logged in
    /// Ironroad, which has been paid already and is never paid again. `leavesOut`
    /// says whether it finished before the player joined, or while they had Hevy
    /// switched off.
    public init(
        fetchWorkout: @escaping @Sendable (String) async throws -> HevyWorkout,
        templates: any ExerciseTemplateProviding,
        scoreStore: any WorkoutScoreStore,
        configuration: BodyweightConfiguration,
        scoringVersion: ScoringVersion = .current,
        bodyMassKilogramsAt: (@Sendable (Date) async throws -> Double)? = nil,
        isRepeat: (@Sendable (_ workoutID: String, _ interval: DateInterval, _ sets: Int) async throws -> Bool)? = nil,
        leavesOut: (@Sendable (_ workoutID: String, _ endedAt: Date) async throws -> Bool)? = nil,
        dropRoll: @escaping @Sendable () -> Double = {
            Double.random(in: 0..<1)
        },
        gearRoll: @escaping @Sendable (ItemID) -> Double = { _ in Double.random(in: 0..<1) },
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        // With outfits, new workouts score under `.withOutfits`, whatever `scoringVersion` says.
        outfits: OutfitLadder? = nil,
        drawOutfit: @escaping @Sendable (OutfitLadder) -> OutfitDraw = {
            $0.draw(findRoll: .random(in: 0..<1), gradeRoll: .random(in: 0..<1), pickRoll: .random(in: 0..<1))
        },
        logger: Logger = Logger(label: "ironroad.scoring"),
        diaryMaterialise: (@Sendable (Date) async throws -> Void)? = nil
    ) {
        self.fetchWorkout = fetchWorkout
        self.templates = templates
        self.scoreStore = scoreStore
        self.configuration = configuration
        self.scoringVersion = outfits == nil ? scoringVersion : .withOutfits
        self.bodyMassKilogramsAt = bodyMassKilogramsAt
        self.isRepeat = isRepeat
        self.leavesOut = leavesOut
        self.dropRoll = dropRoll
        self.gearRoll = gearRoll
        self.clueScrollRules = clueScrollRules
        self.mixingEnabled = mixingEnabled
        self.outfits = outfits
        self.drawOutfit = drawOutfit
        self.logger = logger
        self.diaryMaterialise = diaryMaterialise
    }

    /// Compatibility initializer for independent in-memory stores and tests.
    /// Production wiring should use `scoreStore:` so both writes are atomic.
    public init(
        fetchWorkout: @escaping @Sendable (String) async throws -> HevyWorkout,
        templates: any ExerciseTemplateProviding,
        rollingBests: any RollingBestStore,
        xpStore: any SkillXPStore,
        configuration: BodyweightConfiguration,
        scoringVersion: ScoringVersion = .current,
        dropRoll: @escaping @Sendable () -> Double = {
            Double.random(in: 0..<1)
        },
        gearRoll: @escaping @Sendable (ItemID) -> Double = { _ in Double.random(in: 0..<1) },
        clueScrollRules: ClueScrollRules = .default,
        mixingEnabled: Bool = false,
        logger: Logger = Logger(label: "ironroad.scoring"),
        user: UserID
    ) {
        self.init(
            fetchWorkout: fetchWorkout,
            templates: templates,
            scoreStore: SplitWorkoutScoreStore(
                rollingBests: rollingBests,
                xpStore: xpStore,
                user: user
            ),
            configuration: configuration,
            scoringVersion: scoringVersion,
            dropRoll: dropRoll,
            gearRoll: gearRoll,
            clueScrollRules: clueScrollRules,
            mixingEnabled: mixingEnabled,
            logger: logger
        )
    }

    public func process(workoutID: String) async throws {
        try await serialization.withLock {
            for attempt in 0..<3 {
                do {
                    _ = try await processSerially(workoutID: workoutID)
                    return
                } catch WorkoutScoring.Error.scoringContextChanged where attempt < 2 {
                    continue
                }
            }
        }
    }

    public func reingest(workoutID: String, causeKey: String, at: Date) async throws -> ProjectionRunReceipt? {
        try await serialization.withLock {
            for attempt in 0..<3 {
                do {
                    guard let context = try await scoreStore.reingestionContext(workoutID: workoutID, causeKey: causeKey, at: at) else { return nil }
                    return try await processSerially(workoutID: workoutID, revision: (context, causeKey, at))
                } catch WorkoutScoring.Error.scoringContextChanged where attempt < 2 { continue }
            }
            throw WorkoutScoring.Error.scoringContextChanged
        }
    }

    public func markDeleted(workoutID: String, causeKey: String, at: Date) async throws -> ProjectionRunReceipt? {
        try await serialization.withLock {
            try await scoreStore.markDeleted(workoutID: workoutID, causeKey: causeKey, at: at)
        }
    }

    /// A rolling-best read and its score commit form one logical operation.
    /// Serializing that operation prevents concurrent webhook jobs from both
    /// scoring against the same stale best or committing an older best last.
    private func processSerially(workoutID: String, revision: (context: WorkoutReingestionContext, causeKey: String, at: Date)? = nil) async throws -> ProjectionRunReceipt? {
        let workout = try await fetchWorkout(workoutID)
        guard let fetchedID = workout.id,
              !fetchedID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ScoringWorkoutProcessorError.missingWorkoutID
        }
        guard fetchedID == workoutID else {
            throw ScoringWorkoutProcessorError.workoutIDMismatch(
                expected: workoutID,
                actual: fetchedID
            )
        }
        guard let fetchedExercises = workout.exercises else {
            throw ScoringWorkoutProcessorError.missingExercises(workoutID: workoutID)
        }
        guard let occurredAt = workout.endDate ?? workout.startDate else {
            throw ScoringWorkoutProcessorError.missingOrInvalidTimestamp(
                workoutID: workoutID
            )
        }

        // The one place a webhook, the import and a retry all pass, and the first
        // where the end is known. The claim still completes, so nothing asks again.
        if revision == nil, let leavesOut, !LoggedWorkouts.isLoggedHere(workoutID: workoutID),
           try await leavesOut(workoutID, occurredAt) {
            logger.info("Finished before the player joined or while Hevy was switched off, not scored", metadata: ["workoutID": .string(workoutID)])
            return nil
        }

        let templateIDs = Array(Set(
            fetchedExercises.compactMap(\.exerciseTemplateID)
        ))
        let templatesByID = try await templates.templates(forIDs: templateIDs)
        if let missing = templateIDs.sorted().first(where: { OwnExerciseID.isOwn($0) && templatesByID[$0] == nil }) {
            throw ScoringWorkoutProcessorError.ownExerciseMissing(workoutID: workoutID, templateID: missing)
        }

        // Asked inside the scoring gate, so a lift logged here and Hevy's copy of
        // it cannot both be on their way through, and after the last read of Hevy,
        // which can take long enough for the player to save it here meanwhile.
        // The claim still completes.
        if revision == nil, let isRepeat, !LoggedWorkouts.isLoggedHere(workoutID: workoutID),
           try await isRepeat(workoutID, workout.timeTaken(endingAt: occurredAt),
                              fetchedExercises.reduce(0) { $0 + ($1.sets?.count ?? 0) }) {
            logger.info("Hevy's copy of a workout logged here, not scored", metadata: ["workoutID": .string(workoutID)])
            return nil
        }

        // The version this workout is stamped with, resolved once and used
        // for both the constants XP is actually computed under and the
        // stamp itself — reading `ScoringVersion.current` twice
        // independently (once to pick constants, once to stamp) is exactly
        // how a flip of `.current` could leave a row stamped with a version
        // whose constants were never actually applied to it (S1-projection
        // ruling B, 2026-09-06). Read directly, not round-tripped through
        // `supported(id:)`: `current` already *is* the `ScoringVersion`
        // value, so a lookup-with-fallback here would only ever matter if
        // `current` were somehow unregistered — and a silent `.v1` fallback
        // in that case would itself diverge from `SQLiteStores.swift` and
        // `SQLiteDerivedAwardStore.swift`, which stamp `current.id` with no
        // such fallback.
        let stampedScoringVersion = revision?.context.version ?? scoringVersion
        guard ScoringVersion.supported(id: stampedScoringVersion.id) == stampedScoringVersion else {
            throw ScoringWorkoutProcessorError.unregisteredScoringVersion
        }

        let mass: Double
        if let revision, revision.context.version.id == 1 {
            mass = revision.context.originalInput.bodyMassAtIngestKilograms
        } else {
            mass = try await bodyMassKilogramsAt?(occurredAt) ?? configuration.bodyMassKilograms
        }
        guard mass.isFinite, mass > 0 else { throw WorkoutScoring.Error.bodyMassRequired }
        // Activity scoring stage 2: only a fresh ingest founds activities
        // (D4: a Hevy edit's reingest stays detection-only, never re-founds
        // or re-scores one), and only under a version whose `activity`
        // rules are non-nil — `.v5` and earlier leave this empty, so live
        // ingest is unchanged until a version with activity rules is
        // stamped. The reingest path still labels the same source indices
        // in `WorkoutAdapter`'s skip messages, read from the store rather
        // than recomputed, since Hevy carries no stable per-set id to
        // re-derive them from on an edit.
        let activityRows: [HevyActivityRow] = (revision == nil && stampedScoringVersion.activity != nil)
            ? HevyActivityAdapter.rows(workout: workout, workoutID: workoutID, occurredAt: occurredAt, templates: templatesByID)
            : []
        let activityIndices = revision == nil
            ? Set(activityRows.map(\.sourceExerciseIndex))
            : try await scoreStore.activityExerciseIndices(workoutID: workoutID)
        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: templatesByID,
            configuration: BodyweightConfiguration(bodyMassKilograms: mass),
            lifting: stampedScoringVersion.lifting,
            activityExerciseIndices: activityIndices
        )

        for skipped in adapted.skipped {
            logger.warning("Exercise not scored", metadata: [
                "workoutID": .string(workoutID),
                "exercise": .string(skipped.exerciseTitle),
                "reason": .string(skipped.reason)
            ])
        }

        if !adapted.unmappedMuscleGroups.isEmpty {
            logger.info("Muscle groups with no skill", metadata: [
                "workoutID": .string(workoutID),
                "groups": .string(
                    adapted.unmappedMuscleGroups
                        .map(\.rawValue)
                        .joined(separator: ", ")
                )
            ])
        }

        // `v23-scoring-version`'s per-exercise attribution, keyed by source
        // Hevy exercise index (matching `workout_exercise.exercise_index`,
        // not `adapted.exercises`' merged template id): each adapted
        // exercise's shares, written **absolute, exactly as the adapter
        // computed them** — primary 1.0, each secondary 0.33 *on top*, e.g.
        // a bench press tagged triceps and shoulders pays 100% + 33% + 33% =
        // 166% of the set's base XP (`MuscleGroupAttribution.Constants
        // .default`; ruling, 2026-09-07: normalising to fractions of their
        // own sum would recover a different number — a quarter less per
        // set — than what ingest actually paid, which a replay must
        // reproduce exactly). A workout ingested before this task shipped
        // has no attribution rows at all and is not backfilled — no formula
        // can recover these absolute shares from their own already-summed
        // `workout_set_xp` XP without misrecovering some real shape
        // (Database.swift's `v23-scoring-version` migration comment), so
        // that workout is frozen instead. Repeated uses of one template in
        // this workout share the same shares, one row per source index the
        // template actually scored a set for; an instance that scored
        // nothing gets no entry, matching "no scored set, no rows" for that
        // instance specifically, not just the template as a whole.
        var attributionsByExerciseIndex: [Int: [Skill: Double]] = [:]
        for exercise in adapted.exercises {
            guard !exercise.attribution.isEmpty else { continue }
            var shares: [Skill: Double] = [:]
            for attribution in exercise.attribution {
                shares[attribution.skill, default: 0] += attribution.share
            }
            let sourceIndices = Set(
                (adapted.setSourcesByExerciseID[exercise.id] ?? [])
                    .map(\.sourceExerciseIndex)
            )
            for sourceIndex in sourceIndices {
                attributionsByExerciseIndex[sourceIndex] = shares
            }
        }

        let exerciseIDs = adapted.exercises.map(\.id)
        let context = try await scoreStore.scoringContext(workoutID: workoutID, at: occurredAt, exerciseIDs: exerciseIDs)
        let exercises = adapted.exercises.map { exercise in
            LiftingXP.Exercise(
                id: exercise.id,
                sets: exercise.sets,
                attribution: exercise.attribution,
                rollingBest: context.bests[exercise.id]
            )
        }

        let equipmentState: EquipmentStatePayload
        if revision == nil { equipmentState = try await scoreStore.equipmentState() }
        else { equipmentState = .empty }
        // An edit keeps the boosts the workout arrived with, whatever is in the
        // player's hands by then.
        let barbellBoosts = revision == nil && outfits != nil ? try await scoreStore.wornBarbellBoosts() : []
        let historicalBoosts = revision?.context.originalInput.equipmentBoostsAtIngest
            ?? equipmentState.equippedItemIDs.sorted(by: { $0.rawValue < $1.rawValue }).flatMap { EquipmentCatalog.item($0).xpBoosts }
                + barbellBoosts
        var modifiers = EquipmentXPModifier.modifiers(
            boosts: historicalBoosts,
            taggedExerciseIDs: taggedExerciseIDs(templatesByID: templatesByID)
        )
        if let revision { modifiers.merge(revision.context.modifiersByTemplateID) { _, recorded in recorded } }
        // An edit keeps the outfit and the find the workout first arrived
        // with, or the lack of them. Only a new workout reads and rolls.
        var outfit = revision?.context.originalInput.outfit
        if revision == nil, let outfits {
            outfit = OutfitAtIngest(worn: try await scoreStore.wornOutfit(from: outfits), draw: drawOutfit(outfits))
        }
        let scoring = try WorkoutScoring.calculate(
            exercises: exercises, at: occurredAt, version: stampedScoringVersion,
            totalsBefore: context.totals, bodyMassKilograms: mass,
            modifiersByExerciseID: OutfitAtIngest.modifiers(
                worn: outfit?.worn ?? [], exercises: exercises, over: modifiers, version: stampedScoringVersion)
        )
        let baseResult = scoring.unmodified
        let result = scoring.progressionBeforeEnergy
        let scoringInput = makeScoringInput(workout: workout, adapted: adapted, templates: templatesByID,
                                           modifiers: modifiers, bodyMassKilograms: mass, equipmentBoosts: historicalBoosts,
                                           outfit: outfit, version: stampedScoringVersion)
        // Preserve eligible template attribution even when today's mass made
        // every assisted set unscorable. A later dated reading can change it.
        for inputExercise in scoringInput.exercises {
            let source = fetchedExercises[inputExercise.sourceExerciseIndex]
            if let templateID = source.exerciseTemplateID, let template = templatesByID[templateID] {
                attributionsByExerciseIndex[inputExercise.sourceExerciseIndex] = Dictionary(
                    uniqueKeysWithValues: MuscleGroupAttribution.attribution(for: template).shares.map { ($0.skill, $0.share) }
                )
            }
        }

        let rawTitle = workout.title?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let workoutTitle = rawTitle?.isEmpty == false ? rawTitle! : "Workout"
        // Priced once, at the first score: an edit or reingest never writes a
        // new debit row, so the stored cost (and its E/Eref) is never recomputed.
        let costContext = revision == nil
            ? try await scoreStore.recoveryEnergyCostContext(workoutID: workoutID, startedAt: workout.startDate,
                                                             occurredAt: occurredAt)
            : .v1
        let recoveryEnergyDebit = RecoveryEnergyCalculator.workoutDebit(
            workoutID: workoutID,
            title: workoutTitle,
            startedAt: workout.startDate,
            endedAt: occurredAt,
            effortXP: baseResult.xpBySkill.total,
            referenceEfforts: costContext.referenceEfforts,
            rules: costContext.rules
        )

        let workoutHistory = try makeWorkoutHistory(
            workout: workout,
            occurredAt: occurredAt,
            adapted: adapted,
            result: result,
            title: workoutTitle,
            recoveryEnergyDebit: recoveryEnergyDebit,
            templatesByID: templatesByID,
            version: stampedScoringVersion
        )
        if let revision {
            let receipt = try await scoreStore.replaceWorkout(workoutHistory, scoringVersion: stampedScoringVersion.id,
                attribution: attributionsByExerciseIndex, scoringInput: scoringInput,
                expectedSourceRevision: revision.context.sourceRevision, causeKey: revision.causeKey, at: revision.at)
            // An edit or reingest can change the very sets a diary task
            // judges (a corrected weight, a deleted set), so this path needs
            // the same re-judge the initial score gets, not only a fresh
            // `GET /diaries` the phone may not make for a while
            // (`nt-diary-notices` review, PR #240).
            await notifyDiaryOfScoreChange(workoutID: workoutID)
            return receipt
        }
        // Loot quality is based on unmodified workout XP; equipment never
        // improves drop odds. The draws and their order are shared with every
        // source (`SessionRewardDraws`, decision A of 22 September 2026).
        let draws = SessionRewardDraws.draw(
            baseXPBySkill: baseResult.xpBySkill,
            occurredAt: occurredAt,
            clueScrollRules: clueScrollRules,
            mixingEnabled: mixingEnabled,
            dropRoll: dropRoll,
            gearRoll: gearRoll
        )
        let equipmentDrops = draws.equipmentDrops
        let petRolls = draws.petRolls
        let unitRolls = draws.unitRolls
        let sessionDrops = draws.sessionDrops
        let clueScrollChance = draws.clueScrollChance
        let clueScrollRoll = draws.clueScrollRoll

        for unrecognised in result.unrecognisedSets {
            logger.warning("Unrecognised set type", metadata: [
                "workoutID": .string(workoutID),
                "exercise": .string(unrecognised.exerciseID),
                "setIndex": .stringConvertible(unrecognised.setIndex),
                "type": .string(unrecognised.rawType)
            ])
        }

        // Empty results are committed too. This records that the workout was
        // handled and gives direct callers the same duplicate protection as a
        // workout that happened to award XP.
        let (wonPets, clueScrollOutcome) = try await scoreStore.commit(
            workoutID: workoutID,
            xpBySkill: result.xpBySkill,
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: result.rollingBestsByExerciseID,
            workout: workoutHistory,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: petRolls,
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll,
            clueScrollChance: clueScrollChance,
            scoringVersion: stampedScoringVersion.id,
            attribution: attributionsByExerciseIndex,
            unitRolls: unitRolls,
            scoringInput: scoringInput,
            scoringResult: scoring,
            activities: activityRows.map { ActivityAwardRequest(record: $0.record, rulesVersion: stampedScoringVersion.id) },
            gearRolls: draws.gearRolls
        )

        // Fixer pass L2: a winning roll that could not actually be issued
        // (the user already held `maximumActiveScrolls` uncompleted
        // scrolls) must be visible in the logs, not silently dropped — the
        // only other trace of that roll is the "won" log above, which says
        // nothing about whether it ever became a scroll.
        if clueScrollOutcome == .capped {
            logger.info("Clue scroll win capped", metadata: [
                "workoutID": .string(workoutID)
            ])
        }

        for skill in wonPets {
            logger.info("Skill pet won", metadata: [
                "workoutID": .string(workoutID),
                "skill": .string(skill.rawValue)
            ])
        }

        for drop in sessionDrops {
            logger.info("Session drop rolled", metadata: [
                "workoutID": .string(workoutID),
                "itemID": .string(drop.itemID.rawValue),
                "chance": .stringConvertible(drop.chance),
                "roll": .stringConvertible(drop.roll)
            ])
        }

        for gear in draws.gearRolls where gear.won {
            logger.info("Gear drop won", metadata: [
                "workoutID": .string(workoutID),
                "itemID": .string(gear.itemID.rawValue),
                "chance": .stringConvertible(gear.chance),
                "roll": .stringConvertible(gear.roll)
            ])
        }

        if let clueScrollRoll {
            logger.info("Clue scroll roll won", metadata: [
                "workoutID": .string(workoutID),
                "roll": .stringConvertible(clueScrollRoll),
                "chance": .stringConvertible(clueScrollChance)
            ])
        }

        if result.xpBySkill.isEmpty {
            logger.info("Workout scored nothing", metadata: [
                "workoutID": .string(workoutID)
            ])
        } else {
            logger.info("Workout scored", metadata: [
                "workoutID": .string(workoutID),
                "skills": .stringConvertible(result.xpBySkill.count),
                "totalXP": .stringConvertible(
                    result.xpBySkill.total
                )
            ])
        }

        await notifyDiaryOfScoreChange(workoutID: workoutID)
        return nil
    }

    /// After a score commit has returned — never inside it, so a diary
    /// hiccup can never roll back or delay XP. Real wall-clock time, not
    /// `occurredAt`: a backfilled workout's own end date could already be
    /// outside a queued push's 24-hour delivery window by the time this
    /// runs. A bonus on the workout, never a condition of it, exactly like
    /// the lifting-visitor pass above: any failure is logged and the
    /// workout still scored (or still edited/reingested — every caller of
    /// `processSerially` shares this one path, `nt-diary-notices` review,
    /// PR #240).
    private func notifyDiaryOfScoreChange(workoutID: String) async {
        guard let diaryMaterialise else { return }
        do {
            try await diaryMaterialise(Date())
        } catch {
            logger.error("Diary materialisation after score commit failed; the workout still scored", metadata: [
                "workoutID": .string(workoutID),
                "errorType": .string(String(reflecting: type(of: error)))
            ])
        }
    }

    private func makeScoringInput(
        workout: HevyWorkout, adapted: AdaptedWorkout, templates: [String: HevyExerciseTemplate],
        modifiers: [String: [Skill: Double]], bodyMassKilograms: Double, equipmentBoosts: [EquipmentXPBoost],
        outfit: OutfitAtIngest?, version: ScoringVersion
    ) -> WorkoutScoringInput {
        var loadsBySource: [WorkoutSetCoordinate: Double] = [:]
        for exercise in adapted.exercises {
            for (set, source) in zip(exercise.sets, adapted.setSourcesByExerciseID[exercise.id] ?? []) {
                loadsBySource[.init(exerciseIndex: source.sourceExerciseIndex, setIndex: source.sourceSetIndex)] = set.weightKilograms
            }
        }
        return WorkoutScoringInput(bodyMassAtIngestKilograms: bodyMassKilograms,
            exercises: (workout.exercises ?? []).enumerated().compactMap { index, source in
                guard let id = source.exerciseTemplateID, let template = templates[id] else { return nil }
                let scoring = template.scoring(under: version.lifting)
                if case .nothing = scoring { return nil }
                guard !MuscleGroupAttribution.attribution(for: template).isEmpty else { return nil }
                switch HevyExerciseType(rawValue: template.type) {
                case .unrecognised, .timeOrDistance: return nil
                // A hold is replay input only under a version that scores it,
                // so a v1 or v2 ingest writes exactly what it wrote before.
                case .timed where version.lifting.holdSecondsPerRepetition == nil: return nil
                default: break
                }
                return .init(sourceExerciseIndex: index, exerciseType: template.type ?? "",
                             sets: (source.sets ?? []).indices.map { setIndex in
                                .init(sourceSetIndex: setIndex, effectiveLoadAtIngest: loadsBySource[
                                    .init(exerciseIndex: index, setIndex: setIndex)
                                ])
                             }, modifiersBySkill: modifiers[id] ?? [:],
                             isCustomTemplate: template.isCustom == true ? true : nil,
                             requiresLoggedWeight: scoring == .weightedSetsOnly ? true : nil)
            }, equipmentBoostsAtIngest: equipmentBoosts, outfit: outfit)
    }

    /// Hevy exposes no equipment field. Its standard template title is the
    /// narrowest honest signal for "barbell", so the item refuses to guess when
    /// that word, a Chest primary group, or weighted-repetition type is absent.
    private func taggedExerciseIDs(
        templatesByID: [String: HevyExerciseTemplate]
    ) -> [String: Set<String>] {
        EquipmentExerciseTags.taggedExerciseIDs(templatesByID: templatesByID)
    }

    private func makeWorkoutHistory(
        workout: HevyWorkout,
        occurredAt: Date,
        adapted: AdaptedWorkout,
        result: LiftingXP.Result,
        title: String,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        templatesByID: [String: HevyExerciseTemplate],
        version: ScoringVersion
    ) throws -> WorkoutDetailPayload {
        struct SourceKey: Hashable {
            let exerciseIndex: Int
            let setIndex: Int
        }

        var resultsBySource: [SourceKey: LiftingXP.SetResult] = [:]
        for setResult in result.setResults {
            guard let sources = adapted.setSourcesByExerciseID[setResult.exerciseID],
                  sources.indices.contains(setResult.setIndex)
            else {
                throw ScoringWorkoutProcessorError.inconsistentSetTrace(
                    exerciseID: setResult.exerciseID,
                    setIndex: setResult.setIndex
                )
            }
            let source = sources[setResult.setIndex]
            let key = SourceKey(
                exerciseIndex: source.sourceExerciseIndex,
                setIndex: source.sourceSetIndex
            )
            guard resultsBySource.updateValue(setResult, forKey: key) == nil else {
                throw ScoringWorkoutProcessorError.inconsistentSetTrace(
                    exerciseID: setResult.exerciseID,
                    setIndex: setResult.setIndex
                )
            }
        }

        var exerciseReasons: [Int: String] = [:]
        var setReasons: [SourceKey: String] = [:]
        for skipped in adapted.skipped {
            guard let exerciseIndex = skipped.sourceExerciseIndex else { continue }
            if let setIndex = skipped.sourceSetIndex {
                setReasons[SourceKey(
                    exerciseIndex: exerciseIndex,
                    setIndex: setIndex
                )] = skipped.reason
            } else {
                exerciseReasons[exerciseIndex] = skipped.reason
            }
        }

        let exercises = (workout.exercises ?? []).enumerated().map {
            sourceExerciseIndex, exercise in
            let sets = (exercise.sets ?? []).enumerated().map { sourceSetIndex, set in
                let key = SourceKey(
                    exerciseIndex: sourceExerciseIndex,
                    setIndex: sourceSetIndex
                )
                let setResult = resultsBySource[key]
                let attributions = Skill.allCases.compactMap { skill in
                    setResult?.xpBySkill[skill].map {
                        WorkoutXPAttributionPayload(skill: skill, xp: $0)
                    }
                }
                let message = setResult?.message
                    ?? setReasons[key]
                    ?? exerciseReasons[sourceExerciseIndex]
                    ?? "This set hasn’t been scored."

                return WorkoutSetPayload(
                    index: sourceSetIndex,
                    type: set.type?.rawValue ?? WorkoutAdapter.missingSetTypeLabel,
                    weightKilograms: set.weightKg,
                    repetitions: set.reps,
                    distanceMetres: set.distanceMeters,
                    durationSeconds: set.durationSeconds,
                    rpe: set.rpe,
                    attributions: attributions,
                    isScored: setResult?.isScored ?? false,
                    message: setResult?.isScored == true ? nil : message
                )
            }

            let title = exercise.title?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // The exercise's own tagged primary muscle and lifting type,
            // read once here from the already-fetched template cache, never
            // from scored XP (PR #168 review, 2026-09-24). A template this
            // version does not score is excluded, exactly as `WorkoutAdapter`
            // excludes it.
            let template = exercise.exerciseTemplateID.flatMap { templatesByID[$0] }
            let scorableTemplate = template.flatMap { template -> HevyExerciseTemplate? in
                if case .nothing = template.scoring(under: version.lifting) { return nil }
                return template
            }
            let primarySkill = scorableTemplate?.primaryMuscleGroup.flatMap(MuscleGroupAttribution.skill(for:))
            let isWeightAndReps = HevyExerciseType(rawValue: scorableTemplate?.type) == .weightAndReps
            return WorkoutExercisePayload(
                index: sourceExerciseIndex,
                title: title?.isEmpty == false ? title! : "Untitled exercise",
                templateID: exercise.exerciseTemplateID,
                sets: sets,
                primarySkill: primarySkill,
                isWeightAndReps: isWeightAndReps
            )
        }

        let constants = WorkoutHistoryConstants.default
        let exerciseTotals = exercises
            .flatMap(\.attributions)
            .reduce(into: [Skill: Double]()) { totals, attribution in
                if let skill = Skill(rawValue: attribution.skill) {
                    totals[skill, default: 0] += attribution.xp
                }
            }
        for skill in Skill.allCases {
            guard constants.reconciles(
                exerciseTotals[skill] ?? 0,
                result.xpBySkill[skill] ?? 0
            ) else {
                throw ScoringWorkoutProcessorError.workoutHistoryDoesNotReconcile(
                    skill: skill
                )
            }
        }

        let attributions = Skill.allCases.compactMap { skill in
            result.xpBySkill[skill].map {
                WorkoutXPAttributionPayload(skill: skill, xp: $0)
            }
        }
        return WorkoutDetailPayload(
            id: workout.id ?? "",
            title: title,
            startedAt: recoveryEnergyDebit.startedAt,
            endedAt: occurredAt,
            attributions: attributions,
            exercises: exercises,
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: recoveryEnergyDebit
        )
    }
}

/// A small FIFO async mutex. Actor methods are otherwise re-entrant at each
/// suspension point, so an actor-based processor alone would not protect the
/// read-calculate-commit sequence above.
private actor ScoringSerializationGate {
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withLock<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async rethrows -> T {
        await acquire()
        do {
            let result = try await operation()
            release()
            return result
        } catch {
            release()
            throw error
        }
    }

    private func acquire() async {
        guard isLocked else {
            isLocked = true
            return
        }

        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        guard !waiters.isEmpty else {
            isLocked = false
            return
        }

        waiters.removeFirst().resume()
    }
}

/// Adapts the original two-store seam. It is intentionally not used by the
/// SQLite production path, where the two writes share one transaction.
private struct SplitWorkoutScoreStore: WorkoutScoreStore {
    let rollingBests: any RollingBestStore
    let xpStore: any SkillXPStore
    /// Whose workout this is. Passed in rather than resolved here: services
    /// receive an identity, they never decide one.
    let user: UserID

    func bests(
        forExerciseIDs ids: [String]
    ) async throws -> [String: LiftingXP.RollingBest] {
        try await rollingBests.bests(forExerciseIDs: ids, for: user)
    }

    func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests bests: [String: LiftingXP.RollingBest]
    ) async throws {
        try await xpStore.append(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            for: user
        )
        try await rollingBests.save(bests, for: user)
    }
}
