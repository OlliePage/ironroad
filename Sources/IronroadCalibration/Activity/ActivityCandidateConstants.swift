import Foundation
import IronroadCore

extension ActivityCandidate {

    /// Which family of movement a registry entry belongs to. Purely
    /// descriptive — nothing in `score` branches on it — kept because the
    /// Phase 1 report groups fixtures by family and this is where that
    /// grouping is decided rather than re-derived from the entry's fields.
    public enum Family: String, Sendable, Equatable {
        case rowing, running, walking, hiking, swimming, cycling
        /// Elliptical, stair climbing, jump rope, cross training, mixed
        /// cardio and intervals: continuous or interval machine/class work
        /// with no distance or power measure in the registry.
        case machineCardio
        /// Tennis, badminton, golf: stop-start sports with a researched
        /// active-time share (sources.md §5).
        case racquetOrClubSport
    }

    /// Endurance-versus-Conditioning follows one of three shapes (decision
    /// D3): always one skill, or a length-dependent choice. The length
    /// dependent case is the general rule; the two "always" cases are the
    /// named exceptions decision D3 calls out (walks/hikes, and interval or
    /// stop-start sport types).
    public enum SkillRule: Sendable, Equatable {
        case alwaysEndurance
        case alwaysConditioning
        case durationDependent
    }

    /// Everything the scorer needs to know about one activity type, besides
    /// the shared rate and paths in `Constants`. `nil` on `referenceSpeed...`
    /// or `referenceWatts` means that path never applies to this activity;
    /// `met` is never nil for a registry activity, because every path but
    /// performance and heart-rate falls back to it (rule 6), and duration is
    /// the one measurement almost every source can supply.
    public struct RegistryEntry: Sendable, Equatable {
        public let family: Family
        public let referenceSpeedMetresPerSecond: Double?
        public let referenceWatts: Double?
        public let met: Double
        /// Fraction of elapsed time counted as active when the source gives
        /// no active-time figure of its own (rule 6). Nil means elapsed time
        /// is used whole, which is correct for a continuous activity.
        public let activeShare: Double?
        public let skillRule: SkillRule
        /// Decision D3's addendum for running only: the cardio skill *not*
        /// chosen by `skillRule` still receives 33% of base XP, on top of
        /// the muscle shares below.
        public let creditsOppositeCardioSkill: Bool
        /// Decision 17's muscle-group credit, each entry a fraction of base
        /// XP. Empty for every activity decision 17 does not name.
        public let muscleShares: [Skill: Double]

        public init(
            family: Family,
            referenceSpeedMetresPerSecond: Double?,
            referenceWatts: Double?,
            met: Double,
            activeShare: Double?,
            skillRule: SkillRule,
            creditsOppositeCardioSkill: Bool = false,
            muscleShares: [Skill: Double] = [:]
        ) {
            self.family = family
            self.referenceSpeedMetresPerSecond = referenceSpeedMetresPerSecond
            self.referenceWatts = referenceWatts
            self.met = met
            self.activeShare = activeShare
            self.skillRule = skillRule
            self.creditsOppositeCardioSkill = creditsOppositeCardioSkill
            self.muscleShares = muscleShares
        }
    }

