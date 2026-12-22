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

    public init(bodyMassAtIngestKilograms: Double, exercises: [Exercise], schemaVersion: Int = 1,
                equipmentBoostsAtIngest: [EquipmentXPBoost] = []) {
        self.schemaVersion = schemaVersion
        self.bodyMassAtIngestKilograms = bodyMassAtIngestKilograms
        self.exercises = exercises
        self.equipmentBoostsAtIngest = equipmentBoostsAtIngest
    }

    public struct Exercise: Codable, Equatable, Sendable {
        public let sourceExerciseIndex: Int
        public let exerciseType: String
        public let sets: [SetInput]
        public let modifiersBySkill: [Skill: Double]
        /// True for an exercise the player made in Hevy, so that a rescore to
        /// a version before `ScoringVersion.v8` can leave it out again. Absent
        /// for a built-in one, whose stored input reads exactly as it always
        /// has.
        public let isCustomTemplate: Bool?

        public init(sourceExerciseIndex: Int, exerciseType: String, sets: [SetInput], modifiersBySkill: [Skill: Double],
                    isCustomTemplate: Bool? = nil) {
            self.sourceExerciseIndex = sourceExerciseIndex
            self.exerciseType = exerciseType
            self.sets = sets
            self.modifiersBySkill = modifiersBySkill
            self.isCustomTemplate = isCustomTemplate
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
        /// Nil under a version without the neglect bonus.
        public let neglect: NeglectBonus.Grading?
    }

    public struct GradedAward: Sendable, Equatable {
        public let progressionBeforeEnergy: [Skill: Double]
        public let rawMuscleMemoryBonus: [Skill: Double]
        public let multiplierBySkill: [Skill: Double]
        /// Nil under a version without the neglect bonus.
        public let neglect: NeglectBonus.Grading?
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
        let base = try map(unmodified) { row, skill in
            modifiersByExerciseID[row.exerciseID]?[skill] ?? 1
        }
        let graded = try grade(baseXPBySkill: base.xpBySkill, version: version, totalsBefore: totalsBefore)
        let progression = try map(base) { _, skill in graded.multiplierBySkill[skill] ?? 1 }
        return Result(
            unmodified: unmodified, baseBeforeP: base, progressionBeforeEnergy: progression,
            rawMuscleMemoryBonus: graded.rawMuscleMemoryBonus, neglect: graded.neglect
        )
    }

    /// Derived awards carry their client-computed base. They take server P
    /// under the stamped version, without applying lifting S a second time.
    /// Under a version with the neglect bonus, a lifting skill far enough
    /// behind takes the lifting average's P where that is higher than its own.
    public static func grade(
        baseXPBySkill: [Skill: Double], version: ScoringVersion, totalsBefore: [Skill: SkillTotals]
    ) throws -> GradedAward {
        try validate(totals: totalsBefore)
        guard baseXPBySkill.values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw Error.invalidProgression }
        try MuscleMemory.validate(version.muscleMemory)
        var progression: [Skill: Double] = [:]
        var bonus: [Skill: Double] = [:]
        var multipliers: [Skill: Double] = [:]
        let neglect = version.neglect.map { (rules: $0, average: NeglectBonus.liftingAverage(totals: totalsBefore)) }
        var skillsAtAverage: Set<Skill> = []
        for skill in baseXPBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            let totals = totalsBefore[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
            let takesP = version.skillsTakingLevelMultiplier.contains(skill)
            var multiplier = takesP ? version.levelMultiplier(forLevel: totals.level) : 1
            if takesP, let neglect, NeglectBonus.isNeglected(
                skill, totals: totalsBefore, liftingAverage: neglect.average, rules: neglect.rules
            ) {
                // Own P reads the displayed level, so a lamp can already have
                // carried it past the average's. The bonus never lowers it.
                let atAverage = version.levelMultiplier(forAverageLevel: neglect.average)
                if atAverage > multiplier {
                    multiplier = atAverage
                    skillsAtAverage.insert(skill)
                }
            }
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
        return GradedAward(
            progressionBeforeEnergy: progression, rawMuscleMemoryBonus: bonus, multiplierBySkill: multipliers,
            neglect: neglect.map { .init(liftingAverage: $0.average, skillsAtAverage: skillsAtAverage) }
        )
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
