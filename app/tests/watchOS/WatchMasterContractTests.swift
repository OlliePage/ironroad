import Foundation
import IronroadCore
import Testing
import SwiftUI
@testable import Ironroad

@MainActor
@Suite("Watch master contract", .serialized)
struct WatchMasterContractTests {
    @Test("Equipment artwork follows worn state and never guesses an unavailable read")
    func artworkFollowsEquipment() {
        let item = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell,
            sourceWorkoutID: "fixture", acquiredAt: Date(), isEquipped: true)
        #expect(WatchCharacterArtwork.resolve(nil) == nil)
        #expect(WatchCharacterArtwork.resolve(.empty) == .unarmed)
        #expect(WatchCharacterArtwork.resolve(.init(items: [item])) == .ironbound)
        let removed = OwnedEquipmentItemPayload(item: item.item, sourceWorkoutID: item.sourceWorkoutID,
            acquiredAt: item.acquiredAt, isEquipped: false)
        #expect(WatchCharacterArtwork.resolve(.init(items: [removed])) == .unarmed)
    }

    @Test("A tapped notice opens its own page once: Challenges for an arrival, the Today card for a nudge")
    func tappedNoticePage() {
        let selection = WatchNoticePageSelection.shared
        defer { selection.clear() }
        selection.receive(.tab(.quests))
        #expect(selection.page == .tab(.quests))
        selection.clear()
        #expect(selection.page == nil)
        selection.receive(.forecastToday)
        #expect(selection.page == .forecastToday)
    }

    @Test("Current HP admits unknown and zero; Move Points remain signed")
    func resourceValidation() throws {
        for hp: Int? in [nil, 0, 36] {
            try WatchResourceValidation.character(.init(currentHitPoints: hp, maximumHitPoints: 36,
                combatLevel: 4, sampledAt: Date()))
        }
        #expect(throws: SkillsAPIError.self) {
            try WatchResourceValidation.character(.init(currentHitPoints: 37, maximumHitPoints: 36,
                combatLevel: 4, sampledAt: Date()))
        }
        try WatchResourceValidation.journey(.init(balance: -12, position: 0, regionID: "moor", spendable: -4))
    }

    @Test("Fresh accepted companion replies stamp only their active read scope")
    func companionTimestamp() throws {
        let suite = "watch-sync-proof-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        func transfer(_ host: String, _ generation: Int64) -> WatchConnectionTransfer {
            .init(configuration: .init(serverURL: "https://\(host).invalid", readKey: "fixture-\(host)",
                notificationWriteKey: "", connectivityGeneration: generation), snapshot: .initial())
        }
        let first = transfer("a", 1)
        #expect(settings.applyTransferredContext(first))
        #expect(settings.lastSuccessfulPhoneSync == nil) // cached replay
        _ = settings.applyTransferredContext(first, freshDelivery: true)
        let date = try #require(settings.lastSuccessfulPhoneSync)
        _ = settings.applyTransferredContext(first)
        #expect(settings.lastSuccessfulPhoneSync == date)
        let second = transfer("b", 2)
        #expect(settings.applyTransferredContext(second))
        #expect(settings.lastSuccessfulPhoneSync == nil)
        _ = settings.applyTransferredContext(first, freshDelivery: true)
        #expect(settings.lastSuccessfulPhoneSync == nil) // old-world reply
        let request = try #require(settings.beginPhoneSyncRequest())
        settings.finishPhoneSync(request, transfer: nil)
        #expect(settings.lastSuccessfulPhoneSync == nil)
        _ = settings.applyTransferredContext(second, freshDelivery: true)
        #expect(settings.lastSuccessfulPhoneSync != nil)
    }

    @Test("World names use registered endpoints, never a hostname substring")
    func worldIdentity() {
        #expect(ServerWorld.world(matching: "https://ironroad-dev.fly.dev") == .dev)
        #expect(ServerWorld.world(matching: "https://ironroad-dev.fly.dev.example.org") == nil)
        #expect(ServerWorld.world(matching: "https://ironroad.fly.dev") == .production)
    }
}

@MainActor
@Suite("Watch inventory slot geometry")
struct WatchInventoryLayoutTests {
    @Test("Coins, equipment and empty slots keep the same outer geometry at any width")
    func uniformGeometry() throws {
        let item = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell,
            sourceWorkoutID: "fixture", acquiredAt: Date(), isEquipped: false)
        for width in [CGFloat(40), 60, 94] {
            for balance: Int64? in [nil, 1, 19, 250, Int64.max] {
                let renderer = ImageRenderer(content: WatchInventoryCell(item: nil, balance: balance,
                    index: 0).frame(width: width))
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(width))
                #expect(image.height == 48)
            }
            let renderer = ImageRenderer(content: WatchInventoryCell(item: item, balance: nil,
                index: 0).frame(width: width))
            let image = try #require(renderer.cgImage)
            #expect(image.width == Int(width))
            #expect(image.height == 48)
        }
    }
}

