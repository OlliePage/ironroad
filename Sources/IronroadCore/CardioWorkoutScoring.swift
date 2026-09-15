import Foundation

/// One heart-rate reading, already lifted out of HealthKit's vocabulary.
public struct HeartRateSample: Sendable, Equatable {
    public let at: Date
    public let beatsPerMinute: Double

    public init(at: Date, beatsPerMinute: Double) {
        self.at = at
        self.beatsPerMinute = beatsPerMinute
    }
}

/// What kind of recorded workout this was, in the app's own words. The
/// phone translates `HKWorkoutActivityType` into this in one table; nothing
/// in Core ever sees a HealthKit type.
///
/// Only the classification rule reads it today — walks and hikes are
/// endurance by definition, everything else is split on heart rate (spec,
/// *The fifteen skills*). The modality map that feeds muscle groups from
/// these same cases is `pr-cardio-attribution`, deliberately not built here.
public enum CardioActivity: String, Sendable, Codable, CaseIterable, Equatable {
    case walking
    case hiking
    case running
    case cycling
    case swimming
    case rowing
    case elliptical
    case stairClimbing
    case intervalTraining
    case crossTraining
    case mixedCardio
    case jumpRope
    case other

    public var activityKind: CardioXP.ActivityKind {
        switch self {
        case .walking, .hiking: .walkOrHike
        default: .heartRateClassified
        }
    }
}

/// A workout recorded in Health, reduced to exactly what the cardio maths
/// needs. Raw samples stay on the phone: this value is scored there and only
/// the finished `DerivedAwardRequest` leaves the device.
public struct RecordedCardioWorkout: Sendable, Equatable {
    /// The workout's own Health identifier, as a lowercase UUID string. The
    /// derived award's id is minted from it, so one recorded workout can
    /// only ever become one award however many times it is read.
    public let id: String
    public let activity: CardioActivity
    public let start: Date
    public let end: Date
    /// Every heart-rate sample the phone fetched *inside* `start...end`.
    /// The query predicate is the first gate against ambient heart rate;
    /// `CardioWorkoutScoring.segments(for:)` is the second, and drops any
    /// sample outside the interval regardless.
    public let heartRateSamples: [HeartRateSample]
    /// Active energy for the workout, when Health recorded it.
    public let activeEnergyKilocalories: Double?
    /// Recorded workout distance, read locally from Health. Never part of an XP request.
    public let distanceMetres: Double?

