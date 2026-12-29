import Testing

@testable import IronroadCore

/// The scene the journey view draws (`wd-composer`). What stands where is held
/// to rules here, not to a golden file, so a colour or a size can be tuned
/// without rewriting anything.
@Suite("World scenes")
struct WorldSceneTests {
    /// A generated region with forks and short cuts, in several lands.
    private static let wild = try! WorldGenerator.generate(
        version: "1.0.0", seed: 0x1234_5678_9ABC_DEF0, levels: Array(repeating: 40, count: 15))
    private static let wilds = try! WorldSceneComposer(region: wild)
    private static let lowlands = try! WorldSceneComposer(region: .lowlands)

    /// A short road through one land.
    private static func road(in biome: String) throws -> WorldSceneComposer {
        try WorldSceneComposer(region: WorldGenerator.road(
            id: biome, name: biome, seed: FNV1a64.hash(biome.utf8), biome: biome, boss: "warden", legMetres: 130,
            stops: [("start", "waypoint", "Start"), ("camp", "campfire", "Camp"), ("end", "boss", "End")]))
    }

    private static func scene(
        _ composer: WorldSceneComposer, _ leg: String, _ sMM: Int, hour: Int = 12, stops: [WorldNodeState] = [],
        gates: [String: WorldGate] = [:]
    ) throws -> WorldScene {
        try composer.scene(leg: leg, sMM: sMM, day: 20_000, hour: hour, stops: stops, gates: gates)
    }

    /// Places all along a region: every `step` of every leg.
    private static func places(_ region: WorldRegion, every step: Int) -> [(leg: String, sMM: Int)] {
        region.legs.flatMap { leg in stride(from: 0, through: leg.arcMM, by: step).map { (leg.id, $0) } }
    }

    // MARK: The same every time

