import Foundation
import HevyKit
import IronroadCore

/// What became of a routine the app sent: kept, changed by another device
/// since the copy the sender had, deleted, or one too many.
public enum OwnRoutineSaving: Sendable, Equatable { case saved(RoutineDocument), changed(RoutineDocument), gone, tooMany }

/// What became of moving a routine. Nil is in no folder.
public enum RoutineMoving: Sendable, Equatable { case moved(RoutineFolder?), noRoutine, noFolder, badTitle }

/// The routines a player keeps in Ironroad: those they made or changed there,
/// and Hevy's as they were last taken. Hevy is never told of any of it.
/// The ready-made routines that are still as they came.
public struct StartersLeft: Sendable, Equatable {
    public let routines: [StarterRoutine]
    /// They are for a player with no routines. For one who made any of them
    /// their own, the others stay until they are deleted.
    public let stay: Bool

    public init(routines: [StarterRoutine], stay: Bool) {
        self.routines = routines
        self.stay = stay
    }

    /// What the list offers beside the player's own.
    public func offered(besideNone hasNone: Bool) -> [StarterRoutine] { hasNone || stay ? routines : [] }
}

public protocol OwnRoutineStore: Sendable {
    /// Newest made first.
    func live(for user: UserID) async throws -> [RoutineDocument]
    /// `routine` is a validated one. `baseRevision` is that of the copy it was
    /// changed from, and nought for a new one.
    func save(_ routine: RoutineDocument, baseRevision: Int, at: Date, for user: UserID) async throws -> OwnRoutineSaving
    /// Any routine, by any ID it stands under. With `andHevys`, one of Hevy's
    /// goes with the player's version of it; without, it stands again. True
    /// again for one already deleted.
    func delete(id: String, andHevys: Bool, at: Date, for user: UserID) async throws -> Bool
    /// Undoes exactly that. Nil when there is no such routine.
    func restore(id: String, for user: UserID) async throws -> OwnRoutineSaving?
    /// The ready-made routines that this player has neither made their own nor deleted.
    func starters(for user: UserID) async throws -> StartersLeft

    /// Hevy's routines as they were last taken, the folders, and where the
    /// player put things. Empty until Hevy has been read.
    func library(for user: UserID) async throws -> KeptRoutineLibrary
    /// Lays a complete reading of Hevy over it, and says what that brought.
    func take(_ hevy: HevyRoutineLibrary, for user: UserID) async throws -> RoutineUpdate
    func move(id: String, to place: RoutineMoveRequest.Place, for user: UserID) async throws -> RoutineMoving
    /// Takes Hevy's newer version, or says no to it. False when the one waiting
    /// is not of `revision`, which is "" if Hevy gave it none.
    func answer(id: String, takesHevys: Bool, revision: String, at: Date, for user: UserID) async throws -> Bool
}
