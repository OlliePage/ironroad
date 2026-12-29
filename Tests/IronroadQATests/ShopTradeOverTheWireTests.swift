import Foundation
import GRDB
import Hummingbird
import HummingbirdTesting
import IronroadAppOrchestration
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

/// The phone's half of a trade against the real server: what is sent is taken,
/// each refusal is understood, and a trade whose answer is lost pays once.
@Suite("A trade, from the phone to the server and back")
struct ShopTradeOverTheWireTests {
    private static let readKey = "trade-read-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "trade-write-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let now = Date(timeIntervalSince1970: 1_788_270_000)
    private struct NoProcessor: WorkoutProcessor { func process(workoutID: String) async throws {} }
    private struct Lost: Error {}

    /// What the phone keeps on disk, as bytes, so that it survives a restart.
    private final class SavedTrade: ShopPendingTradeStore {
        var bytes: Data?
        func pendingTrade() throws -> ShopTrade? { try bytes.map { try JSONDecoder().decode(ShopTrade.self, from: $0) } }
        func save(_ trade: ShopTrade?) throws { bytes = try trade.map { try JSONEncoder().encode($0) } }
    }

    private func post(_ trade: ShopTrade, to database: IronroadDatabase, shopOpen: Bool = true, at date: Date = now) async throws -> ShopReply {
        let ingest = WebhookIngestService(authenticator: WebhookAuthenticator(expectedHeader: "Bearer fixture"),
            ledger: InMemoryIngestLedger(), processor: NoProcessor(), archive: InMemoryRawBodyArchive(), runner: ImmediateBackgroundRunner())
        let application = Application(router: WebhookRouter.build(ingest: ingest, webhookPath: "/webhooks/hevy", xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey, appWriteAPIKey: Self.writeKey,
            shop: SQLiteShopStore(database: database, isOpen: shopOpen), now: { date }))
        let response = try await application.test(.router) { client in
            try await client.execute(uri: "/shop/\(trade.kind.rawValue)", method: .post, headers: [.authorization: Self.writeKey],
                                     body: ByteBuffer(bytes: APIJSONCoding.encode(trade.request))) { $0 }
        }
        return try ShopReply.read(status: Int(response.status.code), body: Data(response.body.readableBytesView)).get()
    }

    private func database(bread: Int) async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, updated_at) VALUES ('owner', 'bread', ?, 0)", arguments: [bread])
        }
        return database
    }

    private func held(_ database: IronroadDatabase) async throws -> [Int64] {
        try await database.writer.read { db in
            [try Int64.fetchOne(db, sql: "SELECT quantity FROM bag_item WHERE item_id = 'bread'") ?? 0,
             try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(thousandths), 0) FROM kinetics_ledger") ?? 0]
        }
    }

    /// The retry comes at once, the next day, or once the shop has shut.
    @Test("A lost answer is paid once, whenever the player tries again",
          arguments: [(0, true), (86_400, true), (0, false), (86_400 * 40, false)] as [(Double, Bool)])
    func lostAnswer(wait: Double, shopOpen: Bool) async throws {
        let database = try await database(bread: 5), saved = SavedTrade()
        let trade = ShopTrade(kind: .sell, itemID: "bread", quantity: 3, thousandths: 750)
        guard case .unanswered = await ShopTrader.send(trade, store: saved, send: { trade in
            _ = try await post(trade, to: database)
            throw Lost()
        }) else { Issue.record("expected no answer"); return }
        #expect(try await held(database) == [2, 750])

        // The app has been closed and opened: only the saved bytes are left.
        let reopened = SavedTrade()
        reopened.bytes = saved.bytes
        let waiting = try #require(try reopened.pendingTrade())
        #expect(waiting == trade)
        guard case .traded(let answer) = await ShopTrader.send(waiting, store: reopened, send: { trade in
            try await post(trade, to: database, shopOpen: shopOpen, at: Self.now.addingTimeInterval(wait))
        }) else { Issue.record("expected the first answer"); return }
        #expect(answer.duplicate && answer.thousandths == 750 && answer.balanceThousandths == 750)
        #expect(try await held(database) == [2, 750])
        #expect(reopened.bytes == nil)
    }

    @Test("The phone understands each refusal the server gives, and lets go of the trade")
    func refusals() async throws {
        let database = try await database(bread: 5)
        try await database.writer.write { db in
            try db.execute(sql: "INSERT INTO bag_item (user_id, item_id, quantity, updated_at) VALUES ('owner', 'iron_maul', 1, 0)")
            for fight in 0..<GearWear.lifetime(.fight) {
                try db.execute(sql: """
                    INSERT INTO gear_wear (user_id, item_id, source_kind, source_id, worn_at) VALUES ('owner', 'iron_maul', 'fight', ?, 0)
                    """, arguments: ["fight-\(fight)"])
            }
        }
        let refused: [(ShopTrade, Bool, ShopReply.Refusal)] = [
            (ShopTrade(kind: .sell, itemID: "bread", quantity: 1, thousandths: 250), false, .closed),
            (ShopTrade(kind: .sell, itemID: "bread", quantity: 1, thousandths: 251), true, .priceChanged),
            (ShopTrade(kind: .sell, itemID: "bread", quantity: 6, thousandths: 1_500), true, .notSellable),
            (ShopTrade(kind: .sell, itemID: "iron_maul", quantity: 1, thousandths: 4_000), true, .broken),
            (ShopTrade(kind: .sell, itemID: "bread", quantity: 0, thousandths: 0), true, .notTaken),
            (ShopTrade(kind: .buy, itemID: "bread", quantity: 1, thousandths: 1_000), true, .insufficientKinetics),
            (ShopTrade(kind: .buy, itemID: "fellrunners_spear", quantity: 1, thousandths: 8_000), true, .notInStock)
        ]
        for (trade, shopOpen, expected) in refused {
            let saved = SavedTrade()
            guard case .refused(let refusal) = await ShopTrader.send(trade, store: saved, send: {
                try await post($0, to: database, shopOpen: shopOpen)
            }) else { Issue.record("expected \(expected)"); continue }
            #expect(refusal == expected && saved.bytes == nil, "\(expected)")
        }
        #expect(try await held(database) == [5, 0])
    }
}