    /// Every calibrated, researched or assumed number the candidate scores
    /// with. Two instances exist, disagreeing only in `referenceMinuteBaseXP`
    /// — the one figure the parent plan's two anchors set differently — so
    /// every other constant, including the whole registry, is identical
    /// under both and every fixture in the Phase 1 report can be scored
    /// under each without rebuilding anything else.
    public struct Constants: Sendable, Equatable {
        /// Base XP for one minute at an activity's reference pace.
        /// **Anchor A** (175): one band-4 heart-rate minute under v5 —
        /// `ScoringVersion.v5.cardio.pointsPerMinuteByBand[3]` (5) ×
        /// `ScoringVersion.v5.cardio.mepScale` (35). **Anchor B**: derived by
        /// `anchorB()` from the real `LiftingXP` working set (decision 39).
        public var referenceMinuteBaseXP: Double
        /// Cap on the speed/power factor: decision D1, "faster pays in
        /// proportion to speed, capped" at 1.5×.
        public var speedFactorCap: Double
        /// Floor on the speed factor: sources.md §2, "no sport-specific
        /// primary evidence exists ... this is a game-design choice, not a
        /// physiological one" — proposed uniformly across every distance
        /// activity for want of evidence to differentiate them.
        public var speedFactorFloor: Double
        /// Rule D2: a duration-only estimate pays half of what the
        /// equivalent heart-rate minute would.
        public var durationEstimateDiscount: Double
        /// **Assumption** (sources.md §6): a mid-life, mixed-sex recreational
        /// adult's maximal MET, used only to place a Compendium MET on
        /// %heart-rate reserve for the duration-estimate path. Kaminsky et
        /// al. (2015) FRIEND registry brackets this 8–14 across ages and
        /// sexes; 10 is the working midpoint, not a measured figure.
        public var assumedMaximalMET: Double
        /// Decision D3: continuous efforts of this length or less credit
        /// Conditioning; longer ones credit Endurance. 600 seconds is
        /// decision 39's own "ten minutes", the figure the parity check is
        /// built around.
        public var conditioningMaxContinuousSeconds: Double
        /// Decision D3: half of Prayer's 136 a minute
        /// (`ScoringVersion.v5.cardio.prayerXPPerMinute`).
        public var flexibilityXPPerMinute: Double
        /// Decision 8's curve, carried into Flexibility by D3: the first
        /// this many credited minutes count in full.
        public var flexibilityFullMinutes: Double
        /// The next this many minutes count at half rate; nothing beyond.
        public var flexibilityHalfMinutes: Double
        /// The heart-rate path this candidate reuses verbatim for the
        /// fallback and duration-estimate methods: `ScoringVersion.v5.cardio`
        /// — its bands, its `mepScale`, its intensity basis. Rule 5
        /// explicitly says not to invent a new heart-rate rule; this is
        /// today's.
        public var hrPath: CardioXP.Constants
        public var registry: [ActivityType: RegistryEntry]

        public init(
            referenceMinuteBaseXP: Double,
            registry: [ActivityType: RegistryEntry] = Constants.defaultRegistry,
            speedFactorCap: Double = 1.5,
            speedFactorFloor: Double = 0.4,
            durationEstimateDiscount: Double = 0.5,
            assumedMaximalMET: Double = 10,
            conditioningMaxContinuousSeconds: Double = 600,
            flexibilityXPPerMinute: Double = 68,
            flexibilityFullMinutes: Double = 60,
            flexibilityHalfMinutes: Double = 30,
            hrPath: CardioXP.Constants = ScoringVersion.v5.cardio
        ) {
            self.referenceMinuteBaseXP = referenceMinuteBaseXP
            self.registry = registry
            self.speedFactorCap = speedFactorCap
            self.speedFactorFloor = speedFactorFloor
            self.durationEstimateDiscount = durationEstimateDiscount
            self.assumedMaximalMET = assumedMaximalMET
            self.conditioningMaxContinuousSeconds = conditioningMaxContinuousSeconds
            self.flexibilityXPPerMinute = flexibilityXPPerMinute
            self.flexibilityFullMinutes = flexibilityFullMinutes
            self.flexibilityHalfMinutes = flexibilityHalfMinutes
            self.hrPath = hrPath
        }

        // MARK: - The registry

