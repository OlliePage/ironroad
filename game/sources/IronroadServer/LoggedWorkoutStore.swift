import Foundation
import HevyKit
import IronroadCore

/// What became of a workout the app sent: kept, kept already with the very same
/// bytes, refused because something else has its ID, or not kept because this
/// lift is in the Log already.
public enum LoggedWorkoutRecording: Sendable, Equatable { case recorded, duplicate, conflict, alreadyInLog(LiftInLog) }

/// A workout logged here, as sent, with the times it was accepted under. The
/// end may be a little earlier than the one sent (`LoggedWorkouts.validate`).
public struct StoredLoggedWorkout: Sendable, Equatable {
    public let submission: LoggedWorkoutSubmission
    public let startedAt: Date
    public let endedAt: Date

    public init(submission: LoggedWorkoutSubmission, startedAt: Date, endedAt: Date) {
        self.submission = submission
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// The lift already there when the same one is sent again from somewhere else.
public struct LiftInLog: Sendable, Equatable {
    public let workoutID: String
    public let title: String
    public let startedAt: Date
    /// As its row in the Log says it.
    public let endedAt: Date

    public init(workoutID: String, title: String, startedAt: Date, endedAt: Date) {
        self.workoutID = workoutID
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// Every set of one exercise in the newest workout that had it, in order. The
/// weights are what was typed, not the load they made.
public struct TrainLastSets: Sendable, Equatable {
    public let doneAt: Date
    public let sets: [LoggedSet]

    public init(doneAt: Date, sets: [LoggedSet]) {
        self.doneAt = doneAt
        self.sets = sets
    }

    var offered: OfferedSets.Last { (sets, doneAt) }
}

public struct RoutineRun: Sendable, Equatable {
    public let workoutID: String
    public let startedAt: Date?
    public let endedAt: Date

    public init(workoutID: String, startedAt: Date?, endedAt: Date) {
        self.workoutID = workoutID
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// One exercise in its place in a workout, with its sets and those of the newest
/// workout before it that had the exercise. None the first time it was done.
public struct LiftAgainstLast: Sendable, Equatable {
    public let exerciseIndex: Int
    public let templateID: String?
    public let title: String
    public let sets: [LoggedSet]
    public let last: [LoggedSet]

    public init(exerciseIndex: Int, templateID: String?, title: String, sets: [LoggedSet], last: [LoggedSet]) {
        self.exerciseIndex = exerciseIndex
        self.templateID = templateID
        self.title = title
        self.sets = sets
        self.last = last
    }
}

/// A lift in the Log, and what tells which routine it was done from.
public struct LiftDone: Sendable, Equatable {
    public let workoutID: String
    public let title: String
    /// Nil for one of Hevy's, which says no more than its title, and for one logged here from no routine.
    public let routineID: String?
    public let isLoggedHere: Bool
    public let endedAt: Date

    public init(workoutID: String, title: String, routineID: String?, isLoggedHere: Bool, endedAt: Date) {
        self.workoutID = workoutID
        self.title = title
        self.routineID = routineID
        self.isLoggedHere = isLoggedHere
        self.endedAt = endedAt
    }
}

/// Lifting workouts made in Ironroad, kept exactly as they were sent. Scoring
/// reads them from here in place of asking Hevy.
public protocol LoggedWorkoutStore: Sendable {
    /// `submission` is the validated form of `body`: its times are the ones kept.
    /// Looks for the same lift (`liftInLog`), unless `keepBoth`, and keeps this one
    /// in one step: of two devices that send it at once, only the first gets in.
    func record(_ submission: LoggedWorkoutSubmission, body: Data, receivedAt: Date, for user: UserID) async throws
        -> LoggedWorkoutRecording
    /// What `record` would find for this submission's ID. Nil when nothing has it.
    func recording(of id: String, body: Data, for user: UserID) async throws -> LoggedWorkoutRecording?
    func stored(workoutID: String, for user: UserID) async throws -> StoredLoggedWorkout?
    /// A lift that shares enough time to be the same workout, from any app or
    /// device: scored and not deleted, or logged here and still to be scored.
    func liftInLog(sharing interval: DateInterval, except workoutID: String, for user: UserID) async throws -> LiftInLog?
    /// Whether Hevy's `workoutID`, of so many `sets`, is its own copy of a lift
    /// logged here (`LoggedWorkouts.sameWorkout` and `isCopy`), one since
    /// deleted included, because deleted means deleted. Remembers that it
    /// is, so that nothing later reads the copy as missing or edited.
    func markRepeat(workoutID: String, sharing interval: DateInterval, sets: Int, at date: Date, for user: UserID) async throws -> Bool
    /// Kept but never handed to scoring. The retry takes a batch, oldest first.
    func unclaimed(for user: UserID, limit: Int?) async throws -> [String]
    /// Kept, and paid once the player has said what they weigh. The newest first.
    func waitingForWeight(for user: UserID) async throws -> [WaitingWorkoutPayload]
    func lastSets(templateIDs: [String], for user: UserID) async throws -> [String: TrainLastSets]
    /// The scored workouts done from a routine, newest first: by its ID for one
    /// logged here, and by its exact title for Hevy's, which say no more.
    func runs(routineID: String, title: String, limit: Int, for user: UserID) async throws -> [RoutineRun]
    /// The exercises of these workouts beside the time before, in order. "Before" is by the rule of `lastSets`.
    func againstLastTime(workoutIDs: [String], for user: UserID) async throws -> [String: [LiftAgainstLast]]
    /// Every scored lift that is not deleted, in the order of `runs`.
    func liftsDone(for user: UserID) async throws -> [LiftDone]
}

extension LoggedWorkoutStore {
    /// At startup the previous server has stopped, so recover every outstanding lift.
    public func unclaimed(for user: UserID) async throws -> [String] {
        try await unclaimed(for: user, limit: nil)
    }
}
