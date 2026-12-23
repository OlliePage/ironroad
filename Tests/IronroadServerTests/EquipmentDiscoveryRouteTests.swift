import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import Testing
@testable import IronroadServer

@Suite("Equipment discovery routes")
struct EquipmentDiscoveryRouteTests {
    static let readKey = "discovery-test-read-key"
    static let writeKey = "discovery-test-write-key"
    static let eventID = "evt_0123456789abcdef0123456789abcdef"
    static let date = Date(timeIntervalSince1970: 1_788_270_000)
    static var sample: EquipmentDiscoveryPayload { find("wood_axe") }
    static func find(_ itemID: ItemID) -> EquipmentDiscoveryPayload {
        .init(id: eventID, workoutID: "w1", item: ItemCatalog.item(itemID)!, rarity: .common,
              acquiredAt: date, finalizedAt: date, seenAt: nil, quantityOwned: 1, currentSlotItemID: nil,
              equipmentStateToken: "fixture-empty-equipment")
    }
    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
    actor Store: EquipmentDiscoveryStore {
        var reads = 0
        var actions: [EquipmentDiscoveryActionRequest] = []
        var users: [UserID] = []
        let find: EquipmentDiscoveryPayload
        var result: EquipmentDiscoveryActionResult
        init(_ find: EquipmentDiscoveryPayload = sample) { self.find = find; result = .applied(find) }
        func setResult(_ value: EquipmentDiscoveryActionResult) { result = value }
        func list(workoutID: String?, unseenOnly: Bool, limit: Int, for user: UserID) -> EquipmentDiscoveryPage {
            reads += 1; users.append(user)
            return .init(items: [find])
        }
        func discovery(id: String, for user: UserID) -> EquipmentDiscoveryPayload? {
            reads += 1; users.append(user)
            return id == eventID ? find : nil
        }
        func act(id: String, request: EquipmentDiscoveryActionRequest, levelsBySkill: [Skill: Int],
                 at date: Date, for user: UserID) -> EquipmentDiscoveryActionResult {
            actions.append(request); users.append(user)
            return result
        }
    }
    func app(_ store: Store?, outfits: OutfitLadder? = nil) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "test-webhook"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(), readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
            notificationWriteAPIKey: "notification-only", equipmentDiscoveries: store, outfits: outfits, now: { Self.date }))
    }
    @Test("A found outfit piece says what it adds to lifting XP, only where outfits count", arguments: [
        ("leather_hood", true), ("leather_hood", false), ("wood_axe", true)
    ])
    func outfitPiece(itemID: String, outfitsCount: Bool) async throws {
        let outfits = outfitsCount ? OutfitLadder.live : nil
        let expected = outfits?.multiplier(for: ItemID(rawValue: itemID))
        #expect((expected != nil) == (itemID == "leather_hood" && outfitsCount))
        try await app(Store(Self.find(ItemID(rawValue: itemID))), outfits: outfits).test(.router) { client in
            try await client.execute(uri: "/equipment-discoveries", method: .get, headers: [.authorization: Self.readKey]) { response in
                let page = try APIJSONCoding.decode(EquipmentDiscoveryPage.self, from: Data(response.body.readableBytesView))
                #expect(page.items.map(\.liftingXPMultiplier) == [expected])
            }
            try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                let find = try APIJSONCoding.decode(EquipmentDiscoveryPayload.self, from: Data(response.body.readableBytesView))
                #expect(find.liftingXPMultiplier == expected)
            }
            let action = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .keep, expectedSlotItemID: nil,
                                                         expectedEquipmentStateToken: "fixture-empty-equipment")
            try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)/action", method: .post,
                                     headers: [.authorization: Self.writeKey],
                                     body: ByteBuffer(bytes: APIJSONCoding.encode(action))) { response in
                let find = try APIJSONCoding.decode(EquipmentDiscoveryPayload.self, from: Data(response.body.readableBytesView))
                #expect(find.liftingXPMultiplier == expected)
            }
        }
    }
    @Test("Read routes return stored facts without a mutation")
    func reads() async throws {
        let store = Store()
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/equipment-discoveries?workoutID=w1&unseen=true&limit=6", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let page = try APIJSONCoding.decode(EquipmentDiscoveryPage.self, from: Data(response.body.readableBytesView))
                #expect(page.items == [Self.sample])
            }
            try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .ok)
                let find = try APIJSONCoding.decode(EquipmentDiscoveryPayload.self, from: Data(response.body.readableBytesView))
                #expect(find == Self.sample)
            }
        }
        #expect(await store.reads == 2)
        #expect(await store.actions.isEmpty)
        #expect(await store.users == [.owner, .owner])
    }
    @Test("Only app-write authority may perform a discovery action", arguments: [Self.readKey, "notification-only", "wrong"])
    func auth(key: String) async throws {
        let store = Store()
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)/action", method: .post,
                                     headers: [.authorization: key], body: .init(string: "{}")) { response in
                #expect(response.status == .unauthorized)
            }
        }
        #expect(await store.actions.isEmpty)
    }
    @Test("Read authentication and find identity are checked before revealing stored facts")
    func readBoundaries() async throws {
        let store = Store()
        try await app(store).test(.router) { client in
            for uri in ["/equipment-discoveries", "/equipment-discoveries/\(Self.eventID)"] {
                try await client.execute(uri: uri, method: .get,
                                         headers: [.authorization: "wrong"]) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            try await client.execute(uri: "/equipment-discoveries/not-an-event", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .badRequest)
            }
            #expect(await store.reads == 0)
            try await client.execute(uri: "/equipment-discoveries/evt_11111111111111111111111111111111", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .notFound)
            }
        }
        #expect(await store.reads == 1)
        #expect(await store.actions.isEmpty)
    }
    @Test("Malformed list requests never reach storage", arguments: ["limit=0", "limit=101", "limit=oops", "unseen=maybe", "workoutID="])
    func badQuery(query: String) async throws {
        let store = Store()
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/equipment-discoveries?\(query)", method: .get,
                                     headers: [.authorization: Self.readKey]) { response in
                #expect(response.status == .badRequest)
            }
        }
        #expect(await store.reads == 0)
    }
    @Test("Action requires an operation UUID, a choice, and explicit observed slot")
    func action() async throws {
        let store = Store()
        let request = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .keep, expectedSlotItemID: nil,
            expectedEquipmentStateToken: Self.sample.equipmentStateToken)
        let data = try APIJSONCoding.encode(request)
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)/action", method: .post,
                                     headers: [.authorization: Self.writeKey], body: .init(bytes: data)) { response in
                #expect(response.status == .ok)
            }
            for body in ["{}", "{\"operationID\":\"bad\",\"choice\":\"keep\",\"expectedSlotItemID\":null}",
                         "{\"operationID\":\"\(request.operationID)\",\"choice\":\"keep\"}",
                         "{\"operationID\":\"\(request.operationID)\",\"choice\":\"keep\",\"expectedSlotItemID\":null}",
                         "{\"operationID\":\"\(request.operationID)\",\"choice\":\"keep\",\"expectedSlotItemID\":null,\"expectedEquipmentStateToken\":\"\"}"] {
                try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)/action", method: .post,
                                         headers: [.authorization: Self.writeKey], body: .init(string: body)) { response in
                    #expect(response.status == .badRequest)
                }
            }
        }
        #expect(await store.actions == [request])
    }
    @Test("A stale slot is a conflict rather than a successful equip")
    func stale() async throws {
        let store = Store()
        await store.setResult(.staleSlot(Self.sample))
        let request = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .equip, expectedSlotItemID: nil,
            expectedEquipmentStateToken: Self.sample.equipmentStateToken)
        try await app(store).test(.router) { client in
            try await client.execute(uri: "/equipment-discoveries/\(Self.eventID)/action", method: .post,
                headers: [.authorization: Self.writeKey], body: .init(bytes: try APIJSONCoding.encode(request))) { response in
                #expect(response.status == .conflict)
                #expect(String(decoding: response.body.readableBytesView, as: UTF8.self).contains("stale_slot"))
            }
        }
    }
}
