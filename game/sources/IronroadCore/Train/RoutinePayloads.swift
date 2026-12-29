import Foundation

/// The body of `PUT /train/routines/:routineID`.
public struct RoutineSaveRequest: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["schemaVersion", "baseRevision", "routine"]

    public let schemaVersion: Int
    /// The revision this was changed from. Nought for a new routine.
    public let baseRevision: Int
    public let routine: RoutineDocument

    public init(schemaVersion: Int = 1, baseRevision: Int, routine: RoutineDocument) {
        self.schemaVersion = schemaVersion
        self.baseRevision = baseRevision
        self.routine = routine
    }
}

/// A routine as the server now has it.
public struct RoutinePayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let routine: RoutineDocument

    public init(schemaVersion: Int = 1, routine: RoutineDocument) {
        self.schemaVersion = schemaVersion
        self.routine = routine
    }
}

/// The whole body of the 409 that says another device changed it since, with
/// the newest copy.
public struct RoutineChangedPayload: Codable, Sendable, Equatable {
    public static let code = "routine_changed"

    public let error: AlreadyInLogPayload.Failure
    public let routine: RoutineDocument

    public init(error: AlreadyInLogPayload.Failure, routine: RoutineDocument) {
        self.error = error
        self.routine = routine
    }
}
