import Foundation

extension ActivityScoring {

    /// Which cardio skill an activity credits (decision D3).
    public enum SkillRule: String, Sendable, Equatable {
        case alwaysEndurance
        case alwaysConditioning
        /// Conditioning up to `Rules.conditioningMaxContinuousSeconds` of
        /// scored active time, Endurance beyond it. A time that was set stands
        /// for one up to `Rules.lateFinishSeconds` longer.
        case durationDependent
    }

    /// One activity's rules. Every figure's source is in
    /// `tools/qa/calibration/activity-scoring/sources.md` and the report's
    /// proposed-constants table.
    public struct Entry: Sendable, Equatable {
        /// Nil when the activity has no distance measure.
        public let referenceSpeedMetresPerSecond: Double?
        /// Nil when the activity has no power measure.
        public let referenceWatts: Double?
        /// Compendium MET for the duration estimate.
        public let met: Double
        /// Compendium MET at the reference pace; prices the reference minute.
        public let metAtReferencePace: Double?
        /// Compendium MET at the reference power where that is a different
        /// Compendium category (cycling indoors); otherwise the pace MET.
        public let metAtReferencePower: Double?
        public let skillRule: SkillRule
        /// Running only (decision 17): the cardio skill the rule did not
        /// choose still receives `Rules.muscleShare`.
        public let creditsOppositeCardioSkill: Bool
        /// Decision 17's muscle groups, each paid `Rules.muscleShare`.
        public let muscles: Set<Skill>
        /// How the same XP is shared where the muscles do unequal work: each
        /// one's part of it, adding up to 1. Nil pays them all alike, as every
        /// activity did before `ScoringVersion.v10`.
        public let muscleWeights: [Skill: Double]?

        public init(
            referenceSpeedMetresPerSecond: Double? = nil,
            referenceWatts: Double? = nil,
            met: Double,
            metAtReferencePace: Double? = nil,
            metAtReferencePower: Double? = nil,
            skillRule: SkillRule,
            creditsOppositeCardioSkill: Bool = false,
            muscles: Set<Skill> = [],
            muscleWeights: [Skill: Double]? = nil
        ) {
            self.referenceSpeedMetresPerSecond = referenceSpeedMetresPerSecond
            self.referenceWatts = referenceWatts
            self.met = met
            self.metAtReferencePace = metAtReferencePace
            self.metAtReferencePower = metAtReferencePower
            self.skillRule = skillRule
            self.creditsOppositeCardioSkill = creditsOppositeCardioSkill
            self.muscles = muscles
            self.muscleWeights = muscleWeights
        }

        /// The part of the base XP each muscle is paid.
        func muscleShares(each share: Double) -> [Skill: Double] {
            guard let muscleWeights else { return Dictionary(uniqueKeysWithValues: muscles.map { ($0, share) }) }
            return muscleWeights.mapValues { $0 * share * Double(Rules.equalMuscles) }
        }

