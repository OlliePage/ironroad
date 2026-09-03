import Foundation
import HevyKit
@testable import IronroadQA
import Testing

/// Regressions for the review findings on Task 15 (`45f59b0`). Each of these
/// passed review only after a fix, so each needs a test that fails without it.
@Suite("Task 15 review regressions")
struct QAReviewRegressionTests {

    private func makeStash() throws -> FixtureStash {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("QAReviewRegressionTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return FixtureStash(directory: root)
    }

    // MARK: - The canonical-ID guard belongs to the stash, not one route

    @Test("The stash itself rejects a non-canonical workout ID", arguments: [
        "W1",                    // uppercase: APFS folds it onto w1.json
        "Caf\u{0065}\u{0301}",   // NFD: normalises onto the NFC spelling
    ])
    func stashRejectsNonCanonicalIDs(id: String) throws {
        let stash = try makeStash()
        // Enforcing this at the route left it reachable through `capture` and
        // every other caller of the public `store(_:)`.
        #expect(throws: (any Error).self) {
            try stash.store(HevyWorkout(id: id, title: "Regression"))
        }
    }

    @Test("Reading by a non-canonical ID is refused rather than resolving to another file")
    func stashRefusesNonCanonicalReads() throws {
        let stash = try makeStash()
        try stash.store(HevyWorkout(id: "w1", title: "Regression"))
        // Without the guard on the read path this returns w1.json for "W1".
        #expect(throws: (any Error).self) {
            _ = try stash.workout(id: "W1")
        }
    }

    @Test("A canonical ID still round-trips")
    func canonicalIDsStillWork() throws {
        let stash = try makeStash()
        try stash.store(HevyWorkout(id: "w1", title: "Regression"))
        #expect(try stash.workout(id: "w1").id == "w1")
    }

    @Test("Swift string equality would not have caught the NFD case")
    func stringEqualityIsCanonicallyEquivalent() {
        // The reason the guard compares UTF-8 bytes rather than using `==`.
        let nfc = "caf\u{00E9}", nfd = "cafe\u{0301}"
        #expect(nfc == nfd)
        #expect(!Array(nfc.utf8).elementsEqual(Array(nfd.utf8)))
        #expect(!FixtureStash.isCanonicalWorkoutID(nfd))
        #expect(FixtureStash.isCanonicalWorkoutID(nfc))
    }

    // MARK: - An empty template library is refused rather than silently terminal

    @Test("An empty exercise-template library is rejected")
    func emptyTemplateLibraryIsRefused() {
        // Accepting it produced a run that scored zero XP, committed anyway,
        // and could never be retried because XP is append-only.
        #expect(throws: FixtureCodecError.emptyExerciseTemplateLibrary) {
            _ = try FixtureCodec.decodeExerciseTemplates(Data("[]".utf8))
        }
    }

    @Test("A non-empty library still decodes")
    func nonEmptyLibraryStillDecodes() throws {
        let json = """
        [{"id":"05293bca","title":"Bench Press","type":"weight_reps",\
        "primary_muscle_group":"chest","secondary_muscle_groups":[],"is_custom":false}]
        """
        #expect(try FixtureCodec.decodeExerciseTemplates(Data(json.utf8)).count == 1)
    }

    // MARK: - The operator-facing message names the verb the route answers

    @Test("The missing-library error names PUT, which is the verb registered")
    func missingLibraryErrorNamesTheRightVerb() {
        let text = String(describing: FixtureStash.StashError.missingExerciseTemplates(path: "/x"))
        // This string reaches the operator through GET /dev/ingest/:id, and
        // said POST while the route is registered with `router.put`.
        #expect(text.contains("PUT /dev/hevy/exercise-templates"))
        #expect(!text.contains("POST /dev/hevy/exercise-templates"))
    }
}
