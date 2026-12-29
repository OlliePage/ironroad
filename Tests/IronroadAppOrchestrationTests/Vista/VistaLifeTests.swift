import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// What moves in the scene, and what must never be hidden by it (VS-06).
@Suite("Vista life")
struct VistaLifeTests {
    private func thing(_ kind: WorldThing.Kind, x: Int, z: Int, spread: Int = 1_000, height: Int = 3_000) -> WorldThing {
        WorldThing(
            id: "\(kind)\(x),\(z)", kind: kind, asset: kind.rawValue, position: WorldPoint(x, 0, z),
            facing: WorldFacing(xE6: 0, zE6: 1_000_000), radiusMM: 300, spreadMM: spread, heightMM: height,
            isLandmark: false, veils: false, state: nil)
    }

    // MARK: Seen through

    /// The approved camera, with the traveller at nought and the road along +Z.
    private let eye = SIMD3<Float>(0, 8.25, -10.2)
    private let body = VistaSight.body(at: .zero, right: SIMD3(-1, 0, 0))
    private let road = stride(from: Float(2), through: 12, by: 2).map { SIMD3<Float>(0, 0, $0) }

    @Test("A tree before the traveller or the next steps is seen through; one behind or beside is not")
    func trees() {
        func opacity(_ kind: WorldThing.Kind, x: Int = 0, z: Int, height: Int = 3_000) -> Float {
            VistaSight.opacity(of: thing(kind, x: x, z: z, height: height), from: eye, body: body, road: road)
        }
        #expect(opacity(.tree, z: -2_000) == VistaSight.seenThrough)
        #expect(opacity(.ruin, x: 800, z: -1_500) == VistaSight.seenThrough)
        #expect(opacity(.tree, z: 5_000) == VistaSight.seenThrough, "it hides the road just past it")
        #expect(opacity(.tree, x: 6_000, z: -2_000) == 1)
        #expect(opacity(.rock, z: -4_000, height: 500) == 1, "the camera looks over it")
        // A boss stands in the road on purpose, and hides nobody from behind.
        #expect(opacity(.boss, z: 6_000, height: 3_600) == 1)
        // The camera among the branches sees none of them.
        #expect(opacity(.tree, z: -10_000, height: 9_000) == 0)
    }

    @Test("It answers as the scene's own rule does, wherever the thing is")
    func sameRule() {
        let camera = (Double(eye.x) * 1000, Double(eye.y) * 1000, Double(eye.z) * 1000)
        var hidden = 0
        for x in stride(from: -3_050, through: 3_050, by: 470) {
            for z in stride(from: -9_010, through: 9_010, by: 530) {
                for (radius, height) in [(210, 700), (1_050, 3_200)] {
                    for point in [WorldPoint(0, 1_000, 0), WorldPoint(350, 1_300, 0), WorldPoint(130, 40, 6_000)] {
                        let theirs = WorldComposer.hides(
                            (x: x, z: z, radius: radius, ground: 0, height: height), from: camera, to: point)
                        let ours = VistaSight.hides(
                            foot: WorldPoint(x, 0, z).metres, radius: Float(radius) / 1000, height: Float(height) / 1000,
                            from: eye, to: point.metres)
                        #expect(ours == theirs, "at \(x), \(z)")
                        hidden += theirs ? 1 : 0
                    }
                }
            }
        }
        #expect(hidden > 50)
    }

    @Test("Things fade in a third of a second at any frame rate, and all of a new picture is there at once")
    func fades() {
        var ends: [Float] = []
        for frames in [30, 120] {
            var fades = VistaFades()
            let first = fades.advance(to: ["tree": 1, "rock": 0.3], seconds: 0)
            #expect(first == ["tree": 1, "rock": 0.3])
            for _ in 0..<frames / 5 { _ = fades.advance(to: ["tree": 0.3, "rock": 0.3, "new": 1], seconds: 1 / Float(frames)) }
            #expect(fades.shown["rock"] == 0.3)
            let tree = fades.shown["tree"] ?? 0
            #expect(tree > 0.3 && tree < 1)
            ends.append(tree)
            for _ in 0..<frames { _ = fades.advance(to: ["tree": 0.3, "new": 1], seconds: 1 / Float(frames)) }
            #expect(fades.shown == ["tree": 0.3, "new": 1])
            let settled = fades.advance(to: ["tree": 0.3, "new": 1], seconds: 1)
            #expect(settled.isEmpty)
            fades.startAfresh()
            let afresh = fades.advance(to: ["tree": 1], seconds: 0.01)
            #expect(afresh == ["tree": 1])
        }
        #expect(abs(ends[0] - ends[1]) < 0.001)
    }

    // MARK: The camera

    @Test("The camera is never in the ground, wherever on the road the traveller is")
    func cameraAboveGround() throws {
        let world = try VistaWorld(region: .lowlands)
        for alongMM in stride(from: 0, through: world.route.lengthMM, by: 4_000) {
            let place = world.route.place(alongMM: alongMM)
            let eye = try world.composer.camera(leg: place.leg, sMM: place.sMM).eye
            let (side, cell) = (WorldGroundTile.sideMM, WorldGroundTile.cellMM)
            func down(_ value: Int, _ by: Int) -> Int { Int((Double(value) / Double(by)).rounded(.down)) }
            let id = WorldGroundTile.ID(x: down(eye.x, side), z: down(eye.z, side))
            let (column, row) = ((eye.x - id.x * side) / cell, (eye.z - id.z * side) / cell)
            let tile = world.composer.tile(id)
            let highest = [0, 1].flatMap { r in [0, 1].map { c in
                tile.grid[(row + r) * WorldGroundTile.corners + column + c].position.y
            } }.max() ?? 0
            // The slack it trails by, and two metres more.
            #expect(eye.y - highest > Int(VistaFollow.slack * 1000) + 2_000, "at \(alongMM)")
        }
    }

