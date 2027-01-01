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

struct RivalCareerTests {
    @Test func everyHigherRollPaysMore() throws {
        let baseline = RookLift(kilograms: 100, reps: 5)
        let now = Date(timeIntervalSince1970: 1700000000)
        let peak = try LiftingXP.estimatedOneRepMax(weightKilograms: 100, repetitions: 5)
        var rules = LiftingXP.Constants.default
        rules.scoresAgainstPreSessionBest = true
        rules.capsCountedRepetitions = true
        func score(_ lift: RookLift) -> Int? {
            let exercise = LiftingXP.Exercise(id: "press", sets: [.init(weightKilograms: lift.kilograms,
                repetitions: Double(lift.reps), kind: .normal)], attribution: [.init(skill: .chest, share: 1)],
                rollingBest: .init(peak: peak, referenceValue: peak, lastObservation: now))
            guard let result = try? LiftingXP.calculate(exercises: [exercise], at: now, constants: rules),
                  let xp = result.xpBySkill[.chest] else { return nil }
            return Int(xp.rounded())
        }
        let faces = RivalRoll.faces(last: baseline, maximum: LoggedWorkoutLimits.kilograms, score: score)
        let base = try #require(score(baseline))
        #expect(faces.count == 20)
        for (low, high) in zip(faces, faces.dropFirst()) { #expect(low.xp < high.xp) }
        for face in faces {
            #expect(score(face.lift) == face.xp)
            #expect(face.xp * 4 >= base * 3 && face.xp * 4 <= base * 5)
            #expect((75...125).contains(face.lift.kilograms))
            #expect(face.lift.kilograms * (30 + Double(face.lift.reps)) <= 3500 * 1.08)
        }
        #expect(RivalRoll.faces(last: baseline, maximum: 500) { _ in 100 }.isEmpty)
    }

    @Test func rivalHasIndependentCalendar() throws {
        for seed in 1...40 {
            var rest = RivalCareer(seed: UInt64(seed), daysPerWeek: 1, weeklyXP: 1500, levels: [], difficulty: .normal)
            var push = rest
            for i in 0..<84 {
                rest.advance(playerXP: 0)
                push.advance(playerXP: i % 7 == 0 ? 1800 : 0)
                if i % 7 == 6 {
                    #expect(rest.season.recent == push.season.recent)
                    #expect(rest.season.rivalXP == push.season.rivalXP)
                }
            }
            let earned = push.season.rivalXP
            push.renew(daysPerWeek: 4, weeklyXP: 6000)
            #expect(push.season.previous?.playerXP == 21600 && push.season.previous?.rivalXP == earned)
            #expect(push.season.daysPerWeek == 2 && push.season.rivalXP == 0)
            #expect(push.season.levels == rest.season.levels)
        }
    }

    @Test func sustainedChangeIsBounded() {
        var planner = RivalTraining(seed: 3, daysPerWeek: 3, weeklyXP: 3000, difficulty: .normal)
        planner.renew(daysPerWeek: 6, weeklyXP: 9000)
        #expect(planner.weeklyXP == 3150)
        planner.renew(daysPerWeek: 6, weeklyXP: 3350)
        #expect(planner.weeklyXP == 3200)
    }
}
