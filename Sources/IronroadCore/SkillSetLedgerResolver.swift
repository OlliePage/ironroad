import Foundation

/// Fail-closed validation for opening one exercise from a skill XP ledger.
///
/// The ledger row and workout detail are separate authenticated reads. This
/// resolver proves that both payloads describe the same immutable exercise
/// occurrence before a client presents its set-by-set XP evidence.
public enum SkillSetLedgerResolver {
    private static let earnedKind = "earned"
    private static let absoluteTolerance = 1e-8
    private static let relativeTolerance = 1e-12

    /// Whether a ledger row carries the minimum server-authored link needed to
    /// request set detail. Granted and legacy rows deliberately remain static.
    public static func isEligible(_ entry: SkillLedgerEntryPayload) -> Bool {
        guard entry.kind.lowercased() == earnedKind,
              entry.detailsAvailable,
              let exerciseIndex = entry.exerciseIndex,
              exerciseIndex >= 0,
              let exerciseTitle = entry.exerciseTitle,
              !exerciseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }

        return true
    }

    /// Resolves the ledger row to exactly one immutable exercise occurrence.
    ///
    /// The returned exercise includes every recorded set for context. Its
    /// selected-skill attribution count and sum have been reconciled with the
    /// ledger row; XP from other skills is never substituted for that value.
    public static func resolve(
        entry: SkillLedgerEntryPayload,
        skill: Skill,
        workout: WorkoutDetailPayload
    ) throws -> WorkoutExercisePayload {
        guard isEligible(entry),
              let exerciseIndex = entry.exerciseIndex,
              let exerciseTitle = entry.exerciseTitle
        else {
            throw SkillSetLedgerResolutionError.ineligibleEntry
        }
        guard entry.setCount >= 0, entry.xp.isFinite, entry.xp >= 0 else {
            throw SkillSetLedgerResolutionError.invalidLedgerEntry
        }
        guard workout.id == entry.workoutID,
              workout.title == entry.workoutTitle,
              workout.endedAt == entry.occurredAt
        else {
            throw SkillSetLedgerResolutionError.workoutIdentityMismatch
        }
        guard workout.detailsAvailable else {
            throw SkillSetLedgerResolutionError.workoutDetailUnavailable
        }

        let matchingExercises = workout.exercises.filter {
            $0.index == exerciseIndex
        }
        guard matchingExercises.count == 1,
              let exercise = matchingExercises.first
        else {
            throw SkillSetLedgerResolutionError.exerciseOccurrenceMismatch
        }
        guard exercise.title == exerciseTitle else {
            throw SkillSetLedgerResolutionError.exerciseIdentityMismatch
        }

        var selectedXP = 0.0
        var selectedAttributionCount = 0

        for set in exercise.sets {
            guard set.isScored || set.attributions.isEmpty else {
                throw SkillSetLedgerResolutionError.unscoredSetHasAttributions(
                    setIndex: set.index
                )
            }
            guard set.attributions.allSatisfy({
                $0.xp.isFinite && $0.xp >= 0
            }) else {
                throw SkillSetLedgerResolutionError.invalidAttributionXP(
                    setIndex: set.index
                )
            }

            let selected = set.attributions.filter {
                $0.skill == skill.rawValue
            }
            guard selected.count <= 1 else {
                throw SkillSetLedgerResolutionError
                    .duplicateSelectedSkillAttribution(setIndex: set.index)
            }
            guard let attribution = selected.first else { continue }

            selectedAttributionCount += 1
            selectedXP += attribution.xp
            guard selectedXP.isFinite else {
                throw SkillSetLedgerResolutionError.invalidAttributionXP(
                    setIndex: set.index
                )
            }
        }

        guard selectedAttributionCount == entry.setCount else {
            throw SkillSetLedgerResolutionError.selectedAttributionCountMismatch(
                expected: entry.setCount,
                actual: selectedAttributionCount
            )
        }
        guard reconciles(selectedXP, entry.xp) else {
            throw SkillSetLedgerResolutionError.selectedXPMismatch
        }

        return exercise
    }

    private static func reconciles(_ first: Double, _ second: Double) -> Bool {
        let permittedDifference = max(
            absoluteTolerance,
            max(abs(first), abs(second)) * relativeTolerance
        )
        return abs(first - second) <= permittedDifference
    }
}

public enum SkillSetLedgerResolutionError: Error, Sendable, Equatable, LocalizedError {
    case ineligibleEntry
    case invalidLedgerEntry
    case workoutIdentityMismatch
    case workoutDetailUnavailable
    case exerciseOccurrenceMismatch
    case exerciseIdentityMismatch
    case unscoredSetHasAttributions(setIndex: Int)
    case duplicateSelectedSkillAttribution(setIndex: Int)
    case invalidAttributionXP(setIndex: Int)
    case selectedAttributionCountMismatch(expected: Int, actual: Int)
    case selectedXPMismatch

    public var errorDescription: String? {
        switch self {
        case .ineligibleEntry:
            "This XP entry does not contain saved exercise detail."
        case .invalidLedgerEntry:
            "This XP entry contains invalid numeric data."
        case .workoutIdentityMismatch:
            "The workout does not match this XP entry."
        case .workoutDetailUnavailable:
            "This workout does not contain saved set detail."
        case .exerciseOccurrenceMismatch:
            "The saved exercise could not be resolved uniquely in this workout."
        case .exerciseIdentityMismatch:
            "The exercise does not match this XP entry."
        case .unscoredSetHasAttributions:
            "An unscored set contains XP attribution."
        case .duplicateSelectedSkillAttribution:
            "A set contains duplicate XP attribution for this skill."
        case .invalidAttributionXP:
            "A set contains invalid XP attribution."
        case .selectedAttributionCountMismatch:
            "The attributed set count does not match this XP entry."
        case .selectedXPMismatch:
            "The set XP does not match this XP entry."
        }
    }
}

/// Whole-workout destinations for skill rows without set coordinates.
public struct SkillLedgerWorkoutDestination: Sendable {
    public let entry: SkillLedgerEntryPayload
    public init?(entry: SkillLedgerEntryPayload) {
        guard !SkillSetLedgerResolver.isEligible(entry),
              entry.parentWorkoutID != nil || (entry.frozenOriginal == true &&
                (entry.kind == "earned" || entry.kind == SkillLedgerEntryKind.muscleMemory)) else { return nil }
        self.entry = entry
    }
    public var workoutID: String {
        entry.parentWorkoutID ?? entry.workoutID
    }
    public var title: String { entry.parentWorkoutTitle ?? entry.workoutTitle }
    public func load(using fetch: (String, Bool) async throws -> WorkoutDetailPayload?) async throws -> WorkoutDetailPayload? {
        // A protected activity belongs inside its containing workout. Prefer
        // that workout's original receipt, including its deleted tombstone.
        // A parent not itself protected can still supply the live context.
        if let parent = entry.parentWorkoutID {
            if entry.frozenOriginal == true, let original = try await fetch(parent, true) { return original }
            if let live = try await fetch(parent, false) { return live }
            // Only absence permits falling back. Transport/authentication
            // errors must propagate rather than masquerade as a removed parent.
            if entry.frozenOriginal == true { return try await fetch(entry.workoutID, true) }
            return nil
        }
        return try await fetch(entry.workoutID, true)
    }
}
