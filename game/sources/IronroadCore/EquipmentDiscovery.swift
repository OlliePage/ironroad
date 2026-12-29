import Foundation

/// A saved find, with frozen item facts and current ownership/slot state.
/// Reading or presenting this value never draws or grants an item.
public struct EquipmentDiscoveryPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let workoutID: String
    public let item: ItemDefinition
    public let rarity: EquipmentPilotRarity
    public let acquiredAt: Date
    public let finalizedAt: Date
    public let seenAt: Date?
    public let quantityOwned: Int
    public let currentSlotItemID: ItemID?
    /// Opaque snapshot of all worn slots and the legacy weapon authority.
    public let equipmentStateToken: String
    /// What this piece multiplies lifting XP by while worn; nil for other kit,
    /// and from a server that does not count outfits.
    public let liftingXPMultiplier: Double?

    public init(id: String, workoutID: String, item: ItemDefinition, rarity: EquipmentPilotRarity,
                acquiredAt: Date, finalizedAt: Date, seenAt: Date?, quantityOwned: Int,
                currentSlotItemID: ItemID?, equipmentStateToken: String, liftingXPMultiplier: Double? = nil) {
        self.id = id
        self.workoutID = workoutID
        self.item = item
        self.rarity = rarity
        self.acquiredAt = acquiredAt
        self.finalizedAt = finalizedAt
        self.seenAt = seenAt
        self.quantityOwned = quantityOwned
        self.currentSlotItemID = currentSlotItemID
        self.equipmentStateToken = equipmentStateToken
        self.liftingXPMultiplier = liftingXPMultiplier
    }

    public var isEquipped: Bool { quantityOwned > 0 && currentSlotItemID == item.id }

    public func withLiftingXPMultiplier(_ multiplier: Double?) -> Self {
        Self(id: id, workoutID: workoutID, item: item, rarity: rarity, acquiredAt: acquiredAt, finalizedAt: finalizedAt,
             seenAt: seenAt, quantityOwned: quantityOwned, currentSlotItemID: currentSlotItemID,
             equipmentStateToken: equipmentStateToken, liftingXPMultiplier: multiplier)
    }
}

public struct EquipmentDiscoveryPage: Codable, Sendable, Equatable {
    public let items: [EquipmentDiscoveryPayload]
    public init(items: [EquipmentDiscoveryPayload]) { self.items = items }
}

public enum EquipmentDiscoveryChoice: String, Codable, Sendable {
    case equip
    case keep
}

/// A retry uses the same operationID. The full equipment snapshot also protects
/// cross-slot conflicts, such as a shield replacing a two-handed weapon.
public struct EquipmentDiscoveryActionRequest: Codable, Sendable, Equatable {
    public let operationID: String
    public let choice: EquipmentDiscoveryChoice
    public let expectedSlotItemID: ItemID?
    public let expectedEquipmentStateToken: String

    public init(operationID: String, choice: EquipmentDiscoveryChoice, expectedSlotItemID: ItemID?,
                expectedEquipmentStateToken: String) {
        self.operationID = operationID
        self.choice = choice
        self.expectedSlotItemID = expectedSlotItemID
        self.expectedEquipmentStateToken = expectedEquipmentStateToken
    }

    private enum CodingKeys: String, CodingKey { case operationID, choice, expectedSlotItemID, expectedEquipmentStateToken }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        operationID = try values.decode(String.self, forKey: .operationID)
        choice = try values.decode(EquipmentDiscoveryChoice.self, forKey: .choice)
        expectedEquipmentStateToken = try values.decode(String.self, forKey: .expectedEquipmentStateToken)
        guard values.contains(.expectedSlotItemID) else {
            throw DecodingError.keyNotFound(CodingKeys.expectedSlotItemID,
                .init(codingPath: decoder.codingPath, debugDescription: "The observed slot must be supplied, null when empty."))
        }
        expectedSlotItemID = try values.decodeIfPresent(ItemID.self, forKey: .expectedSlotItemID)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(operationID, forKey: .operationID)
        try values.encode(choice, forKey: .choice)
        try values.encode(expectedSlotItemID, forKey: .expectedSlotItemID)
        try values.encode(expectedEquipmentStateToken, forKey: .expectedEquipmentStateToken)
    }
}
