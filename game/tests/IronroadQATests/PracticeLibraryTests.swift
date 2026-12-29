import Foundation
import HevyKit
import Testing

@testable import IronroadQA

/// The made-up routines and exercises the practice server is filled with. They
/// must hold every shape of set that Train draws, or a slice could pass its
/// screen test without ever meeting one.
@Suite("Practice library")
struct PracticeLibraryTests {
    private static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tools/qa/practice", isDirectory: true)

    /// As `CommittedFixturesTests`: the Dockerfile's build stage does not copy the folder.
    private static var isPresent: Bool { FileManager.default.fileExists(atPath: folder.path) }

    @Test("Every routine can be performed, and every shape of set is there",
          .enabled(if: PracticeLibraryTests.isPresent, "tools/qa/practice is not present in this checkout"))
    func library() throws {
        let library = try FixtureCodec.decodeRoutines(Data(contentsOf: Self.folder.appendingPathComponent("routines.json")))
        let exercises = try FixtureCodec.decodeExerciseTemplates(
            Data(contentsOf: Self.folder.appendingPathComponent("exercise-templates.json")))
        #expect(library.routines.count == 8)
        #expect(library.folders.count == 2)
        #expect(exercises.count == 18)

        let templateIDs = try exercises.map { try #require($0.id) }
        #expect(Set(templateIDs).count == 18)
        #expect(Set(library.routines.compactMap(\.id)).count == 8)
        #expect(Set(library.folders.compactMap(\.id)).count == 2)

        let planned = library.routines.flatMap { $0.exercises ?? [] }
        #expect(planned.allSatisfy { Set(templateIDs).contains($0.exerciseTemplateID ?? "") })
        #expect(Set(library.routines.compactMap(\.folderID)).isSubset(of: Set(library.folders.compactMap(\.id))))
        #expect(planned.contains { $0.supersetID != nil })

        let sets = planned.flatMap { $0.sets ?? [] }
        #expect(sets.contains { $0.weightKg != nil && $0.reps != nil }, "weighted")
        #expect(sets.contains { $0.weightKg == nil && $0.reps != nil }, "repetitions only")
        #expect(sets.contains { $0.durationSeconds != nil && $0.distanceMeters == nil }, "timed")
        #expect(sets.contains { $0.distanceMeters != nil }, "distance")
        #expect(sets.contains { $0.type == .warmup }, "warm-up")
        #expect(sets.contains { $0.repRange != nil && $0.reps == nil }, "repetition range")

        // One copied from Hevy with the lifts left unweighted, though they are weighted lifts.
        let weighted = Set(exercises.filter { $0.type == "weight_reps" }.compactMap(\.id))
        #expect(library.routines.contains { routine in
            (routine.exercises ?? []).contains { exercise in
                weighted.contains(exercise.exerciseTemplateID ?? "") && (exercise.sets ?? []).allSatisfy { $0.weightKg == nil }
            }
        }, "no weights")
    }
}
