import Foundation
import IronroadCore
import SwiftUI
import XCTest
@testable import Ironroad

/// The Log's Collections tab used to be two links, and showed nothing unless
/// both stores were there (app audit, F45). It is now one screen whose two
/// sections stand on their own.
@MainActor
final class PhoneLogCollectionsTests: XCTestCase {
    func testAMissingPetStoreLeavesTheItemsAndSaysSoInItsOwnSection() async throws {
        try ReleaseCheck.leavesOut("reads the words of Collections in the Log")
        let items = itemLog(ControlledWorkoutRead(Self.items))
        await items.refresh()
        let text = try await collections(itemLog: items, pets: nil, name: "collections-without-pets") {
            $0.contains("be shown here yet")
        }
        XCTAssertTrue(text.contains("item collection"), text)
        XCTAssertTrue(text.contains("collected") && text.contains("lesser lamp"), "The items must be on the tab itself. \(text)")
        XCTAssertTrue(text.contains("your pets") && text.contains("be shown here yet"), text)
        XCTAssertFalse(text.contains("try again"), "A second try cannot bring a missing store back. \(text)")
    }

    func testAMissingItemLogLeavesThePetsAndSaysSoInItsOwnSection() async throws {
        try ReleaseCheck.leavesOut("reads the words of Collections in the Log")
        let pets = petStore(ControlledWorkoutRead(Self.pets))
        await pets.refresh()
        let text = try await collections(itemLog: nil, pets: pets, name: "collections-without-items") {
            $0.contains("be shown here yet") && $0.contains("back pet")
        }
        XCTAssertTrue(text.contains("your item collection") && text.contains("be shown here yet"), text)
        XCTAssertTrue(text.contains("back pet"), "The pets must be on the tab itself. \(text)")
        XCTAssertFalse(text.contains("try again"), text)
    }

    func testAFailedItemLogOffersToTryAgainAndLeavesThePetsAlone() async throws {
        try ReleaseCheck.leavesOut("reads the words of Collections in the Log")
        let failing = ControlledWorkoutRead(Self.items)
        await failing.fail(.transport)
        let items = itemLog(failing), pets = petStore(ControlledWorkoutRead(Self.pets))
        await items.refresh()
        await pets.refresh()
        let text = try await collections(itemLog: items, pets: pets, name: "collections-items-failed") {
            $0.contains("be loaded") && $0.contains("back pet")
        }
        XCTAssertTrue(text.contains("your item log") && text.contains("be loaded"), text)
        // Once in the message, and once on the button beneath it.
        XCTAssertEqual(text.components(separatedBy: "try again").count - 1, 2, text)
        XCTAssertTrue(text.contains("back pet"), "A failed item log must not take the pets with it. \(text)")
    }

