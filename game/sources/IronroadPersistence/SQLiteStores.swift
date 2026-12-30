import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Logging

public enum SQLiteStoreValidationError: Error, Equatable, CustomStringConvertible {
    case invalidRollingBest(exerciseID: String)
    case invalidOccurrenceDate
    case invalidEnergyXPCommitDate
    case invalidWorkoutEventID
    case invalidPetRoll(skill: Skill)
    case invalidSessionDropRoll(itemID: ItemID)
    case duplicateSessionDropItemID(itemID: ItemID)
    case invalidGearDropRoll(itemID: ItemID)
    case duplicateGearDropItemID(itemID: ItemID)
    case invalidClueScrollRoll
    case invalidAttributionShare(exerciseIndex: Int, skill: Skill)
    case invalidUnitRoll

    public var description: String {
        switch self {
        case .invalidRollingBest(let exerciseID):
            "Rolling-best state for exercise \(exerciseID) is invalid."
        case .invalidOccurrenceDate:
            "The XP occurrence date is invalid."
        case .invalidEnergyXPCommitDate:
            "The server commit time cannot produce a valid Energy XP deadline."
        case .invalidWorkoutEventID:
            "The generated workout event ID is invalid."
        case .invalidPetRoll(let skill):
            "The skill pet roll for \(skill.rawValue) is invalid."
        case .invalidSessionDropRoll(let itemID):
            "The session drop roll for \(itemID.rawValue) is invalid."
        case .duplicateSessionDropItemID(let itemID):
            "The session drop roll for \(itemID.rawValue) was rolled more than once in the same commit."
        case .invalidGearDropRoll(let itemID):
            "The gear drop roll for \(itemID.rawValue) is invalid."
        case .duplicateGearDropItemID(let itemID):
            "The gear drop roll for \(itemID.rawValue) was rolled more than once in the same commit."
        case .invalidClueScrollRoll:
            "The clue scroll roll or the chance it claims to have beaten is invalid."
        case .invalidAttributionShare(let exerciseIndex, let skill):
            "The attribution share for exercise \(exerciseIndex), skill \(skill.rawValue) is invalid."
        case .invalidUnitRoll:
            "A stored unit roll is invalid."
        }
    }
}

enum SQLiteInitialScoreFailpoint: Sendable {
    case none
    case afterEventShell
    case afterEnergyHistory
}

enum SQLiteInitialScoreInjectedFailure: Error, Sendable, Equatable {
    case afterEventShell
    case afterEnergyHistory
}

public struct SQLiteRollingBestStore: RollingBestStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func bests(
        forExerciseIDs ids: [String],
        for user: UserID
    ) async throws -> [String: LiftingXP.RollingBest] {
        try await readBests(ids: ids, from: database, for: user)
    }

    public func save(
        _ bests: [String: LiftingXP.RollingBest],
        for user: UserID
    ) async throws {
        try validate(bests: bests)
        guard !bests.isEmpty else { return }

        try await database.writer.write { db in
            try write(bests: bests, to: db, for: user)
        }
    }
}

public struct SQLiteSkillXPStore: SkillXPStore {
    private let database: IronroadDatabase
    /// The muscle-memory rule an earned append pays under. `.default` is the
    /// spec's 2×; a multiplier of 1 switches the mechanic off.
    private let muscleMemoryRules: MuscleMemory.Rules

    public init(
        database: IronroadDatabase,
        muscleMemoryRules: MuscleMemory.Rules = .default
    ) {
        self.database = database
        self.muscleMemoryRules = muscleMemoryRules
    }

    /// Records the award marker and all per-skill rows in one transaction.
    ///
    /// The marker is keyed by workout and kind, so even a retry whose skill
    /// set differs from the first attempt is rejected. It is also written for
    /// an empty result, matching the in-memory store's append semantics.
    public func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        for user: UserID
    ) async throws {
        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)

        try await database.writer.write { db in
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try writeAward(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                muscleMemoryRules: muscleMemoryRules,
                to: db,
                for: user
            )
        }
    }

    public func totals(for user: UserID) async throws -> [SkillTotals] {
        try await readTotals(from: database, for: user)
    }
}

/// The production score store. XP, the award marker, and every rolling best
/// are committed in one SQLite transaction.
public struct SQLiteWorkoutScoreStore: WorkoutScoreStore {
    let database: IronroadDatabase
    let bodyMassResolver: ProjectionBodyMassResolver
    private let energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy
    private let workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy
    private let outcomeFinalizer: SQLiteWorkoutOutcomeFinalizer
    var deliveryCreationEnabled: Bool { outcomeFinalizer.deliveryCreationEnabled }
    private let now: @Sendable () -> Date
    /// Whose scoring transactions this store commits. `WorkoutScoreStore` is
    /// deliberately not widened: every method on it operates within a single
    /// workout, which belongs to exactly one person, so the identity is a
    /// property of the store rather than an argument repeated on each call.
    let user: UserID
    private let eventIDGenerator: @Sendable () -> String
    private let initialScoreFailpoint: SQLiteInitialScoreFailpoint
    /// The muscle-memory rule an earned award pays under (`MuscleMemory` in
    /// IronroadCore). `.default` is the spec's 2×; 1 switches it off.
    private let muscleMemoryRules: MuscleMemory.Rules
    /// `it-quests`'s odds and generation numbers, read by the clue-scroll
    /// judge/issue step the `clueScrollRoll:` commit overload runs.
    private let clueScrollRules: ClueScrollRules
    /// `it-random-events-server`: whether the Drystone Waller and the Gatepost are
    /// drawn and judged beside the clue scrolls, and the rules they read.
    private let liftingVisitorsEnabled: Bool
    /// `ROADWARDEN_ENABLED`: gates the Roadwarden's arrival at an activity's
    /// settlement, exactly as `SQLiteHealthActivityStore`, the answer store
    /// and the sweep already do. Review finding 4 (PR #187, 28 Sep 2026):
    /// this used to reuse `liftingVisitorsEnabled` (`LIFTING_VISITORS_ENABLED`)
    /// for that gate, so which flag decided a linked activity's loot depended
    /// on whether Hevy or Health arrived first — a whichever-arrived-first
    /// difference owner decision 2 forbids.
    private let randomEventsEnabled: Bool
    private let healthVisitorsEnabled: Bool
    private let randomEventRules: RandomEventRules
    /// `IRONROAD_ITEM_MIXING`: whether an activity settled here rolls for the
    /// mixing ingredients, and a new workout uses a waiting drink.
    private let mixingEnabled: Bool
    /// Where a skipped visitor step is reported; the workout still scores.
    private let visitorLogger: Logger
    private let pilotDropRoll: @Sendable () -> Double

