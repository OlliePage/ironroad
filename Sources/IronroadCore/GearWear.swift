import Foundation

/// How gear wears out, breaks and is repaired, as Barrows armour does in
/// RuneScape (Ollie, 29 December 2026: "items should degrade to 0 … And you
/// would need kinetics to repair them"). A piece reads 100, 75, 50, 25, then 0.
/// It gives everything it has until 0. Then it is off the body until Kinetics
/// repair it. Nothing else restores it, a second copy included, and rest never
/// wears it (`docs/product/2026-12-28-points-and-wear.md`). A new one from the
/// shop is whole, and its price holds the repair (`KineticsPrices.buy`).
public enum GearWear {
    /// What wears a piece by one.
    public enum Use: String, Sendable, CaseIterable {
        /// A session whose XP the piece raised.
        case workout
        /// A fight, for gear that matters nowhere else.
        case fight
    }

    /// How many uses a piece lasts.
    public static func lifetime(_ use: Use) -> Int {
        switch use {
        case .workout: 20
        case .fight: 40
        }
    }

    /// From here down a piece's number is drawn in amber.
    public static let low = 25
    public static func isLow(_ left: Int) -> Bool { left <= low }
    public static let full = 100
    private static let steps = 4

    /// What a repair from 0 costs, in thousandths of a Kinetic, by the level the
    /// piece asks for. Five pieces are 30 in Leather, 80 in Ironbound, 200 in
    /// Plate and 480 in Blackiron. Somebody who trains hard six times a week
    /// forges that in about two weeks in the first two, nine days in Plate and
    /// five in Blackiron.
    static let repairPrices: [(fromLevel: Int, thousandths: Int64)] = [
        (1, 6_000), (20, 16_000), (50, 40_000), (75, 96_000)
    ]

    /// Gear that raises XP wears in the sessions it raises, and the rest of the
    /// weapons and armour in fights. Nil for anything else: what is worn for its
    /// looks never wears out.
    public static func use(of itemID: ItemID) -> Use? {
        if OutfitLadder.live.itemIDs.contains(itemID) || SkillGearRules.live.itemIDs.contains(itemID)
            || Barbells.itemIDs.contains(itemID) || EquipmentItemID(rawValue: itemID.rawValue) != nil { return .workout }
        guard let item = ItemCatalog.item(itemID), KineticsPrices.isGear(item.kind) else { return nil }
        return .fight
    }

    /// The number a piece shows after so many uses since it was new or repaired.
    public static func left(after uses: Int, of use: Use) -> Int {
        full - full / steps * min(steps, max(0, uses) * steps / lifetime(use))
    }

    /// The number a held piece shows, from the bag's own account of its gear.
    /// Nil for something that never wears out.
    public static func left(_ itemID: ItemID, in gear: GearPayload?) -> Int? {
        use(of: itemID).map { _ in gear?.condition(of: itemID)?.left ?? full }
    }

    /// What repairing a piece costs now, in whole Kinetics, by how far it has
    /// worn. Nil while it still reads 100.
    public static func repairThousandths(_ itemID: ItemID, after uses: Int) -> Int64? {
        guard let use = use(of: itemID), left(after: uses, of: use) < full else { return nil }
        let level = ItemCatalog.item(itemID)?.requirement?.level ?? 1
        let price = (repairPrices.last { $0.fromLevel <= level } ?? repairPrices[0]).thousandths
        let lifetime = Int64(lifetime(use)), worn = min(lifetime, Int64(uses))
        let coin = Kinetics.thousandthsPerCoin
        return (price * worn + lifetime * coin - 1) / (lifetime * coin) * coin
    }
}

/// One held piece that has worn below 100.
public struct GearConditionPayload: Codable, Sendable, Equatable {
    public let itemID: ItemID
    /// 75, 50, 25 or 0.
    public let left: Int
    /// What a repair back to 100 costs now.
    public let repairThousandths: Int64

    public init(itemID: ItemID, left: Int, repairThousandths: Int64) {
        self.itemID = itemID
        self.left = left
        self.repairThousandths = repairThousandths
    }

    /// A piece after so many uses. Nil while it still reads 100, and for
    /// something that never wears out.
    public init?(_ itemID: ItemID, after uses: Int) {
        guard let use = GearWear.use(of: itemID), let price = GearWear.repairThousandths(itemID, after: uses) else { return nil }
        self.init(itemID: itemID, left: GearWear.left(after: uses, of: use), repairThousandths: price)
    }
}

/// `BagPayload.gear`: every held piece below 100, and what there is to repair
/// them with. A piece that is not named here reads 100.
public struct GearPayload: Codable, Sendable, Equatable {
    public let kineticsThousandths: Int64
    public let pieces: [GearConditionPayload]
    /// True while the server has wear and repairs switched off
    /// (`IRONROAD_GEAR_WEAR`): nothing can be paid for, so no button offers it.
    public let repairsStopped: Bool?

    public init(kineticsThousandths: Int64, pieces: [GearConditionPayload], repairsStopped: Bool? = nil) {
        self.kineticsThousandths = kineticsThousandths
        self.pieces = pieces
        self.repairsStopped = repairsStopped
    }

