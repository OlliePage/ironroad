import Foundation
import Testing

@testable import HevyKit

// Decoding is tested against payloads shaped like the published schema rather
// than against the client, because the schema is the contract the whole XP
// pipeline sits on. A decode regression here is the one bug that silently
// loses training history.

private let decoder = JSONDecoder()

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try decoder.decode(type, from: Data(json.utf8))
}

@Suite("Workout decoding")
struct WorkoutDecodingTests {

    @Test("Decodes a full workout with nested exercises and sets")
    func fullWorkout() throws {
        let json = """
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
        let workout = try decode(HevyWorkout.self, json)

        #expect(workout.id == "b459cba5-cd6d-463c-abd6-54f8eafcadcb")
        #expect(workout.exercises?.count == 1)

        let exercise = try #require(workout.exercises?.first)
        #expect(exercise.exerciseTemplateID == "05293BCA")
        #expect(exercise.supersetsID == 7)
        #expect(exercise.supersetID == 7)
        #expect(exercise.sets?.count == 2)

        let sets = try #require(exercise.sets)
        #expect(sets[0].type == .warmup)
        #expect(sets[1].type == .normal)
        #expect(sets[1].weightKg == 100)
        #expect(sets[1].reps == 5)
        #expect(sets[1].rpe == 9.5)
    }

    @Test("Superset IDs accept legacy plural payloads but encode the observed singular key")
    func supersetKeyCompatibility() throws {
        let legacy = try decode(
            HevyExercise.self,
            #"{"supersets_id":9}"#
        )
        #expect(legacy.supersetsID == 9)
        #expect(legacy.supersetID == 9)

        let transitional = try decode(
            HevyExercise.self,
            #"{"superset_id":7,"supersets_id":9}"#
        )
        #expect(transitional.supersetID == 7)

        // The existing initializer label remains valid for source
        // compatibility, while new reads can use the canonical property.
        let sourceCompatible = HevyExercise(supersetsID: 11)
        #expect(sourceCompatible.supersetID == 11)

        let encoded = try JSONEncoder().encode(sourceCompatible)
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect((object["superset_id"] as? NSNumber)?.doubleValue == 11)
        #expect(object["supersets_id"] == nil)
    }

    @Test("Survives a workout with every optional field absent")
    func sparseWorkout() throws {
        let workout = try decode(HevyWorkout.self, #"{"id": "only-an-id"}"#)
        #expect(workout.id == "only-an-id")
        #expect(workout.exercises == nil)
        #expect(workout.title == nil)
    }

    @Test("Parses timestamps with and without fractional seconds")
    func timestamps() throws {
        let plain = try decode(HevyWorkout.self, #"{"start_time":"2021-09-14T12:00:00Z"}"#)
        #expect(plain.startDate != nil)

        let fractional = try decode(HevyWorkout.self, #"{"start_time":"2021-09-14T12:00:00.123Z"}"#)
        #expect(fractional.startDate != nil)

        let malformed = try decode(HevyWorkout.self, #"{"start_time":"not a date"}"#)
        #expect(malformed.startDate == nil)
        #expect(malformed.startTime == "not a date")
    }
}

@Suite("Lenient enums")
struct LenientEnumTests {

    @Test("Decodes the four documented set types", arguments: [
        ("normal", HevySetType.normal),
        ("warmup", HevySetType.warmup),
        ("dropset", HevySetType.dropset),
        ("failure", HevySetType.failure)
    ])
    func documentedSetTypes(raw: String, expected: HevySetType) throws {
        let set = try decode(HevySet.self, #"{"type":"\#(raw)"}"#)
        #expect(set.type == expected)
        #expect(set.type?.isRecognised == true)
    }

    @Test("An unrecognised set type decodes rather than throwing, and is flagged")
    func unknownSetType() throws {
        let set = try decode(HevySet.self, #"{"type":"myorep_match"}"#)
        #expect(set.type == .unknown("myorep_match"))
        #expect(set.type?.isRecognised == false)
    }

    @Test("Round-trips all twenty documented muscle groups")
    func muscleGroupRoundTrip() throws {
        for group in HevyMuscleGroup.documented {
            let decoded = HevyMuscleGroup(rawValue: group.rawValue)
            #expect(decoded == group, "\(group.rawValue) did not round-trip")
        }
        #expect(HevyMuscleGroup.documented.count == 20)
    }

    @Test("Snake-cased muscle groups map to their camelCase cases")
    func muscleGroupSnakeCase() throws {
        #expect(HevyMuscleGroup(rawValue: "upper_back") == .upperBack)
        #expect(HevyMuscleGroup(rawValue: "lower_back") == .lowerBack)
        #expect(HevyMuscleGroup(rawValue: "full_body") == .fullBody)
    }

    @Test("An unrecognised muscle group preserves its raw value")
    func unknownMuscleGroup() throws {
        #expect(HevyMuscleGroup(rawValue: "rotator_cuff") == .unknown("rotator_cuff"))
    }
}

@Suite("Exercise template decoding")
struct ExerciseTemplateTests {

    @Test("Reads primary as a scalar and secondaries as an array")
    func muscleGroupShape() throws {
        let json = """
        {
          "id": "05293BCA",
          "title": "Bench Press (Barbell)",
          "type": "weight_reps",
          "primary_muscle_group": "chest",
          "secondary_muscle_groups": ["triceps", "shoulders"],
          "is_custom": false
        }
        """
        let template = try decode(HevyExerciseTemplate.self, json)
        #expect(template.primaryMuscleGroup == .chest)
        #expect(template.secondaryMuscleGroups == [.triceps, .shoulders])
        #expect(template.isCustom == false)
    }

    @Test("Handles a template with no secondary muscle groups")
    func noSecondaries() throws {
        let json = #"{"id":"x","primary_muscle_group":"calves","secondary_muscle_groups":[]}"#
        let template = try decode(HevyExerciseTemplate.self, json)
        #expect(template.primaryMuscleGroup == .calves)
        #expect(template.secondaryMuscleGroups == [])
    }
}

@Suite("Workout events")
struct WorkoutEventTests {

    @Test("Distinguishes updated from deleted without a discriminator")
    func eventBranching() throws {
        let updated = try decode(
            HevyWorkoutEvent.self,
            #"{"type":"updated","workout":{"id":"w1"}}"#
        )
        #expect(updated == .updated(HevyWorkout(id: "w1")))

        let deleted = try decode(
            HevyWorkoutEvent.self,
            #"{"type":"deleted","id":"w2","deleted_at":"2021-09-13T12:00:00Z"}"#
        )
        #expect(deleted == .deleted(id: "w2", deletedAt: "2021-09-13T12:00:00Z"))
    }

    @Test("A deleted event without deleted_at still decodes")
    func deletedWithoutTimestamp() throws {
        let event = try decode(HevyWorkoutEvent.self, #"{"type":"deleted","id":"w3"}"#)
        #expect(event == .deleted(id: "w3", deletedAt: nil))
    }

    @Test("An unrecognised event type is preserved rather than dropped")
    func unknownEvent() throws {
        let event = try decode(HevyWorkoutEvent.self, #"{"type":"archived","id":"w4"}"#)
        #expect(event == .unknown(type: "archived"))
    }
}

@Suite("Pagination")
struct PaginationTests {

    @Test("Finds the items array whatever the resource calls it", arguments: [
        "workouts", "events", "exercise_templates", "routine_folders"
    ])
    func itemsKey(name: String) throws {
        let json = #"{"page":1,"page_count":3,"\#(name)":[{"id":"a"},{"id":"b"}]}"#
        let page = try decode(HevyPage<HevyWorkout>.self, json)
        #expect(page.page == 1)
        #expect(page.pageCount == 3)
        #expect(page.items.count == 2)
        #expect(page.items.first?.id == "a")
    }

    @Test("Defaults pagination fields when absent")
    func missingPagination() throws {
        let page = try decode(HevyPage<HevyWorkout>.self, #"{"workouts":[]}"#)
        #expect(page.page == 1)
        #expect(page.pageCount == 1)
        #expect(page.items.isEmpty)
    }
}

@Suite("Error classification")
struct HevyErrorTests {

    @Test("Auth failures are never retried and always surface")
    func authIsLoud() {
        let error = HevyError.unauthorised(status: 401)
        #expect(error.isRetryable == false)
        #expect(error.demandsAttention)
    }

    @Test("Transient faults are retryable")
    func transientIsRetryable() {
        #expect(HevyError.serverError(status: 503, body: "").isRetryable)
        #expect(HevyError.rateLimited(retryAfter: 30).isRetryable)
        #expect(HevyError.transport(underlying: "timeout").isRetryable)
    }

    @Test("A schema change surfaces rather than being swallowed")
    func decodingIsLoud() {
        let error = HevyError.decodingFailed(underlying: "keyNotFound", body: "{}")
        #expect(error.isRetryable == false)
        #expect(error.demandsAttention)
    }

    /// An error's words are logged and kept in the database.
    @Test("An error says how much Hevy answered and never what", arguments: [
        HevyError.serverError(status: 502, body: "echo of a key"), .badRequest(status: 404, body: "echo of a key"),
        .decodingFailed(underlying: "no value at workouts.0.id", body: "echo of a key")
    ])
    func neverRepeatsHevysWords(error: HevyError) {
        #expect(!"\(error)".contains("echo"))
    }
}
