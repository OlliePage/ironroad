import Foundation
import Hummingbird
import HummingbirdTesting
import IronroadCore
import IronroadPersistence
import Testing

@testable import IronroadServer

@Suite("Shop route")
struct ShopRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let writeKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 1_788_590_400)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    private actor RecordingShopStore: ShopStore {
        private(set) var stockCalls: [UserID] = []
        private(set) var sellCalls: [(request: ShopTransactionRequest, user: UserID)] = []
        private(set) var buyCalls: [(request: ShopTransactionRequest, user: UserID)] = []
        var stockResult = ShopPayload(
            day: 3, rotatesAt: Date(timeIntervalSince1970: 4 * 86_400), stock: [], coins: 12
        )
        var sellResult: ShopTransactionResult = .recorded(
            ShopTransactionResponse(kind: "sell", itemID: "bread", quantity: 1, coins: 2, bag: .empty, duplicate: false)
        )
        var buyResult: ShopTransactionResult = .recorded(
            ShopTransactionResponse(kind: "buy", itemID: "bread", quantity: 1, coins: -8, bag: .empty, duplicate: false)
        )

        func setStockResult(_ value: ShopPayload) { stockResult = value }
        func setSellResult(_ value: ShopTransactionResult) { sellResult = value }
        func setBuyResult(_ value: ShopTransactionResult) { buyResult = value }

        func stock(at date: Date, for user: UserID) async throws -> ShopPayload {
            stockCalls.append(user)
            return stockResult
        }

        func sell(
            _ request: ShopTransactionRequest, at date: Date, for user: UserID
        ) async throws -> ShopTransactionResult {
            sellCalls.append((request, user))
            return sellResult
        }

