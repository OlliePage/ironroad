import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Kinetics persisted wallet")
struct SQLiteKineticsTests {
    @Test func derivedAwardsShareRateAndNeverMintOnRetry() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { try $0.execute(sql: "UPDATE kinetics_policy SET enabled_at = 100") }
        let store = SQLiteDerivedAwardStore(database: database, pilotDropRoll: { 0.999 })
        let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
        let request = DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            source: source.id, skill: .endurance, xp: 26_000,
            occurredAt: Date(timeIntervalSince1970: 200), formulaVersion: 1)
        _ = try await store.record(request, source: source, receivedAt: request.occurredAt, scoringVersion: 1, for: .owner)
        let wallet = try await SQLiteKineticsStore(database: database).wallet(for: .owner)
        #expect(wallet == .init(balance: 6, remainderUnits: 2_000_000))
        _ = try await store.record(request, source: source, receivedAt: request.occurredAt, scoringVersion: 1, for: .owner)
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: .owner) == wallet)
        #expect(try await SQLiteKineticsStore(database: database).wallet(for: UserID("other")) == .init(balance: 0, remainderUnits: 0))
    }

    @Test func migrationDoesNotMintHistoricalXPAndCutoverSurvivesRerun() throws {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v36-per-skill-level-up-notifications")
        try queue.write { db in
            try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES ('owner', 'old', 'earned', 100)")
            try db.execute(sql: "INSERT INTO xp_event (user_id, workout_id, skill, xp, kind, occurred_at) VALUES ('owner', 'old', 'chest', 26000, 'earned', 100)")
        }
        try IronroadDatabase.migrator.migrate(queue)
        let first = try queue.read { db in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_forge") == 0)
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event") == 26000)
            return try Double.fetchOne(db, sql: "SELECT enabled_at FROM kinetics_policy")
        }
        try IronroadDatabase.migrator.migrate(queue)
        #expect(try queue.read { try Double.fetchOne($0, sql: "SELECT enabled_at FROM kinetics_policy") } == first)
    }
}
