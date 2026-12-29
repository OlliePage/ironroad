import Foundation
import IronroadCore

/// A workout made in Ironroad, in the shape Hevy's arrive in, so that the one
/// path that scores a lift scores this one too. Nothing here is sent to Hevy.
public enum LoggedWorkoutAdapter {
    /// `startedAt` and `endedAt` are the times the server accepted, which may be
    /// a little earlier than the ones sent.
    public static func workout(_ submission: LoggedWorkoutSubmission, startedAt: Date, endedAt: Date) -> HevyWorkout {
        HevyWorkout(
            id: LoggedWorkouts.workoutID(for: submission.id), title: submission.title, routineID: submission.routineID,
            startTime: timestamp(startedAt), endTime: timestamp(endedAt),
            exercises: submission.exercises.enumerated().map { index, exercise in
                HevyExercise(
                    index: Double(index), title: exercise.title, exerciseTemplateID: exercise.templateID,
                    supersetsID: exercise.supersetID.map(Double.init),
                    sets: exercise.sets.enumerated().map { setIndex, set in
                        // A set with no type is never scored, so the type always goes.
                        HevySet(index: Double(setIndex), type: HevySetType(rawValue: set.kind), weightKg: set.weightKilograms,
                                reps: set.repetitions.map(Double.init), distanceMeters: set.distanceMetres,
                                durationSeconds: set.durationSeconds)
                    })
            })
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

extension HevyWorkout {
    /// When the workout was. One with no start is taken to have lasted an hour,
    /// and an end before the start, which Hevy has been known to send, no time.
    public func timeTaken(endingAt end: Date) -> DateInterval {
        DateInterval(start: min(startDate ?? end.addingTimeInterval(-LoggedWorkouts.assumedLength), end), end: end)
    }
}