    public init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy = .default,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        user: UserID,
        muscleMemoryRules: MuscleMemory.Rules = .default,
        clueScrollRules: ClueScrollRules = .default,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        liftingVisitorsEnabled: Bool = false,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        healthVisitorsEnabled: Bool = false,
        mixingEnabled: Bool = false,
        visitorLogger: Logger = Logger(label: "ironroad.random-events"),
        pilotDropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.energyXPDeadlinePolicy = energyXPDeadlinePolicy
        self.workoutXPFinalizationPolicy = workoutXPFinalizationPolicy
        self.outcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(
            content: content, deliveryCreationEnabled: deliveryCreationEnabled
        )
        self.now = now
        self.user = user
        self.clueScrollRules = clueScrollRules
        self.liftingVisitorsEnabled = liftingVisitorsEnabled
        self.randomEventsEnabled = randomEventsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.randomEventRules = randomEventRules
        self.mixingEnabled = mixingEnabled
        self.visitorLogger = visitorLogger
        self.pilotDropRoll = pilotDropRoll
        self.eventIDGenerator = {
            "evt_" + UUID().uuidString
                .replacingOccurrences(of: "-", with: "")
                .lowercased()
        }
        self.initialScoreFailpoint = .none
        self.muscleMemoryRules = muscleMemoryRules
    }

    init(
        database: IronroadDatabase,
        bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
        energyXPDeadlinePolicy: WorkoutEnergyXPDeadlinePolicy = .default,
        workoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy = .default,
        now: @escaping @Sendable () -> Date = Date.init,
        user: UserID,
        eventIDGenerator: @escaping @Sendable () -> String,
        initialScoreFailpoint: SQLiteInitialScoreFailpoint = .none,
        muscleMemoryRules: MuscleMemory.Rules = .default,
        clueScrollRules: ClueScrollRules = .default,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        deliveryIDGenerator: @escaping @Sendable () -> String = {
            "delivery_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        },
        apnsIDGenerator: @escaping @Sendable () -> UUID = UUID.init,
        terminalOutcomeFailpoint: SQLiteTerminalOutcomeFailpoint = .none,
        liftingVisitorsEnabled: Bool = false,
        randomEventsEnabled: Bool = false,
        randomEventRules: RandomEventRules = .default,
        healthVisitorsEnabled: Bool = false,
        mixingEnabled: Bool = false,
        visitorLogger: Logger = Logger(label: "ironroad.random-events"),
        pilotDropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.muscleMemoryRules = muscleMemoryRules
        self.clueScrollRules = clueScrollRules
        self.liftingVisitorsEnabled = liftingVisitorsEnabled
        self.randomEventsEnabled = randomEventsEnabled
        self.healthVisitorsEnabled = healthVisitorsEnabled
        self.randomEventRules = randomEventRules
        self.mixingEnabled = mixingEnabled
        self.visitorLogger = visitorLogger
        self.pilotDropRoll = pilotDropRoll
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.energyXPDeadlinePolicy = energyXPDeadlinePolicy
        self.workoutXPFinalizationPolicy = workoutXPFinalizationPolicy
        self.outcomeFinalizer = SQLiteWorkoutOutcomeFinalizer(
            content: content, deliveryCreationEnabled: deliveryCreationEnabled,
            deliveryIDGenerator: deliveryIDGenerator, apnsIDGenerator: apnsIDGenerator,
            failpoint: terminalOutcomeFailpoint
        )
        self.now = now
        self.user = user
        self.eventIDGenerator = eventIDGenerator
        self.initialScoreFailpoint = initialScoreFailpoint
    }

    public func bests(
        forExerciseIDs ids: [String]
    ) async throws -> [String: LiftingXP.RollingBest] {
        try await readBests(ids: ids, from: database, for: user)
    }

    public func scoringContext(workoutID: String, at date: Date, exerciseIDs: [String]) async throws -> WorkoutScoringContext {
        try await database.writer.read { db in
            let entry = ProjectionEntry.workout(WorkoutEntry(id: workoutID, occurredAt: date, scoringVersion: ScoringVersion.current.id,
                exercises: [], energyMultiplier: nil, bodyMassKilograms: nil, deleted: false))
            let state = try projectionState(before: entry, at: date, in: db, for: user, bodyMassResolver: bodyMassResolver)
            return WorkoutScoringContext(totals: state.totals, bests: state.rollingBests.filter { exerciseIDs.contains($0.key) })
        }
    }

    public func recoveryEnergyCostContext(workoutID: String, startedAt: Date?,
                                          occurredAt: Date) async throws -> RecoveryEnergyCostContext {
        try await database.writer.read { db in
            try readRecoveryEnergyCostContext(workoutID: workoutID, startedAt: startedAt, occurredAt: occurredAt,
                                              for: user, from: db)
        }
    }

    public func equipmentState() async throws -> EquipmentStatePayload {
        try await database.writer.read { db in
            // `includePending: true` changes nothing here: the only reader of
            // this result is `equippedItemIDs` (for XP boosts), and `update()`
            // never equips a copy while its outcome is pending, so a pending
            // row's `equipped_at` is always NULL regardless of this flag.
            try readEquipmentState(from: db, includePending: true, for: user)
        }
    }

    public func wornOutfit(from ladder: OutfitLadder) async throws -> [WornOutfitPiece] {
        try await database.writer.read { db in
            let levels = try readTotals(in: db, for: user).map { ($0.skill, $0.peakLevel) }
            let worn = try bagReadWorn(db, for: user)
            return try ladder.wornPieces(worn, levelsBySkill: Dictionary(uniqueKeysWithValues: levels),
                                         smithGear: smithPiece(worn[.body], in: db, for: user))
        }
    }

    public func wornBarbellBoosts() async throws -> [EquipmentXPBoost] {
        try await database.writer.read { db in
            let worn = try bagReadWorn(db, for: user)
            guard worn[.weapon].map(Barbells.itemIDs.contains) == true else { return [] }
            let levels = try readTotals(in: db, for: user).map { ($0.skill, $0.peakLevel) }
            return Barbells.boosts(worn: worn, levelsBySkill: Dictionary(uniqueKeysWithValues: levels))
        }
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest]
    ) async throws {
        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)
        try validate(bests: rollingBests)

        try await database.writer.write { db in
            // Claim first. A duplicate cannot move rolling-best state.
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try writeAward(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                muscleMemoryRules: muscleMemoryRules,
                energyHistoryOccurredAt: now(),
                to: db,
                for: user
            )
            try write(bests: rollingBests, to: db, for: user)
        }
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload
    ) async throws {
        if let recoveryEnergyDebit = workout.recoveryEnergyDebit {
            try await commit(
                workoutID: workoutID,
                xpBySkill: xpBySkill,
                kind: kind,
                occurredAt: occurredAt,
                rollingBests: rollingBests,
                workout: workout,
                recoveryEnergyDebit: recoveryEnergyDebit
            )
            return
        }

        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)
        try validate(bests: rollingBests)
        try validateWorkoutHistory(
            workout,
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            occurredAt: occurredAt
        )

        try await database.writer.write { db in
            // The award marker remains first: a duplicate cannot add history
            // rows or move rolling-best state.
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try writeAward(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                muscleMemoryRules: muscleMemoryRules,
                energyHistoryOccurredAt: now(),
                to: db,
                for: user
            )
            // This rung predates `v23-scoring-version` and carries no version
            // of its own (no production caller reaches it — the processor
            // always calls the full commit below), so it stamps the current
            // version rather than a stale literal.
            try writeWorkoutHistory(
                workout, scoringVersion: ScoringVersion.current.id, to: db, for: user
            )
            try write(bests: rollingBests, to: db, for: user)
        }
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit
    ) async throws {
        try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: []
        )
    }

    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop]
    ) async throws {
        _ = try await commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: kind,
            occurredAt: occurredAt,
            rollingBests: rollingBests,
            workout: workout,
            recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops,
            petRolls: [:]
        )
    }

    /// Delegates to the full production commit below with no session drops,
    /// for callers (every existing test double, and any caller predating
    /// `it-drop-table`) that never pass any.
    public func commit(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest],
        workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit,
        equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double]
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
            sessionDrops: []
        )
    }

    /// The full production commit. Everything the pet overload above did,
    /// plus the session drop table's roll (`it-drop-table`), written after
    /// the pet rows in the same transaction. Returns the skills that won a
    /// pet here, unaffected by `sessionDrops`, for the caller to log.
    /// Source-compatible fallback for callers predating `it-quests` (every
    /// existing direct caller of this exact overload — the session-drop
    /// persistence tests among them): delegates to the full production
    /// commit below with no clue-scroll roll. The judge step still runs
    /// against this workout's trace either way — `it-quests` never needed a
    /// winning roll to *judge* an already-active scroll, only to *issue* a
    /// new one — but with no scrolls in play in any of those callers' fixed
    /// state, it is a no-op query, not a behaviour change.
    public func commit(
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
            sessionDrops: sessionDrops,
            clueScrollRoll: nil
        )
    }

    /// Source-compatible fallback for callers that predate `clueScrollChance`
    /// (fixer pass M4 — every existing direct caller of this exact overload,
    /// `SQLiteClueScrollTests`'s own commit helper among them): delegates to
    /// the full production commit below with no chance to re-validate
    /// against, so a roll persists with `chance` left `NULL` on the row
    /// rather than being refused for a check it was never given the means to
    /// pass.
    public func commit(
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
            sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll,
            clueScrollChance: nil
        ).pets
    }

    /// `it-quests`: after `writeSessionDrops`, every one of the user's
    /// active clue scrolls is judged against this workout's trace
    /// (Decisions 3-4), and — only on a winning roll — a new one is issued
    /// (Decisions 1-2). Both run inside this same transaction, so a retried
    /// ingest can never judge or issue twice: `claimAward` throws before
    /// either step is reached. `clueScrollChance` is re-validated against
    /// `clueScrollRoll` before the transaction opens, the pet-roll pattern
    /// (fixer pass M4); both are persisted on the issued row. The returned
    /// `clueScrollOutcome` (fixer pass L2) is `.lost` when no roll was ever
    /// passed, and otherwise whatever the issue step itself decided.
    ///
    /// Source-compatible shim for every caller predating
    /// `v23-scoring-version` (every existing direct caller of this exact
    /// overload, across the test suite — this was the full production
    /// commit before that task): delegates to the full production commit
    /// below, stamping the current scoring version and persisting no
    /// attribution or unit rolls, matching how this rung already behaved
    /// before those two tables existed.
    public func commit(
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
            clueScrollChance: clueScrollChance,
            scoringVersion: ScoringVersion.current.id,
            attribution: [:],
            unitRolls: []
        )
    }

    /// The full production commit (`v23-scoring-version`). Everything the
    /// overload above did, plus: stamps `workout_log.scoring_version` with
    /// `scoringVersion`; after the workout trace, writes one
    /// `workout_exercise_attribution` row per exercise-skill share in
    /// `attribution`, keyed by source exercise index; after the session
    /// drop rows, writes one `session_drop_roll` row per entry of
    /// `unitRolls`, in array order — the seven `SessionDropTable
    /// .default.entries` rolls, the fragment-set pick roll, then the
    /// clue-scroll roll, so a later replay (S1) can reuse exactly these
    /// rolls rather than drawing fresh ones.
    public func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commitScore(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
            rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
            scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls, scoringInput: nil, scoringResult: nil)
    }

    public func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commitScore(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
            rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
            scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls, scoringInput: scoringInput, scoringResult: scoringResult)
    }

    public func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commitScore(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
            rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
            scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls,
            scoringInput: scoringInput, scoringResult: scoringResult, activities: activities)
    }

    /// The full production commit: also saves every gear roll, won or not,
    /// beside the nine session rolls, so the replay inside this commit (and
    /// every later one) turns each win into an unopened loot-box item.
    public func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest], gearRolls: [GearDropRoll]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        try await commitScore(workoutID: workoutID, xpBySkill: xpBySkill, kind: kind, occurredAt: occurredAt,
            rollingBests: rollingBests, workout: workout, recoveryEnergyDebit: recoveryEnergyDebit,
            equipmentDrops: equipmentDrops, petRolls: petRolls, sessionDrops: sessionDrops,
            clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance,
            scoringVersion: scoringVersion, attribution: attribution, unitRolls: unitRolls,
            scoringInput: scoringInput, scoringResult: scoringResult, activities: activities, gearRolls: gearRolls)
    }

    public func activityExerciseIndices(workoutID: String) async throws -> Set<Int> {
        try await database.writer.read { db in
            let recordIDs = try String.fetchAll(db, sql: """
                SELECT record_id FROM activity_record WHERE user_id = ? AND source = 'hevy' AND source_workout_id = ?
                """, arguments: [user.rawValue, workoutID])
            return Set(recordIDs.compactMap { id in id.split(separator: "-").last.flatMap { Int($0) } })
        }
    }

    private func commitScore(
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
        unitRolls: [Double],
        scoringInput: WorkoutScoringInput?,
        scoringResult: WorkoutScoring.Result?,
        activities: [ActivityAwardRequest] = [],
        gearRolls: [GearDropRoll] = []
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome) {
        for request in activities {
            guard request.record.sourceWorkoutID == workoutID, request.record.occurredAt == occurredAt else {
                throw SQLiteStoreValidationError.invalidOccurrenceDate
            }
        }
        try validateXPForAppend(xpBySkill)
        try validate(occurredAt: occurredAt)
        try validate(bests: rollingBests)
        try validateWorkoutHistory(
            workout,
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            occurredAt: occurredAt
        )
        try validateRecoveryEnergyWorkoutDebit(
            recoveryEnergyDebit,
            workoutID: workoutID,
            occurredAt: occurredAt,
            workout: workout
        )
        for equipmentDrop in equipmentDrops {
            let expectedChance = EquipmentDropTable.default.chance(
                for: equipmentDrop.itemID, baseWorkoutXP: equipmentDrop.baseWorkoutXP
            )
            guard WorkoutHistoryConstants.default.reconciles(
                equipmentDrop.chance,
                expectedChance
            ), equipmentDrop.acquiredAt == occurredAt else {
                throw SQLiteEquipmentStoreError.invalidDrop
            }
        }
        try validate(petRolls: petRolls)
        try validate(gearRolls: gearRolls)
        // Without a replay (below) gear wins are written beside the session
        // drops, so the two must not name one item twice.
        try validate(sessionDrops: scoringResult == nil ? sessionDrops + winningSessionDrops(gearRolls) : sessionDrops)
        try validate(clueScrollRoll: clueScrollRoll, clueScrollChance: clueScrollChance)
        try validate(attribution: attribution)
        try validate(unitRolls: unitRolls)
        if scoringResult != nil, unitRolls.count != 9 { throw SQLiteStoreValidationError.invalidUnitRoll }

        return try await database.writer.write { db in
            let committedAt = now()
            let deadlineAt = committedAt
            var previouslyVisibleActivities = try visibleEnergyHistoryActivityIDs(in: db, for: user)
            // Only receipts already terminal before this transaction can be
            // stale notices for a legacy activity newly presented with W.
            var relatedLegacyReceiptIDs = workoutXPFinalizationPolicy == .energyEvidence
                ? Set(try String.fetchAll(db, sql: """
                    SELECT event.source_workout_id FROM game_event event JOIN activity a
                      ON a.user_id = event.user_id AND a.activity_id = event.source_workout_id
                    WHERE event.user_id = ? AND event.state = 'terminal'
                    """, arguments: [user.rawValue])) : Set<String>()
            guard committedAt.timeIntervalSince1970.isFinite,
                  deadlineAt.timeIntervalSince1970.isFinite else {
                throw SQLiteStoreValidationError.invalidEnergyXPCommitDate
            }

            try stampBonusWeekend(workoutID: workoutID, startedAt: workout.startedAt, occurredAt: occurredAt, receivedAt: committedAt, in: db, for: user)
            let beforeTotals = try readTotals(in: db, for: user)
            // Claim first. Any later failure, including the debit insert,
            // rolls this marker and every other score row back together.
            try claimAward(
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                in: db,
                for: user
            )
            try writeAward(
                xpBySkill: xpBySkill,
                workoutID: workoutID,
                kind: kind,
                occurredAt: occurredAt,
                muscleMemoryRules: muscleMemoryRules,
                rawBonusBySkill: scoringResult?.rawMuscleMemoryBonus,
                deferEnergyHistoryUntilScoreCommit: true,
                to: db,
                for: user
            )
            try writeWorkoutHistory(
                workout, scoringVersion: scoringVersion, to: db, for: user
            )
            let pilotBaseXP = scoringResult?.unmodified.xpBySkill.total
                ?? xpBySkill.total
            try writeEquipmentPilotRolls(workoutID: workoutID, baseWorkoutXP: pilotBaseXP,
                acquiredAt: occurredAt, pilotDropRoll: pilotDropRoll, in: db, for: user)
            try writeWorkoutExerciseAttribution(
                attribution,
                workoutID: workoutID,
                to: db,
                for: user
            )
            // Activity scoring stage 2: founds, links or holds pending each
            // row's own activity award in this same transaction, before the
            // causal-suffix replay below folds it. Writes no `xp_event` of
            // its own — the `performReplay(…)` call further down does, from
            // `activityReplayAnchor` (stage 4: a sure link to an earlier
            // activity replays from that activity's own time, not this
            // workout's, or its revised XP never reaches `xp_event`).
            // Settlement is deferred (`settleImmediately: false`): this
            // workout's own `workout_scoring_input` row (below) does not
            // exist yet, and a settling activity's nested replay would
            // otherwise fold this workout without it, refused as missing
            // verified historical input. Collected ids settle once this
            // workout's own causal-suffix replay has landed, further down.
            var activityReplayAnchor: Date?
            var activityIDsToSettle: [String] = []
            for request in activities {
                let resolution = try resolveActivity(request, causeKey: "hevy-import:\(workoutID):\(request.record.recordID)",
                                                     recordedAt: committedAt,
                                                     settlementRules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                                                         randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                                                         mixingEnabled: mixingEnabled, healthVisitorsEnabled: healthVisitorsEnabled),
                                                     settlementFinalizer: outcomeFinalizer, settlementEventID: eventIDGenerator,
                                                     settleImmediately: false, bodyMassResolver: bodyMassResolver,
                                                     in: db, for: user)
                if let anchor = resolution.replayAnchor {
                    activityReplayAnchor = activityReplayAnchor.map { min($0, anchor) } ?? anchor
                }
                switch resolution.kind {
                case .founded: activityIDsToSettle.append(request.activityID)
                case .linked(let activityID, _): activityIDsToSettle.append(activityID)
                case .pending, .duplicate: break
                }
            }
            // Here, not beside the bonus weekend's stamp: a row that has just
            // joined a Watch recording makes the two one session.
            try stampComebackWorkout(workoutID: workoutID, startedAt: workout.startedAt, occurredAt: occurredAt, in: db, for: user)
            if let scoringInput, let scoringResult {
                try validateScoringInput(scoringInput, workoutID: workoutID)
                let json = String(decoding: try JSONEncoder().encode(scoringInput), as: UTF8.self)
                try db.execute(sql: """
                    INSERT INTO workout_scoring_input (user_id, workout_id, input_json) VALUES (?, ?, ?)
                    """, arguments: [user.rawValue, workoutID, json])
                try db.execute(sql: """
                    INSERT INTO workout_base_award (user_id, workout_id, base_xp_before_p, unmodified_base_xp)
                    VALUES (?, ?, ?, ?)
                    """, arguments: [user.rawValue, workoutID,
                        scoringResult.journeyBaseXP,
                        scoringResult.unmodified.xpBySkill.total])
            }
            // The debit's parent history row now exists, but this remains the
            // same GRDB writer transaction as the award and rolling bests.
            try writeRecoveryEnergyWorkoutDebit(
                recoveryEnergyDebit,
                pendingXPDeadlineAt: deadlineAt,
                finalizationPolicy: workoutXPFinalizationPolicy,
                to: db,
                for: user
            )
            var cachedEstimate: CachedEnergyEstimate?
            var committedXPBySkill = xpBySkill
            if let scoringResult {
                // The replay writer rolls unopened rewards from these exact
                // draws, including the initial score. Never seed fresh luck
                // before the real ingest draws have reached the transaction.
                try writeSessionDropRolls(unitRolls, workoutID: workoutID, to: db, for: user)
                try writeGearDropRolls(gearRolls, workoutID: workoutID, to: db, for: user)
                // Before the replay below, which is what pays it. Only a new
                // award comes this way: an edit or a rescore cannot spend one.
                if mixingEnabled, kind == .earned,
                   scoringResult.progressionBeforeEnergy.xpBySkill.contains(where: { $0.key.isLifting && $0.value > 0 }) {
                    try spendWaitingDrink(on: workoutID, in: db, for: user)
                }
                if workoutXPFinalizationPolicy == .immediateNeutral {
                    guard try finalizeNeutralUnavailable(workoutID: workoutID, finalizedAt: committedAt, for: user, in: db) else {
                        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
                    }
                } else {
                    cachedEstimate = try finalizeFromCachedEnergy(workoutID: workoutID, startedAt: recoveryEnergyDebit.startedAt,
                        finalizedAt: committedAt, for: user, in: db)
                }
                // Source + the entire causal suffix commit together. The
                // writer rereads grants, Energy, dated mass and every prior
                // input; no async provider is entered from this transaction.
                // A sure link to an earlier activity (stage 4) replays from
                // that activity's own time when it precedes this workout's.
                let replayAnchor = activityReplayAnchor.map { min($0, occurredAt) } ?? occurredAt
                try performReplay(anchor: replayAnchor, reason: .hevyImport, now: committedAt, in: db, for: user,
                                  bodyMassResolver: bodyMassResolver, beforeTotals: beforeTotals,
                                  causeKey: "hevy-import:\(workoutID)")
                let actualBase = try Double.fetchOne(db, sql: "SELECT unmodified_base_xp FROM workout_base_award WHERE user_id = ? AND workout_id = ?", arguments: [user.rawValue, workoutID])
                let preparedBase = scoringResult.unmodified.xpBySkill.total
                guard let actualBase, WorkoutHistoryConstants.default.reconciles(actualBase, preparedBase) else {
                    throw WorkoutScoring.Error.scoringContextChanged
                }
                let actualXP = try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'", arguments: [user.rawValue, workoutID])
                committedXPBySkill = try Dictionary(uniqueKeysWithValues: actualXP.map { row in
                    guard let skill = Skill(rawValue: row["skill"]) else { throw WorkoutScoring.Error.invalidProgression }
                    return (skill, row["xp"] as Double)
                })
                // Paid for by the replay above, so what breaks here still gave
                // this workout all it had.
                if kind == .earned, let scoringInput, committedXPBySkill.contains(where: { $0.key.isLifting && $0.value > 0 }) {
                    var pieces = scoringInput.outfit?.worn.map(\.itemID) ?? []
                    if scoringInput.exercises.contains(where: { !$0.modifiersBySkill.isEmpty }) {
                        // One barbell is in the hand at a time: a better one, or the Ironbound.
                        if let better = Barbells.behind(scoringInput.equipmentBoostsAtIngest) {
                            pieces.append(better)
                        } else {
                            pieces += EquipmentItemID.allCases.map { ItemID(rawValue: $0.rawValue) }
                        }
                    }
                    try wearGear(pieces,
                                 by: .workout, id: workoutID, at: committedAt, in: db, for: user)
                }
            }
            // Deferred from the loop above: this workout's own historical
            // input now exists, so a settling activity's nested replay can
            // fold it. Settlement is otherwise a no-op here for any activity
            // this workout does not complete or make due.
            for activityID in activityIDsToSettle {
                try settleActivity(activityID, now: committedAt,
                                   rules: HealthSessionRewardRules(clueScrollRules: clueScrollRules,
                                       randomEventsEnabled: randomEventsEnabled, randomEventRules: randomEventRules,
                                       mixingEnabled: mixingEnabled, healthVisitorsEnabled: healthVisitorsEnabled),
                                   finalizer: outcomeFinalizer, eventIDGenerator: eventIDGenerator,
                                   bodyMassResolver: bodyMassResolver, in: db, for: user)
            }
            for equipmentDrop in equipmentDrops {
                try writeEquipmentDrop(
                    equipmentDrop,
                    workoutID: workoutID,
                    to: db,
                    for: user
                )
            }
            // The workout_log row this FK needs now exists. Skipped when a
            // pet for the skill is already owned, so "never rolled again" is
            // a fast no-op rather than a redundant roll thrown away.
            let wonPets = try writeSkillPetDrops(
                petRolls,
                xpBySkill: committedXPBySkill,
                workoutID: workoutID,
                acquiredAt: occurredAt,
                to: db,
                for: user
            )
            if scoringResult == nil {
                try writeSessionDrops(sessionDrops + winningSessionDrops(gearRolls),
                                      workoutID: workoutID, occurredAt: occurredAt, to: db, for: user)
                try writeSessionDropRolls(unitRolls, workoutID: workoutID, to: db, for: user)
                try writeGearDropRolls(gearRolls, workoutID: workoutID, to: db, for: user)
            }
            // `it-quests`: judge every active scroll against this workout's
            // trace first, then issue a new one from this session's own
            // roll — in that order, so a scroll issued by this very workout
            // is never a candidate to be completed by it (it does not exist
            // yet when the judge query runs).
            let clueScrollSession = ClueScrollSession.from(workout: workout)
            try judgeClueScrolls(
                db: db,
                workoutID: workoutID,
                occurredAt: occurredAt,
                session: clueScrollSession,
                for: user
            )
            let clueScrollOutcome: ClueScrollIssueOutcome
            if let clueScrollRoll {
                clueScrollOutcome = try issueClueScroll(
                    db: db,
                    user: user,
                    at: occurredAt,
                    source: .session,
                    sourceRef: workoutID,
                    rules: clueScrollRules,
                    roll: clueScrollRoll,
                    chance: clueScrollChance
                ).outcome
            } else {
                clueScrollOutcome = .lost
            }
            if liftingVisitorsEnabled {
                // A visitor is a bonus on the workout, never a condition of it.
                // Any failure rolls back only the visitor work, including a
                // completion and grant it had already made, and the workout
                // still scores. The likeliest is a visit a later build wrote
                // that this build cannot decode. The log names the error's
                // type, never the stored visit.
                do {
                    try db.inSavepoint {
                        try runLiftingVisitors(workout: workout, occurredAt: occurredAt, now: committedAt,
                            rules: randomEventRules, bodyMassResolver: bodyMassResolver,
                            deliveryCreationEnabled: deliveryCreationEnabled, in: db, for: user)
                        return .commit
                    }
                } catch {
                    visitorLogger.error("Lifting visitors skipped; the workout scored without them", metadata: [
                        "workoutID": .string(workoutID),
                        "errorType": .string(String(reflecting: type(of: error)))
                    ])
                }
            }
            if scoringInput == nil { try write(bests: rollingBests, to: db, for: user) }
            try writePendingWorkoutEventShell(
                eventID: eventIDGenerator(),
                workoutID: workoutID,
                workoutTitle: workout.title,
                occurredAt: occurredAt,
                createdAt: committedAt,
                to: db,
                for: user
            )
            if initialScoreFailpoint == .afterEventShell {
                throw SQLiteInitialScoreInjectedFailure.afterEventShell
            }
            do {
                if scoringInput == nil {
                    if workoutXPFinalizationPolicy == .immediateNeutral {
                        guard try finalizeNeutralUnavailable(workoutID: workoutID, finalizedAt: committedAt, for: user, in: db) else {
                            throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
                        }
                    } else {
                        cachedEstimate = try finalizeFromCachedEnergy(workoutID: workoutID, startedAt: recoveryEnergyDebit.startedAt,
                            finalizedAt: committedAt, for: user, in: db)
                    }
                }
                guard let energy = try readRecoveryEnergyXPOutcome(
                    workoutID: workoutID, for: user, from: db
                ) else {
                    throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
                }
                if kind == .earned {
                    try applyWhetstones(sessionID: workoutID, occurredAt: occurredAt, at: committedAt,
                                        deferEnergyHistoryUntilScoreCommit: true, in: db, for: user)
                }
                _ = try outcomeFinalizer.finalizeWorkoutOutcome(
                    workoutID: workoutID, terminalEnergy: energy,
                    finalizedAt: committedAt, for: user, in: db, beforeTotals: beforeTotals
                )
            }
            // This award's complete mutation includes terminal Energy and every
            // nested settlement. Replay runs own their intermediate deltas; the
            // stable award key records only the remaining final difference.
            try reconcileProtectedEnergyHistory(operation: .award(id: workoutID, kind: kind, at: committedAt), in: db, for: user)
            if workoutXPFinalizationPolicy == .energyEvidence {
                try db.execute(sql: """
                    UPDATE recovery_energy_xp_outcome SET scored_status = status, scored_tier = tier,
                        scored_balance = pre_workout_balance, scored_multiplier_numerator = multiplier_numerator,
                        scored_multiplier_denominator = multiplier_denominator
                    WHERE user_id = ? AND workout_id = ? AND scored_status IS NULL
                    """, arguments: [user.rawValue, workoutID])
                try captureInitialEnergyHistory(source: .init(kind: "award", id: workoutID, capturedAt: committedAt,
                    energyWorkoutID: workoutID), in: db, for: user)
                // The initial cached publication also freezes existing activity
                // credit newly presented with this workout, never unrelated history.
                let presentedActivityIDs = try String.fetchAll(db, sql: """
                    SELECT activity_id FROM activity_record WHERE user_id = ? AND source = 'hevy'
                      AND source_workout_id = ? AND link_state IN ('founding', 'linked', 'pending', 'separated')
                    """, arguments: [user.rawValue, workoutID])
                relatedLegacyReceiptIDs.formIntersection(previouslyVisibleActivities)
                relatedLegacyReceiptIDs.formIntersection(presentedActivityIDs)
                previouslyVisibleActivities.subtract(presentedActivityIDs)
            }
            try capturePublishedActivityEnergyHistory(excluding: previouslyVisibleActivities,
                relatedLegacyReceiptIDs: relatedLegacyReceiptIDs, at: committedAt, in: db, for: user)
            if initialScoreFailpoint == .afterEnergyHistory { throw SQLiteInitialScoreInjectedFailure.afterEnergyHistory }
            // Shadow failure can never turn a neutral workout into a failed ingest.
            if workoutXPFinalizationPolicy == .immediateNeutral {
                do {
                    let shadow = try shadowEstimate(workoutID: workoutID, startedAt: recoveryEnergyDebit.startedAt,
                        at: committedAt, for: user, in: db)
                    visitorLogger.info("Energy shadow estimate", metadata: ["user_id": .string(user.rawValue), "workout_id": .string(workoutID),
                        "tier": .string(shadow.tier?.rawValue ?? "none"),
                        "snapshot_age_seconds": .string(shadow.snapshotAge.map { String($0) } ?? "none")])
                } catch {
                    visitorLogger.warning("Energy shadow estimate unavailable", metadata: [
                        "user_id": .string(user.rawValue), "workout_id": .string(workoutID)])
                }
            } else {
                if let estimate = cachedEstimate, let tier = estimate.tier {
                    visitorLogger.info("Workout scored from cached Energy", metadata: ["user_id": .string(user.rawValue), "workout_id": .string(workoutID),
                        "tier": .string(tier.rawValue),
                        "snapshot_age_minutes": .string(estimate.snapshotAge.map { String($0 / 60) } ?? "none"),
                        "ticks": .string(String(estimate.ticks)), "debits": .string(String(estimate.debits))])
                } else {
                    var metadata: Logger.Metadata = ["user_id": .string(user.rawValue), "workout_id": .string(workoutID)]
                    if let startedAt = recoveryEnergyDebit.startedAt {
                        if let old = try tooOldEnergyReading(before: startedAt, for: user, in: db) {
                            metadata["reason"] = "reading too old"
                            metadata["reading_seconds_before_start"] = .string(String(old.age))
                            metadata["newest_reading_seconds_before_start"] = .string(String(old.newestAge))
                        } else {
                            metadata["reason"] = "no snapshot"
                        }
                    } else {
                        metadata["reason"] = "no start time"
                    }
                    visitorLogger.warning("Workout scored provisionally", metadata: metadata)
                }
            }
            try writeWorkoutCalculationReceipt(workout: workout, scoringInput: scoringInput,
                scoringVersion: scoringVersion, estimate: cachedEstimate, beforeTotals: beforeTotals,
                recordedAt: committedAt, bodyMassResolver: bodyMassResolver, in: db, for: user)
            return (pets: wonPets, clueScrollOutcome: clueScrollOutcome)
        }
    }
}

