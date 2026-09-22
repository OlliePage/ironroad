import Foundation
import IronroadCore

extension ActivityCandidate {

    /// Score one activity. Never throws: an unscoreable record is data
    /// (`.invalid`, `.unsupported`, `.insufficientEvidence`), not a
    /// programmer error, so the caller reads the reason from
    /// `Result.explanation` rather than catching it.
    ///
    /// Rule order, exactly as the contract states it: validate, then
    /// performance (distance, then power), then heart-rate fallback, then
    /// duration estimate, then insufficient evidence — except `.unknown`
    /// activities and `.yoga`/`.pilates`, which take their own path before
    /// the registry is ever consulted.
    public static func score(_ evidence: Evidence, constants: Constants) -> Result {
        if let reason = invalidityReason(for: evidence) {
            return Result(method: .invalid, baseXP: 0, skillShares: [:], explanation: reason, speedFactor: nil)
        }

        if case .unknown(let raw) = evidence.activity {
            return Result(
                method: .unsupported, baseXP: 0, skillShares: [:],
                explanation: "\"\(raw)\" is not a recognised activity type and is not scored.",
                speedFactor: nil
            )
        }

        if evidence.activity == .yoga || evidence.activity == .pilates {
            return scoreFlexibility(evidence, constants: constants)
        }

        guard let entry = constants.registry[evidence.activity] else {
            return Result(
                method: .unsupported, baseXP: 0, skillShares: [:],
                explanation: "No registry entry for \(evidence.activity).", speedFactor: nil
            )
        }

        if let vRef = entry.referenceSpeedMetresPerSecond,
           let distance = evidence.distanceMetres,
           let active = evidence.activeSeconds, active > 0 {
            return scoreDistance(distance: distance, activeSeconds: active, vRef: vRef, entry: entry, constants: constants)
        }

        if let wRef = entry.referenceWatts,
           let watts = evidence.averageWatts,
           let active = evidence.activeSeconds, active > 0 {
            return scorePower(watts: watts, activeSeconds: active, wRef: wRef, entry: entry, constants: constants)
        }

        if let segments = evidence.heartRateSegments, !segments.isEmpty,
           let reference = evidence.heartRateReference {
            return scoreHeartRateFallback(segments: segments, reference: reference, entry: entry, constants: constants)
        }

        if let seconds = durationEstimateSeconds(evidence: evidence, entry: entry) {
            return scoreDurationEstimate(activeSeconds: seconds, met: entry.met, entry: entry, constants: constants)
        }

        return Result(
            method: .insufficientEvidence, baseXP: 0, skillShares: [:],
            explanation: "No distance, power, heart rate or duration was recorded.", speedFactor: nil
        )
    }

    // MARK: - Validation (rule 1)

    private static func invalidityReason(for evidence: Evidence) -> String? {
        let scalars: [Double?] = [evidence.activeSeconds, evidence.elapsedSeconds, evidence.distanceMetres, evidence.averageWatts]
        if scalars.contains(where: { $0.map { !$0.isFinite || $0 < 0 } ?? false }) {
            return "A measurement was negative or non-finite."
        }
        if let reference = evidence.heartRateReference {
            if !reference.maximumHeartRate.isFinite || reference.maximumHeartRate <= 0 {
                return "The heart-rate reference's maximum was negative, zero or non-finite."
            }
            if let resting = reference.restingHeartRate, !resting.isFinite || resting < 0 {
                return "The heart-rate reference's resting rate was negative or non-finite."
            }
        }
        if let segments = evidence.heartRateSegments {
            for segment in segments where !segment.beatsPerMinute.isFinite || segment.beatsPerMinute < 0
                || !segment.duration.isFinite || segment.duration < 0 {
                return "A heart-rate segment was negative or non-finite."
            }
        }
        if let active = evidence.activeSeconds, active == 0 {
            return "Active duration was recorded as exactly zero."
        }
        if let distance = evidence.distanceMetres, distance > 0, evidence.activeSeconds == nil {
            return "Distance was recorded with no active duration to divide it by."
        }
        if let active = evidence.activeSeconds, let elapsed = evidence.elapsedSeconds, active > elapsed {
            return "Active duration exceeded elapsed duration."
        }
        return nil
    }

    // MARK: - Performance paths (rules 2-4)

