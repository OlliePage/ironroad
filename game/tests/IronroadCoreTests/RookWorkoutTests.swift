import Foundation
import Testing

@testable import IronroadCore

struct RookWorkoutTests {
    private func bench(visit: UInt8 = 0, form: UInt8 = 128, roll: UInt8 = 175) -> LiveWorkout {
        let last = [LoggedSet(kind: "warmup", weightKilograms: 40, repetitions: 8),
                    LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 5),
                    LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 4)]
        let start = TrainSample.start([.init("bench", sets: 3, kilograms: 80, last: last)])
        var id = UUID().uuid
        id.14 = form
        id.15 = visit
        var workout = LiveWorkout(start, id: UUID(uuid: id), at: start.figures.player.instant) {
            var row = UUID().uuid
            row.15 = roll
            return UUID(uuid: row)
        }
        workout.inviteRook()
        return workout
    }

    @Test("Visits vary by session, day's form and individual set, using last time's working sets")
    func visits() throws {
        #expect(bench(visit: 64).rookLifts == nil)
        for (workout, reps) in [(bench(), 5), (bench(form: 255), 6), (bench(roll: 0), 4)] {
            let first = try #require(workout.current)
            #expect(workout.rookLift(first) == RookLift(kilograms: 80, reps: reps))
            #expect(workout.repsAheadOfRook(first) == nil)
            #expect(workout.rookLifts?.count == 2)
            let next = LiveWorkout.RowReference(block: first.block, row: workout.blocks[0].rows[1].id)
            #expect(workout.rookLift(next) == nil)
        }
    }

    @Test("The same opponent survives rest, resume and undo without entering the submitted workout")
    func workIn() throws {
        var workout = bench()
        let first = try #require(workout.current)
        var solo = workout
        solo.trainSolo()
        let now = workout.startedAt.addingTimeInterval(60)
        try workout.log(.repetitions(6), at: now)
        try solo.log(.repetitions(6), at: now)
        #expect(workout.repsAheadOfRook(first) == 1)
        let next = try #require(workout.current)
        #expect(workout.rookLift(next)?.reps == 4)
        let sent = try #require(workout.submission(finishedAt: now, keepBoth: false))
        #expect(sent == solo.submission(finishedAt: now, keepBoth: false))
        #expect(solo.rookLift(first) == nil)
        let draft = LiveWorkoutDraft(deviceID: "phone", revision: 1, updatedAt: now, body: workout)
        #expect(LiveWorkoutDraft.read(try draft.data()) == .draft(draft))
        workout.undoLast(in: first.block)
        #expect(workout.rookLift(first)?.reps == 5)
        #expect(workout.rookLift(next) == nil)
        workout.setWeight(75, first)
        try workout.log(.repetitions(7), at: now)
        #expect(workout.repsAheadOfRook(first) == nil)
    }

    @Test("Warm-ups and replacement rows cannot inherit Rook's result")
    func warmup() throws {
        var workout = bench()
        let first = try #require(workout.current)
        workout.setKind("warmup", first)
        #expect(workout.rookLift(first) == nil)
        workout.addSet(to: first.block, id: UUID())
        #expect(workout.rookLifts?.count == 2)
    }
}
