import Foundation

/// Every message the ingest and lifting-scoring path shows when a set or
/// exercise can't be scored, or when an earlier result's own trace is
/// unavailable. Gathered into one enumerable type instead of being typed out
/// as literals at each call site — `WorkoutAdapter`, `HevyExerciseType
/// .resolveLoad`, `LiftingXP` and `SQLiteWorkoutHistoryStore` all read from
/// here now — so `DisplayCopyRegistry`'s "ingest" context can scan every one
/// of them and a reviewer finds them all in one place. These are
/// user-facing: shown in the workout detail. `missingOrInvalidHoldTime` is
/// the timed-hold counterpart of `missingOrInvalidRepetitions`.
///
/// `CaseIterable`, so `DisplayCopyRegistryTests.ingestCopyIsEnumerated` can
/// assert every case is covered with no `@testable`-only bookkeeping. Four
/// cases (`unrecognisedExerciseType`, `unrecognisedLoadType`,
/// `unrecognisedSetType`, `warmupSetsCapped`) interpolate a runtime value
/// that `CaseIterable` cannot synthesise, so the case itself carries no
/// associated value — the real, interpolated text is built by the paired
/// static function below, and `message` samples that function with a
/// representative placeholder so the case is still covered by the scan.
public enum IngestCopy: String, Sendable, Equatable, CaseIterable {
    case noExerciseTemplate
    case customExerciseNotScored
    case customExerciseNotReviewed
    case customExerciseNeedsWeight
    case customTemplateFlagMissing
    case timedOrMeasuredNotScored
    case scoredAsSeparateActivity
    case unrecognisedExerciseType
    case noMuscleGroupMapping
    case missingOrInvalidRepetitions
    case missingOrInvalidHoldTime
    case noPositiveWeightLogged
    case addedWeightInvalid
    case assistanceInvalid
    case resolvedLoadNotPositive
    case unrecognisedLoadType
    case unrecognisedSetType
    case warmupSetsCapped
    case earlierResultDetailUnavailable

    /// This case's message. UK English, and deliberately not an accusation
    /// anywhere: nothing is wrong with the training, only with what this
    /// build knows how to score.
    public var message: String {
        switch self {
        case .noExerciseTemplate:
            return "No exercise template was available, so there is nothing to attribute it to."
        case .customExerciseNotScored:
            return "Custom exercise templates are not scored."
        case .customExerciseNotReviewed:
            return "Nobody has reviewed this custom exercise yet, so it was not scored."
        case .customExerciseNeedsWeight:
            return "Nobody has reviewed this custom exercise yet, so it scores only with a weight."
        case .customTemplateFlagMissing:
            return "The template did not say whether it is custom, so it was not scored."
        case .timedOrMeasuredNotScored:
            return "Timed or measured work is not scored as lifting."
        case .scoredAsSeparateActivity:
            // Review finding 12 (PR #187, 28 Sep 2026): this label is chosen
            // before identity resolution ever runs (`activityIndices` in
            // `ScoringWorkoutProcessor.swift`, from every adapted row a
            // fresh ingest might found, or from `activity_record` regardless
            // of link state on a reingest), so a row that ends up doubtful
            // ("Same activity?", paid nothing) also carries this label. "its
            // own" presumed a decision that had not been made; the deeper
            // fix — the label reflecting the row's actual resolved link
            // state — needs the adapter to see identity's outcome, which it
            // runs well before, and is left for the workout list's own
            // cross-reference (addendum Task A4, not built on this branch).
            return "Scored as an activity; its entry in the Adventure Log shows how."
        case .unrecognisedExerciseType:
            return Self.unrecognisedExerciseTypeMessage(raw: "unknown")
        case .noMuscleGroupMapping:
            return "None of its muscle groups map to a skill."
        case .missingOrInvalidRepetitions:
            return "Missing or invalid repetitions. This effort hasn’t been scored."
        case .missingOrInvalidHoldTime:
            return "Missing or invalid hold time. This effort hasn’t been scored."
        case .noPositiveWeightLogged:
            return "No positive weight was logged for a weighted exercise."
        case .addedWeightInvalid:
            return "Added weight was not a non-negative finite value."
        case .assistanceInvalid:
            return "Assistance was not a non-negative finite value."
        case .resolvedLoadNotPositive:
            return "Resolved load was not a positive weight."
        case .unrecognisedLoadType:
            return Self.unrecognisedLoadTypeMessage(raw: "unknown")
        case .unrecognisedSetType:
            return Self.unrecognisedSetTypeMessage(raw: "unknown")
        case .warmupSetsCapped:
            return Self.warmupSetsCappedMessage(maximum: 3)
        case .earlierResultDetailUnavailable:
            return "The detail behind this earlier result wasn’t recorded."
        }
    }

    /// `WorkoutAdapter`'s message when a Hevy exercise template's `type` is
    /// unrecognised.
    public static func unrecognisedExerciseTypeMessage(raw: String) -> String {
        "Unrecognised exercise type ‘\(raw)’ was not scored."
    }

    /// `HevyExerciseType.resolveLoad`'s own, differently-worded message for
    /// the same unrecognised-type case. Reached only defensively:
    /// `WorkoutAdapter` already filters an unrecognised type out before ever
    /// calling `resolveLoad`, so in practice this is dead code kept honest
    /// rather than deleted.
    public static func unrecognisedLoadTypeMessage(raw: String) -> String {
        "Unrecognised exercise type ‘\(raw)’."
    }

    /// `LiftingXP.UnrecognisedSet`'s message.
    public static func unrecognisedSetTypeMessage(raw: String) -> String {
        "Unrecognised effort type ‘\(raw)’. This effort hasn’t been scored."
    }

    /// `LiftingXP.calculate`'s message when a warm-up beyond the cap earns
    /// no XP.
    public static func warmupSetsCappedMessage(maximum: Int) -> String {
        "Only the first \(maximum) warm-ups of each movement count at half."
    }
}
