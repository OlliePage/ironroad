import Foundation
import IronroadCore

enum EquipmentDiscoveryPresentation {
    static func rarity(_ rarity: EquipmentPilotRarity) -> String {
        switch rarity {
        case .common: "Common"
        case .uncommon: "Uncommon"
        case .rare: "Rare"
        }
    }

    static func benefits(_ item: ItemDefinition) -> [String] {
        var facts: [String] = []
        if item.defence > 0 { facts.append("+\(item.defence) defence") }
        for move in item.moves { facts.append("\(move.name): \(move.power) power") }
        if let requirement = item.requirement {
            facts.append("Requires \(requirement.skill.displayName) level \(requirement.level) to equip")
        }
        if let slot = item.slot { facts.append("\(slot.rawValue.capitalized) slot") }
        return facts
    }

    static func ownership(_ find: EquipmentDiscoveryPayload) -> String {
        if find.quantityOwned == 0 { return "No longer in bag · Saved find" }
        if find.isEquipped { return "Equipped · \(find.quantityOwned) in bag" }
        return "\(find.quantityOwned) in bag"
    }

    static func replacementWarning(_ find: EquipmentDiscoveryPayload) -> String? {
        if let current = find.currentSlotItemID, current != find.item.id {
            let name = ItemCatalog.item(current)?.name ?? current.rawValue
            return "Equipping replaces \(name) in this slot."
        }
        if find.item.slot == .shield {
            return "Equipping a shield removes a two-handed weapon if one is worn."
        }
        if find.item.slot == .weapon {
            return "Equipping this weapon replaces a worn weapon, including the Ironbound Barbell."
        }
        return nil
    }
}

#if DEBUG
enum EquipmentDiscoveryProof {
    static let launchArgument = "--ironroad-equipment-discovery-proof"
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }
    static let date = Date(timeIntervalSince1970: 1_800_000_000)
    static let finds: [EquipmentDiscoveryPayload] = EquipmentPilotCatalog.all.enumerated().map { index, entry in
        .init(id: String(format: "evt_%032x", index + 1), workoutID: "proof-workout",
              item: entry.definition, rarity: entry.rarity,
              acquiredAt: date, finalizedAt: date, seenAt: nil,
              quantityOwned: 1, currentSlotItemID: nil,
              equipmentStateToken: "proof-equipment-state-1")
    }

    @MainActor
    static func store(settings: ConnectionSettings) -> EquipmentDiscoveryStore {
        let fixture = EquipmentDiscoveryProofLedger()
        return EquipmentDiscoveryStore(settings: settings,
            list: { _, _, unseen, workoutID in await fixture.list(unseen: unseen, workoutID: workoutID) },
            detail: { _, _, id in try await fixture.detail(id: id) },
            action: { _, _, _, id, request in try await fixture.action(id: id, request: request) },
            operationPersistence: .ephemeral)
    }
}

private actor EquipmentDiscoveryProofLedger {
    private var seen: Set<String> = []
    private var worn: [WornSlot: ItemID] = [:]
    private var revision = 1
    private var operations: [String: (id: String, request: EquipmentDiscoveryActionRequest)] = [:]

    func list(unseen: Bool, workoutID: String?) -> EquipmentDiscoveryPage {
        .init(items: EquipmentDiscoveryProof.finds
            .filter { (!unseen || !seen.contains($0.id)) && (workoutID == nil || $0.workoutID == workoutID) }
            .map(current))
    }

    func detail(id: String) throws -> EquipmentDiscoveryPayload {
        guard let source = EquipmentDiscoveryProof.finds.first(where: { $0.id == id }) else {
            throw EquipmentDiscoveryClientError.notFound
        }
        return current(source)
    }

    func action(id: String, request: EquipmentDiscoveryActionRequest) throws -> EquipmentDiscoveryPayload {
        if let prior = operations[request.operationID] {
            guard prior.id == id, prior.request == request else { throw EquipmentDiscoveryClientError.operationConflict }
            return try detail(id: id)
        }
        let find = try detail(id: id)
        guard request.expectedEquipmentStateToken == find.equipmentStateToken,
              request.expectedSlotItemID == find.currentSlotItemID else {
            throw EquipmentDiscoveryClientError.staleSlot
        }
        if request.choice == .equip {
            guard let slot = find.item.slot else { throw EquipmentDiscoveryClientError.invalidRequest }
            worn[slot] = find.item.id
            if slot == .shield, let weapon = worn[.weapon], ItemCatalog.item(weapon)?.twoHanded == true {
                worn.removeValue(forKey: .weapon)
            }
            revision += 1
        }
        seen.insert(id)
        operations[request.operationID] = (id, request)
        return try detail(id: id)
    }

    private func current(_ source: EquipmentDiscoveryPayload) -> EquipmentDiscoveryPayload {
        .init(id: source.id, workoutID: source.workoutID, item: source.item,
              rarity: source.rarity, acquiredAt: source.acquiredAt, finalizedAt: source.finalizedAt,
              seenAt: seen.contains(source.id) ? EquipmentDiscoveryProof.date : nil,
              quantityOwned: source.quantityOwned,
              currentSlotItemID: source.item.slot.flatMap { worn[$0] },
              equipmentStateToken: "proof-equipment-state-\(revision)")
    }
}
#endif
