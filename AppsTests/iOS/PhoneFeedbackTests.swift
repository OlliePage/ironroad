import Foundation
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@Suite("Phone feedback behaviour", .serialized)
@MainActor
struct PhoneFeedbackTests {
    @Test("The forge ends on the receipt's figures, with one blow a skill, however it is played",
          arguments: [(46_208.02, 78_875_000, 12), (600, 76_100_000, 0), (2_140, 77_100_000, 0), (900_000, 5, 225)] as [(Double, Int64, Int64)],
          ["left alone", "held down", "tapped along"])
    func forgeEndsOnTheReceipt(work: (xp: Double, banked: Int64, coins: Int64), player: String) throws {
        let receipt = try Kinetics.forge(xp: work.xp, bankedUnits: work.banked)
        #expect(receipt.forged == work.coins)
        let blows = ForgeBlow.blows(xp: [3965, 22856, 3884, 1214, 1832, 1214, 1947, 2060, 7236], receipt: receipt)
        let forge = ForgeEngine(blows: blows, receipt: receipt), senses = ForgeSensesSpy()
        forge.senses = senses
        forge.show(at: 3)
        #expect(forge.phase == .ready && forge.strikes == 0)
        forge.begin()
        if player == "held down" { forge.press() }
        while forge.phase != .done, forge.realTime < 60 {
            if player == "tapped along" { forge.press(); forge.release() }
            // A coin in the air has always been paid for.
            #expect(forge.pouch.count + forge.coins.reduce(0) { $0 + $1.value } <= receipt.balanceAfter)
            forge.advance(by: 1.0 / 60)
        }
        #expect(forge.strikes == 9 && senses.clangs == 9)
        #expect(forge.shownForged == receipt.forged && forge.pouch.count == receipt.balanceAfter)
        #expect(abs(forge.gauge.xp - receipt.walletAfter.progressXP) < 0.001)
        // Nothing is left on the anvil, and only a coin that was made rises.
        #expect(forge.metal.alpha == 0 && forge.coins.isEmpty && (forge.rising != nil) == (receipt.forged > 0))
        #expect(forge.realTime < 3 + (player == "held down" ? 19 : 16.5), "\(forge.realTime)")
    }

    @Test("Time away from the forge is not forge time, and leaving stills the hand")
    func forgePauses() throws {
        let receipt = try Kinetics.forge(xp: 9_000, bankedUnits: 0)
        let forge = ForgeEngine(blows: ForgeBlow.blows(xp: [9_000], receipt: receipt), receipt: receipt)
        let senses = ForgeSensesSpy(), start = Date(timeIntervalSince1970: 100)
        forge.senses = senses
        forge.advance(to: start)
        for frame in 1...60 { forge.advance(to: start.addingTimeInterval(Double(frame) / 60)) }
        #expect(abs(forge.realTime - 1) < 0.001)
        forge.pause()
        #expect(senses.stops == 1)
        forge.advance(to: start.addingTimeInterval(500))
        #expect(abs(forge.realTime - 1) < 0.001)
    }

    @Test("Every knock and rumble is one the phone can play")
    func forgeHapticsAreValid() throws {
        for shape in [ForgeFeel.Shape.flat, .swell, .fade] {
            for duration in [0, 0.07, 1.1] {
                let feel = ForgeFeel(intensity: 1, sharpness: 0.02, duration: duration, delay: 0.12, shape: shape)
                #expect(try abs(ForgeHaptics.pattern(for: feel).duration - (0.12 + duration)) < 0.06)
            }
        }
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

@MainActor
private final class ForgeSensesSpy: ForgeSenses {
    private(set) var clangs = 0
    private(set) var stops = 0
    func feel(_ feel: ForgeFeel) { #expect((0...1).contains(feel.intensity) && (0...1).contains(feel.sharpness)) }
    func play(_ sound: ForgeSound) { if case .clang = sound { clangs += 1 } }
    func stop() { stops += 1 }
}