    public func condition(of itemID: ItemID) -> GearConditionPayload? { pieces.first { $0.itemID == itemID } }
}

extension BagPayload {
    /// What a piece reads now. Nil for something that never wears out.
    public func gearLeft(_ itemID: ItemID) -> Int? { GearWear.left(itemID, in: gear) }

    public func isBroken(_ itemID: ItemID) -> Bool { gearLeft(itemID) == 0 }
}

/// `POST /bag/repairs`. The same `transactionID` sent again is one repair.
public struct GearRepairRequest: Codable, Sendable, Equatable {
    public let transactionID: String
    public let itemID: String
    /// The price the player agreed to. A workout can arrive between the two.
    public let thousandths: Int64

    public init(transactionID: String, itemID: String, thousandths: Int64) {
        self.transactionID = transactionID
        self.itemID = itemID
        self.thousandths = thousandths
    }

    public static let transactionIDPrefix = "repair-"
    /// Anchored as `ShopConstants.transactionIDPattern` is, for its reason.
    public static let transactionIDPattern = #"\Arepair-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#
    public static func newTransactionID() -> String { transactionIDPrefix + UUID().uuidString.lowercased() }
}

/// Why a piece was not repaired. The raw value is the code the server answers with.
public enum GearRepairRefusal: String, Sendable, Equatable, CaseIterable {
    case notHeld = "gear_not_held"
    case nothingToRepair = "gear_not_worn"
    case priceChanged = "gear_price_changed"
    case notEnoughKinetics = "gear_not_enough_kinetics"
    case repairsStopped = "gear_repairs_stopped"
}

/// Everything the app says about wear.
public enum GearWearCopy {
    /// "Ironbound Harness 25", as the piece is named on its own page.
    public static func named(_ name: String, left: Int) -> String { "\(name) \(left)" }

    /// At the end of the session that broke it.
    public static func broke(_ name: String) -> String { "Your \(name) broke." }

    /// One of a piece's own facts. It counts the times and names no workout:
    /// a sitting wears Prayer gear, and gear's words never name training.
    public static func lifetime(_ use: GearWear.Use) -> String {
        switch use {
        case .workout: "Breaks after adding XP \(GearWear.lifetime(use)) times"
        case .fight: "Breaks after \(GearWear.lifetime(use)) fights"
        }
    }

    public static let broken = "Broken. It cannot be worn until it is repaired."
    public static let repairWord = "Repair"
    public static let repairing = "Repairing…"
    /// The Watch shows a broken piece and repairs nothing.
    public static let repairOnPhone = "Broken. Repair it on your iPhone."

    /// While the server has wear and repairs switched off, and the same on the Watch.
    public static let repairsStopped = "Repairs are stopped for now, and nothing wears out."
    public static let brokenAndStopped = "Broken. Repairs are stopped for now."

    /// A lost answer to a repair. Asking again pays once.
    public static let unconfirmed = "Couldn't confirm the repair. Try again: you will not pay twice."

    /// The button, price and all.
    public static func repair(for thousandths: Int64) -> String { "\(repairWord) for \(kinetics(thousandths))" }
    public static func holding(_ thousandths: Int64) -> String { "You have \(kinetics(thousandths))" }

    /// The same beside a price, with what is missing when it is more.
    public static func paying(_ price: Int64, from held: Int64) -> String {
        held < price ? "\(holding(held)). You need \(amount(price - held)) more." : holding(held)
    }

    /// The guide's paragraph.
    public static let guide = "Every piece starts at 100 and breaks at 0, once it has added XP \(GearWear.lifetime(.workout)) times. It works in full until then. A broken piece comes off, and stays off until you repair it with Kinetics."

    public static func refusal(_ refusal: GearRepairRefusal) -> String {
        switch refusal {
        case .notHeld: "You no longer have this piece."
        case .nothingToRepair: "This piece reads 100. There is nothing to repair."
        case .priceChanged: "The price has changed. Look again before you pay."
        case .notEnoughKinetics: "You do not have enough Kinetics."
        case .repairsStopped: repairsStopped
        }
    }

    /// Prices are whole. What a player holds can end in a quarter, a half or
    /// three quarters once something has been sold.
    static func kinetics(_ thousandths: Int64) -> String {
        "\(amount(thousandths)) \(thousandths == Kinetics.thousandthsPerCoin ? "Kinetic" : "Kinetics")"
    }

    private static func amount(_ thousandths: Int64) -> String {
        let coin = Kinetics.thousandthsPerCoin
        let whole = CountFormat.whole(thousandths / coin)
        let part = String(format: "%03d", Int(thousandths % coin)).replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
        return part.isEmpty ? whole : "\(whole).\(part)"
    }

    static func samples() -> [String] {
        [named("Ironbound Harness", left: 0), broke("Ironbound Harness"), broken, repairWord, repairing, repairOnPhone, unconfirmed, guide,
         repairsStopped, brokenAndStopped,
         repair(for: 1_000), repair(for: 96_000), paying(16_000, from: 16_000), paying(16_000, from: 2_250)]
            + GearWear.Use.allCases.map(lifetime) + GearRepairRefusal.allCases.map(refusal)
    }
}
