import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// The ground and the blocks as meshes (wd-journey-view).
@Suite("Vista meshes")
struct VistaMeshTests {
    /// A tile sloping up along +X, the road down one side and water in one corner.
    private func tile(x: Int = 0, z: Int = 0, wet: Bool = true) -> WorldGroundTile {
        let side = WorldGroundTile.corners
        let id = WorldGroundTile.ID(x: x, z: z)
        return WorldGroundTile(
            id: id,
            grid: (0..<side * side).map { index in
                let (column, row) = (index % side, index / side)
                return WorldGroundTile.Corner(
                    position: WorldPoint(
                        x * WorldGroundTile.sideMM + column * WorldGroundTile.cellMM, column * 100,
                        z * WorldGroundTile.sideMM + row * WorldGroundTile.cellMM),
                    normal: SIMD3(0, 1, 0), ground: WorldTint(0, 255, 0), earth: WorldTint(255, 0, 0),
                    roadPerMille: column == 0 ? 1000 : 0, acrossMM: column * 500, shadePerMille: column == 7 ? 500 : 0,
                    waterMM: wet && column < 3 && row < 3 ? 250 : nil)
            },
            scatter: [
                .init(kind: .grass, look: 1, position: WorldPoint(1, 0, 1), facing: WorldFacing(xE6: 0, zE6: 1_000_000), heightMM: 200),
                .init(kind: .grass, look: 1, position: WorldPoint(9, 0, 1), facing: WorldFacing(xE6: 0, zE6: 1_000_000), heightMM: 200),
                .init(kind: .pebble, look: 0, position: WorldPoint(5, 0, 5), facing: WorldFacing(xE6: 0, zE6: 1_000_000), heightMM: 60),
            ])
    }