    /// `baseXP = rate_activity × (minutes the distance takes at reference
    /// pace) × f`, `f = clamp(speed ÷ referenceSpeed, floor, cap)`.
    /// `rate_activity` is `entry.referenceMinuteXP(constants:)` — this
    /// activity's own reference minute, priced at what today's heart-rate
    /// scoring already pays at its typical intensity (22 September 2026
    /// decision), never the flat rate every activity shared before then.
    /// More distance at the same pace scales `baseXP` linearly (the minutes
    /// term); a faster pace at the same distance scales it through `f`,
    /// capped so nothing beyond 1.5× the reference speed pays more —
    /// decision D1's "faster pays in proportion to speed, capped, never
    /// less".
    private static func scoreDistance(
        distance: Double, activeSeconds: Double, vRef: Double, entry: RegistryEntry, constants: Constants
    ) -> Result {
        let speed = distance / activeSeconds
        let factor = clamp(speed / vRef, floor: constants.speedFactorFloor, cap: constants.speedFactorCap)
        let minutesAtReferencePace = distance / vRef / 60
        // `entry.referenceMinuteXP` is only ever nil for a registry entry
        // with no reference pace, and `score(_:constants:)` never reaches
        // this function for one of those — `?? 0` documents that invariant
        // rather than silently miscrediting a construction bug.
        let rate = entry.referenceMinuteXP(constants: constants) ?? 0
        let baseXP = rate * minutesAtReferencePace * factor
        return Result(
            method: .performanceDistance,
            baseXP: baseXP,
            skillShares: skillShares(baseXP: baseXP, entry: entry, scoredActiveSeconds: activeSeconds, constants: constants),
            explanation: "Scored from distance and active time at \(String(format: "%.2f", factor))× the reference pace.",
            speedFactor: factor
        )
    }

    /// Power converts to the same clamped factor as pace, cube-rooted
    /// because power grows with roughly the cube of speed for an erg or a
    /// bike (drag scales with speed², so power — force × speed — scales
    /// with speed³): `f = clamp((W ÷ Wref)^(1/3), floor, cap)`. Squaring `f`
    /// reproduces the distance path's `speed² ` term exactly when power and
    /// pace agree at the reference, which is how the reference watts were
    /// chosen (`Constants.rowing`, `Constants.cycling`). `rate_activity` is
    /// `entry.referenceMinuteXPForPower(constants:)` — cycling's own
    /// stationary-wattage MET, not the outdoor-speed one, because the two
    /// are different Compendium categories (sources.md §7).
    private static func scorePower(
        watts: Double, activeSeconds: Double, wRef: Double, entry: RegistryEntry, constants: Constants
    ) -> Result {
        let rawFactor = pow(watts / wRef, 1.0 / 3.0)
        let factor = clamp(rawFactor, floor: constants.speedFactorFloor, cap: constants.speedFactorCap)
        let activeMinutes = activeSeconds / 60
        // See `scoreDistance`'s comment: nil only for a registry construction
        // bug this path never actually reaches.
        let rate = entry.referenceMinuteXPForPower(constants: constants) ?? 0
        let baseXP = rate * activeMinutes * factor * factor
        return Result(
            method: .performancePower,
            baseXP: baseXP,
            skillShares: skillShares(baseXP: baseXP, entry: entry, scoredActiveSeconds: activeSeconds, constants: constants),
            explanation: "Scored from recorded power at \(String(format: "%.2f", factor))× the reference pace's equivalent.",
            speedFactor: nil
        )
    }

    // MARK: - Heart-rate fallback (rule 5)

    /// Today's v5 heart-rate rule, reused verbatim: `CardioXP.mepTotal` ×
    /// `hrPath.mepScale`. Deliberately not `entry.referenceMinuteXP` — that
    /// rate prices a reference-pace minute, and this path exists precisely
    /// for activities and records that have no pace to reference.
    private static func scoreHeartRateFallback(
        segments: [CardioXP.HeartRateSegment], reference: CardioXP.HeartRateReference,
        entry: RegistryEntry, constants: Constants
    ) -> Result {
        guard let mep = try? CardioXP.mepTotal(segments: segments, reference: reference, constants: constants.hrPath) else {
            return Result(
                method: .invalid, baseXP: 0, skillShares: [:],
                explanation: "The heart-rate segments could not be scored under today's cardio constants.",
                speedFactor: nil
            )
        }
        let baseXP = mep * constants.hrPath.mepScale
        let scoredActiveSeconds = segments.reduce(0) { $0 + $1.duration }
        return Result(
            method: .heartRateFallback,
            baseXP: baseXP,
            skillShares: skillShares(baseXP: baseXP, entry: entry, scoredActiveSeconds: scoredActiveSeconds, constants: constants),
            explanation: "No performance measure was recorded; scored from heart rate under today's v5 cardio rule.",
            speedFactor: nil
        )
    }

    // MARK: - Duration estimate (rule 6)

