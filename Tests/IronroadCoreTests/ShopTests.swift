import Foundation
import Testing

@testable import IronroadCore

@Suite("Shop")
struct ShopTests {

    private static let seed = ShopStock.userSeed(.owner)

    // MARK: Determinism

    @Test("The same user seed and day always produce the same stock")
    func sameInputsSameStock() {
        let first = ShopStock.stock(userSeed: Self.seed, day: 100)
        let second = ShopStock.stock(userSeed: Self.seed, day: 100)
        #expect(first == second)
    }

    @Test("A later day's rotating gear differs for at least one seed")
    func nextDayDiffersForSomeSeed() {
        var differed = false
        for offset in 0..<25 {
            let seed = ShopStock.userSeed(try! UserID("user-\(offset)"))
            let today = ShopStock.stock(userSeed: seed, day: 1_000)
            let tomorrow = ShopStock.stock(userSeed: seed, day: 1_001)
            let todayGear = today.filter { !$0.staple }.map(\.itemID)
            let tomorrowGear = tomorrow.filter { !$0.staple }.map(\.itemID)
            if todayGear != tomorrowGear {
                differed = true
                break
            }
        }
        #expect(differed)
    }

    // MARK: Staples

    @Test("Every food and potion the shop may sell is always stocked, but for what only the road leaves")
    func staplesAlwaysPresent() {
        let expectedStaples = Set(
            ItemCatalog.all
                .filter { !$0.ledgerSide && $0.soldInShop && ($0.kind == .food || $0.kind == .potion) }
                .map(\.id)
        )
        #expect(!expectedStaples.isEmpty)
        #expect(expectedStaples.isDisjoint(with: ["mug_of_raw_eggs", "fell_haggis", "oxblood_draught"]))

        for day: Int64 in [0, 42, 12_345] {
            let stock = ShopStock.stock(userSeed: Self.seed, day: day)
            let stapleIDs = Set(stock.filter(\.staple).map(\.itemID))
            #expect(stapleIDs == expectedStaples)
        }
    }

    @Test("A food with sold_in_shop off, or with no price, is not a staple")
    func unsoldFoodIsNotStocked() {
        func food(_ id: ItemID, sold: Bool) -> ItemDefinition {
            ItemDefinition(id: id, name: "Food", kind: .food, heals: 5, sellPrice: 2, assetName: "food", soldInShop: sold)
        }
        let shelf = [food("bread", sold: true), food("stew", sold: false), food("test_cake", sold: true)]
        #expect(ShopStock.stapleItems(in: shelf).map(\.id) == ["bread"])
    }

    // MARK: Rotating gear

    @Test("Exactly rotatingGearCount distinct, non-staple, non-ledger-side weapons or armour")
    func rotatingGearIsExactCountDistinctAndNeverLedgerSide() throws {
        let rules = ShopRules.default
        for day: Int64 in [0, 7, 365] {
            let stock = ShopStock.stock(userSeed: Self.seed, day: day, rules: rules)
            let gear = stock.filter { !$0.staple }
            #expect(gear.count == rules.rotatingGearCount)
            #expect(Set(gear.map(\.itemID)).count == gear.count)
            for entry in gear {
                let item = try #require(ItemCatalog.item(entry.itemID))
                #expect(!item.ledgerSide)
                #expect(item.kind == .weapon || item.kind == .armour)
            }
        }
    }

    @Test("The shop never stocks a drop-only Armoury weapon, whichever day or player")
    func armouryWeaponsNeverStocked() {
        let dropOnly: Set<ItemID> = ["stack_pin_dirk", "plate_flail", "braemar_hammer", "fellrunners_spear"]
        for offset in 0..<5 {
            let seed = ShopStock.userSeed(try! UserID("user-\(offset)"))
            for day in Int64(0)..<365 {
                let stocked = Set(ShopStock.stock(userSeed: seed, day: day).map(\.itemID))
                #expect(stocked.isDisjoint(with: dropOnly), "day \(day), user-\(offset)")
            }
        }
    }

    @Test("A larger rotatingGearCount still draws distinct items, up to the catalogue's size")
    func largerGearCountStillDistinct() {
        let rules = ShopRules(rotatingGearCount: 10)
        let stock = ShopStock.stock(userSeed: Self.seed, day: 3, rules: rules)
        let gear = stock.filter { !$0.staple }
        #expect(gear.count == 10)
        #expect(Set(gear.map(\.itemID)).count == 10)
    }

    @Test("The price asked follows the multiplier the server is set to")
    func buyPriceFollowsTheMultiplier() {
        #expect(KineticsPrices.buy("bread", rules: ShopRules(buyPriceMultiplier: 7)) == 1_750)
    }

    // MARK: Sellable rule

