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

    @Test("Even small, equal awards build to the full hammer blow", arguments: [1, 5, 12])
    func hammerBuilds(count: Int) throws {
        let xp = Array(repeating: 100.0, count: count)
        let receipt = try Kinetics.forge(xp: xp.reduce(0, +), bankedUnits: 0)
        let forge = ForgeEngine(blows: ForgeBlow.blows(xp: xp, receipt: receipt), receipt: receipt)
        let senses = ForgeSensesSpy()
        forge.senses = senses
        forge.begin()
        forge.show(at: 30)

        #expect(senses.impacts.count == count)
        #expect(senses.impacts.last?.intensity == 1)
        #expect(senses.levels.last == 4)
        for (earlier, later) in zip(senses.impacts, senses.impacts.dropFirst()) {
            #expect(earlier.intensity < later.intensity)
        }
        if count > 1 {
            #expect(senses.levels.first != senses.levels.last)
            #expect(senses.levels == senses.levels.sorted())
        }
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

    @Test("Every rumble is one the phone can play")
    func forgeHapticsAreValid() throws {
        for shape in [ForgeFeel.Shape.flat, .swell, .fade] {
            for duration in [0.07, 1.1] {
                let feel = ForgeFeel(intensity: 1, sharpness: 0.02, duration: duration, delay: 0.12, shape: shape)
                #expect(try abs(ForgeHaptics.pattern(for: feel).duration - (0.12 + duration)) < 0.06)
            }
        }
    }

    @Test("A workout that the server has deleted leaves the list and what is saved, and an older read cannot bring it back")
    func deletionSupersedesRead() async throws {
        let fixture = WorkoutReadFixture()
        defer { fixture.removeCache() }
        let api = ControlledWorkoutRead(workoutHistoryFixture(id: "removed"))
        let model = PhoneAdventureLogViewModel(settings: fixture.settings, cache: fixture.historyCache,
            request: { _, _ in try await api.read() }, dropsRequest: noWorkoutDrops)
        await model.refresh()
        #expect(model.workouts.map(\.id) == ["removed"])
        await api.holdNext()
        let stale = Task { await model.refresh() }
        try await api.waitForCalls(2)
        model.workoutWasDeleted(id: "removed")
        await api.release(2)
        await stale.value
        #expect(model.workouts.isEmpty)
        #expect(try fixture.historyCache.load(scope: ReadRequestIdentity.current(fixture.settings).scope)?.value.workouts.isEmpty == true)
    }
}

@MainActor
private final class ForgeSensesSpy: ForgeSenses {
    private(set) var levels: [Int] = []
    private(set) var impacts: [ForgeFeel] = []
    var clangs: Int { levels.count }
    private(set) var stops = 0
    func feel(_ feel: ForgeFeel) {
        #expect((0...1).contains(feel.intensity) && (0...1).contains(feel.sharpness))
        if impacts.count < clangs, feel.duration == 0, feel.delay == 0 { impacts.append(feel) }
    }
    func play(_ sound: ForgeSound) { if case .clang(let level) = sound { levels.append(level) } }
    func stop() { stops += 1 }
}