        func buy(
            _ request: ShopTransactionRequest, at date: Date, for user: UserID
        ) async throws -> ShopTransactionResult {
            buyCalls.append((request, user))
            return buyResult
        }
    }

    private func makeApplication(
        shop: (any ShopStore)?,
        appWriteAPIKey: String? = writeKey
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
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            appWriteAPIKey: appWriteAPIKey,
            shop: shop,
            now: { Self.instant }
        ))
    }

    private static func decode<Value: Decodable>(_ buffer: ByteBuffer, as type: Value.Type) throws -> Value {
        try APIJSONCoding.decode(type, from: Data(buffer.readableBytesView))
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
            let reason: String?
        }
        let error: Detail
    }

    private static func body(
        transactionID: String = "shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
        itemID: String = "bread",
        quantity: Int = 1
    ) -> String {
        #"{"transactionID":"\#(transactionID)","itemID":"\#(itemID)","quantity":\#(quantity)}"#
    }

    // MARK: GET /shop

    @Test("A valid read answers 200 with the store's payload")
    func stockReadReturnsPayload() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: ShopPayload.self)
                #expect(payload.day == 3)
                #expect(payload.coins == 12)
            }
        }
        let calls = await store.stockCalls
        #expect(calls == [.owner])
    }

    @Test("The write key answers 401 on GET /shop: it is the wrong scope for a read route")
    func writeKeyIsWrongScopeForRead() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop", method: .get, headers: [.authorization: Self.writeKey]
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("A router built without the shop store answers 503 on GET /shop")
    func routerWithoutStoreServes503OnRead() async throws {
        try await makeApplication(shop: nil).test(.router) { client in
            try await client.execute(
                uri: "/shop", method: .get, headers: [.authorization: Self.readKey]
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }

    // MARK: POST /shop/sell

    @Test("A valid sell answers 200 with the store's response")
    func validSellReturnsResponse() async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.recorded(
            ShopTransactionResponse(kind: "sell", itemID: "bread", quantity: 2, coins: 4, bag: .empty, duplicate: false)
        ))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(quantity: 2))
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: ShopTransactionResponse.self)
                #expect(payload.kind == "sell")
                #expect(payload.coins == 4)
                #expect(payload.duplicate == false)
            }
        }
        let calls = await store.sellCalls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
        #expect(calls.first?.request.itemID == "bread")
        #expect(calls.first?.request.quantity == 2)
    }

    @Test("A duplicate sell answers 200 with duplicate: true")
    func duplicateSellReturnsDuplicateTrue() async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.duplicate(
            ShopTransactionResponse(kind: "sell", itemID: "bread", quantity: 1, coins: 2, bag: .empty, duplicate: true)
        ))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: ShopTransactionResponse.self)
                #expect(payload.duplicate == true)
            }
        }
    }

    @Test("A conflicting sell under the same id answers 409 shop_transaction_conflict")
    func conflictingSellAnswers409() async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.conflict)
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_transaction_conflict")
            }
        }
    }

    @Test(
        "Each sell refusal answers 409 shop_refuses with the matching reason",
        arguments: [
            (ShopTransactionRefusal.isCoins, "is_coins"),
            (ShopTransactionRefusal.worn, "worn"),
            (ShopTransactionRefusal.ledgerSide, "ledger_side"),
            (ShopTransactionRefusal.unknownItem, "unknown_item"),
            (ShopTransactionRefusal.insufficientHeld, "insufficient_held"),
            (ShopTransactionRefusal.heldForOpenFight, "held_for_open_fight")
        ]
    )
    func sellRefusalAnswers409ShopRefuses(scenario: (refusal: ShopTransactionRefusal, reason: String)) async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.refused(scenario.refusal))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict, "\(scenario.refusal)")
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_refuses", "\(scenario.refusal)")
                #expect(envelope.error.reason == scenario.reason, "\(scenario.refusal)")
            }
        }
    }

    @Test("A coinsRetired sell refusal answers 409 shop_closed")
    func sellCoinsRetiredAnswers409ShopClosed() async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.refused(.coinsRetired))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_closed")
                #expect(envelope.error.reason == "coins_retired")
            }
        }
    }

    @Test(
        "A buy-only refusal reaching the sell route (unreachable in practice) answers a neutral reason, not unknown_item",
        arguments: [ShopTransactionRefusal.notInStock, .insufficientCoins]
    )
    func sellCrossVerbFallthroughReasonIsNeutral(refusal: ShopTransactionRefusal) async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.refused(refusal))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_refuses")
                #expect(envelope.error.reason == "refused")
            }
        }
    }

    // MARK: POST /shop/buy

    @Test("A valid buy answers 200 with the store's response")
    func validBuyReturnsResponse() async throws {
        let store = RecordingShopStore()
        await store.setBuyResult(.recorded(
            ShopTransactionResponse(kind: "buy", itemID: "bread", quantity: 3, coins: -24, bag: .empty, duplicate: false)
        ))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(quantity: 3))
            ) { response in
                #expect(response.status == .ok)
                let payload = try Self.decode(response.body, as: ShopTransactionResponse.self)
                #expect(payload.kind == "buy")
                #expect(payload.coins == -24)
            }
        }
    }

    @Test("An item not in stock answers 409 not_in_stock")
    func notInStockAnswers409() async throws {
        let store = RecordingShopStore()
        await store.setBuyResult(.refused(.notInStock))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "not_in_stock")
            }
        }
    }

    @Test("Insufficient coins answers 409 insufficient_coins")
    func insufficientCoinsAnswers409() async throws {
        let store = RecordingShopStore()
        await store.setBuyResult(.refused(.insufficientCoins))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "insufficient_coins")
            }
        }
    }

    @Test("An unknown item on buy also answers 409 not_in_stock, never shop_refuses")
    func unknownItemOnBuyAnswersNotInStock() async throws {
        let store = RecordingShopStore()
        await store.setBuyResult(.refused(.unknownItem))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "not_in_stock")
            }
        }
    }

    @Test(
        "A sell-only refusal reaching the buy route (unreachable in practice) answers a neutral reason, not unknown_item",
        arguments: [
            ShopTransactionRefusal.isCoins, .worn, .ledgerSide, .insufficientHeld, .heldForOpenFight
        ]
    )
    func buyCrossVerbFallthroughReasonIsNeutral(refusal: ShopTransactionRefusal) async throws {
        let store = RecordingShopStore()
        await store.setBuyResult(.refused(refusal))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "not_in_stock")
                #expect(envelope.error.reason == "refused")
            }
        }
    }

    // MARK: Malformed requests

    @Test("A transaction id without the shop- prefix answers 400 shop_request_invalid")
    func malformedTransactionIDAnswers400() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(transactionID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_request_invalid")
                #expect(envelope.error.reason == "transactionID")
            }
        }
        let calls = await store.sellCalls
        #expect(calls.isEmpty)
    }

    @Test("A transaction id with a trailing newline answers 400, never a duplicate match")
    func trailingNewlineTransactionIDAnswers400() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(
                    transactionID: "shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2\\n"
                ))
            ) { response in
                #expect(response.status == .badRequest)
            }
        }
    }

    @Test("A malformed body (missing key) answers 400 shop_request_invalid")
    func missingKeyAnswers400() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"transactionID":"shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2","itemID":"bread"}"#)
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_request_invalid")
            }
        }
    }

    @Test("A body over the byte cap answers 413")
    func oversizeBodyAnswers413() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(data: Data(repeating: 0x20, count: ShopConstants.maximumBodyBytes + 1))
            ) { response in
                #expect(response.status == .contentTooLarge)
            }
        }
        let calls = await store.sellCalls
        #expect(calls.isEmpty)
    }

    // MARK: Extreme quantities (the real store, not the fake)
    //
    // `RecordingShopStore` never ran the arithmetic the overflow bug lived
    // in, so these two wire the production `SQLiteShopStore` into the router
    // over an in-memory database: before that fix, `quantity:
    // 9223372036854775807` reached `buyPrice × quantity` (or `sellPrice ×
    // quantity`) and Swift's `*` trapped, killing the whole test process
    // rather than merely failing an assertion. Coins are retired (Ollie, 24
    // Sep 2026): `SQLiteShopStore.sell`/`.buy` now refuse before either
    // multiplication — before any of the old per-request validation —
    // could ever run, so the extreme quantity can no longer reach it either
    // way; these two are kept as a standing proof of that, not because the
    // original overflow could still occur.

    @Test("A buy with quantity Int.max still cannot reach the arithmetic: the shop is closed")
    func extremeBuyQuantityAnswers409ShopClosed() async throws {
        let database = try IronroadDatabase.inMemory()
        let shop = SQLiteShopStore(database: database)
        try await makeApplication(shop: shop).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(quantity: Int.max))
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_closed")
                #expect(envelope.error.reason == "coins_retired")
            }
        }
    }

    @Test("A sell with quantity Int.max still cannot reach the arithmetic: the shop is closed")
    func extremeSellQuantityAnswers409ShopClosed() async throws {
        let database = try IronroadDatabase.inMemory()
        let shop = SQLiteShopStore(database: database)
        try await makeApplication(shop: shop).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(quantity: Int.max))
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_closed")
                #expect(envelope.error.reason == "coins_retired")
            }
        }
    }

    @Test("A real sell request against the production store answers 409 shop_closed end to end")
    func realStoreSellAnswersShopClosed() async throws {
        let database = try IronroadDatabase.inMemory()
        let shop = SQLiteShopStore(database: database)
        try await makeApplication(shop: shop).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_closed")
            }
        }
    }

    // MARK: Authentication and availability

    @Test("The read key answers 401 on a write route: it is the wrong scope")
    func readKeyIsWrongScopeForWrite() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.readKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("No credential answers 401")
    func noCredentialAnswers401() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .unauthorized)
            }
        }
    }

    @Test("An unconfigured write key answers 503 before authentication, never 401")
    func unconfiguredWriteKeyIs503() async throws {
        let store = RecordingShopStore()
        try await makeApplication(shop: store, appWriteAPIKey: nil).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
        let calls = await store.sellCalls
        #expect(calls.isEmpty)
    }

    @Test("A router built without the shop store answers 503 on sell and buy")
    func routerWithoutStoreServes503OnWrite() async throws {
        try await makeApplication(shop: nil).test(.router) { client in
            try await client.execute(
                uri: "/shop/sell", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .serviceUnavailable)
            }
        }
    }
}
