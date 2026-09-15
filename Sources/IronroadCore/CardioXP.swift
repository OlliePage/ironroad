import Foundation

/// Pure cardio, flexibility and prayer maths, shared by the server and app.
///
/// Unlike lifting, these are computed on-device: Health data cannot leave the
/// phone, so this module is compiled into the app and fed by a HealthKit
/// adapter. It knows nothing about HealthKit, for the same reason `LiftingXP`
/// knows nothing about Hevy — the load-bearing formulas stay in the
/// dependency-free shared module, and translating from a platform's vocabulary
/// is an explicit step at the boundary rather than a silent default.
public enum CardioXP {

    /// Every calibrated or guessed number on the cardio path.
    public struct Constants: Sendable, Equatable {
        /// Multiplier that lands MEPs on the same scale as lifting, so a hard
        /// 45-minute session is comparable to a heavy leg day.
        public var mepScale: Double
        /// XP per MET-minute on the low-intensity path.
        public var xpPerMETMinute: Double
        /// One MET is roughly 1 kcal per kg per hour, so MET-minutes are
        /// 60 × kcal ÷ body mass.
        public var metMinutesPerKilocaloriePerKilogram: Double

        /// Fraction of a hike's XP routed to *each* of quads and calves per
        /// 100 m of ascent.
        public var ascentSharePer100Metres: Double
        /// Cap on the combined leg bonus.
        public var ascentShareCap: Double

        public var flexibilityXPPerMinute: Double
        public var flexibilityLongSessionMinutes: Double
        public var flexibilityLongSessionMultiplier: Double

        public var prayerXPPerMinute: Double
        public var prayerDailyMinuteCap: Double

        /// Lower bound of zone 3 as a percentage of maximum heart rate. The
        /// endurance/conditioning split sits here.
        public var zoneThreeLowerBoundPercent: Double

        /// Used only when Health has no observed maximum: 220 − age.
        public var ageFormulaConstant: Double

        public init(
            mepScale: Double = 60,
            xpPerMETMinute: Double = 8,
            metMinutesPerKilocaloriePerKilogram: Double = 60,
            ascentSharePer100Metres: Double = 0.02,
            ascentShareCap: Double = 0.30,
            flexibilityXPPerMinute: Double = 25,
            flexibilityLongSessionMinutes: Double = 45,
            flexibilityLongSessionMultiplier: Double = 1.5,
            prayerXPPerMinute: Double = 60,
            prayerDailyMinuteCap: Double = 60,
            zoneThreeLowerBoundPercent: Double = 70,
            ageFormulaConstant: Double = 220
        ) {
            self.mepScale = mepScale
            self.xpPerMETMinute = xpPerMETMinute
            self.metMinutesPerKilocaloriePerKilogram = metMinutesPerKilocaloriePerKilogram
            self.ascentSharePer100Metres = ascentSharePer100Metres
            self.ascentShareCap = ascentShareCap
            self.flexibilityXPPerMinute = flexibilityXPPerMinute
            self.flexibilityLongSessionMinutes = flexibilityLongSessionMinutes
            self.flexibilityLongSessionMultiplier = flexibilityLongSessionMultiplier
            self.prayerXPPerMinute = prayerXPPerMinute
            self.prayerDailyMinuteCap = prayerDailyMinuteCap
            self.zoneThreeLowerBoundPercent = zoneThreeLowerBoundPercent
            self.ageFormulaConstant = ageFormulaConstant
        }

        public static let `default` = Constants()
    }

    public enum Error: Swift.Error, Sendable, Equatable {
        case invalidBodyMass
        case invalidDuration
        case invalidEnergy
        case invalidHeartRate
        case invalidAscent
        case invalidConstants
        /// A session that arrived with neither a heart-rate minute nor a
        /// kilocalorie figure has nothing to score. Decision 16: recorded
        /// workouts only, and the kilocalorie path is the fallback, so a
        /// session with no evidence on either path is refused rather than
        /// awarded a guess.
        case noEvidence
    }

    // MARK: - MyZone bands

    /// MyZone effort points per minute, by heart rate as a percentage of max.
    ///
    /// | Band | % of max | Points/min |
    /// |---|---|---|
    /// | 1 | 50–59 | 1 |
    /// | 2 | 60–69 | 2 |
    /// | 3 | 70–79 | 3 |
    /// | 4 | 80–89 | 4 |
    /// | 5 | 90+   | 4 |
    ///
    /// Bands 4 and 5 both pay 4 — that is the MyZone table, not a mistake.
    /// Below 50% pays nothing, which is what the MET-minute path exists to
    /// correct: a gentle walk should not earn zero.
    public static func pointsPerMinute(atPercentOfMaximum percent: Double) -> Double {
        guard percent.isFinite, percent >= 50 else { return 0 }
        switch percent {
        case ..<60: return 1
        case ..<70: return 2
        case ..<80: return 3
        default: return 4
        }
    }