        /// What a minute at the reference pace pays: the heart-rate path's
        /// points at this activity's intensity × its points rate, so the
        /// performance and heart-rate methods agree at the reference and
        /// decision 39's balance with lifting holds.
        public func referenceMinuteXP(cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double? {
            Self.minuteXP(met: metAtReferencePace, cardio: cardio, assumedMaximalMET: assumedMaximalMET)
        }

        public func referenceMinuteXPForPower(cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double? {
            Self.minuteXP(met: metAtReferencePower ?? metAtReferencePace, cardio: cardio, assumedMaximalMET: assumedMaximalMET)
        }

        static func minuteXP(met: Double?, cardio: CardioXP.Constants, assumedMaximalMET: Double) -> Double? {
            guard let met else { return nil }
            return CardioXP.pointsPerMinute(
                atIntensityPercent: reservePercent(met: met, assumedMaximalMET: assumedMaximalMET),
                constants: cardio
            ) * cardio.mepScale
        }

        /// ACSM: percent of heart-rate reserve ≈ percent of VO2 reserve,
        /// `(MET − 1) ÷ (maximal MET − 1)`, clamped to 0–100.
        static func reservePercent(met: Double, assumedMaximalMET: Double) -> Double {
            min(max((met - 1) / (assumedMaximalMET - 1) * 100, 0), 100)
        }
    }

    public struct Rules: Sendable, Equatable {
        public let speedFactorFloor: Double
        public let speedFactorCap: Double
        public let durationEstimateDiscount: Double
        /// Assumption, accepted at sign-off (FRIEND registry brackets 8–14).
        public let assumedMaximalMET: Double
        public let conditioningMaxContinuousSeconds: Double
        public let flexibilityXPPerMinute: Double
        public let flexibilityFullMinutesPerDay: Double
        public let flexibilityHalfMinutesPerDay: Double
        public let pilatesCoreShare: Double
        public let muscleShare: Double
        /// Fix round 1, ruling 3: the ceiling on the distance path's raw
        /// speed ÷ reference speed, and on the power path's cube-rooted
        /// power ratio, before the ordinary floor/cap clamp is applied.
        /// Above it a reading is not a fast performance, it is implausible,
        /// and the record is refused rather than scored at the cap.
        public let implausibleSpeedFactor: Double
        public let registry: [ActivityType: Entry]
        /// How long after the time that was set a workout may be finished and
        /// still train what that time trains. None before `ScoringVersion.v11`.
        public internal(set) var lateFinishSeconds = 0.0

        /// Three muscles share a row, a run, a walk or a swim, so weights
        /// divide what three equal shares would pay.
        static let equalMuscles = 3

        /// The rules Ollie signed off on 22 September 2026.
        public static let v6 = Rules(
            speedFactorFloor: 0.4,
            speedFactorCap: 1.5,
            durationEstimateDiscount: 0.5,
            assumedMaximalMET: 10,
            conditioningMaxContinuousSeconds: 600,
            flexibilityXPPerMinute: 68,
            flexibilityFullMinutesPerDay: 60,
            flexibilityHalfMinutesPerDay: 30,
            pilatesCoreShare: 0.5,
            muscleShare: 0.33,
            implausibleSpeedFactor: 3.0,
            registry: [
                // Concept2's published formula at 2:30/500 m: 2.80 ÷ (s/m)³.
                .rowing: Entry(
                    referenceSpeedMetresPerSecond: 500.0 / 150.0,
                    referenceWatts: 2.80 / pow(150.0 / 500.0, 3),
                    met: 7.5, metAtReferencePace: 7.5,
                    skillRule: .durationDependent,
                    muscles: [.back, .hamstrings, .core]
                ),
                .running: Entry(
                    referenceSpeedMetresPerSecond: 1000.0 / 360.0,
                    met: 9.3, metAtReferencePace: 9.3,
                    skillRule: .durationDependent,
                    creditsOppositeCardioSkill: true,
                    muscles: [.calves, .quads, .hamstrings]
                ),
                .walking: Entry(
                    referenceSpeedMetresPerSecond: 5.6 * 1000 / 3600,
                    met: 4.8, metAtReferencePace: 4.8,
                    skillRule: .alwaysEndurance,
                    muscles: [.calves, .quads, .glutes]
                ),
                .hiking: Entry(
                    referenceSpeedMetresPerSecond: 5.0 * 1000 / 3600,
                    met: 6.0, metAtReferencePace: 6.0,
                    skillRule: .alwaysEndurance,
                    muscles: [.calves, .quads, .glutes]
                ),
                .swimming: Entry(
                    referenceSpeedMetresPerSecond: 100.0 / 120.0,
                    met: 8.0, metAtReferencePace: 8.0,
                    skillRule: .durationDependent,
                    muscles: [.back, .shoulders, .core]
                ),
                .cycling: Entry(
                    referenceSpeedMetresPerSecond: 25.0 * 1000 / 3600,
                    referenceWatts: 150,
                    met: 8.0, metAtReferencePace: 10.0, metAtReferencePower: 8.0,
                    skillRule: .durationDependent,
                    muscles: [.quads, .glutes]
                ),
                .elliptical: Entry(met: 5.0, skillRule: .durationDependent),
                .stairClimbing: Entry(met: 9.3, skillRule: .durationDependent),
                .intervals: Entry(met: 7.0, skillRule: .alwaysConditioning),
                // Assumption, accepted at sign-off: no 2024 Compendium figure.
                .crossTraining: Entry(met: 5.0, skillRule: .durationDependent),
                // Assumption, accepted at sign-off: no 2024 Compendium figure.
                .mixedCardio: Entry(met: 5.0, skillRule: .durationDependent),
                .jumpRope: Entry(met: 11.0, skillRule: .durationDependent),
                .tennis: Entry(met: 8.0, skillRule: .alwaysConditioning),
                .badminton: Entry(met: 5.5, skillRule: .alwaysConditioning),
                .golf: Entry(met: 4.3, skillRule: .alwaysConditioning),
            ]
        )

        /// v6 with rowing's muscle XP shared by the work each muscle does. The
        /// total is the same. Equal shares to back, hamstrings and core left out
        /// the quads, which do the most. The weights are a judgement from the
        /// studies in `docs/research/2026-12-29-rowing-muscles.md`, approved by
        /// Ollie on 29 December 2026.
        public static let v10: Rules = {
            let rowing = v6.registry[.rowing]!
            let weights: [Skill: Double] = [
                .quads: 0.30, .back: 0.25, .glutes: 0.20, .hamstrings: 0.10, .biceps: 0.05, .core: 0.05, .calves: 0.05,
            ]
            var registry = v6.registry
            registry[.rowing] = Entry(
                referenceSpeedMetresPerSecond: rowing.referenceSpeedMetresPerSecond, referenceWatts: rowing.referenceWatts,
                met: rowing.met, metAtReferencePace: rowing.metAtReferencePace, metAtReferencePower: rowing.metAtReferencePower,
                skillRule: rowing.skillRule, creditsOppositeCardioSkill: rowing.creditsOppositeCardioSkill,
                muscles: Set(weights.keys), muscleWeights: weights
            )
            return Rules(
                speedFactorFloor: v6.speedFactorFloor, speedFactorCap: v6.speedFactorCap,
                durationEstimateDiscount: v6.durationEstimateDiscount, assumedMaximalMET: v6.assumedMaximalMET,
                conditioningMaxContinuousSeconds: v6.conditioningMaxContinuousSeconds,
                flexibilityXPPerMinute: v6.flexibilityXPPerMinute, flexibilityFullMinutesPerDay: v6.flexibilityFullMinutesPerDay,
                flexibilityHalfMinutesPerDay: v6.flexibilityHalfMinutesPerDay, pilatesCoreShare: v6.pilatesCoreShare,
                muscleShare: v6.muscleShare, implausibleSpeedFactor: v6.implausibleSpeedFactor, registry: registry
            )
        }()

        /// v10, but a ten-minute target finished at 10:16 is still a ten-minute
        /// workout. Nobody presses Finish on the second, and at 9:55 the app had
        /// shown levels in Conditioning that were gone at the end (Ollie, 29 December 2026).
        public static let v11: Rules = {
            var rules = v10
            rules.lateFinishSeconds = 60
            return rules
        }()
    }
}
