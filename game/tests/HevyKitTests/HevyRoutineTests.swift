import Foundation
import IronroadCore
import Testing

@testable import HevyKit

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}

/// Sanitised fixture in the documented shape (Hevy schema, 4 Oct 2026).
private let routineJSON = """
{
  "id": "r-push", "title": "Push A", "folder_id": 42,
  "updated_at": "2026-10-01T18:00:00Z", "created_at": "2026-09-01T18:00:00Z",
  "exercises": [
    { "index": 0, "title": "Bench Press (Barbell)", "notes": "Pause on the chest",
      "exercise_template_id": "BENCH", "superset_id": null, "rest_seconds": "90",
      "sets": [
        { "index": 0, "type": "warmup", "weight_kg": 40, "reps": 10, "rep_range": null,
          "distance_meters": null, "duration_seconds": null, "rpe": null, "custom_metric": null },
        { "index": 1, "type": "normal", "weight_kg": 80, "reps": null,
          "rep_range": { "start": 8, "end": 10 } },
        { "index": 2, "type": "failure", "weight_kg": 80, "reps": 8 }
      ] },
    { "index": 1, "title": "Pull Up", "exercise_template_id": "PULLUP", "superset_id": 1, "rest_seconds": 120,
      "sets": [ { "index": 0, "type": "normal", "reps": 8 } ] },
    { "index": 2, "title": "My Cable Thing", "exercise_template_id": "CUSTOM", "superset_id": 1, "rest_seconds": null,
      "sets": [ { "index": 0, "type": "normal", "weight_kg": 30, "reps": 12 } ] },
    { "index": 3, "title": "Running", "exercise_template_id": "AC1BB830", "rest_seconds": "oops",
      "sets": [ { "index": 0, "type": "normal", "distance_meters": 5000, "duration_seconds": 1500 } ] }
  ]
}
"""

private let templates: [String: HevyExerciseTemplate] = [
    "BENCH": .init(id: "BENCH", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
                   secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false),
    "PULLUP": .init(id: "PULLUP", title: "Pull Up", type: "bodyweight_reps", primaryMuscleGroup: .lats,
                    secondaryMuscleGroups: [.biceps], isCustom: false),
    "CUSTOM": .init(id: "CUSTOM", title: "My Cable Thing", type: "weight_reps", primaryMuscleGroup: .chest, isCustom: true),
    "AC1BB830": .init(id: "AC1BB830", title: "Running", type: "distance_duration", primaryMuscleGroup: .cardio, isCustom: false)
]

private let plannedAt = ISO8601DateFormatter().date(from: "2026-10-07T17:00:00Z")!

private func context(_ version: ScoringVersion = .current, energy: Double = 1,
                     outfit: [WornOutfitPiece] = []) -> RoutinePlanAdapter.Context {
    .init(sessionID: "plan-1", plannedAt: plannedAt, version: version, bodyMassKilograms: 80,
          energyMultiplier: energy, energyAssumption: .energyAtTodaysTier, outfit: outfit)
}

@Suite("Hevy routines")
struct HevyRoutineDecodingTests {

