import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch equipment discovery")
struct WatchEquipmentDiscoveryTests {
    @Test("An unreachable iPhone leaves the find unseen and retries the same operation")
    func offlinePhoneNeverClaimsEquip() async throws {
        let settings = WatchMasterProof.settings()
        let find = try #require(EquipmentDiscoveryProof.finds.first)
        let recorder = WatchDiscoveryRelayRecorder()
        let store = EquipmentDiscoveryStore(settings: settings,
            list: { _, _, _, _ in .init(items: [find]) },
            detail: { _, _, _ in find },
            action: { _, _, _, _, request in try await recorder.send(request) },
            operationPersistence: .ephemeral)
        await store.open(id: find.id)
        await store.choose(.keep)
        #expect(store.selected?.seenAt == nil)
        #expect(store.errorMessage == EquipmentDiscoveryClientError.phoneUnavailable.errorDescription)
        await store.choose(.keep)
        let sent = await recorder.requests
        #expect(sent.count == 2)
        #expect(sent[0] == sent[1])
        #expect(sent[0].choice == .keep)
        #expect(store.selected?.seenAt == nil)
    }

    @Test("Proof data shows the real six catalogue names and item benefits")
    func proofCopyComesFromFrozenDefinitions() throws {
        #expect(EquipmentDiscoveryProof.finds.count == 6)
        let axe = try #require(EquipmentDiscoveryProof.finds.first)
        #expect(axe.item.name == "Woodcutter's Axe")
        #expect(EquipmentBoostSummary.facts(axe.item, liftingXPMultiplier: axe.liftingXPMultiplier).contains("Chop: 9 power"))
        #expect(EquipmentBoostSummary.facts(axe.item, liftingXPMultiplier: axe.liftingXPMultiplier).contains("Cleave: 11 power"))
        #expect(EquipmentDiscoveryPresentation.replacementWarning(axe) == "Replaces any worn weapon.")
        let equipped = EquipmentDiscoveryPayload(id: axe.id, workoutID: axe.workoutID,
            item: axe.item, rarity: axe.rarity, acquiredAt: axe.acquiredAt,
            finalizedAt: axe.finalizedAt, seenAt: axe.seenAt, quantityOwned: 1,
            currentSlotItemID: axe.item.id, equipmentStateToken: axe.equipmentStateToken)
        #expect(EquipmentDiscoveryPresentation.replacementWarning(equipped) == nil)
        let amulet = try #require(EquipmentDiscoveryProof.finds.last)
        #expect(EquipmentBoostSummary.facts(amulet.item, liftingXPMultiplier: amulet.liftingXPMultiplier).contains("+2 defence"))
    }
}

private actor WatchDiscoveryRelayRecorder {
    private(set) var requests: [EquipmentDiscoveryActionRequest] = []
    func send(_ request: EquipmentDiscoveryActionRequest) throws -> EquipmentDiscoveryPayload {
        requests.append(request)
        throw EquipmentDiscoveryClientError.phoneUnavailable
    }
}
