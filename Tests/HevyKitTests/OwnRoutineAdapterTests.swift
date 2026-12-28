import Foundation
import IronroadCore
import Testing

@testable import HevyKit

struct OwnRoutineAdapterTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000)

    private static func set(_ kilograms: Double? = nil, _ reps: Int? = nil, _ kind: String = "normal", seconds: Double? = nil,
                            metres: Double? = nil) -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: reps, durationSeconds: seconds, distanceMetres: metres)
    }

    private static func document(_ exercises: [RoutineDocument.Exercise], id: String = "hevy-1") -> RoutineDocument {
        RoutineDocument(id: id, title: "Push A", createdAt: at, exercises: exercises)
    }

    private static func exercise(_ id: String, _ sets: [LoggedSet], superset: Int? = nil) -> RoutineDocument.Exercise {
        .init(templateID: id, title: id, notes: "Slowly", restSeconds: 150, supersetID: superset, sets: sets.map { .init(set: $0) })
    }

    @Test("There and back again keeps the order, kinds, figures, rest, notes and supersets, and one done twice stays twice")
    func thereAndBack() {
        let first = Self.document([
            Self.exercise("press", [Self.set(40, 10, "warmup"), Self.set(80, 8), Self.set(80, 8, "failure"), Self.set(60, 12, "dropset")], superset: 1),
            Self.exercise("run", [Self.set(seconds: 20, metres: 100)], superset: 1),
            Self.exercise("plank", [Self.set(seconds: 60)]),
            Self.exercise("press", [Self.set(60, 12)]),
        ])
        let back = OwnRoutineAdapter.document(OwnRoutineAdapter.routine(first, last: [:]), at: Self.at)
        #expect(back.id == first.id && back.title == first.title && back.revision == 0)
        func parts(_ document: RoutineDocument) -> [[String]] {
            document.exercises.map { [$0.templateID, $0.title, "\($0.notes ?? "")", "\($0.restSeconds)", "\($0.supersetID ?? -1)", "\($0.sets.map(\.set))"] }
        }
        #expect(parts(back) == parts(first))
    }

    @Test("Whatever Hevy sent, the player's first change of it can be kept")
    func withinBounds() throws {
        let odd = HevyRoutineSet(type: .unrecognised("cluster"), weightKg: 4_000, reps: 5_000, distanceMeters: 0, durationSeconds: -4)
        let ranged = HevyRoutineSet(type: .normal, weightKg: 80, repRange: .init(start: 6, end: 10))
        let hevy = HevyRoutine(id: "hevy-1", title: String(repeating: "Leg day ", count: 20), exercises: (0..<45).map { _ in
            HevyRoutineExercise(title: "", exerciseTemplateID: "press", restSeconds: 900, sets: [ranged] + Array(repeating: odd, count: 34))
        } + [HevyRoutineExercise(title: "No ID", sets: [ranged])])
        let document = OwnRoutineAdapter.document(hevy, at: Self.at)
        let own = try document.ownVersion(at: Self.at).validated()
        #expect(own.exercises.count == 40 && own.exercises.flatMap(\.sets).count == 500 && own.exercises[0].restSeconds == 600)
        #expect(own.exercises[0].sets[0].set == Self.set(80, 6) && own.exercises[0].sets[1].set == Self.set())
    }

    @Test("The player's own stands in the place and folder of the one it came from; the others are first in no folder")
    func merged() throws {
        let hevy = HevyRoutineLibrary(
            routines: [HevyRoutine(id: "a", title: "A", folderID: 7), HevyRoutine(id: "b", title: "B", folderID: 7), HevyRoutine(id: "c", title: "C")],
            folders: [.init(id: 7, index: 0, title: "Split"), .init(id: 8, index: 1, title: "Empty")], fetchedAt: Self.at)
        let own = [HevyRoutine(id: "ir-new", title: "New"), HevyRoutine(id: "ir-a", title: "My A"), HevyRoutine(id: "ir-lost", title: "Lost")]
        let sources = ["a": "ir-a", "gone": "ir-lost"]
        let merged = try #require(OwnRoutineAdapter.merged(hevy: hevy, own: own, sources: sources, at: Self.at))
        #expect(merged.folders.map(\.id) == [7, 8, nil])
        #expect(merged.folders.map { $0.routines.map { $0.title } } == [["My A", "B"], [], ["New", "Lost", "C"]])
        #expect(OwnRoutineAdapter.find("a", in: merged, sources: sources)?.routine.title == "My A")
        #expect(OwnRoutineAdapter.find("a", in: merged, sources: sources)?.folder.title == "Split")
        #expect(OwnRoutineAdapter.find("ir-new", in: merged, sources: sources)?.routine.title == "New")
        #expect(OwnRoutineAdapter.find("nobody", in: merged, sources: sources) == nil)
        #expect(OwnRoutineAdapter.merged(hevy: nil, own: [], sources: [:], at: Self.at) == nil)
        #expect(OwnRoutineAdapter.merged(hevy: nil, own: own, sources: [:], at: Self.at)?.routineCount == 3)
    }
}