    /// A stretch of a session spent at a given heart rate.
    ///
    /// HealthKit delivers discrete samples; turning those into durations is
    /// the adapter's job, so this stays a pure function of time-in-band.
    public struct HeartRateSegment: Sendable, Equatable {
        public let beatsPerMinute: Double
        public let duration: TimeInterval

        public init(beatsPerMinute: Double, duration: TimeInterval) {
            self.beatsPerMinute = beatsPerMinute
            self.duration = duration
        }
    }

    /// Total MyZone effort points for a session.
    public static func mepTotal(
        segments: [HeartRateSegment],
        maximumHeartRate: Double,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard maximumHeartRate.isFinite, maximumHeartRate > 0 else {
            throw Error.invalidHeartRate
        }

        var total = 0.0
        for segment in segments {
            guard segment.duration.isFinite, segment.duration >= 0 else {
                throw Error.invalidDuration
            }
            guard segment.beatsPerMinute.isFinite, segment.beatsPerMinute >= 0 else {
                throw Error.invalidHeartRate
            }
            let percent = segment.beatsPerMinute / maximumHeartRate * 100
            total += pointsPerMinute(atPercentOfMaximum: percent) * (segment.duration / 60)
        }
        return total
    }

    // MARK: - Session XP

    /// Which path paid out.
    ///
    /// Kept in the result rather than discarded because it is the fastest way
    /// to see whether the kilocalorie fallback is being reached at all, and
    /// the workout log can show it.
    public enum Path: Sendable, Equatable {
        case myZoneEffortPoints
        case metMinutes
    }

    public struct SessionAward: Sendable, Equatable {
        public let xp: Double
        public let path: Path
        /// Total MyZone effort points. Zero on the kilocalorie path.
        public let mepTotal: Double
        /// MET-minutes. Zero on the heart-rate path, where kilocalories are
        /// not consulted.
        public let metMinutes: Double

        public init(xp: Double, path: Path, mepTotal: Double, metMinutes: Double) {
            self.xp = xp
            self.path = path
            self.mepTotal = mepTotal
            self.metMinutes = metMinutes
        }
    }

    /// Score a cardio session.
    ///
    /// ```
    /// MEP path     = MEP_total × mepScale                      (any heart-rate segment present)
    /// MET-min path = xpPerMETMinute × 60 × kcal / bodyMass_kg   (no heart-rate segment at all)
    /// ```
    ///
    /// Decision 16 (`docs/product/2026-09-06-grill-session-decisions.md`):
    /// heart-rate minutes inside a recorded workout are the method, and the
    /// kilocalorie path is the fallback for a session that arrived without
    /// heart-rate data — never a second method. With any heart-rate segment
    /// present the kilocalorie figure is not consulted, even where it would
    /// pay more; the `max` this replaced could only ever have chosen the
    /// kilocalorie path when the heart-rate record was missing or wrong.
    ///
    /// The fallback still exists because a workout recorded on a chest
    /// strap-less machine, or logged by hand, carries kilocalories and no
    /// heart rate, and real aerobic base built on such a session should not
    /// score nothing.
    public static func sessionXP(
        heartRate segments: [HeartRateSegment],
        maximumHeartRate: Double,
        activeEnergyKilocalories: Double?,
        bodyMassKilograms: Double?,
        constants: Constants = .default
    ) throws -> SessionAward {
        try validate(constants)

        if !segments.isEmpty {
            let mep = try mepTotal(
                segments: segments,
                maximumHeartRate: maximumHeartRate,
                constants: constants
            )
            return SessionAward(
                xp: mep * constants.mepScale,
                path: .myZoneEffortPoints,
                mepTotal: mep,
                metMinutes: 0
            )
        }

        guard let activeEnergyKilocalories else {
            throw Error.noEvidence
        }
        guard activeEnergyKilocalories.isFinite, activeEnergyKilocalories >= 0 else {
            throw Error.invalidEnergy
        }
        guard let bodyMassKilograms, bodyMassKilograms.isFinite, bodyMassKilograms > 0 else {
            throw Error.invalidBodyMass
        }

        let metMinutes = constants.metMinutesPerKilocaloriePerKilogram
            * activeEnergyKilocalories / bodyMassKilograms
        return SessionAward(
            xp: metMinutes * constants.xpPerMETMinute,
            path: .metMinutes,
            mepTotal: 0,
            metMinutes: metMinutes
        )
    }

    // MARK: - Ascent

