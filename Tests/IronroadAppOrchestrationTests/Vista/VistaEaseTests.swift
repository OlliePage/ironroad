import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// What a hot device draws of the road, and when it goes back.
@Suite("The road on a hot device")
struct VistaEaseTests {
    @Test("Hot is simpler, too hot stands still, and Low Power Mode counts as hot")
    func wanted() {
        let heats: [ProcessInfo.ThermalState] = [.nominal, .fair, .serious, .critical]
        #expect(heats.map { VistaEase.wanted(heat: $0, isLowPower: false) } == [.whole, .whole, .simpler, .still])
        #expect(heats.map { VistaEase.wanted(heat: $0, isLowPower: true) } == [.simpler, .simpler, .simpler, .still])
    }

    @Test("The simpler road is thirty pictures a second and less of everything that costs")
    func less() {
        #expect(VistaEase.whole.picturesPerSecond == 60)
        for ease in [VistaEase.simpler, .still] {
            #expect(ease.picturesPerSecond == 30)
            #expect(!ease.castsShadows && !ease.hasSparks)
            #expect(ease.sharpness * ease.sharpness < 0.5, "fewer than half the points")
            #expect(ease.fires < VistaEase.whole.fires)
            #expect(ease.raindrops > 0 && ease.raindrops < 0.5, "it still rains")
        }
    }

    /// Told what is wanted once a second, as the road is.
    private func eases(_ wanted: [VistaEase], from first: VistaEase = .whole) -> [VistaEase] {
        var cooling = VistaCooling(first)
        return wanted.enumerated().map { second, wanted in
            cooling.turn(to: wanted, at: Double(second))
            return cooling.ease
        }
    }

    @Test("It gives way at once, as far as it must")
    func givesWay() {
        #expect(eases([.whole, .simpler, .still]) == [.whole, .simpler, .still])
        #expect(eases([.still]) == [.still])
    }

    @Test("It comes back after a pause, one step at a time")
    func comesBack() {
        let pause = Int(VistaCooling.pause)
        let seen = eases(Array(repeating: .whole, count: 3 * pause), from: .still)
        #expect(seen.firstIndex(of: .simpler) == pause)
        #expect(seen.firstIndex(of: .whole) == 2 * pause)
        #expect(seen == seen.sorted(by: >), "and not to and fro on the way")
    }

    @Test("Heat that goes to and fro at a border leaves the picture alone")
    func doesNotFlicker() {
        let pause = Int(VistaCooling.pause)
        let restless = (0..<600).map { second in second % pause == 0 ? VistaEase.simpler : .whole }
        #expect(Set(eases(restless)) == [.simpler])
        // Cooler, but not cool: half the way back, and it stays there.
        #expect(eases(Array(repeating: .simpler, count: 100), from: .still).last == .simpler)
    }

    @Test("A picture is finished when all of it has been there for a while without a break")
    func finished() {
        var finish = VistaFinish()
        let frames = Int((VistaFinish.seconds * 30).rounded(.up)) + 1
        for _ in 0..<(frames - 3) { finish.advance(isReady: true, seconds: 1.0 / 30) }
        finish.advance(isReady: false, seconds: 1.0 / 30)
        for _ in 0..<(frames - 3) { finish.advance(isReady: true, seconds: 1.0 / 30) }
        #expect(!finish.isFinished)
        for _ in 0..<3 { finish.advance(isReady: true, seconds: 1.0 / 30) }
        #expect(finish.isFinished)
    }

    @Test("About half the growth stays, the same plants every time")
    func growth() throws {
        let composer = try WorldSceneComposer(region: .lowlands)
        let plants = (-1..<1).flatMap { x in (-1..<1).flatMap { z in composer.tile(.init(x: x, z: z)).scatter } }.map(\.position)
        #expect(plants.count > 200)
        let kept = plants.filter { VistaEase.keeps($0, oneIn: VistaEase.simpler.plants) }
        #expect(abs(kept.count * 2 - plants.count) < plants.count / 4)
        #expect(plants.allSatisfy { VistaEase.keeps($0, oneIn: VistaEase.whole.plants) })
    }

    @Test("The sky is laid the right way round on the inside of a ball that the camera sees all of")
    func dome() {
        func isNear(_ one: SIMD3<Float>, _ other: SIMD3<Float>) -> Bool { ((one - other) * (one - other)).sum() < 1e-6 }
        #expect(isNear(VistaDome.way(across: 0.5, down: 0.5), SIMD3(0, 0, -1)))
        #expect(isNear(VistaDome.way(across: 0.75, down: 0.5), SIMD3(1, 0, 0)))
        #expect(isNear(VistaDome.way(across: 0.3, down: 0), SIMD3(0, 1, 0)))
        let (positions, onPicture, triangles) = VistaDome.mesh
        #expect(positions.count == onPicture.count)
        #expect(triangles.allSatisfy { $0 < positions.count })
        for at in stride(from: 0, to: triangles.count, by: 3) {
            let (a, b, c) = (positions[Int(triangles[at])], positions[Int(triangles[at + 1])], positions[Int(triangles[at + 2])])
            let (u, v) = (b - a, c - a)
            let front = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
            // At the top and the foot of the ball every other triangle is only a line.
            #expect((front * a).sum() <= 1, "it is seen from inside")
        }
    }
}
