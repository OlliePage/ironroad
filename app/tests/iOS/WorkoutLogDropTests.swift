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

    @Test("A row's chest arrives sealed; opening it sends the write key, empties the row and shows what was inside")
    func openingPresentsTheItems() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let opener = DropOpenRecorder(.success(lampAnswer()))
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()), opener: opener)
        await model.refresh()
        var refreshedAfterOpening = 0
        let shown = model.sealedReward(for: "w-new", opened: { refreshedAfterOpening += 1 })
        let drop = try #require(shown, "The row has no chest to show.")
        #expect(drop.title == "Leg day")
        #expect(drop.chest.reveal.state == .sealed)
        #expect(await opener.calls.isEmpty, "Nothing is asked for until the chest is tapped.")
        try await open(drop, fixture)
        #expect(await opener.calls == [.init(writeKey: "write-test-key", workoutID: "w-new")])
        #expect(model.drops.unopened(for: "w-new") == nil)
        #expect(model.openingDropIDs.isEmpty)
        #expect(drop.chest.reveal.state == .opened(.init(workoutID: "w-new",
            items: [.init(itemID: "lamp_lesser", quantity: 1)], alreadyOpened: false)))
        #expect(refreshedAfterOpening == 1, "The bag holds the items now, so it must be read again.")
    }

    @Test("A run kept inside a workout has its chest on that workout's row, opened by the run's own id")
    func aHeldActivitysChestOpensFromTheWorkoutsRow() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let run = "activity-hevy-w-new-4"
        let opener = DropOpenRecorder(.success(.init(workoutID: run, items: [.init(itemID: "lamp_lesser", quantity: 1)],
                                                     opened: true, duplicate: false)))
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(SessionDropsPayload(
                                        bundles: [dropBundle(run, .unopened, inside: "w-new")], fragmentSets: [])),
                                    opener: opener)
        await model.refresh()
        #expect(model.drops.unopened(for: "w-old") == nil)
        let waiting = try #require(model.drops.unopened(for: "w-new"), "The row offers no chest.")
        let drop = try #require(model.sealedReward(for: waiting.workoutID), "The row has no chest to show.")
        #expect(drop.title == "Leg day")
        #expect(drop.chest.reveal.dropID == run)
        try await open(drop, fixture)
        #expect(await opener.calls == [.init(writeKey: "write-test-key", workoutID: run)])
        #expect(drop.chest.reveal.isShut == false)
        #expect(model.drops.unopened(for: "w-new") == nil)
        #expect(model.openingDropIDs.isEmpty)
        // Still on screen when the list is read again, it is found by its own id.
        #expect(model.sealedReward(for: run)?.title == "Leg day")
    }

    @Test("A drop opened before arrives open, and a workout without a drop has no chest")
    func openedBeforeArrivesOpen() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()))
        await model.refresh()
        let drop = try #require(model.sealedReward(for: "w-old"), "An opened drop has no chest to show.")
        #expect(drop.chest.reveal.state == .opened(.init(workoutID: "w-old",
            items: [.init(itemID: "lamp_lesser", quantity: 1)], alreadyOpened: true)))
        #expect(model.sealedReward(for: "w-not-listed") == nil)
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
            let shown = model.sealedReward(for: "w-new", opened: {
                Issue.record("Nothing was opened, so nothing may be read again.")
            })
            let drop = try #require(shown, "The row has no chest to show.")
            try await open(drop, fixture)
            #expect(drop.chest.reveal.state == .failed(message))
            #expect(model.drops.unopened(for: "w-new") != nil)
            #expect(model.openingDropIDs.isEmpty)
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
        let drop = try #require(model.sealedReward(for: "w-new"), "The row has no chest to show.")
        try await open(drop, fixture)
        #expect(await opener.calls.isEmpty)
        #expect(drop.chest.reveal.state == .failed(WorkoutLogDropCopy.writeKeyMissing))
        #expect(model.drops.unopened(for: "w-new") != nil)
    }

    @Test("A listing read before the open cannot put the casket back")
    func staleListingCannotRestoreAnOpenedDrop() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let drops = ControlledWorkoutRead(dropListing())
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()), drops: drops,
                                    opener: DropOpenRecorder(.success(lampAnswer())))
        await model.refresh()
        let drop = try #require(model.sealedReward(for: "w-new"), "The row has no chest to show.")
        await drops.holdNext()
        let stale = Task { await model.refresh() }
        try await drops.waitForCalls(2)
        do { try await open(drop, fixture) } catch {
            await drops.releaseAll()
            _ = await stale.value
            throw error
        }
        #expect(model.drops.unopened(for: "w-new") == nil)
        await drops.release(2)
        _ = await stale.value
        #expect(model.drops.unopened(for: "w-new") == nil)
    }

    @Test("Changing account clears drops, opened ones too")
    func accountChangeClearsDrops() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(SessionDropsPayload(
                                        bundles: [dropBundle("w-new", .unopened), dropBundle("w-old", .unopened)],
                                        fragmentSets: [])),
                                    opener: DropOpenRecorder(.success(lampAnswer())))
        await model.refresh()
        let drop = try #require(model.sealedReward(for: "w-new"), "The row has no chest to show.")
        try await open(drop, fixture)
        #expect(model.drops.unopened(for: "w-old") != nil)
        #expect(model.sealedReward(for: "w-new")?.chest.reveal.isShut == false)
        fixture.settings.readKey = "another-account"
        model.configurationDidChange()
        #expect(model.drops.unopened(for: "w-old") == nil)
        #expect(model.sealedReward(for: "w-new") == nil)
    }

    /// Taps the chest as the Log's panel does and waits for what it shows.
    private func open(_ drop: PhoneSealedRewardDetail, _ fixture: WorkoutReadFixture) async throws {
        let opening = drop.chest.open(settings: fixture.settings, itemLog: nil,
                                      feedback: CelebrationFeedbackRecorder(), isOnScreen: { true },
                                      request: drop.request, opened: drop.opened)
        try await #require(opening, "A tap on a shut chest must start opening it.").value
    }
}

