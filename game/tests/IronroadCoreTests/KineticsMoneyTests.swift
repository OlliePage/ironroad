import Foundation
import Testing

@testable import IronroadCore

/// Prices, the wallet once something has been spent, and what a lost fight
/// takes first now that things are valued in Kinetics.
@Suite("Kinetics as money")
struct KineticsMoneyTests {
    private static let priced = ItemCatalog.all.filter { KineticsPrices.sell($0.id) != nil }

    // MARK: Prices

    @Test("Buying always costs four times what selling pays, and nothing is free")
    func fourTimes() throws {
        #expect(!Self.priced.isEmpty)
        for item in Self.priced {
            let sell = try #require(KineticsPrices.sell(item.id)), buy = try #require(KineticsPrices.buy(item.id))
            #expect(sell > 0 && buy == sell * 4, "\(item.id)")
        }
    }

    @Test("A worn piece sells for the part of its price that is left, and a broken one not at all", arguments: [
        ("plate_greaves", [8_000, 6_000, 4_000, 2_000]), ("iron_maul", [4_000, 3_000, 2_000, 1_000]), ("leather_hood", [2_000, 1_500, 1_000, 500])
    ] as [(ItemID, [Int64])])
    func worn(item: ItemID, prices: [Int64]) throws {
        let quarter = GearWear.lifetime(try #require(GearWear.use(of: item))) / 4
        for (step, price) in prices.enumerated() {
            #expect(try ShopStock.sale(of: item, from: .init(held: 1, uses: step * quarter)).get().thousandths == price)
        }
        let repair = try #require(GearWear.repairThousandths(item, after: 4 * quarter))
        #expect(ShopStock.sale(of: item, from: .init(held: 1, uses: 4 * quarter)) == .failure(.broken(repairThousandths: repair)))
    }

    @Test("The shop is never a cheaper repair than the campfire, for any piece at any wear")
    func neverACheapRepair() throws {
        let gear = Self.priced.filter { GearWear.use(of: $0.id) != nil }
        #expect(gear.count > 40 && Set(gear.map(\.id)).isSuperset(of: OutfitLadder.live.itemIDs.filter { KineticsPrices.sell($0) != nil }))
        for item in gear {
            let whole = try #require(KineticsPrices.sell(item.id)), lifetime = GearWear.lifetime(try #require(GearWear.use(of: item.id)))
            for uses in 0...lifetime {
                let repair = GearWear.repairThousandths(item.id, after: uses) ?? 0, buy = try #require(KineticsPrices.buy(item.id, after: uses))
                // Sold as it is and bought back. Two are held, because the last Barbell never sells.
                if uses < lifetime {
                    let paid = try ShopStock.sale(of: item.id, from: .init(held: 2, uses: uses)).get().thousandths
                    #expect(buy - paid >= repair, "\(item.id) after \(uses)")
                }
                // Another bought beside the worn one, which makes both whole, and one of them sold.
                #expect(buy - whole >= repair, "\(item.id) after \(uses)")
            }
        }
        // At four times its price alone, a worn Plate piece would have been one: 32, less the 2 it sold for.
        #expect(KineticsPrices.buy("plate_greaves", after: 19) == 46_000 && GearWear.repairThousandths("plate_greaves", after: 19) == 38_000)
    }

    @Test("Coins, XP items and one-off diary rewards have no price")
    func unpriced() {
        for item in ItemCatalog.all where item.kind == .coin || item.ledgerSide && item.kind != .weapon {
            #expect(KineticsPrices.sell(item.id) == nil, "\(item.id)")
        }
        for id: ItemID in ["knurled_tabard", "lotus_band", "fellrunners_spear", "wayfarer_shield", "road_amulet", "blackiron_helm"] {
            #expect(KineticsPrices.sell(id) == nil && KineticsPrices.buy(id) == nil, "\(id)")
        }
    }

    @Test("A year of daily stock never offers anything without a price")
    func stockIsPriced() throws {
        for name in ["owner", "second", "third"] {
            let seed = ShopStock.userSeed(try UserID(name))
            for day in Int64(0)..<365 {
                for entry in ShopStock.stock(userSeed: seed, day: day) {
                    #expect(KineticsPrices.sell(entry.itemID) != nil, "\(name), day \(day): \(entry.itemID)")
                }
            }
        }
    }

    @Test("A total too big to hold is refused, not trapped")
    func overflow() {
        #expect(KineticsPrices.total(32_000, quantity: 1_000) == 32_000_000)
        #expect(KineticsPrices.total(32_000, quantity: .max) == nil)
    }

    @Test("Amounts read as decimals, exact to the quarter, and one Kinetic is singular", arguments: [
        (0, "0 Kinetics"), (250, "0.25 Kinetics"), (500, "0.5 Kinetics"), (1_000, "1 Kinetic"), (-1_000, "1 Kinetic"),
        (12_750, "12.75 Kinetics"), (16_000, "16 Kinetics"), (1_234_750, "1,234.75 Kinetics"), (-32_005, "32.005 Kinetics")
    ] as [(Int64, String)])
    func amounts(thousandths: Int64, words: String) {
        #expect(KineticsFormat.named(thousandths) == words)
    }

    // MARK: The wallet

    /// Ten coins forged, with 2,000 XP towards the eleventh.
    private static let banked: Int64 = 42_000_000

    @Test("Spending comes off the balance and never off the next coin's progress")
    func spending() {
        #expect(Kinetics.wallet(bankedUnits: Self.banked, ledgerThousandths: 0) == KineticsWallet(balance: 10, remainderUnits: 2_000_000))
        #expect(Kinetics.wallet(bankedUnits: Self.banked, ledgerThousandths: -8_000) == KineticsWallet(balance: 2, remainderUnits: 2_000_000))
        // A loaf sold for a quarter: whole coins round down, and the thousandths say the rest.
        let quarter = Kinetics.wallet(bankedUnits: Self.banked, ledgerThousandths: -7_750)
        #expect(quarter == KineticsWallet(balance: 2, remainderUnits: 2_000_000, thousandths: 2_250) && quarter.balanceThousandths == 2_250)
    }

    @Test("A workout goes on forging after everything has been spent, and its receipt still holds")
    func forgingAfterSpending() throws {
        let receipt = try Kinetics.forge(xp: 10_000, bankedUnits: Self.banked, ledgerThousandths: -10_000)
        try receipt.validate()
        #expect(receipt.forged == 3 && receipt.balanceAfter == 3 && receipt.remainderAfter == 0)
    }

    @Test("A correction below what was spent shows what the purse is short by, and the next workout still forges")
    func correctedBelowSpent() throws {
        #expect(Kinetics.balanceThousandths(bankedUnits: 4_000_000, ledgerThousandths: -8_000) == -7_000)
        let wallet = Kinetics.wallet(bankedUnits: 4_000_000, ledgerThousandths: -8_000)
        #expect(wallet == KineticsWallet(balance: 0, remainderUnits: 0, shortThousandths: 7_000))
        // Nothing can be spent, and an older app reads an empty purse.
        #expect(wallet.balanceThousandths == 0 && wallet.standing == -7)
        #expect(try JSONDecoder().decode(OldWallet.self, from: JSONEncoder().encode(wallet)) == OldWallet(balance: 0, remainderUnits: 0))
        #expect(KineticsWallet(balance: 0, remainderUnits: 0, shortThousandths: 250).standing == -1)
        let receipt = try Kinetics.forge(xp: 8_000, bankedUnits: 4_000_000, ledgerThousandths: -8_000)
        // Never below what was forged: installed apps refuse such a receipt.
        try receipt.validate()
        #expect(receipt.forged == 2 && receipt.balanceAfter == 2)
    }

    // MARK: What installed apps read

    @Test("A receipt still has the five fields installed apps insist on, and no more")
    func receiptFields() throws {
        let receipt = try Kinetics.forge(xp: 10_000, bankedUnits: Self.banked, ledgerThousandths: -7_750)
        let fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(receipt)) as? [String: Any])
        #expect(Set(fields.keys) == ["eligibleUnits", "forged", "remainderBefore", "remainderAfter", "balanceAfter"])
    }

    /// `KineticsWallet` as every app before this one has it.
    private struct OldWallet: Decodable, Equatable {
        let balance: Int64
        let remainderUnits: Int64
    }

    @Test("An older app reads the new wallet, and a wallet of whole coins is sent as it always was")
    func oldWallet() throws {
        let part = try JSONEncoder().encode(KineticsWallet(balance: 2, remainderUnits: 5, thousandths: 2_250))
        #expect(try JSONDecoder().decode(OldWallet.self, from: part) == OldWallet(balance: 2, remainderUnits: 5))
        let sent = try JSONEncoder().encode(KineticsWallet(balance: 2, remainderUnits: 5))
        let whole = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(Set(whole.keys) == ["balance", "remainderUnits"])
        #expect(try JSONDecoder().decode(KineticsWallet.self, from: sent).balanceThousandths == 2_000)
    }

    // MARK: A lost fight

    @Test("A Fellrunner's Spear, which has no price, is the last thing a lost fight takes")
    func spearSurvives() {
        let bag = [ItemStack(itemID: "bread", quantity: 4), ItemStack(itemID: "fellrunners_spear", quantity: 1),
                   ItemStack(itemID: "leather_hood", quantity: 5)]
        let resolution = DeathResolver.resolve(bag: bag, protectItem: false)
        #expect(resolution.kept.contains(ItemStack(itemID: "fellrunners_spear", quantity: 1)))
        #expect(resolution.dropped.contains(ItemStack(itemID: "bread", quantity: 4)))
    }

    @Test("Nothing is dearer than a cape given at level 99, though nobody can buy one")
    func capesAreDearest() {
        for cape in SkillCapes.itemIDs {
            #expect(KineticsPrices.sell(cape) == nil)
            let resolution = DeathResolver.resolve(
                bag: [ItemStack(itemID: "fellrunners_spear", quantity: 3), ItemStack(itemID: cape, quantity: 1)], protectItem: false)
            #expect(resolution.kept.contains(ItemStack(itemID: cape, quantity: 1)), "\(cape)")
        }
    }

    @Test("An unpriced item is worth at least as much as any priced one of its kind that used to sell for no more")
    func borrowedValues() {
        for item in ItemCatalog.all where KineticsPrices.sell(item.id) == nil {
            for other in Self.priced where KineticsPrices.isGear(other.kind) == KineticsPrices.isGear(item.kind) && other.sellPrice <= item.sellPrice {
                #expect(KineticsPrices.pileValue(of: item.id) >= KineticsPrices.pileValue(of: other.id), "\(item.id) and \(other.id)")
            }
        }
    }

    // MARK: Whole numbers only

    /// A quarter is exactly 250 thousandths. A sum of rounded fractions is not
    /// exactly anything, and money must be.
    @Test("No file that counts money names a floating-point type")
    func noFractions() throws {
        for path in ["game/sources/IronroadCore/KineticsPrices.swift", "game/sources/IronroadCore/ShopPayloads.swift",
                     "game/sources/IronroadPersistence/KineticsLedger.swift", "game/sources/IronroadPersistence/SQLiteShopStore.swift",
                     "app/sources/Shared/Orchestration/ShopTrade.swift", "app/sources/Shared/Orchestration/ShopPresentation.swift"] {
            let code = String(decoding: SwiftLiteralMask.mask(try SwiftLiteralMask.source(path)), as: UTF8.self)
            #expect(!code.isEmpty && code.range(of: #"\b(Double|Float|CGFloat|Decimal)\b"#, options: .regularExpression) == nil, "\(path)")
        }
    }
}
