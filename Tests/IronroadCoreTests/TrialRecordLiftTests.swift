import Foundation
import Testing
@testable import IronroadCore

@Suite("What a lift writes in the trial record")
struct TrialRecordLiftTests {
    private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    /// The lines that one change makes.
    private static func lines(_ workout: inout LiveWorkout, at seconds: Double, _ change: (inout LiveWorkout) throws -> Void) rethrows -> [String] {
        let before = workout
        try change(&workout)
        return TrialEvent.made(from: .app, before, workout, at: six + seconds).map { "\(Int($0.at.timeIntervalSince(six))) \($0.event.words)" }
    }

    @Test("Each set with its rest, one cut short, one run out, and a set taken back")
    func setsAndRests() throws {
        var workout = TrainSample.workout([.init("press", sets: 4, rest: 90, kilograms: 80)])
        func log(_ seconds: Double) throws -> [String] {
            try Self.lines(&workout, at: seconds) { try $0.log(.repetitions(8), at: Self.six + seconds) }
        }
        let first = try log(10), second = try log(60), third = try log(200)
        #expect(first == ["10 set logged app", "10 rest started"])
        #expect(second == ["60 rest cutShort", "60 set logged app", "60 rest started"])
        #expect(third == ["150 rest ended", "200 set logged app", "200 rest started"])
        let undone = Self.lines(&workout, at: 205) { $0.undoLast(in: $0.blocks[0].id) }
        #expect(undone == ["205 rest cutShort", "205 set takenBack"])
        let changed = Self.lines(&workout, at: 210) { $0.setWeight(82.5, .init(block: $0.blocks[0].id, row: $0.blocks[0].rows[2].id)) }
        #expect(changed.isEmpty)
    }

    @Test("A hold noticed late has ended when it ended, and its rest began there")
    func aHold() {
        var workout = TrainSample.workout([.init("plank", sets: 2, rest: 90, kind: .timed)])
        let started = Self.lines(&workout, at: 0) { $0.startHold(targetSeconds: 45, at: Self.six) }
        #expect(started == ["0 hold started"])
        let ended = Self.lines(&workout, at: 300) { $0.settleHold(now: Self.six + 300) }
        #expect(ended == ["50 hold ended", "50 set logged app", "50 rest started"])
        // Stopped before it counts, it logs nothing.
        let again = Self.lines(&workout, at: 400) { $0.startHold(targetSeconds: 45, at: Self.six + 400) }
        let stopped = Self.lines(&workout, at: 402) { $0.stopHold(now: Self.six + 402) }
        #expect(again == ["140 rest ended", "400 hold started"] && stopped == ["402 hold ended"])
    }
}