    func testTheCollectionsTabShowsWhenEitherStoreExists() async throws {
        try ReleaseCheck.leavesOut("reads the words of Collections in the Log")
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let items = itemLog(ControlledWorkoutRead(Self.items)), pets = petStore(ControlledWorkoutRead(Self.pets))
        for (itemLog, petStore) in [(items, nil), (nil, pets), (nil, nil)] as [(PhoneItemLogStore?, PhonePetStore?)] {
            let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
                unseenOutcomeCount: 0, openOutcomeInbox: {},
                viewModel: fixture.history(api: ControlledWorkoutRead(workoutHistoryFixture())),
                pets: petStore, itemLog: itemLog).environment(\.isPhoneShellOverlay, true))
            defer { host.close() }
            let expected = itemLog != nil || petStore != nil
            let text = try await host.renderedText(test: self, name: "log-tabs-\(itemLog != nil)-\(petStore != nil)") {
                $0.contains("lifts") && $0.contains("collections") == expected
            }
            XCTAssertTrue(text.contains("lifts"), text)
            XCTAssertEqual(text.contains("collections"), expected, text)
        }
    }

    /// The shell keeps the Log mounted behind the other tabs, where a claimed
    /// tier, a visitor's gift or a new pet can change what Collections holds.
    func testCollectionsReadsAgainEachTimeThePlayerComesBackToTheLog() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let items = ControlledWorkoutRead(Self.items), pets = ControlledWorkoutRead(Self.pets)
        let shell = LogTabState()
        let host = try WorkoutViewHost(LogTabHost(shell: shell, settings: fixture.settings,
            model: fixture.history(api: ControlledWorkoutRead(workoutHistoryFixture())),
            pets: petStore(pets), itemLog: itemLog(items)))
        defer { host.close() }
        try await items.waitForCalls(1)
        try await pets.waitForCalls(1)
        for visit in 2...3 {
            try await shell.show(false)
            try await shell.show(true)
            try await items.waitForCalls(visit)
            try await pets.waitForCalls(visit)
        }
        let reads = await items.calls
        XCTAssertEqual(reads, 3, "Leaving the Log asks for nothing.")
    }

    private func collections(itemLog: PhoneItemLogStore?, pets: PhonePetStore?, name: String,
                             until condition: (String) -> Bool) async throws -> String {
        let host = try WorkoutViewHost(ScrollView {
            PhoneLogCollections(itemLog: itemLog, pets: pets, open: { _ in }).padding(12)
        }.background(IronroadStyle.background).preferredColorScheme(.dark))
        defer { host.close() }
        return try await host.renderedText(test: self, name: name, until: condition)
    }

    private func itemLog(_ api: ControlledWorkoutRead<ItemLogPayload>) -> PhoneItemLogStore {
        PhoneItemLogStore(settings: settings(), cache: .init(kind: "collections-test", rootURL: root("items"),
                                                             validate: ReadPayloadValidation.itemLog),
                          fetchItemLog: { _, _ in try await api.read() })
    }

    private func petStore(_ api: ControlledWorkoutRead<SkillPetsPayload>) -> PhonePetStore {
        PhonePetStore(settings: settings(), skills: nil,
                      cache: .init(kind: "collections-test", rootURL: root("pets"), validate: { try PetCollection.validate($0) }),
                      fetchPets: { _, _ in try await api.read() })
    }

    private func settings() -> ConnectionSettings {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://collections.example.test"
        settings.readKey = "account-a"
        return settings
    }

    private func root(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("collections-\(name)-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// Small enough for both sections to sit on one screen.
    private static let items = ItemLogPayload(obtainedCount: 1, totalCount: 2, groups: [
        .init(group: .workouts, name: "Workouts", obtainedCount: 1, totalCount: 2, entries: [
            .init(id: "lamp_lesser", name: "Lesser Lamp", assetName: "", obtained: true, timesFound: 2),
            .init(id: "fragment_iron_frame", name: "Iron Frame Fragment", assetName: "", obtained: false, timesFound: 0)
        ])
    ])

    private static let pets = SkillPetsPayload(pets: [
        .init(skill: Skill.back.rawValue, owned: true, acquiredAt: Date(timeIntervalSince1970: 1_788_000_000),
              sourceWorkoutID: "w-back", cumulativeProbability: 0.4)
    ], owned: 1)
}

/// Which side of the shell the Log is on, and the last one it has drawn.
@MainActor
private final class LogTabState: ObservableObject {
    @Published private(set) var isActive = true
    fileprivate var drawn = true

    func show(_ active: Bool) async throws {
        isActive = active
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while drawn != active {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

private struct LogTabHost: View {
    @ObservedObject var shell: LogTabState
    let settings: ConnectionSettings
    let model: PhoneAdventureLogViewModel
    let pets: PhonePetStore
    let itemLog: PhoneItemLogStore

    var body: some View {
        PhoneAdventureLogScreen(settings: settings, unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model,
                                pets: pets, itemLog: itemLog, isActive: shell.isActive, initialTab: .collections)
            .onChange(of: shell.isActive) { _, active in shell.drawn = active }
    }
}
