import Foundation
import IronroadCore
import SwiftUI
import Testing
import XCTest
@testable import Ironroad

@Suite("Workout log drops", .serialized)
@MainActor
struct WorkoutLogDropTests {
    @Test("A refresh puts each unopened drop on its own row, and only unopened ones")
    func refreshMatchesDropsToRows() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()))
        await model.refresh()
        #expect(model.workouts.map(\.id) == ["w-new", "w-old"])
        #expect(model.drops.unopened(for: "w-new")?.items == [.init(itemID: "lamp_lesser", quantity: 1)])
        #expect(model.drops.unopened(for: "w-old") == nil)
    }

    @Test("A failed drop read never fails the log and keeps the last known drops")
    func dropReadFailureIsQuiet() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let drops = ControlledWorkoutRead(dropListing())
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()), drops: drops)
        await model.refresh()
        await drops.fail(.server(status: 503))
        await model.refresh()
        #expect(model.errorMessage == nil)
        #expect(model.workouts.count == 2)
        #expect(model.drops.unopened(for: "w-new") != nil)
    }

    @Test("A malformed listing is ignored rather than shown")
    func malformedListingIsIgnored() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let duplicate = SessionDropsPayload(bundles: dropListing().bundles + dropListing().bundles, fragmentSets: [])
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(duplicate))
        await model.refresh()
        #expect(model.workouts.count == 2)
        #expect(model.drops.unopened(for: "w-new") == nil)
    }

    @Test("Opening sends the write key, removes the casket and presents what was inside")
    func openingPresentsTheItems() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let opener = DropOpenRecorder(.success(.init(workoutID: "w-new",
            items: [.init(itemID: "lamp_lesser", quantity: 1)], opened: true, duplicate: false)))
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()), opener: opener)
        await model.refresh()
        #expect(await model.openDrop(workoutID: "w-new"))
        #expect(await opener.calls == [.init(writeKey: "write-test-key", workoutID: "w-new")])
        #expect(model.drops.unopened(for: "w-new") == nil)
        #expect(model.openingDropIDs.isEmpty)
        #expect(model.openedDrop == .init(workoutID: "w-new", items: [.init(itemID: "lamp_lesser", quantity: 1)],
                                          alreadyOpened: false))
        #expect(model.dropErrorMessage == nil)
    }

    @Test("A failed open keeps the casket and explains why")
    func failedOpenKeepsTheCasket() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let expectations: [(SkillsAPIError, String)] = [
            (.conflict, WorkoutLogDropCopy.pending),
            (.server(status: 404), WorkoutLogDropCopy.missing),
            (.transport, WorkoutLogDropCopy.unavailable)
        ]
        for (error, message) in expectations {
            let opener = DropOpenRecorder(.failure(error))
            let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                        drops: ControlledWorkoutRead(dropListing()), opener: opener)
            await model.refresh()
            #expect(await model.openDrop(workoutID: "w-new") == false)
            #expect(model.drops.unopened(for: "w-new") != nil)
            #expect(model.openedDrop == nil)
            #expect(model.openingDropIDs.isEmpty)
            #expect(model.dropErrorMessage == message)
        }
    }

    @Test("Without the write key the drop stays shut and no request is sent")
    func openingNeedsTheWriteKey() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = ""
        let opener = DropOpenRecorder(.failure(.transport))
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()), opener: opener)
        await model.refresh()
        #expect(await model.openDrop(workoutID: "w-new") == false)
        #expect(await opener.calls.isEmpty)
        #expect(model.dropErrorMessage == WorkoutLogDropCopy.writeKeyMissing)
        #expect(model.drops.unopened(for: "w-new") != nil)
    }

    @Test("A listing read before the open cannot put the casket back")
    func staleListingCannotRestoreAnOpenedDrop() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let drops = ControlledWorkoutRead(dropListing())
        let opener = DropOpenRecorder(.success(.init(workoutID: "w-new",
            items: [.init(itemID: "lamp_lesser", quantity: 1)], opened: true, duplicate: false)))
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()), drops: drops, opener: opener)
        await model.refresh()
        await drops.holdNext()
        let stale = Task { await model.refresh() }
        try await drops.waitForCalls(2)
        #expect(await model.openDrop(workoutID: "w-new"))
        await drops.release(2)
        await stale.value
        #expect(model.drops.unopened(for: "w-new") == nil)
    }

    @Test("Changing account clears drops and any open result")
    func accountChangeClearsDrops() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let opener = DropOpenRecorder(.success(.init(workoutID: "w-new",
            items: [.init(itemID: "lamp_lesser", quantity: 1)], opened: true, duplicate: false)))
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(SessionDropsPayload(
                                        bundles: [dropBundle("w-new", .unopened), dropBundle("w-old", .unopened)],
                                        fragmentSets: [])), opener: opener)
        await model.refresh()
        #expect(await model.openDrop(workoutID: "w-new"))
        #expect(model.drops.unopened(for: "w-old") != nil)
        #expect(model.openedDrop != nil)
        fixture.settings.readKey = "another-account"
        model.configurationDidChange()
        #expect(model.drops.unopened(for: "w-old") == nil)
        #expect(model.openedDrop == nil)
    }
}

