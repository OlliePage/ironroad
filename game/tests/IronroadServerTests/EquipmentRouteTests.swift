import IronroadCore
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import IronroadServer

@Suite("Equipment routes")
struct EquipmentRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let acquiredAt = Date(timeIntervalSince1970: 1_788_270_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private struct EmptySkillLedger: SkillLedgerStore {
        func entries(for skill: Skill, awardLimit: Int, includeDecayEvents: Bool, user: UserID) -> SkillLedgerPage {
            SkillLedgerPage(entries: [], hasMore: false)
        }
    }

    private actor RecordingEquipmentStore: EquipmentStore {
        private var value: EquipmentStatePayload
        private var updates: [(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?)] = []
        private var discards: [String] = []
        private var users: [UserID] = []

        init(equipped: Bool = false) {
            value = Self.payload(equipped: equipped)
        }

        func state(for user: UserID) -> EquipmentStatePayload { value }

        func update(
            slot: EquipmentSlot,
            itemID: EquipmentItemID?,
            copyID: String?,
            at date: Date,
            for user: UserID
        ) -> EquipmentSlotUpdateResult {
            // Recorded so a route that stopped resolving the user, or resolved
            // the wrong one, fails here rather than silently passing.
            users.append(user)
            updates.append((slot: slot, itemID: itemID, copyID: copyID))
            guard itemID == nil || itemID == .ironboundBarbell else {
                return .itemNotOwned
            }
            value = Self.payload(equipped: itemID != nil)
            return .updated(value)
        }

        func discard(copyID: String, at date: Date, for user: UserID) -> EquipmentDiscardResult {
            users.append(user)
            discards.append(copyID)
            guard copyID == "ironbound_barbell@drop-workout" else { return .notFound }
            value = EquipmentStatePayload(items: [])
            return .discarded(value)
        }

        func recordedUpdates() -> [(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?)] { updates }

        func recordedDiscards() -> [String] { discards }

        func recordedUsers() -> [UserID] { users }

        private static func payload(equipped: Bool) -> EquipmentStatePayload {
            EquipmentStatePayload(items: [OwnedEquipmentItemPayload(
                item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "drop-workout",
                acquiredAt: EquipmentRouteTests.acquiredAt,
                isEquipped: equipped
            )])
        }
    }

    private func makeApplication(
        equipment: (any EquipmentStore)?,
        writeKey: String? = Self.writeKey,
        xpStore: InMemorySkillXPStore = InMemorySkillXPStore(),
        scoringVersion: ScoringVersion = .current
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: xpStore,
            readAPIKey: Self.readKey,
            appWriteAPIKey: writeKey,
            skillLedger: EmptySkillLedger(),
            equipment: equipment,
            scoringVersion: scoringVersion
        ))
    }

    @Test("The read key lists inventory while only the write key equips it")
    func credentialSeparatedLoadout() async throws {
        let store = RecordingEquipmentStore()
        try await makeApplication(equipment: store).test(.router) { client in
            try await client.execute(
                uri: "/equipment",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: EquipmentStatePayload.self)
                #expect(state.items.count == 1)
                #expect(state.equippedItemIDs.isEmpty)
            }

            try await client.execute(
                uri: "/equipment/slots/weapon",
                method: .put,
                headers: [
                    .authorization: Self.readKey,
                    .contentType: "application/json"
                ],
                body: Self.body(EquipmentSlotUpdateRequest(itemID: .ironboundBarbell))
            ) { response in
                #expect(response.status == .unauthorized)
            }

            try await client.execute(
                uri: "/equipment/slots/weapon",
                method: .put,
                headers: [
                    .authorization: Self.writeKey,
                    .contentType: "application/json"
                ],
                body: Self.body(EquipmentSlotUpdateRequest(itemID: .ironboundBarbell))
            ) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: EquipmentStatePayload.self)
                #expect(state.equippedItemIDs == [.ironboundBarbell])
            }
        }

        let updates = await store.recordedUpdates()
        #expect(updates.count == 1)
        #expect(updates.first?.slot == .weapon)
        #expect(updates.first?.itemID == .ironboundBarbell)
    }

    @Test("An equipped weapon becomes an authoritative Chest active effect")
    func skillEffect() async throws {
        let store = RecordingEquipmentStore(equipped: true)
        try await makeApplication(equipment: store).test(.router) { client in
            try await client.execute(
                uri: "/skills/chest/ledger",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let ledger = try Self.decode(response.body, as: SkillLedgerPayload.self)
                #expect(ledger.activeEffects.count == 1)
                #expect(ledger.activeEffects.first?.title == "Ironbound Barbell")
            }
        }
    }

    @Test("The neglect bonus is listed after the gear, and gear is still listed without it")
    func gearAndNeglectBonus() async throws {
        let xpStore = InMemorySkillXPStore()
        try await xpStore.append(workoutID: "past", xpBySkill: Dictionary(uniqueKeysWithValues: Skill.lifting.map {
            ($0, Double(LevelCurve.xp(forLevel: $0 == .chest ? 40 : 95)))
        }), kind: .earned, occurredAt: Date(timeIntervalSince1970: 1_788_270_000), for: .owner)
        for (version, titles) in [(ScoringVersion.v7, ["Ironbound Barbell"]), (.v8, ["Ironbound Barbell", "Neglect bonus"])] {
            try await makeApplication(equipment: RecordingEquipmentStore(equipped: true), xpStore: xpStore, scoringVersion: version)
                .test(.router) { client in
                    try await client.execute(uri: "/skills/chest/ledger", method: .get, headers: [.authorization: Self.readKey]) { response in
                        let ledger = try Self.decode(response.body, as: SkillLedgerPayload.self)
                        #expect(ledger.activeEffects.map(\.title) == titles, "v\(version.id)")
                    }
                }
        }
    }

    @Test("Malformed mutations and unavailable stores fail closed")
    func invalidAndUnavailable() async throws {
        let store = RecordingEquipmentStore()
        try await makeApplication(equipment: store).test(.router) { client in
            for uri in ["/equipment/slots/not-a-slot", "/equipment/slots/weapon"] {
                try await client.execute(
                    uri: uri,
                    method: .put,
                    headers: [
                        .authorization: Self.writeKey,
                        .contentType: "application/json"
                    ],
                    body: ByteBuffer(string: "{\"itemID\":\"not-an-item\"}")
                ) { response in
                    #expect(
                        response.status == .notFound
                            || response.status == .badRequest
                    )
                }
            }
        }

        try await makeApplication(equipment: nil).test(.router) { client in
            try await client.execute(
                uri: "/equipment",
                method: .get,
                headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    @Test("A missing or misspelled itemID cannot silently unequip the weapon")
    func missingItemIDFailsClosed() async throws {
        let store = RecordingEquipmentStore(equipped: true)
        try await makeApplication(equipment: store).test(.router) { client in
            for json in ["{}", "{\"itemId\":null}"] {
                try await client.execute(
                    uri: "/equipment/slots/weapon",
                    method: .put,
                    headers: [
                        .authorization: Self.writeKey,
                        .contentType: "application/json"
                    ],
                    body: ByteBuffer(string: json)
                ) { response in
                    #expect(response.status == .badRequest)
                }
            }
        }

        #expect(await store.recordedUpdates().isEmpty)
    }

    @Test("Discard needs the write key; the read key is refused")
    func discardNeedsWriteKey() async throws {
        let store = RecordingEquipmentStore()
        try await makeApplication(equipment: store).test(.router) { client in
            try await client.execute(uri: "/equipment/copies/ironbound_barbell@drop-workout/discard", method: .post,
                headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .unauthorized)
            }
            try await client.execute(uri: "/equipment/copies/ironbound_barbell@drop-workout/discard", method: .post,
                headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
                let state = try Self.decode(response.body, as: EquipmentStatePayload.self)
                #expect(state.items.isEmpty)
            }
        }
        #expect(await store.recordedDiscards() == ["ironbound_barbell@drop-workout"])
    }

    @Test("Discarding an unknown copy is a 404, and a repeat discard is a 200")
    func discardNotFoundAndRepeat() async throws {
        let store = RecordingEquipmentStore()
        try await makeApplication(equipment: store).test(.router) { client in
            try await client.execute(uri: "/equipment/copies/ironbound_barbell@nope/discard", method: .post,
                headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .notFound)
            }
            for _ in 0..<2 {
                try await client.execute(uri: "/equipment/copies/ironbound_barbell@drop-workout/discard", method: .post,
                    headers: [.authorization: Self.writeKey]) { response in
                    #expect(response.status == .ok)
                }
            }
        }
    }

    @Test("The equip body may name a copy, and the old item-only body still equips")
    func equipBodyCompatibility() async throws {
        let store = RecordingEquipmentStore()
        try await makeApplication(equipment: store).test(.router) { client in
            for body in [
                #"{"itemID":"ironbound_barbell","copyID":"ironbound_barbell@drop-workout"}"#,
                #"{"itemID":"ironbound_barbell"}"#
            ] {
                try await client.execute(uri: "/equipment/slots/weapon", method: .put,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                    body: ByteBuffer(string: body)) { response in
                    #expect(response.status == .ok)
                }
            }
        }
        #expect(await store.recordedUpdates().map(\.copyID) == ["ironbound_barbell@drop-workout", nil])
    }

    private static func body<Value: Encodable>(_ value: Value) -> ByteBuffer {
        ByteBuffer(data: try! JSONEncoder().encode(value))
    }

    private static func decode<Value: Decodable>(
        _ body: ByteBuffer,
        as type: Value.Type
    ) throws -> Value {
        try JSONDecoder().decode(type, from: Data(buffer: body))
    }
}
