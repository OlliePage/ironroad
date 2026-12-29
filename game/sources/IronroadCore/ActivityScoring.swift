import Foundation

/// The kind of activity, whichever app recorded it. Hevy templates and
/// HealthKit activity types both map into this one vocabulary at their own
/// boundary; an activity neither maps is reported by that adapter as not
/// scored, so the scorer only ever sees types it has rules for.
public enum ActivityType: String, Sendable, Codable, CaseIterable {
    case rowing, running, walking, hiking, swimming, cycling
    case elliptical, stairClimbing, intervals, crossTraining, mixedCardio, jumpRope
    case tennis, badminton, golf
    case pilates, yoga
    /// Held stretches, recorded here. What other apps call flexibility is not sent.
    case stretching

    /// Paid by its minutes and by the day (decision 8), whatever else was measured.
    public var isFlexibility: Bool { self == .yoga || self == .pilates || self == .stretching }
}

/// Which app supplied the evidence. Recorded for receipts and linking only:
/// decision D1 forbids the source from changing a score.
public enum ActivitySource: String, Sendable, Codable, CaseIterable {
    case hevy, health
}

/// Everything one recorded activity supplies, whichever app it came from.
/// Missing (`nil`) and zero are different: zero active time is invalid,
/// while no active time only rules out the performance methods.
public struct ActivityEvidence: Sendable, Equatable {
    public var activity: ActivityType
    public var source: ActivitySource
    public var activeSeconds: Double?
    public var elapsedSeconds: Double?
    public var distanceMetres: Double?
    public var averageWatts: Double?
    public var heartRateSegments: [CardioXP.HeartRateSegment]?
    public var heartRateReference: CardioXP.HeartRateReference?
    /// Stage 3: the heart-rate path's own figure, attested by the phone
    /// because the samples that produced it never leave it (decision 16).
    /// Bounded against the top band for the session's duration; never
    /// combined with, or allowed to outrank, a performance method.
    public var attestedHeartRateBaseXP: Double?
    /// Flexibility minutes already credited on this local day, so a second
    /// session continues decision 8's daily curve instead of restarting it.
    public var flexibilityMinutesEarlierToday: Double
    /// The time set before START, whatever it came to. Nil with none, with a
    /// distance set in its place, and from an app that does not say.
    public var plannedSeconds: Double?

    public init(
        activity: ActivityType,
        source: ActivitySource,
        activeSeconds: Double? = nil,
        elapsedSeconds: Double? = nil,
        distanceMetres: Double? = nil,
        averageWatts: Double? = nil,
        heartRateSegments: [CardioXP.HeartRateSegment]? = nil,
        heartRateReference: CardioXP.HeartRateReference? = nil,
        attestedHeartRateBaseXP: Double? = nil,
        flexibilityMinutesEarlierToday: Double = 0,
        plannedSeconds: Double? = nil
    ) {
        self.plannedSeconds = plannedSeconds
        self.activity = activity
        self.source = source
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.heartRateSegments = heartRateSegments
        self.heartRateReference = heartRateReference
        self.attestedHeartRateBaseXP = attestedHeartRateBaseXP
        self.flexibilityMinutesEarlierToday = flexibilityMinutesEarlierToday
    }
}

public enum ActivityScoreMethod: String, Sendable, Codable, CaseIterable {
    case performanceDistance
    case performancePower
    case heartRateFallback
    case durationEstimate
    case flexibilityMinutes
    case insufficientEvidence
    case invalid
}

/// One activity's base XP (before the level multiplier and every other
/// session modifier) and where it goes.
public struct ActivityScore: Sendable, Equatable {
    public let method: ActivityScoreMethod
    public let baseXP: Double
    public let skillShares: [Skill: Double]
    public let explanation: ActivityScoreCopy
    /// Speed ÷ reference speed after the floor and cap, on the distance path.
    public let speedFactor: Double?

    static func unscored(_ method: ActivityScoreMethod, _ explanation: ActivityScoreCopy) -> ActivityScore {
        ActivityScore(method: method, baseXP: 0, skillShares: [:], explanation: explanation, speedFactor: nil)
    }
}

/// The rules and scorer for recorded activities (the 22 September 2026
/// decisions, signed off in `tools/qa/calibration/activity-scoring/report.md`).
public enum ActivityScoring {

