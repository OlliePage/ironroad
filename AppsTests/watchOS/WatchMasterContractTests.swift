import Foundation
import IronroadCore
import Testing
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