private func writePendingWorkoutEventShell(
    eventID: String,
    workoutID: String,
    workoutTitle: String,
    occurredAt: Date,
    createdAt: Date,
    to db: Database,
    for user: UserID
) throws {
    guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
        throw SQLiteStoreValidationError.invalidWorkoutEventID
    }
    let title = WorkoutOutcomeText.sanitizedWorkoutTitle(workoutTitle)

    try db.execute(
        sql: """
            UPDATE recovery_energy_xp_outcome
            SET event_schema_version = 1
            WHERE workout_id = ? AND user_id = ? AND event_schema_version IS NULL
            """,
        arguments: [workoutID, user.rawValue]
    )
    guard db.changesCount == 1 else {
        throw SQLiteRecoveryEnergyXPError.invalidStoredOutcome(workoutID: workoutID)
    }

    try db.execute(
        sql: """
            INSERT INTO game_event (
                user_id, event_id, schema_version, source, source_workout_id,
                workout_id, workout_title, occurred_at, created_at, state
            ) VALUES (?, ?, 1, 'hevy', ?, ?, ?, ?, ?, 'pending')
            """,
        arguments: [
            user.rawValue,
            eventID,
            workoutID,
            workoutID,
            title,
            occurredAt.timeIntervalSince1970,
            createdAt.timeIntervalSince1970
        ]
    )
}