    /// Twice the area of a triangle, as an arrow out of its lit side.
    private func out(_ mesh: VistaMeshData, _ triangle: Int) -> SIMD3<Float> {
        let corner = (0..<3).map { mesh.vertices[Int(mesh.indices[triangle * 3 + $0])].position }
        let (a, b) = (corner[1] - corner[0], corner[2] - corner[0])
        return SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    @Test("Land is measured from its own tile, faces up, and carries the road beside what grows")
    func ground() throws {
        let far = tile(x: 250, z: -31)
        let mesh = VistaMeshData.ground(far)
        #expect(mesh.triangles == 512 && mesh.vertices.count == 289)
        #expect((0..<mesh.triangles).allSatisfy { out(mesh, $0).y > 0 })
        let bounds = try #require(mesh.bounds)
        #expect(bounds.low.x == 0 && bounds.low.z == 0 && abs(bounds.high.x - 8) < 0.001 && abs(bounds.high.z - 8) < 0.001)
        #expect(far.origin == SIMD3(2_000, 0, -248))
        func isNear(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Bool { ((a - b) * (a - b)).sum() < 1e-6 }
        #expect(isNear(mesh.vertices[0].colour, SIMD4(0, 1, 0, 1)) && isNear(mesh.vertices[0].road, SIMD4(1, 0, 0, 0)))
        #expect(isNear(mesh.vertices[5].colour, SIMD4(0, 1, 0, 0)) && isNear(mesh.vertices[5].road, SIMD4(1, 0, 0, 2.5)))
        // Shade takes from both colours, and from neither how much road shows nor how far it is.
        #expect(isNear(mesh.vertices[7].colour, SIMD4(0, 0.5, 0, 0)) && isNear(mesh.vertices[7].road, SIMD4(0.5, 0, 0, 3.5)))
    }

    @Test("Water lies over every cell with a wet corner, level, and a dry tile has none")
    func water() throws {
        #expect(VistaMeshData.water(tile(wet: false)) == nil)
        let water = try #require(VistaMeshData.water(tile()))
        // Wet corners 0 to 2 each way touch the cells 0 to 2: nine of them.
        #expect(water.triangles == 18 && water.vertices.count == 16)
        #expect(water.vertices.allSatisfy { $0.position.y == 0.25 })
        #expect((0..<water.triangles).allSatisfy { out(water, $0).y > 0 })
        #expect(Set(water.vertices.map(\.colour.w)).max() == 0.25)
        #expect(water.vertices.allSatisfy { (0...1).contains($0.colour.w) })
    }

    @Test("A plain block stands on the ground at the size asked for, every side facing out")
    func block() throws {
        let mesh = VistaMeshData.block(halfWidth: 1.5, height: 3.2, colour: WorldTint(80, 90, 60))
        let bounds = try #require(mesh.bounds)
        #expect(bounds.low == SIMD3(-1.5, 0, -1.5) && bounds.high == SIMD3(1.5, 3.2, 1.5))
        let middle = SIMD3<Float>(0, 1.6, 0)
        for triangle in 0..<mesh.triangles {
            let corner = mesh.vertices[Int(mesh.indices[triangle * 3])]
            #expect((out(mesh, triangle) * (corner.position - middle)).sum() > 0)
            #expect((corner.normal * corner.normal).sum() > 0.999)
        }
    }

    @Test("Only what is new is drawn and only what is gone is taken away")
    func change() {
        let change = VistaChange(from: ["a", "b"], to: ["c", "b", "d"])
        #expect(change.add == ["c", "d"] && change.remove == ["a"])
        #expect(VistaChange(from: ["a"], to: ["a"]).isNothing)
    }

    @Test("Growth costs one draw for each of its models, however much there is")
    func cost() {
        let cost = VistaCost.of(things: [], tiles: [tile(), tile(x: 1, wet: false)], register: .empty)
        // Two of land, one of water, one of grass, one of pebbles.
        #expect(cost.draws == 5)
        #expect(cost.triangles == 512 * 2 + 18 + 6 * 10)
        #expect(cost.fits(.limit))
    }
}

/// Models arrive by a file and a row, and a bad row is never drawn.
@Suite("Vista mesh register")
struct VistaMeshRegisterTests {
    private func manifest(_ rows: [String], version: Int = 1) -> Data {
        Data("{\"version\":\(version),\"meshes\":[\(rows.joined(separator: ","))]}".utf8)
    }

    private func row(
        _ asset: String, file: String? = nil, height: Int = 3_000, triangles: Int = 200, materials: Int = 1,
        approved: String = "AD-030"
    ) -> String {
        """
        {"asset":"\(asset)","file":"\(file ?? asset + ".usdz")","heightMM":\(height),"triangles":\(triangles),\
        "materials":\(materials),"approvedIn":"\(approved)"}
        """
    }

    @Test("An approved model is found by the id the scene asks for; anything else is a block")
    func found() throws {
        let register = try VistaMeshRegister(manifest: manifest([row("tree_moor_02"), row("grass_1", triangles: 12), row("boss_anvil", triangles: 5_900)]))
        #expect(register.count == 3 && register.refused.isEmpty)
        #expect(register.entry(for: "tree_moor_02")?.file == "tree_moor_02.usdz")
        #expect(register.entry(for: "tree_moor_03") == nil)
    }

    @Test("A row without a decision, too heavy, outside its folder or for nothing is left out and named")
    func refused() throws {
        let register = try VistaMeshRegister(manifest: manifest([
            row("tree_moor_01", approved: ""), row("tree_moor_02", triangles: 1_501), row("rock_moor_01", file: "../secret.usdz"),
            row("unicorn_01"), row("marker_moor_01", height: 0), row("grass_0", triangles: 200), row("chest", materials: 9),
            row("fire"), row("fire"),
        ]))
        #expect(register.count == 1 && register.refused.count == 8)
        #expect(register.refused.contains("tree_moor_02: 1501 triangles, limit 1500"))
    }

    @Test("A manifest it cannot read is an error, not an empty world")
    func unreadable() {
        #expect(throws: VistaMeshRegister.Fault.unreadable) { try VistaMeshRegister(manifest: Data("{}".utf8)) }
        #expect(throws: VistaMeshRegister.Fault.version(2)) { try VistaMeshRegister(manifest: manifest([], version: 2)) }
    }

    @Test("Every kind of thing has a limit, a colour and a size")
    func everyKind() {
        for kind in WorldThing.Kind.allCases {
            #expect(VistaMeshRegister.triangleLimit(kind) > 0)
            #expect(VistaMeshRegister.triangleLimit(asset: kind.rawValue) == VistaMeshRegister.triangleLimit(kind))
        }
    }
}

@Suite("Vista light")
struct VistaLookTests {
    private func look(key: Int = 1000, sky: Int = 500, shadow: Int = 650, rig: String = "day", rain: Int = 0) -> VistaLook {
        VistaLook(
            light: WorldLighting(
                rig: rig, toward: WorldPoint(-600_000, -707_000, 370_000), key: WorldTint(255, 244, 226), keyPerMille: key,
                sky: WorldTint(168, 186, 205), skyPerMille: sky, shadowPerMille: shadow),
            air: WorldAir(
                weather: "clear", haze: WorldTint(150, 160, 170), hazeFromMM: 30_000, hazeToMM: 60_000, hazePerMille: 350,
                rainPerMille: rain, windMMPerSecond: 2_000, windToward: WorldFacing(xE6: 1_000_000, zE6: 0)))
    }

    @Test("Midday is the measure: half the sun is half the light, half the sky one step down")
    func measures() {
        #expect(look().keyLux == VistaLook.middayLux && look().skyExponent == 0)
        #expect(look(key: 500).keyLux == VistaLook.middayLux / 2 && look(sky: 250).skyExponent == -1)
        #expect(look(sky: 0).skyExponent.isFinite)
        #expect(look().castsShadows && !look(shadow: 150).castsShadows)
        #expect(look().keyDirection.y < 0)
    }

    @Test("The sky runs from the ground's light through the haze to overhead, and haze is in metres")
    func skyAndHaze() {
        let look = look(rain: 250)
        #expect(look.sky(toward: SIMD3(0, 1, 0)) == look.zenith && look.sky(toward: SIMD3(0, -1, 0)) == look.bounce)
        #expect(look.haze.reach == SIMD4(30, 60, 0.25, 0) && look.haze.wind == SIMD4(1, 0, 2, 0))
        #expect(look.haze.colour.w == 0.35)
    }

    @Test("The edge of the world is warm towards the sun and cool away from it")
    func warmSide() {
        let look = look()
        let level = SIMD3<Float>(0.8512, 0, -0.5249)
        let (near, far) = (look.sky(toward: level), look.sky(toward: -level))
        #expect(far == look.horizon)
        #expect(near.red - near.blue > far.red - far.blue)
    }

    @Test("Only a clear sun edges things: none by night, in rain or through cloud")
    func edge() {
        #expect(look().haze.sun == SIMD4(0.6, 0.707, -0.37, VistaLook.edgeLight))
        #expect(look(rig: "night").haze.sun.w == 0 && look(shadow: 150).haze.sun.w == 0 && look(rain: 250).haze.sun.w == 0)
        #expect(look(key: 500).haze.sun.w == VistaLook.edgeLight / 2)
    }
}
