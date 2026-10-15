import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Canonical nightly decay")
struct SQLiteCanonicalDecayTests {
    private let origin = Date(timeIntervalSince1970: 86_400 * 19_700)

    @Test("The legacy rules override cannot change a recoverable entry's stamped decay rules")
    func configuredRulesOnlyApplyToLegacyHistory() async throws {
        let recorded = try IronroadDatabase.inMemory()
        let legacy = try IronroadDatabase.inMemory()
        try await seed(recorded)
        try await SQLiteSkillXPStore(database: legacy).append(workoutID: "legacy-only", xpBySkill: [.endurance: 100_000],
            kind: .earned, occurredAt: origin, for: .owner)
        let override = SkillDecay.Rules(cardio: .init(graceDays: 365, halfLifeDays: 28, floorLevelsBelowPeak: 25))
        let modernBatch = try await SQLiteSkillDecayStore(database: recorded, rules: override).evaluate(at: date(40), for: .owner)
        let legacyBatch = try await SQLiteSkillDecayStore(database: legacy, rules: override).evaluate(at: date(40), for: .owner)
        #expect(modernBatch.totalXPRemoved > 0)
        #expect(legacyBatch == SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0))
        let expected = SkillDecay.projection(peakXP: 100_000, lastFedAt: origin, evaluatedAt: date(40),
                                            rules: ScoringVersion.v1.decay.cardio)
        let actual = try #require(try await SQLiteSkillXPStore(database: recorded).totals(for: .owner).first { $0.skill == .endurance })
        #expect(abs(actual.total - expected) < 1e-6)
    }

    @Test("Daily and one-shot evaluation have identical amounts and actual checkpoints")
    func evaluationCadenceDoesNotChangeProjection() async throws {
        let daily = try IronroadDatabase.inMemory()
        let once = try IronroadDatabase.inMemory()
        try await seed(daily)
        try await seed(once)
        let untouched = try await sourceRows(daily)
        for day in 8...13 {
            _ = try await SQLiteSkillDecayStore(database: daily).evaluate(at: date(day), for: .owner)
        }
        _ = try await SQLiteSkillDecayStore(database: once).evaluate(at: date(13), for: .owner)
        #expect(try await decayRows(daily, includingID: false) == decayRows(once, includingID: false))
        #expect(try await SQLiteSkillXPStore(database: daily).totals(for: .owner)
                == SQLiteSkillXPStore(database: once).totals(for: .owner))
        #expect(try await sourceRows(daily) == untouched)

        let rows = try await decayRows(daily)
        let audit = try await auditRows(daily)
        let repeated = try await SQLiteSkillDecayStore(database: daily).evaluate(at: date(13), for: .owner)
        #expect(repeated == SkillDecayBatch(appendedRowCount: 0, totalXPRemoved: 0))
        #expect(try await decayRows(daily) == rows)
        #expect(try await auditRows(daily) == audit)
    }

    @Test("Nightly then a zero award then replay at one instant preserves every decay column")
    func zeroAwardDoesNotRepairCurrentStats() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let decay = SQLiteSkillDecayStore(database: database)
        _ = try await decay.evaluate(at: date(10), for: .owner)
        _ = try await decay.evaluate(at: date(11), for: .owner)
        let rows = try await decayRows(database)
        let dayTen = rows.first { ($0["evaluated_day"] as String) == String(19_710) }
        #expect(dayTen?["occurred_at"] as Double? == origin.addingTimeInterval(11 * 86_400).timeIntervalSince1970)
        #expect((dayTen?["xp_removed"] as Double? ?? 0) > 0)
        #expect(rows.last?["occurred_at"] as Double? == date(11).timeIntervalSince1970)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        try await record(database, index: 2, xp: 0, at: date(11))
        #expect(try await decayRows(database) == rows)
        #expect(try await SQLiteSkillXPStore(database: database).totals(for: .owner) == totals)
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: date(11), reason: .devReplay,
                                                                      now: date(11), for: .owner)
        #expect(try await decayRows(database) == rows)
        #expect(try await SQLiteSkillXPStore(database: database).totals(for: .owner) == totals)
    }

    @Test("A recoverable stream mixed with unknown legacy context refuses nightly before writes")
    func mixedUnknownHistoryDoesNotFallBackToLegacyDecay() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'unknown-legacy', 'earned', ?)", arguments: [origin.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, ended_at) VALUES ('owner', 'unknown-legacy', 'Legacy', ?)", arguments: [origin.timeIntervalSince1970])
            try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('owner', 'unknown-legacy', 'chest', 100, 'earned', ?)", arguments: [origin.timeIntervalSince1970])
        }
        let source = try await sourceRows(database)
        let audit = try await auditRows(database)
        await #expect(throws: SQLiteProjectionStoreError.missingHistoricalAdaptation(workoutID: "unknown-legacy")) {
            try await SQLiteSkillDecayStore(database: database).evaluate(at: date(40), for: .owner)
        }
        #expect(try await decayRows(database).isEmpty)
        #expect(try await sourceRows(database) == source)
        #expect(try await auditRows(database) == audit)
    }

    private func date(_ day: Int) -> Date { origin.addingTimeInterval(Double(day) * 86_400 + 43_200) }

    private func seed(_ database: IronroadDatabase) async throws {
        try await record(database, index: 1, xp: 100_000, at: origin)
    }

    private func record(_ database: IronroadDatabase, index: Int, xp: Double, at instant: Date) async throws {
        let request = DerivedAwardRequest(
            awardID: "derived-00000000-0000-4000-8000-" + String(format: "%012d", index),
            source: "healthkit.workout.endurance", skill: .endurance, xp: xp, occurredAt: instant, formulaVersion: 1)
        let source = try DerivedAwards.validate(request, now: instant)
        _ = try await SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 }).record(request, source: source,
            receivedAt: instant, scoringVersion: 1, for: .owner)
    }

    private func decayRows(_ database: IronroadDatabase, includingID: Bool = true) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT \(includingID ? "*" : "user_id, skill, evaluated_day, xp_removed, occurred_at") FROM skill_decay_event ORDER BY skill, CAST(evaluated_day AS INTEGER)")
        }
    }

    private func sourceRows(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            try Dictionary(uniqueKeysWithValues: ["xp_award", "workout_log", "derived_award", "xp_event", "muscle_memory_event",
                "workout_base_award", "rolling_best", "game_event", "game_event_presentation", "event_receipt",
                "session_drop", "session_drop_roll", "gear_drop_roll", "bag_item", "clue_scroll", "skill_pet", "equipment_drop"].map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid"))
            })
        }
    }

    private func auditRows(_ database: IronroadDatabase) async throws -> [SQLiteTestRowSnapshot] {
        try await database.writer.read { db in try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM projection_run ORDER BY id") }
    }
}
