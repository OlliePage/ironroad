import Foundation
import Testing
import HevyKit

@testable import IronroadQA

// The exact workout JSON from
// `game/tests/HevyKitTests/HevyDecodingTests.swift`'s `fullWorkout` test, embedded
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
    func fixtureURLsAreNamed() throws {
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        #expect(try FixtureCodec.fixtureURL(named: "heavy-legs", in: dir).lastPathComponent == "heavy-legs.json")
        #expect(FixtureCodec.exerciseTemplatesURL(in: dir).lastPathComponent == "exercise-templates.json")
    }

    @Test("Fixture URLs collapse a directory-traversal attempt to a single component")
    func fixtureURLsRejectTraversal() throws {
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        let url = try FixtureCodec.fixtureURL(named: "../../etc/passwd", in: dir)
        #expect(url.path == "/tmp/qa-fixtures/passwd.json")
    }

    @Test("Fixture URLs do not double an existing .json extension")
    func fixtureURLsDoNotDoubleExtension() throws {
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        let url = try FixtureCodec.fixtureURL(named: "heavy-legs.json", in: dir)
        #expect(url.lastPathComponent == "heavy-legs.json")
    }

    @Test("A blank fixture name is rejected at fixtureURL itself, not only at a caller")
    func fixtureURLsRejectBlankName() {
        // Task 19 review, Important 3: this used to be enforced only by the
        // CLI parser (`QACommandLine`'s `--as` guard). `fixtureURL` is
        // public and reachable from every other caller — the `/dev` routes,
        // Task 20–25 command bodies — so without this, an empty name would
        // silently resolve to a sibling of the fixtures directory rather
        // than failing loudly. Both the literal empty string and a
        // whitespace-only name are checked, matching `QAText.isBlank`
        // everywhere else in this module.
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        #expect(throws: FixtureCodecError.blankFixtureName) {
            try FixtureCodec.fixtureURL(named: "", in: dir)
        }
        #expect(throws: FixtureCodecError.blankFixtureName) {
            try FixtureCodec.fixtureURL(named: "   ", in: dir)
        }
    }

    @Test("A name that only becomes blank after path-component reduction is rejected too")
    func fixtureURLsRejectNamesBlankOnlyAfterReduction() {
        // Fix round 2, Important 1: the blank check used to run on the raw
        // `name` before `lastPathComponent` reduced it — so none of these
        // three (none of them blank as typed) was ever caught:
        //   "/"    reduces to "/" itself, which is not `.isEmpty` and not
        //          whitespace, so a check for either misses it.
        //          `appendingPathComponent("/")` is then a no-op, so
        //          `.appendingPathExtension("json")` renamed the
        //          *directory's own* last component — a sibling of the
        //          fixtures directory, the exact defect Important 3 named.
        //   "//"   reduces the same way as "/".
        //   "a/  " reduces to "  " (two spaces) — invisible in a directory
        //          listing.
        // The guard now runs on the reduced `base`, so all three throw.
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        #expect(throws: FixtureCodecError.blankFixtureName) {
            try FixtureCodec.fixtureURL(named: "/", in: dir)
        }
        #expect(throws: FixtureCodecError.blankFixtureName) {
            try FixtureCodec.fixtureURL(named: "//", in: dir)
        }
        #expect(throws: FixtureCodecError.blankFixtureName) {
            try FixtureCodec.fixtureURL(named: "a/  ", in: dir)
        }
    }

    @Test("checkReservedName: false lets a name FixtureStash's workouts/ subdirectory cannot collide on through")
    func fixtureURLsCheckReservedNameCanBeDisabled() throws {
        // Mirrors what FixtureStash.workoutURL(id:) actually passes: with
        // the guard disabled, "exercise-templates" resolves normally rather
        // than throwing .reservedFixtureName, because in a `workouts/`
        // subdirectory this name can never collide with the library file,
        // which lives one level up.
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures/workouts", isDirectory: true)
        let url = try FixtureCodec.fixtureURL(named: "exercise-templates", in: dir, checkReservedName: false)
        #expect(url.path == "/tmp/qa-fixtures/workouts/exercise-templates.json")
    }

    @Test("A name reserved for the exercise-template library is rejected")
    func fixtureURLsRejectReservedName() {
        // Unlike FixtureStash, which keeps per-workout fixtures in their own
        // workouts/ subdirectory precisely to make this collision
        // impossible, this flat fixtures directory holds the per-workout
        // fixture and the shared "exercise-templates.json" library side by
        // side. Without this guard, "ironroad-qa capture <id> --as
        // exercise-templates" would silently overwrite the template library
        // every workout in the directory scores against. Checked
        // case-insensitively and with a trailing .json stripped first, so
        // both "Exercise-Templates" and "exercise-templates.json" are
        // caught, not only an exact lowercase match.
        let dir = URL(fileURLWithPath: "/tmp/qa-fixtures", isDirectory: true)
        #expect(throws: FixtureCodecError.reservedFixtureName("exercise-templates")) {
            try FixtureCodec.fixtureURL(named: "exercise-templates", in: dir)
        }
        #expect(throws: FixtureCodecError.reservedFixtureName("Exercise-Templates")) {
            try FixtureCodec.fixtureURL(named: "Exercise-Templates", in: dir)
        }
        #expect(throws: FixtureCodecError.reservedFixtureName("exercise-templates")) {
            try FixtureCodec.fixtureURL(named: "exercise-templates.json", in: dir)
        }
    }

    // MARK: - Fidelity beyond the happy path

    @Test("A workout exercising every field the endurance scorer reads survives the round trip")
    func enduranceFieldsRoundTrip() throws {
        // Distinct from `fullWorkoutJSON`: every set there has
        // distance/duration/custom-metric null, every set type is
        // warmup/normal, and there is only one exercise. Fidelity in
        // exactly these fields is this task's deliverable, so it needs its
        // own proof rather than riding on the happy-path sample.
        let workout = HevyWorkout(
            id: "endurance-1",
            title: "Long Ride",
            routineID: "route-9",
            description: "outdoor, felt the hill",
            startTime: "2022-03-01T09:00:00.500Z",
            endTime: "2022-03-01T11:15:30.250Z",
            updatedAt: "2022-03-01T11:16:00Z",
            createdAt: "2022-03-01T11:16:00Z",
            exercises: [
                HevyExercise(
                    index: 0,
                    title: "Cycling",
                    notes: "steady state",
                    exerciseTemplateID: "cycling-1",
                    supersetsID: nil,
                    sets: [
                        HevySet(
                            index: 0,
                            type: .normal,
                            weightKg: nil,
                            reps: nil,
                            distanceMeters: 32_000,
                            durationSeconds: 5_400,
                            rpe: 6,
                            customMetric: 210
                        ),
                        HevySet(
                            index: 1,
                            type: .unknown("cluster"),
                            weightKg: nil,
                            reps: nil,
                            distanceMeters: nil,
                            durationSeconds: 300,
                            rpe: nil,
                            customMetric: nil
                        )
                    ]
                ),
                HevyExercise(
                    index: 1,
                    title: "Row Intervals",
                    notes: nil,
                    exerciseTemplateID: "row-1",
                    supersetsID: 3,
                    sets: [
                        HevySet(
                            index: 0,
                            type: .dropset,
                            weightKg: nil,
                            reps: nil,
                            distanceMeters: 500,
                            durationSeconds: 120,
                            rpe: 8.5,
                            customMetric: nil
                        )
                    ]
                )
            ]
        )

        let encoded = try FixtureCodec.encode(workout)
        let decoded = try FixtureCodec.decodeWorkout(encoded)
        #expect(decoded == workout)
    }

    // MARK: - Rejects JSON that is not a usable workout

    @Test("An empty JSON object is rejected as not a workout")
    func emptyObjectRejected() throws {
        let error = #expect(throws: FixtureCodecError.self) {
            try FixtureCodec.decodeWorkout(Data("{}".utf8))
        }
        #expect(error == .notAWorkout(keysSeen: []))
    }

    @Test("An object with only unrecognised keys is rejected, naming the keys seen")
    func unrecognisedKeysRejected() throws {
        let error = #expect(throws: FixtureCodecError.self) {
            try FixtureCodec.decodeWorkout(Data(#"{"foo":1}"#.utf8))
        }
        #expect(error == .notAWorkout(keysSeen: ["foo"]))
    }

    @Test("A Hevy list envelope is rejected rather than silently accepted as an empty workout")
    func listEnvelopeRejected() throws {
        let json = #"{"page":1,"page_count":1,"workouts":[]}"#
        let error = #expect(throws: FixtureCodecError.self) {
            try FixtureCodec.decodeWorkout(Data(json.utf8))
        }
        #expect(error == .notAWorkout(keysSeen: ["page", "page_count", "workouts"]))
    }

    @Test("Invalid JSON throws a decoding error rather than being silently accepted")
    func invalidJSONThrows() {
        #expect(throws: DecodingError.self) {
            try FixtureCodec.decodeWorkout(Data())
        }
    }

    @Test("A workout with only an id and no exercises still decodes")
    func idOnlyWorkoutDecodes() throws {
        let workout = try FixtureCodec.decodeWorkout(Data(#"{"id":"w1"}"#.utf8))
        #expect(workout.id == "w1")
        #expect(workout.exercises == nil)
    }

    @Test("An unrecognised extra field is tolerated and known fields still decode")
    func unknownExtraFieldTolerated() throws {
        // Extra-field tolerance is load-bearing — Hevy adds fields without a
        // version bump — but is currently an accident of `JSONDecoder`'s
        // default rather than an asserted contract. Pin it here so a future
        // switch to a strict decoder fails this test rather than nothing.
        let json = #"{"id":"w1","exercises":[],"mystery_field":"unexpected"}"#
        let workout = try FixtureCodec.decodeWorkout(Data(json.utf8))
        #expect(workout.id == "w1")
        #expect(workout.exercises == [])
    }
}
