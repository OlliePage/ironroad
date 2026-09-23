import Foundation
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Phone feedback behaviour", .serialized)
@MainActor
struct PhoneFeedbackTests {
    @Test("Elapsed time never advances the forge; every phase needs a tap")
    func forgeWaitsForPlayer() {
        for elapsed in [0.0, 8, 60, 3600] {
            #expect(PhoneForgeStage.workout.animationTime(elapsed: elapsed) < 3)
            #expect((3..<9.85).contains(PhoneForgeStage.forging.animationTime(elapsed: elapsed)))
            #expect(PhoneForgeStage.banked.animationTime(elapsed: elapsed) <= 10.55)
        }
        #expect(PhoneForgeStage.forging.animationTime(elapsed: 60) == PhoneForgeStage.forging.animationTime(elapsed: 3600))
        #expect(PhoneForgeStage.forging.animationTime(elapsed: 2) <= PhoneForgeStage.forging.animationTime(elapsed: 3))
        #expect(PhoneForgeStage.workout.next == .forging)
        #expect(PhoneForgeStage.forging.next == .banked)
        #expect(PhoneForgeStage.banked.next == nil)
    }

    @Test("Three strikes progressively shape the metal; only the third strike reveals coins")
    func forgeTransformationOrder() {
        let gathering = ForgeMotion(time: 4, makesCoins: true)
        #expect(gathering.fill > 0 && gathering.fill < 1)
        #expect(gathering.hammerOpacity == 0 && gathering.coins == 0)
        #expect(ForgeMotion.contacts.count == 3)
        for (index, strike) in ForgeMotion.contacts.enumerated() {
            let contact = ForgeMotion(time: 3 + strike, makesCoins: true)
            #expect(contact.fill == 1 && contact.impact > 0.99)
            #expect(abs(contact.hammerAngle) < 0.0001 && contact.coins == 0)
            let after = ForgeMotion(time: 3 + strike + 0.2, makesCoins: true)
            #expect(after.completedStrikes == index + 1)
            if index < 2 {
                #expect(after.coins == 0)
                #expect(after.materialWeight(index + 1) == 1)
            } else {
                #expect(after.coins > 0)
            }
        }
        let settled = ForgeMotion(time: PhoneForgeStage.forging.endTime, makesCoins: true)
        #expect(settled.coins == 1 && settled.hammerOpacity == 0)
        #expect(settled.completedStrikes == 3)
        let carried = ForgeMotion(time: 10.55, makesCoins: false)
        #expect(carried.coins == 0 && carried.hammerOpacity == 0 && carried.impact == 0)
    }

    @Test("Removal clears the cached workout only after server confirmation; an older GET cannot restore it")
    func removalSupersedesRead() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        fixture.settings.appWriteKey = "write-test-key"
        let api = ControlledWorkoutRead(workoutHistoryFixture(id: "removed"))
        let model = PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in try await api.read() }, removeRequest: { _, _, _, _ in },
            dropsRequest: noWorkoutDrops)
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
            request: { _, _ in payload }, removeRequest: { _, _, _, _ in throw SkillsAPIError.transport },
            dropsRequest: noWorkoutDrops)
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
