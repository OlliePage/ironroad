import IronroadCore
import Foundation
import Testing

@testable import HevyKit

// Current-behaviour proof for Phase 1 activity-scoring calibration (T2 of
// docs/superpowers/plans/2026-09-22-activity-scoring-phase1-calibration.md).
//
// This loads the sanitised fixture reproducing the 19 September rowing
// exercise (docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md,
// "Incident and current implementation") and runs it through the real
// decoders and the real WorkoutAdapter.adapt, so the test fails the moment
// production code stops matching this documented incident rather than only
// a hand-built in-memory fixture.

private struct RowingFixture: Decodable {
    let workout: HevyWorkout
    let referencedTemplateCache: [HevyExerciseTemplate]
}

@Suite("Rowing fixture, current behaviour")
struct RowingFixtureTests {

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func loadFixture() throws -> RowingFixture {
        let url = repositoryRoot.appendingPathComponent(
            "tools/qa/calibration/fixtures/rowing-hevy-1000m-300s.json"
        )
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(RowingFixture.self, from: data)
    }

    @Test("The 19 September rowing exercise is skipped as timed/measured work today")
    func rowingFixtureIsSkippedAsTimedWorkToday() throws {
        let fixture = try loadFixture()
        let templates = Dictionary(
            uniqueKeysWithValues: fixture.referencedTemplateCache.compactMap { template in
                template.id.map { ($0, template) }
            }
        )

        let adapted = WorkoutAdapter.adapt(
            workout: fixture.workout,
            templates: templates,
            configuration: BodyweightConfiguration(bodyMassKilograms: 80)
        )

        let rowingSkip = try #require(
            adapted.skipped.first { $0.templateID == "0222DB42" }
        )
        #expect(rowingSkip.reason == IngestCopy.timedOrMeasuredNotScored.message)
        #expect(rowingSkip.reason == "Timed or measured work is not scored as lifting.")
        #expect(rowingSkip.templateID == "0222DB42")
        #expect(rowingSkip.sourceExerciseIndex == 4)
        #expect(rowingSkip.exerciseTitle == "Rowing Machine")

        // It contributes no lifting sets: no adapted exercise carries the
        // rowing template's id, and no set anywhere is sourced back to the
        // rowing exercise's source index.
        #expect(!adapted.exercises.contains { $0.id == "0222DB42" })
        #expect(adapted.setSourcesByExerciseID["0222DB42"] == nil)
        for sources in adapted.setSourcesByExerciseID.values {
            #expect(!sources.contains { $0.sourceExerciseIndex == 4 })
        }
    }
}
