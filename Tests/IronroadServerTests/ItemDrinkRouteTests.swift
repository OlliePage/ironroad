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
            mixing: SQLiteItemMixStore(database: database), mixingEnabled: enabled, mixingWorkoutItemIDs: provenance,
            drinking: drinking ? SQLiteItemDrinkStore(database: database) : nil))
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
