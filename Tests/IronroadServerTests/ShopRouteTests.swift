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
        nonisolated let isOpen = true
        private(set) var stockCalls: [UserID] = []
        private(set) var sellCalls: [(request: ShopTransactionRequest, user: UserID)] = []
        private(set) var buyCalls: [(request: ShopTransactionRequest, user: UserID)] = []
        var stockResult = ShopPayload(
            isOpen: true, day: 3, rotatesAt: Date(timeIntervalSince1970: 4 * 86_400), stock: [],
            sellable: [ShopSellablePayload(itemID: "bread", quantity: 4, sellThousandths: 250)], balanceThousandths: 12_250
        )
        var sellResult: ShopTransactionResult = .recorded(
            ShopTransactionResponse(transactionID: "shop-a", kind: "sell", itemID: "bread", quantity: 1, thousandths: 250, balanceThousandths: 5_000, bag: .empty, duplicate: false)
        )
        var buyResult: ShopTransactionResult = .recorded(
            ShopTransactionResponse(transactionID: "shop-a", kind: "buy", itemID: "bread", quantity: 1, thousandths: -1_000, balanceThousandths: 5_000, bag: .empty, duplicate: false)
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
        #"{"transactionID":"\#(transactionID)","itemID":"\#(itemID)","quantity":\#(quantity),"thousandths":250}"#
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
                #expect(payload.balanceThousandths == 12_250 && payload.isOpen)
                #expect(payload.sellable == [ShopSellablePayload(itemID: "bread", quantity: 4, sellThousandths: 250)])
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
            ShopTransactionResponse(transactionID: "shop-a", kind: "sell", itemID: "bread", quantity: 2, thousandths: 500, balanceThousandths: 5_000, bag: .empty, duplicate: false)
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
                #expect(payload.thousandths == 500 && payload.balanceThousandths == 5_000)
                #expect(payload.duplicate == false)
            }
        }
        let calls = await store.sellCalls
        #expect(calls.count == 1)
        #expect(calls.first?.user == .owner)
        #expect(calls.first?.request.itemID == "bread")
        #expect(calls.first?.request.quantity == 2 && calls.first?.request.thousandths == 250)
    }

    @Test("A duplicate sell answers 200 with duplicate: true")
    func duplicateSellReturnsDuplicateTrue() async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.duplicate(
            ShopTransactionResponse(transactionID: "shop-a", kind: "sell", itemID: "bread", quantity: 1, thousandths: 250, balanceThousandths: 5_000, bag: .empty, duplicate: true)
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
            (ShopTransactionRefusal.unpriced, "no_price"),
            (ShopTransactionRefusal.worn, "worn"),
            (ShopTransactionRefusal.lastOne, "last_one"),
            (ShopTransactionRefusal.keepsake, "keepsake"),
            (ShopTransactionRefusal.ledgerSide, "ledger_side"),
            (ShopTransactionRefusal.unknownItem, "unknown_item"),
            (ShopTransactionRefusal.insufficientHeld, "insufficient_held"),
            (ShopTransactionRefusal.heldForOpenFight, "held_for_open_fight"),
            (ShopTransactionRefusal.broken(repairThousandths: 16_000), "broken")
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
                if scenario.reason == "broken" { #expect(envelope.error.message == "It is broken. The repair costs 16 Kinetics.") }
            }
        }
    }

    @Test("A shut shop and a changed price each answer by name, for either trade",
          arguments: [(ShopTransactionRefusal.closed, "shop_closed"), (.priceChanged, "shop_price_changed")])
    func namedForEitherTrade(refusal: ShopTransactionRefusal, code: String) async throws {
        let store = RecordingShopStore()
        await store.setSellResult(.refused(refusal))
        await store.setBuyResult(.refused(refusal))
        try await makeApplication(shop: store).test(.router) { client in
            for uri in ["/shop/sell", "/shop/buy"] {
                try await client.execute(
                    uri: uri, method: .post,
                    headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                    body: ByteBuffer(string: Self.body())
                ) { response in
                    #expect(response.status == .conflict)
                    let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                    #expect(envelope.error.code == code)
                }
            }
        }
    }

    @Test(
        "A buy-only refusal reaching the sell route (unreachable in practice) answers a neutral reason, not unknown_item",
        arguments: [ShopTransactionRefusal.notInStock, .insufficientKinetics]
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
            ShopTransactionResponse(transactionID: "shop-a", kind: "buy", itemID: "bread", quantity: 3, thousandths: -3_000, balanceThousandths: 5_000, bag: .empty, duplicate: false)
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
                #expect(payload.thousandths == -3_000)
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

    @Test("Too few Kinetics answers 409 insufficient_kinetics")
    func insufficientKineticsAnswers409() async throws {
        let store = RecordingShopStore()
        await store.setBuyResult(.refused(.insufficientKinetics))
        try await makeApplication(shop: store).test(.router) { client in
            try await client.execute(
                uri: "/shop/buy", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body())
            ) { response in
                #expect(response.status == .conflict)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "insufficient_kinetics")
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
            ShopTransactionRefusal.unpriced, .worn, .lastOne, .ledgerSide, .keepsake, .insufficientHeld, .heldForOpenFight,
            .broken(repairThousandths: 16_000)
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

    // MARK: The real store, not the fake

    /// `quantity: 9223372036854775807` once reached a price and Swift's `*`
    /// trapped, taking the server down with it.
    @Test("A trade of Int.max items is a bad request, whichever way it goes", arguments: ["sell", "buy"])
    func extremeQuantity(trade: String) async throws {
        let shop = SQLiteShopStore(database: try IronroadDatabase.inMemory(), isOpen: true)
        try await makeApplication(shop: shop).test(.router) { client in
            try await client.execute(
                uri: "/shop/\(trade)", method: .post,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: Self.body(quantity: Int.max))
            ) { response in
                #expect(response.status == .badRequest)
                let envelope = try Self.decode(response.body, as: ErrorEnvelope.self)
                #expect(envelope.error.code == "shop_request_invalid" && envelope.error.reason == "quantity")
            }
        }
    }

    @Test("A server that has not been told to open its shop refuses both trades", arguments: ["sell", "buy"])
    func shutUnlessToldToOpen(trade: String) async throws {
        let shop = SQLiteShopStore(database: try IronroadDatabase.inMemory())
        try await makeApplication(shop: shop).test(.router) { client in
            try await client.execute(
                uri: "/shop/\(trade)", method: .post,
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
