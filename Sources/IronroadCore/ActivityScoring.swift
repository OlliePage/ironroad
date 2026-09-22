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
    /// Flexibility minutes already credited on this local day, so a second
    /// session continues decision 8's daily curve instead of restarting it.
    public var flexibilityMinutesEarlierToday: Double

    public init(
        activity: ActivityType,
        source: ActivitySource,
        activeSeconds: Double? = nil,
        elapsedSeconds: Double? = nil,
        distanceMetres: Double? = nil,
        averageWatts: Double? = nil,
        heartRateSegments: [CardioXP.HeartRateSegment]? = nil,
        heartRateReference: CardioXP.HeartRateReference? = nil,
        flexibilityMinutesEarlierToday: Double = 0
    ) {
        self.activity = activity
        self.source = source
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
        self.heartRateSegments = heartRateSegments
        self.heartRateReference = heartRateReference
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
/// decisions, signed off in `qa/calibration/activity-scoring/report.md`).
public enum ActivityScoring {

    public enum Error: Swift.Error, Sendable, Equatable {
        /// A caller asked a pre-v6 version to score an activity; the version
        /// choice is the caller's bug, not a property of the evidence.
        case versionHasNoActivityRules(versionID: Int)
    }

    /// Scores one activity. An unscoreable record is data, returned as
    /// `.invalid` or `.insufficientEvidence` with its reason, never thrown.
    /// Order: validate; flexibility for yoga and Pilates; then distance,
    /// power, heart rate, duration estimate. The first that applies is the
    /// only one used (decision D1: never combined, never `max`).
    public static func score(_ evidence: ActivityEvidence, version: ScoringVersion) throws -> ActivityScore {
        guard let rules = version.activity else {
            throw Error.versionHasNoActivityRules(versionID: version.id)
        }
        if let reason = invalidityReason(for: evidence) {
            return .unscored(.invalid, reason)
        }
        if evidence.activity == .yoga || evidence.activity == .pilates {
            return scoreFlexibility(evidence, rules: rules)
        }
        // Every non-flexibility ActivityType has an entry; ScoringVersionV6Tests pins it.
        guard let entry = rules.registry[evidence.activity] else {
            return .unscored(.insufficientEvidence, .noEvidenceRecorded)
        }
        let cardio = version.cardio

        if let referenceSpeed = entry.referenceSpeedMetresPerSecond,
           let distance = evidence.distanceMetres,
           let active = evidence.activeSeconds,
           let rate = entry.referenceMinuteXP(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let factor = clamp(distance / active / referenceSpeed, rules.speedFactorFloor, rules.speedFactorCap)
            let baseXP = rate * (distance / referenceSpeed / 60) * factor
            return ActivityScore(
                method: .performanceDistance, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: active, rules: rules),
                explanation: .scoredFromDistance, speedFactor: factor
            )
        }

        // Power grows with roughly the cube of speed on an erg or a bike, so
        // the cube root turns a power ratio into the pace path's speed factor.
        if let referenceWatts = entry.referenceWatts,
           let watts = evidence.averageWatts,
           let active = evidence.activeSeconds,
           let rate = entry.referenceMinuteXPForPower(cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let factor = clamp(pow(watts / referenceWatts, 1.0 / 3.0), rules.speedFactorFloor, rules.speedFactorCap)
            let baseXP = rate * (active / 60) * factor * factor
            return ActivityScore(
                method: .performancePower, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: active, rules: rules),
                explanation: .scoredFromPower, speedFactor: nil
            )
        }

        if let segments = evidence.heartRateSegments, !segments.isEmpty,
           let reference = evidence.heartRateReference {
            guard let points = try? CardioXP.mepTotal(segments: segments, reference: reference, constants: cardio) else {
                return .unscored(.invalid, .heartRateUnscoreable)
            }
            let baseXP = points * cardio.mepScale
            let seconds = segments.reduce(0) { $0 + $1.duration }
            return ActivityScore(
                method: .heartRateFallback, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: seconds, rules: rules),
                explanation: .scoredFromHeartRate, speedFactor: nil
            )
        }

        // Compendium intensities already average an activity's normal
        // pauses, so elapsed time counts whole (Ollie, 22 September 2026).
        if let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds,
           let perMinute = Entry.minuteXP(met: entry.met, cardio: cardio, assumedMaximalMET: rules.assumedMaximalMET) {
            let baseXP = perMinute * (seconds / 60) * rules.durationEstimateDiscount
            return ActivityScore(
                method: .durationEstimate, baseXP: baseXP,
                skillShares: shares(baseXP, entry: entry, activeSeconds: seconds, rules: rules),
                explanation: .estimatedFromDuration, speedFactor: nil
            )
        }

        return .unscored(.insufficientEvidence, .noEvidenceRecorded)
    }

    // MARK: - Validation

    private static func invalidityReason(for evidence: ActivityEvidence) -> ActivityScoreCopy? {
        let measurements = [
            evidence.activeSeconds, evidence.elapsedSeconds, evidence.distanceMetres,
            evidence.averageWatts, evidence.flexibilityMinutesEarlierToday,
        ]
        if measurements.contains(where: { $0.map { !$0.isFinite || $0 < 0 } ?? false }) {
            return .invalidMeasurement
        }
        if let reference = evidence.heartRateReference {
            if !reference.maximumHeartRate.isFinite || reference.maximumHeartRate <= 0 {
                return .invalidHeartRateReference
            }
            if let resting = reference.restingHeartRate, !resting.isFinite || resting < 0 {
                return .invalidHeartRateReference
            }
        }
        if let segments = evidence.heartRateSegments,
           segments.contains(where: {
               !$0.beatsPerMinute.isFinite || $0.beatsPerMinute < 0 || !$0.duration.isFinite || $0.duration < 0
           }) {
            return .invalidMeasurement
        }
        if evidence.activeSeconds == 0 {
            return .zeroActiveTime
        }
        if let distance = evidence.distanceMetres, distance > 0, evidence.activeSeconds == nil {
            return .distanceWithoutActiveTime
        }
        if let active = evidence.activeSeconds, let elapsed = evidence.elapsedSeconds, active > elapsed {
            return .activeLongerThanElapsed
        }
        return nil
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
    /// muscles, and running's other cardio skill, take `muscleShare` each.
    private static func shares(_ baseXP: Double, entry: Entry, activeSeconds: Double, rules: Rules) -> [Skill: Double] {
        let chosen: Skill = switch entry.skillRule {
        case .alwaysEndurance: .endurance
        case .alwaysConditioning: .conditioning
        case .durationDependent: activeSeconds <= rules.conditioningMaxContinuousSeconds ? .conditioning : .endurance
        }
        var result: [Skill: Double] = [chosen: baseXP]
        if entry.creditsOppositeCardioSkill {
            result[chosen == .endurance ? .conditioning : .endurance, default: 0] += baseXP * rules.muscleShare
        }
        for muscle in entry.muscles {
            result[muscle, default: 0] += baseXP * rules.muscleShare
        }
        return result
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }
}