    @Test("The same region and place give the same scene and ground")
    func sameEveryTime() throws {
        let again = try WorldSceneComposer(region: Self.wild)
        let leg = Self.wild.legs[2].id
        let scene = try Self.scene(Self.wilds, leg, 31_000)
        #expect(try scene == Self.scene(again, leg, 31_000))
        for id in scene.tiles.prefix(4) { #expect(Self.wilds.tile(id) == again.tile(id)) }
        #expect(!scene.things.isEmpty && !scene.tiles.isEmpty)
    }

    @Test("Nothing moves as the traveller walks, from one leg to the next")
    func nothingMoves() throws {
        var known: [String: WorldThing] = [:]
        for place in Self.places(Self.wild, every: 9_000) {
            let scene = try Self.scene(Self.wilds, place.leg, place.sMM)
            #expect(Set(scene.things.map(\.id)).count == scene.things.count)
            for thing in scene.things {
                if let before = known[thing.id] {
                    #expect(before.position == thing.position && before.facing == thing.facing)
                    #expect(before.asset == thing.asset && before.heightMM == thing.heightMM)
                }
                known[thing.id] = thing
            }
        }
        #expect(known.count > 100)
    }

    @Test("What is new in a scene comes in at its edge, not in the open")
    func nothingPops() throws {
        let leg = Self.lowlands.region.legs[1]
        var before: Set<String>?
        for s in stride(from: 0, through: leg.arcMM, by: 1_000) {
            let scene = try Self.scene(Self.lowlands, leg.id, s)
            if let before {
                for thing in scene.things where !before.contains(thing.id) {
                    let middle = WorldPoint(thing.position.x, thing.position.y + thing.heightMM / 2, thing.position.z)
                    guard let at = scene.camera.project(middle, in: .approved) else { continue }
                    let size = WorldViewport.approved
                    let isInside = at.x > 20 && at.x < Double(size.width) - 20 && at.y > 20 && at.y < Double(size.height) - 20
                    #expect(!isInside, "\(thing.id) appears at \(at) from \(s)")
                }
            }
            before = Set(scene.things.map(\.id))
        }
    }

    // MARK: The approved framing

    @Test("The traveller is the approved size, in the approved place, everywhere")
    func approvedFraming() throws {
        for composer in [Self.wilds, Self.lowlands] {
            for place in Self.places(composer.region, every: 11_000) {
                let camera = try composer.camera(leg: place.leg, sMM: place.sMM)
                let foot = try composer.traveller(leg: place.leg, sMM: place.sMM).position
                let size = WorldViewport.approved
                let feet = try #require(camera.project(foot, in: size))
                let head = try #require(camera.project(WorldPoint(foot.x, foot.y + 1_800, foot.z), in: size))
                #expect((95...101).contains(feet.y - head.y), "\(place)")
                #expect((0.58...0.61).contains(feet.y / Double(size.height)), "\(place)")
                #expect(abs(feet.x - Double(size.width) / 2) < 2, "\(place)")
            }
        }
    }

    @Test("There is ground under every part of the picture, and no sky")
    func groundFillsThePicture() throws {
        for (composer, leg) in [(Self.lowlands, 3), (Self.wilds, 1), (Self.wilds, 6)] {
            let scene = try Self.scene(composer, composer.region.legs[leg].id, 44_000)
            let tiles = Set(scene.tiles)
            let view = WorldView(scene.camera, .approved)
            let across = scene.camera.halfHeight * 367 / 609
            for (right, up) in [(-1.0, 1.0), (1, 1), (0, 1), (-1, 0), (1, 0), (-1, -1), (1, -1)] {
                let (r, u) = (right * across, up * scene.camera.halfHeight)
                let ray = (
                    x: view.into.x + r * view.right.x + u * view.up.x, y: view.into.y + u * view.up.y,
                    z: view.into.z + r * view.right.z + u * view.up.z)
                #expect(ray.y < 0, "the horizon is in the picture")
                // Where this edge of the picture meets the ground as it lies, and a metre further on.
                let noise = composer.surface.noise
                func at(_ far: Double) -> WorldPoint {
                    WorldPoint(
                        scene.camera.eye.x + Int(far * ray.x), scene.camera.eye.y + Int(far * ray.y), scene.camera.eye.z + Int(far * ray.z))
                }
                let far = try #require(stride(from: 1_000.0, through: 70_000, by: 200).first {
                    at($0).y <= composer.surface.height(x: at($0).x, z: at($0).z, noise: noise)
                })
                for point in [at(far), at(far + 1_000)] {
                    let id = WorldGroundTile.ID(x: WorldMath.floorDiv(point.x, 8_000), z: WorldMath.floorDiv(point.z, 8_000))
                    #expect(tiles.contains(id), "\(right), \(up)")
                }
            }
        }
    }

    @Test("The camera glides: no jump along a leg, and none at a stop")
    func cameraGlides() throws {
        let region = Self.lowlands.region
        var last: WorldCamera?
        for leg in region.legs {
            for s in stride(from: 0, through: leg.arcMM, by: 500) + [leg.arcMM] {
                let camera = try Self.lowlands.camera(leg: leg.id, sMM: s)
                if let last {
                    let moved = WorldMath.squaredLength(camera.eye.x - last.eye.x, camera.eye.z - last.eye.z).squareRoot()
                    #expect(moved < 1_200 && abs(camera.eye.y - last.eye.y) < 200, "\(leg.id) \(s)")
                }
                last = camera
            }
        }
        // The end of one leg and the start of the next are one place.
        for (leg, next) in zip(region.legs, region.legs.dropFirst()) {
            #expect(try Self.lowlands.camera(leg: leg.id, sMM: leg.arcMM) == Self.lowlands.camera(leg: next.id, sMM: 0))
        }
    }

    // MARK: Ground

    @Test("Neighbouring tiles agree along the edge they share")
    func tilesMeet() throws {
        let corners = WorldGroundTile.corners
        for id in try Self.scene(Self.wilds, Self.wild.legs[4].id, 20_000).tiles.prefix(3) {
            let tile = Self.wilds.tile(id)
            #expect(tile.grid.count == corners * corners)
            let left = Self.wilds.tile(.init(x: id.x + 1, z: id.z))
            let ahead = Self.wilds.tile(.init(x: id.x, z: id.z + 1))
            for n in 0..<corners {
                #expect(tile.grid[n * corners + corners - 1] == left.grid[n * corners])
                #expect(tile.grid[(corners - 1) * corners + n] == ahead.grid[n])
            }
        }
        #expect(WorldGroundTile.triangles.count == (corners - 1) * (corners - 1) * 6)
        #expect(WorldGroundTile.triangles.max() == UInt32(corners * corners - 1))
    }

    @Test("Every land has a level, dry road, its own colours and its own growth")
    func everyLand() throws {
        var looks: Set<WorldTint> = []
        for biome in WorldRegistry.biomes {
            let composer = try Self.road(in: biome.id)
            let scene = try Self.scene(composer, "start_camp", 60_000)
            #expect(scene.biome == biome.id)
            let noise = composer.surface.noise
            // All of it, in steps shorter than the road's own: between two of those it once lay under water.
            for leg in composer.region.legs {
                for s in stride(from: 0, through: leg.arcMM, by: 500) {
                    let (origin, left, _) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: s)
                    for u in [-1_100.0, 0, 1_100] {
                        let corner = composer.surface.corner(
                            x: origin.x + Int(u * left.0), z: origin.z + Int(u * left.2), noise: noise)
                        #expect(
                            abs(corner.heightMM - Double(origin.y)) < 60 && corner.waterMM == nil, "\(biome.id) \(leg.id) \(s) \(u)")
                    }
                }
            }
            let tile = composer.tile(scene.tiles[0])
            looks.insert(tile.grid[0].earth)
            #expect(!tile.scatter.isEmpty)
            #expect(tile.scatter.allSatisfy { $0.kind == .pebble || $0.heightMM >= 120 })
        }
        #expect(looks.count == WorldRegistry.biomes.count)
        // The causeway is the land with water on both sides.
        let causeway = try Self.road(in: "flooded_causeway")
        #expect(try Self.scene(causeway, "start_camp", 60_000).tiles.contains { causeway.tile($0).isWet })
    }

    @Test("Growth is thick by the road and round what stands there, thin further off, and never in the way")
    func whereItGrows() {
        func place(road: Int = 0, from: Int, thing: Int? = nil, clump: Double = 1) -> WorldGrowth.Place {
            .init(roadPerMille: road, fromRoadMM: from, fromThingMM: thing, clump: clump)
        }
        for kind in WorldGroundTile.Scatter.Kind.allCases {
            // Nothing grows through a thing.
            #expect(kind.thickness(at: place(from: 3_000, thing: 0)) == 0)
            #expect(kind.thickness(at: place(from: 2_000)) >= kind.thickness(at: place(from: 8_000)))
            #expect((0...1_000).contains(kind.thickness(at: place(road: 500, from: 1_000, thing: 100))))
        }
        for kind in [WorldGroundTile.Scatter.Kind.grass, .flower, .shrub] {
            // The middle of the road is bare, and a boulder's foot is not.
            #expect(kind.thickness(at: place(road: 1_000, from: 0)) == 0)
            #expect(kind.thickness(at: place(from: 6_000, thing: 100, clump: 0)) > kind.thickness(at: place(from: 6_000, clump: 0)))
        }
        // Tufts reach into the road's edge, and stones lie along it.
        #expect(WorldGroundTile.Scatter.Kind.grass.thickness(at: place(road: 500, from: 1_000)) > 300)
        #expect(WorldGroundTile.Scatter.Kind.pebble.thickness(at: place(road: 500, from: 1_000)) == 1_000)
        // No bare gaps by the road, even between the clumps; further off, mostly gaps.
        #expect(WorldGroundTile.Scatter.Kind.grass.thickness(at: place(from: 1_800, clump: 0)) >= 750)
        #expect(WorldGroundTile.Scatter.Kind.grass.thickness(at: place(from: 7_000, clump: 0)) < 100)
    }

    @Test("The road lies lower than what grows beside it, and trees and boulders darken the ground round them")
    func sunkAndShaded() throws {
        let leg = Self.wild.legs[0]
        let (surface, noise) = (Self.wilds.surface, Self.wilds.surface.noise)
        // Nothing here stands on a slope of its own: only the difference from the road's own line is asked for.
        let middles = stride(from: 20_000, through: leg.arcMM - 20_000, by: 5_000).map { s -> Double in
            let (origin, _, _) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: s)
            return surface.corner(x: origin.x, z: origin.z, noise: noise).heightMM - Double(origin.y)
        }
        #expect(middles.min()! > -50 && middles.reduce(0, +) / Double(middles.count) < -20)

        let foot = WorldGrowth.Foot(x: 0, z: 0, radiusMM: 200, shadeMM: 1_000)
        #expect(foot.shade(x: 0, z: 0) == WorldGrowth.shadePerMille && foot.shade(x: 700, z: 0) == WorldGrowth.shadePerMille / 2)
        #expect(foot.shade(x: 0, z: 1_200) == 0)
        #expect(WorldGrowth.Foot(x: 0, z: 0, radiusMM: 200, shadeMM: 0).shade(x: 0, z: 0) == 0)

        let tree = try #require(Self.wilds.wayside.roadside.first { $0.kind == .tree })
        let side = WorldGroundTile.sideMM
        let tile = Self.wilds.tile(.init(
            x: WorldMath.floorDiv(tree.position.x, side), z: WorldMath.floorDiv(tree.position.z, side)))
        #expect(tile.grid.contains { $0.shadePerMille > WorldGrowth.shadePerMille / 3 })
    }

    @Test("The road's middle is where the ground says it is")
    func across() throws {
        let leg = Self.wild.legs[0]
        let (origin, left, _) = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: 40_000)
        for u in [-900, 0, 900] {
            let corner = Self.wilds.surface.corner(
                x: origin.x + Int(Double(u) * left.0), z: origin.z + Int(Double(u) * left.2), noise: Self.wilds.surface.noise)
            #expect(abs(corner.acrossMM - u) < 120, "\(u)")
        }
    }

    // MARK: Things

    @Test("Nothing stands in the road, on any branch of it")
    func theRoadIsClear() {
        let noise = Self.wilds.surface.noise
        for spot in Self.wilds.wayside.roadside {
            let column = Self.wilds.surface.terrain.column(x: spot.position.x, z: spot.position.z, noise: noise)
            #expect(WorldSurface.fromMiddle(column) >= 1_200 + Double(spot.radiusMM), "\(spot.id)")
        }
    }

    @Test("Things stand on the ground that is drawn, neither floating nor buried")
    func nothingFloats() throws {
        for thing in try Self.scene(Self.wilds, Self.wild.legs[3].id, 50_000).things.prefix(12) {
            let side = WorldGroundTile.sideMM
            let id = WorldGroundTile.ID(
                x: WorldMath.floorDiv(thing.position.x, side), z: WorldMath.floorDiv(thing.position.z, side))
            let heights = Self.wilds.tile(id).grid.filter {
                abs($0.position.x - thing.position.x) <= 500 && abs($0.position.z - thing.position.z) <= 500
            }.map(\.position.y)
            #expect(thing.position.y <= heights.max()! && thing.position.y >= heights.min()! - thing.radiusMM, "\(thing.id)")
        }
    }

    @Test("Every landmark is well inside the picture for five metres of the walk, before the traveller passes it")
    func landmarksAreSeen() throws {
        for composer in [Self.lowlands, Self.wilds] {
            for spot in composer.wayside.roadside {
                guard let passed = spot.landmark else { continue }
                let leg = composer.region.legs[passed.leg].id
                let middle = WorldPoint(spot.position.x, spot.position.y + spot.heightMM / 2, spot.position.z)
                let seen = try stride(from: 0, through: 20_000, by: 1_000).filter { back in
                    let camera = try composer.camera(leg: leg, sMM: passed.sMM - back)
                    guard let at = camera.project(middle, in: .approved) else { return false }
                    return at.x > 0 && at.x < 367 && at.y > 0 && at.y < 609
                }
                #expect(seen.count >= 5, "\(leg) \(spot.id) \(seen)")
                let scene = try Self.scene(composer, leg, passed.sMM - 9_000)
                #expect(scene.things.first { $0.isLandmark }?.id == spot.id)
            }
        }
    }

    @Test("Nothing stands between the camera and the traveller but a short cut's gate just behind them, which is marked")
    func nothingHidesTheTraveller() throws {
        var gates = 0
        for place in Self.places(Self.wild, every: 4_000) {
            let scene = try Self.scene(Self.wilds, place.leg, place.sMM)
            // The gate stands two metres along its road, for the traveller to
            // walk through, and beside the start of the road next to it. The
            // view fades what is marked (`VistaSight`).
            let between = scene.things.filter { $0.veils }
            #expect(between.allSatisfy { $0.kind == .gate && place.sMM < 6_000 }, "\(place) \(between.map { $0.id })")
            gates += between.count
            // The same again from the picture itself, not from the lines of sight.
            let foot = scene.traveller.position
            let chest = try #require(scene.camera.project(WorldPoint(foot.x, foot.y + 1_300, foot.z), in: .approved))
            for thing in scene.things {
                let top = WorldPoint(thing.position.x, thing.position.y + thing.heightMM, thing.position.z)
                guard let low = scene.camera.project(thing.position, in: .approved),
                    let high = scene.camera.project(top, in: .approved), low.depthMM < chest.depthMM
                else { continue }
                // 836.6 points to a millimetre, one millimetre from the camera.
                let half = Double(thing.spreadMM) * 836.6 / low.depthMM
                let covers = abs(low.x - chest.x) < half && chest.y < low.y && chest.y > high.y
                #expect(!covers, "\(thing.id) from \(place)")
            }
        }
        #expect(gates > 0, "no gate was walked through")
    }

    @Test("A stop shows what the player has done there")
    func stopsShowTheirState() throws {
        func kinds(_ stop: String, _ state: WorldNodeState? = nil) throws -> [WorldThing.Kind: WorldThing.State?] {
            let place = try #require(Self.lowlands.arrival(at: stop))
            let scene = try Self.scene(Self.lowlands, place.leg, place.sMM, stops: state.map { [$0] } ?? [])
            return Dictionary(
                scene.things.filter { $0.id.hasPrefix(stop + "/") }.map { ($0.kind, $0.state) }, uniquingKeysWith: { $1 })
        }
        #expect(try Set(kinds("hearth").keys) == [.fire, .bedroll])
        #expect(try Set(kinds("hearth", .init(node: "hearth", state: "reached", upgradeOffered: true)).keys)
            == [.fire, .bedroll, .anvil, .smith])
        #expect(try Set(kinds("pedlar").keys) == [.stall, .pedlar])
        #expect(try kinds("cache") == [.chest: .shut])
        #expect(try kinds("cache", .init(node: "cache", state: "spent")) == [.chest: .open])
        #expect(try Set(kinds("moor").keys) == [.monster])
        #expect(try Set(kinds("moor", .init(node: "moor", state: "reached", pile: true)).keys) == [.monster, .pile])
        #expect(try kinds("moor", .init(node: "moor", state: "spent")).isEmpty)
        #expect(try Set(kinds("anvil").keys) == [.boss, .sentry])
        #expect(try kinds("anvil", .init(node: "anvil", state: "spent")).isEmpty)
    }

    @Test("The boss is seen whole from where the traveller stops")
    func theBossFits() throws {
        let place = try #require(Self.lowlands.arrival(at: "anvil"))
        let scene = try Self.scene(Self.lowlands, place.leg, place.sMM)
        let boss = try #require(scene.things.first { $0.kind == .boss })
        let head = WorldPoint(boss.position.x, boss.position.y + boss.heightMM, boss.position.z)
        #expect(try #require(scene.camera.project(head, in: .approved)).y > 0)
        #expect(boss.asset == "boss_anvil" && boss.isLandmark)
    }

    @Test("The traveller can walk on past a cairn and a place to gather")
    func theWayOnIsFree() throws {
        for spot in Self.lowlands.wayside.staged where spot.kind == .cairn || spot.kind == .yield {
            let column = Self.lowlands.surface.terrain.column(
                x: spot.position.x, z: spot.position.z, noise: Self.lowlands.surface.noise)
            #expect(WorldSurface.fromMiddle(column) >= Double(spot.radiusMM) + 600, "\(spot.id)")
        }
    }

    @Test("A short cut's gate is locked until it is told otherwise")
    func gates() throws {
        let leg = try #require(Self.wild.legs.first { $0.kind == "shortcut" })
        func gate(_ gates: [String: WorldGate]) throws -> WorldThing.State? {
            let things = try Self.scene(Self.wilds, leg.id, 0, gates: gates).things
            return try #require(things.first { $0.id == leg.id + "/gate" }).state
        }
        #expect(try gate([:]) == .locked)
        #expect(try gate([leg.id: .open]) == .open)
    }

    // MARK: Light and air

    @Test("By day the light comes from the left and above, and the traveller is never in the haze")
    func lightAndAir() throws {
        for hour in 0..<24 {
            for day in 20_000..<20_012 {
                let scene = try Self.lowlands.scene(leg: "gate_banner", sMM: 30_000, day: day, hour: hour)
                let toward = scene.light.toward
                let length = (Double(toward.x) * Double(toward.x) + Double(toward.y) * Double(toward.y)
                    + Double(toward.z) * Double(toward.z)).squareRoot()
                #expect(abs(length - 1_000_000) < 10 && toward.y < 0)
                // +X is the left, so light from the left travels towards −X.
                if scene.light.rig == "day" { #expect(toward.x < 0) }
                #expect(scene.air.hazeFromMM > 14_000 && scene.air.hazeToMM > scene.air.hazeFromMM)
                #expect((scene.air.rainPerMille > 0) == ["drizzle", "rain"].contains(scene.air.weather))
            }
        }
    }

    @Test("Whole degrees agree with the axes and turn the right way")
    func facings() {
        #expect(WorldFacing(degrees: 0) == WorldFacing(xE6: 0, zE6: 1_000_000))
        #expect(WorldFacing(degrees: 90) == WorldFacing(xE6: 1_000_000, zE6: 0))
        #expect(WorldFacing(degrees: 180) == WorldFacing(xE6: 0, zE6: -1_000_000))
        #expect(WorldFacing(degrees: -90) == WorldFacing(xE6: -1_000_000, zE6: 0))
        #expect(WorldFacing(degrees: 30) == WorldFacing(xE6: 500_000, zE6: 866_025))
        #expect(WorldFacing(degrees: 90).turned(degrees: 90) == WorldFacing(degrees: 180))
        // `turn` is the quaternion a view uses: 90 degrees is half the root of two twice.
        let turn = WorldFacing(degrees: 90).turn
        #expect(abs(turn.y - 0.7071) < 0.0001 && abs(turn.w - 0.7071) < 0.0001)
    }

    @Test("A place that does not exist is refused")
    func refusals() {
        #expect(throws: WorldComposeError.unknownLeg("nowhere")) { try Self.scene(Self.lowlands, "nowhere", 0) }
        #expect(throws: WorldComposeError.self) { try Self.scene(Self.lowlands, "gate_banner", 999_999_999) }
        #expect(Self.lowlands.arrival(at: "nowhere") == nil)
    }
}
