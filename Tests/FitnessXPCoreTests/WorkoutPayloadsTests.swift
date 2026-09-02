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
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: "w1",
            occurredAt: date,
            title: "Push Day",
            cost: 20,
            formulaVersion: 1
        )
        let original = WorkoutDetailPayload(
            id: "w1",
            title: "Push Day",
            startedAt: date.addingTimeInterval(-3_600),
            endedAt: date,
            attributions: [.init(skill: .chest, xp: 100)],
            exercises: [],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )

        let decoded = try JSONDecoder().decode(
            WorkoutDetailPayload.self,
            from: JSONEncoder().encode(original)
        )
        #expect(decoded == original)
        #expect(decoded.startedAt != nil)
        #expect(decoded.endedAt == date)
        #expect(decoded.recoveryEnergyDebit == debit)
    }

    @Test("Workout payloads encoded before Energy decode without inventing a debit")
    func legacyCodingCompatibility() throws {
        let date = Date(timeIntervalSince1970: 1_788_270_000)
        let detail = WorkoutDetailPayload(
            id: "legacy",
            title: "Earlier Workout",
            startedAt: nil,
            endedAt: date,
            attributions: [],
            exercises: [],
            detailsAvailable: false,
            detailMessage: "Set details weren’t recorded."
        )
        let summary = WorkoutSummaryPayload(
            id: "legacy",
            title: "Earlier Workout",
            startedAt: nil,
            endedAt: date,
            exerciseCount: 0,
            attributions: [],
            detailsAvailable: false
        )

        let decoder = JSONDecoder()
        let decodedDetail = try decoder.decode(
            WorkoutDetailPayload.self,
            from: JSONEncoder().encode(detail)
        )
        let decodedSummary = try decoder.decode(
            WorkoutSummaryPayload.self,
            from: JSONEncoder().encode(summary)
        )
        #expect(decodedDetail.recoveryEnergyDebit == nil)
        #expect(decodedSummary.recoveryEnergyDebit == nil)
    }
}