    // MARK: Fire and rain

    @Test("A fire is never still, never out and never flashes, and two do not keep time")
    func firelight() {
        let (one, other) = (WorldPoint(1_000, 0, -4_000), WorldPoint(-52_300, 0, 900))
        var together = 0
        for frame in 0..<3_600 {
            let (now, next) = (Double(frame) / 60, Double(frame + 1) / 60)
            let strength = VistaFirelight.strength(at: now, of: one)
            #expect(strength >= VistaFirelight.dimmest && strength <= 1)
            #expect(abs(VistaFirelight.strength(at: next, of: one) - strength) < 0.03)
            if abs(VistaFirelight.strength(at: now, of: other) - strength) < 0.005 { together += 1 }
        }
        #expect(together < 900)
        let things = [thing(.tree, x: 0, z: 0), thing(.light, x: 1, z: 0), thing(.fire, x: 2, z: 0), thing(.light, x: 3, z: 0)]
        #expect(VistaFirelight.lit(things).map(\.kind) == [.light, .fire])
        #expect(VistaFirelight.lit(things, most: 1).map(\.kind) == [.light])
    }

    private func air(rain: Int, wind: Int) -> WorldAir {
        WorldAir(
            weather: "rain", haze: WorldTint(0, 0, 0), hazeFromMM: 1, hazeToMM: 2, hazePerMille: 0, rainPerMille: rain,
            windMMPerSecond: wind, windToward: WorldFacing(xE6: 600_000, zE6: 800_000))
    }

    @Test("Rain falls to the ground, leans with the wind, and is never more than a phone is asked to draw")
    func rain() throws {
        #expect(VistaRain(air(rain: 0, wind: 9_000)) == nil)
        for (wet, wind) in [(350, 2_000), (1_000, 0), (4_000, 40_000)] {
            let rain = try #require(VistaRain(air(rain: wet, wind: wind)))
            #expect(rain.dropsPerSecond * Float(rain.lifeSeconds) <= VistaRain.most + 0.01)
            #expect(-rain.velocity.y * Float(rain.lifeSeconds) >= VistaRain.dropMetres - 0.01)
            #expect((rain.velocity.x * rain.velocity.x + rain.velocity.z * rain.velocity.z).squareRoot() <= -rain.velocity.y / 2 + 0.01)
        }
        let (light, heavy) = (try #require(VistaRain(air(rain: 350, wind: 0))), try #require(VistaRain(air(rain: 1_000, wind: 0))))
        #expect(light.dropsPerSecond < heavy.dropsPerSecond)
        let fewer = try #require(VistaRain(air(rain: 1_000, wind: 0), share: 0.4))
        #expect(abs(fewer.dropsPerSecond - heavy.dropsPerSecond * 0.4) < 0.01)
        #expect(fewer.velocity == heavy.velocity)
    }

    // MARK: The days and the weather on the traveller

    @Test("As wet as the rain is heavy, and never more than wet through")
    func wetness() {
        #expect([0, 100, 350, 640, 1_000, 9_000].map { air(rain: $0, wind: 0).wetness } == [0, 0, 0.25, 0.75, 1, 1])
    }

    @Test("Every day away adds the same dust, until the day that muscles begin to lose levels")
    func dust() {
        #expect(VistaDust.lies(after: -1) == 0)
        #expect(VistaDust.lies(after: 0) == 0)
        let days = (0...VistaDust.days).map(VistaDust.lies(after:))
        for (one, next) in zip(days, days.dropFirst()) { #expect(abs(next - one - 1 / Float(VistaDust.days)) < 0.0001) }
        #expect(days.last == 1)
        #expect(VistaDust.lies(after: 400) == 1)
        #expect(Double(VistaDust.days) == SkillDecay.Rules.default.lifting.graceDays)
    }

    // MARK: Models let go

    @Test("Models out of sight are let go, the longest unused first, and none in use ever is")
    func surplus() throws {
        let rows = [("tree_moor_01", 1_500), ("tree_moor_02", 1_500), ("rock_moor_01", 800), ("ruin_moor_01", 4_000)].map { asset, triangles in
            #"{"asset":"\#(asset)","file":"\#(asset).usdz","heightMM":1000,"triangles":\#(triangles),"materials":1,"approvedIn":"AD-000"}"#
        }
        let register = try VistaMeshRegister(manifest: Data(#"{"version":1,"meshes":[\#(rows.joined(separator: ","))]}"#.utf8))
        #expect(register.refused.isEmpty)
        let held = ["ruin_moor_01", "tree_moor_01", "rock_moor_01", "tree_moor_02"]
        #expect(register.surplus(held: held, inUse: []) == [])
        #expect(register.surplus(held: held, inUse: ["ruin_moor_01"], sparing: 2_300) == ["tree_moor_01"])
        #expect(register.surplus(held: held, inUse: ["ruin_moor_01"], sparing: 0) == ["tree_moor_01", "rock_moor_01", "tree_moor_02"])
        #expect(register.surplus(held: held, inUse: Set(held), sparing: 0) == [])
    }
}
