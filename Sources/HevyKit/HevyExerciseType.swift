import IronroadCore
import Foundation

/// What Hevy's bare-string `type` field on an exercise template means for
/// lifting load resolution.
///
/// Unknown values are retained and never guessed at. XP is appended once, so
/// silently treating a new Hevy type as a familiar one would make a bad score
/// permanent.
public enum HevyExerciseType: Sendable, Equatable {
    /// Load comes from the set's logged weight.
    case weightAndReps
    /// No weight is logged; the body itself is the load.
    case bodyweightReps
    /// Body mass plus external load.
    case weightedBodyweight
    /// Body mass minus machine or band assistance.
    case assistedBodyweight
    /// Timed work with no distance: Hevy's `duration` templates. A hold
    /// (plank, wall sit, dead hang) scores as a bodyweight set when the
    /// scoring version sets `LiftingXP.Constants.holdSecondsPerRepetition`;
    /// which templates can score is decided by the muscle-group gate, so a
    /// `duration` template tagged `cardio` or `full_body` still scores
    /// nothing (`docs/superpowers/specs/2026-09-14-timed-holds-design.md`).
    case timed
    /// Distance, step or floor work. Cardio's, from Health; never lifting XP.
    case timeOrDistance
    case unrecognised(String)

    public init(rawValue: String?) {
        switch rawValue {
        case "weight_reps", "short_distance_weight":
            self = .weightAndReps
        case "reps_only", "bodyweight_reps":
            self = .bodyweightReps
        case "bodyweight_weighted":
            self = .weightedBodyweight
        case "bodyweight_assisted":
            self = .assistedBodyweight
        case "duration":
            self = .timed
        case "distance_duration", "steps_duration", "floors_duration":
            self = .timeOrDistance
        case let other:
            self = .unrecognised(other ?? "")
        }
    }
}

/// Body mass used for exercises that move the body rather than a bar.
///
/// It comes from server configuration, not HealthKit, so Health data stays on
/// the phone. Production configuration validates it before constructing this
/// value; load resolution also defends its public boundary.
public struct BodyweightConfiguration: Sendable, Equatable {
    public var bodyMassKilograms: Double

    public init(bodyMassKilograms: Double) {
        self.bodyMassKilograms = bodyMassKilograms
    }
}

public enum LoadResolution: Sendable, Equatable {
    case load(Double)
    /// Correctly ignored because this is not a lifting movement.
    case notLifting
    /// Cannot be scored safely. The reason should be surfaced at ingest.
    case unscorable(reason: String)
}

/// Resolve the kilograms a set worked against, or explain why that is not
/// possible without guessing. `requiresLoggedWeight` is for a custom exercise
/// nobody has reviewed (`TemplateScoring.weightedSetsOnly`), whose bare sets
/// never score, not even for the body itself.
public func resolveLoad(
    type: HevyExerciseType,
    setWeightKilograms: Double?,
    configuration: BodyweightConfiguration,
    requiresLoggedWeight: Bool = false
) -> LoadResolution {
    if requiresLoggedWeight {
        guard let weight = setWeightKilograms, weight.isFinite, weight > 0 else {
            return .unscorable(reason: IngestCopy.customExerciseNeedsWeight.message)
        }
    }
    let bodyMass = configuration.bodyMassKilograms

    switch type {
    case .weightAndReps:
        guard let weight = setWeightKilograms, weight.isFinite, weight > 0 else {
            return .unscorable(reason: IngestCopy.noPositiveWeightLogged.message)
        }
        return .load(weight)

    case .bodyweightReps:
        return positiveLoad(bodyMass)

    case .weightedBodyweight:
        guard let added = nonnegativeOptionalWeight(setWeightKilograms) else {
            return .unscorable(reason: IngestCopy.addedWeightInvalid.message)
        }
        return positiveLoad(bodyMass + added)

    case .assistedBodyweight:
        guard let assistance = nonnegativeOptionalWeight(setWeightKilograms) else {
            return .unscorable(reason: IngestCopy.assistanceInvalid.message)
        }
        // Assistance at or beyond body mass leaves no positive load. Zero
        // would look successfully scored while awarding nothing; a negative
        // load raised to the fractional intensity exponent becomes NaN.
        return positiveLoad(bodyMass - assistance)

    case .timed:
        // The body is the load, as for `bodyweightReps`. A weight Hevy
        // happens to carry on a timed set is not part of the hold.
        return positiveLoad(bodyMass)

    case .timeOrDistance:
        return .notLifting

    case .unrecognised(let raw):
        return .unscorable(reason: IngestCopy.unrecognisedLoadTypeMessage(raw: raw))
    }
}

private func nonnegativeOptionalWeight(_ value: Double?) -> Double? {
    guard let value else { return 0 }
    guard value.isFinite, value >= 0 else { return nil }
    return value
}

private func positiveLoad(_ value: Double) -> LoadResolution {
    guard value.isFinite, value > 0 else {
        return .unscorable(reason: IngestCopy.resolvedLoadNotPositive.message)
    }
    return .load(value)
}
