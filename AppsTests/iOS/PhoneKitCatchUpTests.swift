import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

/// The Watch opens boxes, rubs lamps and changes gear by itself, so a page left
/// open on the iPhone cannot wait to be left and opened again.
@MainActor
@Suite("Inventory and Equipment catch up while they are open", .serialized, .timeLimit(.minutes(2)))
struct PhoneKitCatchUpTests {
    @Test("What the Watch changed shows after the next pass, on a page left open",
          arguments: [ShellDestination.inventory, .wornEquipment])
    func anOpenPageCatchesUp(page: ShellDestination) async throws {
        let bench = try CatchUpBench(page: page)
        defer { bench.close() }
        try await bench.finishPass(1)
        try await bench.wait { bench.bag.ready && bench.equipment.hasLoadedOnce }
        #expect(bench.bag.items.isEmpty && bench.equipment.equippedWeapon == nil)

        await bench.bagAPI.succeed(CatchUpBench.bootsOn)
        await bench.equipmentAPI.succeed(CatchUpBench.barbellOn)
        try await bench.finishPass(2)
        try await bench.wait { !bench.bag.worn.isEmpty && bench.equipment.equippedWeapon != nil }
        #expect(bench.bag.worn == [.feet: "wayfarer_boots"])
    }

    @Test("A casket opened on the Watch leaves an open Inventory")
    func anOpenedCasketLeavesInventory() async throws {
        let bench = try CatchUpBench(page: .inventory)
        defer { bench.close() }
        try await bench.finishPass(1)
        try await bench.wait { bench.clueScrolls.bag.entries.count == 1 }

        await bench.dropsAPI.succeed(CatchUpBench.casket(.opened))
        try await bench.finishPass(2)
        try await bench.wait { bench.clueScrolls.bag.entries.isEmpty }
    }

    /// The next pass may be half a minute away, and a page opened from inside the app comes with none.
    @Test("Equipment opened after the Watch changed the gear reads it at once")
    func openingEquipmentReadsIt() async throws {
        let bench = try CatchUpBench(page: .home)
        defer { bench.close() }
        try await bench.finishPass(1)
        await bench.bagAPI.succeed(CatchUpBench.bootsOn)
        await bench.equipmentAPI.succeed(CatchUpBench.barbellOn)
        bench.shown.page = .wornEquipment
        try await bench.wait { !bench.bag.worn.isEmpty && bench.equipment.equippedWeapon != nil }
        // Left and opened again, it reads again. Inventory reads for itself when it opens.
        bench.shown.page = .inventory
        try await bench.settle()
        #expect(await bench.bagAPI.calls == 1)
        bench.shown.page = .wornEquipment
        try await bench.bagAPI.waitForCalls(2)
        try await bench.equipmentAPI.waitForCalls(2)
    }

    @Test("With the app not on screen, opening a page reads nothing")
    func openingWhileInactiveReadsNothing() async throws {
        let bench = try CatchUpBench(page: .home)
        defer { bench.close() }
        bench.shown.page = .wornEquipment
        try await bench.settle()
        #expect(await bench.bagAPI.calls == 0)
        #expect(await bench.equipmentAPI.calls == 0)
    }

    @Test("Nothing is read for another page, and Equipment has no scrolls to read")
    func otherPagesReadNothing() async throws {
        let bench = try CatchUpBench(page: .home)
        defer { bench.close() }
        try await bench.finishPass(1)
        bench.shown.page = nil
        try await bench.finishPass(2)
        #expect(await bench.bagAPI.calls == 0)
        #expect(await bench.equipmentAPI.calls == 0)
        bench.shown.page = .wornEquipment
        try await bench.wait { bench.bag.ready && bench.equipment.hasLoadedOnce }
        try await bench.finishPass(3)
        try await bench.bagAPI.waitForCalls(2)
        try await bench.equipmentAPI.waitForCalls(2)

        // One read each when it opened, and one for the last of the three passes.
        #expect(await bench.bagAPI.calls == 2)
        #expect(await bench.equipmentAPI.calls == 2)
        #expect(await bench.questsAPI.calls == 0)
    }

    @Test("A bag that is slow to answer holds up no pass")
    func aSlowBagHoldsUpNothing() async throws {
        let bench = try CatchUpBench(page: .inventory)
        defer { bench.close() }
        await bench.bagAPI.holdNext()
        try await bench.finishPass(1)
        try await bench.bagAPI.waitForCalls(1)
        try await bench.finishPass(2)
        #expect(bench.coordinator.nextRefreshDelay == .seconds(15))
        await bench.bagAPI.releaseAll()
    }

    @Test("The app itself reads again for the page it has open, and for no other",
          .notBeforeARelease("draws the whole app three times; the fast tests here say when it reads again"),
          arguments: [ShellDestination.inventory, .wornEquipment, .home])
    func theShellSaysWhichPageIsOpen(page: ShellDestination) async throws {
        let fixture = try WorkoutRefreshFixture()
        defer { fixture.close() }
        let settings = fixture.reads.settings
        let equipmentAPI = ControlledWorkoutRead(EquipmentStatePayload.empty)
        let host = try WorkoutViewHost(PhoneRootScreen(
            viewModel: fixture.coordinator.skills, settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings,
                persistence: RecoveryEnergyPersistence(rootOverride: fixture.reads.directory.appendingPathComponent("energy")),
                permitsRefresh: { false }),
            notifications: PhoneNotificationCoordinator(center: PhoneNotificationCenterFake(state: .denied),
                application: PhoneRemoteApplicationFake(),
                installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
                environmentProvider: { nil }, appVersion: "catch-up-test", inbox: fixture.inbox),
            lampSpends: PhoneLampSpendBook(settings: settings), workoutCoordinator: fixture.coordinator,
            initialDestination: page,
            equipment: PhoneEquipmentViewModel(settings: settings, request: { _, _ in try await equipmentAPI.read() }))
            .environment(\.scenePhase, .active))
        defer { host.close() }
        try await fixture.clock.waitForSleeps(1)
        // Opening the app reads the gear whatever page is open.
        try await equipmentAPI.waitForCalls(1)
        try await Task.sleep(for: .seconds(1))
        let expected = await equipmentAPI.calls + (page == .home ? 0 : 1)

