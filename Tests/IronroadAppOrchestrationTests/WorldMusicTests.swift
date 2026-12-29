import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The world's music, as sound")
struct WorldMusicScoreTests {
    private static let made = WorldMusicScore.all()

    /// Measured when the layers were balanced against each other. A note or a
    /// sum that slips changes these.
    @Test("Each layer is as loud as it was balanced to be", arguments: [
        (WorldMusicLayer.weight, 4, 0.0330), (.drone, 8, 0.0574), (.tempo, 4, 0.0343), (.air, 12, 0.0368),
    ])
    func balance(layer: WorldMusicLayer, bars: Int, loudness: Double) throws {
        let samples = try #require(Self.made[layer])
        #expect(samples.count == bars * WorldMusicScore.samplesInABar)
        var power = 0.0, top: Float = 0
        for sample in samples {
            power += Double(sample * sample)
            top = max(top, abs(sample))
        }
        let measured = (power / Double(samples.count)).squareRoot()
        #expect(abs(measured / loudness - 1) < 0.03)
        #expect(abs(Double(top) - WorldMusicScore.peak(of: layer)) < 0.0001)
    }

    @Test("A loop goes round with no click", arguments: WorldMusicLayer.allCases)
    func join(layer: WorldMusicLayer) throws {
        let samples = try #require(Self.made[layer])
        var biggest: Float = 0
        for index in 1..<samples.count { biggest = max(biggest, abs(samples[index] - samples[index - 1])) }
        #expect(abs(samples[0] - samples[samples.count - 1]) <= biggest)
    }

    @Test("All four at their fullest cannot crackle")
    func headroom() {
        let together = WorldMusicLayer.allCases.map(WorldMusicScore.peak(of:)).reduce(0, +)
        #expect(together <= 1.0001)
    }
}

@Suite("The world's music, as it changes")
struct WorldMusicFaderTests {
    private let lifter = WorldMusicMix(gains: ["weight": 1000]), runner = WorldMusicMix(gains: ["tempo": 1000])

    private func seconds(_ fader: inout WorldMusicFader, towards mix: WorldMusicMix?) -> Double {
        var steps = 0
        while fader.move(towards: mix, seconds: 0.1), steps < 1_000 { steps += 1 }
        return Double(steps) / 10
    }

    @Test("It opens on the mix as it is, and closes to nothing")
    func opening() {
        var fader = WorldMusicFader()
        #expect(fader.isSilent)
        fader.move(towards: lifter, seconds: 0.1)
        let share = fader.loudness(of: .tempo) / fader.loudness(of: .weight)
        #expect(abs(share - lifter.loudness(of: .tempo)) < 0.0001)
        let opening = seconds(&fader, towards: lifter)
        #expect((3.5...4.5).contains(opening))
        #expect(fader.loudness(of: .weight) == 1)
        let closing = seconds(&fader, towards: nil)
        #expect(closing < 1.5 && fader.isSilent)
        #expect(WorldMusicLayer.allCases.map { fader.loudness(of: $0) } == [0, 0, 0, 0])
    }

    @Test("A change of training leans slowly from one mix to the other, and no layer ever goes out")
    func leaning() {
        var fader = WorldMusicFader()
        _ = seconds(&fader, towards: lifter)
        var before = WorldMusicLayer.allCases.map { fader.loudness(of: $0) }, isMoving = true, steps = 0
        while isMoving, steps < 1_000 {
            isMoving = fader.move(towards: runner, seconds: 0.1)
            let now = WorldMusicLayer.allCases.map { fader.loudness(of: $0) }
            #expect(zip(before, now).allSatisfy { abs($0 - $1) < 0.006 })
            #expect(now.allSatisfy { $0 > 0.38 })
            before = now
            steps += 1
        }
        #expect((100...140).contains(steps))
        #expect(before == WorldMusicLayer.allCases.map { runner.loudness(of: $0) })
    }
}

@MainActor
@Suite("The world's music, carried out")
struct WorldMusicConductorTests {
    private final class Output: WorldMusicOutput {
        var isGivingWay = false
        var isReady = true
        private(set) var calls: [String] = []
        private(set) var loudest = 0.0
        func start() -> Bool { calls.append("start"); return isReady }
        func set(_ loudness: [WorldMusicLayer: Double]) { calls.append("set"); loudest = loudness.values.max() ?? 0 }
        func stop() { calls.append("stop") }
    }

    private let output = Output()
    private let mix = WorldMusicMix(gains: ["air": 1000])

    @Test("Until there is a mix to play, no sound is touched")
    func silence() {
        #expect(!WorldMusicConductor(output: output).want(nil))
        #expect(output.calls.isEmpty)
    }

    @Test("It waits for the sound to be ready, comes in, and lets go of the speaker when it is over")
    func inAndOut() {
        let conductor = WorldMusicConductor(output: output)
        output.isReady = false
        #expect(conductor.want(mix))
        #expect(conductor.step(seconds: 0.1) == Duration.seconds(1))
        #expect(output.calls == ["start"])
        output.isReady = true
        for _ in 0..<50 { _ = conductor.step(seconds: 0.1) }
        #expect(output.loudest == 1)
        #expect(conductor.want(nil))
        for _ in 0..<20 where output.calls.last != "stop" { _ = conductor.step(seconds: 0.1) }
        #expect(output.calls.last == "stop")
        #expect(conductor.step(seconds: 0.1) == nil)
    }

    @Test("The player's own music comes first, and the world's returns after it")
    func givingWay() {
        let conductor = WorldMusicConductor(output: output)
        #expect(conductor.want(mix))
        for _ in 0..<50 { _ = conductor.step(seconds: 0.1) }
        output.isGivingWay = true
        for _ in 0..<20 where output.calls.last != "stop" { _ = conductor.step(seconds: 0.1) }
        #expect(output.calls.last == "stop")
        #expect(conductor.step(seconds: 0.1) == Duration.seconds(2))
        output.isGivingWay = false
        #expect(conductor.step(seconds: 0.1) != nil)
        #expect(output.calls.suffix(2) == ["start", "set"])
    }
}