@MainActor
@Suite("Watch inventory companion synchronization")
struct WatchInventorySyncTests {
    @Test func offlineMovesSurviveReplayAndRestartButNeverCrossConnectionEpochs() throws {
        let suite = "WatchInventorySyncTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var storedProfile: Data?
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { storedProfile = $0; return 0 })
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics", "weapon"])
        let snapshot = RecoveryEnergyDeviceSnapshot.initial()
        func context(generation: Int64, revision: Int64, bag: InventoryArrangement) -> WatchConnectionTransfer {
            .init(configuration: .init(serverURL: "https://inventory-fixture.invalid", readKey: "account-a",
                notificationWriteKey: "", connectivityGeneration: generation), snapshot: snapshot,
                inventory: .init(revision: revision, arrangement: bag))
        }
        let original = context(generation: 1, revision: 8, bag: bag)
        #expect(settings.applyTransferredContext(original))
        bag.move("kinetics", to: 27)
        settings.saveInventoryArrangement(bag)
        #expect(settings.inventoryTransfer.writer == .watch)
        #expect(settings.inventoryTransfer.revision == 9)
        #expect(settings.applyTransferredContext(original))
        #expect(settings.inventoryArrangement == bag)
        let restored = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: true, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in storedProfile.map { .found($0) } ?? .missing },
            watchProfileWriter: { storedProfile = $0; return 0 })
        #expect(restored.inventoryArrangement == bag)
        let outgoing = try #require(restored.savedInventoryWatchApplicationContext)
        let outgoingData = try #require(outgoing["watchInventoryArrangement"] as? Data)
        let envelope = try JSONDecoder().decode(InventoryArrangementWatchTransfer.self, from: outgoingData)
        #expect(envelope.companionGeneration == 1)
        #expect(envelope.inventory.arrangement == bag)
        // Returning to the same account under a fresh connection generation
        // must accept the phone's current layout, even at a lower revision.
        var resetBag = InventoryArrangement()
        resetBag.reconcile(availableIDs: ["kinetics", "weapon"])
        let fresh = context(generation: 2, revision: 1, bag: resetBag)
        #expect(restored.applyTransferredContext(fresh))
        #expect(restored.inventoryArrangement == resetBag)
        #expect(restored.savedInventoryWatchApplicationContext == nil)
        #expect(!restored.applyTransferredContext(original))
        #expect(restored.inventoryArrangement == resetBag)
    }

    @Test("What the iPhone has just given a space stays on show until the bag has been read after that")
    func aNewLayoutIsNotJudgedByAnOlderBagRead() async throws {
        let suite = "WatchInventorySyncTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        // One snapshot for every delivery: a second one of the same revision is a conflict, and the Watch refuses it.
        let snapshot = RecoveryEnergyDeviceSnapshot.initial()
        func layoutArrives(_ revision: Int64, _ ids: [String]) -> Bool {
            var layout = InventoryArrangement()
            layout.reconcile(availableIDs: ids)
            return settings.applyTransferredContext(.init(configuration: .init(
                serverURL: "https://inventory-fixture.invalid", readKey: "account-a", notificationWriteKey: "",
                connectivityGeneration: 4), snapshot: snapshot, inventory: .init(revision: revision, arrangement: layout)))
        }
        #expect(layoutArrives(1, ["bag:lamp_lesser"]))
        let bag = WatchBagReadModel(settings: settings, rootURL: root, request: { _, _ in .init(stacks: [], worn: [], coins: 0) })
        let equipment = WatchEquipmentReadModel(settings: settings, rootURL: root)
        let page = WatchInventoryScreen(model: equipment,
            skills: .preview(kineticsBalance: 250), settings: settings, bag: bag,
            gear: .init(settings: settings, actions: .init(settings: settings), equipment: equipment, bag: bag),
            lampRitual: .init(settings: settings, defaults: defaults) { _ in .unanswered }, refresh: {})
        #expect(page.slots.compactMap { $0 } == ["bag:lamp_lesser"])
        await bag.refresh()
        #expect(page.slots.compactMap { $0 }.isEmpty, "The lamp has been used up.")

        #expect(layoutArrives(2, ["bag:lamp_lesser", "bag:bread"]))
        #expect(page.slots.compactMap { $0 } == ["bag:lamp_lesser", "bag:bread"])
        let arrived = settings.inventoryCompanionAcceptedAt
        await bag.refresh()
        #expect(page.slots.compactMap { $0 }.isEmpty)
        #expect(layoutArrives(2, ["bag:lamp_lesser", "bag:bread"]))
        #expect(settings.inventoryCompanionAcceptedAt == arrived, "The same one again is no news.")
        #expect(page.slots.compactMap { $0 }.isEmpty)
    }

    @Test func phoneWinsConcurrentRevisionAndDuplicateDeliveryDoesNotPublishAgain() throws {
        let suite = "WatchInventorySyncTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics"])
        var transfer = WatchConnectionTransfer(configuration: .init(serverURL: "https://inventory-fixture.invalid",
            readKey: "account-a", notificationWriteKey: "", connectivityGeneration: 4), snapshot: .initial(),
            inventory: .init(revision: 1, arrangement: bag))
        #expect(settings.applyTransferredContext(transfer))
        bag.move("kinetics", to: 27)
        settings.saveInventoryArrangement(bag)
        bag.move("kinetics", to: 12)
        transfer.inventory = .init(revision: 2, arrangement: bag, writer: .phone)
        #expect(settings.applyTransferredContext(transfer))
        #expect(settings.inventoryArrangement == bag)
        let revision = settings.inventoryArrangementRevision
        #expect(settings.applyTransferredContext(transfer))
        #expect(settings.inventoryArrangementRevision == revision)
        #expect(settings.savedInventoryWatchApplicationContext == nil)
    }
}
