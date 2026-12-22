import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

private struct OneTemplate: ExerciseTemplateProviding {
    let template: HevyExerciseTemplate
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        template.id.flatMap { ids.contains($0) ? [$0: template] : nil } ?? [:]
    }
}

/// Version 8 lets a custom template earn XP, and earning XP is all it does.
/// The collection log, the diaries and the strength standards read Hevy's own
/// library (decision 21 of `docs/product/2026-09-06-grill-session-decisions.md`;
/// the spec's *Collection log*), so a scored custom set reaches none of them. In
/// the lift records a custom has a line of its own, unless it shares its name
/// with exactly one Hevy lift (`CanonicalLiftRecordsTests`). Each reads the
/// template cache's own custom flag, never whether a set scored, which is why
/// the same lift is run through all four twice here: once as Hevy's own barbell
/// bench, to prove each of them would have counted it, and once as a custom.
@Suite("A scored custom template stays out of the library's records")
struct CustomTemplateConsumerTests {
    private static let templateID = "79D0BB3A"
    private static let endedAt = Date(timeIntervalSince1970: 1_788_000_000)

    /// What each reader made of one 100 kg bench at 80 kg body mass, scored
    /// under v8.
    private struct Standing {
        let xp: [String: Double]
        let log: CollectionLogPayload
        let standard: StrengthStandardPayload
        let lifts: SkillLiftsPayload
        let diaryTaskComplete: Bool
    }

    private func standing(isCustom: Bool) async throws -> Standing {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO exercise_template
                    (id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom, fetched_at)
                VALUES (?, 'Bench Press (Barbell)', 'weight_reps', 'chest', '[]', ?, ?)
                """, arguments: [Self.templateID, isCustom, Self.endedAt.timeIntervalSince1970])
        }
        let formatter = ISO8601DateFormatter()
        let workout = HevyWorkout(
            id: "bench", startTime: formatter.string(from: Self.endedAt.addingTimeInterval(-1_800)),
            endTime: formatter.string(from: Self.endedAt), exercises: [HevyExercise(
                title: "Bench Press (Barbell)", exerciseTemplateID: Self.templateID,
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5)])])
        try await ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout },
            templates: OneTemplate(template: HevyExerciseTemplate(
                id: Self.templateID, title: "Bench Press (Barbell)", type: "weight_reps",
                primaryMuscleGroup: .chest, secondaryMuscleGroups: [], isCustom: isCustom)),
            scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 },
                now: { Self.endedAt }, user: .owner, pilotDropRoll: { 0.999 }),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80), scoringVersion: .v8,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }
        ).process(workoutID: "bench")

        let bodyMass = SQLiteBodyMassProvider(database: database, configured: { _, _, _ in 80 })
        let diary = SQLiteDiaryStore(database: database, bodyMass: bodyMass, source: DiaryCatalogueSource(
            version: 1, catalogue: try DiaryCatalogue(document: ContentDocument(
                diaries: [DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving forward.", icon: "barbell")],
                movements: [MovementRow(id: "bench", types: "weight_reps", allOf: "bench press")],
                tasks: [DiaryTaskRow(id: "test.easy.bench", diaryID: "test", tier: "easy", position: 1,
                                     text: "Log a working set of the bench.", checkKind: "log_lift", movement: "bench")],
                rewards: []))), enabled: true)
        let tasks = try await diary.diaries(at: Self.endedAt, for: .owner).diaries.flatMap(\.tiers).flatMap(\.tasks)
        return Standing(
            xp: try await database.writer.read { db in
                try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = 'bench'")
                    .reduce(into: [:]) { $0[$1["skill"]] = $1["xp"] }
            },
            log: try await SQLiteCollectionLogStore(database: database).collectionLog(for: .owner),
            standard: try #require(try await SQLiteStrengthStandardsStore(database: database, bodyMass: bodyMass)
                .strengthStandards(for: .owner).standards.first { $0.id == "bench-press" }),
            lifts: try await SQLiteLiftRecordsStore(database: database).skillLifts(.chest, historyEnabled: false, for: .owner),
            diaryTaskComplete: try #require(tasks.first { $0.id == "test.easy.bench" }).isComplete
        )
    }

    @Test("Hevy's own bench fills its slot, meets the standard, keeps the canonical record and ticks the diary")
    func builtInCounts() async throws {
        let builtIn = try await standing(isCustom: false)
        #expect((builtIn.xp["chest"] ?? 0) > 0)
        #expect(builtIn.log.filled == 1 && builtIn.log.total == 1 && builtIn.log.customTemplatesExcluded == 0)
        #expect(builtIn.standard.achieved)
        #expect(builtIn.lifts.lifts.map(\.key) == ["bench-press"])
        #expect(builtIn.diaryTaskComplete)
    }

    @Test("The same lift as a custom template earns the same XP and none of the rest")
    func customOnlyEarnsXP() async throws {
        let custom = try await standing(isCustom: true)
        #expect(custom.xp == (try await standing(isCustom: false)).xp)
        #expect(custom.log.filled == 0 && custom.log.total == 0 && custom.log.customTemplatesExcluded == 1)
        #expect(!custom.standard.achieved && custom.standard.qualifyingLift == nil)
        // Hevy's own bench is not in this library, so the custom keeps the row
        // it has always had under its title, not the catalogue's movement.
        #expect(custom.lifts.lifts.map(\.key) == ["bench press"])
        #expect(custom.lifts.lifts.map(\.sessions) == [1])
        #expect(!custom.diaryTaskComplete)
    }
}
