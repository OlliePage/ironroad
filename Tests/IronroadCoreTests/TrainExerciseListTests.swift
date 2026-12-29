import Foundation
import Testing

@testable import IronroadCore

@Suite("The list of exercises")
struct TrainExerciseListTests {
    private static let now = Date(timeIntervalSince1970: 1_798_394_640)

    private static func listing(_ id: String, _ title: String? = nil, movement: String? = nil, mark: String? = nil, _ kind: LiftEntryKind = .weighted,
                                main: [Skill] = [.chest], doneDaysAgo: Double? = nil, madeDaysAgo: Double? = nil) -> TrainExerciseListing {
        TrainExerciseListing(id: id, title: title ?? id, movement: movement, mark: mark, entryKind: kind, mainSkills: main,
                             last: doneDaysAgo.map { .init(at: now.addingTimeInterval(-$0 * 86_400)) },
                             madeAt: madeDaysAgo.map { now.addingTimeInterval(-$0 * 86_400) })
    }

    @Test("A swap offers the same movement, then what shares most, then what was done before, then by name")
    func same() {
        let current = Self.listing("bench", movement: "bench-press", main: [.chest, .triceps])
        let all = [
            Self.listing("b new", main: [.chest]), Self.listing("A new", main: [.chest]), Self.listing("shares two", main: [.triceps, .chest]),
            Self.listing("done long ago", doneDaysAgo: 40), Self.listing("done lately", doneDaysAgo: 3), current,
            Self.listing("same with dumbbells", movement: "bench-press"), Self.listing("row", main: [.back], doneDaysAgo: 1),
            Self.listing("press hold", nil, .timed, main: [.chest], doneDaysAgo: 1),
        ]
        #expect(TrainExerciseOrder.same(as: current, in: all).map(\.id)
            == ["same with dumbbells", "shares two", "done lately", "done long ago", "A new", "b new"])
        #expect(TrainExerciseOrder.same(as: Self.listing("press hold 2", nil, .timed), in: all).map(\.id) == ["press hold"])
        #expect(TrainExerciseOrder.same(as: Self.listing("neck", main: []), in: all).isEmpty)
    }

    @Test("The lesser muscles count as well, so that a press comes before a fly done yesterday")
    func lesserMuscles() {
        func one(_ id: String, _ others: [Skill], doneDaysAgo: Double? = nil) -> TrainExerciseListing {
            TrainExerciseListing(id: id, title: id, entryKind: .weighted, mainSkills: [.chest], otherSkills: others,
                                 last: doneDaysAgo.map { .init(at: Self.now.addingTimeInterval(-$0 * 86_400)) })
        }
        let all = [one("fly", [.shoulders], doneDaysAgo: 1), one("floor press", [.triceps, .shoulders]), one("machine", [.triceps, .shoulders], doneDaysAgo: 9)]
        #expect(TrainExerciseOrder.same(as: one("bench", [.triceps, .shoulders]), in: all).map(\.id) == ["machine", "floor press", "fly"])
        // Only a main muscle in common makes it one of them.
        #expect(TrainExerciseOrder.same(as: Self.listing("pushdown", main: [.triceps]), in: all).isEmpty)
    }

    @Test("A search finds every word anywhere, whatever its case or accents")
    func search() {
        let all = [Self.listing("1", "Incline Press Machine"), Self.listing("2", "Développé Press", doneDaysAgo: 2),
                   Self.listing("3", "Bench Press", doneDaysAgo: 1), Self.listing("4", "Row", main: [.back])]
        #expect(TrainExerciseOrder.matching("press  INCLINE", in: all).map(\.id) == ["1"])
        #expect(TrainExerciseOrder.matching("developpe", in: all).map(\.id) == ["2"])
        #expect(TrainExerciseOrder.matching("", in: all).map(\.id) == ["3", "2", "1", "4"])
        #expect(TrainExerciseOrder.matching("", skill: .back, in: all).map(\.id) == ["4"])
    }

    @Test("A search finds by equipment and by main muscle too, and of those never done the ones with it in their name come first")
    func searchByKit() {
        let all = [
            Self.listing("front", "Front Squat", mark: "BB", main: [.quads]), Self.listing("squat", "Squat (Barbell)", mark: "BB", main: [.quads]),
            Self.listing("trap", "Deadlift (Trap bar)", mark: "TB", main: [.glutes, .hamstrings]), Self.listing("fly", "Chest Fly (Dumbbell)", mark: "DB"),
            Self.listing("smith", "Bench Press (Smith Machine)", mark: "SM", doneDaysAgo: 2), Self.listing("cable", "Face Pull", mark: "CB", main: [.shoulders]),
            Self.listing("push", "Push Up", mark: "BW", .bodyweight), Self.listing("run", "Running", mark: "BW", .distance, main: []),
        ]
        func found(_ search: String) -> [String] { TrainExerciseOrder.matching(search, in: all).map(\.id) }
        #expect(found("barbell") == ["squat", "trap", "front"])
        #expect(found("Barbell quads") == ["front", "squat"])
        #expect(found("legs") == ["trap", "front", "squat"])
        // The one done before comes first, as ever, then the one that is named so.
        #expect(found("chest") == ["smith", "fly", "push"])
        #expect(found("body weight") == ["push"] && found("bodyweight") == ["push"])
        // Only the start of a word counts there, or "ab" would find every cable.
        #expect(found("ab").isEmpty)
    }

    @Test("Muscle and equipment together leave what is both, and every kind of equipment has a button", arguments: [
        ("BB", .weighted, [.quads], .barbell), ("EZ", .weighted, [.biceps], .barbell), ("SM", .weighted, [.chest], .machine),
        ("WT", .weightedBodyweight, [.back], .bodyweight), ("WT", .weighted, [.quads], .other), ("SU", .bodyweight, [.back], .other),
        ("BW", .timed, [.core], .bodyweight), ("BW", .distance, [], nil), ("BW", .timed, [.endurance], nil), (nil, .weighted, [.chest], nil),
    ] as [(String?, LiftEntryKind, [Skill], ExerciseEquipment?)])
    func equipment(mark: String?, kind: LiftEntryKind, main: [Skill], equipment: ExerciseEquipment?) {
        let one = Self.listing("one", mark: mark, kind, main: main)
        #expect(one.equipment == equipment)
        for skill in Skill.allCases {
            for kit in ExerciseEquipment.allCases {
                #expect(TrainExerciseOrder.matching("", skill: skill, equipment: kit, in: [one]).count == (main.contains(skill) && kit == equipment ? 1 : 0))
            }
        }
    }

    @Test("One just made stands first, and below what has been done since")
    func own() {
        let bench = Self.listing("bench"), made = Self.listing("mine", madeDaysAgo: 2)
        let all = [bench, Self.listing("done before", doneDaysAgo: 5), Self.listing("done since", doneDaysAgo: 1), made]
        #expect(TrainExerciseOrder.matching("", in: all).map(\.id) == ["done since", "mine", "done before", "bench"])
        #expect(TrainExerciseOrder.same(as: bench, in: all).map(\.id) == ["done since", "mine", "done before"])
        // Once done, that day counts and not the day it was made.
        #expect(TrainExerciseOrder.matching("", in: [Self.listing("older", doneDaysAgo: 4, madeDaysAgo: 1), all[1], Self.listing("newer", doneDaysAgo: 3)])
            .map(\.id) == ["newer", "older", "done before"])
    }

    @Test("The last time's best set, by what the exercise is counted in, and never a warm-up", arguments: [
        (.weighted, .init(kind: "failure", weightKilograms: 65, repetitions: 10)), (.assisted, .init(kind: "normal", weightKilograms: 60, repetitions: 12)),
        (.bodyweight, .init(kind: "normal", weightKilograms: 60, repetitions: 12)),
    ] as [(LiftEntryKind, LoggedSet)])
    func last(kind: LiftEntryKind, best: LoggedSet) {
        let sets = [LoggedSet(kind: "warmup", weightKilograms: 90, repetitions: 20), .init(kind: "normal", weightKilograms: 65, repetitions: 8),
                    .init(kind: "failure", weightKilograms: 65, repetitions: 10), .init(kind: "normal", weightKilograms: 60, repetitions: 12)]
        func listing(_ sets: [LoggedSet]) -> TrainExerciseListing {
            TrainExerciseListing(id: "a", title: "A", entryKind: kind, mainSkills: [], last: .init(at: Self.now, sets: sets))
        }
        #expect(listing(sets).lastBest == best && listing([sets[0]]).lastBest == nil)
    }

    @Test("A skill this app does not know loses nothing but itself")
    func newerSkill() throws {
        let sent = #"{"id":"a","title":"A","entryKind":"weighted","main":["chest","wings"],"other":[]}"#
        #expect(try JSONDecoder().decode(TrainExerciseListing.self, from: Data(sent.utf8)).mainSkills == [.chest])
    }
}