    public init(
        id: String,
        activity: CardioActivity,
        start: Date,
        end: Date,
        heartRateSamples: [HeartRateSample],
        activeEnergyKilocalories: Double?,
        distanceMetres: Double? = nil
    ) {
        self.id = id
        self.activity = activity
        self.start = start
        self.end = end
        self.heartRateSamples = heartRateSamples
        self.activeEnergyKilocalories = activeEnergyKilocalories
        self.distanceMetres = distanceMetres
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Turns one recorded workout into one derived award: samples to
/// time-in-band, the endurance/conditioning split, the XP under a scoring
/// version, and the wire request the phone submits. Pure, so the Watch's
/// live figure (`sh-watch-live-cardio`, decision 25) can use the same maths
/// later and the two can never disagree.
public enum CardioWorkoutScoring {

    /// Every calibrated or chosen number on the way from samples to an award.
    public struct Constants: Sendable, Equatable {
        /// A heart-rate sample stands for the time until the next sample in
        /// the workout, capped here. Apple Watch records every few seconds
        /// during a workout, so a gap wider than this is a hole in the record
        /// (the watch was off the wrist, the strap dropped out), and minutes
        /// nobody measured must not be paid at the last reading's band.
        /// **Assumption:** two minutes.
        public var maximumSampleCoverageSeconds: Double
        /// A recording shorter than this is a false start, not a session.
        /// **Assumption:** one minute.
        public var minimumDurationSeconds: Double
        /// The route's own cap, applied here so an award is never minted
        /// that the server would refuse.
        public var maximumXPPerAward: Double
        /// The bands' denominator is the highest heart rate *held*, not
        /// merely seen: a reading has to stand for at least this long,
        /// summed within one workout, before it can be the maximum. A single
        /// five-second spike from a slipped strap or a cadence lock must
        /// never set the ceiling every later session is measured against;
        /// one such spike put a whole year of efforts a band low.
        /// **Assumption:** thirty seconds.
        public var sustainedMaximumSeconds: Double

        public init(
            maximumSampleCoverageSeconds: Double = 120,
            minimumDurationSeconds: Double = 60,
            maximumXPPerAward: Double = DerivedAwardConstants.default.maximumXPPerAward,
            sustainedMaximumSeconds: Double = 30
        ) {
            self.maximumSampleCoverageSeconds = maximumSampleCoverageSeconds
            self.minimumDurationSeconds = minimumDurationSeconds
            self.maximumXPPerAward = maximumXPPerAward
            self.sustainedMaximumSeconds = sustainedMaximumSeconds
        }

        public static let `default` = Constants()
    }

    public enum Error: Swift.Error, Sendable, Equatable {
        /// Not a lowercase UUID, so the minted award id would fail the
        /// route's `\Aderived-<uuid>\z` check.
        case invalidWorkoutID
        /// Non-finite dates, or an end that is not after the start.
        case invalidInterval
        /// Shorter than `Constants.minimumDurationSeconds`.
        case tooShort
        case invalidConstants
    }

    /// The result of scoring, before it is shaped into a request.
    public struct Score: Sendable, Equatable {
        public let skill: Skill
        public let source: DerivedAwardSource
        public let award: CardioXP.SessionAward
        /// Duration-weighted median heart rate as a percentage of maximum,
        /// nil on the kilocalorie path.
        public let medianPercentOfMaximum: Double?
        /// Minutes of heart-rate coverage that actually scored.
        public let scoredMinutes: Double
        /// Where the scored minutes fell, band by band; nil on the
        /// kilocalorie path. This is what lets a person compare the app's
        /// reading of a session with the zones Fitness showed them.
        public let bandMinutes: BandMinutes?
    }

    /// Minutes of a session in each MyZone band, plus the minutes below
    /// band one that earned nothing.
    public struct BandMinutes: Sendable, Equatable, Codable {
        public let belowBands: Double
        public let band1: Double
        public let band2: Double
        public let band3: Double
        public let band4: Double
        public let band5: Double

        public init(
            belowBands: Double, band1: Double, band2: Double,
            band3: Double, band4: Double, band5: Double
        ) {
            self.belowBands = belowBands
            self.band1 = band1
            self.band2 = band2
            self.band3 = band3
            self.band4 = band4
            self.band5 = band5
        }

        public var total: Double { belowBands + band1 + band2 + band3 + band4 + band5 }
    }

    /// A lowercase UUID: the shape `DerivedAwardConstants.awardIDPattern`
    /// requires after its prefix, anchored to the whole string for the same
    /// reason that pattern is.
    public static let workoutIDPattern =
        #"\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#

    public static func isValidWorkoutID(_ id: String) -> Bool {
        guard let match = id.range(of: workoutIDPattern, options: .regularExpression) else {
            return false
        }
        return match == id.startIndex..<id.endIndex
    }

    /// The award id for a workout: the route's prefix and the workout's own
    /// UUID. Stable across every read of the same workout, which is what
    /// makes a retried or re-read submission a `duplicate` rather than a
    /// second session.
    public static func awardID(for workout: RecordedCardioWorkout) -> String {
        DerivedAwardConstants.awardIDPrefix + workout.id
    }

    /// Which registered source carries an award for this skill.
    public static func source(for skill: Skill) -> DerivedAwardSource? {
        switch skill {
        case .endurance: DerivedAwardSources.source(id: "healthkit.workout.endurance")
        case .conditioning: DerivedAwardSources.source(id: "healthkit.workout.conditioning")
        default: nil
        }
    }

    // MARK: - Samples to segments

    /// Discrete samples become stretches of time at a heart rate: each sample
    /// covers the time until the next one, the last runs to the workout's
    /// end, and every stretch is capped at
    /// `Constants.maximumSampleCoverageSeconds`. Samples outside the
    /// workout's interval are dropped here even though the phone's query
    /// never asks for them — ambient heart rate never scores, and one
    /// predicate is not a strong enough guarantee for a rule that could
    /// otherwise pay a day of ordinary life (decision 16's arithmetic).
    public static func segments(
        for workout: RecordedCardioWorkout,
        constants: Constants = .default
    ) -> [CardioXP.HeartRateSegment] {
        let inside = workout.heartRateSamples
            .filter {
                $0.at >= workout.start && $0.at <= workout.end
                    && $0.beatsPerMinute.isFinite && $0.beatsPerMinute > 0
            }
            .sorted { $0.at < $1.at }
        var segments: [CardioXP.HeartRateSegment] = []
        segments.reserveCapacity(inside.count)
        for (index, sample) in inside.enumerated() {
            let next = index + 1 < inside.count ? inside[index + 1].at : workout.end
            let coverage = min(
                max(0, next.timeIntervalSince(sample.at)),
                constants.maximumSampleCoverageSeconds
            )
            guard coverage > 0 else { continue }
            segments.append(CardioXP.HeartRateSegment(
                beatsPerMinute: sample.beatsPerMinute,
                duration: coverage
            ))
        }
        return segments
    }

    /// The spec's "median HR", weighted by how long each reading stood: with
    /// evenly spaced samples this is the plain median, and with uneven
    /// spacing it stops a burst of readings from outvoting a long stretch.
    public static func medianPercentOfMaximum(
        segments: [CardioXP.HeartRateSegment],
        maximumHeartRate: Double
    ) -> Double? {
        guard maximumHeartRate.isFinite, maximumHeartRate > 0 else { return nil }
        let ordered = segments
            .filter { $0.duration > 0 && $0.duration.isFinite }
            .sorted { $0.beatsPerMinute < $1.beatsPerMinute }
        let total = ordered.reduce(0) { $0 + $1.duration }
        guard total > 0 else { return nil }
        var cumulative = 0.0
        for segment in ordered {
            cumulative += segment.duration
            if cumulative >= total / 2 {
                return segment.beatsPerMinute / maximumHeartRate * 100
            }
        }
        return ordered.last.map { $0.beatsPerMinute / maximumHeartRate * 100 }
    }

    // MARK: - Maximum heart rate and the band breakdown

    /// The highest heart rate held for at least `minimumSeconds` of
    /// coverage: walk the segments from the fastest down, accumulating
    /// coverage, and answer the rate at which the accumulated coverage
    /// first reaches the threshold. A lone spike never qualifies; a peak
    /// genuinely held for half a minute does.
    ///
    /// The spec's "highest observed value in HealthKit over the trailing
    /// 12 months", made robust: the phone takes this per recorded workout
    /// over the year and keeps the largest, so an ambient reading or a
    /// sensor spike outside or inside a session cannot become the ceiling.
    public static func sustainedMaximumHeartRate(
        segments: [CardioXP.HeartRateSegment],
        minimumSeconds: Double = Constants.default.sustainedMaximumSeconds
    ) -> Double? {
        guard minimumSeconds.isFinite, minimumSeconds > 0 else { return nil }
        let ordered = segments
            .filter {
                $0.duration.isFinite && $0.duration > 0
                    && $0.beatsPerMinute.isFinite && $0.beatsPerMinute > 0
            }
            .sorted { $0.beatsPerMinute > $1.beatsPerMinute }
        var covered = 0.0
        for segment in ordered {
            covered += segment.duration
            if covered >= minimumSeconds { return segment.beatsPerMinute }
        }
        return nil
    }

    /// Minutes in each band, using the same thresholds as
    /// `CardioXP.pointsPerMinute` (bands four and five are told apart here
    /// even though they pay the same).
    public static func bandMinutes(
        segments: [CardioXP.HeartRateSegment],
        maximumHeartRate: Double
    ) -> BandMinutes? {
        guard maximumHeartRate.isFinite, maximumHeartRate > 0 else { return nil }
        var minutes = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        for segment in segments where segment.duration.isFinite && segment.duration > 0 {
            let percent = segment.beatsPerMinute / maximumHeartRate * 100
            let band: Int
            switch percent {
            case ..<50: band = 0
            case ..<60: band = 1
            case ..<70: band = 2
            case ..<80: band = 3
            case ..<90: band = 4
            default: band = 5
            }
            minutes[band] += segment.duration / 60
        }
        return BandMinutes(
            belowBands: minutes[0], band1: minutes[1], band2: minutes[2],
            band3: minutes[3], band4: minutes[4], band5: minutes[5]
        )
    }

    // MARK: - Scoring

    /// Score one recorded workout under a scoring version.
    ///
    /// Heart rate present: MyZone points over the bounded segments, at the
    /// version's `mepScale` (50 under v2, decision 28), split into endurance
    /// or conditioning on the duration-weighted median (walks and hikes are
    /// always endurance). No heart rate at all: the kilocalorie fallback,
    /// which needs body mass, and lands in endurance — **assumption**: with
    /// no heart-rate record there is nothing to show a session was high
    /// intensity, so it is not called conditioning on kilocalories alone.
    /// Neither: `CardioXP.Error.noEvidence`, so the phone can keep the
    /// workout waiting for a late-arriving heart-rate series rather than
    /// awarding a guess.
    public static func score(
        _ workout: RecordedCardioWorkout,
        bodyMassKilograms: Double?,
        maximumHeartRate: Double,
        version: ScoringVersion = .current,
        constants: Constants = .default
    ) throws -> Score {
        try validate(constants)
        guard isValidWorkoutID(workout.id) else { throw Error.invalidWorkoutID }
        guard workout.start.timeIntervalSince1970.isFinite,
              workout.end.timeIntervalSince1970.isFinite,
              workout.end > workout.start
        else { throw Error.invalidInterval }
        guard workout.duration >= constants.minimumDurationSeconds else {
            throw Error.tooShort
        }

        let segments = segments(for: workout, constants: constants)
        let award = try CardioXP.sessionXP(
            heartRate: segments,
            maximumHeartRate: maximumHeartRate,
            activeEnergyKilocalories: workout.activeEnergyKilocalories,
            bodyMassKilograms: bodyMassKilograms,
            constants: version.cardio
        )

        let median: Double?
        let bands: BandMinutes?
        let skill: Skill
        switch award.path {
        case .myZoneEffortPoints:
            median = medianPercentOfMaximum(segments: segments, maximumHeartRate: maximumHeartRate)
            bands = bandMinutes(segments: segments, maximumHeartRate: maximumHeartRate)
            skill = try CardioXP.classify(
                medianPercentOfMaximum: median ?? 0,
                activityKind: workout.activity.activityKind,
                constants: version.cardio
            )
        case .metMinutes:
            median = nil
            bands = nil
            skill = .endurance
        }

        guard let source = source(for: skill) else {
            // Unreachable: `classify` only ever answers the two cardio
            // skills, both registered. Kept as a throw rather than a trap.
            throw Error.invalidConstants
        }

        let clamped = CardioXP.SessionAward(
            xp: min(award.xp, constants.maximumXPPerAward),
            path: award.path,
            mepTotal: award.mepTotal,
            metMinutes: award.metMinutes
        )
        return Score(
            skill: skill,
            source: source,
            award: clamped,
            medianPercentOfMaximum: median,
            scoredMinutes: segments.reduce(0) { $0 + $1.duration } / 60,
            bandMinutes: bands
        )
    }

    /// The request the phone submits: one award per workout, its XP rounded
    /// to a hundredth so the encoded body is stable, `occurredAt` the
    /// workout's end (the session is complete at that instant, and it is
    /// what the Adventure Log orders on), stamped with the version that
    /// scored it.
    public static func award(
        for workout: RecordedCardioWorkout,
        bodyMassKilograms: Double?,
        maximumHeartRate: Double,
        version: ScoringVersion = .current,
        constants: Constants = .default
    ) throws -> DerivedAwardRequest {
        let score = try score(
            workout,
            bodyMassKilograms: bodyMassKilograms,
            maximumHeartRate: maximumHeartRate,
            version: version,
            constants: constants
        )
        return DerivedAwardRequest(
            awardID: awardID(for: workout),
            source: score.source.id,
            skill: score.skill,
            xp: (score.award.xp * 100).rounded() / 100,
            occurredAt: workout.end,
            formulaVersion: version.id
        )
    }

    private static func validate(_ constants: Constants) throws {
        guard constants.maximumSampleCoverageSeconds.isFinite,
              constants.maximumSampleCoverageSeconds > 0,
              constants.minimumDurationSeconds.isFinite,
              constants.minimumDurationSeconds >= 0,
              constants.maximumXPPerAward.isFinite,
              constants.maximumXPPerAward > 0,
              constants.sustainedMaximumSeconds.isFinite,
              constants.sustainedMaximumSeconds > 0
        else { throw Error.invalidConstants }
    }
}
