import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("Inventory connection persistence")
struct InventoryConnectionTests {
    @Test func layoutPersistsPerAccountWithoutChangingEquipmentOrWallet() throws {
        let suite = "InventoryConnectionTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        settings.serverURLString = "https://inventory-fixture.test"
        settings.readKey = "first-fixture-account"
        var arrangement = InventoryArrangement()
        arrangement.reconcile(availableIDs: ["kinetics", "ironbound-barbell"])
        arrangement.move("kinetics", to: 15)
        settings.saveInventoryArrangement(arrangement)
        #expect(settings.inventoryArrangement == arrangement)
        let revision = settings.inventoryTransfer.revision
        settings.saveInventoryArrangement(arrangement)
        #expect(settings.inventoryTransfer.revision == revision)
        settings.readKey = "second-fixture-account"
        #expect(settings.inventoryArrangement.slots.allSatisfy { $0 == nil })
        settings.readKey = "first-fixture-account"
        #expect(settings.inventoryArrangement == arrangement)
        let reconstructed = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        reconstructed.serverURLString = settings.serverURLString
        reconstructed.readKey = settings.readKey
        #expect(reconstructed.inventoryArrangement == arrangement)
    }

    @Test func optionalLayoutIsCompatibleWithOldCompanionsAndRejectsMalformedPositions() throws {
        var context = ConnectionSettings.watchApplicationContext(serverURL: "https://fixture.test",
            readKey: "fixture-read", notificationWriteKey: "fixture-notifications", connectivityGeneration: 7,
            recoveryEnergySnapshot: .initial())
        let old = try #require(WatchConnectionTransfer.parse(context))
        #expect(old.inventory == nil)
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics"])
        bag.move("kinetics", to: 27)
        let layout = InventoryArrangementTransfer(revision: 9, arrangement: bag)
        context["inventoryArrangement"] = try JSONEncoder().encode(layout)
        let new = try #require(WatchConnectionTransfer.parse(context))
        #expect(new.configuration == old.configuration)
        #expect(new.snapshot == old.snapshot)
        #expect(new.inventory == layout)
        context["inventoryArrangement"] = Data(#"{"revision":9,"arrangement":{"slots":["kinetics","kinetics"]}}"#.utf8)
        #expect(WatchConnectionTransfer.parse(context)?.inventory == nil)
        #expect(WatchConnectionTransfer.parse(context)?.configuration == old.configuration)
    }
}
