import Foundation
import HevyKit
import IronroadCore
import Testing

struct LoggedWorkoutAdapterTests {
    private static let id = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"

    private static func submission(_ exercises: [LoggedWorkoutSubmission.Exercise]) -> LoggedWorkoutSubmission {
        LoggedWorkoutSubmission(
            schemaVersion: 1, id: id, routineID: "R1", title: "Upper", startedAt: Date(timeIntervalSince1970: 0),
            endedAt: Date(timeIntervalSince1970: 1), keepBoth: false, exercises: exercises)
    }

    @Test("The times are the ones the server kept, to the millisecond", arguments: [
        1_798_000_060.250, 1_798_000_060.123, 1_798_000_060.999, 1_798_000_060.000_4,
    ])
    func times(_ seconds: Double) throws {
        let start = Date(timeIntervalSince1970: seconds)
        let end = start.addingTimeInterval(3_600.007)
        let workout = LoggedWorkoutAdapter.workout(Self.submission([]), startedAt: start, endedAt: end)
        let readStart = try #require(HevyTimestamp.parse(workout.startTime))
        let readEnd = try #require(HevyTimestamp.parse(workout.endTime))
        #expect(abs(readStart.timeIntervalSince(start)) <= 0.000_6)
        #expect(abs(readEnd.timeIntervalSince(end)) <= 0.000_6)
    }

    @Test("Every set keeps what was typed, and its type")
    func sets() throws {
        let workout = LoggedWorkoutAdapter.workout(Self.submission([
            .init(templateID: "BENCH", title: "Bench", supersetID: 2, sets: [
                .init(kind: "warmup", weightKilograms: 40, repetitions: 10), .init(kind: "failure", weightKilograms: 80, repetitions: 6),
            ]),
            .init(templateID: "PLANK", title: "Plank", supersetID: nil, sets: [.init(kind: "normal", durationSeconds: 45)]),
            .init(templateID: "SPRINT", title: "Sprint", supersetID: nil, sets: [
                .init(kind: "normal", durationSeconds: 95, distanceMetres: 400),
            ]),
        ]), startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 1))
        #expect(workout.id == "ironroad-" + Self.id)
        #expect(workout.title == "Upper")
        #expect(workout.routineID == "R1")
        let exercises = try #require(workout.exercises)
        #expect(exercises.map(\.exerciseTemplateID) == ["BENCH", "PLANK", "SPRINT"])
        #expect(exercises.map(\.index) == [0, 1, 2])
        #expect(exercises.map(\.supersetID) == [2, nil, nil])
        #expect(exercises[0].sets == [
            HevySet(index: 0, type: .warmup, weightKg: 40, reps: 10), HevySet(index: 1, type: .failure, weightKg: 80, reps: 6),
        ])
        #expect(exercises[1].sets == [HevySet(index: 0, type: .normal, durationSeconds: 45)])
        #expect(exercises[2].sets == [HevySet(index: 0, type: .normal, distanceMeters: 400, durationSeconds: 95)])
    }
}