@MainActor
final class WorkoutLogDropPresentationTests: XCTestCase {
    func testUnopenedDropSitsOnItsRowWithoutNamingTheContents() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()))
        await model.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "workout-log-unopened-drop") {
            $0.contains("session drop")
        }
        XCTAssertTrue(text.contains("session drop"), text)
        XCTAssertTrue(text.contains("unopened"), text)
        XCTAssertEqual(text.components(separatedBy: "session drop").count - 1, 1,
                       "Only the workout that rolled an unopened drop carries one. \(text)")
        XCTAssertFalse(text.contains("lamp"), "The row must not reveal the drop. \(text)")
        XCTAssertTrue(text.contains("bench day") && text.contains("leg day"), text)
    }

    func testOpenedDropSheetListsEveryItemAndWhereItWent() async throws {
        let opened = OpenedWorkoutDrop(workoutID: "w-new", items: [
            .init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "preservation_potion", quantity: 1)
        ], alreadyOpened: false)
        let host = try WorkoutViewHost(PhoneWorkoutDropResultSheet(opened: opened, workoutTitle: "Leg day"))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "workout-log-opened-drop") {
            $0.contains("added to your inventory")
        }
        XCTAssertTrue(text.contains("lesser lamp"), text)
        XCTAssertTrue(text.contains("preservation potion"), text)
        XCTAssertNotNil(text.range(of: "lesser lamp [×x] ?2", options: .regularExpression), text)
        XCTAssertTrue(text.contains("added to your inventory"), text)

        let repeatOpen = OpenedWorkoutDrop(workoutID: "w-new", items: opened.items, alreadyOpened: true)
        let again = try WorkoutViewHost(PhoneWorkoutDropResultSheet(opened: repeatOpen, workoutTitle: "Leg day"))
        defer { again.close() }
        let repeatText = try await again.renderedText(test: self, name: "workout-log-reopened-drop") {
            $0.contains("already")
        }
        XCTAssertTrue(repeatText.contains("already"), repeatText)
        XCTAssertFalse(repeatText.contains("added to your inventory"), repeatText)
    }
}

private func twoWorkouts() -> WorkoutListPayload {
    .init(workouts: [
        .init(id: "w-old", title: "Bench day", startedAt: nil,
              endedAt: Date(timeIntervalSince1970: 1_799_900_000), exerciseCount: 1,
              attributions: [.init(skill: .chest, xp: 83)], detailsAvailable: true),
        .init(id: "w-new", title: "Leg day", startedAt: nil,
              endedAt: Date(timeIntervalSince1970: 1_800_000_000), exerciseCount: 1,
              attributions: [.init(skill: .quads, xp: 120)], detailsAvailable: true)
    ])
}

private func dropBundle(_ workoutID: String, _ state: SessionDropBundleState) -> SessionDropBundlePayload {
    .init(workoutID: workoutID, occurredAt: Date(timeIntervalSince1970: 1_800_000_000), state: state,
          items: state == .pending ? [] : [.init(itemID: "lamp_lesser", quantity: 1)])
}

private func dropListing() -> SessionDropsPayload {
    .init(bundles: [dropBundle("w-new", .unopened), dropBundle("w-old", .opened)], fragmentSets: [])
}

actor DropOpenRecorder {
    struct Call: Equatable { let writeKey: String; let workoutID: String }
    private let result: Result<OpenDropsResponse, SkillsAPIError>
    private(set) var calls: [Call] = []
    init(_ result: Result<OpenDropsResponse, SkillsAPIError>) { self.result = result }
    func open(writeKey: String, workoutID: String) throws -> OpenDropsResponse {
        calls.append(.init(writeKey: writeKey, workoutID: workoutID))
        return try result.get()
    }
}
