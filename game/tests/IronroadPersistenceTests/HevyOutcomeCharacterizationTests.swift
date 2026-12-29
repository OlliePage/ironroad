#if os(macOS)
import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Stage 1 of `nt-source-neutral-outcomes` must leave a Hevy workout's outputs
/// byte-for-byte unchanged. Records every row one scripted, immediate-neutral
/// Hevy workout writes (`IRONROAD_RECORD_OUTCOME_GOLDEN=1` on the unchanged
/// tree). macOS only: JSON text is canonicalised with Foundation, whose number
/// formatting differs on Linux.
@Suite("Hevy outcome characterization")
struct HevyOutcomeCharacterizationTests {
    private static let tables = [
        "xp_award", "xp_event", "muscle_memory_event", "workout_log", "workout_exercise", "workout_set",
        "workout_set_xp", "workout_exercise_attribution", "workout_scoring_input", "workout_base_award",
        "recovery_energy_workout_debit", "recovery_energy_xp_outcome", "session_drop_roll", "session_drop",
        "equipment_drop", "skill_pet", "clue_scroll", "rolling_best", "skill_decay_event", "projection_run",
        "kinetics_forge", "game_event", "game_event_skill_award", "game_event_progression",
        "game_event_presentation", "game_event_reward", "event_receipt", "push_delivery", "workout_level_up_notice",
        "level_up_push_delivery"
    ]

    @Test("A scripted immediate-neutral Hevy workout writes exactly the recorded rows",
          arguments: [("win", 0.0), ("lose", 0.999)])
    func hevyRowsAreUnchanged(name: String, roll: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 1_788_270_100)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, '1.0', 1, ?)
                """, arguments: [Data([1, 2]), committedAt.timeIntervalSince1970])
        }
        let ids = GoldenSequence()
        let store = SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 },
            workoutXPFinalizationPolicy: .immediateNeutral, now: { committedAt }, user: .owner,
            eventIDGenerator: { "evt_0123456789abcdef0123456789abcdef" },
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { "delivery_\(ids.take())" },
            apnsIDGenerator: { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", ids.take()))! },
            pilotDropRoll: { 0.999 }
        )
        let template = HevyExerciseTemplate(id: "bench-template", title: "Barbell Bench Press", type: "weight_reps",
            primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
        let workout = HevyWorkout(id: "golden-bench", startTime: "2026-09-01T10:00:00Z", endTime: "2026-09-01T10:45:00Z",
            exercises: [HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench-template",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5), HevySet(type: .normal, weightKg: 100, reps: 5)])])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: GoldenTemplates(values: ["bench-template": template]),
            scoreStore: store, configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { roll }, gearRoll: { _ in 0.999 })
        try await processor.process(workoutID: "golden-bench")

        let rendered = try await Self.render(database)
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tools/qa/fixtures/outcomes/hevy-immediate-neutral-\(name).golden.txt")
        if ProcessInfo.processInfo.environment["IRONROAD_RECORD_OUTCOME_GOLDEN"] == "1" {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try rendered.write(to: url, atomically: true, encoding: .utf8)
        }
        #expect(rendered == (try String(contentsOf: url, encoding: .utf8)))
    }

    private static func render(_ database: IronroadDatabase) async throws -> String {
        try await database.writer.read { db in
            var lines: [String] = []
            for table in tables {
                let rows = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
                lines.append("\(table) #\(rows.count)")
                for row in rows {
                    var fields: [String] = []
                    for (column, value) in row {
                        // The one per-run value: a random Energy challenge token.
                        if table == "recovery_energy_xp_outcome", column == "challenge" { continue }
                        if table == "recovery_energy_xp_outcome", ["evidence_source", "energy_snapshot_row", "estimate_debit_high_water", "check_closes_at", "check_confirmed_at", "scored_status", "scored_tier", "scored_balance", "scored_multiplier_numerator", "scored_multiplier_denominator"].contains(column) {
                            #expect(value == .null)
                            continue
                        }
                        fields.append("\(column)=\(canonical(value))")
                    }
                    lines.append("  " + fields.joined(separator: " | "))
                }
            }
            return lines.joined(separator: "\n") + "\n"
        }
    }

    /// `projection_run.levels_changed_json` and `workout_scoring_input.input_json`
    /// encode dictionaries whose key order is per process.
    private static func canonical(_ value: DatabaseValue) -> String {
        if let text = String.fromDatabaseValue(value), text.first == "{" || text.first == "[",
           let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
           let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
            return String(decoding: data, as: UTF8.self)
        }
        return value.description
    }
}

private struct GoldenTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}

private final class GoldenSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var last = 0
    func take() -> Int { lock.lock(); defer { lock.unlock() }; last += 1; return last }
}
#endif
