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

    @Test func watchMovesPersistOnlyForCommittedPhoneAccountAndGeneration() throws {
        let suite = "InventoryConnectionTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        #expect(settings.save(serverURLString: "https://inventory-fixture.test", readKey: "account-a"))
        let scope = ReadRequestIdentity.current(settings).scope
        let context = try #require(settings.savedWatchApplicationContext)
        let generation = try #require(WatchConnectionTransfer.parse(context)).configuration.connectivityGeneration
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics", "weapon"])
        bag.move("kinetics", to: 27)
        let envelope = InventoryArrangementWatchTransfer(scope: scope, companionGeneration: generation,
            inventory: .init(revision: 5, arrangement: bag, writer: .watch))
        #expect(settings.applyInventoryTransferFromWatch(envelope))
        #expect(settings.inventoryArrangement == bag)
        let firstReceipt = try #require(settings.inventoryCompanionAcceptedAt)
        let revision = settings.inventoryArrangementRevision
        #expect(!settings.applyInventoryTransferFromWatch(envelope))
        #expect(settings.inventoryArrangementRevision == revision)
        #expect(settings.inventoryCompanionAcceptedAt == firstReceipt)
        // A Settings draft must neither authorize nor receive an incoming layout.
        settings.readKey = "draft-account"
        var moved = bag
        moved.move("weapon", to: 26)
        let newer = InventoryArrangementWatchTransfer(scope: scope, companionGeneration: generation,
            inventory: .init(revision: 6, arrangement: moved, writer: .watch))
        #expect(settings.applyInventoryTransferFromWatch(newer))
        #expect(settings.inventoryArrangement.slots.allSatisfy { $0 == nil })
        let draftScope = ReadRequestIdentity.current(settings).scope
        #expect(!settings.applyInventoryTransferFromWatch(.init(scope: draftScope, companionGeneration: generation,
            inventory: .init(revision: 99, arrangement: bag, writer: .watch))))
        settings.readKey = "account-a"
        #expect(settings.inventoryArrangement == moved)
        let savedContext = try #require(settings.savedWatchApplicationContext)
        let savedTransfer = try #require(WatchConnectionTransfer.parse(savedContext))
        #expect(savedTransfer.inventory == newer.inventory)
        let restored = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        restored.serverURLString = settings.serverURLString
        restored.readKey = "account-a"
        #expect(restored.inventoryTransfer == newer.inventory)
        let receipt = try #require(settings.inventoryCompanionAcceptedAt)
        #expect(restored.inventoryCompanionAcceptedAt == receipt)
        var localMove = moved
        localMove.move("kinetics", to: 25)
        restored.saveInventoryArrangement(localMove)
        #expect(restored.inventoryCompanionAcceptedAt == receipt)
        restored.saveInventoryArrangement(moved)
        let finalLayout = settings.inventoryTransfer
        #expect(settings.save(serverURLString: "https://inventory-fixture.test", readKey: "account-b"))
        #expect(settings.inventoryCompanionAcceptedAt == nil)
        #expect(!settings.applyInventoryTransferFromWatch(newer))
        #expect(settings.save(serverURLString: "https://inventory-fixture.test", readKey: "account-a"))
        #expect(!settings.applyInventoryTransferFromWatch(newer))
        #expect(settings.inventoryTransfer == finalLayout)
        #expect(settings.inventoryCompanionAcceptedAt == receipt)
    }

    @Test func simultaneousPhoneMoveWinsTieAndLaterWatchMoveStillApplies() throws {
        let suite = "InventoryConnectionTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in 0 })
        #expect(settings.save(serverURLString: "https://inventory-fixture.test", readKey: "account-a"))
        let savedContext = try #require(settings.savedWatchApplicationContext)
        let transfer = try #require(WatchConnectionTransfer.parse(savedContext))
        let generation = transfer.configuration.connectivityGeneration
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["kinetics"])
        settings.saveInventoryArrangement(bag)
        let phone = settings.inventoryTransfer
        bag.move("kinetics", to: 27)
        let scope = ReadRequestIdentity.current(settings).scope
        #expect(!settings.applyInventoryTransferFromWatch(.init(scope: scope, companionGeneration: generation,
            inventory: .init(revision: phone.revision, arrangement: bag, writer: .watch))))
        #expect(settings.inventoryTransfer == phone)
        #expect(settings.applyInventoryTransferFromWatch(.init(scope: scope, companionGeneration: generation,
            inventory: .init(revision: phone.revision + 1, arrangement: bag, writer: .watch))))
        #expect(settings.inventoryArrangement == bag)
    }

}
