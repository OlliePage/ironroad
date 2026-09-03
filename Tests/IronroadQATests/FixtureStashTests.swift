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

    @Test("Unsafe identifiers are refused")
    func unsafeIdentifiersAreRefused() throws {
        let stash = FixtureStash(directory: temporaryStashDirectory())
        let unsafeIDs = ["a/b", "", "..", String(repeating: "a", count: 300)]

        for id in unsafeIDs {
            let workout = HevyWorkout(id: id, title: "Whatever")
            let error = #expect(throws: FixtureStash.StashError.self) {
                try stash.store(workout)
            }
            #expect(error == .unsafeWorkoutID(id))
        }

        let noID = HevyWorkout(id: nil, title: "Whatever")
        #expect(throws: FixtureStash.StashError.workoutHasNoID) {
            try stash.store(noID)
        }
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