func claimAward(
    workoutID: String,
    kind: XPKind,
    occurredAt: Date,
    in db: Database,
    for user: UserID
) throws {
    try db.execute(
        sql: """
            INSERT INTO xp_award (workout_id, kind, occurred_at, user_id)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(workout_id, kind) DO NOTHING
            """,
        arguments: [
            workoutID, kind.rawValue,
            occurredAt.timeIntervalSince1970, user.rawValue
        ]
    )
    guard db.changesCount == 1 else {
        throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
    }
}

func write(
    xpBySkill: [Skill: Double],
    workoutID: String,
    kind: XPKind,
    occurredAt: Date,
    to db: Database,
    for user: UserID
) throws {
    for (skill, xp) in xpBySkill.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
        try db.execute(
            sql: """
                INSERT INTO xp_event
                    (workout_id, skill, xp, kind, occurred_at, user_id)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                workoutID,
                skill.rawValue,
                xp,
                kind.rawValue,
                occurredAt.timeIntervalSince1970,
                user.rawValue
            ]
        )
    }
}

private func readTotals(
    from database: IronroadDatabase,
    for user: UserID
) async throws -> [SkillTotals] {
    try await database.writer.read { db in
        try readTotals(in: db, for: user)
    }
}

/// The totals as of the caller's transaction. The score commit reads them
/// here, inside its own write transaction, to price a session's muscle-memory
/// bonus against the total the skill has at that instant.
func readTotals(
    in db: Database,
    for user: UserID,
    excludingEarnedWorkoutID: String? = nil
) throws -> [SkillTotals] {
    // One transaction for all three queries, so a decay row appended by a
    // concurrent evaluation between two separate reads cannot leave `earned`
    // and `decayed` describing two different instants.
    let (sums, decayed, muscleMemory): (
        [String: [String: Double]], [String: Double], [String: Double]
    ) = try {
            let sums: [String: [String: Double]] = try Row.fetchAll(
                db,
                sql: """
                    SELECT event.skill, event.kind,
                           SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS total
                    FROM xp_event event
                    LEFT JOIN recovery_energy_xp_outcome outcome
                      ON \(activityAwareEnergyOutcomeJoinSQL())
                    WHERE event.user_id = ?
                      AND (? IS NULL OR event.kind <> 'earned' OR event.workout_id <> ?)
                    GROUP BY event.skill, event.kind
                    """,
                arguments: [user.rawValue, excludingEarnedWorkoutID, excludingEarnedWorkoutID]
            ).reduce(into: [:]) { result, row in
                let skill: String = row["skill"]
                let kind: String = row["kind"]
                result[skill, default: [:]][kind] = row["total"]
            }

            // Atrophy's append-only decay log, summed per skill. Never
            // joined into the query above: it has no `kind` and no
            // relationship to `xp_award`, and folding it in as a third
            // `kind` would make `validateXPForAppend`'s `XPKind` enum lie
            // about what it enumerates.
            let decayed: [String: Double] = try Row.fetchAll(
                db,
                sql: """
                    SELECT skill, SUM(xp_removed) AS total
                    FROM skill_decay_event
                    WHERE user_id = ?
                    GROUP BY skill
                    """,
                arguments: [user.rawValue]
            ).reduce(into: [:]) { result, row in
                let skill: String = row["skill"]
                result[skill] = row["total"]
            }

            // Muscle memory's append-only bonus log, summed per skill under
            // the same Energy projection as `xp_event` (the bonus is part of
            // the session's XP, so it is scaled as the session is, and a
            // pending outcome hides it the way it hides the earned rows).
            // The projection reads `event.kind`, which this log does not
            // store because every row of it is earned-flavoured by
            // construction, so the subquery supplies the constant. Kept out
            // of `xp_event` for the reason the v14 migration gives.
            let muscleMemory: [String: Double] = try Row.fetchAll(
                db,
                sql: """
                    SELECT event.skill,
                           SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS total
                    FROM (
                        SELECT user_id, workout_id, skill, xp_bonus AS xp, 'earned' AS kind
                        FROM muscle_memory_event
                        WHERE user_id = ?
                          AND (? IS NULL OR workout_id <> ?)
                    ) event
                    LEFT JOIN recovery_energy_xp_outcome outcome
                      ON \(activityAwareEnergyOutcomeJoinSQL())
                    GROUP BY event.skill
                    """,
                arguments: [user.rawValue, excludingEarnedWorkoutID, excludingEarnedWorkoutID]
            ).reduce(into: [:]) { result, row in
                let skill: String = row["skill"]
                result[skill] = row["total"]
            }

            return (sums, decayed, muscleMemory)
        }()

    return Skill.allCases.map { skill in
        let values = sums[skill.rawValue] ?? [:]
        return SkillTotals(
            skill: skill,
            earned: values[XPKind.earned.rawValue] ?? 0,
            granted: values[XPKind.granted.rawValue] ?? 0,
            decayed: decayed[skill.rawValue] ?? 0,
            muscleMemory: muscleMemory[skill.rawValue] ?? 0
        )
    }
}

/// Writes one award's per-skill rows and, for an earned award, the
/// muscle-memory bonus rows beside them, all in the caller's transaction and
/// after the caller has claimed the `xp_award` marker — so a retry that fails
/// the claim writes neither.
///
/// The bonus is priced against the totals *before* this award: base XP earned
/// while the skill's total sits below the XP threshold of its `peakLevel`
/// pays `rules.multiplier`×, and the extra is the bonus. Granted XP (lamps,
/// QA grants) pays nothing: the spec's sentence is about XP *earned* toward a
/// level previously held.
func writeAward(
    xpBySkill: [Skill: Double],
    workoutID: String,
    kind: XPKind,
    occurredAt: Date,
    muscleMemoryRules: MuscleMemory.Rules,
    rawBonusBySkill: [Skill: Double]? = nil,
    energyHistoryOwner: EnergyHistoryMutationOwner = .ordinary,
    energyHistoryOccurredAt: Date? = nil,
    deferEnergyHistoryUntilScoreCommit: Bool = false,
    to db: Database,
    for user: UserID
) throws {
    try validateFiniteTotals(afterAdding: xpBySkill, in: db, for: user)
    let bonusBySkill = try rawBonusBySkill ?? (kind == .earned
        ? try muscleMemoryBonus(
            forEarned: xpBySkill, rules: muscleMemoryRules, in: db, for: user
        )
        : [:])
    try write(
        xpBySkill: xpBySkill,
        workoutID: workoutID,
        kind: kind,
        occurredAt: occurredAt,
        to: db,
        for: user
    )
    try writeMuscleMemory(
        bonusBySkill: bonusBySkill,
        workoutID: workoutID,
        occurredAt: occurredAt,
        to: db,
        for: user
    )
    if !deferEnergyHistoryUntilScoreCommit {
        try reconcileProtectedEnergyHistory(operation: .award(id: workoutID, kind: kind, at: energyHistoryOccurredAt ?? occurredAt),
            in: db, for: user, owner: energyHistoryOwner)
    }
}

/// The muscle-memory bonus each skill in `xpBySkill` earns on this award,
/// omitting skills that earn none. Reads the totals inside the caller's
/// transaction, so a decay row landing concurrently cannot change the price
/// between the read and the write.
func muscleMemoryBonus(
    forEarned xpBySkill: [Skill: Double],
    rules: MuscleMemory.Rules,
    in db: Database,
    for user: UserID
) throws -> [Skill: Double] {
    try MuscleMemory.validate(rules)
    guard !xpBySkill.isEmpty, rules.multiplier > 1 else { return [:] }
    let totals = try readTotals(in: db, for: user)
    var bonusBySkill: [Skill: Double] = [:]
    for totals in totals {
        guard let baseXP = xpBySkill[totals.skill] else { continue }
        let bonus = MuscleMemory.bonus(
            baseXP: baseXP,
            total: totals.total,
            peakLevel: totals.peakLevel,
            rules: rules
        )
        guard bonus > 0, bonus.isFinite else { continue }
        bonusBySkill[totals.skill] = bonus
    }
    return bonusBySkill
}

private func writeMuscleMemory(
    bonusBySkill: [Skill: Double],
    workoutID: String,
    occurredAt: Date,
    to db: Database,
    for user: UserID
) throws {
    for (skill, bonus) in bonusBySkill.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
        try db.execute(
            sql: """
                INSERT INTO muscle_memory_event
                    (user_id, workout_id, skill, xp_bonus, occurred_at)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue,
                workoutID,
                skill.rawValue,
                bonus,
                occurredAt.timeIntervalSince1970
            ]
        )
    }
}