    /// The seconds rule 6 estimates from: reported active time first, else
    /// a share of elapsed time where the registry has one, else elapsed
    /// time whole. Nil means there is no duration at all.
    private static func durationEstimateSeconds(evidence: Evidence, entry: RegistryEntry) -> Double? {
        if let active = evidence.activeSeconds { return active }
        guard let elapsed = evidence.elapsedSeconds else { return nil }
        return entry.activeShare.map { elapsed * $0 } ?? elapsed
    }

    /// `%HRR = (MET − 1) ÷ (assumedMaximalMET − 1)`, clamped to [0, 100];
    /// `points = CardioXP.pointsPerMinute` at that percent under `hrPath`;
    /// `baseXP = points × hrPath.mepScale × minutes × discount`. The MET
    /// only places the activity on the same reserve scale the heart-rate
    /// path already uses — it never substitutes for a real heart-rate
    /// reading when one is available (rule 5 always runs first).
    private static func scoreDurationEstimate(
        activeSeconds: Double, met: Double, entry: RegistryEntry, constants: Constants
    ) -> Result {
        let percentHRR = clamp(
            (met - 1) / (constants.assumedMaximalMET - 1) * 100, floor: 0, cap: 100
        )
        let points = CardioXP.pointsPerMinute(atIntensityPercent: percentHRR, constants: constants.hrPath)
        let minutes = activeSeconds / 60
        let baseXP = points * constants.hrPath.mepScale * minutes * constants.durationEstimateDiscount
        return Result(
            method: .durationEstimate,
            baseXP: baseXP,
            skillShares: skillShares(baseXP: baseXP, entry: entry, scoredActiveSeconds: activeSeconds, constants: constants),
            explanation: "Estimated from duration at the Compendium MET for this activity, paid at half rate.",
            speedFactor: nil
        )
    }

    // MARK: - Flexibility (rule 7)

    /// Yoga and Pilates score on credited minutes alone, decision 8's daily
    /// curve carried into Flexibility by decision D3: no duration discount,
    /// because for these two the duration *is* the measurement.
    private static func scoreFlexibility(_ evidence: Evidence, constants: Constants) -> Result {
        guard let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds else {
            return Result(
                method: .insufficientEvidence, baseXP: 0, skillShares: [:],
                explanation: "No active or elapsed duration was recorded.", speedFactor: nil
            )
        }
        let minutes = seconds / 60
        let credited = min(minutes, constants.flexibilityFullMinutes)
            + 0.5 * min(max(minutes - constants.flexibilityFullMinutes, 0), constants.flexibilityHalfMinutes)
        let baseXP = credited * constants.flexibilityXPPerMinute

        let shares: [Skill: Double]
        switch evidence.activity {
        case .yoga:
            shares = [.flexibility: baseXP]
        case .pilates:
            shares = [.core: baseXP * 0.5, .flexibility: baseXP * 0.5]
        default:
            shares = [:]
        }
        return Result(
            method: .flexibilityMinutes, baseXP: baseXP, skillShares: shares,
            explanation: "Scored from \(String(format: "%.1f", minutes)) credited minutes on decision 8's daily curve.",
            speedFactor: nil
        )
    }

    // MARK: - Skill split (rule 9)

    /// The cardio skill a scored effort credits, and the muscle/opposite
    /// shares decision 17 and decision D3 layer on top of it.
    private static func skillShares(
        baseXP: Double, entry: RegistryEntry, scoredActiveSeconds: Double, constants: Constants
    ) -> [Skill: Double] {
        let chosen = cardioSkill(for: entry, scoredActiveSeconds: scoredActiveSeconds, constants: constants)
        var shares: [Skill: Double] = [chosen: baseXP]
        if entry.creditsOppositeCardioSkill {
            let other: Skill = chosen == .endurance ? .conditioning : .endurance
            shares[other, default: 0] += baseXP * 0.33
        }
        for (muscle, share) in entry.muscleShares {
            shares[muscle, default: 0] += baseXP * share
        }
        return shares
    }

    private static func cardioSkill(for entry: RegistryEntry, scoredActiveSeconds: Double, constants: Constants) -> Skill {
        switch entry.skillRule {
        case .alwaysEndurance: .endurance
        case .alwaysConditioning: .conditioning
        case .durationDependent:
            scoredActiveSeconds <= constants.conditioningMaxContinuousSeconds ? .conditioning : .endurance
        }
    }

    // MARK: - Shared

    private static func clamp(_ value: Double, floor: Double, cap: Double) -> Double {
        min(max(value, floor), cap)
    }
}
