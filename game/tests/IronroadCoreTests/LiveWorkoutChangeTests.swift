import Foundation
import Testing

@testable import IronroadCore

@Suite("Another exercise in place of one, and more of them")
struct LiveWorkoutChangeTests {
    private func at(_ minutes: Double) -> Date { LiveWorkoutTests.six.addingTimeInterval(minutes * 60) }

    private static func set(_ kilograms: Double?, _ repetitions: Int?, _ kind: String = "normal") -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: repetitions)
    }

    private static func listing(_ id: String, _ kind: LiftEntryKind = .weighted, last: [LoggedSet]? = nil) -> TrainExerciseListing {
        TrainExerciseListing(id: id, title: id, entryKind: kind, mainSkills: [.chest], last: last.map { .init(at: LiveWorkoutTests.six, sets: $0) })
    }

    private func figures(_ id: String, rest: Int? = nil, last: [LoggedSet] = []) -> TrainExerciseFigures {
        TrainExerciseFigures(templateID: id, title: id, entryKind: .weighted, shares: [.init(skill: "chest", share: 1)], lastSets: last, restSeconds: rest)
    }

    @Test("Nothing logged: as many sets as were left, with its own last weights, in the same place")
    func swapWhole() throws {
        var workout = TrainSample.workout([.init("a", sets: 2), .init("bench", sets: 4, rest: 150, kilograms: 60), .init("c", sets: 1)])
        workout.setKind("warmup", .init(block: workout.blocks[1].id, row: workout.blocks[1].rows[0].id))
        let press = Self.listing("press", last: [Self.set(20, 12, "warmup"), Self.set(40, 12), Self.set(38, 11)])
        try workout.log(.repetitions(10), at: at(0))
        let rest = try #require(workout.rest)
        let outcome = try workout.swap(block: workout.blocks[1].id, for: press)
        #expect(outcome == .replaced(block: workout.blocks[1].id) && workout.blocks.map(\.templateID) == ["a", "press", "c"])
        #expect(workout.blocks[1].rows.map(\.set) == [Self.set(40, 12), Self.set(38, 11), Self.set(38, 11)])
        #expect(workout.current?.block == workout.blocks[1].id && workout.rest == rest)
        workout.price(figures("press", rest: 60))
        #expect(workout.blocks[1].restSeconds == 150 && workout.unpriced == nil)
        #expect(throws: LiveWorkoutError.cannotChange) { try workout.swap(block: UUID(), for: press) }
    }

    @Test("Part of it logged: those sets stay, and the rest are done with the other")
    func swapPartWay() throws {
        var workout = TrainSample.workout([.init("bench", sets: 3, kilograms: 60), .init("c", sets: 1)])
        let bench = workout.blocks[0].id
        try workout.log(.repetitions(10), at: at(0))
        guard case .split(done: bench, next: let next) = try workout.swap(block: bench, for: Self.listing("new")) else {
            Issue.record("It was not split")
            return
        }
        #expect(workout.blocks.map(\.templateID) == ["bench", "new", "c"] && workout.blocks.map(\.rows.count) == [1, 2, 1])
        #expect(workout.current?.block == next && workout.inHand == next)
        // Never done, so what it is to weigh is the player's to say.
        #expect(workout.blocks[1].rows.allSatisfy { $0.set == Self.set(nil, 10) })
        let sent = try #require(workout.submission(finishedAt: at(1), keepBoth: false))
        #expect(sent.exercises.map(\.templateID) == ["bench"])
    }

    @Test("From one that is finished the other comes next, with all of its last time, until the whole workout is done")
    func swapAFinishedOne() throws {
        var workout = TrainSample.workout([.init("bench", sets: 1, rest: 150, kilograms: 60), .init("c", sets: 1), .init("d", sets: 1)])
        let (bench, d) = (workout.blocks[0], workout.blocks[2])
        try workout.log(.repetitions(10), at: at(0))
        #expect(workout.canSwap(bench.id) && !workout.canSwap(UUID()))
        let last = [Self.set(20, 12, "warmup"), Self.set(40, 8), Self.set(40, 7)]
        guard case .split(done: bench.id, next: let next) = try workout.swap(block: bench.id, for: Self.listing("press", last: last)) else {
            Issue.record("It was not put after the finished one")
            return
        }
        #expect(workout.blocks.map(\.templateID) == ["bench", "press", "c", "d"] && workout.blocks[0].loggedCount == 1)
        #expect(workout.blocks[1].rows.map(\.set) == last && workout.blocks[1].restSeconds == 150 && workout.current?.block == next && workout.rest != nil)
        // One of later today only comes forward: the finished one has nothing to do in its place.
        #expect(try workout.swap(block: bench.id, for: Self.listing("d")) == .changedPlaces)
        #expect(workout.blocks.map(\.templateID) == ["bench", "press", "c", "d"] && workout.current?.block == d.id)
        while workout.current != nil { try workout.log(.repetitions(5), at: at(1)) }
        #expect(!workout.canSwap(bench.id))
        #expect(throws: LiveWorkoutError.cannotChange) { try workout.swap(block: bench.id, for: Self.listing("e")) }
    }

    @Test("One that comes later today changes places and keeps its sets")
    func laterToday() throws {
        var workout = TrainSample.workout([.init("a", sets: 3, superset: 1), .init("b", sets: 3, superset: 1), .init("c", sets: 2, kilograms: 30)])
        let (a, c) = (workout.blocks[0], workout.blocks[2])
        #expect(try workout.swap(block: a.id, for: Self.listing("c", last: [Self.set(99, 1)])) == .changedPlaces)
        #expect(workout.blocks.map(\.templateID) == ["c", "b", "a"] && workout.blocks.map(\.supersetID) == [1, 1, nil])
        #expect(workout.blocks[0].id == c.id && workout.blocks[0].rows == c.rows && workout.blocks[2].rows == a.rows)
        #expect(workout.current?.block == c.id && workout.unpriced == nil)
    }

    @Test("A superset goes on taking turns, from where it was")
    func supersetGoesOn() throws {
        var workout = TrainSample.workout([.init("a", sets: 3, superset: 1), .init("b", sets: 3, superset: 1)])
        try workout.log(.repetitions(10), at: at(0))
        try workout.log(.repetitions(10), at: at(1))
        try workout.swap(block: workout.blocks[0].id, for: Self.listing("new"))
        var turns: [String] = []
        while let current = workout.current, let block = workout.block(current.block) {
            turns.append(block.templateID)
            try workout.log(.repetitions(10), at: at(Double(turns.count) + 1))
        }
        #expect(turns == ["new", "b", "new", "b"])
    }

    @Test("A hold that is running ends and logs nothing")
    func swapEndsAHold() throws {
        var workout = TrainSample.workout([.init("plank", sets: 2, kind: .timed), .init("c", sets: 1)])
        workout.startHold(targetSeconds: 30, at: at(0))
        #expect(workout.hold != nil)
        try workout.swap(block: workout.blocks[0].id, for: Self.listing("side", .timed))
        #expect(workout.hold == nil && !workout.hasLoggedSets && workout.blocks[0].rows.allSatisfy { $0.set == LoggedSet(kind: "normal") })
    }

    @Test("Added at the end in the order chosen, with all of last time's sets, and the same one twice is two")
    func add() throws {
        var workout = TrainSample.workout([.init("a", sets: 1)])
        try workout.log(.repetitions(10), at: at(0))
        #expect(workout.current == nil)
        let last = [Self.set(20, 12, "warmup"), Self.set(40, 8)]
        let run = Self.listing("run", .distance, last: [LoggedSet(kind: "normal", durationSeconds: 300, distanceMetres: 1_000)])
        let added = try workout.add([Self.listing("z", last: last), run, Self.listing("a"), Self.listing("new", .timed)])
        #expect(workout.blocks.map(\.templateID) == ["a", "z", "run", "a", "new"] && added == workout.blocks.dropFirst().map(\.id))
        #expect(workout.blocks[1].rows.map(\.set) == last && workout.blocks[3].rows.map(\.set) == Array(repeating: Self.set(nil, 10), count: 3))
        #expect(workout.blocks[2].rows.map(\.set) == [LoggedSet(kind: "normal", distanceMetres: 1_000)])
        #expect(workout.blocks[4].rows.count == 3 && workout.current?.block == added[0] && workout.unpriced == ["z", "run", "new"])
        try workout.add([Self.listing("later")])
        #expect(workout.current?.block == added[0])
    }

    @Test("The forty-first is refused, and changes nothing")
    func noRoom() throws {
        var workout = TrainSample.workout((0..<39).map { .init("e\($0)", sets: 2) })
        try workout.log(.repetitions(10), at: at(0))
        let before = workout
        #expect(throws: LiveWorkoutError.noRoom) { try workout.add([Self.listing("x"), Self.listing("y")]) }
        #expect(workout == before)
        try workout.add([Self.listing("x")])
        #expect(throws: LiveWorkoutError.noRoom) { try workout.swap(block: workout.blocks[0].id, for: Self.listing("y")) }
        try workout.swap(block: workout.blocks[5].id, for: Self.listing("y"))
        #expect(workout.blocks.count == 40)
    }

    @Test("One with nothing logged can be taken out, and the workout goes on from there")
    func remove() throws {
        var workout = TrainSample.workout([.init("a", sets: 2), .init("b", sets: 1), .init("c", sets: 1)])
        try workout.log(.repetitions(10), at: at(0))
        #expect(throws: LiveWorkoutError.cannotChange) { try workout.remove(block: workout.blocks[0].id) }
        workout.bringForward(workout.blocks[1].id)
        try workout.remove(block: workout.blocks[1].id)
        #expect(workout.blocks.map(\.templateID) == ["a", "c"] && workout.current?.block == workout.blocks[1].id && workout.rest != nil)
        try workout.remove(block: workout.blocks[1].id)
        #expect(workout.current?.block == workout.blocks[0].id)
    }

    @Test("Figures that come later bring the XP and the rest, and change no set")
    func price() throws {
        var workout = TrainSample.workout([.init("a", sets: 1)])
        let last = [Self.set(40, 8)]
        try workout.add([Self.listing("new", last: last)])
        workout.bringForward(workout.blocks[1].id)
        workout.setWeight(42.5, try #require(workout.current))
        let rows = workout.blocks[1].rows
        workout.price(figures("a", rest: 5))
        #expect(workout.unpriced == ["new"] && workout.blocks[0].restSeconds == LiveWorkout.usualRest)
        workout.price(figures("new", rest: 90))
        #expect(workout.unpriced == nil && workout.blocks[1].rows == rows && workout.blocks[1].restSeconds == 90)
        let known = try #require(workout.figures.exercises.last)
        #expect(known.shares.count == 1 && known.lastSets == last && workout.figures.exercises.count == 2)
    }

    @Test("A draft from before this is read, and one from now keeps all of it")
    func drafts() throws {
        var workout = LiveWorkout(title: "Workout", player: TrainSample.start([]).figures.player, id: UUID(), at: at(0))
        #expect(workout.routineID == nil && workout.current == nil && workout.submission(finishedAt: at(1), keepBoth: false) == nil)
        try workout.add([Self.listing("new"), Self.listing("other")])
        #expect(workout.current?.block == workout.blocks[0].id)
        try workout.log(.repetitions(5), at: at(1))
        try workout.swap(block: workout.blocks[0].id, for: Self.listing("next"))
        let kept = try JSONEncoder().encode(workout)
        #expect(try JSONDecoder().decode(LiveWorkout.self, from: kept) == workout)
        let old = try JSONEncoder().encode(TrainSample.workout([.init("a", sets: 1)]))
        #expect(!String(decoding: old, as: UTF8.self).contains("unpriced") && !String(decoding: old, as: UTF8.self).contains("doneBefore"))
    }
}
