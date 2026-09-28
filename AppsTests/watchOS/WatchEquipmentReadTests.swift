import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch equipment reads", .serialized)
struct WatchEquipmentReadTests {
    @Test("Inventory and worn items are the same server-owned read without app-write credentials")
    func canonicalOwnedAndWornItemsShareRead() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let requests = EquipmentRequestRecorder()
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await requests.record(url, key); return equipmentFixture(equipped: true) })
        #expect(!model.hasLoadedOnce)
        await model.refresh()
        #expect(model.state == equipmentFixture(equipped: true))
        #expect(model.items == model.equippedItems)
        #expect(model.item(copyID: equipmentFixtureCopyID)?.item.xpBoosts == EquipmentCatalog.ironboundBarbell.xpBoosts)
        #expect(model.failure == nil)
        #expect(await requests.values() == ["https://equipment-a.invalid|equipment-read-a"])
        #expect(fixture.settings.appWriteKey.isEmpty)
    }

    @Test("A successful equipment read survives offline reconstruction with its original timestamp")
    func cacheSurvivesOfflineRelaunch() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let updated = Date(timeIntervalSince1970: 1_800_000_000)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            now: { updated }, request: { _, _ in equipmentFixture(equipped: true) })
        await model.refresh()
        let restored = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        #expect(restored.state == model.state)
        await restored.refresh()
        #expect(restored.state == model.state)
        #expect(restored.lastSuccessfulUpdate == updated)
        #expect(restored.failure == .unavailable)
        #expect(restored.hasLoadedOnce)
    }

    @Test("An old account's held equipment read cannot populate the new account or either cache")
    func heldReadCannotCrossConnection() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let held = HeldEquipmentRead(equipmentFixture(equipped: true))
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await held.get() })
        let task = Task { await model.refresh() }
        try await held.waitUntilCalled()
        fixture.configure(host: "b")
        model.configurationDidChange()
        await held.release()
        await task.value
        #expect(model.state == nil)
        #expect(model.item(copyID: equipmentFixtureCopyID) == nil)
        #expect(model.failure == nil)
        #expect(!model.isLoading)
        let newAccount = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root)
        #expect(newAccount.state == nil)
        fixture.configure(host: "a")
        let oldAccount = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root)
        #expect(oldAccount.state == nil)
    }

    @Test("Leaving the Watch read owner retires publication and persistence even if transport returns")
    func cancelledOwnerCannotSaveLateRead() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let held = HeldEquipmentRead(equipmentFixture(equipped: true))
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await held.get() })
        let task = Task { await model.refresh() }
        try await held.waitUntilCalled()
        model.cancelRefresh()
        await held.release()
        await task.value
        #expect(model.state == nil)
        #expect(!model.isLoading)
        #expect(WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root).state == nil)
    }

    @Test("A replacement same-account read stays current after the older equipped result completes")
    func newerReadWinsAndSurvivesRelaunch() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let reads = ReplacingEquipmentRead()
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await reads.get() })
        let old = Task { await model.refresh() }
        try await reads.waitUntilFirstRead()
        await model.refresh()
        #expect(model.state == equipmentFixture(equipped: false))
        await reads.releaseFirst()
        await old.value
        #expect(model.state == equipmentFixture(equipped: false))
        #expect(model.equippedItems.isEmpty)
        let restored = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root)
        #expect(restored.state == equipmentFixture(equipped: false))
    }

    @Test("Malformed ownership and catalog effects cannot replace the last successful equipment state")
    func malformedPayloadPreservesSavedFacts() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let item = equipmentFixture(equipped: true).items[0]
        let changedEffect = EquipmentItemDefinition(id: item.item.id, name: item.item.name, lore: item.item.lore,
            slot: item.item.slot, rarity: item.item.rarity, assetName: item.item.assetName,
            xpBoosts: [.init(skill: .chest, exerciseTag: "barbell", multiplierNumerator: 200, multiplierDenominator: 0)])
        let invalid: [EquipmentStatePayload] = [
            .init(items: [item, item]),
            .init(items: [.init(item: item.item, sourceWorkoutID: " ", acquiredAt: item.acquiredAt, isEquipped: true)]),
            .init(items: [.init(item: item.item, sourceWorkoutID: item.sourceWorkoutID,
                               acquiredAt: Date(timeIntervalSince1970: .infinity), isEquipped: true)]),
            .init(items: [.init(item: changedEffect, sourceWorkoutID: item.sourceWorkoutID,
                               acquiredAt: item.acquiredAt, isEquipped: true)])
        ]
        let values = EquipmentReadSequence([equipmentFixture(equipped: true)] + invalid)
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await values.next() })
        await model.refresh()
        for _ in invalid {
            await model.refresh()
            #expect(model.state == equipmentFixture(equipped: true))
            #expect(model.failure == .invalidResponse)
            #expect(WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root).state == equipmentFixture(equipped: true))
        }
    }

    @Test("No successful response is distinguished from a genuinely empty inventory")
    func unavailableDoesNotClaimEmptyInventory() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let values = EquipmentReadSequence([.empty])
        let unavailable = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        await unavailable.refresh()
        #expect(!unavailable.hasLoadedOnce)
        #expect(unavailable.state == nil)
        #expect(unavailable.failure == .unavailable)
        let empty = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await values.next() })
        await empty.refresh()
        #expect(empty.hasLoadedOnce)
        #expect(empty.state == .empty)
        #expect(empty.failure == nil)
    }

    @Test("First gear demand reads through the existing hub and joins its later cadence")
    func firstDemandUsesSharedHubCadence() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let recorder = EquipmentRequestRecorder()
        let equipment = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await recorder.record(url, key); return equipmentFixture(equipped: true) })
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        let api = WatchOutcomeAPIFake()
        coordinator.configure(settings: fixture.settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        let hub = WatchWorkoutHub(settings: fixture.settings, notifications: coordinator,
            skills: .init(settings: fixture.settings, cache: .skills(rootURL: fixture.root),
                          request: { _, _ in payload }),
            history: .init(settings: fixture.settings, cache: .history(rootURL: fixture.root),
                           request: { _, _ in .init(workouts: []) }),
            source: .init(settings: fixture.settings, cache: .syncStatus(rootURL: fixture.root),
                          validate: ReadPayloadValidation.syncStatus,
                          request: { _, _ in .init(configured: false) }),
            results: .init(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in page }),
            equipment: equipment, sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        hub.setActive(true)
        defer { hub.setActive(false) }
        await hub.refresh()
        #expect(await recorder.values().isEmpty)
        await hub.refreshEquipment()
        #expect(equipment.state == equipmentFixture(equipped: true))
        #expect(await recorder.values().count == 1)
        await hub.refresh()
        #expect(await recorder.values().count == 2)
        hub.setActive(false)
        await hub.refreshEquipment()
        #expect(await recorder.values().count == 2)
    }

    @Test("Export actual server-backed item presentation for small, wide and large-text Watch review")
    func exportEquipmentPresentation() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            request: { _, _ in equipmentFixture(equipped: true) })
        await model.refresh()
        let item = try #require(model.item(copyID: equipmentFixtureCopyID))
        for (name, width, size): (String, CGFloat, DynamicTypeSize) in [
            ("small", 162, .medium), ("wide", 198, .medium), ("large-text", 162, .accessibility1)
        ] {
            try export(WatchEquipmentItemFacts(item: item).environment(\.dynamicTypeSize, size),
                       width: width, name: "watch-equipment-detail-\(name).png")
            try export(VStack(spacing: 7) {
                WatchEquipmentCollectionContent(model: model, showsWorn: false, refresh: {})
            }.environment(\.dynamicTypeSize, size), width: width, name: "watch-inventory-\(name).png")
        }
    }

    private func export<Content: View>(_ content: Content, width: CGFloat, name: String) throws {
        // These are real production components with controlled catalog facts.
        // Native routes/scrolling and live account contents are separate proof.
        let renderer = ImageRenderer(content: content.padding(2).frame(width: width)
            .background(WatchWorkoutStyle.background).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

/// `WatchBagReadModel` (`sh-watch-bag-stack-art`): the read `WatchBagArt` needs
/// for a stack's held count. A thin wrapper over the same `WatchScopedRead`
/// `WatchEquipmentReadModel` uses, so this covers its own validation and the
/// hub's demand-gated cadence rather than re-proving `WatchScopedRead` itself
/// (already exercised above).
@MainActor
@Suite("Watch bag reads", .serialized)
struct WatchBagReadTests {
    @Test("A held stack's quantity resolves after refresh; an item never held resolves to nil, never zero")
    func quantityResolvesAfterRefresh() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [.init(itemID: "lamp_lesser", quantity: 3)], worn: [], coins: 0) })
        #expect(!model.hasLoadedOnce)
        #expect(model.quantity(for: "lamp_lesser") == nil)
        await model.refresh()
        #expect(model.hasLoadedOnce)
        #expect(model.quantity(for: "lamp_lesser") == 3)
        #expect(model.quantity(for: "lamp_standard") == nil)
    }

    @Test("A successful bag read survives offline reconstruction")
    func cacheSurvivesOfflineRelaunch() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let model = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in .init(stacks: [.init(itemID: "fragment_iron_frame", quantity: 2)], worn: [], coins: 0) })
        await model.refresh()
        let restored = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in throw SkillsAPIError.transport })
        #expect(restored.quantity(for: "fragment_iron_frame") == 2)
        await restored.refresh()
        #expect(restored.quantity(for: "fragment_iron_frame") == 2)
    }

    @Test("A malformed bag payload (a duplicated item id) cannot replace the last successful stacks")
    func malformedPayloadPreservesSavedFacts() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let values = EquipmentBagSequence([
            .init(stacks: [.init(itemID: "lamp_lesser", quantity: 1)], worn: [], coins: 0),
            .init(stacks: [.init(itemID: "lamp_lesser", quantity: 1), .init(itemID: "lamp_lesser", quantity: 1)], worn: [], coins: 0)
        ])
        let model = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { _, _ in await values.next() })
        await model.refresh()
        #expect(model.quantity(for: "lamp_lesser") == 1)
        await model.refresh()
        #expect(model.quantity(for: "lamp_lesser") == 1)
    }

    @Test("Inventory's bag demand reads through the existing hub and joins equipment's own cadence")
    func inventoryDemandRefreshesBagAlongsideEquipment() async throws {
        let fixture = EquipmentReadFixture()
        defer { fixture.clean() }
        let equipmentRecorder = EquipmentRequestRecorder()
        let bagRecorder = EquipmentRequestRecorder()
        let equipment = WatchEquipmentReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await equipmentRecorder.record(url, key); return equipmentFixture(equipped: true) })
        let bag = WatchBagReadModel(settings: fixture.settings, rootURL: fixture.root,
            request: { url, key in await bagRecorder.record(url, key); return .empty })
        let coordinator = WatchNotificationCoordinator(center: WatchNotificationCenterFake(state: .denied),
            application: WatchRemoteApplicationFake(), haptics: WatchHapticFake(),
            installation: .init(platform: .watchos, storage: WatchMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "test", receiptStorage: .memory())
        let api = WatchOutcomeAPIFake()
        coordinator.configure(settings: fixture.settings, clientFactory: { _, _, _ in api }, retryImmediately: false)
        let payload = SkillsPayload(skills: Skill.allCases.map {
            .init(skill: $0.rawValue, displayName: $0.displayName, level: 1, earnedXP: 0,
                  grantedXP: 0, totalXP: 0, xpToNextLevel: LevelCurve.xpToNextLevel(fromXP: 0), progress: 0)
        }, totalLevel: 15)
        let page = try APIJSONCoding.decode(WorkoutOutcomeListPayload.self,
            from: Data(#"{"schemaVersion":1,"items":[],"outcomes":[],"unseenCount":0,"hasMore":false}"#.utf8))
        let hub = WatchWorkoutHub(settings: fixture.settings, notifications: coordinator,
            skills: .init(settings: fixture.settings, cache: .skills(rootURL: fixture.root),
                          request: { _, _ in payload }),
            history: .init(settings: fixture.settings, cache: .history(rootURL: fixture.root),
                           request: { _, _ in .init(workouts: []) }),
            source: .init(settings: fixture.settings, cache: .syncStatus(rootURL: fixture.root),
                          validate: ReadPayloadValidation.syncStatus,
                          request: { _, _ in .init(configured: false) }),
            results: .init(settings: fixture.settings, rootURL: fixture.root, request: { _, _ in page }),
            equipment: equipment, bag: bag, sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        hub.setActive(true)
        defer { hub.setActive(false) }
        await hub.refresh()
        #expect(await bagRecorder.values().isEmpty)
        await hub.refreshEquipment()
        #expect(await equipmentRecorder.values().count == 1)
        #expect(await bagRecorder.values().count == 1)
    }
}

private actor EquipmentBagSequence {
    private var values: [BagPayload]
    init(_ values: [BagPayload]) { self.values = values }
    func next() -> BagPayload { values.removeFirst() }
}

@MainActor
private struct EquipmentReadFixture {
    let settings: ConnectionSettings
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let suite = "watch-equipment-\(UUID().uuidString)"
    init() {
        settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!,
            activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil })
        configure(host: "a")
    }
    func configure(host: String) {
        // Exercise the read/hub boundary without writing a test profile to Keychain.
        settings.serverURLString = "https://equipment-\(host).invalid"
        settings.readKey = "equipment-read-\(host)"
        settings.notificationWriteKey = ""
    }
    func clean() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }
}

