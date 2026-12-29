import Foundation
import Testing

@testable import IronroadCore

/// A finished exercise opened again, to fix a weight or add a set. Whatever is
/// done there, the workout itself goes on as if nobody had looked back.
@Suite("A finished exercise opened again")
struct LiveWorkoutReopenedTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private func at(_ minutes: Int) -> Date { Self.six.addingTimeInterval(Double(minutes) * 60) }

    /// "a" is done, of a superset or not, and the player is on what follows it.
    private func workout(isSuperset: Bool = false, jumps: Bool = false) throws -> LiveWorkout {
        let number = isSuperset ? 0 : nil
        var workout = TrainSample.workout([
            .init("a", sets: 2, rest: 90, superset: number, kilograms: 80), .init("b", sets: 3, rest: 90, superset: number, kilograms: 20),
            .init("c", sets: 2), .init("d", sets: 1),
        ])
        for minute in 0..<(isSuperset ? 4 : 2) { try workout.log(.repetitions(8), at: at(minute)) }
        if jumps { workout.bringForward(workout.blocks[2].id) }
        return workout
    }

    /// What would be logged from here to the end, exercise by exercise.
    private func order(_ workout: LiveWorkout) throws -> [String] {
        var workout = workout, order: [String] = []
        while let next = workout.current {
            order.append(try #require(workout.block(next.block)).templateID)
            try workout.log(.repetitions(8), at: at(30 + order.count))
        }
        return order
    }

    @Test("The next set, the rest and what follows stay as they were, open and closed", arguments: [(false, false), (true, false), (false, true), (true, true)])
    func movesNothing(isSuperset: Bool, jumps: Bool) throws {
        let before = try workout(isSuperset: isSuperset, jumps: jumps), a = before.blocks[0], next = try #require(before.current)
        #expect(a.isFinished && before.rest != nil)
        var open = before
        open.bringForward(a.id)
        #expect(open.inHand == a.id && open.next == next.block)
        #expect(open.current == next && open.rest == before.rest)
        open.correct(.init(block: a.id, row: a.rows[0].id))
        // Nothing is offered over the set that is open.
        #expect(open.correcting?.row == a.rows[0].id && open.next == nil && open.current == next)
        #expect(try order(open) == order(before))

        var closed = open
        closed.bringForward(next.block)
        #expect(closed.reopened == nil && closed.inHand == next.block && closed.current == next && closed.rest == before.rest)
        #expect(try order(closed) == order(before))
        // The clock at the foot takes the player back too.
        closed = open
        closed.closeReopened()
        #expect(closed == before)
    }

    @Test("A set is put right where it stands: once in the workout, at its own time, with no rest after it")
    func putRight() throws {
        var workout = try workout()
        let a = workout.blocks[0], first = LiveWorkout.RowReference(block: a.id, row: a.rows[0].id), rest = workout.rest
        // Only in an exercise that is open again.
        workout.correct(first)
        #expect(workout.correcting == nil)
        workout.bringForward(a.id)
        workout.correct(first)
        workout.setWeight(82.5, first)
        #expect(throws: LiveWorkoutError.outOfRange) { try workout.putRight(.repetitions(0)) }
        #expect(workout.correcting == first)
        try workout.putRight(.repetitions(6))
        #expect(workout.correcting == nil && workout.inHand == a.id && workout.rest == rest)
        #expect(workout.blocks[0].rows.map(\.loggedAt) == a.rows.map(\.loggedAt))
        // The set after it was done with the old weight.
        #expect(workout.blocks[0].rows.map(\.set.weightKilograms) == [82.5, 80])
        #expect(workout.submission(finishedAt: at(3), keepBoth: false)?.exercises.map { $0.sets.map(\.repetitions) } == [[6, 8]])
    }

    @Test("While a set is being put right, the Lock Screen's button logs the workout's next set and not that one")
    func loggedMeanwhile() throws {
        var workout = try workout()
        let a = workout.blocks[0]
        workout.bringForward(a.id)
        workout.correct(.init(block: a.id, row: a.rows[1].id))
        try workout.log(.repetitions(12), at: at(5))
        #expect(workout.blocks[0] == a && workout.blocks[1].rows[0].set.repetitions == 12)
        #expect(workout.reopened == nil && workout.inHand == workout.blocks[1].id && workout.rest?.startedAt == at(5))
    }

    @Test("A set added to it is next, rests like any other, and then the workout goes on from where it was")
    func addedSet() throws {
        var workout = try workout(jumps: true)
        let a = workout.blocks[0].id, added = LiveWorkout.RowReference(block: a, row: UUID())
        workout.bringForward(a)
        workout.addSet(to: a, id: added.row)
        #expect(workout.current == added && workout.next == nil)
        #expect(try order(workout).prefix(2) == ["a", "c"])
        try workout.log(.repetitions(5), at: at(6))
        #expect(workout.rest?.after == added && workout.blocks[0].loggedCount == 3)
        #expect(workout.inHand == a && workout.next == workout.blocks[2].id)

        // Left undone it is to do like any other, and no longer finished.
        workout.addSet(to: a, id: UUID())
        workout.bringForward(workout.blocks[2].id)
        #expect(!workout.blocks[0].isFinished && workout.current?.block == workout.blocks[2].id)
        workout.bringForward(a)
        #expect(workout.reopened == nil && workout.current?.block == a)
    }

    @Test("A run's clock goes on while an exercise is looked at, and the finish closes it")
    func clockAndFinish() throws {
        var workout = TrainSample.workout([.init("a", sets: 1), .init("run", sets: 1, metres: 400, kind: .distance)])
        try workout.log(.repetitions(8), at: at(0))
        workout.bringForward(workout.blocks[1].id)
        workout.startClock(at: at(1))
        let clock = workout.distanceClock
        workout.bringForward(workout.blocks[0].id)
        #expect(clock != nil && workout.distanceClock == clock)
        workout.finishedAt = at(3)
        workout.finishedAt = nil
        #expect(workout.reopened == nil && workout.inHand == workout.blocks[1].id)
    }

    @Test("Its last set taken out while it was open leaves nothing open")
    func removed() throws {
        var workout = try workout()
        let a = workout.blocks[0]
        workout.bringForward(a.id)
        workout.correct(.init(block: a.id, row: a.rows[0].id))
        workout.removeSet(.init(block: a.id, row: a.rows[0].id))
        #expect(workout.correcting == nil && workout.blocks[0].isFinished && workout.current?.block == workout.blocks[1].id)
        workout.removeSet(.init(block: a.id, row: a.rows[1].id))
        // With no set in it at all it is not one that was finished.
        #expect(!workout.blocks[0].isFinished)
        try workout.remove(block: a.id)
        #expect(workout.reopened == nil && workout.inHand == workout.current?.block)
    }
}
