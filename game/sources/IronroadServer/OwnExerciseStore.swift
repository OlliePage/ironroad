import Foundation
import HevyKit
import IronroadCore

public struct KeptOwnExercise: Sendable, Equatable {
    public let exercise: OwnExercise
    public let madeAt: Date

    public init(exercise: OwnExercise, madeAt: Date) {
        self.exercise = exercise
        self.madeAt = madeAt
    }
}

/// What became of an exercise the app sent: kept, refused because what it counts
/// was changed, or one too many.
public enum OwnExerciseSaving: Sendable, Equatable { case saved(OwnExercise), countedIsFixed, tooMany }

/// The exercises a player made in Ironroad. Nobody else sees them, and Hevy is
/// never told of them.
public protocol OwnExerciseStore: Sendable {
    /// Those not removed, newest made first.
    func listed(for user: UserID) async throws -> [KeptOwnExercise]
    /// Removed ones too, because a workout or a routine may still name them. One
    /// that is not there is absent.
    func templates(ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate]
    /// `exercise` is a validated one. Saving a removed one brings it back.
    func save(_ exercise: OwnExercise, at: Date, for user: UserID) async throws -> OwnExerciseSaving
    /// True again for one already removed, and false when there is no such exercise.
    func remove(id: String, at: Date, for user: UserID) async throws -> Bool
}
