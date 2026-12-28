import Foundation
import Testing

@testable import IronroadCore

struct LiveWorkoutTests {
    /// 27 December 2026, 18:00:00 UTC.
    static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private func at(_ minutes: Int, _ seconds: Double = 0) -> Date {
        Self.six.addingTimeInterval(Double(minutes) * 60 + seconds)
    }

    @Test("Log, undo and log leaves one logged set and one rest")
    func logUndoLog() throws {
        var workout = TrainSample.workout([.init("a", sets: 3, rest: 90)])
        let first = try #require(workout.current)
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.rest?.endsAt == at(1, 30))
        workout.undoLast(in: first.block)
        #expect(workout.rest == nil)
        #expect(workout.current == first)
        try workout.log(.repetitions(9), at: at(1))
        #expect(workout.blocks[0].rows.filter { $0.loggedAt != nil }.map(\.set.repetitions) == [9])
        #expect(workout.rest == .init(after: first, startedAt: at(1), endsAt: at(2, 30)))
    }

    @Test("Undoing an older exercise leaves the rest that a later one began")
    func undoElsewhere() throws {
        var workout = TrainSample.workout([.init("a", sets: 1), .init("b", sets: 2)])
        try workout.log(.repetitions(8), at: at(0))
        try workout.log(.repetitions(8), at: at(1))
        let rest = workout.rest
        workout.undoLast(in: workout.blocks[0].id)
        #expect(workout.rest == rest)
        #expect(workout.current?.block == workout.blocks[0].id)
    }

    @Test("The set logged last of all is found by its time and taken back, wherever the workout has gone since")
    func undoNewest() throws {
        var workout = TrainSample.workout([.init("a", sets: 2, rest: 90), .init("b", sets: 2)])
        let a = workout.blocks[0].id, rows = workout.blocks[0].rows.map { LiveWorkout.RowReference(block: a, row: $0.id) }
        #expect(workout.newestLogged == nil)
        // The second before the first, as the Watch lets a player do.
        try workout.log(.repetitions(8), in: rows[1], at: at(0))
        try workout.log(.repetitions(8), in: rows[0], at: at(1))
        #expect(workout.newestLogged == rows[0] && workout.current?.block == workout.blocks[1].id && workout.rest?.after == rows[0])
        workout.undo(rows[0])
        #expect(workout.current == rows[0] && workout.inHand == a && workout.rest == nil)
        #expect(workout.newestLogged == rows[1] && workout.blocks[0].loggedCount == 1)
    }

    @Test("A logged set taken out is put back once, in its place and at its time, whatever was done meanwhile, and moves nothing")
    func putBack() throws {
        var workout = TrainSample.workout([.init("a", sets: 3, rest: 90), .init("b", sets: 1)])
        let a = workout.blocks[0].id, rows = workout.blocks[0].rows.map { LiveWorkout.RowReference(block: a, row: $0.id) }
        for (minute, count) in [8, 7, 6].enumerated() { try workout.log(.repetitions(count), at: at(minute)) }
        let before = workout
        var taken = workout.removeSet(rows[1])
        workout.putBack(try #require(taken))
        #expect(workout == before)
        workout.putBack(try #require(taken))
        #expect(workout == before)

        // The newest takes its rest with it, and brings none back.
        taken = workout.removeSet(rows[2])
        #expect(workout.rest == nil)
        workout.putBack(try #require(taken))
        #expect(workout.blocks == before.blocks && workout.rest == nil && workout.current == before.current)

        // The one before it goes too, and another is added.
        taken = workout.removeSet(rows[1])
        workout.removeSet(rows[0])
        workout.addSet(to: a, id: UUID())
        let undone = workout.removeSet(.init(block: a, row: workout.blocks[0].rows[1].id))
        #expect(undone == nil)
        workout.addSet(to: a, id: UUID())
        workout.putBack(try #require(taken))
        #expect(workout.blocks[0].rows.map(\.set.repetitions) == [7, 6, 6])
        #expect(workout.blocks[0].rows.map(\.loggedAt) == [at(1), at(2), nil])

        // Its exercise has gone.
        try workout.remove(block: workout.blocks[1].id)
        let other = workout
        workout.putBack(.init(block: before.blocks[1].id, set: before.blocks[0].rows[0], before: []))
        #expect(workout == other)
    }

    @Test("Rest moves by fifteens, and below now it ends now, as any other does")
    func movedRest() throws {
        var workout = TrainSample.workout([.init("a", sets: 2, rest: 90)])
        try workout.log(.repetitions(8), at: at(0))
        workout.moveRest(by: 15, now: at(0, 10))
        #expect(workout.rest?.endsAt == at(1, 45))
        // What the line above the clock is a share of, so a fifteen shows on it.
        #expect(workout.restLength == 90)
        workout.moveRest(by: -15, now: at(1, 10))
        #expect(workout.rest?.endsAt == at(1, 30))
        workout.moveRest(by: -15, now: at(1, 10))
        #expect(workout.rest?.endsAt == at(1, 15))
        #expect(workout.restLength == 90)
        workout.moveRest(by: -15, now: at(1, 10))
        #expect(workout.rest?.endsAt == at(1, 10))
        #expect(workout.rest.map { RestRoad.phase($0, now: at(1, 10)) } == .ready)
    }

    @Test("A finished exercise stays in hand until the player goes on, and a superset is one exercise")
    func inHand() throws {
        var workout = TrainSample.workout([.init("a", sets: 1, superset: 0), .init("b", sets: 1, superset: 0), .init("c", sets: 1)])
        let ids = workout.blocks.map(\.id)
        #expect(workout.inHand == ids[0] && workout.next == nil)
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.inHand == ids[1] && workout.next == nil)
        try workout.log(.repetitions(8), at: at(1))
        // The last one done, not the first of the pair.
        #expect(workout.inHand == ids[1] && workout.next == ids[2])
        workout.bringForward(ids[2])
        #expect(workout.inHand == ids[2] && workout.next == nil)
        // Back to one that is done: it is shown, and the way on is still there.
        workout.bringForward(ids[0])
        #expect(workout.inHand == ids[0] && workout.next == ids[2])
        try workout.log(.repetitions(8), at: at(2))
        #expect(workout.inHand == ids[2] && workout.next == nil && workout.current == nil)
        workout.addSet(to: ids[2], id: UUID())
        #expect(workout.inHand == ids[2] && workout.current?.block == ids[2])
    }

    @Test("Two minutes when the routine gives no rest, none when it says none, and none after the last set")
    func restLength() throws {
        var workout = TrainSample.workout([.init("a", sets: 1), .init("b", sets: 1, rest: 0), .init("c", sets: 1, rest: 90)])
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.rest?.endsAt == at(2))
        try workout.log(.repetitions(8), at: at(3))
        #expect(workout.rest == nil)
        try workout.log(.repetitions(8), at: at(5))
        #expect(workout.rest == nil)
        #expect(workout.current == nil)
        #expect(throws: LiveWorkoutError.nothingLeftToLog) { try workout.log(.repetitions(8), at: at(6)) }
    }

    @Test("A superset goes A1, B1, A2, B2, A3, and rests after each round")
    func superset() throws {
        var workout = TrainSample.workout([.init("a", sets: 3, superset: 0), .init("b", sets: 2, superset: 0)])
        var order: [String] = [], rested: [Int] = []
        for set in 0..<5 {
            let next = try #require(workout.current)
            order.append(try #require(workout.block(next.block)).templateID)
            try workout.log(.repetitions(8), at: at(set))
            if workout.rest != nil { rested.append(set) }
        }
        #expect(order == ["a", "b", "a", "b", "a"])
        #expect(rested == [1, 3])
    }

    @Test("The same superset number further down is another superset")
    func supersetNumberAgain() throws {
        var workout = TrainSample.workout([
            .init("a", sets: 2, superset: 0), .init("between", sets: 1), .init("b", sets: 2, superset: 0),
        ])
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.current?.block == workout.blocks[0].id)
    }

    @Test("An exercise brought forward is finished, then the first one left comes back")
    func broughtForward() throws {
        var workout = TrainSample.workout([.init("a", sets: 1), .init("b", sets: 1), .init("c", sets: 2)])
        workout.bringForward(workout.blocks[2].id)
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.current?.block == workout.blocks[2].id)
        try workout.log(.repetitions(8), at: at(1))
        #expect(workout.current?.block == workout.blocks[0].id)
    }

    @Test("A workout left open ends half an hour after its last set")
    func leftOpen() throws {
        var workout = TrainSample.workout([.init("a", sets: 2)])
        #expect(workout.submission(finishedAt: at(10), keepBoth: false) == nil)
        try workout.log(.repetitions(8), at: at(62))
        #expect(workout.endedAt(finishedAt: at(340)) == at(92))
        #expect(workout.endedAt(finishedAt: at(70)) == at(70))
        let sent = try #require(workout.submission(finishedAt: at(340), keepBoth: true))
        #expect(sent.endedAt == at(92))
        #expect(sent.keepBoth)
        #expect(sent.id == workout.id.uuidString.lowercased())
        #expect(sent.exercises.map(\.sets.count) == [1])
        _ = try LoggedWorkouts.validate(sent, now: at(341))
    }

    @Test("A workout taken up again more than a day later is still one the server takes")
    func overADay() throws {
        var workout = TrainSample.workout([.init("a", sets: 2)])
        try workout.log(.repetitions(8), at: at(10))
        try workout.log(.repetitions(8), at: at(25 * 60))
        let sent = try #require(workout.submission(finishedAt: at(25 * 60 + 5), keepBoth: false))
        #expect(sent.exercises.map(\.sets.count) == [2])
        _ = try LoggedWorkouts.validate(sent, now: at(25 * 60 + 6))
    }

    @Test("A phone's clock put back during the workout still leaves one the server takes at once", arguments: [
        // Two hours put back after the second set, and after the last.
        (sets: [5, 50, -55, -20], start: -55), ([5, 20, 50], -10),
    ])
    func clockPutBack(sets: [Int], start: Int) throws {
        var workout = TrainSample.workout([.init("a", sets: 5)])
        for minute in sets { try workout.log(.repetitions(8), at: at(minute)) }
        let sent = try #require(workout.submission(finishedAt: at(-10), keepBoth: false))
        #expect(sent.startedAt == at(start) && sent.endedAt == at(-10))
        #expect(sent.exercises.map(\.sets.count) == [sets.count])
        _ = try LoggedWorkouts.validate(sent, now: at(-10))
        // Nothing changes for a clock that was only put on, or not touched.
        #expect(workout.submission(finishedAt: at(60), keepBoth: false)?.startedAt == at(0))
    }

    /// The server refuses a whole workout for a set of nought repetitions, no
    /// seconds or no distance, so none may come to it from the plan or from last time.
    @Test("A nought in the routine, or in last time's set, never costs the workout")
    func noughts() throws {
        let nought = LoggedSet(kind: "normal", weightKilograms: 0, repetitions: 0, durationSeconds: 0, distanceMetres: 0)
        let kinds: [LiftEntryKind] = [.weighted, .timed, .distance, .distance]
        let sample = TrainSample.start(kinds.enumerated().map { .init("\($0)", sets: 1, kind: $1, last: [nought]) })
        var workout = LiveWorkout(TrainStartPayload(
            schemaVersion: 1, routineID: "r", title: "Legs", exercises: kinds.indices.map {
                .init(templateID: "\($0)", title: "\($0)", notes: nil, supersetID: nil, restSeconds: nil,
                      targets: [$0 == 3 ? LoggedSet(kind: "normal") : nought])
            }, figures: sample.figures, lastXP: nil), id: UUID(), at: at(0))
        try workout.log(.repetitions(8), at: at(1))
        try workout.log(.hold(seconds: 30), at: at(2))
        for minute in [3, 5] {
            // A run whose distance nobody knows is still logged by its time.
            let run = try #require(workout.current)
            workout.startClock(at: at(minute))
            try workout.logDistance(run, at: at(minute + 1))
        }
        #expect(workout.current == nil)
        workout.addSet(to: workout.blocks[0].id, id: UUID())
        try workout.log(.repetitions(5), at: at(7))
        let sent = try #require(workout.submission(finishedAt: at(8), keepBoth: false))
        #expect(sent.exercises.map(\.sets.count) == [2, 1, 1, 1])
        #expect(sent.exercises[0].sets[0].weightKilograms == 0)
        _ = try LoggedWorkouts.validate(sent, now: at(8))
    }

    @Test("A changed weight carries on to the sets still to come that held the old one")
    func weight() throws {
        var workout = TrainSample.workout([.init("a", sets: 4, kilograms: 80)])
        let block = workout.blocks[0]
        try workout.log(.repetitions(8), at: at(0))
        workout.setWeight(82.5, .init(block: block.id, row: block.rows[1].id))
        #expect(workout.blocks[0].rows.map(\.set.weightKilograms) == [80, 82.5, 82.5, 82.5])
        workout.setWeight(90, .init(block: block.id, row: block.rows[3].id))
        workout.setWeight(85, .init(block: block.id, row: block.rows[1].id))
        #expect(workout.blocks[0].rows.map(\.set.weightKilograms) == [80, 85, 85, 90])
    }

    @Test("A mistake in a superset can be put right before its partner is done, and after")
    func supersetMistake() throws {
        var workout = TrainSample.workout([.init("a", sets: 2, superset: 0), .init("b", sets: 2, superset: 0), .init("c", sets: 1)])
        let ids = workout.blocks.map(\.id)
        func current() -> UUID? { workout.current?.block }
        try workout.log(.repetitions(8), at: at(0))
        #expect(workout.inHand == ids[1])
        // Opened by hand, it is the one on the page, with its own next set.
        workout.bringForward(ids[0])
        #expect(workout.inHand == ids[0] && current() == ids[0] && workout.next == nil)
        workout.undoLast(in: ids[0])
        #expect(workout.inHand == ids[0] && current() == ids[0] && !workout.hasLoggedSets)
        try workout.log(.repetitions(9), at: at(1))
        // And then the two go in turn again.
        #expect(workout.inHand == ids[1])
        for minute in 2...3 { try workout.log(.repetitions(8), at: at(minute)) }
        // Its last set done, it can still be looked at while its partner waits.
        #expect(workout.inHand == ids[1])
        workout.bringForward(ids[0])
        #expect(workout.inHand == ids[0] && current() == ids[1] && workout.next == ids[1])
        workout.undoLast(in: ids[0])
        #expect(current() == ids[0] && workout.next == nil)
        try workout.log(.repetitions(7), at: at(4))
        #expect(workout.inHand == ids[1] && current() == ids[1])
    }

    @Test("Fifteen more after the rest is over are fifteen from now, and fifteen fewer are nothing")
    func moreRest() throws {
        var workout = TrainSample.workout([.init("a", sets: 2, rest: 90)])
        try workout.log(.repetitions(8), at: at(0))
        workout.moveRest(by: 15, now: at(5))
        #expect(workout.rest?.endsAt == at(5, 15))
        workout.moveRest(by: -15, now: at(6))
        #expect(workout.rest?.endsAt == at(5, 15))
    }

    @Test("Taking out the last set to do ends the rest before it")
    func removedLast() throws {
        var workout = TrainSample.workout([.init("a", sets: 2, rest: 90)])
        try workout.log(.repetitions(8), at: at(0))
        workout.removeSet(try #require(workout.current))
        #expect(workout.current == nil && workout.rest == nil)
    }

    @Test("A weight changed step by step takes along only the sets that held it at the start")
    func weightInSteps() throws {
        var workout = TrainSample.workout([.init("a", sets: 4, kilograms: 40)])
        let rows = workout.blocks[0].rows.map { LiveWorkout.RowReference(block: workout.blocks[0].id, row: $0.id) }
        workout.setWeight(60, rows[2])
        #expect(workout.blocks[0].rows.map(\.set.weightKilograms) == [40, 40, 60, 60])
        // Past the 60 of the later sets and on: they stay at 60.
        let following = workout.following(rows[0])
        for kilograms in [57.5, 60, 62.5] { workout.setWeight(kilograms, rows[0], following: following) }
        #expect(workout.blocks[0].rows.map(\.set.weightKilograms) == [62.5, 62.5, 60, 60])
    }

    @Test("An added set copies the last, and an exercise with no sets left is not sent")
    func addAndRemove() throws {
        var workout = TrainSample.workout([.init("a", sets: 1, kilograms: 60), .init("b", sets: 1)])
        let extra = UUID()
        workout.addSet(to: workout.blocks[0].id, id: extra)
        #expect(workout.blocks[0].rows.last == .init(id: extra, target: nil, set: workout.blocks[0].rows[0].set))
        workout.removeSet(.init(block: workout.blocks[1].id, row: workout.blocks[1].rows[0].id))
        #expect(workout.blocks[1].rows.isEmpty)
        try workout.log(.repetitions(5), at: at(0))
        try workout.log(.repetitions(5), at: at(1))
        #expect(workout.current == nil)
        #expect(workout.submission(finishedAt: at(2), keepBoth: false)?.exercises.map(\.templateID) == ["a"])
    }

    @Test("The same exercise twice keeps its own sets each time")
    func sameExerciseTwice() throws {
        var workout = TrainSample.workout([.init("a", sets: 1), .init("a", sets: 1)])
        try workout.log(.repetitions(10), at: at(0))
        try workout.log(.repetitions(6), at: at(1))
        #expect(workout.submission(finishedAt: at(2), keepBoth: false)?.exercises.map { $0.sets.map(\.repetitions) } == [[10], [6]])
    }

    @Test("START NOW, then DONE twice, logs one distance and does not start the next")
    func theDistanceClock() throws {
        var workout = TrainSample.workout([.init("a", sets: 1), .init("run", sets: 2, metres: 400, kind: .distance)])
        try workout.log(.repetitions(8), at: at(-1))
        #expect(workout.rest != nil)
        workout.startClock(at: at(0))
        #expect(workout.rest == nil)
        // The rest road offers it before NEXT EXERCISE is pressed.
        #expect(workout.inHand == workout.blocks[1].id && workout.next == nil)
        let first = try #require(workout.distanceClock?.row)
        try workout.logDistance(first, at: at(1, 32.4))
        #expect(workout.row(first)?.set.distanceMetres == 400)
        #expect(workout.row(first)?.set.durationSeconds == 92)
        #expect(workout.rest?.startedAt == at(1, 32.4))
        #expect(workout.distanceClock == nil)
        let done = workout
        try workout.logDistance(first, at: at(1, 32.5))
        #expect(workout == done)
        workout.startClock(at: at(1, 33))
        #expect(workout == done)
        workout.startClock(at: at(1, 34))
        #expect(workout.distanceClock?.row == .init(block: first.block, row: workout.blocks[1].rows[1].id))
    }

    @Test("A distance opens with last time's metres when the routine gives none, and waits for its time")
    func distanceOpens() throws {
        let workout = TrainSample.workout([
            .init("run", sets: 2, kind: .distance, last: [.init(kind: "normal", durationSeconds: 95, distanceMetres: 400)]),
        ])
        #expect(workout.blocks[0].rows.map(\.set.distanceMetres) == [400, 400])
        #expect(workout.blocks[0].rows.map(\.set.durationSeconds) == [nil, nil])
        var pressed = workout
        try pressed.logDistance(try #require(pressed.current), at: at(0))
        #expect(pressed == workout)
    }

    @Test("START NOW is only for a distance")
    func clockOnALift() {
        var workout = TrainSample.workout([.init("a", sets: 1)])
        workout.startClock(at: at(0))
        #expect(workout.distanceClock == nil)
    }

    @Test("A typed time ends the clock and stands")
    func aTypedTimeWins() throws {
        var workout = TrainSample.workout([.init("run", sets: 1, metres: 400, kind: .distance)])
        workout.startClock(at: at(0))
        let row = try #require(workout.current)
        workout.setTime(95, row)
        #expect(workout.distanceClock == nil)
        try workout.logDistance(row, at: at(0, 40))
        #expect(workout.row(row)?.set.durationSeconds == 95)
    }

    @Test("Removing the row, or bringing another exercise forward, ends the clock and logs nothing")
    func clockEnds() {
        let started = {
            var workout = TrainSample.workout([.init("run", sets: 2, metres: 400, kind: .distance), .init("a", sets: 1)])
            workout.startClock(at: Self.six)
            return workout
        }()
        var removed = started
        removed.removeSet(started.distanceClock!.row)
        var forward = started
        forward.bringForward(started.blocks[1].id)
        for workout in [removed, forward] {
            #expect(workout.distanceClock == nil)
            #expect(!workout.hasLoggedSets)
        }
    }

    @Test("Figures the server would refuse are refused here", arguments: [
        LiveWorkout.Entry.repetitions(0), .repetitions(1_001), .hold(seconds: 0), .hold(seconds: .nan),
        .distance(metres: 0, seconds: 60), .distance(metres: 400, seconds: 86_401),
        // One of these would have the server refuse the whole workout.
        .distance(metres: 1_000_001, seconds: 60), .hold(seconds: 0.0001),
    ])
    func outOfRange(entry: LiveWorkout.Entry) {
        var workout = TrainSample.workout([.init("a", sets: 1)])
        #expect(throws: LiveWorkoutError.outOfRange) { try workout.log(entry, at: at(0)) }
        #expect(!workout.hasLoggedSets)
        #expect(workout.rest == nil)
    }
}