    @Test("Coins can never be sold, and nor can anything else without a price")
    func unpricedNeverSellable() {
        #expect(ShopStock.sellable(ItemCatalog.coins, worn: false) == .failure(.unpriced))
        #expect(ShopStock.sellable("fellrunners_spear", worn: false) == .failure(.unpriced))
    }

    @Test("A worn item can never be sold")
    func wornItemNeverSellable() {
        let result = ShopStock.sellable("bread", worn: true)
        #expect(result == .failure(.worn))
    }

    @Test("A ledger-side item can never be sold")
    func ledgerSideItemNeverSellable() throws {
        let barbell = try #require(ItemCatalog.item("ironbound_barbell"))
        #expect(barbell.ledgerSide)
        let result = ShopStock.sellable(barbell.id, worn: false)
        #expect(result == .failure(.ledgerSide))
    }

    @Test("An unknown item id cannot be sold")
    func unknownItemNeverSellable() {
        let result = ShopStock.sellable("no-such-item", worn: false)
        #expect(result == .failure(.unknownItem))
    }

    @Test("An ordinary, unworn item sells for its price")
    func ordinaryItemIsSellable() {
        #expect(ShopStock.sellable("bread", worn: false) == .success(250))
    }

    // MARK: The maximum transaction quantity

    @Test("The maximum transaction quantity is 1,000, named rather than inlined")
    func maximumTransactionQuantityIsNamed() {
        #expect(ShopConstants.maximumTransactionQuantity == 1_000)
    }

    // MARK: The transaction id pattern

    @Test("The transaction id pattern refuses a trailing newline")
    func idPatternRefusesTrailingNewline() {
        let clean = "shop-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        #expect(matchesWholeString(clean, pattern: ShopConstants.transactionIDPattern))
        #expect(!matchesWholeString(clean + "\n", pattern: ShopConstants.transactionIDPattern))
    }

    @Test("The transaction id pattern requires the shop- prefix and lowercase hex")
    func idPatternRequiresPrefixAndLowercase() {
        #expect(!matchesWholeString(
            "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2",
            pattern: ShopConstants.transactionIDPattern
        ))
        #expect(!matchesWholeString(
            "shop-8F2B41C0-7e9d-4a65-83ba-1e7c9d05f3a2",
            pattern: ShopConstants.transactionIDPattern
        ))
    }

    // MARK: ShopTransactionKind

    @Test("ShopTransactionKind's raw values are the wire values, unchanged")
    func transactionKindRawValuesAreWireValues() {
        #expect(ShopTransactionKind.sell.rawValue == "sell")
        #expect(ShopTransactionKind.buy.rawValue == "buy")
    }

    // MARK: ShopRules.validate()

    @Test("validate() refuses zero or negative fields")
    func validateRefusesZeroOrNegativeFields() {
        #expect(throws: ShopRules.ValidationError.invalidRotatingGearCount) {
            try ShopRules(rotatingGearCount: 0).validate()
        }
        #expect(throws: ShopRules.ValidationError.invalidRotatingGearCount) {
            try ShopRules(rotatingGearCount: -1).validate()
        }
        #expect(throws: ShopRules.ValidationError.invalidRotationSeconds) {
            try ShopRules(rotationSeconds: 0).validate()
        }
        #expect(throws: ShopRules.ValidationError.invalidRotationSeconds) {
            try ShopRules(rotationSeconds: -86_400).validate()
        }
        #expect(throws: ShopRules.ValidationError.invalidBuyPriceMultiplier) {
            try ShopRules(buyPriceMultiplier: 0).validate()
        }
        #expect(throws: ShopRules.ValidationError.invalidBuyPriceMultiplier) {
            try ShopRules(buyPriceMultiplier: -4).validate()
        }
    }

    @Test("validate() accepts the default rules")
    func validateAcceptsDefault() throws {
        try ShopRules.default.validate()
    }

    // MARK: day / rotatesAt

    @Test("day is floor(now / rotationSeconds), and rotatesAt is the following boundary")
    func dayAndRotatesAt() {
        let rules = ShopRules(rotationSeconds: 86_400)
        let date = Date(timeIntervalSince1970: 86_400 * 10 + 1)
        let day = ShopStock.day(at: date, rules: rules)
        #expect(day == 10)
        #expect(ShopStock.rotatesAt(day: day, rules: rules).timeIntervalSince1970 == 86_400 * 11)
    }
}

/// Mirrors `DerivedAwards.validate`'s own belt-and-braces whole-string check:
/// `range(of:options:.regularExpression)` alone would accept a match that
/// merely starts at the right place.
private func matchesWholeString(_ string: String, pattern: String) -> Bool {
    guard let match = string.range(of: pattern, options: .regularExpression) else { return false }
    return match == string.startIndex..<string.endIndex
}
