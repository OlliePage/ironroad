import Foundation
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Phone feedback behaviour", .serialized)
@MainActor
struct PhoneFeedbackTests {
    @Test("Temporary coin samples never enter the saved inventory or displace owned items during refresh")
    func coinSampleProjectionPreservesCanonicalInventory() {
        var canonical = InventoryArrangement()
        canonical.reconcile(availableIDs: ["kinetics", "weapon"])
        canonical.move("kinetics", to: 15)
        var display = PhoneInventoryReviewSamples.project(canonical, preserving: nil, enabled: true)
        #expect(display.slots.compactMap { $0 }.count == 8)
        #expect(display.slots[15] == "kinetics")
        #expect(PhoneInventoryReviewSamples.removingSamples(from: display) == canonical)
        display.move(PhoneInventoryReviewSamples.ids[0], to: 25)
        let refreshed = PhoneInventoryReviewSamples.project(canonical, preserving: display, enabled: true)
        #expect(refreshed.slots[25] == PhoneInventoryReviewSamples.ids[0])
        #expect(PhoneInventoryReviewSamples.removingSamples(from: refreshed) == canonical)
        display.move("kinetics", to: 25)
        let saved = PhoneInventoryReviewSamples.removingSamples(from: display)
        #expect(saved.slots[25] == "kinetics")
        #expect(Set(saved.slots.compactMap { $0 }) == ["kinetics", "weapon"])
        #expect(PhoneInventoryReviewSamples.project(saved, preserving: display, enabled: false) == saved)
    }

    @Test("Elapsed time never advances the forge; every phase needs a tap")
    func forgeWaitsForPlayer() {
        for elapsed in [0.0, 8, 60, 3600] {
            #expect(PhoneForgeStage.workout.animationTime(elapsed: elapsed) < 3)
            #expect((3..<5.35).contains(PhoneForgeStage.forging.animationTime(elapsed: elapsed)))
            #expect(PhoneForgeStage.banked.animationTime(elapsed: elapsed) <= 7.5)
        }
        #expect(PhoneForgeStage.workout.next == .forging)
        #expect(PhoneForgeStage.forging.next == .banked)
        #expect(PhoneForgeStage.banked.next == nil)
    }

    @Test("Removal clears the cached workout only after server confirmation; an older GET cannot restore it")
    func removalSupersedesRead() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let api = ControlledWorkoutRead(workoutHistoryFixture(id: "removed"))
        let model = PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in try await api.read() }, removeRequest: { _, _, _, _ in })
        await model.refresh()
        await api.holdNext()
        let stale = Task { await model.refresh() }
        try await api.waitForCalls(2)
        #expect(await model.removeWorkout(id: "removed"))
        await api.release(2)
        await stale.value
        #expect(model.workouts.isEmpty)
        #expect(try fixture.historyCache.load(scope: ReadRequestIdentity.current(fixture.settings).scope)?.value.workouts.isEmpty == true)
    }

    @Test("An unavailable removal preserves the row and cache for retry")
    func removalFailurePreservesHistory() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let payload = workoutHistoryFixture(id: "keep")
        let model = PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in payload }, removeRequest: { _, _, _, _ in throw SkillsAPIError.transport })
        await model.refresh()
        #expect(await model.removeWorkout(id: "keep") == false)
        #expect(model.workouts.map(\.id) == ["keep"])
        #expect(model.removalErrorMessage != nil)
        #expect(try fixture.historyCache.load(scope: ReadRequestIdentity.current(fixture.settings).scope)?.value == payload)
    }

    @Test("DELETE uses the write credential and rejects a missing server route")
    func removalWireContract() async throws {
        let client = SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write",
            transport: { request in
                #expect(request.httpMethod == "DELETE")
                #expect(request.value(forHTTPHeaderField: "Authorization") == "write")
                #expect(request.url?.path == "/workouts/w1")
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            })
        await #expect(throws: SkillsAPIError.server(status: 404)) { try await client.removeWorkout(id: "w1") }
    }
}