    /// Legs earned on a hill, as a bonus rather than a deduction.
    ///
    /// 2% of the session's XP to quads and 2% to calves per 100 m of ascent,
    /// with the combined share capped at 30%. At the cap the two stay in the
    /// same proportion they had on the way up — an even split — so a very long
    /// climb does not silently start favouring one over the other.
    ///
    /// Returned separately from the session XP because it is added to the leg
    /// skills, not taken out of endurance.
    public static func ascentBonus(
        sessionXP: Double,
        ascentMetres: Double,
        constants: Constants = .default
    ) throws -> [Skill: Double] {
        try validate(constants)
        guard sessionXP.isFinite, sessionXP >= 0 else { throw Error.invalidEnergy }
        guard ascentMetres.isFinite, ascentMetres >= 0 else { throw Error.invalidAscent }
        guard ascentMetres > 0, sessionXP > 0 else { return [:] }

        let sharePerSkill = constants.ascentSharePer100Metres * (ascentMetres / 100)
        let combined = min(sharePerSkill * 2, constants.ascentShareCap)
        let each = combined / 2

        return [.quads: sessionXP * each, .calves: sessionXP * each]
    }

    // MARK: - Flexibility and prayer

    /// Flexibility scores on time, not energy: range-of-motion adaptation is
    /// time-under-stretch rather than work done.
    public static func flexibilityXP(
        minutes: Double,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard minutes.isFinite, minutes >= 0 else { throw Error.invalidDuration }

        let base = minutes * constants.flexibilityXPPerMinute
        return minutes > constants.flexibilityLongSessionMinutes
            ? base * constants.flexibilityLongSessionMultiplier
            : base
    }

    /// Prayer trains slowly and passively, like the original.
    ///
    /// The daily cap is what stops a timer left running from becoming the
    /// dominant XP source, so it is applied to minutes before scoring rather
    /// than to the XP afterwards.
    public static func prayerXP(
        mindfulMinutes: Double,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard mindfulMinutes.isFinite, mindfulMinutes >= 0 else { throw Error.invalidDuration }

        return min(mindfulMinutes, constants.prayerDailyMinuteCap) * constants.prayerXPPerMinute
    }

    // MARK: - Maximum heart rate

    /// The denominator for every band calculation.
    ///
    /// The highest value Health has actually seen in the trailing 12 months
    /// beats `220 − age`, which is a population average with a standard
    /// deviation wide enough to put an individual a whole band out. The age
    /// formula is the fallback only.
    public static func maximumHeartRate(
        observedInTrailingYear observed: Double?,
        ageInYears: Double?,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)

        if let observed, observed.isFinite, observed > 0 {
            return observed
        }
        guard let ageInYears, ageInYears.isFinite, ageInYears > 0,
              ageInYears < constants.ageFormulaConstant
        else {
            throw Error.invalidHeartRate
        }
        return constants.ageFormulaConstant - ageInYears
    }

    // MARK: - Classification

    /// What kind of session this was, where the caller already knows.
    public enum ActivityKind: Sendable, Equatable {
        /// Walks and hikes are endurance by definition, whatever their heart
        /// rate does.
        case walkOrHike
        /// Anything else: classified on heart rate.
        case heartRateClassified
    }

    /// Endurance or conditioning.
    ///
    /// The spec's rule, implemented as written: median heart rate below zone 3
    /// is endurance, at or above is conditioning; walks and hikes are always
    /// endurance.
    ///
    /// Its known weakness is recorded here rather than quietly worked around.
    /// A median misclassifies intervals: forty minutes alternating between
    /// zone 5 and a walking recovery has a median that can sit in zone 2, and
    /// the session scores as endurance despite being the hardest conditioning
    /// work of the week. Whether to replace the median with time-above-zone-3,
    /// or a spread measure, is an open decision — it is deliberately not made
    /// here.
    public static func classify(
        medianPercentOfMaximum: Double,
        activityKind: ActivityKind = .heartRateClassified,
        constants: Constants = .default
    ) throws -> Skill {
        try validate(constants)
        guard medianPercentOfMaximum.isFinite, medianPercentOfMaximum >= 0 else {
            throw Error.invalidHeartRate
        }
        guard activityKind == .heartRateClassified else { return .endurance }

        return medianPercentOfMaximum < constants.zoneThreeLowerBoundPercent
            ? .endurance
            : .conditioning
    }

    // MARK: - Validation

    private static func validate(_ constants: Constants) throws {
        let positive = [
            constants.mepScale,
            constants.xpPerMETMinute,
            constants.metMinutesPerKilocaloriePerKilogram,
            constants.flexibilityXPPerMinute,
            constants.flexibilityLongSessionMinutes,
            constants.flexibilityLongSessionMultiplier,
            constants.prayerXPPerMinute,
            constants.prayerDailyMinuteCap,
            constants.zoneThreeLowerBoundPercent,
            constants.ageFormulaConstant
        ].allSatisfy { $0.isFinite && $0 > 0 }

        guard positive,
              constants.ascentSharePer100Metres.isFinite,
              constants.ascentSharePer100Metres >= 0,
              constants.ascentShareCap.isFinite,
              constants.ascentShareCap >= 0,
              constants.ascentShareCap <= 1
        else {
            throw Error.invalidConstants
        }
    }
}