    @Test("A routine keeps its order, rest, supersets, notes and rep ranges")
    func decodesRoutine() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        #expect(routine.id == "r-push")
        #expect(routine.folderID == 42)
        #expect(routine.revision == "2026-10-01T18:00:00Z")
        let exercises = try #require(routine.exercises)
        #expect(exercises.map(\.title) == ["Bench Press (Barbell)", "Pull Up", "My Cable Thing", "Running"])
        #expect(exercises.map(\.restSeconds) == [90, 120, nil, nil])
        #expect(exercises.map(\.supersetID) == [nil, 1, 1, nil])
        #expect(exercises[0].notes == "Pause on the chest")
        let ranged = try #require(exercises[0].sets?[1])
        #expect(ranged.repRange == HevyRepRange(start: 8, end: 10))
        #expect(ranged.plannedRepetitions == 8)
        #expect(ranged.repetitionsFromRange)
        #expect(exercises[0].sets?[2].repetitionsFromRange == false)
        #expect(exercises[1].sets?[0].weightKg == nil)
    }

    @Test("Missing or odd fields decode as absent, never as a failure or a zero")
    func tolerant() throws {
        let routine = try decode(HevyRoutine.self, #"{"id":"x","folder_id":"7","exercises":[{"sets":[{"rep_range":{"start":null,"end":12}}]}]}"#)
        #expect(routine.folderID == 7)
        #expect(routine.title == nil)
        let set = try #require(routine.exercises?.first?.sets?.first)
        #expect(set.plannedRepetitions == nil)
        #expect(set.type == nil)
        #expect(try decode(HevyRoutine.self, #"{"folder_id":null}"#).folderID == nil)
        #expect(try decode(HevyRoutineFolder.self, #"{"id":3,"index":1,"title":"Running"}"#).id == 3)
    }

    @Test("The single-routine response decodes wrapped or bare")
    func envelope() throws {
        #expect(try decode(HevyRoutineEnvelope.self, #"{"routine":{"id":"a","title":"Legs"}}"#).routine.title == "Legs")
        #expect(try decode(HevyRoutineEnvelope.self, #"{"id":"b","title":"Pull"}"#).routine.id == "b")
    }

    @Test("A malformed library page fails instead of reading as empty")
    func strictPages() throws {
        let page = try decode(HevyRoutinesPage.self, #"{"page":1,"page_count":2,"routines":[{"id":"a"}]}"#)
        #expect(page.value.items.count == 1)
        #expect(throws: (any Error).self) { try decode(HevyRoutinesPage.self, #"{"page":1,"page_count":1,"routines":"nope"}"#) }
        #expect(throws: (any Error).self) { try decode(HevyRoutinesPage.self, #"{"page":1,"routines":[]}"#) }
        #expect(throws: (any Error).self) { try decode(HevyRoutinesPage.self, #"{"page":3,"page_count":2,"routines":[{"id":"a"}]}"#) }
        let folders = try decode(HevyRoutineFoldersPage.self, #"{"page":1,"page_count":1,"routine_folders":[{"id":1,"title":"PPL"}]}"#)
        #expect(folders.value.items.first?.title == "PPL")
        #expect(throws: (any Error).self) { try decode(HevyRoutineFoldersPage.self, #"{"page":1,"page_count":1,"folders":[]}"#) }
    }
}

@Suite("Hevy routine library")
struct HevyRoutineLibraryTests {
    private func routine(_ id: String, folder: Int?) -> HevyRoutine { .init(id: id, title: id, folderID: folder) }

    @Test("Every page is read once, folders keep Hevy's order and loose routines come last")
    func library() async throws {
        let routinePages: [Int: HevyPage<HevyRoutine>] = [
            1: .init(page: 1, pageCount: 3, items: [routine("push", folder: 2), routine("full", folder: nil)]),
            2: .init(page: 2, pageCount: 3, items: [routine("easy", folder: 1), routine("push", folder: 2)]),
            3: .init(page: 3, pageCount: 3, items: [routine("pull", folder: 2), routine("orphan", folder: 99)])
        ]
        let folderPages: [Int: HevyPage<HevyRoutineFolder>] = [
            1: .init(page: 1, pageCount: 1, items: [.init(id: 1, index: 1, title: "Running"), .init(id: 2, index: 0, title: "Push Pull Legs")])
        ]
        var requested: [Int] = []
        let library = try await HevyRoutineLibrary.fetch(
            fetchedAt: plannedAt,
            routinesPage: { page in requested.append(page); return routinePages[page]! },
            foldersPage: { folderPages[$0]! })
        #expect(requested == [1, 2, 3])
        #expect(library.folders.map(\.title) == ["Push Pull Legs", "Running", HevyRoutineLibrary.unfolderedTitle])
        #expect(library.folders.map { $0.routines.compactMap(\.id) } == [["push", "pull"], ["easy"], ["full", "orphan"]])
        #expect(library.routineCount == 5)
        #expect(library.routine(id: "easy")?.folderID == 1)
        #expect(library.fetchedAt == plannedAt)
    }

    @Test("A failed page fails the whole fetch, so a partial library never shows")
    func partialFailure() async {
        struct Offline: Error {}
        await #expect(throws: Offline.self) {
            try await HevyRoutineLibrary.fetch(
                fetchedAt: plannedAt,
                routinesPage: { page in
                    if page == 2 { throw Offline() }
                    return .init(page: page, pageCount: 2, items: [.init(id: "a", title: "A")])
                },
                foldersPage: { .init(page: $0, pageCount: 1, items: []) })
        }
        await #expect(throws: HevyRoutineLibrary.FetchError.pageMismatch(requested: 1, received: 2)) {
            try await HevyRoutineLibrary.fetch(
                fetchedAt: plannedAt,
                routinesPage: { _ in .init(page: 2, pageCount: 2, items: []) },
                foldersPage: { .init(page: $0, pageCount: 1, items: []) })
        }
    }

    @Test("A page count that changes mid-fetch fails rather than risk a missing routine")
    func shiftingPages() async {
        await #expect(throws: HevyRoutineLibrary.FetchError.libraryChangedDuringFetch) {
            try await HevyRoutineLibrary.fetch(
                fetchedAt: plannedAt,
                routinesPage: { page in .init(page: page, pageCount: page == 1 ? 2 : 3, items: [.init(id: "r\(page)")]) },
                foldersPage: { .init(page: $0, pageCount: 1, items: []) })
        }
    }

    @Test("An empty library is empty only when every page says so")
    func emptyLibrary() async throws {
        let library = try await HevyRoutineLibrary.fetch(
            fetchedAt: plannedAt,
            routinesPage: { .init(page: $0, pageCount: 0, items: []) },
            foldersPage: { .init(page: $0, pageCount: 0, items: []) })
        #expect(library.isEmpty)
        #expect(library.folders.isEmpty)
    }
}

