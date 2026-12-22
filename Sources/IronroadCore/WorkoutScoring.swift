import Foundation

/// Original provider coordinates, independent of the scorer's template merging.
public struct WorkoutSetCoordinate: Codable, Hashable, Sendable {
    public let exerciseIndex: Int
    public let setIndex: Int

    public init(exerciseIndex: Int, setIndex: Int) {
        self.exerciseIndex = exerciseIndex
        self.setIndex = setIndex
    }
}

/// Missing historical provenance beside the existing raw history. Raw weight,
/// repetitions, set kind and occurrence time stay in their existing columns.
public struct WorkoutScoringInput: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let bodyMassAtIngestKilograms: Double
    public let exercises: [Exercise]
    public let equipmentBoostsAtIngest: [EquipmentXPBoost]
    /// The outfit worn, and the find rolled, when the workout first arrived.
    /// Nil, and absent from the saved record, unless the gear engine was on.
    public let outfit: OutfitAtIngest?

    public init(bodyMassAtIngestKilograms: Double, exercises: [Exercise], schemaVersion: Int = 1,
                equipmentBoostsAtIngest: [EquipmentXPBoost] = [], outfit: OutfitAtIngest? = nil) {
        self.schemaVersion = schemaVersion
        self.bodyMassAtIngestKilograms = bodyMassAtIngestKilograms
        self.exercises = exercises
        self.equipmentBoostsAtIngest = equipmentBoostsAtIngest
        self.outfit = outfit
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public let sourceExerciseIndex: Int
        public let exerciseType: String
        public let sets: [SetInput]
        public let modifiersBySkill: [Skill: Double]

        public init(sourceExerciseIndex: Int, exerciseType: String, sets: [SetInput], modifiersBySkill: [Skill: Double]) {
            self.sourceExerciseIndex = sourceExerciseIndex
            self.exerciseType = exerciseType
            self.sets = sets
            self.modifiersBySkill = modifiersBySkill
        }
    }

    public struct SetInput: Codable, Equatable, Sendable {
        public let sourceSetIndex: Int
        public let effectiveLoadAtIngest: Double?

        /// Every raw set has an entry. Nil records omission by the initial
        /// adapter; a value records its effective load even when the scorer
        /// subsequently leaves an unrecognised set unscored.
        public init(sourceSetIndex: Int, effectiveLoadAtIngest: Double?) {
            self.sourceSetIndex = sourceSetIndex
            self.effectiveLoadAtIngest = effectiveLoadAtIngest
        }
    }
}

/// One versioned calculation for ingestion and replay. These results are all
/// before Energy; pending/terminal visibility belongs to the projection.
public enum WorkoutScoring {
    public enum Error: Swift.Error, Equatable, Sendable {
        case invalidProgression
        case bodyMassRequired
        case invalidModifier
        /// Preparation happened outside the writer; retry against the new
        /// causal prefix when another transaction changed the base inputs.
        case scoringContextChanged
    }

    public struct Result: Sendable, Equatable {
        public let unmodified: LiftingXP.Result
        public let baseBeforeP: LiftingXP.Result
        public let progressionBeforeEnergy: LiftingXP.Result
        public let rawMuscleMemoryBonus: [Skill: Double]
        /// Workout XP at today's rate with worn gear, before any gear-led
        /// share and the level bonus. An outfit find's odds are read from it.
        public let gearedXP: Double
        /// What Move Points are paid on. Under a gear-led version it is the
        /// work alone, so neither the reduced share nor an outfit changes how
        /// far a workout walks; earlier versions keep counting worn gear.
        public let journeyBaseXP: Double
    }

    public struct GradedAward: Sendable, Equatable {
        public let progressionBeforeEnergy: [Skill: Double]
        public let rawMuscleMemoryBonus: [Skill: Double]
        public let multiplierBySkill: [Skill: Double]
    }

