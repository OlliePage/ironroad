import Foundation

/// A versioned bundle of every constant a workout is scored with.
///
/// The projection reads a workout's stamped `scoring_version` and scores it
/// under exactly the rules that were current when it happened
/// (`docs/product/2026-09-06-grill-session-decisions.md` decision 5), so
/// tuning a constant for tomorrow never reaches back and rewrites a session
/// that already happened. `ScoringVersion.v1` is today's shipped constants,
/// verbatim, with the level multiplier switched off. `ScoringVersion.v2` is
/// the grill's calibration. `ScoringVersion.v3` is v2 plus timed holds, and
/// is what new ingests stamp.
public struct ScoringVersion: Sendable, Equatable {
    public let id: Int
    public let lifting: LiftingXP.Constants
    /// `P = 1 + coefficient × (level / 99)²`, evaluated by
    /// `levelMultiplier(forLevel:)`. Zero makes `P` equal to 1 at every
    /// level, which is `v1`'s behaviour.
    public let levelMultiplierCoefficient: Double
    /// Nil for historical v1; v2 takes the approved square-root strength
    /// term using the same dated mass as bodyweight load adaptation.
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
        strengthExponent: 0.5,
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

    /// Version 2 plus timed holds: a set on a Hevy `duration` template
    /// scores as a bodyweight set whose repetitions are its seconds divided
    /// by three (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
    /// Every other constant is v2's, so a v2 workout re-scored under v3
    /// produces the same XP unless its stored input carries a hold.
    public static let v3 = ScoringVersion(
        id: 3,
        lifting: LiftingXP.Constants(workingSetScale: 250, holdSecondsPerRepetition: 3),
        levelMultiplierCoefficient: v2.levelMultiplierCoefficient,
        strengthExponent: v2.strengthExponent,
        skillsTakingLevelMultiplier: v2.skillsTakingLevelMultiplier,
        muscleMemory: v2.muscleMemory,
        decay: v2.decay,
        cardio: v2.cardio
    )

    /// Newly ingested workouts use v3: the approved v2 formula plus timed
    /// holds. Its release still requires S1/S2 integration and the explicit
    /// calibration ruling recorded in the S2 work order; historical P-only
    /// calibration is not evidence that the completed strength formula meets
    /// every old target. Computed, not stored, so this is not mutable global
    /// state.
    ///
    /// `ScoringWorkoutProcessor` resolves this value once per workout and
    /// scores with *its* `lifting` constants, then stamps `scoring_version`
    /// with the same value's `id` — so a row's stamp always describes the
    /// constants it was actually scored under (S1-projection ruling B,
    /// 2026-09-06: before that fix, the processor scored with an
    /// independent `.default` regardless of this value, so a workout
    /// stamped `v2` could be scored at `v1`'s base — the stamp would have
    /// been a lie a later replay would legitimately disagree with).
    public static var current: ScoringVersion { v3 }

    public static let registry: [Int: ScoringVersion] = [
        v1.id: v1,
        v2.id: v2,
        v3.id: v3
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