    /// The distance an adapter may offer the scorer. Decision D1 prices a ride
    /// at 25 km/h outdoors or 150 W indoors, so an indoor bike's own distance is
    /// not a performance measure: the ride scores from power, then heart rate,
    /// then time. A treadmill, a pool and a rower keep theirs, because D1 gives
    /// them one reference pace wherever they are.
    public static func scoredDistance(_ metres: Double?, activity: ActivityType?, isIndoor: Bool) -> Double? {
        activity == .cycling && isIndoor ? nil : metres
    }

    public enum Error: Swift.Error, Sendable, Equatable {
        /// A caller asked a pre-v6 version to score an activity; the version
        /// choice is the caller's bug, not a property of the evidence.
        case versionHasNoActivityRules(versionID: Int)
    }

    /// Scores one activity. An unscoreable record is data, returned as
    /// `.invalid` or `.insufficientEvidence` with its reason, never thrown.
    /// Order: validate; flexibility for yoga, Pilates and stretching; then distance,
    /// power, heart rate, duration estimate. The first that applies is the
    /// only one used (decision D1: never combined, never `max`).
    public static func score(_ evidence: ActivityEvidence, version: ScoringVersion) throws -> ActivityScore {
        guard let rules = version.activity else {
            throw Error.versionHasNoActivityRules(versionID: version.id)
        }
        if let reason = invalidityReason(for: evidence, rules: rules) {
            return .unscored(.invalid, reason)
        }
        if evidence.activity.isFlexibility {
            return scoreFlexibility(evidence, rules: rules)
        }
        // Every non-flexibility ActivityType has an entry; ScoringVersionV6Tests pins it.
        guard let entry = rules.registry[evidence.activity] else {
            return .unscored(.insufficientEvidence, .noEvidenceRecorded)
        }
        let cardio = version.cardio

        // A zero reading counts as not recorded (fix round 1, ruling 1): the
        // guard below requires `distance > 0`, so a zero falls through to
        // the next method rather than being scored as a stationary session.
        if let referenceSpeed = entry.referenceSpeedMetresPerSecond,
           let distance = evidence.distanceMetres, distance > 0,
           let active = evidence.activeSeconds,
           let rate = entry.referenceMinuteXP(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let rawFactor = distance / active / referenceSpeed
            guard rawFactor.isFinite, rawFactor <= rules.implausibleSpeedFactor else {
                return .unscored(.invalid, .implausiblePace)
            }
            let factor = clamp(rawFactor, rules.speedFactorFloor, rules.speedFactorCap)
            let baseXP = rate * (distance / referenceSpeed / 60) * factor
            guard baseXP.isFinite else {
                return .unscored(.invalid, .invalidMeasurement)
            }
            return ActivityScore(
                method: .performanceDistance, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: active, planned: evidence.plannedSeconds, rules: rules),
                explanation: .scoredFromDistance, speedFactor: factor
            )
        }

