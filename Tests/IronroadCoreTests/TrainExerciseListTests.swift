import Foundation
import Testing

@testable import IronroadCore

@Suite("The list of exercises")
struct TrainExerciseListTests {
    private static let now = Date(timeIntervalSince1970: 1_798_394_640)

    private static func listing(_ id: String, _ title: String? = nil, movement: String? = nil, _ kind: LiftEntryKind = .weighted,
                                main: [Skill] = [.chest], doneDaysAgo: Double? = nil) -> TrainExerciseListing {
        TrainExerciseListing(id: id, title: title ?? id, movement: movement, entryKind: kind, mainSkills: main,
                             last: doneDaysAgo.map { .init(at: now.addingTimeInterval(-$0 * 86_400)) })
    }

    @Test("A swap offers the same movement, then what was done before, then what shares most, then by name")
    func same() {
        let current = Self.listing("bench", movement: "bench-press", main: [.chest, .triceps])
        let all = [
            Self.listing("b new", main: [.chest]), Self.listing("A new", main: [.chest]), Self.listing("shares two", main: [.triceps, .chest]),
            Self.listing("done long ago", doneDaysAgo: 40), Self.listing("done lately", doneDaysAgo: 3), current,
            Self.listing("same with dumbbells", movement: "bench-press"), Self.listing("row", main: [.back], doneDaysAgo: 1),
            Self.listing("press hold", .timed, main: [.chest], doneDaysAgo: 1),
        ]
        #expect(TrainExerciseOrder.same(as: current, in: all).map(\.id)
            == ["same with dumbbells", "done lately", "done long ago", "shares two", "A new", "b new"])
        #expect(TrainExerciseOrder.same(as: Self.listing("press hold 2", .timed), in: all).map(\.id) == ["press hold"])
        #expect(TrainExerciseOrder.same(as: Self.listing("neck", main: []), in: all).isEmpty)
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

    @Test("The last time's best set, by what the exercise is counted in, and never a warm-up", arguments: [
        (.weighted, .init(kind: "normal", weightKilograms: 65, repetitions: 10)), (.assisted, .init(kind: "normal", weightKilograms: 60, repetitions: 12)),
        (.bodyweight, .init(kind: "normal", weightKilograms: 60, repetitions: 12)),
    ] as [(LiftEntryKind, LoggedSet)])
    func last(kind: LiftEntryKind, best: LoggedSet) {
        let sets = [LoggedSet(kind: "warmup", weightKilograms: 90, repetitions: 20), .init(kind: "normal", weightKilograms: 65, repetitions: 8),
                    .init(kind: "failure", weightKilograms: 65, repetitions: 10), .init(kind: "normal", weightKilograms: 60, repetitions: 12)]
        let last = TrainExerciseListing.Last(at: Self.now, sets: sets, kind: kind)
        #expect(last.weightKilograms == best.weightKilograms && last.repetitions == best.repetitions)
        let onlyWarmUp = TrainExerciseListing.Last(at: Self.now, sets: [sets[0]], kind: kind)
        #expect(onlyWarmUp == .init(at: Self.now))
    }

    @Test("A skill this app does not know loses nothing but itself")
    func newerSkill() throws {
        let sent = #"{"id":"a","title":"A","entryKind":"weighted","main":["chest","wings"],"other":[]}"#
        #expect(try JSONDecoder().decode(TrainExerciseListing.self, from: Data(sent.utf8)).mainSkills == [.chest])
    }
}
