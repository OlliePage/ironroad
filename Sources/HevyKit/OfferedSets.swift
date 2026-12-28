import Foundation
import IronroadCore

/// The sets START begins with. Planning prices, shows and saves the same ones,
/// so that a routine has one XP figure wherever it is chosen.
public enum OfferedSets {
    public typealias Last = (sets: [LoggedSet], doneAt: Date)

    static let defaultRepetitions = 8

    /// A weight and its repetitions, for a type nobody has taught the app.
    public static func kind(_ template: HevyExerciseTemplate?) -> LiftEntryKind {
        HevyExerciseType(rawValue: template?.type).entryKind ?? .weighted
    }

    /// An exercise's sets with the weights offered. In one of the player's own a
    /// weight typed on its page may come before last time's (`RoutineEdits`).
    public static func targets(_ exercise: HevyRoutineExercise, own: RoutineDocument.Exercise?, kind: LiftEntryKind, last: Last?) -> [LoggedSet] {
        let planned = own?.sets.map(\.set) ?? (exercise.sets ?? []).map { set in
            LoggedSet(kind: set.type.map(\.rawValue).flatMap { LoggedWorkouts.kinds.contains($0) ? $0 : nil } ?? "normal",
                      weightKilograms: set.weightKg, repetitions: set.plannedRepetitions.flatMap { Int(exactly: $0.rounded()) },
                      durationSeconds: set.durationSeconds, distanceMetres: set.distanceMeters)
        }
        let weights = own.map { RoutineEdits.offered($0.sets, last: last?.sets ?? [], lastDoneAt: last?.doneAt) }
            ?? LastTime.offeredWeights(planned, last: last?.sets ?? [])
        return planned.enumerated().map { index, set in
            LoggedSet(kind: set.kind, weightKilograms: weights[index],
                      repetitions: repetitions(index, of: planned, kind: kind, last: last?.sets ?? []),
                      durationSeconds: set.durationSeconds, distanceMetres: set.distanceMetres)
        }
    }

    /// Those sets with a day's changes on them, as the forecast prices them
    /// (`RoutinePlanAdapter.plannedSession`). One past the last is a set added
    /// for the day. A hold's repetitions stand for its time, `holdSeconds` each.
    public static func changed(_ sets: [LoggedSet], by changes: [RoutinePlanOverride], kind: LiftEntryKind, holdSeconds: Double?) -> [LoggedSet] {
        func changed(_ set: LoggedSet, by change: RoutinePlanOverride) -> LoggedSet {
            let count = change.repetitions
            return LoggedSet(
                kind: change.kind.flatMap { LoggedWorkouts.kinds.contains($0) ? $0 : nil } ?? set.kind,
                weightKilograms: change.weightKilograms ?? set.weightKilograms,
                repetitions: kind == .timed ? set.repetitions : count.flatMap { Int(exactly: $0.rounded()) } ?? set.repetitions,
                durationSeconds: kind == .timed ? count.flatMap { count in holdSeconds.map { count * $0 } } ?? set.durationSeconds : set.durationSeconds,
                distanceMetres: set.distanceMetres)
        }
        let own = sets.enumerated().map { index, set in changes.last { $0.setIndex == index }.map { changed(set, by: $0) } ?? set }
        let added = changes.filter { $0.setIndex >= sets.count }.sorted { $0.setIndex < $1.setIndex }
        return own + added.map { changed(LoggedSet(kind: "normal", weightKilograms: sets.last?.weightKilograms), by: $0) }
    }

    /// The routine's, or the bottom of its range, or last time's, or eight. A
    /// hold or a run is not counted in repetitions.
    public static func repetitions(_ index: Int, of planned: [LoggedSet], kind: LiftEntryKind, last: [LoggedSet]) -> Int? {
        kind == .timed || kind == .distance ? planned[index].repetitions
            : planned[index].repetitions ?? LastTime.set(index, of: planned, in: last)?.repetitions ?? defaultRepetitions
    }

    /// The routine with those weights, and those repetitions where it has none.
    /// A range of repetitions stays one. `own` is the same routine, if it is the
    /// player's own.
    public static func offered(_ routine: HevyRoutine, own: RoutineDocument?, templates: [String: HevyExerciseTemplate],
                               last: [String: Last]) -> HevyRoutine {
        let exercises = routine.exercises?.enumerated().map { index, exercise -> HevyRoutineExercise in
            guard let id = exercise.exerciseTemplateID else { return exercise }
            let targets = targets(exercise, own: own?.exercises[index], kind: kind(templates[id]), last: last[id])
            return HevyRoutineExercise(
                index: exercise.index, title: exercise.title, notes: exercise.notes, exerciseTemplateID: id, supersetID: exercise.supersetID,
                restSeconds: exercise.restSeconds, sets: zip(exercise.sets ?? [], targets).map { set, target in
                    HevyRoutineSet(
                        index: set.index, type: set.type, weightKg: target.weightKilograms,
                        reps: set.plannedRepetitions == nil ? target.repetitions.map(Double.init) ?? set.reps : set.reps, repRange: set.repRange,
                        distanceMeters: set.distanceMeters, durationSeconds: set.durationSeconds, rpe: set.rpe, customMetric: set.customMetric)
                })
        }
        return HevyRoutine(id: routine.id, title: routine.title, folderID: routine.folderID, updatedAt: routine.updatedAt,
                           createdAt: routine.createdAt, exercises: exercises)
    }
}
