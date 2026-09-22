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
        /// The Compendium MET verified at this activity's reference PACE
        /// (sources.md §7), feeding `referenceMinuteXP(constants:)`. `nil`
        /// for every registry entry with no distance-based reference pace
        /// at all (rule 6's duration-estimate-only activities never reach
        /// the performance path, so they never need this).
        public let metAtReferencePace: Double?
        /// The Compendium MET verified at this activity's reference POWER
        /// (sources.md §7), only when the power reference is a *different*
        /// physical modality from the pace reference with its own
        /// Compendium code — today that is cycling alone: outdoor speed and
        /// stationary wattage are separate Compendium categories with
        /// different METs. `nil` means the power reference is the same
        /// physical point as the pace reference (rowing: Concept2's own
        /// watts formula makes pace and watts strictly equivalent, so there
        /// is only one MET to look up), and `referenceMinuteXPForPower`
        /// falls back to `metAtReferencePace` in that case.
        public let metAtReferencePower: Double?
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
            metAtReferencePace: Double? = nil,
            metAtReferencePower: Double? = nil,
            activeShare: Double?,
            skillRule: SkillRule,
            creditsOppositeCardioSkill: Bool = false,
            muscleShares: [Skill: Double] = [:]
        ) {
            self.family = family
            self.referenceSpeedMetresPerSecond = referenceSpeedMetresPerSecond
            self.referenceWatts = referenceWatts
            self.met = met
            self.metAtReferencePace = metAtReferencePace
            self.metAtReferencePower = metAtReferencePower
            self.activeShare = activeShare
            self.skillRule = skillRule
            self.creditsOppositeCardioSkill = creditsOppositeCardioSkill
            self.muscleShares = muscleShares
        }

        // MARK: - Intensity-weighted reference-minute pricing

        /// Base XP for one minute at this activity's reference pace: the
        /// same MET → %HRR → v5 band → points path the duration-estimate
        /// method already uses — `(met − 1) ÷ (assumedMaximalMET − 1) × 100`,
        /// clamped 0–100, then `CardioXP.pointsPerMinute` — scaled by
        /// `hrPath.mepScale`. "A reference minute pays exactly what today's
        /// heart-rate scoring pays for a minute at that activity's typical
        /// intensity" (Ollie, 22 September 2026, evening) is this number,
        /// computed rather than chosen; decision 39's parity with lifting is
        /// now held by construction instead of picked from two anchors.
        /// `nil` when this entry has no reference pace at all.
        public func referenceMinuteXP(constants: ActivityCandidate.Constants) -> Double? {
            Self.referenceMinuteXP(met: metAtReferencePace, constants: constants)
        }

        /// As `referenceMinuteXP(constants:)`, but for the power path's own
        /// reference point (sources.md §7) when it differs physically from
        /// the pace reference. Falls back to `metAtReferencePace` when
        /// `metAtReferencePower` is nil, which is exactly right for rowing
        /// (see its doc comment) and simply unreachable for every activity
        /// with no power path at all.
        public func referenceMinuteXPForPower(constants: ActivityCandidate.Constants) -> Double? {
            Self.referenceMinuteXP(met: metAtReferencePower ?? metAtReferencePace, constants: constants)
        }

        private static func referenceMinuteXP(met: Double?, constants: ActivityCandidate.Constants) -> Double? {
            guard let met else { return nil }
            let percentHRR = min(max((met - 1) / (constants.assumedMaximalMET - 1) * 100, 0), 100)
            let points = CardioXP.pointsPerMinute(atIntensityPercent: percentHRR, constants: constants.hrPath)
            return points * constants.hrPath.mepScale
        }
    }

    /// Every calibrated, researched or assumed number the candidate scores
    /// with. A single instance, `.candidate` — the 22 September 2026 evening
    /// decision withdrew the two single-rate anchors (`referenceMinuteBaseXP`
    /// applied uniformly to every activity) in favour of weighting each
    /// activity's reference minute by how hard that activity actually is, so
    /// there is no longer a figure for two constant sets to disagree on.
    public struct Constants: Sendable, Equatable {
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
        /// adult's maximal MET, used to place a Compendium MET on %heart-rate
        /// reserve — for the duration-estimate path, and, since 22 September
        /// 2026, for every registry entry's `referenceMinuteXP(constants:)`
        /// too, the same conversion doing both jobs. Kaminsky et al. (2015)
        /// FRIEND registry brackets this 8–14 across ages and sexes; 10 is
        /// the working midpoint, not a measured figure.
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
        /// the reference pace's 0.3 s/m — pace and watts describe the same
        /// physical point for a Concept2 erg, not two different efforts, so
        /// `metAtReferencePace` prices both paths and `metAtReferencePower`
        /// is nil. MET 7.5 is the verified Compendium code for that wattage
        /// band (sources.md §7: code 02072, "Rowing, stationary, 100 to 149
        /// watts, vigorous effort") — opening the primary PDF directly
        /// resolved the internally-inconsistent aggregation sources.md §4
        /// flagged and replaces the `5.0` stand-in it withheld.
        private static let rowing = RegistryEntry(
            family: .rowing,
            referenceSpeedMetresPerSecond: 500.0 / 150.0,
            referenceWatts: 2.80 / pow(150.0 / 500.0, 3),
            met: 7.5,
            metAtReferencePace: 7.5,
            activeShare: nil,
            skillRule: .durationDependent,
            muscleShares: [.back: 0.33, .hamstrings: 0.33, .core: 0.33]
        )

        /// Running. Reference pace 6:00/km (sources.md §1, plan D1). MET 9.3
        /// is the Compendium's "Running, 6–6.3 mph (10 min/mile)" code,
        /// verified directly against the primary PDF (sources.md §7: code
        /// 12050) — 10 min/mile is 6:00/km's near-exact match. Decision D3
        /// gives running the one muscle-share list with a fourth line: 33%
        /// to whichever of Endurance/Conditioning `skillRule` did not choose.
        private static let running = RegistryEntry(
            family: .running,
            referenceSpeedMetresPerSecond: 1000.0 / 360.0,
            referenceWatts: nil,
            met: 9.3,
            metAtReferencePace: 9.3,
            activeShare: nil,
            skillRule: .durationDependent,
            creditsOppositeCardioSkill: true,
            muscleShares: [.calves: 0.33, .quads: 0.33, .hamstrings: 0.33]
        )

        /// Walking. Reference pace 5.6 km/h, the bottom of the Compendium's
        /// "brisk" band and one notch above Bohannon & Andrews' comfortable
        /// self-selected gait speed (sources.md §1). MET 4.8 is that same
        /// "brisk, 3.5–3.9 mph" band, verified directly against the primary
        /// PDF (sources.md §7: code 17200). Always Endurance, per decision
        /// D3, whatever its pace or heart rate.
        private static let walking = RegistryEntry(
            family: .walking,
            referenceSpeedMetresPerSecond: 5.6 * 1000 / 3600,
            referenceWatts: nil,
            met: 4.8,
            metAtReferencePace: 4.8,
            activeShare: nil,
            skillRule: .alwaysEndurance,
            muscleShares: [.calves: 0.33, .quads: 0.33, .glutes: 0.33]
        )

        /// Hiking. Reference pace 5 km/h flat-equivalent, Naismith's Rule
        /// (sources.md §1); ascent is `CardioXP.ascentBonus`'s job, out of
        /// scope here. MET 6.0 is the Compendium's "Hiking, cross country"
        /// code, verified directly against the primary PDF (sources.md §7:
        /// code 17080). Always Endurance, as walking.
        private static let hiking = RegistryEntry(
            family: .hiking,
            referenceSpeedMetresPerSecond: 5.0 * 1000 / 3600,
            referenceWatts: nil,
            met: 6.0,
            metAtReferencePace: 6.0,
            activeShare: nil,
            skillRule: .alwaysEndurance,
            muscleShares: [.calves: 0.33, .quads: 0.33, .glutes: 0.33]
        )

        /// Pool swimming, freestyle. Reference pace 2:00/100 m, the fast
        /// edge of USMS's "solid recreational" bracket (sources.md §1). MET
        /// 8.0 is the Compendium's "Swimming, crawl, medium speed, ~50
        /// yards/minute" code, verified directly against the primary PDF
        /// (sources.md §7: code 18290), matching the "moderately hard"
        /// framing the pace was chosen under.
        private static let swimming = RegistryEntry(
            family: .swimming,
            referenceSpeedMetresPerSecond: 100.0 / 120.0,
            referenceWatts: nil,
            met: 8.0,
            metAtReferencePace: 8.0,
            activeShare: nil,
            skillRule: .durationDependent,
            muscleShares: [.back: 0.33, .shoulders: 0.33, .core: 0.33]
        )

        /// Outdoor cycling. Reference speed 25 km/h (sources.md §1); MET
        /// 10.0 is the verified Compendium "Bicycling, 14–15.9 mph, racing
        /// or leisure, fast, vigorous effort" (sources.md §7: code 01040) —
        /// 25 km/h (≈15.5 mph) falls inside that band. Reference power 150 W
        /// (sources.md §3, ≈2.1 W/kg for a 70 kg rider); MET 8.0 is the
        /// verified Compendium "Bicycling, stationary, 126–150 watts"
        /// (sources.md §7: code 01228) — a *different* Compendium category
        /// from outdoor cycling, not the same effort measured twice, so
        /// cycling alone carries two reference METs (`metAtReferencePower`
        /// is set) where every other registry entry needs only one. Both
        /// verified figures correct the single `10.3` this entry carried
        /// before 22 September, which had actually matched the Compendium's
        /// 151–199 W band rather than 126–150 W. `met` below reuses the
        /// stationary figure as the more conservative of the two for the
        /// duration-estimate fallback, matching the conservative-default
        /// choice already made for elliptical and HIIT.
        private static let cycling = RegistryEntry(
            family: .cycling,
            referenceSpeedMetresPerSecond: 25.0 * 1000 / 3600,
            referenceWatts: 150,
            met: 8.0,
            metAtReferencePace: 10.0,
            metAtReferencePower: 8.0,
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

        // MARK: - The candidate constants

        /// The one Phase 1 constant set. Before 22 September 2026 this
        /// candidate held two competing instances (`anchorA`, `anchorB`),
        /// disagreeing only in a single uniform `referenceMinuteBaseXP`;
        /// Ollie withdrew both that evening in favour of weighting each
        /// activity's reference minute by how hard that activity actually
        /// is (`RegistryEntry.referenceMinuteXP(constants:)`), so every
        /// number here is now settled by the registry rather than chosen
        /// between two anchors.
        public static let candidate = Constants()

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
