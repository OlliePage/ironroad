import Foundation
import Testing
import HevyKit

@testable import IronroadQA

@Suite("FixtureStash")
struct FixtureStashTests {

    /// A fresh, empty temporary directory for one test's stash, mirroring
    /// `QAClockTests`' per-test isolation so tests cannot see one another's
    /// stashed files. Nothing is created here — `FixtureStash` creates the
    /// directory itself on first write.
    private func temporaryStashDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FixtureStashTests-\(UUID().uuidString)", isDirectory: true)
    }

    private static let benchTemplate = HevyExerciseTemplate(
        id: "05293BCA",
        title: "Bench Press (Barbell)",
        type: "weight_reps",
        primaryMuscleGroup: .chest,
        secondaryMuscleGroups: [.triceps],
        isCustom: false
    )

    @Test("A stored workout reads back equal")
    func aStoredWorkoutReadsBackEqual() throws {
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let workout = HevyWorkout(
            id: "w1",
            title: "Bench Day",
            startTime: "2026-09-01T10:00:00Z",
            endTime: "2026-09-01T10:45:00Z",
            exercises: [
                HevyExercise(
                    title: "Bench Press (Barbell)",
                    exerciseTemplateID: "05293BCA",
                    sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]
                )
            ]
        )

        try stash.store(workout)

        #expect(try stash.workout(id: "w1") == workout)
    }

    @Test("Storing again replaces the file")
    func storingAgainReplacesTheFile() throws {
        let directory = temporaryStashDirectory()
        let stash = FixtureStash(directory: directory)
        let original = HevyWorkout(id: "w1", title: "Bench Day")
        let updated = HevyWorkout(id: "w1", title: "Bench Day (retry)")

        try stash.store(original)
        try stash.store(updated)

        #expect(try stash.workout(id: "w1").title == "Bench Day (retry)")

        let workoutsDirectory = directory.appendingPathComponent(
            FixtureStash.Constants.default.workoutsDirectoryName,
            isDirectory: true
        )
        let files = try FileManager.default.contentsOfDirectory(
            at: workoutsDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(files.count == 1)
    }

    @Test("A missing workout fails loudly with its path")
    func aMissingWorkoutFailsLoudlyWithItsPath() throws {
        let directory = temporaryStashDirectory()
        let stash = FixtureStash(directory: directory)
        let expectedPath = directory
            .appendingPathComponent(
                FixtureStash.Constants.default.workoutsDirectoryName,
                isDirectory: true
            )
            .appendingPathComponent("ghost")
            .appendingPathExtension(FixtureCodec.fileExtension)
            .path

        let error = #expect(throws: FixtureStash.StashError.self) {
            try stash.workout(id: "ghost")
        }

        #expect(error == .missingWorkout(id: "ghost", path: expectedPath))
        #expect(error?.description.contains("ghost") == true)
        #expect(error?.description.contains("POST /dev/hevy/workouts") == true)
    }

    @Test("Templates store and read back")
    func templatesStoreAndReadBack() throws {
        let populatedDirectory = temporaryStashDirectory()
        let populated = FixtureStash(directory: populatedDirectory)
        try populated.storeExerciseTemplates([Self.benchTemplate])

        #expect(try populated.exerciseTemplates() == [Self.benchTemplate])

        let emptyDirectory = temporaryStashDirectory()
        let empty = FixtureStash(directory: emptyDirectory)
        let expectedPath = FixtureCodec.exerciseTemplatesURL(in: emptyDirectory).path

        let error = #expect(throws: FixtureStash.StashError.self) {
            try empty.exerciseTemplates()
        }
        #expect(error == .missingExerciseTemplates(path: expectedPath))
    }

    @Test("Unsafe identifiers are refused on both the write and the read side")
    func unsafeIdentifiersAreRefused() throws {
        let stash = FixtureStash(directory: temporaryStashDirectory())
        // "w1.json" is unsafe for a distinct reason from the rest: it does
        // not escape the directory, but it collides with plain "w1" once
        // `FixtureCodec.fixtureURL` strips a trailing ".json" — see the
        // dedicated collision test below.
        let unsafeIDs = ["a/b", "", "..", String(repeating: "a", count: 300), "w1.json"]

        for id in unsafeIDs {
            let workout = HevyWorkout(id: id, title: "Whatever")
            let storeError = #expect(throws: FixtureStash.StashError.self) {
                try stash.store(workout)
            }
            #expect(storeError == .unsafeWorkoutID(id))

            // `workout(id:)` validates before it ever builds a URL, exactly
            // as `store(_:)` does — `fetchWorkout` hands it a
            // webhook-adjacent string, not something already known safe, so
            // an unsafe read must fail the same way an unsafe write does,
            // not silently resolve to some other file.
            let readError = #expect(throws: FixtureStash.StashError.self) {
                try stash.workout(id: id)
            }
            #expect(readError == .unsafeWorkoutID(id))
        }

        let noID = HevyWorkout(id: nil, title: "Whatever")
        #expect(throws: FixtureStash.StashError.workoutHasNoID) {
            try stash.store(noID)
        }
    }

    @Test("An ID matching the fixture extension cannot alias another ID's file")
    func extensionMatchingIDCannotAliasAnotherFile() throws {
        // Without the pathExtension guard in `validated(workoutID:)`,
        // `FixtureCodec.fixtureURL` would strip "w1.json"'s trailing
        // ".json" and resolve it to the same file as "w1" — so storing
        // under one ID and reading back under the other would silently
        // return the wrong workout.
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let workout = HevyWorkout(id: "w1", title: "Bench Day")
        try stash.store(workout)

        let error = #expect(throws: FixtureStash.StashError.self) {
            try stash.workout(id: "w1.json")
        }
        #expect(error == .unsafeWorkoutID("w1.json"))

        // The legitimate ID is unaffected by the rejected alias.
        #expect(try stash.workout(id: "w1") == workout)
    }

    @Test("A workout ID equal to the exercise-template library's base name is stored and read back normally")
    func idMatchingReservedTemplateNameIsAccepted() throws {
        // Fix round 2, Important 3: FixtureCodec.fixtureURL's reserved-name
        // guard exists for the flat CLI fixtures directory, where a
        // per-workout fixture and "exercise-templates.json" share one
        // directory. It does not apply here: this stash keeps every
        // workout fixture inside workoutsDirectory, one level below where
        // storeExerciseTemplates(_:) actually writes the library
        // (`directory/exercise-templates.json`), so the two can never
        // collide for any workout ID. workoutURL(id:) passes
        // checkReservedName: false for exactly this reason — without it,
        // this call would incorrectly throw .reservedFixtureName even
        // though nothing is at risk.
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let workout = HevyWorkout(id: "exercise-templates", title: "Leg Day")

        try stash.store(workout)

        #expect(try stash.workout(id: "exercise-templates") == workout)
    }

    @Test("A whitespace-only ID is rejected by fixtureURL even though validated(workoutID:) lets it through")
    func whitespaceOnlyIDIsRejectedByFixtureURL() throws {
        // Fix round 2, Important 3: validated(workoutID:) checks
        // `!id.isEmpty`, not blankness, so " " passes it. The rejection
        // that actually stops this ID comes from FixtureCodec.fixtureURL's
        // own blank-after-reduction guard, propagated through
        // workoutURL(id:)'s `throws` — proving that comment's claim (this
        // call cannot actually fail) was false, and that the `throws` it
        // was attached to is load-bearing, not decorative.
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let workout = HevyWorkout(id: "   ", title: "Leg Day")

        #expect(throws: FixtureCodecError.blankFixtureName) {
            try stash.store(workout)
        }
    }

    @Test("Stored routines read back with their folders, dated by the reader")
    func routinesStoreAndReadBack() async throws {
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let library = RoutineFixture(
            routines: [HevyRoutine(id: "r1", title: "Push", folderID: 1, exercises: [
                HevyRoutineExercise(index: 0, exerciseTemplateID: "05293BCA", supersetID: 1, restSeconds: 90,
                                    sets: [HevyRoutineSet(index: 0, type: .normal, weightKg: 80, repRange: .init(start: 8, end: 10))])
            ])],
            folders: [HevyRoutineFolder(id: 1, index: 0, title: "Push Pull Legs")])
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        try stash.storeRoutines(library)

        let read = try await stash.routineLibrary(fetchedAt: date)
        #expect(read == HevyRoutineLibrary(routines: library.routines, folders: library.folders, fetchedAt: date))
        #expect(read.folders.map(\.title) == ["Push Pull Legs"])
        #expect(read.routine(id: "r1") == library.routines[0])
    }

    @Test("The closures read from the stash")
    func theClosuresReadFromTheStash() async throws {
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let workout = HevyWorkout(id: "w1", title: "Bench Day")
        try stash.store(workout)
        try stash.storeExerciseTemplates([Self.benchTemplate])

        let fetchedWorkout = try await stash.fetchWorkout("w1")
        let fetchedTemplates = try await stash.refreshExerciseTemplates()

        #expect(fetchedWorkout == workout)
        #expect(fetchedTemplates == [Self.benchTemplate])
    }
}
