import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadPersistence
import Testing

@testable import IronroadCore
@testable import IronroadServer

/// How the phone learns that the shop is open, and what keeps it from opening
/// by accident.
@Suite("The way into the shop")
struct ShopDoorRouteTests {
    private static let readKey = "door-read-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "door-write-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }

    /// `shopOpen` nil builds a server from before the shop.
    private func application(database: IronroadDatabase, shopOpen: Bool?) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer fixture"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        return Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
            bag: SQLiteFightStore(database: database, equipment: SQLiteEquipmentStore(database: database)),
            mixing: SQLiteItemMixStore(database: database), mixingEnabled: true,
            drinking: SQLiteItemDrinkStore(database: database), outfits: .live,
            shop: shopOpen.map { SQLiteShopStore(database: database, isOpen: $0) }))
    }

    private func seed(_ database: IronroadDatabase) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO bag_item (user_id, item_id, quantity, updated_at) VALUES
                ('owner', 'creatine_salts', 1, 0), ('owner', 'whey_shake', 1, 0), ('owner', 'creatine_shake', 1, 0), ('owner', 'rusted_dirk', 1, 0)
                """)
        }
    }

    /// Every bag the phone keeps: a read, a wear, a mix and a drink.
    private func bags(shopOpen: Bool?) async throws -> [String] {
        let database = try IronroadDatabase.inMemory()
        try await seed(database)
        return try await application(database: database, shopOpen: shopOpen).test(.router) { client in
            func send(_ method: HTTPRequest.Method, _ uri: String, _ body: some Encodable = String?.none) async throws -> String {
                try await client.execute(uri: uri, method: method, headers: [.authorization: method == .get ? Self.readKey : Self.writeKey],
                                         body: ByteBuffer(bytes: APIJSONCoding.encode(body))) { response in
                    #expect(response.status == .ok, "\(uri)")
                    return String(buffer: response.body)
                }
            }
            return [
                try await send(.get, "/bag"),
                try await send(.put, "/bag/worn/weapon", WornSlotUpdateRequest(itemID: "rusted_dirk")),
                try await send(.post, "/bag/mix", ItemMixRequest(requestID: "11111111-1111-4111-8111-111111111111",
                                                                  firstItemID: "creatine_salts", secondItemID: "whey_shake")),
                try await send(.post, "/bag/drink", ItemDrinkRequest(requestID: "22222222-2222-4222-8222-222222222222",
                                                                      itemID: "creatine_shake"))
            ]
        }
    }

    @Test("Open, every bag says so. Shut, or on a server without a shop, no bag mentions it")
    func everyBag() async throws {
        for bag in try await bags(shopOpen: true) { #expect(bag.contains(#""shopOpen":true"#), "\(bag)") }
        let shut = try await bags(shopOpen: false), older = try await bags(shopOpen: nil)
        #expect(shut == older)
        #expect(!shut.contains { $0.contains("shopOpen") })
    }

    @Test("The live server's settings cannot open the shop while the list of gear a player can come by leaves its gear out",
          .enabled(if: FileManager.default.fileExists(atPath: fly.path), "The Dockerfile's test stage has no Fly file"))
    func cannotOpenByAccident() throws {
        let settings = try String(contentsOf: Self.fly, encoding: .utf8)
        let opens = settings.range(of: #"(?mi)^\s*IRONROAD_SHOP_OPEN\s*=\s*"(?!false"|0")"#, options: .regularExpression) != nil
        let missing = ShopStock.gear.map(\.id).filter { !NextWearable.obtainable.contains($0) }
        #expect(!opens || missing.isEmpty, """
            IRONROAD_SHOP_OPEN is on, but NextWearable.obtainable leaves out gear the shop sells, so the Watch's \
            "Next to wear" would never name it: \(missing.map(\.rawValue).joined(separator: ", "))
            """)
    }

    private static let fly = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("game/deploy/fly.toml")
}
