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
    /// Timed or measured work, which is not lifting XP.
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
        case "duration", "distance_duration", "steps_duration", "floors_duration":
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
/// possible without guessing.
public func resolveLoad(
    type: HevyExerciseType,
    setWeightKilograms: Double?,
    configuration: BodyweightConfiguration
) -> LoadResolution {
    let bodyMass = configuration.bodyMassKilograms

    switch type {
    case .weightAndReps:
        guard let weight = setWeightKilograms, weight.isFinite, weight > 0 else {
            return .unscorable(reason: "No positive weight was logged for a weighted exercise.")
        }
        return .load(weight)

    case .bodyweightReps:
        return positiveLoad(bodyMass)

    case .weightedBodyweight:
        guard let added = nonnegativeOptionalWeight(setWeightKilograms) else {
            return .unscorable(reason: "Added weight was not a non-negative finite value.")
        }
        return positiveLoad(bodyMass + added)

    case .assistedBodyweight:
        guard let assistance = nonnegativeOptionalWeight(setWeightKilograms) else {
            return .unscorable(reason: "Assistance was not a non-negative finite value.")
        }
        // Assistance at or beyond body mass leaves no positive load. Zero
        // would look successfully scored while awarding nothing; a negative
        // load raised to the fractional intensity exponent becomes NaN.
        return positiveLoad(bodyMass - assistance)

    case .timeOrDistance:
        return .notLifting

    case .unrecognised(let raw):
        return .unscorable(reason: "Unrecognised exercise type ‘\(raw)’.")
    }
}

private func nonnegativeOptionalWeight(_ value: Double?) -> Double? {
    guard let value else { return 0 }
    guard value.isFinite, value >= 0 else { return nil }
    return value
}

private func positiveLoad(_ value: Double) -> LoadResolution {
    guard value.isFinite, value > 0 else {
        return .unscorable(reason: "Resolved load was not a positive weight.")
    }
    return .load(value)
}
