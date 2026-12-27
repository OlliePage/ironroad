import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite dated body mass and atomic replay")
struct SQLiteBodyMassStoreTests {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
    private let user = try! UserID("body-mass-test")

    private func at(_ day: Double) -> Date { epoch.addingTimeInterval(day * 86_400) }
    private func request(_ number: Int, kg: Double, day: Double, source: BodyMassSource = .manual) -> BodyMassReadingRequest {
        .init(readingID: String(format: "mass-00000000-0000-0000-0000-%012d", number),
              kilograms: kg, measuredAt: at(day), source: source)
    }
    private func graph(_ db: IronroadDatabase) -> (SQLiteBodyMassProvider, SQLiteBodyMassStore) {
        let provider = SQLiteBodyMassProvider(database: db, configured: { _, _, _ in 100 })
        return (provider, SQLiteBodyMassStore(database: db, provider: provider))
    }
    private func receipt(_ result: BodyMassRecordResult) throws -> BodyMassReceiptPayload {
        switch result {
        case .recorded(let payload), .duplicate(let payload): return payload
        case .conflict: throw SQLiteBodyMassError.invalidStoredReading
        }
    }

    @Test("The indexed dated provider and public state share the exact interval and persistent fallback")
    func datedMeanAndFallback() async throws {
        let db = try IronroadDatabase.inMemory()
        let (provider, store) = graph(db)
        #expect(try await store.state(at: at(0), for: user).source == .configured)
        for value in [request(1, kg: 70, day: 0), request(2, kg: 80, day: 6), request(3, kg: 100, day: 7)] {
            _ = try await store.record(value, receivedAt: at(8), for: user)
        }
        let state = try await store.state(at: at(7), for: user)
        #expect(state.averageKilograms == 90)
        #expect(state.latest?.readingID == request(3, kg: 100, day: 7).readingID)
        #expect(state.asOf == at(7))
        #expect(try await provider.bodyMass(on: at(7), for: user) == BodyMassReading(kilograms: 90, measuredAt: at(7), source: .measured))
        #expect(try await provider.bodyMass(on: at(800), for: user)?.kilograms == 100)
        #expect(try await provider.bodyMass(on: at(-1), for: user)?.source == .configured)
        #expect(try await store.state(at: at(7), for: try UserID("other")).source == .configured)
    }