        /// Rowing machine. Reference pace 2:30/500 m (sources.md §1, plan
        /// D1, already agreed). Reference power 103.7 W: Concept2's own
        /// watts = 2.80 ÷ (seconds per metre)³ (sources.md §3), evaluated at
        /// the reference pace's 0.3 s/m. The rowing-machine MET group is
        /// withheld in sources.md §4 (the aggregated figures are internally
        /// inconsistent and unverified against the primary PDF); `5.0`
        /// (general moderate cardio) stands in for the duration-estimate
        /// path only, which a rower with a reported pace never actually
        /// reaches. **Assumption.**
        private static let rowing = RegistryEntry(
            family: .rowing,
            referenceSpeedMetresPerSecond: 500.0 / 150.0,
            referenceWatts: 2.80 / pow(150.0 / 500.0, 3),
            met: 5.0,
            activeShare: nil,
            skillRule: .durationDependent,
            muscleShares: [.back: 0.33, .hamstrings: 0.33, .core: 0.33]
        )

        /// Running. Reference pace 6:00/km (sources.md §1, plan D1). MET 9.3
        /// is the Compendium's "running, 6.0–6.3 mph" band (sources.md §4),
        /// chosen because it brackets the reference pace (6.0 km/h ≈
        /// 6:00/km's near neighbour on the mph scale). Decision D3 gives
        /// running the one muscle-share list with a fourth line: 33% to
        /// whichever of Endurance/Conditioning `skillRule` did not choose.
        private static let running = RegistryEntry(
            family: .running,
            referenceSpeedMetresPerSecond: 1000.0 / 360.0,
            referenceWatts: nil,
            met: 9.3,
            activeShare: nil,
            skillRule: .durationDependent,
            creditsOppositeCardioSkill: true,
            muscleShares: [.calves: 0.33, .quads: 0.33, .hamstrings: 0.33]
        )

        /// Walking. Reference pace 5.6 km/h, the bottom of the Compendium's
        /// "brisk" band and one notch above Bohannon & Andrews' comfortable
        /// self-selected gait speed (sources.md §1). MET 4.8 is that same
        /// "brisk, 3.5–3.9 mph" band (sources.md §4/§6). Always Endurance,
        /// per decision D3, whatever its pace or heart rate.
        private static let walking = RegistryEntry(
            family: .walking,
            referenceSpeedMetresPerSecond: 5.6 * 1000 / 3600,
            referenceWatts: nil,
            met: 4.8,
            activeShare: nil,
            skillRule: .alwaysEndurance,
            muscleShares: [.calves: 0.33, .quads: 0.33, .glutes: 0.33]
        )

        /// Hiking. Reference pace 5 km/h flat-equivalent, Naismith's Rule
        /// (sources.md §1); ascent is `CardioXP.ascentBonus`'s job, out of
        /// scope here. MET 6.0 is the Compendium's "hiking, cross country"
        /// (sources.md §4). Always Endurance, as walking.
        private static let hiking = RegistryEntry(
            family: .hiking,
            referenceSpeedMetresPerSecond: 5.0 * 1000 / 3600,
            referenceWatts: nil,
            met: 6.0,
            activeShare: nil,
            skillRule: .alwaysEndurance,
            muscleShares: [.calves: 0.33, .quads: 0.33, .glutes: 0.33]
        )

        /// Pool swimming, freestyle. Reference pace 2:00/100 m, the fast
        /// edge of USMS's "solid recreational" bracket (sources.md §1). MET
        /// 8.0 is the Compendium's "medium/fast" freestyle band (sources.md
        /// §4), matching the "moderately hard" framing the pace was chosen
        /// under.
        private static let swimming = RegistryEntry(
            family: .swimming,
            referenceSpeedMetresPerSecond: 100.0 / 120.0,
            referenceWatts: nil,
            met: 8.0,
            activeShare: nil,
            skillRule: .durationDependent,
            muscleShares: [.back: 0.33, .shoulders: 0.33, .core: 0.33]
        )

