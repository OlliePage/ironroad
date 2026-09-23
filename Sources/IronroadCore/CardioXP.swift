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

    /// The scale a heart rate is placed on before it is banded.
    ///
    /// The two scales agree on nothing but their ends. Percent of maximum is
    /// MyZone's: a reading of 136 against a maximum of 190 is 71.6 per cent.
    /// Heart-rate reserve is Fitness's (and Karvonen's): the same reading
    /// against the same maximum and a resting rate of 55 is 60.0 per cent,
    /// because it measures how far a reading has climbed from rest towards
    /// the maximum rather than how close it is to the maximum. The reserve
    /// scale therefore reads lower for every heart rate below the maximum,
    /// and a band table written for one scale mis-prices every minute on
    /// the other — which is why the basis is a constant beside the table,
    /// not an argument at the call site.
    public enum IntensityBasis: String, Sendable, Codable, Equatable {
        /// `rate ÷ maximum`. MyZone's scale, and the one v1 and v2 scored on.
        case percentOfMaximum
        /// `(rate − resting) ÷ (maximum − resting)`. Fitness's scale, and
        /// the one v4 scores on (decision 38). Stored as "heartRateReserve";
        /// the case is named without that prefix because a guard test
        /// forbids the text `.heartRate` outside the Health client.
        case reserve = "heartRateReserve"
    }

    /// Every calibrated or guessed number on the cardio path.
    public struct Constants: Sendable, Equatable {
        /// Multiplier that lands effort points on the same scale as lifting,
        /// so a hard 45-minute session is comparable to a heavy leg day.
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
        /// Minutes after `prayerDailyMinuteCap` that still earn, at half
        /// rate. Zero (the shipped default, and every version through v4)
        /// reproduces the old flat cap exactly: `prayerXP` adds
        /// `0.5 × min(max(m − cap, 0), half)` credited minutes, and that
        /// term is zero whenever `half` is zero.
        public var prayerHalfRateMinutes: Double

        /// The scale the bands divide.
        public var intensityBasis: IntensityBasis
        /// Lower bounds of bands one to five, ascending, as percentages of
        /// the scale. Below the first bound a minute earns nothing: that
        /// floor is what keeps a warm-up shuffle inside a recorded workout
        /// from being paid, and it is the only thing that does, because a
        /// recorded workout's every minute is otherwise inside the record.
        public var bandLowerBoundsPercent: [Double]
        /// Points a minute in bands one to five. Never decreasing: a harder
        /// minute is never worth less than an easier one.
        public var pointsPerMinuteByBand: [Double]
        /// The first band (one-based) whose median counts as conditioning
        /// rather than endurance. The spec's "zone 3" rule, expressed as a
        /// band so that it follows the band bounds when they are tuned.
        public var conditioningFromBand: Int
        /// Resting heart rate assumed on the reserve scale when a caller
        /// has none. A phone without a Watch may have no resting reading in
        /// Health at all; scoring must not stop for it, and the figure used
        /// is recorded beside the award so the assumption is visible.
        /// **Assumption:** 60, a population median for adults.
        public var assumedRestingHeartRate: Double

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
            prayerHalfRateMinutes: Double = 0,
            intensityBasis: IntensityBasis = .percentOfMaximum,
            bandLowerBoundsPercent: [Double] = [50, 60, 70, 80, 90],
            pointsPerMinuteByBand: [Double] = [1, 2, 3, 4, 4],
            conditioningFromBand: Int = 3,
            assumedRestingHeartRate: Double = 60,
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
            self.prayerHalfRateMinutes = prayerHalfRateMinutes
            self.intensityBasis = intensityBasis
            self.bandLowerBoundsPercent = bandLowerBoundsPercent
            self.pointsPerMinuteByBand = pointsPerMinuteByBand
            self.conditioningFromBand = conditioningFromBand
            self.assumedRestingHeartRate = assumedRestingHeartRate
            self.ageFormulaConstant = ageFormulaConstant
        }

        /// MyZone's table on MyZone's scale: the shipped v1 constants.
        public static let `default` = Constants()

        /// How many bands there are. `BandMinutes` has a bucket for each
        /// and one for the floor, so this is fixed rather than a count of
        /// `bandLowerBoundsPercent`.
        public static let bandCount = 5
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

    // MARK: - The scale

    /// The two heart rates a session is measured against.
    public struct HeartRateReference: Sendable, Equatable {
        public let maximumHeartRate: Double
        /// Consulted on the reserve scale only; nil there means the
        /// constants' assumed figure.
        public let restingHeartRate: Double?

        public init(maximumHeartRate: Double, restingHeartRate: Double? = nil) {
            self.maximumHeartRate = maximumHeartRate
            self.restingHeartRate = restingHeartRate
        }
    }

    /// The resting heart rate the reserve scale divides by: the reference's
    /// own when it is believable, else the constants' assumption. A resting
    /// rate at or above the maximum leaves no reserve to measure and is
    /// refused rather than producing a division by nothing.
    public static func restingHeartRate(
        for reference: HeartRateReference,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard reference.maximumHeartRate.isFinite, reference.maximumHeartRate > 0 else {
            throw Error.invalidHeartRate
        }
        let resting = reference.restingHeartRate ?? constants.assumedRestingHeartRate
        guard resting.isFinite, resting > 0, resting < reference.maximumHeartRate else {
            throw Error.invalidHeartRate
        }
        return resting
    }

    /// Where a heart rate sits on the scale in use, as a percentage.
    ///
    /// On the reserve scale a reading below rest is 0 per cent, not a
    /// negative figure: it is below every band either way, and a negative
    /// percentage would only confuse the working shown to a person.
    public static func intensityPercent(
        beatsPerMinute: Double,
        reference: HeartRateReference,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard beatsPerMinute.isFinite, beatsPerMinute >= 0,
              reference.maximumHeartRate.isFinite, reference.maximumHeartRate > 0
        else { throw Error.invalidHeartRate }
        switch constants.intensityBasis {
        case .percentOfMaximum:
            return beatsPerMinute / reference.maximumHeartRate * 100
        case .reserve:
            let resting = try restingHeartRate(for: reference, constants: constants)
            return max(0, beatsPerMinute - resting) / (reference.maximumHeartRate - resting) * 100
        }
    }

    // MARK: - The bands

    /// The band an intensity falls in, one to five, or zero below band one.
    public static func band(
        atIntensityPercent percent: Double,
        constants: Constants = .default
    ) -> Int {
        guard percent.isFinite else { return 0 }
        var band = 0
        for bound in constants.bandLowerBoundsPercent where percent >= bound {
            band += 1
        }
        return min(band, constants.pointsPerMinuteByBand.count)
    }

    /// Points a minute at an intensity, read from the constants' table.
    ///
    /// The shipped table is MyZone's:
    ///
    /// | Band | % of max | Points/min |
    /// |---|---|---|
    /// | 1 | 50–59 | 1 |
    /// | 2 | 60–69 | 2 |
    /// | 3 | 70–79 | 3 |
    /// | 4 | 80–89 | 4 |
    /// | 5 | 90+   | 4 |
    ///
    /// Bands 4 and 5 both pay 4 there — that is the MyZone table, not a
    /// mistake; MyZone's own reason is that time in red is a warning, not a
    /// goal. `ScoringVersion.v4` carries a different table on a different
    /// scale (decision 38). Below band one pays nothing, which is what the
    /// MET-minute path exists to correct on a session with no heart rate.
    public static func pointsPerMinute(
        atIntensityPercent percent: Double,
        constants: Constants = .default
    ) -> Double {
        let band = band(atIntensityPercent: percent, constants: constants)
        guard band > 0 else { return 0 }
        return constants.pointsPerMinuteByBand[band - 1]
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

    /// Total effort points for a session: each segment's minutes at the
    /// points its band pays. Fractional minutes pay their fraction; MyZone
    /// itself credits only whole minutes spent in a band, which this does
    /// not copy, because a reading every few seconds makes the finer sum
    /// the truer one.
    public static func mepTotal(
        segments: [HeartRateSegment],
        reference: HeartRateReference,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard reference.maximumHeartRate.isFinite, reference.maximumHeartRate > 0 else {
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
            let percent = try intensityPercent(
                beatsPerMinute: segment.beatsPerMinute,
                reference: reference,
                constants: constants
            )
            total += pointsPerMinute(atIntensityPercent: percent, constants: constants)
                * (segment.duration / 60)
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
        /// Total effort points. Zero on the kilocalorie path.
        public let mepTotal: Double
        /// MET-minutes. Zero on the heart-rate path, where kilocalories are
        /// not consulted.
        public let metMinutes: Double
        /// The scale the points were measured on; nil on the kilocalorie
        /// path, which has no bands.
        public let basis: IntensityBasis?

        public init(
            xp: Double,
            path: Path,
            mepTotal: Double,
            metMinutes: Double,
            basis: IntensityBasis? = nil
        ) {
            self.xp = xp
            self.path = path
            self.mepTotal = mepTotal
            self.metMinutes = metMinutes
            self.basis = basis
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
        reference: HeartRateReference,
        activeEnergyKilocalories: Double?,
        bodyMassKilograms: Double?,
        constants: Constants = .default
    ) throws -> SessionAward {
        try validate(constants)

        if !segments.isEmpty {
            let mep = try mepTotal(
                segments: segments,
                reference: reference,
                constants: constants
            )
            return SessionAward(
                xp: mep * constants.mepScale,
                path: .myZoneEffortPoints,
                mepTotal: mep,
                metMinutes: 0,
                basis: constants.intensityBasis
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
            metMinutes: metMinutes,
            basis: nil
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
    /// than to the XP afterwards. Decision 8's curve: the first
    /// `prayerDailyMinuteCap` minutes count in full, the next
    /// `prayerHalfRateMinutes` at half, nothing beyond that. With
    /// `prayerHalfRateMinutes` at its default of zero this is exactly the
    /// old flat cap, so v1 to v4 are unchanged.
    public static func prayerXP(
        mindfulMinutes: Double,
        constants: Constants = .default
    ) throws -> Double {
        try validate(constants)
        guard mindfulMinutes.isFinite, mindfulMinutes >= 0 else { throw Error.invalidDuration }

        let fullRate = min(mindfulMinutes, constants.prayerDailyMinuteCap)
        let halfRate = 0.5 * min(max(mindfulMinutes - constants.prayerDailyMinuteCap, 0), constants.prayerHalfRateMinutes)
        return (fullRate + halfRate) * constants.prayerXPPerMinute
    }

    // MARK: - Maximum heart rate

    /// The ceiling of both scales.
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
    /// The spec's rule, implemented as written: a median heart rate below
    /// the conditioning band is endurance, at or above is conditioning;
    /// walks and hikes are always endurance. The band, not a percentage, is
    /// the constant, so the split follows the band bounds when they move.
    ///
    /// Its known weakness is recorded here rather than quietly worked around.
    /// A median misclassifies intervals: forty minutes alternating between
    /// band 5 and a walking recovery has a median that can sit in band 2, and
    /// the session scores as endurance despite being the hardest conditioning
    /// work of the week. Whether to replace the median with time-above-band,
    /// or a spread measure, is an open decision — it is deliberately not made
    /// here.
    public static func classify(
        medianIntensityPercent: Double,
        activityKind: ActivityKind = .heartRateClassified,
        constants: Constants = .default
    ) throws -> Skill {
        try validate(constants)
        guard medianIntensityPercent.isFinite, medianIntensityPercent >= 0 else {
            throw Error.invalidHeartRate
        }
        guard activityKind == .heartRateClassified else { return .endurance }

        return band(atIntensityPercent: medianIntensityPercent, constants: constants)
            >= constants.conditioningFromBand
            ? .conditioning
            : .endurance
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
            constants.assumedRestingHeartRate,
            constants.ageFormulaConstant
        ].allSatisfy { $0.isFinite && $0 > 0 }

        let bounds = constants.bandLowerBoundsPercent
        let points = constants.pointsPerMinuteByBand
        let bandsAreWellFormed = bounds.count == Constants.bandCount
            && points.count == Constants.bandCount
            && bounds.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100 }
            && zip(bounds, bounds.dropFirst()).allSatisfy { $0 < $1 }
            && points.allSatisfy { $0.isFinite && $0 >= 0 }
            && zip(points, points.dropFirst()).allSatisfy { $0 <= $1 }
            && (1...Constants.bandCount).contains(constants.conditioningFromBand)

        guard positive,
              bandsAreWellFormed,
              constants.ascentSharePer100Metres.isFinite,
              constants.ascentSharePer100Metres >= 0,
              constants.ascentShareCap.isFinite,
              constants.ascentShareCap >= 0,
              constants.ascentShareCap <= 1,
              constants.prayerHalfRateMinutes.isFinite,
              constants.prayerHalfRateMinutes >= 0
        else {
            throw Error.invalidConstants
        }
    }
}
