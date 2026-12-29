import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

/// The merchant's stall: what it shows, how its answers are read, and what it
/// says.
@Suite("The merchant's stall")
struct ShopStallTests {
    private static func shop(
        stock: [(String, Int64)] = [], sellable: [(String, Int, Int64)] = [], balance: Int64 = 20_000
    ) -> ShopPayload {
        ShopPayload(
            isOpen: true, day: 1, rotatesAt: Date(timeIntervalSince1970: 172_800),
            stock: stock.map { ShopStockEntryPayload(itemID: $0.0, name: "Server's name", kind: "weapon", buyThousandths: $0.1,
                                                     sellThousandths: $0.1 / 4, staple: false) },
            sellable: sellable.map { ShopSellablePayload(itemID: $0.0, quantity: $0.1, sellThousandths: $0.2) },
            balanceThousandths: balance)
    }

    private static func stall(_ shop: ShopPayload, worldIsOpen: Bool = false, outfitsCount: Bool = true) -> ShopPresentation {
        ShopPresentation(shop: shop, worldIsOpen: worldIsOpen, outfitsCount: outfitsCount)
    }

    // MARK: What it shows

    @Test("Food and draughts stay off the stall until fights open, and an item this app does not know never shows")
    func whatIsForSale() {
        let shop = Self.shop(stock: [("bread", 1_000), ("strength_draught", 1_000), ("iron_maul", 16_000), ("from_a_later_release", 8_000)])
        #expect(Self.stall(shop).goods.map(\.id) == ["iron_maul"])
        #expect(Self.stall(shop, worldIsOpen: true).goods.map(\.id) == ["bread", "strength_draught", "iron_maul"])
    }

    @Test("Each piece says what it is good for today, and the level it asks for")
    func lines() throws {
        let shop = Self.shop(stock: [("iron_maul", 16_000), ("leather_hood", 8_000)])
        let maul = try #require(Self.stall(shop).goods.first), level = try #require(ItemCatalog.item("iron_maul")?.requirement?.level)
        #expect(maul.lines.first == ShopCopy.onlyInFights)
        #expect(maul.lines.last?.contains("level \(level)") == true)
        let adds = try #require(OutfitLadder.live.multiplier(for: "leather_hood"))
        #expect(Self.stall(shop).goods.last?.lines.first == OutfitCopy.piece(adds))
        // A server that does not pay for outfits leaves a hood good for fights alone.
        #expect(Self.stall(shop, outfitsCount: false).goods.last?.lines.first == ShopCopy.onlyInFights)
    }

    @Test("What cannot be paid for is shown and not offered; exactly enough is enough")
    func affording() throws {
        let stock = [("iron_maul", Int64(16_000))]
        let short = Self.stall(Self.shop(stock: stock, balance: 15_750)), enough = Self.stall(Self.shop(stock: stock, balance: 16_000))
        #expect(!short.goods[0].canAfford && short.offer(buying: short.goods[0]) == nil)
        let offer = try #require(enough.offer(buying: enough.goods[0]))
        #expect(offer.title == "Buy the Iron Maul for 16 Kinetics?" && offer.detail == "You will have 0 Kinetics." && offer.action == "Buy")
        #expect(offer.trade.kind == .buy && offer.trade.request.thousandths == 16_000 && offer.trade.request.quantity == 1)
    }

    @Test("Selling is offered one at a time or all at once, never more than can go")
    func selling() throws {
        let stall = Self.stall(Self.shop(sellable: [("bread", 5, 250), ("from_a_later_release", 1, 250)], balance: 1_233_500))
        #expect(stall.spares.map(\.title) == ["Bread × 5"] && stall.spares[0].price(of: 1) == "0.25" && stall.spares[0].price(of: 5) == "1.25")
        let all = try #require(stall.offer(selling: stall.spares[0], quantity: 5)), one = try #require(stall.offer(selling: stall.spares[0], quantity: 1))
        #expect(all.title == "Sell 5 × Bread for 1.25 Kinetics?" && all.detail == "You will have 1,234.75 Kinetics.")
        #expect(one.title == "Sell the Bread for 0.25 Kinetics?" && all.trade.request.transactionID != one.trade.request.transactionID)
        #expect(stall.offer(selling: stall.spares[0], quantity: 6) == nil && stall.offer(selling: stall.spares[0], quantity: 0) == nil)
        #expect(ShopCopy.traded(all.trade) == "Sold 5 × Bread for 1.25 Kinetics.")
    }