    @Test("Same-time IDs resolve deterministically regardless of insertion and average every sample")
    func tieOrder() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        _ = try await store.record(request(9, kg: 90, day: 0), receivedAt: at(1), for: user)
        _ = try await store.record(request(1, kg: 70, day: 0), receivedAt: at(1), for: user)
        #expect(try await store.state(at: at(1), for: user).averageKilograms == 80)
        let stale = try await store.state(at: at(30), for: user)
        #expect(stale.averageKilograms == 90)
        #expect(stale.latest?.readingID == request(9, kg: 90, day: 0).readingID)
    }

    @Test("A Health reading and a manual reading on the same day both count, and the later one is latest")
    func healthAndManualOnTheSameDayResolvePredictably() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        // The player weighs in manually in the morning, then a synced Health
        // scale reading (a smart scale, or a delayed HealthKit delivery)
        // arrives for later the same day. Neither source is special: both
        // readings are simply averaged, and "latest" is whichever has the
        // later measurement instant, exactly as two manual readings would.
        let morning = request(1, kg: 79, day: 0, source: .manual)
        let evening = request(2, kg: 81, day: 0.4, source: .healthKit)
        _ = try await store.record(morning, receivedAt: at(1), for: user)
        _ = try await store.record(evening, receivedAt: at(1), for: user)
        let state = try await store.state(at: at(1), for: user)
        #expect(state.averageKilograms == 80)
        #expect(state.latest?.readingID == evening.readingID)
        #expect(state.latest?.source == .healthKit)
        #expect(state.latest?.kilograms == 81)

        // Arrival order does not matter either: the same two readings in the
        // other order settle on the identical average and latest reading.
        let (_, reversedStore) = graph(db)
        let otherUser = try UserID("body-mass-order-test")
        _ = try await reversedStore.record(evening, receivedAt: at(1), for: otherUser)
        _ = try await reversedStore.record(morning, receivedAt: at(1), for: otherUser)
        let reversedState = try await reversedStore.state(at: at(1), for: otherUser)
        #expect(reversedState.averageKilograms == state.averageKilograms)
        #expect(reversedState.latest?.readingID == state.latest?.readingID)
    }

    @Test("Idempotent retries retain the original run and return current state without writes")
    func duplicateAndConflict() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        let value = request(1, kg: 80, day: 0)
        let original = try receipt(await store.record(value, receivedAt: at(0), for: user))
        #expect(!original.duplicate && !original.replayed)
        _ = try await store.record(request(2, kg: 90, day: 1), receivedAt: at(1), for: user)
        let before = try await auditSnapshot(db)
        let retry = try receipt(await store.record(value, receivedAt: at(2), for: user))
        #expect(retry.duplicate && !retry.replayed)
        #expect(retry.projectionRunID == original.projectionRunID)
        #expect(retry.state.averageKilograms == 85)
        #expect(retry.state.asOf == at(2))
        #expect(try await store.record(request(1, kg: 81, day: 0), receivedAt: at(2), for: user) == .conflict)
        #expect(try await store.record(request(1, kg: 80, day: 1), receivedAt: at(2), for: user) == .conflict)
        #expect(try await store.record(request(1, kg: 80, day: 0, source: .healthKit), receivedAt: at(2), for: user) == .conflict)
        #expect(try await auditSnapshot(db) == before)
        // The client ID is user-scoped, unlike the global Hevy award ID.
        let other = try receipt(await store.record(value, receivedAt: at(2), for: try UserID("other")))
        #expect(!other.duplicate)
        #expect(other.projectionRunID != original.projectionRunID)
    }

    @Test("One Health weigh-in read by two devices counts once, whichever ID or half second each gives it")
    func aHealthWeighInFromTwoDevicesCountsOnce() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        let phone = request(1, kg: 80, day: 1, source: .healthKit)
        let original = try receipt(await store.record(phone, receivedAt: at(1), for: user))
        _ = try await store.record(request(2, kg: 90, day: 2, source: .healthKit), receivedAt: at(2), for: user)
        let before = try await auditSnapshot(db)

        let copies = [
            BodyMassReadingRequest(readingID: request(3, kg: 80, day: 1).readingID, kilograms: 80,
                                   measuredAt: at(1), source: .healthKit),
            BodyMassReadingRequest(readingID: request(4, kg: 80, day: 1).readingID, kilograms: 80.04,
                                   measuredAt: at(1).addingTimeInterval(1.9), source: .healthKit),
            BodyMassReadingRequest(readingID: request(5, kg: 80, day: 1).readingID, kilograms: 79.96,
                                   measuredAt: at(1).addingTimeInterval(-1.9), source: .healthKit)
        ]
        for copy in copies {
            guard case .duplicate(let answer) = try await store.record(copy, receivedAt: at(3), for: user) else {
                Issue.record("\(copy.readingID) was counted again")
                continue
            }
            // An installed app refuses an answer that is not about its own reading.
            #expect(answer.readingID == copy.readingID)
            #expect(answer.kilograms == copy.kilograms)
            #expect(answer.measuredAt == copy.measuredAt)
            #expect(answer.source == .healthKit)
            #expect(answer.duplicate && !answer.replayed)
            #expect(answer.projectionRunID == original.projectionRunID)
            // Counted twice, the first weigh-in would pull this below 85.
            #expect(answer.state.averageKilograms == 85)
        }
        #expect(try await auditSnapshot(db) == before)

        // Another player's weigh-in is never this one.
        guard case .recorded = try await store.record(copies[0], receivedAt: at(3), for: try UserID("other")) else {
            Issue.record("Another player's weigh-in was taken for a copy")
            return
        }
    }

    @Test("The same Health entry read a little differently keeps its first figure, and is no error")
    func theSameHealthEntryKeepsItsFirstFigure() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        let phone = request(1, kg: 80, day: 1, source: .healthKit)
        let original = try receipt(await store.record(phone, receivedAt: at(1), for: user))
        let before = try await auditSnapshot(db)

        let tablet = BodyMassReadingRequest(readingID: phone.readingID, kilograms: 80.3,
                                            measuredAt: at(1).addingTimeInterval(2), source: .healthKit)
        guard case .duplicate(let answer) = try await store.record(tablet, receivedAt: at(2), for: user) else {
            Issue.record("The same Health entry was refused")
            return
        }
        #expect(answer.kilograms == 80.3 && answer.measuredAt == tablet.measuredAt)
        #expect(answer.projectionRunID == original.projectionRunID)
        #expect(answer.state.averageKilograms == 80)
        #expect(try await auditSnapshot(db) == before)

        // A different time is a different claim, as before.
        let elsewhere = BodyMassReadingRequest(readingID: phone.readingID, kilograms: 80,
                                               measuredAt: at(1).addingTimeInterval(2.5), source: .healthKit)
        #expect(try await store.record(elsewhere, receivedAt: at(2), for: user) == .conflict)
    }

    @Test("A weigh-in corrected in Health at the same minute still counts")
    func aCorrectedWeighInAtTheSameMinuteStillCounts() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        _ = try await store.record(request(1, kg: 88, day: 1, source: .healthKit), receivedAt: at(1), for: user)
        let corrected = request(2, kg: 78, day: 1, source: .healthKit)
        guard case .recorded(let answer) = try await store.record(corrected, receivedAt: at(1), for: user) else {
            Issue.record("The correction was lost behind the wrong figure")
            return
        }
        #expect(answer.state.averageKilograms == 83)
        // The same weight a few seconds later is a second weigh-in.
        let again = BodyMassReadingRequest(readingID: request(3, kg: 78, day: 1).readingID, kilograms: 78,
                                           measuredAt: at(1).addingTimeInterval(3), source: .healthKit)
        guard case .recorded = try await store.record(again, receivedAt: at(2), for: user) else {
            Issue.record("A second weigh-in was taken for a copy")
            return
        }
    }

    @Test("A weigh-in typed in by hand always counts, whatever Health says at the same moment")
    func aManualEntryAtTheSameMinuteStillCounts() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        for value in [request(1, kg: 80, day: 1, source: .healthKit), request(2, kg: 80, day: 1),
                      request(3, kg: 80, day: 1)] {
            guard case .recorded = try await store.record(value, receivedAt: at(1), for: user) else {
                Issue.record("\(value.readingID) was taken for a copy")
                continue
            }
        }
        #expect(try await auditSnapshot(db)[0].count == 3)
    }

    @Test("Concurrent identical requests create one reading and one original audit")
    func concurrentDuplicate() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        let value = request(1, kg: 80, day: 0)
        async let left = store.record(value, receivedAt: at(0), for: user)
        async let right = store.record(value, receivedAt: at(0), for: user)
        let payloads = try await [receipt(left), receipt(right)]
        #expect(payloads.filter(\.duplicate).count == 1)
        #expect(Set(payloads.map(\.projectionRunID)).count == 1)
        try await db.writer.read { (db: Database) throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_mass_reading") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") == 1)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }

    @Test("Accepted future skew is audited but not current until the measurement date")
    func futureReading() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        let value = request(1, kg: 80, day: 300.0 / 86_400)
        let result = try receipt(await store.record(value, receivedAt: at(0), for: user))
        #expect(result.measuredAt == value.measuredAt)
        #expect(!result.replayed)
        #expect(result.state.averageKilograms == 100)
        #expect(result.state.latest == nil)
        #expect(try await store.state(at: value.measuredAt, for: user).averageKilograms == 80)
    }

    @Test("A writer failure after insertion or replay rolls back reading and audit", arguments: [BodyMassMutationCheckpoint.inserted, .replayed])
    func rollback(_ stage: BodyMassMutationCheckpoint) async throws {
        struct Injected: Error {}
        let db = try IronroadDatabase.inMemory()
        let (provider, _) = graph(db)
        let store = SQLiteBodyMassStore(database: db, provider: provider) { checkpoint, _ in
            if checkpoint == stage { throw Injected() }
        }
        await #expect(throws: Injected.self) {
            try await store.record(request(1, kg: 80, day: 0), receivedAt: at(0), for: user)
        }
        try await db.writer.read { (db: Database) throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_mass_reading") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM projection_run") == 0)
        }
    }

    @Test("Invalid finite dates and range are rejected at the store boundary")
    func storeValidation() async throws {
        let db = try IronroadDatabase.inMemory()
        let (_, store) = graph(db)
        await #expect(throws: BodyMassValidationError.kilogramsOutOfRange) {
            try await store.record(request(1, kg: .infinity, day: 0), receivedAt: at(0), for: user)
        }
        await #expect(throws: BodyMassValidationError.invalidMeasuredAt) {
            try await store.record(request(1, kg: 80, day: -.infinity), receivedAt: at(0), for: user)
        }
        #expect(try await auditSnapshot(db).allSatisfy(\.isEmpty))
    }

    @Test("Missing dated and configured mass is unavailable, never fabricated")
    func absentMass() async throws {
        let db = try IronroadDatabase.inMemory()
        let provider = SQLiteBodyMassProvider(database: db)
        #expect(try await provider.bodyMass(on: at(0), for: user) == nil)
        let store = SQLiteBodyMassStore(database: db, provider: provider)
        await #expect(throws: SQLiteBodyMassError.unavailable) { try await store.state(at: at(0), for: user) }
    }

    private func auditSnapshot(_ database: IronroadDatabase) async throws -> [[SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            [try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM body_mass_reading ORDER BY id"),
             try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM projection_run ORDER BY id")]
        }
    }
}
