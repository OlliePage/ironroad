import Foundation
import IronroadCore
import Testing

@testable import HevyKit

/// The sets START begins with are the ones planning prices.
struct OfferedSetsTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000)
    private static let templates = Dictionary<String, HevyExerciseTemplate>(uniqueKeysWithValues: [("BENCH", "weight_reps"), ("PLANK", "duration"), ("RUN", "distance_duration")].map {
        ($0, HevyExerciseTemplate(id: $0, title: $0, type: $1, primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: false))
    })

    private static func routine(_ id: String, _ sets: [HevyRoutineSet]) -> HevyRoutine {
        HevyRoutine(id: "push", title: "Push", updatedAt: "one", exercises: [HevyRoutineExercise(title: id, exerciseTemplateID: id, sets: sets)])
    }

    private static func offered(_ routine: HevyRoutine, own: RoutineDocument? = nil, last: [LoggedSet] = []) -> [HevyRoutineSet] {
        let id = routine.exercises?.first?.exerciseTemplateID ?? ""
        let offered = OfferedSets.offered(routine, own: own, templates: templates, last: last.isEmpty ? [:] : [id: (last, at)])
        #expect(offered.id == routine.id && offered.revision == routine.revision && offered.title == routine.title)
        return offered.exercises?.first?.sets ?? []
    }

    @Test("Last time's weight, set for set, and Hevy's own for a lift never done")
    func weights() {
        let routine = Self.routine("BENCH", [.init(type: .warmup, weightKg: 40, reps: 10), .init(type: .normal, weightKg: 80, reps: 8)])
        #expect(Self.offered(routine).map(\.weightKg) == [40, 80])
        let last = [LoggedSet(kind: "warmup", weightKilograms: 45, repetitions: 10), LoggedSet(kind: "normal", weightKilograms: 90, repetitions: 5)]
        let offered = Self.offered(routine, last: last)
        #expect(offered.map(\.weightKg) == [45, 90] && offered.map(\.reps) == [10, 8] && offered.map(\.type) == [.warmup, .normal])
    }

    @Test("A range of repetitions stays a range, and only a set with none is given some")
    func aRangeOfRepetitionsStays() {
        let ranged = Self.offered(Self.routine("BENCH", [.init(type: .normal, weightKg: 80, repRange: .init(start: 8, end: 10))]))
        #expect(ranged[0].reps == nil && ranged[0].repRange?.end == 10 && ranged[0].plannedRepetitions == 8)
        let none = Self.routine("BENCH", [.init(type: .normal, weightKg: 80)])
        #expect(Self.offered(none)[0].reps == 8)
        #expect(Self.offered(none, last: [LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 5)])[0].reps == 5)
    }

    @Test("A hold keeps its seconds and a run its distance, with no repetitions of their own")
    func holdsAndRuns() {
        let hold = Self.offered(Self.routine("PLANK", [.init(type: .normal, durationSeconds: 60)]))
        #expect(hold == [.init(type: .normal, durationSeconds: 60)])
        let run = Self.offered(Self.routine("RUN", [.init(type: .normal, distanceMeters: 5_000, durationSeconds: 1_500)]))
        #expect(run == [.init(type: .normal, distanceMeters: 5_000, durationSeconds: 1_500)])
    }

    @Test("A weight typed on the player's own page comes before last time's until the lift is done again")
    func typedWeights() {
        var document = RoutineDocument(id: RoutineDocument.newID(), title: "Mine", createdAt: Self.at, exercises: [
            .init(templateID: "BENCH", title: "Bench", notes: nil, restSeconds: 90, supersetID: nil,
                  sets: [.init(set: LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8))]),
        ])
        let last = [LoggedSet(kind: "normal", weightKilograms: 85, repetitions: 8)]
        #expect(Self.offered(OwnRoutineAdapter.routine(document), own: document, last: last)[0].weightKg == 85)
        for (typedAt, expected) in [(Self.at.addingTimeInterval(60), 100.0), (Self.at.addingTimeInterval(-60), 85)] {
            document.exercises[0] = RoutineEdits.change(.weight(100), set: document.exercises[0].sets[0].id, in: document.exercises[0], at: typedAt)
            #expect(Self.offered(OwnRoutineAdapter.routine(document), own: document, last: last)[0].weightKg == expected)
        }
    }

    @Test("An exercise nobody can look up is offered as a weight and repetitions")
    func unknownExercise() {
        let routine = HevyRoutine(id: "x", title: "X", exercises: [
            HevyRoutineExercise(title: "No ID", sets: [.init(type: .normal, weightKg: 20)]),
            HevyRoutineExercise(title: "Odd", exerciseTemplateID: "ODD", sets: [.init(type: .normal, weightKg: 20)]),
        ])
        let offered = OfferedSets.offered(routine, own: nil, templates: [:], last: [:]).exercises ?? []
        #expect(offered[0] == routine.exercises?[0] && offered[1].sets?[0].reps == 8)
    }
}