    @Test("A worn piece is named with what it reads, a broken one says what its repair costs, and wear shows in the price of a new one")
    func wornGear() throws {
        let stall = Self.stall(ShopPayload(
            isOpen: true, day: 1, rotatesAt: Date(timeIntervalSince1970: 172_800),
            stock: [ShopStockEntryPayload(itemID: "plate_greaves", name: "", kind: "armour", buyThousandths: 48_000, sellThousandths: 8_000,
                                          staple: false, wearThousandths: 16_000)],
            sellable: [ShopSellablePayload(itemID: "iron_maul", quantity: 2, sellThousandths: 1_000, left: 25)],
            broken: [GearConditionPayload(itemID: "leather_hood", left: 0, repairThousandths: 6_000),
                     GearConditionPayload(itemID: "from_a_later_release", left: 0, repairThousandths: 6_000)],
            balanceThousandths: 48_000))
        #expect(stall.goods.first?.price == "48" && stall.goods.first?.lines.last == "16 Kinetics of this is for the wear on your last one")
        #expect(stall.spares.map(\.title) == ["Iron Maul 25 × 2"])
        #expect(stall.offer(selling: stall.spares[0], quantity: 1)?.title == "Sell the Iron Maul 25 for 1 Kinetic?")
        #expect(stall.broken.map(\.title) == ["\(ItemCatalog.name(of: "leather_hood")) 0"])
        #expect(stall.broken.first?.line == "Broken. The merchant won't buy it. The repair costs 6 Kinetics.")
    }