        // Power grows with roughly the cube of speed on an erg or a bike, so
        // the cube root turns a power ratio into the pace path's speed factor.
        // A zero reading counts as not recorded (fix round 1, ruling 1): the
        // guard below requires `watts > 0`.
        if let referenceWatts = entry.referenceWatts,
           let watts = evidence.averageWatts, watts > 0,
           let active = evidence.activeSeconds,
           let rate = entry.referenceMinuteXPForPower(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let rawFactor = pow(watts / referenceWatts, 1.0 / 3.0)
            guard rawFactor.isFinite, rawFactor <= rules.implausibleSpeedFactor else {
                return .unscored(.invalid, .implausiblePace)
            }
            let factor = clamp(rawFactor, rules.speedFactorFloor, rules.speedFactorCap)
            let baseXP = rate * (active / 60) * factor * factor
            guard baseXP.isFinite else {
                return .unscored(.invalid, .invalidMeasurement)
            }
            return ActivityScore(
                method: .performancePower, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: active, planned: evidence.plannedSeconds, rules: rules),
                explanation: .scoredFromPower, speedFactor: nil
            )
        }

        // Heart-rate data is validated only here (fix round 1, ruling 2): an
        // unusable reference, an unusable segment, or a thrown `mepTotal`
        // (e.g. resting at or above maximum) all mean "ignore heart rate",
        // not "invalid record" — the whole condition simply fails to bind
        // and falls through to the duration estimate below.
        if let segments = evidence.heartRateSegments, !segments.isEmpty,
           let reference = evidence.heartRateReference,
           heartRateReferenceIsUsable(reference),
           segments.allSatisfy(heartRateSegmentIsUsable),
           let points = try? CardioXP.mepTotal(segments: segments, reference: reference, constants: cardio) {
            let baseXP = points * cardio.mepScale
            guard baseXP.isFinite else {
                return .unscored(.invalid, .invalidMeasurement)
            }
            // Fix round 1, ruling 5: the conditioning/endurance split uses
            // the evidence's own active time when it has one, since that is
            // the true scored duration; the segments' summed duration is
            // only a stand-in for a session with no active-time reading.
            let seconds = evidence.activeSeconds ?? segments.reduce(0) { $0 + $1.duration }
            return ActivityScore(
                method: .heartRateFallback, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: seconds, planned: evidence.plannedSeconds, rules: rules),
                explanation: .scoredFromHeartRate, speedFactor: nil
            )
        }

        // Heart-rate samples stay on the phone (decision 16), so a Health
        // summary carries the heart-rate path's figure, never the series.
        // It is bounded by the top band held for the whole session.
        if let attested = evidence.attestedHeartRateBaseXP {
            guard let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds, seconds > 0 else {
                return .unscored(.invalid, .heartRateUnscoreable)
            }
            // Review finding 14 (PR #187, 28 Sep 2026): bounded by the
            // session's whole elapsed span, not active time. The phone's own
            // heart-rate figure is computed from segments across start to
            // end (decision 16), pauses included, while `activeSeconds`
            // (`HKWorkout.duration`) excludes them — a hard session with
            // real rest breaks can legitimately attest more than the
            // active-time bound allows, and was refused outright (0 XP)
            // even though the phone recorded and displayed real XP for it.
            let boundSeconds = evidence.elapsedSeconds ?? seconds
            guard attested <= (cardio.pointsPerMinuteByBand.max() ?? 0) * cardio.mepScale * boundSeconds / 60 else {
                return .unscored(.invalid, .heartRateUnscoreable)
            }
            return ActivityScore(
                method: .heartRateFallback, baseXP: attested,
                skillShares: shares(attested, entry: entry, activeSeconds: seconds, planned: evidence.plannedSeconds, rules: rules),
                explanation: .scoredFromHeartRate, speedFactor: nil
            )
        }

        // Compendium intensities already average an activity's normal
        // pauses, so elapsed time counts whole (Ollie, 22 September 2026).
        if let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds,
           let perMinute = Entry.minuteXP(met: entry.met, cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let baseXP = perMinute * (seconds / 60) * rules.durationEstimateDiscount
            guard baseXP.isFinite else {
                return .unscored(.invalid, .invalidMeasurement)
            }
            return ActivityScore(
                method: .durationEstimate, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: seconds, planned: evidence.plannedSeconds, rules: rules),
                explanation: .estimatedFromDuration, speedFactor: nil
            )
        }

        return .unscored(.insufficientEvidence, .noEvidenceRecorded)
    }

    // MARK: - Validation

    private static func invalidityReason(for evidence: ActivityEvidence, rules: Rules) -> ActivityScoreCopy? {
        let measurements = [
            evidence.activeSeconds, evidence.elapsedSeconds, evidence.distanceMetres,
            evidence.averageWatts, evidence.attestedHeartRateBaseXP, evidence.flexibilityMinutesEarlierToday,
        ]
        if measurements.contains(where: { $0.map { !$0.isFinite || $0 < 0 } ?? false }) {
            return .invalidMeasurement
        }
        // Fix round 1, ruling 6: no active time at all, recorded as an
        // elapsed time of exactly zero, is just as unscoreable as an
        // explicit zero active time.
        if evidence.activeSeconds == 0 || (evidence.activeSeconds == nil && evidence.elapsedSeconds == 0) {
            return .zeroActiveTime
        }
        // Fix round 1, ruling 4: distance recorded without an active time
        // only matters for an activity the registry actually paces by
        // distance — golf's yardage, or a yoga/Pilates session, is not a
        // missing performance measurement.
        if let distance = evidence.distanceMetres, distance > 0, evidence.activeSeconds == nil,
           rules.registry[evidence.activity]?.referenceSpeedMetresPerSecond != nil {
            return .distanceWithoutActiveTime
        }
        if let active = evidence.activeSeconds, let elapsed = evidence.elapsedSeconds, active > elapsed {
            return .activeLongerThanElapsed
        }
        return nil
    }

    /// Fix round 1, ruling 2: a heart-rate reference is usable only with a
    /// positive, finite maximum and a resting rate (when given at all) that
    /// is finite and non-negative. A resting rate at or above the maximum is
    /// still let through here — `CardioXP.mepTotal` is the one place that
    /// throws for that, and the caller treats the throw the same as an
    /// unusable reference: ignore heart rate, fall through.
    private static func heartRateReferenceIsUsable(_ reference: CardioXP.HeartRateReference) -> Bool {
        guard reference.maximumHeartRate.isFinite, reference.maximumHeartRate > 0 else { return false }
        if let resting = reference.restingHeartRate, !resting.isFinite || resting < 0 { return false }
        return true
    }

    /// Fix round 1, ruling 2: a segment is usable only with a finite,
    /// non-negative heart rate and duration.
    private static func heartRateSegmentIsUsable(_ segment: CardioXP.HeartRateSegment) -> Bool {
        segment.beatsPerMinute.isFinite && segment.beatsPerMinute >= 0
            && segment.duration.isFinite && segment.duration >= 0
    }

    // MARK: - Flexibility

    /// Decision 8's daily curve at the Flexibility rate: the day's first 60
    /// minutes in full, the next 30 at half, nothing after. A session is
    /// credited the curve's growth from the minutes already credited today.
    private static func scoreFlexibility(_ evidence: ActivityEvidence, rules: Rules) -> ActivityScore {
        guard let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds else {
            return .unscored(.insufficientEvidence, .noDurationRecorded)
        }
        func credited(_ minutes: Double) -> Double {
            min(minutes, rules.flexibilityFullMinutesPerDay)
                + 0.5 * min(max(minutes - rules.flexibilityFullMinutesPerDay, 0), rules.flexibilityHalfMinutesPerDay)
        }
        let before = evidence.flexibilityMinutesEarlierToday
        let baseXP = (credited(before + seconds / 60) - credited(before)) * rules.flexibilityXPPerMinute
        guard baseXP.isFinite else {
            return .unscored(.invalid, .invalidMeasurement)
        }
        let skillShares: [Skill: Double] = evidence.activity == .pilates
            ? [.core: baseXP * rules.pilatesCoreShare, .flexibility: baseXP * (1 - rules.pilatesCoreShare)]
            : [.flexibility: baseXP]
        return ActivityScore(
            method: .flexibilityMinutes, baseXP: baseXP, skillShares: skillShares,
            explanation: .scoredFromFlexibilityMinutes, speedFactor: nil
        )
    }

    // MARK: - Skill split

    /// Decision D3's cardio skill takes all of the base XP; decision 17's
    /// muscles, and running's other cardio skill, take `muscleShare` each,
    /// or the same total by weight.
    private static func shares(_ baseXP: Double, entry: Entry, activeSeconds: Double, planned: Double?, rules: Rules) -> [Skill: Double] {
        // Finished a little after the time that was set, it is still the workout that was set.
        // The XP goes by what was really done.
        let length = planned.map { activeSeconds > $0 && activeSeconds <= $0 + rules.lateFinishSeconds ? $0 : activeSeconds } ?? activeSeconds
        let chosen: Skill = switch entry.skillRule {
        case .alwaysEndurance: .endurance
        case .alwaysConditioning: .conditioning
        case .durationDependent: length <= rules.conditioningMaxContinuousSeconds ? .conditioning : .endurance
        }
        var result: [Skill: Double] = [chosen: baseXP]
        if entry.creditsOppositeCardioSkill {
            result[chosen == .endurance ? .conditioning : .endurance, default: 0] += baseXP * rules.muscleShare
        }
        for (muscle, share) in entry.muscleShares(each: rules.muscleShare) {
            result[muscle, default: 0] += baseXP * share
        }
        return result
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }
}
