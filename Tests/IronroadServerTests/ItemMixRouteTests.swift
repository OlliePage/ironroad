import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing
@testable import IronroadServer

@Suite("Mixing route boundaries")
struct ItemMixRouteTests {
    private static let readKey = "mix-read-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "mix-write-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let notificationKey = "mix-push-5f9c61a3e28d47b6a05e2c7d91f84b31"
    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
    private func application(database: IronroadDatabase, enabled: Bool = true, provenance: Set<ItemID> = ["whey_shake", "whey_lump", "creatine_salts"]) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer fixture"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey, notificationWriteAPIKey: Self.notificationKey,
            bag: SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database)),
            mixing: SQLiteItemMixStore(database: database), mixingEnabled: enabled, mixingWorkoutItemIDs: provenance, outfits: .live))
    }
    private func seed(_ database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO bag_item (user_id,item_id,quantity,updated_at) VALUES ('owner','creatine_salts',2,0),('owner','whey_shake',2,0)")
        }
    }
    private func body() throws -> ByteBuffer {
        ByteBuffer(bytes: try APIJSONCoding.encode(ItemMixRequest(requestID: UUID().uuidString, firstItemID: "creatine_salts", secondItemID: "whey_shake")))
    }
    @Test("Only the app write key can mix; read and notification authority cannot")
    func auth() async throws {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        try await application(database: database).test(.router) { client in
            for key in [Self.readKey, Self.notificationKey, "wrong"] {
                try await client.execute(uri: "/bag/mix", method: .post, headers: [.authorization: key], body: body()) { response in
                    #expect(response.status == .unauthorized)
                }
            }
            try await client.execute(uri: "/bag/mix", method: .post, headers: [.authorization: Self.writeKey], body: body()) { response in
                #expect(response.status == .ok)
                let reply = try APIJSONCoding.decode(ItemMixResponse.self, from: Data(response.body.readableBytesView))
                #expect(reply.bag.mixingAvailable)
                #expect(reply.bag.liftingXPMultiplier == 1, "the app keeps this bag, so it must still say outfits count")
                #expect(reply.output?.itemID == "creatine_shake")
            }
        }
    }
    @Test("A flag alone cannot enable mixing without concrete workout ingredient provenance")
    func capabilityGates() async throws {
        let database = try IronroadDatabase.inMemory()
        for (enabled, provenance) in [(false, Set<ItemID>(["whey_shake", "whey_lump", "creatine_salts"])), (true, ItemRecipeBook.workoutIngredientIDs)] {
            try await application(database: database, enabled: enabled, provenance: provenance).test(.router) { client in
                try await client.execute(uri: "/bag", method: .get, headers: [.authorization: Self.readKey]) { response in
                    let bag = try APIJSONCoding.decode(BagPayload.self, from: Data(response.body.readableBytesView))
                    #expect(!bag.mixingAvailable)
                }
                try await client.execute(uri: "/bag/mix", method: .post, headers: [.authorization: Self.writeKey], body: body()) { response in
                    #expect(response.status == .serviceUnavailable)
                }
            }
        }
    }
    @Test("The mutation rejects unknown keys, duplicate keys, malformed ids and oversized bodies")
    func strictBody() async throws {
        let database = try IronroadDatabase.inMemory()
        try await application(database: database).test(.router) { client in
            let id = UUID().uuidString
            let invalid = [
                #"{"requestID":"bad","firstItemID":"creatine_salts","secondItemID":"whey_shake"}"#,
                "{\"requestID\":\"\(id)\",\"firstItemID\":\"creatine_salts\",\"secondItemID\":\"whey_shake\",\"xp\":5}",
                "{\"requestID\":\"\(id)\",\"firstItemID\":\"creatine_salts\",\"firstItemID\":\"whey_lump\",\"secondItemID\":\"whey_shake\"}"]
            for json in invalid {
                try await client.execute(uri: "/bag/mix", method: .post, headers: [.authorization: Self.writeKey], body: ByteBuffer(string: json)) { response in
                    #expect(response.status == .badRequest)
                }
            }
            try await client.execute(uri: "/bag/mix", method: .post, headers: [.authorization: Self.writeKey], body: ByteBuffer(string: String(repeating: "x", count: 8_193))) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
    }
}
