import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

/// One player, several devices: only one of them keeps the Energy at a time.
@Suite("One Energy for each player")
struct SQLiteRecoveryEnergyKeeperTests {
    typealias Payload = RecoveryEnergySnapshotUploadPayload
    typealias Source = Payload.SleepSource
    let snapshots = SQLiteRecoveryEnergySnapshotStoreTests()
    let start = SQLiteRecoveryEnergySnapshotStoreTests.now

    func hours(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3_600) }

    func reading(from store: String, at hour: Double = 0, seconds: Double = 0, sleep: Source? = nil,
                 continues: Payload? = nil, balance: Int = 62, cursor: Int64 = 0) -> Payload {
        snapshots.payload(asOf: hours(hour).addingTimeInterval(seconds), cursor: cursor, balance: balance, store: store,
                          sleep: sleep, continues: continues?.snapshotID)
    }

    @discardableResult
    func send(_ payload: Payload, to database: IronroadDatabase, user: UserID = .owner) async throws -> RecoveryEnergySnapshotStoreResult {
        try await snapshots.store(payload, in: database, at: payload.asOf, user: user)
    }

    func isStored(_ result: RecoveryEnergySnapshotStoreResult) -> Bool { if case .stored = result { true } else { false } }

    func held(_ database: IronroadDatabase, by user: UserID = .owner) async throws -> RecoveryEnergyReadingPayload {
        try await SQLiteRecoveryEnergySnapshotStore(database: database).reading(for: user).validated()
    }

    func addWorkouts(_ sequences: [Int], to database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            for sequence in sequences {
                let id = "fixture-\(sequence)"
                try db.execute(sql: "INSERT INTO xp_award (user_id, workout_id, kind, occurred_at) VALUES (?, ?, 'earned', 100)", arguments: [UserID.owner.rawValue, id])
                try db.execute(sql: "INSERT INTO workout_log (user_id, workout_id, title, started_at, ended_at) VALUES (?, ?, 'Fixture', 90, 100)", arguments: [UserID.owner.rawValue, id])
                try db.execute(sql: "INSERT INTO recovery_energy_workout_debit (sequence, user_id, workout_id, occurred_at, title, cost, formula_version) VALUES (?, ?, ?, 100, 'Fixture', 10, 1)", arguments: [sequence, UserID.owner.rawValue, id])
            }
        }
    }

    @Test("A second device that starts its own Energy is kept out, and nothing is written")
    func anotherLedgerIsKeptOut() async throws {
        let database = try IronroadDatabase.inMemory()
        try await send(reading(from: "phone", balance: 5), to: database)
        let before = try await database.writer.read { try Int.fetchOne($0, sql: "SELECT total_changes()") }
        #expect(try await send(reading(from: "tablet", at: 1, balance: 100), to: database) == .keptElsewhere)
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT total_changes()") } == before)
        #expect(try await held(database).reading?.balance == 5)
    }

    @Test("A build that cannot carry a reading on takes over only once the keeper is plainly gone")
    func olderBuilds() async throws {
        let database = try IronroadDatabase.inMemory()
        try await send(reading(from: "phone"), to: database)
        #expect(try await send(reading(from: "new-phone", at: 36, seconds: -1), to: database) == .keptElsewhere)
        #expect(isStored(try await send(reading(from: "new-phone", at: 36), to: database)))
        #expect(try await held(database).keeper?.storeInstanceID == "new-phone")
    }

    @Test("Taking over waits for the right silence", arguments: [
        (.measured, .assumed, 0), (.measured, .measured, 0), (.assumed, .assumed, 8), (.assumed, .measured, 36), (.measured, nil, 36)
    ] as [(Source, Source?, Double)])
    func silence(claimant: Source, keeper: Source?, needed: Double) async throws {
        let database = try IronroadDatabase.inMemory(), first = reading(from: "phone", sleep: keeper)
        try await send(first, to: database)
        if needed > 0 {
            #expect(try await send(reading(from: "tablet", at: needed, seconds: -1, sleep: claimant, continues: first),
                                   to: database) == .keptElsewhere)
        }
        #expect(isStored(try await send(reading(from: "tablet", at: needed, seconds: needed == 0 ? 1 : 0, sleep: claimant,
                                                continues: first), to: database)))
    }

    @Test("Taking over carries on from the newest reading and no other")
    func carriesOnFromTheNewest() async throws {
        let database = try IronroadDatabase.inMemory()
        let older = reading(from: "phone", sleep: .measured), newest = reading(from: "phone", at: 1, sleep: .measured)
        try await send(older, to: database)
        try await send(newest, to: database)
        let stranger = reading(from: "phone")
        for base in [older, stranger] {
            #expect(try await send(reading(from: "tablet", at: 20, sleep: .measured, continues: base), to: database) == .keptElsewhere)
        }
        #expect(isStored(try await send(reading(from: "tablet", at: 20, sleep: .measured, continues: newest), to: database)))
    }

    @Test("Taking over needs a later moment than the reading it carries on from")
    func carriesOnLater() async throws {
        let database = try IronroadDatabase.inMemory(), first = reading(from: "phone", sleep: .assumed)
        try await send(first, to: database)
        // No silence is needed here, so only the time of the reading decides.
        #expect(try await send(reading(from: "tablet", sleep: .measured, continues: first), to: database) == .keptElsewhere)
        #expect(isStored(try await send(reading(from: "tablet", seconds: 1, sleep: .measured, continues: first), to: database)))
    }

    @Test("Taking over cannot forget a workout the last reading had paid for")
    func workoutsAreNotDropped() async throws {
        let database = try IronroadDatabase.inMemory()
        try await addWorkouts([1, 2], to: database)
        let first = reading(from: "phone", sleep: .measured, cursor: 2)
        try await send(first, to: database)
        #expect(try await send(reading(from: "tablet", at: 9, sleep: .measured, continues: first, cursor: 1), to: database)
                == .invalid("cursor behind"))
        #expect(isStored(try await send(reading(from: "tablet", at: 9, sleep: .measured, continues: first, cursor: 2), to: database)))
    }

    @Test("Two devices taking over together leave one keeper")
    func oneWinner() async throws {
        let database = try IronroadDatabase.inMemory(), first = reading(from: "phone", sleep: .measured)
        try await send(first, to: database)
        let results = try await withThrowingTaskGroup(of: RecoveryEnergySnapshotStoreResult.self) { group in
            for device in 0..<8 {
                group.addTask { try await send(reading(from: "tablet-\(device)", at: 9, sleep: .measured, continues: first), to: database) }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(results.filter(isStored).count == 1)
        #expect(results.filter { $0 == .keptElsewhere }.count == 7)
    }

    @Test("The former keeper still gets its old receipt, but no new reading is taken from it")
    func formerKeeper() async throws {
        let database = try IronroadDatabase.inMemory(), first = reading(from: "phone", sleep: .measured)
        try await send(first, to: database)
        try await send(reading(from: "tablet", at: 9, sleep: .measured, continues: first), to: database)
        #expect(try await send(first, to: database)
                == .duplicate(.init(snapshotID: first.snapshotID, disposition: .duplicate, receivedAt: first.asOf)))
        #expect(try await send(reading(from: "phone", at: 10, sleep: .measured), to: database) == .keptElsewhere)
    }

    @Test("Ledgers from earlier installs never matter, and players never affect each other")
    func newestInstallKeeps() async throws {
        let database = try IronroadDatabase.inMemory(), other = try UserID("other")
        for (index, store) in ["first", "second", "third"].enumerated() {
            #expect(isStored(try await send(reading(from: store, at: Double(index) * 40), to: database)))
        }
        #expect(isStored(try await send(reading(from: "theirs", at: 81), to: database, user: other)))
        #expect(try await held(database).keeper?.storeInstanceID == "third")
        #expect(isStored(try await send(reading(from: "third", at: 82), to: database)))
        #expect(try await held(database, by: other).keeper?.storeInstanceID == "theirs")
    }

    @Test("A player with no reading takes the first device that sends one, whatever it claims")
    func firstReading() async throws {
        for base in [nil, reading(from: "phone")] {
            let database = try IronroadDatabase.inMemory()
            #expect(try await held(database) == .init(keeper: nil, reading: nil))
            #expect(isStored(try await send(reading(from: "tablet", at: 1, continues: base), to: database)))
        }
    }

    @Test("An old reading is still the place to carry on from")
    func oldReadingStands() async throws {
        let database = try IronroadDatabase.inMemory(), first = reading(from: "phone", sleep: .measured, balance: 12)
        try await send(first, to: database)
        let answer = try await held(database)
        #expect(answer.reading?.balance == 12 && answer.reading?.snapshotID == first.snapshotID)
        #expect(answer.keeper == .init(storeInstanceID: "phone", sleepSource: .measured, heardFromAt: start))
        // Nine days on, long past the age at which a reading may score a workout.
        #expect(isStored(try await send(reading(from: "tablet", at: 216, sleep: .measured, continues: first, balance: 90), to: database)))
    }

    @Test("A reading at a price since corrected is passed over while a clean one remains")
    func cleanReadingFirst() async throws {
        let database = try IronroadDatabase.inMemory()
        let clean = reading(from: "phone", balance: 40)
        try await send(clean, to: database)
        try await addWorkouts([1], to: database)
        let dirty = reading(from: "phone", at: 1, balance: 30, cursor: 1)
        try await send(dirty, to: database)
        #expect(try await held(database).reading?.snapshotID == dirty.snapshotID)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO recovery_energy_debit_revision(user_id,workout_id,revised_cost,formula_version,reason,operation_key,recorded_at)
                VALUES (?,'fixture-1',4,1,'price corrected','energy-reprice:test',200)
                """, arguments: [UserID.owner.rawValue])
        }
        #expect(try await held(database).reading?.snapshotID == clean.snapshotID)
        #expect(try await held(database).keeper?.heardFromAt == dirty.asOf)
        try await database.writer.write { try $0.execute(sql: "DELETE FROM recovery_energy_snapshot WHERE snapshot_id = ?", arguments: [clean.snapshotID]) }
        #expect(try await held(database).reading?.snapshotID == dirty.snapshotID)
    }
}
