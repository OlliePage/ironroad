import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// The stall on the phone: one trade at a time, kept for its own account, and
/// never sent again unasked. The rules themselves are in `ShopStallTests`.
@MainActor
@Suite("The merchant's stall on the phone", .timeLimit(.minutes(1)))
struct PhoneShopStoreTests {
    private actor Merchant {
        private(set) var trades: [ShopTrade] = []
        private var answersAreLost: Bool
        private var continuation: CheckedContinuation<Void, Never>?
        private(set) var isHolding = false
        private let holds: Bool

        init(answersAreLost: Bool = false, holds: Bool = false) {
            self.answersAreLost = answersAreLost
            self.holds = holds
        }

        func answer(_ trade: ShopTrade) async throws -> ShopReply {
            trades.append(trade)
            if holds {
                isHolding = true
                await withCheckedContinuation { continuation = $0 }
            }
            if answersAreLost { throw SkillsAPIError.transport }
            return .traded(ShopTransactionResponse(
                transactionID: trade.request.transactionID, kind: trade.kind.rawValue, itemID: trade.request.itemID,
                quantity: trade.request.quantity, thousandths: trade.request.thousandths, balanceThousandths: 750,
                bag: .empty, duplicate: trades.count > 1))
        }

        func hearAgain() { answersAreLost = false }
        func letGo() { continuation?.resume(); continuation = nil }
    }

    private static let trade = ShopTrade(kind: .sell, itemID: "bread", quantity: 3, thousandths: 750)
    private static let shop = ShopPayload(
        isOpen: true, day: 1, rotatesAt: .distantFuture, stock: [],
        sellable: [ShopSellablePayload(itemID: "bread", quantity: 3, sellThousandths: 250)], balanceThousandths: 0)

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Shop-" + UUID().uuidString, isDirectory: true)

    private func connected() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://shop.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        return settings
    }

    private func makeStore(_ settings: ConnectionSettings, _ merchant: Merchant) -> PhoneShopStore {
        let shop = Self.shop
        return PhoneShopStore(settings: settings, directory: folder, fetchShop: { _, _ in shop },
                              sendTrade: { _, _, _, trade in try await merchant.answer(trade) })
    }

    @Test("A trade with no answer is still there after a restart, waits to be asked about, and goes out under the same id")
    func restart() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = connected(), merchant = Merchant(answersAreLost: true)
        let first = makeStore(settings, merchant)
        await first.trade(Self.trade)
        #expect(first.pending == Self.trade && first.notice == nil && first.shop == Self.shop)

        await merchant.hearAgain()
        let reopened = makeStore(settings, merchant)
        await reopened.refresh()
        #expect(reopened.pending == Self.trade)
        #expect(await merchant.trades.count == 1, "nothing goes out unasked")
        await reopened.trade(ShopTrade(kind: .sell, itemID: "bread", quantity: 1, thousandths: 250))
        #expect(await merchant.trades.count == 1)
        #expect(reopened.notice == ShopCopy.blocked)

        await reopened.trade(try #require(reopened.pending))
        #expect(await merchant.trades == [Self.trade, Self.trade])
        #expect(reopened.pending == nil && reopened.notice == ShopCopy.traded(Self.trade))
        #expect(makeStore(settings, merchant).pending == nil)
    }

    @Test("An answer that comes after the account has changed says nothing to the new one, and settles the old one's trade")
    func anotherAccount() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = connected(), merchant = Merchant(holds: true), store = makeStore(settings, merchant)
        await store.refresh()
        let trading = Task { await store.trade(Self.trade) }
        while !(await merchant.isHolding) { await Task.yield() }
        settings.readKey = "account-b"
        #expect(store.shop == nil && store.pending == nil)
        #expect(makeStore(settings, merchant).pending == nil, "it is not the new account's trade")
        await merchant.letGo()
        await trading.value
        #expect(store.shop == nil && store.notice == nil && store.pending == nil && !store.isTrading)
        settings.readKey = "account-a"
        #expect(makeStore(settings, merchant).pending == nil)
    }

    @Test("Without a full setup code nothing is saved or sent")
    func readOnly() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = connected(), merchant = Merchant()
        settings.appWriteKey = ""
        let store = makeStore(settings, merchant)
        await store.trade(Self.trade)
        #expect(await merchant.trades.isEmpty)
        #expect(store.notice == ShopCopy.needsFullAccess && store.pending == nil)
    }

    @Test("The saved trade names neither the server nor a key, answers to one account, and a damaged file is no trade")
    func savedTrade() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = ShopTradeFile(scope: "https://shop.example.test#account-a", directory: folder)
        try file.save(Self.trade)
        #expect(try file.pendingTrade() == Self.trade)
        #expect(try ShopTradeFile(scope: "https://shop.example.test#account-b", directory: folder).pendingTrade() == nil)
        let saved = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let text = try String(contentsOf: saved, encoding: .utf8)
        #expect(!text.contains("example") && !text.contains("account-a") && !saved.lastPathComponent.contains("account"))
        try Data("{".utf8).write(to: saved)
        #expect(try file.pendingTrade() == nil)
        try file.save(nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test("The pouch is in the bag while the stall can be reached, even with nothing in it")
    func pouch() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = connected()
        func ids(reachable: Bool) -> [String] {
            InventoryBag(viewModel: PhoneEquipmentViewModel(settings: settings), skills: SkillGridViewModel(settings: settings),
                         settings: settings, lampSpends: PhoneLampSpendBook(settings: settings),
                         clueScrolls: PhoneClueScrollStore(settings: settings), place: KitPlace(),
                         stall: InventoryStall(store: makeStore(settings, Merchant()), isReachable: reachable, worldIsOpen: false)).availableIDs
        }
        #expect(ids(reachable: true) == [InventoryArrangement.currencyID])
        #expect(ids(reachable: false).isEmpty)
    }
}
