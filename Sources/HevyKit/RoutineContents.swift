import Foundation
import IronroadCore

/// What counts as a change to a routine: everything in it but its weights, for
/// START offers the weight last lifted; the names of its exercises, which
/// follow the exercise; and any numbers given to it or to a part of it.
public struct RoutineContents: Equatable, Sendable {
    private struct Exercise: Equatable, Sendable {
        let templateID: String
        let notes: String?
        let restSeconds: Int
        /// The places of those done together with it, itself among them.
        let superset: [Int]?
        let sets: [LoggedSet]
    }

    private let title: String
    private let exercises: [Exercise]

    public init(_ document: RoutineDocument) {
        let together = Dictionary(grouping: document.exercises.indices.filter { document.exercises[$0].supersetID != nil },
                                  by: { document.exercises[$0].supersetID })
        title = document.title
        exercises = document.exercises.map { exercise in
            let partners = exercise.supersetID.flatMap { together[$0] } ?? []
            return Exercise(
                templateID: exercise.templateID, notes: exercise.notes.flatMap { $0.isEmpty ? nil : $0 }, restSeconds: exercise.restSeconds,
                superset: partners.count > 1 ? partners : nil,
                sets: exercise.sets.map { planned in
                    LoggedSet(kind: planned.set.kind, repetitions: planned.set.repetitions, durationSeconds: planned.set.durationSeconds,
                              distanceMetres: planned.set.distanceMetres)
                })
        }
    }

    /// Hevy's own is brought within the same bounds as the player's first change
    /// of it, so that the two can be compared.
    public init(_ routine: HevyRoutine) {
        self.init(OwnRoutineAdapter.document(routine, at: .distantPast))
    }
}