private let equipmentFixtureCopyID = "\(EquipmentItemID.ironboundBarbell.rawValue)@equipment-workout"

private func equipmentFixture(equipped: Bool) -> EquipmentStatePayload {
    .init(items: [.init(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "equipment-workout",
        acquiredAt: Date(timeIntervalSince1970: 1_799_000_000), isEquipped: equipped)])
}

private actor EquipmentRequestRecorder {
    private var requests: [String] = []
    func record(_ url: URL, _ key: String) { requests.append(url.absoluteString + "|" + key) }
    func values() -> [String] { requests }
}

private actor EquipmentReadSequence {
    private var values: [EquipmentStatePayload]
    init(_ values: [EquipmentStatePayload]) { self.values = values }
    func next() -> EquipmentStatePayload { values.removeFirst() }
}

private actor HeldEquipmentRead {
    private let value: EquipmentStatePayload
    private var continuation: CheckedContinuation<EquipmentStatePayload, Never>?
    init(_ value: EquipmentStatePayload) { self.value = value }
    func get() async -> EquipmentStatePayload { await withCheckedContinuation { continuation = $0 } }
    func release() { continuation?.resume(returning: value); continuation = nil }
    func waitUntilCalled() async throws {
        let deadline = Date().addingTimeInterval(5)
        while continuation == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(continuation != nil)
    }
}

private actor ReplacingEquipmentRead {
    private var calls = 0
    private var continuation: CheckedContinuation<EquipmentStatePayload, Never>?
    func get() async -> EquipmentStatePayload {
        calls += 1
        if calls == 1 { return await withCheckedContinuation { continuation = $0 } }
        return equipmentFixture(equipped: false)
    }
    func releaseFirst() { continuation?.resume(returning: equipmentFixture(equipped: true)); continuation = nil }
    func waitUntilFirstRead() async throws {
        let deadline = Date().addingTimeInterval(5)
        while continuation == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(continuation != nil)
    }
}
