import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The list of exercises, in words")
struct ExerciseListPresentationTests {
    private static let now = Date(timeIntervalSince1970: 1_798_394_400)
    private static var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private static func listing(_ id: String, _ kind: LiftEntryKind = .weighted, last: TrainExerciseListing.Last? = nil) -> TrainExerciseListing {
        TrainExerciseListing(id: id, title: id, entryKind: kind, mainSkills: [.chest], otherSkills: [.triceps], last: last)
    }

    private static func workout(_ ids: [String]) throws -> LiveWorkout {
        var workout = LiveWorkout(title: "W", player: TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 82, energyMultiplier: 1, trainingMultiplier: nil,
            comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []), id: UUID(), at: now)
        try workout.add(ids.map { listing($0) })
        return workout
    }

    @Test("Each kind says its best in its own words", arguments: [
        (.weighted, 65, 10, nil, nil, "Last time 65 kg × 10"), (.weighted, 81.25, 5, nil, nil, "Last time 81.25 kg × 5"),
        (.bodyweight, nil, 8, nil, nil, "Last time 8 reps"), (.weightedBodyweight, 10, 8, nil, nil, "Last time 10 kg added × 8"),
        (.weightedBodyweight, 0, 1, nil, nil, "Last time 1 rep"), (.assisted, 20, 8, nil, nil, "Last time 20 kg of help × 8"),
        (.timed, nil, nil, 45, nil, "Last time 0:45"), (.distance, nil, nil, 300, 1_200, "Last time 1.2 km"), (.distance, nil, nil, 60, 400, "Last time 400 m"),
        (.timed, nil, nil, nil, nil, "Last done 12 May"),
    ] as [(LiftEntryKind, Double?, Int?, Double?, Double?, String)])
    func lines(kind: LiftEntryKind, kilograms: Double?, count: Int?, seconds: Double?, metres: Double?, words: String) throws {
        let day = try #require(Self.london.date(from: DateComponents(year: 2026, month: 5, day: 12, hour: 18)))
        let set = LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: count, durationSeconds: seconds, distanceMetres: metres)
        let list = ExerciseListPresentation(choice: .add, workout: try Self.workout([]), exercises: [])
        #expect(list.line(Self.listing("a", kind, last: .init(at: day, sets: [set])), calendar: Self.london) == words)
    }

    @Test("One never done is new, and a year ago says its year")
    func newAndOld() throws {
        let list = ExerciseListPresentation(choice: .add, workout: try Self.workout([]), exercises: [])
        #expect(list.line(Self.listing("a")) == "New to you")
        let old = try #require(Self.london.date(from: DateComponents(year: 2024, month: 5, day: 12, hour: 18)))
        #expect(list.line(Self.listing("a", last: .init(at: old)), calendar: Self.london) == "Last done 12 May 2024")
    }

    @Test("A swap offers what works the same, and says what comes later today")
    func swap() throws {
        var workout = try Self.workout(["bench", "incline"])
        let all = ["bench", "incline", "fly"].map { Self.listing($0) }
        let list = ExerciseListPresentation(choice: .swap(workout.blocks[0].id), workout: workout, exercises: all)
        #expect(list.alike.map(\.id) == ["fly", "incline"] && list.skills == [.chest, .triceps] && list.canRemove)
        #expect(list.line(all[1]) == "Later today: do it now" && list.line(all[2]) == "New to you")
        #expect(list.matching("", skill: nil).map(\.id) == ["fly", "incline"])
        try workout.log(.repetitions(8), at: Self.now)
        #expect(!ExerciseListPresentation(choice: .swap(workout.blocks[0].id), workout: workout, exercises: all).canRemove)
    }

    @Test("A swap offers four at the most, and a finished exercise says its sets")
    func fourAtMost() throws {
        var workout = try Self.workout(["bench", "row"])
        func list() -> ExerciseListPresentation {
            ExerciseListPresentation(choice: .swap(workout.blocks[0].id), workout: workout, exercises: ["bench", "a", "b", "c", "d", "e", "f"].map { Self.listing($0) })
        }
        #expect(list().alike.map(\.id) == ["a", "b", "c", "d"] && list().matching("", skill: nil).count == 6 && list().leavingLine == "Set 1 of 3")
        for _ in 0..<3 { try workout.log(.repetitions(8), at: Self.now) }
        #expect(list().leavingLine == "3 sets" && !list().canRemove)
    }

    @Test("One with sets still to do is not added again, and one that is done can be")
    func alreadyHere() throws {
        var workout = try Self.workout(["bench"])
        func state() -> ExerciseListPresentation.State {
            ExerciseListPresentation(choice: .add, workout: workout, exercises: []).state(Self.listing("bench"))
        }
        #expect(state() == .alreadyHere)
        while workout.current != nil { try workout.log(.repetitions(8), at: Self.now) }
        #expect(state() == .open)
    }

    @Test("Only the equipment there is something for has a button, and it leaves the rest out")
    func equipment() {
        let marks: [(String, String?)] = [("row", "CB"), ("squat", "BB"), ("mine", nil), ("curl", "BB")]
        let all = marks.map { id, mark in
            TrainExerciseListing(id: id, title: id, mark: mark, entryKind: .weighted, mainSkills: [.back])
        }
        let list = ExerciseListPresentation(choice: .only, workout: nil, exercises: all)
        #expect(list.equipment == [.barbell, .cable])
        #expect(list.matching("", skill: nil, equipment: .barbell).map(\.id) == ["curl", "squat"])
        #expect(list.matching("", skill: nil).count == 4)
    }

    @Test("Taking out the first of three numbers the others again")
    func order() {
        let chosen = ["a", "b", "c"].reduce([]) { ExerciseListPresentation.toggled($1, in: $0) }
        #expect(ExerciseListPresentation.toggled("a", in: chosen) == ["b", "c"])
        #expect(ExerciseListPresentation.toggled("a", in: ["b", "c"]) == ["b", "c", "a"])
    }
}
