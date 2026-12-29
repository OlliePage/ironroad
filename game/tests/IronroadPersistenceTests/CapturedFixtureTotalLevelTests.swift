import Foundation
import HevyKit
import IronroadCore
@testable import IronroadServer
import Testing

@testable import IronroadPersistence

/// The captured `full-body-a` workout at the runner's 80 kg default, scored on
/// a fresh account as a server scores it: outfits count and nothing is worn.
/// The iOS acceptance test `IronroadWorkoutOutcomeAcceptanceTests` pins the
/// same number against the QA server, so a formula change shows up here first.
/// The other number is the same workout with outfits switched off.
@Suite("Captured fixture total level")
struct CapturedFixtureTotalLevelTests {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadPersistenceTests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("tools/qa", isDirectory: true)
        .appendingPathComponent("fixtures", isDirectory: true)

    private struct FixtureTemplates: ExerciseTemplateProviding {
        let values: [String: HevyExerciseTemplate]
        func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
            values.filter { ids.contains($0.key) }
        }
    }

    @Test("full-body-a at 80 kg reaches the pinned total level",
          arguments: [(outfitsCount: true, pinned: 84), (outfitsCount: false, pinned: 176)])
    func fullBodyATotalLevel(outfitsCount: Bool, pinned: Int) async throws {
        let workout = try JSONDecoder().decode(
            HevyWorkout.self,
            from: Data(contentsOf: Self.fixtures.appendingPathComponent("full-body-a.json"))
        )
        let templates = try JSONDecoder().decode(
            [HevyExerciseTemplate].self,
            from: Data(contentsOf: Self.fixtures.appendingPathComponent("exercise-templates.json"))
        )
        let byID = Dictionary(uniqueKeysWithValues: templates.compactMap { template in
            template.id.map { ($0, template) }
        })
        let workoutID = try #require(workout.id)
        // Shortly after the fixture's own 2026-09-01 end time, matching how a
        // real Hevy webhook commits close to when the workout ends (the QA
        // rig's replay shifts this same fixture's dates forward for the same
        // reason: docs/operations/qa-rig.md). A `now` months later than the
        // workout's stamped date runs straight into Atrophy's decay grace
        // period on first commit and removes most of the just-earned XP,
        // which is a real mechanic but not what this test is pinning. The
        // clock sits ten minutes after the workout's own end, so the 21-day
        // grace cannot have started, and a fixture re-captured on another
        // date keeps that property.
        let now = try #require(workout.endDate).addingTimeInterval(600)
        let database = try IronroadDatabase.inMemory()
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: FixtureTemplates(values: byID),
            scoreStore: SQLiteWorkoutScoreStore(
                database: database, bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: .immediateNeutral, now: { now }, user: .owner,
                pilotDropRoll: { 0.999 }
            ),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 },
            outfits: outfitsCount ? .live : nil, drawOutfit: { $0.draw(findRoll: 0.999, gradeRoll: 0, pickRoll: 0) }
        )
        try await processor.process(workoutID: workoutID)

        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let totalLevel = totals.reduce(0) { $0 + $1.level }
        let core = try #require(totals.first { $0.skill == .core })
        print("full-body-a total level with outfits \(outfitsCount ? "on" : "off"): \(totalLevel); core level \(core.level)")

        // v2 gave 151 (docs/operations/2026-09-09-workout-slice-release.md);
        // v3 scores the fixture's three planks, so core rises and the total
        // with it. v3 gave 168. The authored exercise attribution table
        // (12 Oct 2026) then moved the fixture's splits (deadlift and squat
        // now pay Back, Glutes and Hamstrings in full, say), giving 176.
        // Once outfits count (v9), a set with nothing worn pays a quarter: 84.
        #expect(totalLevel == pinned)
        #expect(core.level > 1)
    }
}
