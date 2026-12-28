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
        /// True for an exercise the player made in Hevy, so that a rescore to
        /// a version before `ScoringVersion.v8` can leave it out again. Absent
        /// for a built-in one, whose stored input reads exactly as it always
        /// has.
        public let isCustomTemplate: Bool?
        /// True for a custom exercise nobody had reviewed when it was read, so
        /// that a replay leaves its bare sets unscored as ingest did. Absent
        /// for every other exercise.
        public let requiresLoggedWeight: Bool?

        public init(sourceExerciseIndex: Int, exerciseType: String, sets: [SetInput], modifiersBySkill: [Skill: Double],
                    isCustomTemplate: Bool? = nil, requiresLoggedWeight: Bool? = nil) {
            self.sourceExerciseIndex = sourceExerciseIndex
            self.exerciseType = exerciseType
            self.sets = sets
            self.modifiersBySkill = modifiersBySkill
            self.isCustomTemplate = isCustomTemplate
            self.requiresLoggedWeight = requiresLoggedWeight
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

/// The level a skill held when it was graded, and what that multiplied its base
/// XP by: its own level's bonus, or more while the skill is catching up with the
/// others (`NeglectBonus`).
public struct GradedLevel: Codable, Sendable, Equatable {
    public let level: Int
    public let multiplier: Double
    /// What worn gear multiplied the base by as well (`SkillGearRules`). Nil,
    /// and left out of the JSON, when it added nothing.
    public let gear: Double?

    public init(level: Int, multiplier: Double, gear: Double? = nil) {
        self.level = level
        self.multiplier = multiplier
        self.gear = gear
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
        public let levels: [Skill: GradedLevel]
        /// Nil under a version without the neglect bonus.
        public let neglect: NeglectBonus.Grading?

        public var multiplierBySkill: [Skill: Double] { levels.mapValues(\.multiplier) }
    }

    public static func calculate(
        exercises: [LiftingXP.Exercise],
        at date: Date,
        version: ScoringVersion,
        totalsBefore: [Skill: SkillTotals],
        bodyMassKilograms: Double?,
        modifiersByExerciseID: [String: [Skill: Double]] = [:],
        creditedMultiplier: Double = 1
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
                    weightKilograms: set.weightKilograms,
                    repetitions: LiftingXP.countedRepetitions(of: set, rollingBest: exercise.rollingBest, constants: version.lifting),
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
        let graded = try gradeBase(base.xpBySkill, version: version, totalsBefore: totalsBefore,
                                   creditedMultiplier: creditedMultiplier)
        let progression = try map(base) { _, skill in graded.multiplierBySkill[skill] ?? 1 }
        return Result(
            unmodified: unmodified, baseBeforeP: base, progressionBeforeEnergy: progression,
            rawMuscleMemoryBonus: graded.rawMuscleMemoryBonus, neglect: graded.neglect,
            gearedXP: geared.xpBySkill.values.reduce(0, +),
            journeyBaseXP: (version.gearLed == nil ? base : unmodified).xpBySkill.values.reduce(0, +)
        )
    }

    /// Derived awards carry their client-computed base. They take server P
    /// under the stamped version, without applying lifting S a second time.
    /// Under a version with the neglect bonus, a lifting skill far enough
    /// behind takes the lifting average's P where that is higher than its own,
    /// until it closes the gap; its multiplier is then the blend of the two.
    ///
    /// `creditedMultiplier` is everything the caller multiplies the progression
    /// by to credit it: Energy, a bonus weekend, a comeback and a drink. Only
    /// the neglect bonus reads it. The gap is closed by credited XP, so without
    /// it a session split in two could pay less than the same work at once.
    ///
    /// `gear` is what worn gear multiplies each skill's base by
    /// (`ScoringVersion.gearMultipliers`). It comes before the level bonus and
    /// muscle memory, where a lifting outfit's does. Whoever reads the base for
    /// loot or Move Points reads it without.
    public static func grade(
        baseXPBySkill: [Skill: Double], version: ScoringVersion, totalsBefore: [Skill: SkillTotals],
        creditedMultiplier: Double = 1, gear: [Skill: Double] = [:]
    ) throws -> GradedAward {
        guard gear.values.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw Error.invalidModifier }
        let base = Dictionary(uniqueKeysWithValues: baseXPBySkill.map { skill, xp in
            (skill, version.activityBaseXP(xp, for: skill) * (gear[skill] ?? 1))
        })
        let graded = try gradeBase(base, version: version, totalsBefore: totalsBefore, creditedMultiplier: creditedMultiplier)
        guard !gear.isEmpty else { return graded }
        return GradedAward(
            progressionBeforeEnergy: graded.progressionBeforeEnergy, rawMuscleMemoryBonus: graded.rawMuscleMemoryBonus,
            levels: Dictionary(uniqueKeysWithValues: graded.levels.map { skill, level in
                (skill, GradedLevel(level: level.level, multiplier: level.multiplier, gear: gear[skill].flatMap { $0 == 1 ? nil : $0 }))
            }),
            neglect: graded.neglect)
    }

    private static func gradeBase(
        _ baseXPBySkill: [Skill: Double], version: ScoringVersion, totalsBefore: [Skill: SkillTotals],
        creditedMultiplier: Double
    ) throws -> GradedAward {
        try validate(totals: totalsBefore)
        guard baseXPBySkill.values.allSatisfy({ $0.isFinite && $0 >= 0 }),
              creditedMultiplier.isFinite, creditedMultiplier >= 0 else { throw Error.invalidProgression }
        try MuscleMemory.validate(version.muscleMemory)
        var progression: [Skill: Double] = [:]
        var bonus: [Skill: Double] = [:]
        var levels: [Skill: GradedLevel] = [:]
        let neglect = version.neglect.map { (rules: $0, average: NeglectBonus.liftingAverage(totals: totalsBefore)) }
        var baseXPAtAverage: [Skill: Double] = [:]
        for skill in baseXPBySkill.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            let totals = totalsBefore[skill] ?? SkillTotals(skill: skill, earned: 0, granted: 0)
            let takesP = version.skillsTakingLevelMultiplier.contains(skill)
            var multiplier = version.levelMultiplier(for: skill, atLevel: totals.level)
            let base = baseXPBySkill[skill]!
            if takesP, let neglect, let gap = NeglectBonus.xpToCloseGap(
                skill, totals: totalsBefore, liftingAverage: neglect.average, rules: neglect.rules
            ) {
                // Own P reads the displayed level, so a lamp can already have
                // carried it past the average's. The bonus never lowers it.
                let atAverage = version.levelMultiplier(for: skill, atAverageLevel: neglect.average)
                if atAverage > multiplier {
                    // All of the base, unless crediting less of it already
                    // closes the gap.
                    let closing = min(base, gap / (atAverage * creditedMultiplier))
                    multiplier = closing < base ? multiplier + closing / base * (atAverage - multiplier) : atAverage
                    baseXPAtAverage[skill] = closing
                }
            }
            let amount = base * multiplier
            let rawBonus = MuscleMemory.bonus(
                baseXP: base, total: totals.total, peakLevel: totals.peakLevel, rules: version.muscleMemory
            )
            guard amount.isFinite, amount >= 0, rawBonus.isFinite, rawBonus >= 0 else { throw Error.invalidProgression }
            progression[skill] = amount
            levels[skill] = GradedLevel(level: totals.level, multiplier: multiplier)
            if rawBonus > 0 { bonus[skill] = rawBonus }
        }
        return GradedAward(
            progressionBeforeEnergy: progression, rawMuscleMemoryBonus: bonus, levels: levels,
            neglect: neglect.map { .init(liftingAverage: $0.average, baseXPAtAverage: baseXPAtAverage) }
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
