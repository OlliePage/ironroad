import Foundation

/// A versioned bundle of every constant a workout is scored with.
///
/// The projection reads a workout's stamped `scoring_version` and scores it
/// under exactly the rules that were current when it happened
/// (`docs/product/2026-09-06-grill-session-decisions.md` decision 5), so
/// tuning a constant for tomorrow never reaches back and rewrites a session
/// that already happened. `ScoringVersion.v1` is today's shipped constants,
/// verbatim, with the level multiplier switched off. `ScoringVersion.v2` is
/// the grill's calibration; `v3` adds timed holds; `v4` moves the cardio
/// bands onto heart-rate reserve and gives cardio the level multiplier; `v5`
/// carries decision 8's prayer half-rate curve; `v6` adds recorded
/// activities; `v7` scores lifting sets against the pre-session best. New
/// ingests stamp v7. `v8` adds the neglect bonus, scores the exercises a
/// player made in Hevy and caps the repetitions one set counts as; `v9` is v8
/// with lifting paid for outfits to multiply; `v10` is v9 with rowing's muscles
/// weighted; `v11` is v10 with a minute's grace after a time that was set. None of the four is current: a server stamps v11 on new work while it counts outfits, and on new
/// workouts without them the version in `IRONROAD_SCORING_VERSION`.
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
    /// The recorded-activity rules (`ActivityScoring`). Nil for v1–v5,
    /// which predate them; activity evidence is only scored under a version
    /// that carries them.
    public let activity: ActivityScoring.Rules?
    /// The neglect bonus (`NeglectBonus`). Nil for v1–v7, which grade every
    /// skill at its own `P`.
    public let neglect: NeglectBonus.Rules?
    /// What lifting skills are paid once outfits carry part of the climb. Nil
    /// for every version before v9.
    public let gearLed: GearLedLifting?
    /// The Prayer and Endurance gear that counts. Nil for every version before
    /// v9.
    public let skillGear: SkillGearRules?

    /// Option B (decision 40, EP15): a lifting skill is paid a share of its
    /// usual XP and takes a smaller level bonus, because worn outfits multiply
    /// what sets pay. It covers whatever trains the skill, so a run keeps its
    /// place beside squats. Every other skill keeps the version's own rates.
    public struct GearLedLifting: Sendable, Equatable {
        public let liftingShare: Double
        public let levelMultiplierCoefficient: Double

        public init(liftingShare: Double, levelMultiplierCoefficient: Double) {
            self.liftingShare = liftingShare
            self.levelMultiplierCoefficient = levelMultiplierCoefficient
        }
    }

    public init(
        id: Int,
        lifting: LiftingXP.Constants,
        levelMultiplierCoefficient: Double,
        strengthExponent: Double?,
        skillsTakingLevelMultiplier: Set<Skill>,
        muscleMemory: MuscleMemory.Rules,
        decay: SkillDecay.Rules,
        cardio: CardioXP.Constants,
        activity: ActivityScoring.Rules? = nil,
        neglect: NeglectBonus.Rules? = nil,
        gearLed: GearLedLifting? = nil,
        skillGear: SkillGearRules? = nil
    ) {
        self.id = id
        self.lifting = lifting
        self.levelMultiplierCoefficient = levelMultiplierCoefficient
        self.strengthExponent = strengthExponent
        self.skillsTakingLevelMultiplier = skillsTakingLevelMultiplier
        self.muscleMemory = muscleMemory
        self.decay = decay
        self.cardio = cardio
        self.activity = activity
        self.neglect = neglect
        self.gearLed = gearLed
        self.skillGear = skillGear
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

    /// v3 with the cardio bands moved onto heart-rate reserve (decision 38,
    /// 2026-09-15) and cardio under the level multiplier (decision 39).
    /// Lifting (timed holds included), `P`'s shape, the strength term,
    /// decay and the prayer rate are v3's exactly; `cardio` differs in the
    /// scale, the band table and the rate, and the two cardio skills join
    /// the multiplier's list:
    ///
    /// | Band | % of reserve | Points/min | MyZone's band at the same heart rate |
    /// |---|---|---|---|
    /// | 1 | 30–59 | 2 | grey to green (1–3) |
    /// | 2 | 60–69 | 3 | green (3) |
    /// | 3 | 70–79 | 4 | yellow (4) |
    /// | 4 | 80–89 | 5 | yellow to red (4) |
    /// | 5 | 90+   | 6 | red (4) |
    ///
    /// Bands two to five are Fitness's zones two to five; band one's floor
    /// is where MyZone's grey band starts for a typical resting and maximum
    /// rate (50 per cent of maximum is about 30 per cent of reserve at rest
    /// 55 and maximum 190). The points are MyZone's own, read off at the
    /// heart rates each reserve band covers, and then made to rise through
    /// the top two bands as Ollie asked; the rightmost column is the
    /// working. Decision 39 (the same day) then gives endurance and
    /// conditioning the level multiplier every other skill takes, at the
    /// skill's own level, and moves the rate from 50 to 35 a point: with
    /// lifting under `P` and cardio flat, ten hard minutes were worth 1.7
    /// working sets to a level-1 lifter and a sixth of one at 99; under the
    /// same multiplier they are worth about 1.2 of a working set at any pair
    /// of equal levels. Decision 28's arc pin is retired; a five-hours-a-week
    /// band-two rider reaches Conditioning 99 in about a year, which is the volume
    /// ruling of decision 38. The phone still submits base XP;
    /// `WorkoutScoring.grade` applies `P` on the server.
    public static let v4 = ScoringVersion(
        id: 4,
        lifting: v3.lifting,
        levelMultiplierCoefficient: v3.levelMultiplierCoefficient,
        strengthExponent: v3.strengthExponent,
        skillsTakingLevelMultiplier: v3.skillsTakingLevelMultiplier.union([.endurance, .conditioning]),
        muscleMemory: v3.muscleMemory,
        decay: v3.decay,
        cardio: CardioXP.Constants(
            mepScale: 35,
            prayerXPPerMinute: 136,
            intensityBasis: .reserve,
            bandLowerBoundsPercent: [30, 60, 70, 80, 90],
            pointsPerMinuteByBand: [2, 3, 4, 5, 6],
            conditioningFromBand: 2
        )
    )

    /// v4 with decision 8's prayer half-rate curve
    /// (`docs/superpowers/specs/2026-09-15-prayer-xp-design.md`): the first
    /// `prayerDailyMinuteCap` minutes of a day count in full, the next
    /// `prayerHalfRateMinutes` at half, nothing beyond that. Decision 5: v4
    /// is on master and frozen, so the curve is a new version rather than an
    /// amendment to v4's own table; every other constant is v4's exactly.
    public static let v5 = ScoringVersion(
        id: 5, lifting: v4.lifting, levelMultiplierCoefficient: v4.levelMultiplierCoefficient,
        strengthExponent: v4.strengthExponent, skillsTakingLevelMultiplier: v4.skillsTakingLevelMultiplier,
        muscleMemory: v4.muscleMemory, decay: v4.decay,
        cardio: CardioXP.Constants(
            mepScale: 35,
            prayerXPPerMinute: 136,
            prayerHalfRateMinutes: 30,
            intensityBasis: .reserve,
            bandLowerBoundsPercent: [30, 60, 70, 80, 90],
            pointsPerMinuteByBand: [2, 3, 4, 5, 6],
            conditioningFromBand: 2
        )
    )

    /// Newly ingested workouts use v6: the approved v2 formula plus timed
    /// holds (v3) plus the cardio bands on heart-rate reserve (v4) plus the
    /// prayer half-rate curve (v5) plus recorded-activity scoring (v6, stage
    /// 5). Computed, not stored, so this is not mutable global state.
    ///
    /// `ScoringWorkoutProcessor` resolves this value once per workout and
    /// scores with *its* `lifting` constants, then stamps `scoring_version`
    /// with the same value's `id` — so a row's stamp always describes the
    /// constants it was actually scored under (S1-projection ruling B,
    /// 2026-09-06: before that fix, the processor scored with an
    /// independent `.default` regardless of this value, so a workout
    /// stamped `v2` could be scored at `v1`'s base — the stamp would have
    /// been a lie a later replay would legitimately disagree with). The
    /// phone stamps derived awards with the same id, which is why the
    /// server must carry a version before any phone scores under it:
    /// deploy first, install second.
    /// New ingests stamp v6 (stage 5's switch-on, 28 September 2026):
    /// recorded activities from Hevy and Health score alongside lifting,
    /// under the rules `tools/qa/calibration/activity-scoring/report.md` signed
    /// off. Every workout and award already stamped v1-v5 keeps that stamp
    /// and replays unchanged (`historicalVersionsRemainStable`).
    /// New ingests stamp v7 (roadmap node `pr-presession-best`): lifting
    /// sets score against the pre-session best. Workouts already stamped
    /// v1-v6 keep their stamp and replay unchanged.
    /// A server that counts outfits stamps everything new with `withOutfits` instead.
    /// Without them, `IRONROAD_SCORING_VERSION` decides for new Hevy workouts, 7
    /// unless it says 8, and Health activities keep this one, which the phone
    /// always sends.
    public static var current: ScoringVersion { v7 }

    /// v5 plus the recorded-activity rules Ollie signed off on
    /// 22 September 2026 (`tools/qa/calibration/activity-scoring/report.md`).
    /// Registered so the server accepts it before any client stamps it;
    /// `current` moves to v6 only when the activity rollout is switched on.
    public static let v6 = ScoringVersion(
        id: 6, lifting: v5.lifting, levelMultiplierCoefficient: v5.levelMultiplierCoefficient,
        strengthExponent: v5.strengthExponent, skillsTakingLevelMultiplier: v5.skillsTakingLevelMultiplier,
        muscleMemory: v5.muscleMemory, decay: v5.decay, cardio: v5.cardio,
        activity: .v6
    )

    /// v6 with every working set in an exercise that has history scored
    /// against the rolling best from before the session, intensity capped at
    /// 1, so more reps or more weight never lowers XP; a new best becomes the
    /// yardstick from the next session (agreed with Ollie in design review,
    /// 4 October 2026; `LiftingXP.calculate`). Every other constant is v6's.
    /// Decision 5: v6 is frozen, so the rule is a new version and sessions
    /// already stamped v1-v6 are not re-scored.
    public static let v7 = ScoringVersion(
        id: 7,
        lifting: {
            var lifting = ScoringVersion.v6.lifting
            lifting.scoresAgainstPreSessionBest = true
            return lifting
        }(),
        levelMultiplierCoefficient: v6.levelMultiplierCoefficient,
        strengthExponent: v6.strengthExponent, skillsTakingLevelMultiplier: v6.skillsTakingLevelMultiplier,
        muscleMemory: v6.muscleMemory, decay: v6.decay, cardio: v6.cardio,
        activity: v6.activity
    )

    /// v7 with three more recorded rules: a muscle more than ten levels below
    /// the lifting average earns at the average's `P` until it closes the gap
    /// (`NeglectBonus`), the exercises a player made in Hevy can earn XP
    /// (`LiftingXP.Constants.scoresCustomTemplates`), and one set counts as
    /// only so many repetitions (`LiftingXP.countedRepetitions`). Each is a
    /// plain field, so a later version keeps all three by copying this one.
    /// Every other constant is v7's. Decision 5: v7 is frozen, so sessions
    /// already stamped v1-v7 are not re-scored.
    ///
    /// It goes live inside v9, which copies it: Ollie approved that on
    /// 22 December 2026. By itself it is what a server without outfits scores
    /// new workouts under while `IRONROAD_SCORING_VERSION` is 8. Its rules can
    /// change until the first workout is stamped 8 or 9 and are frozen from it.
    public static let v8 = ScoringVersion(
        id: 8,
        lifting: {
            var lifting = ScoringVersion.v7.lifting
            lifting.scoresCustomTemplates = true
            lifting.capsCountedRepetitions = true
            return lifting
        }(),
        levelMultiplierCoefficient: v7.levelMultiplierCoefficient,
        strengthExponent: v7.strengthExponent, skillsTakingLevelMultiplier: v7.skillsTakingLevelMultiplier,
        muscleMemory: v7.muscleMemory, decay: v7.decay, cardio: v7.cardio,
        activity: v7.activity, neglect: .default
    )

    /// v8 with lifting skills paid as option B sets out. New workouts,
    /// activities and mindful sittings took it, until v10, on a server that
    /// counts outfits, which is every server unless `IRONROAD_GEAR_ENGINE` turns that off;
    /// `current` stays the version a phone scores under.
    ///
    /// `skillGear` joined it on 28 December 2026, after the first sessions were
    /// stamped 9. That changes none of them: no such piece could be owned, so
    /// none was worn.
    public static let v9 = ScoringVersion(
        id: 9, lifting: v8.lifting, levelMultiplierCoefficient: v8.levelMultiplierCoefficient,
        strengthExponent: v8.strengthExponent, skillsTakingLevelMultiplier: v8.skillsTakingLevelMultiplier,
        muscleMemory: v8.muscleMemory, decay: v8.decay, cardio: v8.cardio, activity: v8.activity,
        neglect: v8.neglect, gearLed: .init(liftingShare: 0.25, levelMultiplierCoefficient: 4),
        skillGear: .v1
    )

    /// v9 with rowing's muscle XP shared by the work each muscle does
    /// (`ActivityScoring.Rules.v10`). Rows already stamped v6-v9 keep that
    /// stamp and their XP.
    public static let v10 = ScoringVersion(
        id: 10, lifting: v9.lifting, levelMultiplierCoefficient: v9.levelMultiplierCoefficient,
        strengthExponent: v9.strengthExponent, skillsTakingLevelMultiplier: v9.skillsTakingLevelMultiplier,
        muscleMemory: v9.muscleMemory, decay: v9.decay, cardio: v9.cardio, activity: .v10,
        neglect: v9.neglect, gearLed: v9.gearLed, skillGear: v9.skillGear
    )

    /// v10 with a minute's grace to finish in after the time that was set,
    /// before a short workout becomes a long one (`ActivityScoring.Rules.v11`).
    /// Workouts already stamped v6-v10 keep that stamp and their XP.
    public static let v11 = ScoringVersion(
        id: 11, lifting: v10.lifting, levelMultiplierCoefficient: v10.levelMultiplierCoefficient,
        strengthExponent: v10.strengthExponent, skillsTakingLevelMultiplier: v10.skillsTakingLevelMultiplier,
        muscleMemory: v10.muscleMemory, decay: v10.decay, cardio: v10.cardio, activity: .v11,
        neglect: v10.neglect, gearLed: v10.gearLed, skillGear: v10.skillGear
    )

    /// What a server that counts outfits stamps on everything new.
    public static var withOutfits: ScoringVersion { v11 }

    public static let registry: [Int: ScoringVersion] = [
        v1.id: v1,
        v2.id: v2,
        v3.id: v3,
        v4.id: v4,
        v5.id: v5,
        v6.id: v6,
        v7.id: v7,
        v8.id: v8,
        v9.id: v9,
        v10.id: v10,
        v11.id: v11
    ]

    public static func supported(id: Int) -> ScoringVersion? {
        registry[id]
    }

    /// The level multiplier `P`, applied by the projection to a skill's XP
    /// at the level it held immediately before the entry being scored, and
    /// only for skills in `skillsTakingLevelMultiplier`.
    public func levelMultiplier(forLevel level: Int) -> Double {
        levelMultiplier(forAverageLevel: Double(level))
    }

    /// The same `P` read at a mean of several levels, which need not be whole.
    public func levelMultiplier(forAverageLevel average: Double) -> Double {
        Self.levelMultiplier(levelMultiplierCoefficient, forLevel: average)
    }

    /// `P` for one skill: 1 for a skill that takes none, and the smaller
    /// gear-led bonus for a lifting skill where the version has one.
    public func levelMultiplier(for skill: Skill, atLevel level: Int) -> Double {
        levelMultiplier(for: skill, atAverageLevel: Double(level))
    }

    /// The same bonus read at a mean of several levels, which need not be whole.
    public func levelMultiplier(for skill: Skill, atAverageLevel average: Double) -> Double {
        guard skillsTakingLevelMultiplier.contains(skill) else { return 1 }
        guard let gearLed, skill.isLifting else { return levelMultiplier(forAverageLevel: average) }
        return Self.levelMultiplier(gearLed.levelMultiplierCoefficient, forLevel: average)
    }

    /// The part of an activity's base XP a skill is paid from. A gear-led
    /// version pays the lifting skills in it at the rate of a set, or a run
    /// would become the quickest way to train legs.
    func activityBaseXP(_ base: Double, for skill: Skill) -> Double {
        guard let gearLed, skill.isLifting else { return base }
        return base * gearLed.liftingShare
    }

    private static func levelMultiplier(_ coefficient: Double, forLevel level: Double) -> Double {
        1 + coefficient * pow(level / 99, 2)
    }
}
