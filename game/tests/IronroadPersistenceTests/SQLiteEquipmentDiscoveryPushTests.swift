import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Equipment discovery notification outbox")
struct SQLiteEquipmentDiscoveryPushTests {
    @Test("Delivery respects release and preference gates without suppressing the saved find", arguments: Array(0...3))
    func gatesPreserveFind(_ flags: Int) async throws {
        let database = try IronroadDatabase.inMemory()
        let date = Date(timeIntervalSince1970: 1_788_270_000)
        let enabled = flags & 1 != 0, preference = flags & 2 != 0
        _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: "11111111-1111-4111-8111-111111111111", platform: .ios,
            environment: .sandbox, token: PushToken(hexadecimal: "01020304"),
            expectedRevision: nil, appVersion: "0.1.0 (1714)", at: date, for: .owner)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE notification_preference SET loot_ready = ? WHERE user_id = 'owner'", arguments: [preference])
        }
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        let request = DerivedAwardRequest(awardID: "derived-123e4567-e89b-42d3-a456-426614174001",
            source: source.id, skill: .endurance, xp: 20_000, occurredAt: date, formulaVersion: 1)
        _ = try await SQLiteDerivedAwardStore(database: database, deliveryCreationEnabled: enabled, pilotDropRoll: { 0 })
            .record(request, source: source, receivedAt: date, for: .owner)
        let saved = try await SQLiteEquipmentDiscoveryStore(database: database).list(
            workoutID: request.awardID, unseenOnly: false, limit: 100, for: .owner)
        #expect(saved.items.count == 6)
        let claims = try await SQLiteProgressionNotificationOutbox(database: database).claimDue(at: date, limit: 50, leaseTTL: 60)
        #expect(claims.filter { $0.presentation.category == .equipmentFound }.count == (enabled && preference ? 6 : 0))
    }

    @Test("Every terminal find queues once beside level-up delivery, including retry")
    func terminalFindsQueueOnce() async throws {
        let database = try IronroadDatabase.inMemory()
        let date = Date(timeIntervalSince1970: 1_788_270_000)
        _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: "11111111-1111-4111-8111-111111111111", platform: .ios,
            environment: .sandbox, token: PushToken(hexadecimal: "01020304"),
            expectedRevision: nil, appVersion: "0.1.0 (1714)", at: date, for: .owner)
        _ = try await SQLiteDevicePushRegistrationStore(database: database).register(
            installationID: "22222222-2222-4222-8222-222222222222", platform: .ios,
            environment: .sandbox, token: PushToken(hexadecimal: "05060708"),
            expectedRevision: nil, appVersion: "0.1.0 (1714)", at: date, for: UserID("someone-else"))
        let source = try #require(DerivedAwardSources.source(id: "healthkit.workout.endurance"))
        let request = DerivedAwardRequest(awardID: "derived-123e4567-e89b-42d3-a456-426614174001",
            source: source.id, skill: .endurance, xp: 20_000, occurredAt: date, formulaVersion: 1)
        let awards = SQLiteDerivedAwardStore(database: database, deliveryCreationEnabled: true, pilotDropRoll: { 0 })
        _ = try await awards.record(request, source: source, receivedAt: date, for: .owner)
        let outbox = SQLiteProgressionNotificationOutbox(database: database)
        let claimed = try await outbox.claimDue(at: date, limit: 50, leaseTTL: 60)
        let finds = claimed.filter { $0.presentation.category == .equipmentFound }
        #expect(finds.count == 6)
        #expect(finds.allSatisfy { $0.installationID == "11111111-1111-4111-8111-111111111111" })
        #expect(Set(finds.map(\.eventID)).count == 6)
        #expect(claimed.contains { $0.presentation.category == .levelUp })
        let saved = try await SQLiteEquipmentDiscoveryStore(database: database).list(
            workoutID: request.awardID, unseenOnly: false, limit: 100, for: .owner)
        #expect(Set(finds.map(\.eventID)) == Set(saved.items.map(\.id)))
        #expect(finds.allSatisfy { $0.presentation.categoryIdentifier == .equipmentFound && $0.presentation.actionIdentifier == .viewEquipment })
        _ = try await awards.record(request, source: source, receivedAt: date, for: .owner)
        let second = try await outbox.claimDue(at: date, limit: 50, leaseTTL: 60)
        #expect(second.isEmpty)
        let find = try #require(finds.first)
        #expect(try await outbox.complete(find, result: .retryable(reason: "temporary", retryAfter: nil),
            at: date, retryAt: date.addingTimeInterval(20)) == .applied)
        let retry = try #require(try await outbox.claimDue(at: date.addingTimeInterval(20), limit: 50, leaseTTL: 60).first)
        #expect(retry.deliveryID == find.deliveryID)
        #expect(retry.presentation == find.presentation)
        #expect(retry.apnsID == find.apnsID)
        #expect(retry.attempt == 2)
        #expect(try await outbox.complete(find, result: .accepted, at: date.addingTimeInterval(21), retryAt: nil) == .staleLease)
        #expect(try await outbox.complete(retry, result: .accepted, at: date.addingTimeInterval(21), retryAt: nil) == .applied)
    }
}