        /// Outdoor cycling. Reference pace 25 km/h (sources.md §1). Reference
        /// power 150 W, ≈2.1 W/kg for a 70 kg rider, the lower-middle of the
        /// "beginner" power-to-weight band (sources.md §3). MET 10.3 is the
        /// Compendium's "stationary, 126–150 W" band (sources.md §4/§6),
        /// matching the reference watts.
        private static let cycling = RegistryEntry(
            family: .cycling,
            referenceSpeedMetresPerSecond: 25.0 * 1000 / 3600,
            referenceWatts: 150,
            met: 10.3,
            activeShare: nil,
            skillRule: .durationDependent,
            muscleShares: [.quads: 0.33, .glutes: 0.33]
        )

        /// Elliptical. No distance or power measure in the registry, so this
        /// only ever scores by heart rate or duration estimate. MET 5.0 is
        /// the Compendium's "moderate" band (sources.md §4); the "vigorous"
        /// 9.0 figure is not used because a duration-only record carries no
        /// way to tell which intensity was meant, and the moderate figure is
        /// the more conservative default.
        private static let elliptical = RegistryEntry(
            family: .machineCardio,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 5.0,
            activeShare: nil,
            skillRule: .durationDependent
        )

        /// Stair climbing machine. MET 9.3 is the Compendium's "stair
        /// treadmill ergometer, general" (sources.md §4).
        private static let stairClimbing = RegistryEntry(
            family: .machineCardio,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 9.3,
            activeShare: nil,
            skillRule: .durationDependent
        )

        /// HIIT / interval training. MET 7.0 is the Compendium's "HIIT,
        /// moderate" band (sources.md §4); the "vigorous" 11.0 figure is left
        /// unused for the same conservative-default reason as elliptical.
        /// Always Conditioning, per decision D3's "interval ... sport types".
        private static let intervals = RegistryEntry(
            family: .machineCardio,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 7.0,
            activeShare: nil,
            skillRule: .alwaysConditioning
        )

        /// General cross-training / mixed circuit work. Not confirmed in the
        /// 2024 Compendium edition (sources.md §4); `5.0` (general moderate
        /// cardio) stands in rather than carrying the 2011 edition's 7.3
        /// forward across an edition it was never verified in. **Assumption.**
        private static let crossTraining = RegistryEntry(
            family: .machineCardio,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 5.0,
            activeShare: nil,
            skillRule: .durationDependent
        )

        /// General mixed-cardio class. Same unverified 2024-edition gap as
        /// cross-training (sources.md §4); the same `5.0` **assumption**
        /// stands in.
        private static let mixedCardio = RegistryEntry(
            family: .machineCardio,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 5.0,
            activeShare: nil,
            skillRule: .durationDependent
        )

        /// Jump rope. MET 11.0 is the Compendium's "rope skipping, general"
        /// (sources.md §4).
        private static let jumpRope = RegistryEntry(
            family: .machineCardio,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 11.0,
            activeShare: nil,
            skillRule: .durationDependent
        )

        /// Tennis. MET 8.0 is the Compendium's singles code (Taylor 420,
        /// sources.md §4). Active share 0.28 is Reilly & Palmer's
        /// club-standard effective playing time, 27.9% (sources.md §5) —
        /// the measured figure the contract calls for, not sources.md's own
        /// separately-labelled gameplay proposal of 20%. Always Conditioning
        /// (a stop-start sport, decision D3).
        private static let tennis = RegistryEntry(
            family: .racquetOrClubSport,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 8.0,
            activeShare: 0.28,
            skillRule: .alwaysConditioning
        )

        /// Badminton. MET 5.5 is the Compendium's "social singles/doubles"
        /// code (sources.md §4). Active share 0.31 sits at the measured
        /// match-play figures, ~31% and 32.3% ± 8.4% (sources.md §5).
        private static let badminton = RegistryEntry(
            family: .racquetOrClubSport,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 5.5,
            activeShare: 0.31,
            skillRule: .alwaysConditioning
        )