    @Test("A server that says nothing of wear is still read")
    func beforeWear() throws {
        let old = Data(#"{"isOpen":true,"day":1,"rotatesAt":"2026-12-29T00:00:00Z","stock":[],"sellable":[{"itemID":"iron_maul","quantity":1,"sellThousandths":4000}],"balanceThousandths":0}"#.utf8)
        let stall = Self.stall(try APIJSONCoding.decode(ShopPayload.self, from: old))
        #expect(stall.spares.map(\.title) == ["Iron Maul"] && stall.broken.isEmpty)
    }

    @Test("New stock is given on the player's own clock")
    func newStock() throws {
        let midnight = Date(timeIntervalSince1970: 172_800)
        #expect(ShopCopy.newStock(at: midnight, in: .gmt) == "New stock at 00:00")
        #expect(ShopCopy.newStock(at: midnight, in: try #require(TimeZone(secondsFromGMT: 5 * 3_600 + 1_800))) == "New stock at 05:30")
    }

    // MARK: What the server answers

    @Test("Every refusal is read by its code, and anything else leaves the trade unknown")
    func answers() throws {
        func error(_ code: String) -> Data { Data(#"{"error":{"code":"\#(code)","message":"x"}}"#.utf8) }
        let response = ShopTransactionResponse(transactionID: "shop-a", kind: "sell", itemID: "bread", quantity: 1, thousandths: 250,
                                               balanceThousandths: 250, bag: .empty, duplicate: false)
        #expect(ShopReply.read(status: 200, body: try APIJSONCoding.encode(response)) == .success(.traded(response)))
        for (code, refusal) in [("shop_closed", .closed), ("shop_price_changed", .priceChanged), ("not_in_stock", .notInStock),
                                ("insufficient_kinetics", .insufficientKinetics), ("shop_refuses", .notSellable),
                                ("shop_transaction_conflict", .notTaken)] as [(String, ShopReply.Refusal)] {
            #expect(ShopReply.read(status: 409, body: error(code)) == .success(.refused(refusal)), "\(code)")
        }
        let broken = Data(#"{"error":{"code":"shop_refuses","message":"x","reason":"broken"}}"#.utf8)
        #expect(ShopReply.read(status: 409, body: broken) == .success(.refused(.broken)))
        #expect(ShopReply.read(status: 400, body: error("shop_request_invalid")) == .success(.refused(.notTaken)))
        #expect(ShopReply.read(status: 409, body: error("something_new")) == .failure(.otherConflict))
        #expect(ShopReply.read(status: 400, body: Data()) == .failure(.server(status: 400)))
        #expect(ShopReply.read(status: 401, body: Data()) == .failure(.unauthorised))
        #expect(ShopReply.read(status: 503, body: Data()) == .failure(.server(status: 503)))
        #expect(ShopReply.read(status: 200, body: Data("{}".utf8)) == .failure(.malformed))
    }

    // MARK: One trade at a time

    private final class MemoryTrades: ShopPendingTradeStore {
        var trade: ShopTrade?
        var fails = false
        func pendingTrade() throws -> ShopTrade? { trade }
        func save(_ trade: ShopTrade?) throws {
            if fails { throw Lost() }
            self.trade = trade
        }
    }

    private struct Lost: Error {}

    private static let trade = ShopTrade(kind: .sell, itemID: "bread", quantity: 2, thousandths: 500)

    private static func answer(to trade: ShopTrade, id: String? = nil, quantity: Int? = nil) -> ShopReply {
        .traded(ShopTransactionResponse(
            transactionID: id ?? trade.request.transactionID, kind: trade.kind.rawValue, itemID: trade.request.itemID,
            quantity: quantity ?? trade.request.quantity,
            thousandths: trade.kind == .sell ? trade.request.thousandths : -trade.request.thousandths,
            balanceThousandths: 0, bag: .empty, duplicate: false))
    }

    @Test("A trade is saved before it is sent, and forgotten once it is answered or refused by name")
    func savedThenCleared() async throws {
        for reply in [Self.answer(to: Self.trade)] + ShopReply.Refusal.allCases.map(ShopReply.refused) {
            let trades = MemoryTrades()
            _ = await ShopTrader.send(Self.trade, store: trades) { sent in
                #expect(trades.trade == Self.trade && sent == Self.trade)
                return reply
            }
            #expect(trades.trade == nil, "\(reply)")
        }
    }

    @Test("A lost answer keeps the trade, which blocks any other until the same one is tried again")
    func lostAnswer() async throws {
        let trades = MemoryTrades()
        guard case .unanswered = await ShopTrader.send(Self.trade, store: trades, send: { _ in throw Lost() }) else {
            Issue.record("expected no answer"); return
        }
        #expect(trades.trade == Self.trade)
        let other = ShopTrade(kind: .buy, itemID: "iron_maul", quantity: 1, thousandths: 16_000)
        guard case .blocked = await ShopTrader.send(other, store: trades, send: { _ in Issue.record("must not be sent"); throw Lost() }) else {
            Issue.record("expected the first trade to block it"); return
        }
        #expect(trades.trade == Self.trade)
        guard case .traded = await ShopTrader.send(Self.trade, store: trades, send: { Self.answer(to: $0) }) else {
            Issue.record("expected the answer"); return
        }
        #expect(trades.trade == nil)
    }

    @Test("Somebody else's answer changes nothing", arguments: [ShopStallTests.answer(to: trade, id: "shop-other"), answer(to: trade, quantity: 1),
        answer(to: ShopTrade(kind: .buy, itemID: "bread", quantity: 2, thousandths: 500))])
    func anothersAnswer(reply: ShopReply) async {
        let trades = MemoryTrades()
        guard case .unanswered = await ShopTrader.send(Self.trade, store: trades, send: { _ in reply }) else {
            Issue.record("expected it not to count"); return
        }
        #expect(trades.trade == Self.trade)
    }

    @Test("A trade that cannot be saved is never sent")
    func notSaved() async {
        let trades = MemoryTrades()
        trades.fails = true
        guard case .notSaved = await ShopTrader.send(Self.trade, store: trades, send: { _ in Issue.record("must not be sent"); throw Lost() }) else {
            Issue.record("expected it to be held back"); return
        }
    }

    @Test("A trade's id is one the server takes")
    func ids() {
        let id = Self.trade.request.transactionID
        #expect(id.range(of: ShopConstants.transactionIDPattern, options: .regularExpression) == id.startIndex..<id.endIndex)
    }

    // MARK: Words

    @Test("Every word on the stall is registered and passes the copy rules")
    func registeredCopyPassesPolicy() {
        ShopCopy.registerDisplayStrings()
        let words = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "shop" }.map(\.text)
        #expect(words.contains(ShopCopy.title) && words.contains(ShopCopy.onlyInFights) && words.contains("You will have 1,234.75 Kinetics."))
        for text in words {
            #expect(DisplayCopyPolicy.violations(in: text, context: "shop").isEmpty, "\(text)")
            #expect(DeveloperWords.found(in: text).isEmpty, "\(text)")
        }
    }
}
