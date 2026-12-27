import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("SQLite Energy snapshots")
struct SQLiteRecoveryEnergySnapshotStoreTests {
    static let now = Date(timeIntervalSince1970: 1_791_158_400)
    func payload(id: String = UUID().uuidString.lowercased(), asOf: Date = Self.now,
                 cursor: Int64 = 0, anchor: Date? = nil, balance: Int = 62, store: String = "private-ledger",
                 sleep: RecoveryEnergySnapshotUploadPayload.SleepSource? = nil,
                 continues: String? = nil) -> RecoveryEnergySnapshotUploadPayload {
        .init(snapshotID: id, storeInstanceID: store, ledgerRevision: 2,
              balance: balance, asOf: asOf, workoutCursor: cursor,
              passiveAnchor: anchor ?? asOf.addingTimeInterval(-86_400), sleepSource: sleep,
              timeZoneIdentifier: sleep == nil ? nil : "Europe/London", continuesSnapshotID: continues)
    }
    func store(_ payload: RecoveryEnergySnapshotUploadPayload, in database: IronroadDatabase,
               at: Date = Self.now, user: UserID = .owner, body: Data? = nil) async throws -> RecoveryEnergySnapshotStoreResult {
        try await SQLiteRecoveryEnergySnapshotStore(database: database).store(
            payload, body: try body ?? APIJSONCoding.encode(payload), receivedAt: at, for: user)
    }
    @Test func storesValidSnapshot() async throws {
        let database = try IronroadDatabase.inMemory(), p = payload()
        #expect(try await store(p, in: database) == .stored(.init(snapshotID: p.snapshotID, disposition: .stored, receivedAt: Self.now)))
        try await database.writer.read { db throws -> Void in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT * FROM recovery_energy_snapshot"))
            #expect(row["balance"] as Int == 62)
            #expect(row["store_instance_id"] as String == "private-ledger")
            #expect((row["body_sha256"] as String).count == 64)
        }
    }
    @Test func identicalRepeatIsDuplicateEvenWhenOldAndNeverPrunes() async throws {
        let database = try IronroadDatabase.inMemory(), p = payload()
        _ = try await store(p, in: database)
        let before = try await database.writer.read { try Int.fetchOne($0, sql: "SELECT total_changes()") }
        #expect(try await store(p, in: database, at: Self.now.addingTimeInterval(30 * 86_400)) == .duplicate(.init(snapshotID: p.snapshotID, disposition: .duplicate, receivedAt: Self.now)))
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT total_changes()") } == before)
    }
    @Test func sameIDDifferentBodyConflictsEvenWhenOld() async throws {
        let database = try IronroadDatabase.inMemory(), p = payload()
        _ = try await store(p, in: database)
        #expect(try await store(p, in: database, at: Self.now.addingTimeInterval(86_400), body: APIJSONCoding.encode(p) + Data([32])) == .conflict)
        if case .invalid = try await store(payload(id: p.snapshotID, balance: -26), in: database) {} else { Issue.record("structural validation must precede conflict lookup") }
    }
    @Test func cursorAboveHighWaterIsInvalid() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(try await store(payload(cursor: 1), in: database) == .invalid("cursor ahead"))
        #expect(try await store(payload(cursor: Int64.max), in: database) == .invalid("cursor ahead"))
    }
    @Test func debitHighWaterIsScopedAndAcceptsAnIncludedPrefix() async throws {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            for (user, sequence) in [(UserID.owner, 2), (try UserID("other"), 9)] {
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', 100)", arguments: [user.rawValue, "fixture-\(sequence)"])
                try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, started_at, ended_at) VALUES (?, ?, 'Fixture', 90, 100)", arguments: [user.rawValue, "fixture-\(sequence)"])
                try db.execute(sql: "INSERT INTO recovery_energy_workout_debit (sequence, user_id, workout_id, occurred_at, title, cost, formula_version) VALUES (?, ?, ?, 100, 'Fixture', 10, 1)", arguments: [sequence, user.rawValue, "fixture-\(sequence)"])
            }
        }
        if case .stored = try await store(payload(cursor: 2), in: database) {} else { Issue.record("valid prefix refused") }
        if case .stored = try await store(payload(cursor: 1), in: database) {} else { Issue.record("older prefix refused") }
        #expect(try await store(payload(cursor: 9), in: database) == .invalid("cursor ahead"))
    }
    @Test func asOfTooFarAheadOrBehindIsInvalid() async throws {
        let database = try IronroadDatabase.inMemory()
        for offset in [-3601.0, 301] {
            #expect(try await store(payload(asOf: Self.now.addingTimeInterval(offset)), in: database) == .invalid("clock skew"))
        }
        for offset in [-3600.0, 300] {
            if case .stored = try await store(payload(asOf: Self.now.addingTimeInterval(offset)), in: database) {} else { Issue.record("boundary refused") }
        }
    }
    @Test func structuralAndExtremeInputsCannotReachSQLite() async throws {
        let database = try IronroadDatabase.inMemory()
        for p in [payload(balance: -26), payload(asOf: Date(timeIntervalSince1970: .infinity)),
                  payload(anchor: Date(timeIntervalSince1970: -Double.greatestFiniteMagnitude)),
                  payload(anchor: Self.now.addingTimeInterval(1)), payload(cursor: -1)] {
            if case .invalid = try await store(p, in: database, body: Data()) {} else { Issue.record("invalid input accepted") }
        }
        #expect(try await store(payload(), in: database, at: Date(timeIntervalSince1970: .nan), body: Data()) == .invalid("clock skew"))
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM recovery_energy_snapshot") } == 0)
    }
    @Test func retentionKeepsNewestAndLastFourteenDaysAndIsUserScoped() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("other")
        let old = payload(), recent = payload(asOf: Self.now.addingTimeInterval(7 * 86_400))
        _ = try await store(old, in: database)
        _ = try await store(old, in: database, user: other)
        _ = try await store(recent, in: database, at: recent.asOf)
        let incoming = payload(asOf: Self.now.addingTimeInterval(20 * 86_400))
        _ = try await store(incoming, in: database, at: incoming.asOf)
        try await database.writer.read { db throws -> Void in
            #expect(try String.fetchAll(db, sql: "SELECT snapshot_id FROM recovery_energy_snapshot WHERE user_id = ? ORDER BY as_of", arguments: [UserID.owner.rawValue]) == [recent.snapshotID, incoming.snapshotID])
            #expect(try String.fetchAll(db, sql: "SELECT snapshot_id FROM recovery_energy_snapshot WHERE user_id = ?", arguments: [other.rawValue]) == [old.snapshotID])
        }
        // Receiving a recent but backdated row must preserve the greatest as_of,
        // even when both candidates are beyond retention in a later transaction.
        _ = try await store(payload(asOf: incoming.asOf.addingTimeInterval(-300)), in: database, at: incoming.asOf)
    }
    @Test func retentionExemptsNewestAtAStaleClockAndKeepsBoundary() async throws {
        let database = try IronroadDatabase.inMemory()
        let old = payload(), newest = payload(asOf: Self.now.addingTimeInterval(100))
        _ = try await store(old, in: database)
        _ = try await store(newest, in: database, at: newest.asOf)
        try await database.writer.write { db in
            try SQLiteRecoveryEnergySnapshotStore.prune(for: .owner, receivedAt: Self.now.addingTimeInterval(30 * 86400), in: db)
        }
        #expect(try await database.writer.read { try String.fetchAll($0, sql: "SELECT snapshot_id FROM recovery_energy_snapshot") } == [newest.snapshotID])
        let boundary = payload(asOf: newest.asOf.addingTimeInterval(14 * 86400))
        _ = try await store(boundary, in: database, at: boundary.asOf)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM recovery_energy_snapshot") } == 2)
    }
    @Test func snapshotsAreUserScoped() async throws {
        let database = try IronroadDatabase.inMemory(), p = payload()
        _ = try await store(p, in: database)
        if case .stored = try await store(payload(id: p.snapshotID, balance: 80), in: database, user: try UserID("other")) {} else { Issue.record("cross-user collision") }
    }
    @Test func concurrentRetriesHaveExactlyOneInsertAndStableReceipt() async throws {
        let database = try IronroadDatabase.inMemory(), p = payload()
        let results = try await withThrowingTaskGroup(of: RecoveryEnergySnapshotStoreResult.self) { group in
            for _ in 0..<12 { group.addTask { try await store(p, in: database) } }
            var results: [RecoveryEnergySnapshotStoreResult] = []
            for try await result in group { results.append(result) }
            return results
        }
        #expect(results.filter { if case .stored = $0 { true } else { false } }.count == 1)
        #expect(results.filter { if case .duplicate = $0 { true } else { false } }.count == 11)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM recovery_energy_snapshot") } == 1)
    }
    @Test func concurrentDifferentBodiesNeverOverwriteTheWinner() async throws {
        let database = try IronroadDatabase.inMemory(), p = payload()
        let results = try await withThrowingTaskGroup(of: RecoveryEnergySnapshotStoreResult.self) { group in
            for balance in 1...12 {
                group.addTask { try await store(payload(id: p.snapshotID, balance: balance), in: database) }
            }
            var results: [RecoveryEnergySnapshotStoreResult] = []
            for try await result in group { results.append(result) }
            return results
        }
        #expect(results.filter { if case .stored = $0 { true } else { false } }.count == 1)
        #expect(results.filter { $0 == .conflict }.count == 11)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM recovery_energy_snapshot") } == 1)
    }
}
