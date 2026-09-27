import Foundation
import Testing

import HevyKit
@testable import IronroadServer

private let decoder = JSONDecoder()

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try decoder.decode(type, from: Data(json.utf8))
}

@Suite("Historical workout")
struct HistoricalWorkoutTests {
    private static let json = """
    {
      "id": "hist-1",
      "title": "Old Workout",
      "start_time": "2022-03-07T18:00:00Z",
      "end_time": "2022-03-07T19:00:00Z",
      "exercises": [
        {
          "index": 0,
          "title": "Bench Press (Barbell)",
          "exercise_template_id": "BB",
          "sets": [
            { "index": 0, "type": "warmup", "weight_kg": 60, "reps": 10 },
            { "index": 1, "type": "normal", "weight_kg": 100, "reps": 5 }
          ]
        }
      ]
    }
    """

    @Test("Decodes a Hevy workout into a historical workout, keeping set types and warm-ups")
    func decodesFields() throws {
        let hevy = try decode(HevyWorkout.self, Self.json)
        let historical = try HistoricalWorkout(hevy)
        #expect(historical.workoutID == "hist-1")
        #expect(historical.exercises.count == 1)
        let exercise = try #require(historical.exercises.first)
        #expect(exercise.sets.count == 2)
        #expect(exercise.sets[0].setType == "warmup")
        #expect(exercise.sets[1].setType == "normal")
        #expect(exercise.sets[1].weightKilograms == 100)
        #expect(exercise.sets[1].repetitions == 5)
    }

    @Test("An absurd set (huge index, weight or reps) is skipped rather than trapping the import (review fix)")
    func absurdSetsAreSkippedNotTrapped() throws {
        let json = """
        {
          "id": "hist-absurd",
          "title": "Absurd",
          "start_time": "2022-03-07T18:00:00Z",
          "end_time": "2022-03-07T19:00:00Z",
          "exercises": [
            {
              "index": 0,
              "title": "Bench Press (Barbell)",
              "exercise_template_id": "BB",
              "sets": [
                { "index": 0, "type": "normal", "weight_kg": 100, "reps": 5 },
                { "index": 1.0e20, "type": "normal", "weight_kg": 1.0e30, "reps": 1.0e30 },
                { "index": 2, "type": "normal", "weight_kg": 5000, "reps": 5 },
                { "index": 3, "type": "normal", "weight_kg": 100, "reps": 50000 },
                { "index": 4, "type": "normal", "weight_kg": -1, "reps": 5 }
              ]
            }
          ]
        }
        """
        let hevy = try decode(HevyWorkout.self, json)
        // Must not trap: every value above is a finite JSON number, so this
        // exercises exactly the bound check, not JSON's own float handling.
        let historical = try HistoricalWorkout(hevy)
        let exercise = try #require(historical.exercises.first)
        #expect(exercise.sets.count == 1)
        #expect(exercise.sets.first?.repetitions == 5)
        #expect(exercise.sets.first?.weightKilograms == 100)
    }

    @Test("A workout with no end time cannot become historical")
    func requiresEndTime() throws {
        let json = """
        {
          "id": "hist-2",
          "title": "No End",
          "start_time": "2022-03-07T18:00:00Z",
          "exercises": []
        }
        """
        let hevy = try decode(HevyWorkout.self, json)
        #expect(throws: WorkoutImportError.invalidWorkout) {
            try HistoricalWorkout(hevy)
        }
    }
}
