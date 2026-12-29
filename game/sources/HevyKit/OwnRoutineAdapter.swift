import Foundation
import IronroadCore

/// Between a routine made in Ironroad and the shape the library, the forecast
/// and START already read, so that none of them has to know where it came from.
/// Only in memory: nothing here is ever sent to Hevy.
public enum OwnRoutineAdapter {
    /// As the player wrote it. "r" and the revision stand for Hevy's time of
    /// change.
    public static func routine(_ document: RoutineDocument) -> HevyRoutine {
        HevyRoutine(
            id: document.id, title: document.title, updatedAt: "r\(document.revision)",
            exercises: document.exercises.enumerated().map { index, exercise in
                HevyRoutineExercise(
                    index: Double(index), title: exercise.title, notes: exercise.notes, exerciseTemplateID: exercise.templateID,
                    supersetID: exercise.supersetID.map(Double.init), restSeconds: Double(exercise.restSeconds),
                    sets: exercise.sets.enumerated().map { index, planned in
                        HevyRoutineSet(
                            index: Double(index), type: HevySetType(rawValue: planned.set.kind), weightKg: planned.set.weightKilograms,
                            reps: planned.set.repetitions.map(Double.init), distanceMeters: planned.set.distanceMetres,
                            durationSeconds: planned.set.durationSeconds)
                    })
            })
    }

    /// One of Hevy's as a document of revision nought, under Hevy's own ID. What
    /// Ironroad could not keep is brought within bounds, so that the player's
    /// first change is never refused for something Hevy sent. A range of
    /// repetitions becomes its bottom, as in the forecast.
    public static func document(_ routine: HevyRoutine, at date: Date) -> RoutineDocument {
        var left = LoggedWorkoutLimits.sets
        let title = clean(routine.title).map { String($0.prefix(RoutineDocument.titleLength.upperBound)) }
        return RoutineDocument(
            id: routine.id ?? "", title: title ?? "Routine", createdAt: date,
            exercises: (routine.exercises ?? []).filter { !($0.exerciseTemplateID ?? "").isEmpty }.prefix(LoggedWorkoutLimits.exercises)
                .map { exercise in
                    let sets = (exercise.sets ?? []).prefix(min(left, LoggedWorkoutLimits.setsPerExercise))
                    left -= sets.count
                    let rest = exercise.restSeconds.map { Int(min(max($0, 0), Double(RoutineDocument.rests.upperBound)).rounded()) }
                    return RoutineDocument.Exercise(
                        templateID: exercise.exerciseTemplateID ?? "", title: clean(exercise.title) ?? "Exercise", notes: clean(exercise.notes),
                        restSeconds: rest ?? RoutineEdits.newRest, supersetID: exercise.supersetID.flatMap { Int(exactly: $0.rounded()) },
                        sets: sets.map { .init(set: planned($0)) })
                })
    }

    private static func clean(_ text: String?) -> String? {
        guard let text = text?.replacingOccurrences(of: "\u{0}", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    private static func planned(_ set: HevyRoutineSet) -> LoggedSet {
        let kind = set.type.map(\.rawValue).flatMap { LoggedWorkouts.kinds.contains($0) ? $0 : nil } ?? "normal"
        // One figure at a time, so that one out of bounds costs no other.
        let weight = LoggedSet(kind: kind, weightKilograms: set.weightKg)
        let repetitions = LoggedSet(kind: kind, repetitions: set.plannedRepetitions.flatMap { Int(exactly: $0.rounded()) })
        let duration = LoggedSet(kind: kind, durationSeconds: set.durationSeconds)
        let distance = LoggedSet(kind: kind, distanceMetres: set.distanceMeters)
        return LoggedSet(
            kind: kind, weightKilograms: weight.fieldOutOfBounds == nil ? weight.weightKilograms : nil,
            repetitions: repetitions.fieldOutOfBounds == nil ? repetitions.repetitions : nil,
            durationSeconds: duration.fieldOutOfBounds == nil ? duration.durationSeconds : nil,
            distanceMetres: distance.fieldOutOfBounds == nil ? distance.distanceMetres : nil)
    }
}
