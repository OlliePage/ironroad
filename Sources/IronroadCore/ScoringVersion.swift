import Foundation

/// A versioned bundle of every constant a workout is scored with.
///
/// The projection reads a workout's stamped `scoring_version` and scores it
/// under exactly the rules that were current when it happened
/// (`docs/product/2026-09-06-grill-session-decisions.md` decision 5), so
/// tuning a constant for tomorrow never reaches back and rewrites a session
/// that already happened. `ScoringVersion.v1` is today's shipped constants,
/// verbatim, with the level multiplier switched off. `ScoringVersion.v2` is
/// the grill's calibration.
public struct ScoringVersion: Sendable, Equatable {
    public let id: Int
    public let lifting: LiftingXP.Constants
    /// `P = 1 + coefficient × (level / 99)²`, evaluated by
    /// `levelMultiplier(forLevel:)`. Zero makes `P` equal to 1 at every
    /// level, which is `v1`'s behaviour.
    public let levelMultiplierCoefficient: Double
    /// Nil until a follow-on plan lands the strength curve; unset by both
    /// versions here.
    public let strengthExponent: Double?
    /// Which skills' XP is multiplied by `P`. Empty for `v1`.
    public let skillsTakingLevelMultiplier: Set<Skill>
    public let muscleMemory: MuscleMemory.Rules
    public let decay: SkillDecay.Rules
    public let cardio: CardioXP.Constants

    public init(
        id: Int,
        lifting: LiftingXP.Constants,
        levelMultiplierCoefficient: Double,
        strengthExponent: Double?,
        skillsTakingLevelMultiplier: Set<Skill>,
        muscleMemory: MuscleMemory.Rules,
        decay: SkillDecay.Rules,
        cardio: CardioXP.Constants
    ) {
        self.id = id
        self.lifting = lifting
        self.levelMultiplierCoefficient = levelMultiplierCoefficient
        self.strengthExponent = strengthExponent
        self.skillsTakingLevelMultiplier = skillsTakingLevelMultiplier
        self.muscleMemory = muscleMemory
        self.decay = decay
        self.cardio = cardio
    }

    /// Today's shipped constants, exactly. Coefficient 0 and no skill in
    /// `skillsTakingLevelMultiplier` mean `levelMultiplier(forLevel:)` is 1
    /// at every level, so a workout scored under `v1` behaves precisely as
    /// it does today.
    public static let v1 = ScoringVersion(
        id: 1,
        lifting: .default,
        levelMultiplierCoefficient: 0,
        strengthExponent: nil,
        skillsTakingLevelMultiplier: [],
        muscleMemory: .default,
        decay: .default,
        cardio: .default
    )

    /// The grill's calibration: a bigger working-set scale, a level
    /// multiplier that reaches 10× at level 99 and applies to lifting,
    /// prayer and flexibility, prayer and flexibility decaying faster, and a
    /// recalibrated prayer rate and MEP scale. Everything the grill did not
    /// name stays at its shipped default.
    public static let v2 = ScoringVersion(
        id: 2,
        lifting: LiftingXP.Constants(workingSetScale: 250),
        levelMultiplierCoefficient: 9,
        strengthExponent: nil,
        skillsTakingLevelMultiplier: Set(Skill.lifting).union([.prayer, .flexibility]),
        muscleMemory: .default,
        decay: SkillDecay.Rules(
            flexibility: SkillDecay.GroupRules(
                graceDays: 7, halfLifeDays: 21, floorLevelsBelowPeak: 30
            ),
            prayer: SkillDecay.GroupRules(
                graceDays: 7, halfLifeDays: 21, floorLevelsBelowPeak: 30
            )
        ),
        cardio: CardioXP.Constants(mepScale: 50, prayerXPPerMinute: 136)
    )

    /// The version newly ingested workouts are stamped with. `v1` until the
    /// grill landed (Task 3's Step 5 flips this to `v2`, now that
    /// `Projection.replay` exists and the calibration in
    /// `CalibrationTests` holds). Computed, not stored, so it stays
    /// concurrency-safe global state rather than a mutable global var.
    ///
    /// This does not, by itself, change what `ScoringWorkoutProcessor`
    /// writes to `xp_event` today — that path still scores with its own
    /// injected `liftingConstants` (defaulting to `.default`, i.e. `v1`'s),
    /// independent of this value, and is not rewired here or by this task.
    /// What this flip changes is the `scoring_version` newly ingested
    /// workouts and derived awards are stamped with, which is what lets a
    /// later replay (Task 4) score them under `v2`'s rules.
    public static var current: ScoringVersion { v2 }

    public static let registry: [Int: ScoringVersion] = [
        v1.id: v1,
        v2.id: v2
    ]

    public static func supported(id: Int) -> ScoringVersion? {
        registry[id]
    }

    /// The level multiplier `P`, applied by the projection to a skill's XP
    /// at the level it held immediately before the entry being scored, and
    /// only for skills in `skillsTakingLevelMultiplier`.
    public func levelMultiplier(forLevel level: Int) -> Double {
        1 + levelMultiplierCoefficient * pow(Double(level) / 99, 2)
    }
}