@MainActor
final class WorkoutLogDropPresentationTests: XCTestCase {
    func testUnopenedDropSitsOnItsRowWithoutNamingTheContents() async throws {
        try ReleaseCheck.leavesOut("reads the words of a loot box in the Log")
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let model = fixture.history(api: ControlledWorkoutRead(twoWorkouts()),
                                    drops: ControlledWorkoutRead(dropListing()))
        await model.refresh()
        let host = try WorkoutViewHost(PhoneAdventureLogScreen(settings: fixture.settings,
            unseenOutcomeCount: 0, openOutcomeInbox: {}, viewModel: model))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "workout-log-unopened-drop") {
            $0.contains("loot box")
        }
        XCTAssertTrue(text.contains("loot box"), text)
        XCTAssertTrue(text.contains("unopened"), text)
        XCTAssertEqual(text.components(separatedBy: "loot box").count - 1, 1,
                       "Only the workout that rolled an unopened drop carries one. \(text)")
        XCTAssertFalse(text.contains("lamp"), "The row must not reveal the drop. \(text)")
        XCTAssertTrue(text.contains("bench day") && text.contains("leg day"), text)
    }

    func testASealedDropFillsThePanelWithoutNamingTheContents() async throws {
        try ReleaseCheck.leavesOut("reads the words of a loot box in the Log")
        let sealed = try XCTUnwrap(SealedRewardReveal(reward: .sealed(dropID: "w-new")))
        let host = try WorkoutViewHost(DropPanelHost(sealed, title: "Leg day"))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "workout-log-sealed-drop") {
            $0.contains("tap to open")
        }
        XCTAssertTrue(text.contains("tap to open"), text)
        XCTAssertTrue(text.contains("loot box"), text)
        XCTAssertTrue(text.contains("leg day"), "The panel says whose drop it is. \(text)")
        XCTAssertTrue(text.contains("back"), "The panel's own Back leaves it. \(text)")
        XCTAssertFalse(text.contains("lamp"), "A shut chest must not name what is inside. \(text)")
        XCTAssertFalse(text.contains("rows beneath"), "The panel is see-through, so the list under it must go. \(text)")
    }

    func testAnOpenedDropListsEveryItemAndWhereItWentInsideThePanel() async throws {
        try ReleaseCheck.leavesOut("reads the words of a loot box in the Log")
        let opened = OpenedWorkoutDrop(workoutID: "w-new", items: [
            .init(itemID: "lamp_lesser", quantity: 2), .init(itemID: "preservation_potion", quantity: 1)
        ], alreadyOpened: false)
        let host = try WorkoutViewHost(DropPanelHost(SealedRewardReveal(opened: opened), title: "Leg day"))
        defer { host.close() }
        let text = try await host.renderedText(test: self, name: "workout-log-opened-drop") {
            $0.contains("added to your inventory")
        }
        XCTAssertTrue(text.contains("lesser lamp"), text)
        XCTAssertTrue(text.contains("preservation potion"), text)
        XCTAssertNotNil(text.range(of: "[×x] ?2", options: .regularExpression), text)
        XCTAssertTrue(text.contains("added to your inventory"), text)
        XCTAssertTrue(text.contains("leg day"), text)
        XCTAssertFalse(text.contains("rows beneath"), text)

        let repeatOpen = OpenedWorkoutDrop(workoutID: "w-new", items: opened.items, alreadyOpened: true)
        let again = try WorkoutViewHost(DropPanelHost(SealedRewardReveal(opened: repeatOpen), title: "Leg day"))
        defer { again.close() }
        let repeatText = try await again.renderedText(test: self, name: "workout-log-reopened-drop") {
            $0.contains("already")
        }
        XCTAssertTrue(repeatText.contains("already"), repeatText)
        XCTAssertFalse(repeatText.contains("added to your inventory"), repeatText)
    }
}

