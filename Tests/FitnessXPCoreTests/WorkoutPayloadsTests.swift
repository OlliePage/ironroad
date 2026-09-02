import Foundation
import Testing

@testable import FitnessXPCore

@Suite("Workout payloads")
struct WorkoutPayloadsTests {
    @Test("Set, exercise and workout totals are derived from attribution")
    func totalsAreDerived() {
        let first = WorkoutSetPayload(
            index: 0,
            type: "normal",
            weightKilograms: 100,
            repetitions: 5,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: 8,
            attributions: [
                .init(skill: .chest, xp: 100),
                .init(skill: .triceps, xp: 33)
            ],
            isScored: true,
            message: nil
        )
        let second = WorkoutSetPayload(
            index: 1,
            type: "failure",
            weightKilograms: 90,
            repetitions: 8,
            distanceMetres: nil,
            durationSeconds: nil,
            rpe: 10,
            attributions: [.init(skill: .chest, xp: 200)],
            isScored: true,
            message: nil
        )
        let exercise = WorkoutExercisePayload(
            index: 0,
            title: "Bench Press",
            templateID: "bench",
            sets: [first, second]
        )

        #expect(first.totalXP == 133)
        #expect(exercise.totalXP == 333)
        #expect(exercise.attributions.map(\.skill) == ["chest", "triceps"])
        #expect(exercise.attributions.first { $0.skill == "chest" }?.xp == 300)
    }

    @Test("The public wire contract round-trips concrete dates")
    func codingRoundTrip() throws {
        let date = Date(timeIntervalSince1970: 1_788_270_000)
        let original = WorkoutDetailPayload(
            id: "w1",
            title: "Push Day",
            startedAt: date.addingTimeInterval(-3_600),
            endedAt: date,
            attributions: [.init(skill: .chest, xp: 100)],
            exercises: [],
            detailsAvailable: true,
            detailMessage: nil
        )

        let decoded = try JSONDecoder().decode(
            WorkoutDetailPayload.self,
            from: JSONEncoder().encode(original)
        )
        #expect(decoded == original)
        #expect(decoded.startedAt != nil)
        #expect(decoded.endedAt == date)
    }
}
