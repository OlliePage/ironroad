import Foundation
import Testing

@testable import IronroadCore

@Suite("A press on the Lock Screen")
struct TrainPanelRuleTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)
    private static let now = six + 240

    /// Three sets of a press, then a hold.
    private static func workout(_ exercises: [TrainSample.Exercise] = [
        .init("press", sets: 3, rest: 150, kilograms: 80), .init("plank", sets: 2, rest: 60, kind: .timed),
    ], logged instants: Date...) throws -> LiveWorkout {
        var workout = TrainSample.workout(exercises)
        for instant in instants { try workout.log(.repetitions(8), at: instant) }
        return workout
    }

    private static func log(_ workout: LiveWorkout, at instant: Date = now) -> TrainPanelRule.Decision {
        TrainPanelRule.decide(.logSet(rowID: workout.current?.row ?? UUID(), repetitions: 8), workout: workout, pressedAt: instant)
    }

    @Test("The set in hand is logged, but not by the second tap of the one before")
    func tooSoon() throws {
        #expect(try Self.log(Self.workout()) == .go)
        #expect(try Self.log(Self.workout(logged: Self.six + 60)) == .go)
        #expect(try Self.log(Self.workout(logged: Self.six + 237)) == .tooSoon)
        #expect(try Self.log(Self.workout(logged: Self.six + 235)) == .go)
        // The phone's clock was put back: that says nothing about a second tap.
        #expect(try Self.log(Self.workout(logged: Self.six + 900)) == .go)
    }

    @Test("The next set waits until the panel has shown it for five seconds, however long ago the last was logged")
    func slowToDraw() throws {
        let workout = try Self.workout(logged: Self.six + 200), pressed = Self.six + 198
        func log(_ drawn: Date?, at instant: Date) -> TrainPanelRule.Decision {
            TrainPanelRule.decide(.logSet(rowID: workout.current?.row ?? UUID(), repetitions: 8), workout: workout, pressedAt: instant,
                                  lastLog: .init(pressedAt: pressed, drawnAt: drawn))
        }
        // Still being drawn.
        #expect(log(nil, at: Self.six + 220) == .tooSoon)
        #expect(log(Self.six + 210, at: Self.six + 214) == .tooSoon)
        #expect(log(Self.six + 210, at: Self.six + 215) == .go)
        // The phone's clock was put back.
        #expect(log(Self.six + 210, at: Self.six + 100) == .go)
    }

    @Test("Between the two lifts of a superset there is no rest, and the second tap still does nothing")
    func superset() throws {
        let workout = try Self.workout([.init("press", sets: 2, superset: 1, kilograms: 80), .init("row", sets: 2, superset: 1, kilograms: 60)],
                                       logged: Self.six + 237)
        #expect(workout.rest == nil && workout.current?.block == workout.blocks[1].id)
        #expect(Self.log(workout) == .tooSoon && Self.log(workout, at: Self.six + 242) == .go)
    }

    @Test("Any set but the one in hand is left alone, and so is a workout that is over")
    func notThisSet() throws {
        var workout = try Self.workout(logged: Self.six)
        let rows = workout.blocks[0].rows.map(\.id)
        for row in [rows[0], rows[2], UUID()] {
            #expect(TrainPanelRule.decide(.logSet(rowID: row, repetitions: 8), workout: workout, pressedAt: Self.now) == .notThisSet)
            #expect(TrainPanelRule.decide(.changeRepetitions(rowID: row, by: 1), workout: workout, pressedAt: Self.now) == .notThisSet)
        }
        #expect(TrainPanelRule.decide(.addRest(seconds: 15), workout: nil, pressedAt: Self.now) == .noWorkout)
        workout.finishedAt = Self.now
        #expect(Self.log(workout) == .noWorkout)
    }

    @Test("What has still to be typed or timed opens the app instead", arguments: [
        TrainSample.Exercise("plank", sets: 1, kind: .timed), .init("run", sets: 1, metres: 400, kind: .distance), .init("press", sets: 1),
        .init("press", sets: 1, kilograms: 0),
    ])
    func openInstead(_ exercise: TrainSample.Exercise) throws {
        let workout = try Self.workout([exercise])
        #expect(Self.log(workout) == .openInstead)
    }

    @Test("Body weight needs no weight", arguments: [LiftEntryKind.bodyweight, .weightedBodyweight, .assisted])
    func bodyWeight(_ kind: LiftEntryKind) throws {
        #expect(try Self.log(Self.workout([.init("dip", sets: 1, kind: kind)])) == .go)
    }

    @Test("More rest and another count may be pressed as fast as you like")
    func neverTooSoon() throws {
        let workout = try Self.workout(logged: Self.six + 239), row = try #require(workout.current?.row)
        #expect(TrainPanelRule.decide(.addRest(seconds: 15), workout: workout, pressedAt: Self.now) == .go)
        #expect(TrainPanelRule.decide(.changeRepetitions(rowID: row, by: 1), workout: workout, pressedAt: Self.now) == .go)
        #expect(try TrainPanelRule.decide(.addRest(seconds: 15), workout: Self.workout(), pressedAt: Self.now) == .noRest)
    }

    @Test("While a hold is going on nothing pressed on the panel is for the set in hand")
    func duringAHold() throws {
        var workout = try Self.workout([.init("plank", sets: 1, rest: 60, kind: .timed), .init("press", sets: 1, kilograms: 80)])
        workout.startHold(targetSeconds: 45, at: Self.now)
        try #require(workout.hold != nil)
        // The panel already shows the press, which comes after it.
        let press = workout.blocks[1].rows[0].id
        #expect(TrainPanelRule.decide(.logSet(rowID: press, repetitions: 8), workout: workout, pressedAt: Self.now + 20) == .notThisSet)
        #expect(TrainPanelRule.decide(.addRest(seconds: 15), workout: workout, pressedAt: Self.now + 20) == .noRest)
        workout.settleHold(now: Self.now + 60)
        #expect(TrainPanelRule.decide(.logSet(rowID: press, repetitions: 8), workout: workout, pressedAt: Self.now + 60) == .go)
    }

    @Test("A count is changed only on a set still to do")
    func setRepetitions() throws {
        var workout = try Self.workout(logged: Self.six)
        let block = workout.blocks[0].id, rows = workout.blocks[0].rows.map(\.id)
        workout.setRepetitions(9, .init(block: block, row: rows[0]))
        workout.setRepetitions(9, .init(block: block, row: rows[1]))
        #expect(workout.blocks[0].rows.map(\.set.repetitions) == [8, 9, nil])
    }
}