        await fixture.clock.advance()
        try await fixture.clock.waitForSleeps(2)
        try await equipmentAPI.waitForCalls(expected)
        try await Task.sleep(for: .seconds(1))
        #expect(await equipmentAPI.calls == expected)
    }
}

/// The two pages' stores and the refresh coordinator, with a page around them
/// that does nothing but catch up.
@MainActor
private final class CatchUpBench {
    final class Shown: ObservableObject {
        @Published var page: ShellDestination?
        /// The page on the screen, which follows `page` a moment later.
        var drawn: ShellDestination??
        init(_ page: ShellDestination?) { self.page = page }
    }

    static let bootsOn = BagPayload(stacks: [.init(itemID: "wayfarer_boots", quantity: 1)],
                                    worn: [.init(slot: "feet", itemID: "wayfarer_boots")], coins: 0)
    static let barbellOn = EquipmentStatePayload(items: [
        .init(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1", acquiredAt: date, isEquipped: true),
    ])
    static func casket(_ state: SessionDropBundleState) -> SessionDropsPayload {
        .init(bundles: [.init(workoutID: "w-1", occurredAt: date, state: state,
                              items: [.init(itemID: "lamp_lesser", quantity: 1)])], fragmentSets: [])
    }
    private static let date = Date(timeIntervalSince1970: 1_800_000_000)

    let shown: Shown
    let bagAPI = ControlledWorkoutRead(BagPayload(stacks: [], worn: [], coins: 0))
    let equipmentAPI = ControlledWorkoutRead(EquipmentStatePayload.empty)
    let questsAPI = ControlledWorkoutRead(QuestsPayload(active: [], completed: [
        ClueScrollPayload(id: "7", template: "sets_above_intensity", conditionText: "Three sets above 85%",
            skill: "chest", target: 3, progress: 3, issuedAt: date, completedAt: date, completedWorkoutID: "w-1",
            reward: [.init(itemID: "lamp_lesser", quantity: 1)]),
    ]))
    let dropsAPI = ControlledWorkoutRead(casket(.unopened))
    let bag: PhoneBagStore
    let equipment: PhoneEquipmentViewModel
    let clueScrolls: PhoneClueScrollStore
    var coordinator: PhoneWorkoutRefreshCoordinator { fixture.coordinator }
    private let fixture: WorkoutRefreshFixture
    private let host: WorkoutViewHost

    init(page: ShellDestination?) throws {
        let fixture = try WorkoutRefreshFixture()
        self.fixture = fixture
        shown = Shown(page)
        let settings = fixture.reads.settings
        let (bagAPI, equipmentAPI, questsAPI, dropsAPI) = (bagAPI, equipmentAPI, questsAPI, dropsAPI)
        bag = PhoneBagStore(settings: settings,
            cache: .init(kind: "bag-test", rootURL: fixture.reads.directory) { _ = try BagInventoryProjection.rows($0) },
            fetchBag: { _, _ in try await bagAPI.read() })
        equipment = PhoneEquipmentViewModel(settings: settings, request: { _, _ in try await equipmentAPI.read() })
        clueScrolls = PhoneClueScrollStore(settings: settings, fetchQuests: { _, _ in try await questsAPI.read() },
                                           fetchDrops: { _, _ in try await dropsAPI.read() })
        host = try WorkoutViewHost(Page(shown: shown, coordinator: fixture.coordinator, bag: bag,
                                        equipment: equipment, clueScrolls: clueScrolls))
    }

    /// Runs the coordinator's next pass to its end, with the page on the screen.
    func finishPass(_ number: Int) async throws {
        try await wait { shown.drawn == .some(shown.page) }
        if number == 1 { coordinator.setActive(true) } else { await fixture.clock.advance() }
        try await fixture.clock.waitForSleeps(number)
    }

    /// Once the page is on the screen, and anything it began has had its turn.
    func settle() async throws {
        try await wait { shown.drawn == .some(shown.page) }
        try await Task.sleep(for: .milliseconds(300))
    }

    func wait(for arrived: () -> Bool) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while !arrived() {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func close() {
        host.close()
        fixture.close()
    }

    private struct Page: View {
        @ObservedObject var shown: Shown
        let coordinator: PhoneWorkoutRefreshCoordinator
        let bag: PhoneBagStore
        let equipment: PhoneEquipmentViewModel
        let clueScrolls: PhoneClueScrollStore

        var body: some View {
            Color.clear
                .modifier(PhoneKitCatchUp(page: shown.page, coordinator: coordinator, bag: bag,
                                          equipment: equipment, clueScrolls: clueScrolls))
                .onChange(of: shown.page, initial: true) { _, page in shown.drawn = page }
        }
    }
}