@Suite("Routine to planned session")
struct RoutinePlanAdapterTests {

    @Test("Lifting goes through ingest's adapter; refused work is listed with ingest's reason")
    func adapts() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        #expect(session.title == "Push A")
        #expect(session.exercises.map(\.id) == ["BENCH", "PULLUP"])
        // The rep range counts from its bottom: 8, shown as one number.
        #expect(session.exercises[0].sets.map(\.repetitions) == [10, 8, 8])
        #expect(session.exercises[0].sets.map(\.kind) == [.warmup, .normal, .failure])
        // Pull-ups take the player's body mass as their load.
        #expect(session.exercises[1].sets.first?.weightKilograms == 80)
        #expect(session.coverage.exerciseCount == 4)
        #expect(session.coverage.estimatedExerciseCount == 3)
        #expect(!session.coverage.isComplete)
        #expect(session.coverage.notEstimated.map(\.exerciseTitle) == ["My Cable Thing"])
        #expect(session.coverage.notEstimated.first?.kind == .customExercise)
        #expect(session.coverage.notEstimated.first?.reason == "Not yet known to the road")
        #expect(session.assumptions == [.energyAtTodaysTier, .repRangeFromBottom, .failureSetAtPlannedReps, .latestBodyMass])
        #expect(session.exerciseTitles["BENCH"] == "Bench Press (Barbell)")
    }

    @Test("Under v8 a custom exercise is estimated like any other, so nothing is left out")
    func customExerciseUnderV8() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context(.v8))
        #expect(session.exercises.map(\.id) == ["BENCH", "PULLUP", "CUSTOM"])
        #expect(session.exercises.last?.attribution == [.init(skill: .chest, share: 1)])
        #expect(session.exerciseTitles["CUSTOM"] == "My Cable Thing")
        #expect(session.coverage.notEstimated.isEmpty)
        #expect(session.coverage.isComplete)
    }

    @Test("Under v8 a custom exercise nobody has reviewed is estimated only where it carries a weight")
    func unreviewedCustomsUnderV8() {
        func custom(_ id: String, _ type: String, _ main: HevyMuscleGroup) -> HevyExerciseTemplate {
            .init(id: id, title: id, type: type, primaryMuscleGroup: main, secondaryMuscleGroups: [], isCustom: true)
        }
        let mine = ["LOADED": custom("LOADED", "weight_reps", .chest), "VEST": custom("VEST", "bodyweight_weighted", .chest),
                    "STRETCH": custom("STRETCH", "duration", .hamstrings)]
        let routine = HevyRoutine(id: "r", title: "Mine", exercises: [
            .init(index: 0, title: "LOADED", exerciseTemplateID: "LOADED",
                  sets: [.init(index: 0, type: .normal, weightKg: 40, reps: 8), .init(index: 1, type: .normal, reps: 8)]),
            .init(index: 1, title: "VEST", exerciseTemplateID: "VEST",
                  sets: [.init(index: 0, type: .normal, weightKg: 10, reps: 8), .init(index: 1, type: .normal, reps: 8)]),
            .init(index: 2, title: "STRETCH", exerciseTemplateID: "STRETCH", sets: [.init(index: 0, type: .normal, durationSeconds: 30)])
        ])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: mine, context: context(.v8))
        #expect(session.exercises.map(\.id) == ["LOADED", "VEST"])
        #expect(session.exercises.map { $0.sets.map(\.weightKilograms) } == [[40], [90]])
        #expect(!session.coverage.isComplete)
        #expect(session.coverage.notEstimated.map(\.exerciseTitle) == ["LOADED", "VEST", "STRETCH"])
        // A weight can be typed on the first, so its set stays editable. A
        // body-mass row has nowhere to type one.
        #expect(session.coverage.notEstimated.map(\.kind) == [.noWeight, .customExercise, .customExercise])
        #expect(session.coverage.notEstimated.map(\.setIndices) == [[1], [1], nil])
        #expect(session.unweightedExercises.map(\.id) == ["LOADED"])

        let weighed = RoutinePlanAdapter.plannedSession(
            routine: routine, templates: mine, overrides: [.init(exerciseIndex: 0, setIndex: 1, weightKilograms: 40)], context: context(.v8))
        #expect(weighed.exercises.first?.sets.count == 2)
        #expect(weighed.coverage.notEstimated.map(\.exerciseTitle) == ["VEST", "STRETCH"])
    }

    @Test("A run is priced by the activity scorer from its planned distance and time")
    func cardio() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        let activity = try #require(session.activities.first)
        let record = ActivityRecord(recordID: "x", source: .hevy, sourceWorkoutID: "plan-1", activity: .running,
                                    windowStart: plannedAt, windowEnd: plannedAt, windowIsExact: false, occurredAt: plannedAt,
                                    activeSeconds: 1500, elapsedSeconds: nil, distanceMetres: 5000, averageWatts: nil)
        let score = try ActivityScoring.score(record.evidence(), version: .current)
        #expect(activity.baseXPBySkill == score.skillShares)
        #expect(activity.title == "Running")
    }

    @Test("A run with no planned time is not estimated, and says why")
    func cardioWithoutInputs() throws {
        let routine = HevyRoutine(id: "r", title: "5 km easy", exercises: [
            .init(index: 0, title: "Running", exerciseTemplateID: "AC1BB830", sets: [.init(index: 0, type: .normal, distanceMeters: 5000)])
        ])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        #expect(session.activities.isEmpty)
        #expect(session.coverage.estimatedExerciseCount == 0)
        #expect(!session.coverage.isEstimatedAtAll)
        #expect(session.coverage.notEstimated.count == 1)
        #expect(session.coverage.notEstimated[0].reason != "")
    }

    @Test("A set with no planned weight is left out, never scored as zero or a guess")
    func missingWeight() throws {
        let routine = HevyRoutine(id: "r", title: "Push", exercises: [
            .init(index: 0, title: "Bench", exerciseTemplateID: "BENCH", sets: [
                .init(index: 0, type: .normal, weightKg: 80, reps: 8),
                .init(index: 1, type: .normal, weightKg: nil, reps: 8)
            ])
        ])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        #expect(session.exercises[0].sets.count == 1)
        #expect(session.coverage.estimatedExerciseCount == 1)
        #expect(!session.coverage.isComplete)
        #expect(session.coverage.notEstimated.count == 1)
        #expect(session.coverage.notEstimated.first?.sourceSetIndex == 1)
        #expect(session.coverage.notEstimated.first?.setIndices == [1])
        #expect(session.coverage.notEstimated.first?.kind == .noWeight)
    }

    private func unweightedRoutine(weights: [[Double?]]) -> HevyRoutine {
        HevyRoutine(id: "r", title: "Upper", exercises: weights.enumerated().map { index, row in
            .init(index: Double(index), title: "Lift \(index)", exerciseTemplateID: "BENCH",
                  sets: row.enumerated().map { .init(index: Double($0.offset), type: .normal, weightKg: $0.element, reps: 8) })
        })
    }

    @Test("Three exercises of three or four unweighted sets give three entries, not ten")
    func unweightedSetsCollapse() {
        let routine = unweightedRoutine(weights: [[nil, nil, nil, nil], [nil, nil, nil], [nil, nil, nil]])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        #expect(session.coverage.notEstimated.count == 3)
        #expect(session.coverage.notEstimated.allSatisfy { $0.kind == .noWeight })
        #expect(session.coverage.notEstimated.map(\.sourceExerciseIndex) == [0, 1, 2])
        // Every set of each exercise is covered, so each is a whole-exercise gap.
        #expect(session.coverage.notEstimated.allSatisfy { $0.sourceSetIndex == nil })
        #expect(session.coverage.notEstimated.map(\.setIndices) == [[0, 1, 2, 3], [0, 1, 2], [0, 1, 2]])
        #expect(session.coverage.notEstimated.allSatisfy { $0.reason == "No weight yet" })
        #expect(session.coverage.notEstimatedExerciseCount == 3)
        #expect(session.exercises.isEmpty)
    }

    @Test("An unweighted exercise is editable with empty weights, scores nothing, then scores exactly what the engine does",
          arguments: [context(), context(.v9, outfit: [.init(itemID: "helm", multiplier: 2)])])
    func unweightedExerciseIsEditable(context: RoutinePlanAdapter.Context) throws {
        let routine = unweightedRoutine(weights: [[nil, nil, nil]])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context)
        let empty = XPForecastScoringContextPayload(session: session, totalsBefore: [:], rollingBests: [:])
        #expect(empty.exercises.count == 1)
        #expect(empty.exercises[0].id == "BENCH")
        #expect(empty.exercises[0].sets.map(\.weightKilograms) == [0, 0, 0])
        #expect(empty.exercises[0].sets.map(\.repetitions) == [8, 8, 8])
        #expect(!empty.exercises[0].attribution.isEmpty)
        let none = try empty.creditedXP()
        #expect(none.total == 0)
        #expect(none.bySet["BENCH"] == [0, 0, 0])

        let weighed = empty.exercises.map { exercise in
            XPForecastScoringContextPayload.Exercise(
                id: exercise.id, attribution: exercise.attribution,
                sets: exercise.sets.map { .init(weightKilograms: 60, repetitions: $0.repetitions, kind: $0.kind) })
        }
        let afterEdit = try empty.creditedXP(exercises: weighed)
        let overrides = (0..<3).map { RoutinePlanOverride(exerciseIndex: 0, setIndex: $0, weightKilograms: 60) }
        let planned = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, overrides: overrides, context: context)
        let reference = try XPForecastScoringContextPayload(session: planned, totalsBefore: [:], rollingBests: [:]).creditedXP()
        #expect(afterEdit.total > 0)
        #expect(abs(afterEdit.total - reference.total) < 1e-6, "\(afterEdit.total) vs \(reference.total)")
        // Set order differs in the last bit between the two routes to the same sum.
        #expect(zip(afterEdit.bySet["BENCH"] ?? [], reference.bySet["BENCH"] ?? []).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(afterEdit.bySet["BENCH"]?.count == 3)
        // The saved override is the only change: the exercise leaves the gaps.
        #expect(planned.coverage.notEstimated.isEmpty)
        #expect(planned.coverage.isComplete)
    }

    @Test("A partly weighed exercise keeps its empty sets in routine order and stays a gap until they are weighed")
    func partlyWeighed() throws {
        let routine = unweightedRoutine(weights: [[nil, 80, nil]])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        #expect(session.coverage.notEstimated.count == 1)
        #expect(session.coverage.notEstimated[0].setIndices == [0, 2])
        #expect(session.coverage.notEstimated[0].sourceSetIndex == 0)
        let sets = session.editableSets(exerciseID: "BENCH")
        #expect(sets.map(\.weightKilograms) == [0, 80, 0])
        #expect(sets.map { $0.coordinate?.setIndex } == [0, 1, 2])
        let context = XPForecastScoringContextPayload(session: session, totalsBefore: [:], rollingBests: [:])
        let rows = try context.creditedXP().bySet["BENCH"] ?? []
        #expect(rows.count == 3)
        #expect(rows[0] == 0 && rows[2] == 0 && rows[1] > 0)
    }

    @Test("An exercise with no sets planned says why it is not estimated")
    func noSets() {
        let routine = HevyRoutine(id: "r", title: "Push", exercises: [
            .init(index: 0, title: "Bench", exerciseTemplateID: "BENCH", sets: []),
            .init(index: 1, title: "Bench again", exerciseTemplateID: "BENCH", sets: [.init(index: 0, type: .normal, weightKg: 60, reps: 8)])
        ])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        #expect(session.coverage.estimatedExerciseCount == 1)
        #expect(session.coverage.notEstimated == [.init(exerciseTitle: "Bench", reason: RoutinePlanAdapter.noSetsPlanned, sourceExerciseIndex: 0, kind: .noSetsPlanned)])
        #expect(RoutinePlanAdapter.noSetsPlanned == "No sets planned")
    }

    @Test("An assisted set with no assistance planned is labelled, not silently full body weight")
    func bareAssisted() {
        var withAssisted = templates
        withAssisted["ASSIST"] = .init(id: "ASSIST", title: "Pull Up (Assisted)", type: "bodyweight_assisted",
                                       primaryMuscleGroup: .lats, isCustom: false)
        let routine = HevyRoutine(id: "r", title: "Pull", exercises: [
            .init(index: 0, title: "Pull Up (Assisted)", exerciseTemplateID: "ASSIST", sets: [.init(index: 0, type: .normal, reps: 8)])
        ])
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: withAssisted, context: context())
        #expect(session.assumptions.contains(.noAddedWeightPlanned))
        let planned = HevyRoutine(id: "r", title: "Pull", exercises: [
            .init(index: 0, title: "Pull Up (Assisted)", exerciseTemplateID: "ASSIST", sets: [.init(index: 0, type: .normal, weightKg: 20, reps: 8)])
        ])
        #expect(!RoutinePlanAdapter.plannedSession(routine: planned, templates: withAssisted, context: context())
            .assumptions.contains(.noAddedWeightPlanned))
    }

    @Test("Overrides change the plan only, and the plan says so")
    func overrides() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        let session = RoutinePlanAdapter.plannedSession(
            routine: routine, templates: templates,
            overrides: [.init(exerciseIndex: 0, setIndex: 1, weightKilograms: 82.5, repetitions: 10)],
            context: context())
        #expect(session.exercises[0].sets[1] == .init(weightKilograms: 82.5, repetitions: 10, kind: .normal))
        #expect(session.assumptions.contains(.plannedOverride))
        // The override replaced the only ranged set, so no range is assumed.
        #expect(!session.assumptions.contains(.repRangeFromBottom))
        // The routine itself is untouched.
        #expect(routine.exercises?[0].sets?[1].weightKg == 80)
    }

    /// One exercise of the given Hevy type, estimated with its changes.
    private func changed(_ type: String, _ sets: [HevyRoutineSet], _ overrides: [RoutinePlanOverride]) -> XPForecast.PlannedSession {
        RoutinePlanAdapter.plannedSession(
            routine: HevyRoutine(id: "r", title: "Core", exercises: [.init(index: 0, title: "Hold", exerciseTemplateID: "HOLD", sets: sets)]),
            templates: ["HOLD": .init(id: "HOLD", title: "Hold", type: type, primaryMuscleGroup: .abdominals, isCustom: false)],
            overrides: overrides, context: context())
    }

    @Test("A hold is estimated at the repetitions the plan gives it, in a changed set and an added one")
    func changedHold() {
        let session = changed("duration", (0..<2).map { .init(index: Double($0), type: .normal, durationSeconds: 60) },
                              [.init(exerciseIndex: 0, setIndex: 1, repetitions: 21), .init(exerciseIndex: 0, setIndex: 2, repetitions: 20)])
        #expect(session.exercises.first?.sets.map(\.repetitions) == [20, 21, 20])
        #expect(session.coverage.isComplete)
    }

    @Test("A set added to a bodyweight exercise keeps the weight added or taken off in the one before it",
          arguments: [("bodyweight_weighted", 100.0), ("bodyweight_assisted", 60.0)])
    func addedBodyweightSet(type: String, load: Double) {
        let session = changed(type, [.init(index: 0, type: .normal, weightKg: 20, reps: 8)],
                              [.init(exerciseIndex: 0, setIndex: 1, repetitions: 6, kind: "normal")])
        #expect(session.exercises.first?.sets.map(\.weightKilograms) == [load, load])
        #expect(!session.assumptions.contains(.noAddedWeightPlanned))
    }

    @Test("An added set keeps the number it was saved with, so the next change to it finds it", arguments: [60.0, nil])
    func addedSetKeepsItsNumber(weight: Double?) {
        let session = changed("weight_reps", (0..<3).map { .init(index: Double($0), type: .normal, weightKg: weight, reps: 8) },
                              [.init(exerciseIndex: 0, setIndex: 4, weightKilograms: weight, repetitions: 6, kind: "normal")])
        let numbers = weight == nil ? session.unweightedExercises.first?.sets.map(\.coordinate.setIndex)
            : session.sourceCoordinatesByExerciseID["HOLD"]?.map(\.setIndex)
        #expect(numbers == [0, 1, 2, 4])
    }

    @Test("A planned routine forecasts what the same workout would score at ingest",
          arguments: [ScoringVersion.current, .v8])
    func parityWithIngest(_ version: ScoringVersion) throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        let session = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context(version, energy: 0.5))
        // A trained player: the level multiplier and the rolling best are live.
        var accumulator = Projection.Accumulator(versions: ScoringVersion.registry)
        for week in 0..<8 {
            try accumulator.append(.workout(WorkoutEntry(
                id: "h\(week)", occurredAt: plannedAt.addingTimeInterval(Double(week - 9) * 7 * 86_400),
                scoringVersion: version.id,
                exercises: [.init(id: "BENCH", sets: Array(repeating: .init(weightKilograms: 85, repetitions: 6, kind: .normal), count: 4),
                                  attribution: [.init(skill: .chest, share: 1), .init(skill: .triceps, share: 0.33), .init(skill: .shoulders, share: 0.33)])],
                energyMultiplier: 1, bodyMassKilograms: 80, deleted: false)))
        }
        let state = XPForecast.State(accumulator: accumulator, asOf: plannedAt.addingTimeInterval(-3600),
                                     kineticsWallet: .init(balance: 0, remainderUnits: 0))
        let totalsBefore = try accumulator.totals(evaluateDecayThrough: plannedAt)
        #expect(totalsBefore[.chest]!.level > 1)
        let forecast = try XPForecast.forecast(state: state, sessions: [session], horizon: plannedAt)

        // The same sets logged as a real workout, through ingest's adapter and scorer.
        let logged = HevyWorkout(id: "w", title: "Push A", startTime: "2026-10-07T17:00:00Z", endTime: "2026-10-07T17:00:00Z",
                                 exercises: routine.exercises!.map { exercise in
            HevyExercise(index: exercise.index, title: exercise.title, exerciseTemplateID: exercise.exerciseTemplateID,
                         sets: exercise.sets!.map { HevySet(index: $0.index, type: $0.type, weightKg: $0.weightKg,
                                                           reps: $0.reps ?? $0.repRange?.start, distanceMeters: $0.distanceMeters,
                                                           durationSeconds: $0.durationSeconds) })
        })
        let adapted = WorkoutAdapter.adapt(workout: logged, templates: templates,
                                           configuration: BodyweightConfiguration(bodyMassKilograms: 80),
                                           lifting: version.lifting, activityExerciseIndices: [3])
        #expect(adapted.exercises.map(\.id) == session.exercises.map(\.id))
        let withBests = adapted.exercises.map {
            LiftingXP.Exercise(id: $0.id, sets: $0.sets, attribution: $0.attribution, rollingBest: accumulator.rollingBests[$0.id])
        }
        #expect(withBests[0].rollingBest != nil)
        let scored = try WorkoutScoring.calculate(exercises: withBests, at: plannedAt, version: version,
                                                  totalsBefore: totalsBefore, bodyMassKilograms: 80)
        let liftingXP = scored.progressionBeforeEnergy.xpBySkill.values.reduce(0, +) * 0.5
        let liftingForecast = forecast.sessions[0].exercises.reduce(0) { $0 + $1.xp }
        #expect(abs(liftingForecast - liftingXP) < 1e-6)
        #expect(forecast.sessions[0].xpBySkill[.endurance, default: 0] > 0)
    }

    @Test("An equipped Barbell boosts a planned bench exactly as it would a real one")
    func equipment() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        let boosts = EquipmentCatalog.ironboundBarbell.xpBoosts
        let plain = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: context())
        let boosted = RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: .init(
            sessionID: "plan-1", plannedAt: plannedAt, version: .current, bodyMassKilograms: 80, energyMultiplier: 1,
            energyAssumption: .energyAtTodaysTier, equipmentBoosts: boosts))
        #expect(plain.modifiersByExerciseID.isEmpty)
        #expect(boosted.modifiersByExerciseID == EquipmentXPModifier.modifiers(
            boosts: boosts, taggedExerciseIDs: EquipmentExerciseTags.taggedExerciseIDs(templatesByID: templates)))
        #expect(boosted.modifiersByExerciseID["BENCH"] != nil)
    }

    @Test("A worn outfit multiplies every lifting skill a planned session trains, on top of equipment, and leaves cardio alone")
    func outfit() throws {
        let routine = try decode(HevyRoutine.self, routineJSON)
        func modifiers(_ boosts: [EquipmentXPBoost]) -> [String: [Skill: Double]] {
            RoutinePlanAdapter.plannedSession(routine: routine, templates: templates, context: .init(
                sessionID: "plan-1", plannedAt: plannedAt, version: .v9, bodyMassKilograms: 80, energyMultiplier: 1,
                energyAssumption: .energyAtTodaysTier, equipmentBoosts: boosts,
                outfit: [.init(itemID: "helm", multiplier: 2), .init(itemID: "boots", multiplier: 1.5)])).modifiersByExerciseID
        }
        // Version 9 scores the player's own exercise, as version 8 does, so the outfit multiplies it too.
        #expect(modifiers([]) == ["BENCH": [.chest: 3, .triceps: 3, .shoulders: 3], "PULLUP": [.back: 3, .biceps: 3],
                                  "CUSTOM": [.chest: 3]])

        let barbell = EquipmentCatalog.ironboundBarbell.xpBoosts
        let chest = try #require(modifiers(barbell)["BENCH"]?[.chest])
        #expect(abs(chest - 3 * barbell[0].multiplier) < 1e-12)
        #expect(modifiers(barbell)["BENCH"]?[.triceps] == 3)
    }
}
