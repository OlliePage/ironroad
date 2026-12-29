import Foundation
import IronroadCore

/// `pl-data-deletion`: one kind of a player's information at a time, or one
/// workout. The whole record is `account-erase`, which the operator runs.
public protocol PlayerDataStore: Sendable {
    func weighIns(for user: UserID) async throws -> WeighInsPayload
    /// Exactly what `delete` would take. Changes nothing.
    func preview(_ target: PlayerDataTarget, at date: Date, for user: UserID) async throws -> PlayerDataDeletionPayload
    /// `stamp` is the preview's, so nobody deletes what they were not shown.
    func delete(_ target: PlayerDataTarget, stamp: String, at date: Date, for user: UserID) async throws -> PlayerDataDeletionPayload

    /// Exactly what deleting this workout would take. Changes nothing.
    func previewWorkout(_ id: String, at date: Date, for user: UserID) async throws -> WorkoutDeletionPayload
    func deleteWorkout(_ id: String, stamp: String, at date: Date, for user: UserID) async throws -> WorkoutDeletionPayload

    /// The workouts the Log only hid, before it deleted. Throws `nothingThere`
    /// where there are none.
    func hiddenWorkouts(at date: Date, for user: UserID) async throws -> HiddenWorkoutsPayload
    func deleteHiddenWorkouts(stamp: String, at date: Date, for user: UserID) async throws -> HiddenWorkoutsPayload
}