    public static func calculate(
        exercises: [LiftingXP.Exercise],
        at date: Date,
        version: ScoringVersion,
        totalsBefore: [Skill: SkillTotals],
        bodyMassKilograms: Double?,
        modifiersByExerciseID: [String: [Skill: Double]] = [:]
    ) throws -> Result {
        try validate(totals: totalsBefore)
        let lifting = try LiftingXP.calculate(exercises: exercises, at: date, constants: version.lifting)
        let byID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
        let unmodified: LiftingXP.Result
        if let exponent = version.strengthExponent {
            guard let mass = bodyMassKilograms, mass.isFinite, mass > 0,
                  exponent.isFinite, exponent >= 0 else { throw Error.bodyMassRequired }
            unmodified = try map(lifting) { row, _ in
                guard row.isScored else { return 1 }
                guard let exercise = byID[row.exerciseID], exercise.sets.indices.contains(row.setIndex) else {
                    throw Error.invalidProgression
                }
                let set = exercise.sets[row.setIndex]
                let estimate = try LiftingXP.estimatedOneRepMax(
                    weightKilograms: set.weightKilograms, repetitions: set.repetitions,
                    constants: version.lifting
                )
                return pow(estimate / mass, exponent)
            }
        } else {
            unmodified = lifting
        }
        for modifiers in modifiersByExerciseID.values {
            guard modifiers.values.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw Error.invalidModifier }
        }
        let geared = try map(unmodified) { row, skill in
            modifiersByExerciseID[row.exerciseID]?[skill] ?? 1
        }
        let base = try version.gearLed.map { gearLed in try map(geared) { _, _ in gearLed.liftingShare } } ?? geared
        let graded = try gradeBase(base.xpBySkill, version: version, totalsBefore: totalsBefore)
        let progression = try map(base) { _, skill in graded.multiplierBySkill[skill] ?? 1 }
        return Result(
            unmodified: unmodified, baseBeforeP: base, progressionBeforeEnergy: progression,
            rawMuscleMemoryBonus: graded.rawMuscleMemoryBonus,
            gearedXP: geared.xpBySkill.values.reduce(0, +),
            journeyBaseXP: (version.gearLed == nil ? base : unmodified).xpBySkill.values.reduce(0, +)
        )
    }

    /// Derived awards carry their client-computed base. They take server P
    /// under the stamped version, without applying lifting S a second time.
    /// Gear-led versions pay the lifting skills in them at the rate of a set,
    /// or a run would become the quickest way to train legs.
    public static func grade(
        baseXPBySkill: [Skill: Double], version: ScoringVersion, totalsBefore: [Skill: SkillTotals]
    ) throws -> GradedAward {
        let share = version.gearLed?.liftingShare ?? 1
        let base = Dictionary(uniqueKeysWithValues: baseXPBySkill.map { ($0, $0.isLifting ? $1 * share : $1) })
        return try gradeBase(base, version: version, totalsBefore: totalsBefore)
    }

    private static func gradeBase(
        _ baseXPBySkill: [Skill: Double], version: ScoringVersion, totalsBefore: [Skill: SkillTotals]
    ) throws -> GradedAward {
        try validate(totals: totalsBefore)
        guard baseXPBySkill.values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw Error.invalidProgression }
        try MuscleMemory.validate(version.muscleMemory)
        var progression: [Skill: Double] = [:]
        var bonus: [Skill: Double] = [:]
        var multipliers: [Skill: Double] = [:]
        for skill in baseXPBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            let totals = totalsBefore[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
            let multiplier = version.levelMultiplier(for: skill, atLevel: totals.level)
            let base = baseXPBySkill[skill]!
            let amount = base * multiplier
            let rawBonus = MuscleMemory.bonus(
                baseXP: base, total: totals.total, peakLevel: totals.peakLevel, rules: version.muscleMemory
            )
            guard amount.isFinite, amount >= 0, rawBonus.isFinite, rawBonus >= 0 else { throw Error.invalidProgression }
            progression[skill] = amount
            multipliers[skill] = multiplier
            if rawBonus > 0 { bonus[skill] = rawBonus }
        }
        return GradedAward(progressionBeforeEnergy: progression, rawMuscleMemoryBonus: bonus, multiplierBySkill: multipliers)
    }

    public static func validate(totals: [Skill: SkillTotals]) throws {
        for row in totals.values {
            guard [row.earned, row.granted, row.decayed, row.muscleMemory].allSatisfy({ $0.isFinite && $0 >= 0 }),
                  row.total.isFinite else { throw Error.invalidProgression }
        }
    }

    private static func map(
        _ result: LiftingXP.Result,
        multiplier: (LiftingXP.SetResult, Skill) throws -> Double
    ) throws -> LiftingXP.Result {
        var totals: [Skill: Double] = [:]
        let rows = try result.setResults.map { row in
            var amounts: [Skill: Double] = [:]
            for skill in row.xpBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                let amount = try row.xpBySkill[skill]! * multiplier(row, skill)
                guard amount.isFinite, amount >= 0 else { throw Error.invalidProgression }
                amounts[skill] = amount
                totals[skill, default: 0] += amount
            }
            return LiftingXP.SetResult(exerciseID: row.exerciseID, setIndex: row.setIndex,
                                       xpBySkill: amounts, isScored: row.isScored, message: row.message)
        }
        return LiftingXP.Result(xpBySkill: totals, rollingBestsByExerciseID: result.rollingBestsByExerciseID,
                                unrecognisedSets: result.unrecognisedSets, setResults: rows)
    }
}
