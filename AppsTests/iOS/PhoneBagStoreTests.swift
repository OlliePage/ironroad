import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
struct PhoneBagStoreTests {
    @Test func canonicalRewardsRestoreOfflineAndDisappearImmediatelyOnAccountChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let received = BagPayload(stacks: [.init(itemID: "lamp_lesser", quantity: 2)], worn: [], coins: 0)
        let first = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in received })
        await first.refresh()
        #expect(first.ready && first.items == received.stacks)
        let restored = PhoneBagStore(settings: settings, cache: cache, fetchBag: { _, _ in throw SkillsAPIError.transport })
        await restored.refresh()
        #expect(restored.ready && restored.isLastKnown && restored.items == received.stacks)
        settings.readKey = "account-b"
        #expect(restored.items.isEmpty && !restored.ready && restored.snapshot == nil)
        await restored.refresh()
        #expect(restored.items.isEmpty && !restored.ready)
    }

    /// Audit F34: the phone could read what was worn but never write it.
    /// Wear and Remove go through `PUT /bag/worn/:slot` with the write key,
    /// and the answer (the whole bag) lands exactly as a read does.
    @Test func wearAndRemoveLandTheServersBag() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        let cache = ReadSnapshotCache<BagPayload>(kind: "bag-wear-test", rootURL: root) {
            _ = try BagInventoryProjection.rows($0)
        }
        let boots = ItemStack(itemID: "wayfarer_boots", quantity: 1)
        let store = PhoneBagStore(
            settings: settings, cache: cache,
            fetchBag: { _, _ in BagPayload(stacks: [boots], worn: [], coins: 0) },
            wearItem: { _, readKey, writeKey, itemID, slot in
                guard readKey == "account-a", writeKey == "write-a" else { throw SkillsAPIError.unauthorised }
                let worn = itemID.map { [WornItemPayload(slot: slot.rawValue, itemID: $0.rawValue)] } ?? []
                return BagPayload(stacks: [boots], worn: worn, coins: 0)
            })
        await store.refresh()
        #expect(store.items == [boots] && store.worn.isEmpty)

        let wore = await store.wear(itemID: boots.itemID, slot: .feet)
        #expect(wore && store.wearErrorMessage == nil && !store.isUpdating)
        #expect(store.worn == [.feet: boots.itemID])
        // The one copy is on the traveller now, not in the bag grid.
        #expect(store.items.isEmpty)

        let removed = await store.wear(itemID: nil, slot: .feet)
        #expect(removed && store.worn.isEmpty && store.items == [boots])
    }

    @Test func aLevelTheTravellerLacksIsRefusedBeforeTheServerIsAsked() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        let store = PhoneBagStore(
            settings: settings,
            fetchBag: { _, _ in .empty },
            wearItem: { _, _, _, _, _ in throw SkillsAPIError.transport })
        let helm = try #require(ItemCatalog.item("plate_helm"))
        let refused = await store.wear(itemID: helm.id, slot: .head, levelsBySkill: [:])
        #expect(!refused)
        #expect(store.wearErrorMessage == BagWearAction.refusal(for: helm.id, levelsBySkill: [:]))
        #expect(store.wearErrorMessage?.contains("Plate Helm") == true)
    }

    @Test func wearingWithoutTheWriteKeySaysSo() async {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://bag.example.test"
        settings.readKey = "account-a"
        settings.appWriteKey = ""
        let store = PhoneBagStore(
            settings: settings,
            fetchBag: { _, _ in .empty },
            wearItem: { _, _, _, _, _ in .empty })
        let wore = await store.wear(itemID: "wayfarer_boots", slot: .feet)
        #expect(!wore && store.wearErrorMessage == SkillsAPIError.writeNotConfigured.errorDescription)
    }
}
