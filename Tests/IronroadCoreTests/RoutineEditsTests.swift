import Foundation
import Testing

@testable import IronroadCore

struct RoutineEditsTests {
    private static let at = Date(timeIntervalSince1970: 1_798_000_000)

    private static func set(_ kilograms: Double?, _ reps: Int? = 8, _ kind: String = "normal") -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: reps)
    }

    private static func exercise(_ sets: [LoggedSet], rest: Int = 120) -> RoutineDocument.Exercise {
        .init(templateID: "press", title: "Press", restSeconds: rest, sets: sets.map { .init(set: $0) })
    }

    @Test("A new weight goes on to the later sets that still held the old one")
    func carryDown() {
        let four = Self.exercise([Self.set(80, 8, "warmup"), Self.set(80), Self.set(80), Self.set(80), Self.set(70)])
        let first = RoutineEdits.change(.weight(85), set: four.sets[1].id, in: four, at: Self.at)
        #expect(first.sets.map(\.set.weightKilograms) == [80, 85, 85, 85, 70])
        #expect(first.sets.map { $0.weightTypedAt != nil } == [false, true, true, true, false])
        let second = RoutineEdits.change(.repetitions(5), set: four.sets[2].id, in: first, at: Self.at)
        #expect(second.sets.map(\.set.repetitions) == [8, 8, 5, 5, 5])
        #expect(second.sets.map(\.set.weightKilograms) == [80, 85, 85, 85, 70])
        let kind = RoutineEdits.change(.kind("failure"), set: four.sets[1].id, in: four, at: Self.at)
        #expect(kind.sets.map(\.set.kind) == ["warmup", "failure", "normal", "normal", "normal"])
        let none = Self.exercise([Self.set(nil), Self.set(nil)])
        #expect(RoutineEdits.change(.weight(20), set: none.sets[0].id, in: none, at: Self.at).sets.map(\.set.weightKilograms) == [20, 20])
    }

    @Test("A routine nobody named is called after what it trains")
    func names() {
        for (skills, name): ([Skill?], String) in [
            ([.chest, .chest, .shoulders, .triceps], "Chest, Shoulders and Triceps"), ([.back, .chest, .chest], "Chest and Back"),
            ([.chest, .back, .quads, .glutes], "Full Body"), ([nil, .core], "Core"), ([nil], "New routine"), ([], "New routine"),
        ] {
            #expect(RoutineEdits.name(mainSkills: skills) == name)
        }
    }

    @Test("An exercise comes in as it was last time, or as three sets to begin with")
    func filledIn() {
        let fresh = RoutineEdits.filledIn(templateID: "press", title: "Press", entry: .weighted, last: [], rest: nil)
        #expect(fresh.sets.map(\.set) == Array(repeating: Self.set(nil, 10), count: 3) && fresh.restSeconds == 120)
        let last = [Self.set(40, 10, "warmup"), Self.set(80), Self.set(80), Self.set(80)]
        let known = RoutineEdits.filledIn(templateID: "press", title: "Press", entry: .weighted, last: last, rest: 150)
        #expect(known.sets.map(\.set) == last && known.restSeconds == 150)
        let hold = RoutineEdits.filledIn(templateID: "plank", title: "Plank", entry: .timed, last: [], rest: nil)
        #expect(hold.sets.map(\.set.durationSeconds) == [30, 30, 30])
        #expect(RoutineEdits.filledIn(templateID: "run", title: "Run", entry: .distance, last: [], rest: nil).sets.map(\.set)
            == [LoggedSet(kind: "normal")])
    }

    @Test("A weight typed on the page is offered until the exercise has been done since")
    func offered() {
        let routine = Self.exercise([Self.set(80), Self.set(80)]), last = [Self.set(82.5), Self.set(82.5)]
        #expect(RoutineEdits.offered(routine.sets, last: last, lastDoneAt: Self.at) == [82.5, 82.5])
        let typed = RoutineEdits.change(.weight(85), set: routine.sets[0].id, in: routine, at: Self.at.addingTimeInterval(60))
        #expect(RoutineEdits.offered(typed.sets, last: last, lastDoneAt: Self.at) == [85, 85])
        #expect(RoutineEdits.offered(typed.sets, last: last, lastDoneAt: Self.at.addingTimeInterval(120)) == [82.5, 82.5])
        #expect(RoutineEdits.offered(typed.sets, last: [], lastDoneAt: nil) == [85, 85])
    }

    @Test("How long: the middle of the last three times, or the sets and their rests")
    func minutes() {
        #expect(StarterRoutines.all.map { RoutineEdits.minutes($0.document(at: Self.at).exercises, recentSeconds: []) } == [38, 33, 42])
        #expect(RoutineEdits.minutes([], recentSeconds: [38 * 60, 52 * 60, 50 * 60]) == 50)
        let hold = Self.exercise([LoggedSet(kind: "normal", durationSeconds: 60)], rest: 60)
        #expect(RoutineEdits.minutes([hold], recentSeconds: []) == 2)
        #expect(RoutineEdits.minutes([hold, Self.exercise([LoggedSet(kind: "normal")])], recentSeconds: []) == nil)
        #expect(RoutineEdits.minutes([], recentSeconds: []) == nil)
    }

    @Test("Every ready-made routine is of exercises the app knows by name, thirteen sets each")
    func starters() {
        for starter in StarterRoutines.all {
            let document = starter.document(at: Self.at)
            #expect(document.exercises.count == 4 && document.exercises.flatMap(\.sets).count == 13)
            #expect(document.exercises.allSatisfy { CanonicalLiftMovements.entry(for: $0.templateID)?.capturedTitle == $0.title })
        }
    }
}
