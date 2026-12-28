import Foundation
import Testing

@testable import IronroadCore

private func best(_ kilograms: Double) -> LoggedSet { LoggedSet(kind: "normal", weightKilograms: kilograms, repetitions: 8) }

struct RestLineTests {
    private static let facts: [RestFact] = [
        .init(id: "t1", muscle: .triceps, text: "One."), .init(id: "any", muscle: nil, text: "Any."),
        .init(id: "c1", muscle: .chest, text: "Chest."), .init(id: "t2", muscle: .triceps, text: "Two."),
        .init(id: "t3", muscle: .triceps, text: "Three."),
    ]

    /// The IDs in the order they come, until nothing is left.
    private func order(note: String? = nil, history: [RestLine] = [], muscles: [Skill], day: Int = 0) -> [String] {
        var shown: [String] = []
        while let line = RestLine.choose(note: note, history: history, muscles: muscles, facts: Self.facts, shown: Set(shown), day: day),
              shown.count < 9 { shown.append(line.id) }
        return shown
    }

    @Test("A note, the player's history, the main muscles, then any, and never one twice")
    func theOrder() {
        #expect(order(note: "Elbows in.\n  Slow.", history: [.init(id: "h", kind: .history, text: "A year ago.")], muscles: [.chest, .triceps])
            == ["note:Elbows in. Slow.", "h", "c1", "t1", "t2", "t3", "any"])
        #expect(RestLine.choose(note: "Elbows in.\n  Slow.", muscles: [], facts: [], shown: [], day: 0)?.text == "Elbows in. Slow.")
        // Another day begins further along.
        #expect(order(muscles: [.triceps], day: 1) == ["t2", "t3", "t1", "any"])
        #expect(order(note: " \n ", muscles: []) == ["any"])
    }

    @Test("The line is about the next exercise and its main muscles, and the memory of it outlives an undo")
    func inAWorkout() throws {
        let six = Date(timeIntervalSince1970: 1_798_394_400), london = try #require(TimeZone(identifier: "Europe/London"))
        let shares: [XPForecastScoringContextPayload.Share] = [.init(skill: "triceps", share: 0.9), .init(skill: "chest", share: 0.9),
                                                              .init(skill: "shoulders", share: 0.3)]
        let set = LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 8)
        let sample = TrainSample.start([.init("a", sets: 1)])
        func exercise(_ id: String, note: String?, rest: Int, sets: Int) -> TrainStartPayload.Exercise {
            .init(templateID: id, title: id, notes: note, supersetID: nil, restSeconds: rest, targets: Array(repeating: set, count: sets))
        }
        var workout = LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "r", title: "Push",
            exercises: [exercise("a", note: "Not this one.", rest: 90, sets: 1), exercise("b", note: "Elbows in.", rest: 44, sets: 1),
                        exercise("c", note: nil, rest: 90, sets: 3)],
            figures: .init(player: sample.figures.player, exercises: [
                .init(templateID: "c", title: "c", entryKind: .weighted, shares: shares)]), lastXP: nil), id: UUID(), at: six)
        func log(_ minute: Double) throws {
            try workout.log(.repetitions(8), at: six + minute * 60)
            workout.chooseRestLine(facts: Self.facts, timeZone: london)
        }
        try log(0)
        #expect(workout.restLine?.text == "Elbows in.")
        // A rest of 44 seconds has none, and does not keep the last one's.
        try log(2)
        #expect(workout.rest != nil && workout.restLine == nil)
        // The day is 20,814 days after the first of 1970: one chest fact, and the first of three triceps ones.
        try log(4)
        #expect(workout.restLine?.id == "c1")
        workout.undoLast(in: workout.blocks[2].id)
        workout.chooseRestLine(facts: Self.facts, timeZone: london)
        #expect(workout.restLine == nil)
        try log(5)
        #expect(workout.restLine?.id == "t1")
        #expect(workout.linesShown == ["note:Elbows in.", "c1", "t1"])
    }

    @Test("The player's own past, by the days since and by what the last time was", arguments: [
        (365, 62.5, .yearAgo(best(62.5), isToday: true)), (363, 62.5, .yearAgo(best(62.5), isToday: false)), (369, 62.5, .longGap(days: 369)),
        (365, nil, .longGap(days: 365)), (28, 80, .longGap(days: 28)), (27, 80, .lastTime(best(80))), (3, nil, nil),
    ] as [(Int, Double?, RestHistory?)])
    func ownPast(days: Int, kilograms: Double?, expected: RestHistory?) throws {
        let workout = try Self.workout(doneDaysAgo: days, kilograms: kilograms)
        #expect(workout.restHistory(of: workout.blocks[0], timeZone: .gmt) == expected)
    }

    @Test("It is said once of an exercise, before any fact, and a long gap only before its first set")
    func ownPastInAWorkout() throws {
        var workout = try Self.workout(doneDaysAgo: 43, kilograms: 80)
        #expect(workout.restHistory(of: workout.blocks[0], timeZone: .gmt) == .longGap(days: 43))
        func rest(_ minute: Double) throws -> RestLine? {
            try workout.log(.repetitions(8), at: Self.six + minute * 60)
            workout.chooseRestLine(facts: Self.facts, timeZone: .gmt) { $0 == .lastTime(best(80)) ? "Last time." : "Not this." }
            return workout.restLine
        }
        #expect(try rest(0) == RestLine(id: "history:a", kind: .history, text: "Last time."))
        #expect(try rest(3)?.id == "any")
        #expect(try rest(6) == nil)
    }

    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    /// One lift of five sets, last done so long ago: a warm-up, a set of eight and a lighter one.
    private static func workout(doneDaysAgo days: Int, kilograms: Double?) throws -> LiveWorkout {
        let last = kilograms.map { [LoggedSet(kind: "warmup", weightKilograms: 100, repetitions: 5), best($0), best($0 - 20)] } ?? []
        let sample = TrainSample.start([.init("a", sets: 5, rest: 90, kilograms: 80)])
        let figures = TrainExerciseFigures(templateID: "a", title: "a", entryKind: .weighted, shares: [], lastSets: last,
                                           lastDoneAt: six.addingTimeInterval(-Double(days) * 86_400))
        return LiveWorkout(TrainStartPayload(schemaVersion: 1, routineID: "r", title: "A", exercises: sample.exercises,
                                             figures: .init(player: sample.figures.player, exercises: [figures]), lastXP: nil), id: UUID(), at: six)
    }
}
