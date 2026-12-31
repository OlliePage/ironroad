import Foundation
import Testing

@testable import IronroadCore

struct RookAsideTests {
    private func bench(last: [Int] = [8, 8, 8, 8], record: Bool = false, more: Bool = false) -> LiveWorkout {
        let template = "79D0BB3A"
        let player = TrainSample.start([]).figures.player
        let sets = last.map { LoggedSet(kind: "normal", weightKilograms: 60, repetitions: $0) }
        let marks = LiftRecordMarks(group: template, sets: [.init(type: "normal", weightKilograms: 60, repetitions: 8)])
        let facts = TrainExerciseFigures(
            templateID: template, title: "Bench press", entryKind: .weighted,
            shares: [.init(skill: Skill.chest.rawValue, share: 1)],
            rollingBest: .init(exerciseID: template, peak: 100, referenceValue: 100, lastObservation: player.instant),
            lastSets: sets, marks: record ? TrainRecordMarks(standing: marks) : nil)
        var blocks = [TrainStartPayload.Exercise(templateID: template, title: facts.title, notes: nil, supersetID: nil,
                                                 restSeconds: 90, targets: sets)]
        if more {
            blocks.append(.init(templateID: "curl", title: "Curl", notes: nil, supersetID: nil, restSeconds: 90, targets: sets))
        }
        let start = TrainStartPayload(schemaVersion: 1, routineID: "routine", title: "Push", exercises: blocks,
                                      figures: .init(player: player, exercises: [facts]), lastXP: nil)
        var workout = LiveWorkout(start, id: UUID(), at: player.instant)
        workout.rookLifts = Dictionary(uniqueKeysWithValues: workout.blocks[0].rows.map {
            ($0.id.uuidString, RookLift(kilograms: 60, reps: 8))
        })
        workout.offerRookMatch()
        workout.acceptRookMatch()
        return workout
    }

    private func log(_ reps: Int, in workout: inout LiveWorkout) throws {
        let instant = workout.startedAt.addingTimeInterval(Double(workout.setsDone + 1) * 120)
        try workout.log(.repetitions(reps), at: instant)
    }

    @Test("The inn story needs its opening and the very next comparable lift, even at the end of the workout")
    func story() throws {
        var workout = bench()
        for reps in [8, 8, 9] { try log(reps, in: &workout) }
        let opening = try #require(RookAside.latest(in: workout))
        #expect(opening.beat == .inn)
        #expect(!opening.isLastSet)
        for count in [7, 8, 9, 10] {
            var finished = workout
            try log(count, in: &finished)
            #expect(finished.rest == nil)
            #expect(RookAside.latest(in: finished)?.isPayoff != true)
            let result = RookAside.latest(in: finished, heard: opening)
            if count < 8 {
                #expect(result == nil)
            } else {
                #expect(result?.beat == (count == 8 ? .escape : .pots))
                #expect(result?.isLastSet == true)
            }
        }
    }

    @Test("The story ends on the right exercise, and disappears after a correction or a change in load")
    func edits() throws {
        var workout = bench(last: [8, 8], more: true)
        try log(9, in: &workout)
        let opening = try #require(RookAside.latest(in: workout))
        var changed = workout
        let next = try #require(changed.current)
        changed.setWeight(55, next)
        #expect(RookAside.latest(in: changed)?.beat != .inn)
        try log(9, in: &changed)
        #expect(RookAside.latest(in: changed, heard: opening) == nil)
        try log(9, in: &workout)
        #expect(workout.current?.block != opening.row.block)
        #expect(RookAside.latest(in: workout, heard: opening)?.beat == .pots)
        workout.setKind("warmup", opening.row)
        #expect(RookAside.latest(in: workout, heard: opening)?.isPayoff != true)
    }

    @Test("Only actual marks earn record copy. An extra rep still counts when the opponent uses a different load")
    func playerFirst() throws {
        var personal = bench(record: true)
        try log(9, in: &personal)
        #expect(RookAside.latest(in: personal)?.beat == .record)
        var ordinary = bench(last: [7, 8, 8])
        let first = try #require(ordinary.current)
        ordinary.rookLifts?[first.row.uuidString] = RookLift(kilograms: 65, reps: 10)
        try log(8, in: &ordinary)
        #expect(RookAside.latest(in: ordinary)?.beat == .improved)
        ordinary.trainSolo()
        #expect(RookAside.latest(in: ordinary) == nil)
    }

    @Test("A narrow lead is only fair game on an ordinary set that met its target")
    func closeSet() throws {
        var workout = bench()
        let first = try #require(workout.current)
        workout.rookLifts?[first.row.uuidString] = RookLift(kilograms: 60, reps: 9)
        try log(8, in: &workout)
        #expect(RookAside.latest(in: workout)?.beat == .behind)
        workout.setKind("warmup", first)
        #expect(RookAside.latest(in: workout) == nil)
        var missed = bench()
        try log(7, in: &missed)
        #expect(RookAside.latest(in: missed) == nil)
    }

    @Test("A paid or gear match never tells the player who won the set")
    func privateScore() throws {
        var workout = bench()
        try log(8, in: &workout)
        #expect(RookAside.latest(in: workout)?.beat == .level)
        workout.rookMatch?.gearLocked = true
        #expect(RookAside.latest(in: workout) == nil)
        workout.rookMatch?.gearLocked = false
        workout.rookMatch?.wagerID = "sealed"
        workout.rookLifts = [:]
        #expect(RookAside.latest(in: workout) == nil)
        try log(9, in: &workout)
        #expect(RookAside.latest(in: workout)?.beat == .improved)
    }
}