        /// Golf. MET 4.3 is the Compendium's "walking, carrying clubs" code
        /// (sources.md §4), matching the walking-based active-time measure.
        /// Active share 0.42 is the measured walking-alone share of an
        /// 18-hole round (sources.md §5) — the swing/wait split was not
        /// recoverable from the primary source, so this is the walking
        /// figure alone, not sources.md's rounded-up 45% gameplay proposal.
        private static let golf = RegistryEntry(
            family: .racquetOrClubSport,
            referenceSpeedMetresPerSecond: nil,
            referenceWatts: nil,
            met: 4.3,
            activeShare: 0.42,
            skillRule: .alwaysConditioning
        )

        /// `.yoga` and `.pilates` are deliberately absent: rule 7 scores
        /// them on `flexibilityMinutes` before the registry is ever
        /// consulted, and they take no MET, pace or power at all.
        public static let defaultRegistry: [ActivityType: RegistryEntry] = [
            .rowing: rowing,
            .running: running,
            .walking: walking,
            .hiking: hiking,
            .swimming: swimming,
            .cycling: cycling,
            .elliptical: elliptical,
            .stairClimbing: stairClimbing,
            .intervals: intervals,
            .crossTraining: crossTraining,
            .mixedCardio: mixedCardio,
            .jumpRope: jumpRope,
            .tennis: tennis,
            .badminton: badminton,
            .golf: golf
        ]

        // MARK: - The two anchors

        /// Anchor A — "hard minute": one minute at an activity's reference
        /// pace pays one band-4 heart-rate minute under v5.
        public static let anchorA = Constants(referenceMinuteBaseXP: 175)

        /// Anchor B — decision 39 parity: ten minutes at reference pace are
        /// worth about 1.2 working sets at equal levels, so the per-minute
        /// rate is `1.2 × workingSetBaseXP() ÷ 10`. Throws only if
        /// `workingSetBaseXP()` does (`ConstantsError.missingStrengthExponent`
        /// — v5 losing its strength term).
        public static func anchorB() throws -> Constants {
            Constants(referenceMinuteBaseXP: 1.2 * (try workingSetBaseXP()) / 10)
        }

        /// Decision 39's own working set, scored under the *real*
        /// `LiftingXP.calculate` and `WorkoutScoring`'s strength term, both
        /// under `ScoringVersion.v5.lifting`: five reps at 85 kg (85% of a
        /// 100 kg bench) by an 80 kg lifter, one normal working set,
        /// attributed 100% to chest. No rolling best is supplied, so the
        /// set's own estimated one-rep max is the only reference `LiftingXP`
        /// has — which is exactly decision 39's "at equal levels" framing:
        /// nothing here is inflated by training history.
        ///
        /// Decision 39's prose puts this at "about 885"; this candidate
        /// computes it independently from the shipped formula rather than
        /// matching that figure by construction, and the two are compared
        /// in `ActivityCandidateTests.workingSetMatchesDecision39Definition`.
        public static func workingSetBaseXP() throws -> Double {
            guard let exponent = ScoringVersion.v5.strengthExponent else {
                throw ConstantsError.missingStrengthExponent
            }
            let weightKilograms = 85.0
            let repetitions = 5.0
            let bodyMassKilograms = 80.0

            let exercise = LiftingXP.Exercise(
                id: "decision-39-working-set",
                sets: [LiftingXP.Set(weightKilograms: weightKilograms, repetitions: repetitions, kind: .normal)],
                attribution: [LiftingXP.Attribution(skill: .chest, share: 1.0)]
            )
            let lifting = try LiftingXP.calculate(
                exercises: [exercise],
                at: Date(timeIntervalSince1970: 0),
                constants: ScoringVersion.v5.lifting
            )
            let estimate = try LiftingXP.estimatedOneRepMax(
                weightKilograms: weightKilograms,
                repetitions: repetitions,
                constants: ScoringVersion.v5.lifting
            )
            let strengthFactor = pow(estimate / bodyMassKilograms, exponent)
            return (lifting.xpBySkill[.chest] ?? 0) * strengthFactor
        }
    }
}