private func readBests(
    ids: [String],
    from database: IronroadDatabase,
    for user: UserID
) async throws -> [String: LiftingXP.RollingBest] {
    let ids = Array(Set(ids))
    guard !ids.isEmpty else { return [:] }

    return try await database.writer.read { db in
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT exercise_id, peak, reference_value, last_observation
                FROM rolling_best
                WHERE user_id = ? AND exercise_id IN (\(placeholders))
                """,
            arguments: StatementArguments([user.rawValue] + ids)
        )

        return try rows.reduce(into: [:]) { result, row in
            let exerciseID: String = row["exercise_id"]
            let best = LiftingXP.RollingBest(
                peak: row["peak"],
                referenceValue: row["reference_value"],
                lastObservation: Date(timeIntervalSince1970: row["last_observation"])
            )
            try validate(bests: [exerciseID: best])
            result[exerciseID] = best
        }
    }
}

private func write(
    bests: [String: LiftingXP.RollingBest],
    to db: Database,
    for user: UserID
) throws {
    for (exerciseID, best) in bests.sorted(by: { $0.key < $1.key }) {
        try db.execute(
            sql: """
                INSERT INTO rolling_best
                    (user_id, exercise_id, peak, reference_value, last_observation)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(user_id, exercise_id) DO UPDATE SET
                    peak = excluded.peak,
                    reference_value = excluded.reference_value,
                    last_observation = excluded.last_observation
                """,
            arguments: [
                user.rawValue,
                exerciseID,
                best.peak,
                best.referenceValue,
                best.lastObservation.timeIntervalSince1970
            ]
        )
    }
}

func validate(occurredAt: Date) throws {
    guard occurredAt.timeIntervalSince1970.isFinite else {
        throw SQLiteStoreValidationError.invalidOccurrenceDate
    }
}

func validateFiniteTotals(
    afterAdding xpBySkill: [Skill: Double],
    in db: Database,
    for user: UserID
) throws {
    for (skill, xp) in xpBySkill {
        let existing = try Double.fetchOne(
            db,
            sql: """
                SELECT COALESCE(SUM(xp), 0) FROM xp_event
                WHERE skill = ? AND user_id = ?
                """,
            arguments: [skill.rawValue, user.rawValue]
        ) ?? 0
        guard (existing + xp).isFinite else {
            throw InvalidXPAppend(skill: skill, xp: xp)
        }
    }
}

/// Every roll must be a unit value in `[0, 1)`, the same shape `dropRoll()`
/// promises the Barbell. Checked before the transaction so a bad roll is
/// refused before the award marker is claimed, exactly as a bad rolling-best
/// or equipment drop is.
func validate(petRolls: [Skill: Double]) throws {
    for (skill, roll) in petRolls {
        guard roll.isFinite, (0..<1).contains(roll) else {
            throw SQLiteStoreValidationError.invalidPetRoll(skill: skill)
        }
    }
}

/// The store's own re-check of a session drop roll, independent of
/// `SessionDropTable.roll`'s own recovery from a malformed input: a corrupt
/// or out-of-range roll must fail this write with a thrown error rather than
/// reach SQL. Checked before the transaction, the same as `petRolls`. Also
/// rejects a duplicate `itemID` within the same commit: `session_drop`'s
/// `UNIQUE (user_id, workout_id, item_id)` would otherwise only be hit inside
/// the transaction, rolling back the whole XP award alongside it — the worst
/// failure this codebase has, so this check refuses it before that
/// transaction is ever opened.
func validate(sessionDrops: [SessionDropRoll]) throws {
    var seenItemIDs: Set<ItemID> = []
    for drop in sessionDrops {
        guard drop.quantity > 0,
              drop.roll.isFinite, (0..<1).contains(drop.roll),
              drop.chance.isFinite, drop.chance > 0, drop.chance <= 1,
              drop.roll < drop.chance
        else {
            throw SQLiteStoreValidationError.invalidSessionDropRoll(itemID: drop.itemID)
        }
        guard seenItemIDs.insert(drop.itemID).inserted else {
            throw SQLiteStoreValidationError.duplicateSessionDropItemID(itemID: drop.itemID)
        }
    }
}

/// The same pre-transaction re-check `sessionDrops` gets, for every gear
/// roll whether it won or not: each is stored, and a replay re-judges it from
/// `roll` and `one_in` alone, so neither may reach SQL malformed.
/// `gear_drop_roll`'s primary key is the item, so a duplicate is refused here
/// rather than rolling back the whole award inside the transaction.
func validate(gearRolls: [GearDropRoll]) throws {
    var seenItemIDs: Set<ItemID> = []
    for gear in gearRolls {
        guard !gear.itemID.rawValue.isEmpty,
              gear.roll.isFinite, (0..<1).contains(gear.roll),
              gear.oneIn.isFinite, gear.oneIn >= 1,
              gear.chance.isFinite, (0...1).contains(gear.chance)
        else {
            throw SQLiteStoreValidationError.invalidGearDropRoll(itemID: gear.itemID)
        }
        guard seenItemIDs.insert(gear.itemID).inserted else {
            throw SQLiteStoreValidationError.duplicateGearDropItemID(itemID: gear.itemID)
        }
    }
}

/// The same pre-transaction re-check `sessionDrops` gets, for `it-quests`'s
/// own roll (fixer pass M4): `nil` is always fine (no roll drawn, or a
/// caller that predates `clueScrollChance`, source-compatibly passing
/// `nil`); a non-nil roll must be a finite unit value in `[0, 1)` on its
/// own, and — only when a chance is actually supplied to check it against —
/// that chance must be finite in `(0, 1]` with the roll strictly beneath it.
/// A caller that supplies a roll with no chance to validate it against
/// (the source-compatible fallback overload) is deliberately not refused
/// here: it simply persists with `chance` left `NULL` on the row.
func validate(clueScrollRoll: Double?, clueScrollChance: Double?) throws {
    guard let clueScrollRoll else { return }
    guard clueScrollRoll.isFinite, (0..<1).contains(clueScrollRoll) else {
        throw SQLiteStoreValidationError.invalidClueScrollRoll
    }
    guard let clueScrollChance else { return }
    guard clueScrollChance.isFinite, clueScrollChance > 0, clueScrollChance <= 1,
          clueScrollRoll < clueScrollChance
    else {
        throw SQLiteStoreValidationError.invalidClueScrollRoll
    }
}

/// Every share must be finite and non-negative — the same bound the
/// adapter's own raw shares satisfy (a primary's 1.0 and each secondary's
/// 0.33, `MuscleGroupAttribution.Constants.default`, both absolute and
/// never negative). Checked before the transaction, the same as every
/// other roll and share this store persists.
func validate(attribution: [Int: [Skill: Double]]) throws {
    for (exerciseIndex, shares) in attribution {
        for (skill, share) in shares {
            guard share.isFinite, share >= 0 else {
                throw SQLiteStoreValidationError.invalidAttributionShare(
                    exerciseIndex: exerciseIndex, skill: skill
                )
            }
        }
    }
}

/// Every stored unit roll must be a unit value in `[0, 1)`, the same shape
/// `dropRoll()` promises every other roll this store persists. Checked
/// before the transaction, the same as `petRolls` and `sessionDrops`.
func validate(unitRolls: [Double]) throws {
    for roll in unitRolls {
        guard roll.isFinite, (0..<1).contains(roll) else {
            throw SQLiteStoreValidationError.invalidUnitRoll
        }
    }
}

/// Writes one `workout_exercise_attribution` row per exercise-skill share,
/// after the caller has already written this workout's `workout_exercise`
/// rows (`writeWorkoutHistory`) — the FK this table carries needs them to
/// already exist. Sorted for a deterministic write order, the same
/// convention `write(xpBySkill:...)` and `write(bests:...)` follow.
func writeWorkoutExerciseAttribution(
    _ attribution: [Int: [Skill: Double]],
    workoutID: String,
    to db: Database,
    for user: UserID
) throws {
    for (exerciseIndex, shares) in attribution.sorted(by: { $0.key < $1.key }) {
        for (skill, share) in shares.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            try db.execute(
                sql: """
                    INSERT INTO workout_exercise_attribution (
                        user_id, workout_id, exercise_index, skill, share
                    ) VALUES (?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue, workoutID, exerciseIndex, skill.rawValue, share
                ]
            )
        }
    }
}

