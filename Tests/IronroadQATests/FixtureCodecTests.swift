import Foundation
import Testing
import HevyKit

@testable import IronroadQA

// The exact workout JSON from
// `Tests/HevyKitTests/HevyDecodingTests.swift`'s `fullWorkout` test, embedded
// here so this suite proves the codec against a real Hevy shape rather than
// a hand-trimmed one. Any change there that matters to fixture fidelity
// should be mirrored here.
private let fullWorkoutJSON = """
{
  "id": "b459cba5-cd6d-463c-abd6-54f8eafcadcb",
  "title": "Morning Workout 💪",
  "routine_id": "route-1",
  "description": "felt strong",
  "start_time": "2021-09-14T12:00:00Z",
  "end_time": "2021-09-14T13:05:00Z",
  "updated_at": "2021-09-14T13:06:00Z",
  "created_at": "2021-09-14T13:06:00Z",
  "exercises": [
    {
      "index": 0,
      "title": "Bench Press (Barbell)",
      "notes": null,
      "exercise_template_id": "05293BCA",
      "superset_id": 7,
      "sets": [
        { "index": 0, "type": "warmup", "weight_kg": 60, "reps": 10,
          "distance_meters": null, "duration_seconds": null,
          "rpe": null, "custom_metric": null },
        { "index": 1, "type": "normal", "weight_kg": 100, "reps": 5,
          "distance_meters": null, "duration_seconds": null,
          "rpe": 9.5, "custom_metric": null }
      ]
    }
  ]
}
"""

@Suite("FixtureCodec")
struct FixtureCodecTests {

    @Test("Encoding uses Hevy's snake-case keys, sorted, pretty-printed")
    func encodingShape() throws {
        let workout = try JSONDecoder().decode(HevyWorkout.self, from: Data(fullWorkoutJSON.utf8))
        let encoded = try FixtureCodec.encode(workout)
        let text = try #require(String(data: encoded, encoding: .utf8))

        #expect(text.contains("\"start_time\""))
        #expect(text.contains("\"exercise_template_id\""))
        #expect(text.contains("\"weight_kg\""))
        #expect(text.hasPrefix("{\n  \""))

        // Top-level keys, sorted: created_at, description, end_time,
        // exercises, id, routine_id, start_time, title, updated_at.
        let descriptionRange = try #require(text.range(of: "\"description\""))
        let endTimeRange = try #require(text.range(of: "\"end_time\""))
        let exercisesRange = try #require(text.range(of: "\"exercises\""))
        let idRange = try #require(text.range(of: "\"id\""))

        #expect(descriptionRange.lowerBound < endTimeRange.lowerBound)
        #expect(endTimeRange.lowerBound < exercisesRange.lowerBound)
        #expect(exercisesRange.lowerBound < idRange.lowerBound)
    }

    @Test("A workout survives the round trip unchanged")
    func roundTrip() throws {
        let workout = try JSONDecoder().decode(HevyWorkout.self, from: Data(fullWorkoutJSON.utf8))
        let encoded = try FixtureCodec.encode(workout)
        let decoded = try FixtureCodec.decodeWorkout(encoded)
        #expect(decoded == workout)
    }

    @Test("Templates round-trip")
    func templatesRoundTrip() throws {
        let templates = [
            HevyExerciseTemplate(
                id: "05293BCA",
                title: "Bench Press (Barbell)",
                type: "weight_reps",
                primaryMuscleGroup: .chest,
                secondaryMuscleGroups: [.triceps, .shoulders],
                isCustom: false
            ),
            HevyExerciseTemplate(
                id: "custom-1",
                title: "Banded Face Pull",
                type: "weight_reps",
                primaryMuscleGroup: .upperBack,
                secondaryMuscleGroups: [.shoulders, .traps],
                isCustom: true
            )
        ]

        let encoded = try FixtureCodec.encode(templates)
        let decoded = try FixtureCodec.decodeExerciseTemplates(encoded)
        #expect(decoded == templates)
    }

    @Test("Fixture URLs are named, not guessed")
    func fixtureURLsAreNamed() {
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        #expect(FixtureCodec.fixtureURL(named: "heavy-legs", in: dir).lastPathComponent == "heavy-legs.json")
        #expect(FixtureCodec.exerciseTemplatesURL(in: dir).lastPathComponent == "exercise-templates.json")
    }
}