extension WorkoutLogDropPresentationTests {
    /// The bar of levels floats over the lowest 24 points of every panel, so a chest and
    /// the button beneath it have to fit above that, on the smallest phone as well.
    func testTheChestsButtonStaysAboveTheFloatingBar() async throws {
        try ReleaseCheck.leavesOut("measures a button on several sizes of iPhone")
        let sealed = try XCTUnwrap(SealedRewardReveal(reward: .sealed(dropID: "w-new")))
        let opened = SealedRewardReveal(opened: OpenedWorkoutDrop(workoutID: "w-new", items: [
            .init(itemID: "lamp_standard", quantity: 1), .init(itemID: "fragment_iron_frame", quantity: 1)
        ], alreadyOpened: false))
        // What the shell leaves a panel's page on a 402 x 874 and a 375 x 667 phone.
        for size in [CGSize(width: 362, height: 522), CGSize(width: 335, height: 391)] {
            for (reveal, button) in [(sealed, "open"), (opened, "take all")] {
                let host = try WorkoutViewHost(DropPanelHost(reveal, title: "Leg day")
                    .contentMargins(.bottom, ShellChrome.fadeHeight + 52, for: .scrollContent)
                    .frame(width: size.width, height: size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea())
                defer { host.close() }
                let name = "chest-\(button)-in-\(Int(size.width))-points"
                let lines = try await host.renderedPage(test: self, name: name, until: { $0.contains(button) }).lines
                guard let label = lines.last(where: { $0.text.hasSuffix(button) && !$0.text.hasPrefix("tap") }) else {
                    XCTFail("\(name): the button is not on show. \(lines.map(\.text))")
                    continue
                }
                let foot = (1 - label.box.minY) * host.window.bounds.height
                XCTAssertLessThanOrEqual(foot, size.height - 24, "\(name): the button is under the bar.")
                if size.height > 500 {
                    XCTAssertTrue(lines.contains { $0.text.contains("loot box") }, "\(name): the whole page fits. \(lines.map(\.text))")
                }
            }
        }
    }
}

/// A panel with a drop open in it, attached the way the Log and the bag do.
private struct DropPanelHost: View {
    @State private var drop: PhoneSealedRewardDetail?
    private let settings = ConnectionSettings.preview()

    init(_ reveal: SealedRewardReveal, title: String) {
        _drop = State(initialValue: PhoneSealedRewardDetail(title: title, chest: SealedRewardOpening(reveal),
            request: { _ in throw SkillsAPIError.transport }, opened: {}))
    }

    var body: some View {
        Text("ROWS BENEATH").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .sealedRewardDetail($drop, identifier: "phone.test.drop", settings: settings, itemLog: nil)
            .background(IronroadStyle.background)
            .preferredColorScheme(.dark)
    }
}

private func lampAnswer() -> OpenDropsResponse {
    .init(workoutID: "w-new", items: [.init(itemID: "lamp_lesser", quantity: 1)], opened: true, duplicate: false)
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

private func dropBundle(_ workoutID: String, _ state: SessionDropBundleState, inside parent: String? = nil) -> SessionDropBundlePayload {
    .init(workoutID: workoutID, parentWorkoutID: parent, occurredAt: Date(timeIntervalSince1970: 1_800_000_000), state: state,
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