/// Writes one `session_drop_roll` row per entry of `unitRolls`, in array
/// order — `entry_index` is that position, `0` through `unitRolls.count -
/// 1`. Shared scoring writes these before replay materialises session drops;
/// legacy commit overloads keep their original same-transaction write order.
/// Each row names the table it was rolled on, which every later replay judges
/// it by.
func writeSessionDropRolls(
    _ unitRolls: [Double],
    tableVersion: Int = SessionDropTable.default.version,
    workoutID: String,
    to db: Database,
    for user: UserID
) throws {
    for (entryIndex, roll) in unitRolls.enumerated() {
        try db.execute(
            sql: """
                INSERT INTO session_drop_roll (
                    user_id, workout_id, entry_index, roll, table_version
                ) VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [user.rawValue, workoutID, entryIndex, roll, tableVersion]
        )
    }
}

/// Writes one `gear_drop_roll` row per gear roll, won or not, with the odds
/// it was drawn at. Like `writeSessionDropRolls`, shared scoring writes these
/// before replay, which turns each win into an unopened `session_drop` row.
func writeGearDropRolls(
    _ gearRolls: [GearDropRoll],
    workoutID: String,
    to db: Database,
    for user: UserID
) throws {
    for gear in gearRolls {
        try db.execute(
            sql: """
                INSERT INTO gear_drop_roll (user_id, workout_id, item_id, roll, one_in)
                VALUES (?, ?, ?, ?, ?)
                """,
            arguments: [user.rawValue, workoutID, gear.itemID.rawValue, gear.roll, gear.oneIn]
        )
    }
}

/// A won gear roll is one unopened item in the loot box, written exactly as a
/// session-table win is, so opening it into the bag needs nothing new.
func winningSessionDrops(_ gearRolls: [GearDropRoll]) -> [SessionDropRoll] {
    gearRolls.filter(\.won).map {
        SessionDropRoll(itemID: $0.itemID, quantity: 1, roll: $0.roll, chance: $0.chance)
    }
}

func validate(bests: [String: LiftingXP.RollingBest]) throws {
    for (exerciseID, best) in bests {
        guard best.peak.isFinite,
              best.peak > 0,
              best.referenceValue.isFinite,
              best.referenceValue > 0,
              best.lastObservation.timeIntervalSince1970.isFinite
        else {
            throw SQLiteStoreValidationError.invalidRollingBest(
                exerciseID: exerciseID
            )
        }
    }
}
