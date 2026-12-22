import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing
@testable import IronroadServer

@Suite("Drinking route boundaries")
struct ItemDrinkRouteTests {
    private static let readKey = "drink-read-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "drink-write-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "drink-push-5f9c61a3e28d47b6a05e2c7d91f84b31"
    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }

    private func application(database: IronroadDatabase, enabled: Bool = true, provenance: Set<ItemID> = ItemRecipeBook.workoutIngredientIDs,
                             drinking: Bool = true) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer fixture"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey, notificationWriteAPIKey: Self.notificationKey,
            bag: SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database)),
            mixing: SQLiteItemMixStore(database: database), mixingEnabled: enabled, mixingWorkoutItemIDs: provenance,
            drinking: drinking ? SQLiteItemDrinkStore(database: database) : nil, lamps: SQLiteLampStore(database: database)))
    }

    private func seed(_ database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO bag_item (user_id,item_id,quantity,updated_at) VALUES ('owner','creatine_shake',2,0),('owner','whey_shake',1,0)")
        }
    }

    private func drink(_ client: some TestClientProtocol, _ item: ItemID = "creatine_shake", id: String = UUID().uuidString,
                       key: String = writeKey) async throws -> TestResponse {
        try await client.execute(uri: "/bag/drink", method: .post, headers: [.authorization: key],
                                 body: ByteBuffer(bytes: APIJSONCoding.encode(ItemDrinkRequest(requestID: id, itemID: item)))) { $0 }
    }

    /// Any other bag route, answered word for word.
    private func send(_ client: some TestClientProtocol, _ method: HTTPRequest.Method, _ uri: String,
                      _ body: some Encodable = String?.none) async throws -> String {
        try await client.execute(uri: uri, method: method, headers: [.authorization: method == .get ? Self.readKey : Self.writeKey],
                                 body: ByteBuffer(bytes: APIJSONCoding.encode(body))) { response in
            #expect(response.status == .ok, "\(uri)")
            return String(buffer: response.body)
        }
    }

    private func bag(_ answer: String) throws -> BagPayload {
        struct Body: Decodable { let bag: BagPayload }
        return try APIJSONCoding.decode(Body.self, from: Data(answer.utf8)).bag
    }

    private func refusal(_ response: TestResponse) throws -> [String] {
        struct Body: Decodable { struct Detail: Decodable { let code, message: String }; let error: Detail }
        let error = try APIJSONCoding.decode(Body.self, from: Data(response.body.readableBytesView)).error
        return [error.code, error.message]
    }

    @Test("Only the app write key can drink; read and notification authority cannot")
    func auth() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await application(database: database).test(.router) { client in
            for key in [Self.readKey, Self.notificationKey, "wrong"] {
                #expect(try await drink(client, key: key).status == .unauthorized)
            }
            let response = try await drink(client)
            #expect(response.status == .ok)
            let reply = try APIJSONCoding.decode(ItemDrinkResponse.self, from: Data(response.body.readableBytesView))
            #expect(reply.bag.mixingAvailable)
            #expect(Set(reply.bag.stacks) == [ItemStack(itemID: "creatine_shake", quantity: 1), ItemStack(itemID: "whey_shake", quantity: 1)])
            #expect(reply.itemID == "creatine_shake" && !reply.duplicate)
        }
    }

    @Test("From the drink on, every bag the app is sent says what waits: the drink's own, a read, a change of kit and a mix")
    func everyBagSaysWhatWaits() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO bag_item (user_id,item_id,quantity,updated_at) VALUES ('owner','whey_lump',1,0),('owner','rusted_dirk',1,0),('owner','lamp_lesser',1,0)")
        }
        try await application(database: database).test(.router) { client in
            #expect(try APIJSONCoding.decode(BagPayload.self, from: Data(try await send(client, .get, "/bag").utf8)).waitingDrinks.isEmpty)

            let id = UUID().uuidString
            for duplicate in [false, true] {
                let response = try await drink(client, id: id)
                let reply = try APIJSONCoding.decode(ItemDrinkResponse.self, from: Data(response.body.readableBytesView))
                #expect(reply.duplicate == duplicate && reply.bag.waitingDrinks == ["creatine_shake"])
            }
            let worn = try await send(client, .put, "/bag/worn/weapon", WornSlotUpdateRequest(itemID: "rusted_dirk"))
            for answer in [try await send(client, .get, "/bag"), worn] {
                #expect(try APIJSONCoding.decode(BagPayload.self, from: Data(answer.utf8)).waitingDrinks == ["creatine_shake"])
            }
            let mixed = try await send(client, .post, "/bag/mix", ItemMixRequest(requestID: UUID().uuidString, firstItemID: "whey_lump", secondItemID: "whey_shake"))
            #expect(try bag(mixed).waitingDrinks == ["creatine_shake"])

            // A lamp's bag never says that mixing is on, so it does not say this either.
            let rubbed = try await send(client, .post, "/bag/lamps/spend", LampSpendRequest(
                requestID: "lamp-11111111-1111-4111-8111-111111111111", itemID: "lamp_lesser", skill: .chest, quantity: 1))
            #expect(!rubbed.contains("waitingDrinks") && !rubbed.contains("mixingAvailable"))
        }
    }

    @Test("Before a drink, and on a switched-off server whatever waits, the bag is sent byte for byte as it was")
    func bagBytesDoNotChange() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        let on = #"{"coins":0,"mixingAvailable":true,"stacks":[{"itemID":"creatine_shake","quantity":2},{"itemID":"whey_shake","quantity":1}],"worn":[]}"#
        try await application(database: database).test(.router) { client in
            let read = try await send(client, .get, "/bag")
            #expect(read == on)
            _ = try await drink(client)
        }
        let off = #"{"coins":0,"stacks":[{"itemID":"whey_shake","quantity":1},{"itemID":"creatine_shake","quantity":1}],"worn":[]}"#
        try await application(database: database, enabled: false).test(.router) { client in
            let answers = [try await send(client, .get, "/bag"),
                           try await send(client, .put, "/bag/worn/weapon", WornSlotUpdateRequest(itemID: nil))]
            #expect(answers == [off, off])
        }
    }

    @Test("The mixing switch holds drinking off too, and a server without the store serves it as unavailable")
    func switchedOff() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        for application in [application(database: database, enabled: false), application(database: database, provenance: ["whey_shake"]),
                            application(database: database, drinking: false)] {
            try await application.test(.router) { client in
                let response = try await drink(client)
                #expect(response.status == .serviceUnavailable)
                #expect(try refusal(response) == ["drinking_unavailable", "Drinking is not available yet."])
            }
        }
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT SUM(quantity) FROM bag_item") } == 3)
    }

    @Test("Each refusal has its own code and says what happened to the item")
    func refusals() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await application(database: database).test(.router) { client in
            let whey = try await drink(client, "whey_shake")
            #expect(whey.status == .badRequest)
            #expect(try refusal(whey) == ["drink_has_no_effect", "Drinking that does nothing, so it stays in your bag."])

            let missing = try await drink(client, "fortified_creatine_shake")
            #expect(missing.status == .conflict)
            #expect(try refusal(missing) == ["drink_not_held", "Your bag does not hold that drink."])

            let id = UUID().uuidString
            #expect(try await drink(client, id: id).status == .ok)
            let second = try await drink(client)
            #expect(second.status == .conflict)
            #expect(try refusal(second) == ["boost_already_waiting", "Your next lifting XP is already 10% higher, so this one stays in your bag."])

            let reused = try await drink(client, "fortified_creatine_shake", id: id)
            #expect(reused.status == .conflict)
            #expect(try refusal(reused) == ["drink_request_conflict", "This drinking request has already been used."])
        }
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT SUM(quantity) FROM bag_item") } == 2)
    }

    @Test("The mutation rejects unknown keys, duplicate keys, malformed ids and oversized bodies")
    func strictBody() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await application(database: database).test(.router) { client in
            let id = UUID().uuidString
            let invalid = [
                #"{"requestID":"bad","itemID":"creatine_shake"}"#,
                "{\"requestID\":\"\(id)\",\"itemID\":\"\"}",
                "{\"requestID\":\"\(id)\"}",
                "{\"requestID\":\"\(id)\",\"itemID\":\"creatine_shake\",\"xp\":5}",
                "{\"requestID\":\"\(id)\",\"itemID\":\"creatine_shake\",\"itemID\":\"whey_shake\"}"]
            for json in invalid {
                try await client.execute(uri: "/bag/drink", method: .post, headers: [.authorization: Self.writeKey], body: ByteBuffer(string: json)) { response in
                    #expect(response.status == .badRequest, "\(json)")
                }
            }
            try await client.execute(uri: "/bag/drink", method: .post, headers: [.authorization: Self.writeKey], body: ByteBuffer(string: String(repeating: "x", count: 8_193))) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
        #expect(try await database.writer.read { try Int.fetchOne($0, sql: "SELECT SUM(quantity) FROM bag_item") } == 3)
    }
}
