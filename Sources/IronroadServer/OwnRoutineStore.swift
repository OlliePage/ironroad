import Foundation
import IronroadCore

/// What became of a routine the app sent: kept, changed by another device
/// since the copy the sender had, deleted, or one too many.
public enum OwnRoutineSaving: Sendable, Equatable { case saved(RoutineDocument), changed(RoutineDocument), gone, tooMany }

/// The routines a player made in Ironroad, or changed there. Hevy is never told
/// of them.
public protocol OwnRoutineStore: Sendable {
    /// Newest made first.
    func live(for user: UserID) async throws -> [RoutineDocument]
    /// `routine` is a validated one. `baseRevision` is that of the copy it was
    /// changed from, and nought for a new one.
    func save(_ routine: RoutineDocument, baseRevision: Int, at: Date, for user: UserID) async throws -> OwnRoutineSaving
    /// True again for one already deleted. A ready-made routine can be deleted too.
    func delete(id: String, at: Date, for user: UserID) async throws -> Bool
    /// Nil when there is no such routine.
    func restore(id: String, for user: UserID) async throws -> OwnRoutineSaving?
    /// The ready-made routines this player does not want to see.
    func removedStarters(for user: UserID) async throws -> Set<String>
}
