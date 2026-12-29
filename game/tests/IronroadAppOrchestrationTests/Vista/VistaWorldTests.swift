import Foundation
import Testing

@testable import IronroadAppOrchestration
@testable import IronroadCore

/// The first region described and measured, as the view will ask for it.
@Suite("Vista world")
struct VistaWorldTests {
    private static let world = Result { try VistaWorld(region: .lowlands) }
    private let noon = VistaHour(day: 20_815, hour: 12)
    /// The models that are in the app, and the list of them.
    private static let meshes = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("app/sources/iOS/Resources/WorldMeshes")

    private func picture(
        _ alongMM: Int, _ time: VistaHour? = nil, stops: VistaStops = VistaStops(), without drawn: Set<WorldGroundTile.ID> = []
    ) async throws -> VistaWorld.Picture {
        try await Self.world.get().picture(
            alongMM: alongMM, time: time ?? noon, viewport: .approved, stops: stops, without: drawn)
    }

    @Test("Only ground not yet drawn is worked out again")
    func onlyNewGround() async throws {
        let first = try await picture(300_000)
        #expect(!first.ground.isEmpty && first.ground.map(\.tile.id) == first.scene.tiles)
        let drawn = Set(first.scene.tiles)
        #expect(try await picture(300_000, without: drawn).ground.isEmpty)
        let further = try await picture(304_000, without: drawn)
        #expect(further.ground.count < further.scene.tiles.count / 2)
    }

    @Test("Any place on the road can be drawn within what a phone has", arguments: [0, 60_000, 119_000, 480_000, 777_000, 1_300_000])
    func cost(alongMM: Int) async throws {
        let picture = try await picture(alongMM)
        let register = try VistaMeshRegister(manifest: Data(contentsOf: Self.meshes.appendingPathComponent("WorldMeshes.json")))
        let cost = VistaCost.of(things: picture.scene.things, tiles: picture.ground.map(\.tile), register: register)
        #expect(cost.fits(.limit), "\(cost) with \(picture.ground.count) tiles and \(picture.scene.things.count) things")
        #expect(Set(picture.scene.things.map(\.id)).count == picture.scene.things.count)
    }

    @Test("The traveller keeps their approved place in the picture at every step of a road that bends")
    func framing() async throws {
        let world = try Self.world.get()
        for alongMM in stride(from: 0, through: world.route.lengthMM, by: 7_000) {
            let place = world.route.place(alongMM: alongMM)
            let camera = try world.composer.camera(leg: place.leg, sMM: place.sMM)
            let feet = try world.composer.traveller(leg: place.leg, sMM: place.sMM).position.metres
            let lens = VistaLens(
                eye: camera.eye.metres, aim: camera.aim.metres, verticalFOVDegrees: Float(camera.verticalFOVMDeg) / 1000)
            let aspect = Float(WorldViewport.approved.width) / Float(WorldViewport.approved.height)
            let foot = try #require(lens.spot(of: feet, aspect: aspect))
            let head = try #require(lens.spot(of: feet + SIMD3(0, 1.8, 0), aspect: aspect))
            #expect(foot.isInPicture && abs(foot.across - 0.5) < 0.1 && foot.down > 0.5 && foot.down < 0.7, "at \(alongMM)")
            // The visual standard's 96 to 100 points, with room for a hillside.
            let points = (foot.down - head.down) * Float(WorldViewport.approved.height)
            #expect(points > 84 && points < 104, "\(points) points at \(alongMM)")
        }
    }

    @Test("A chest is open once it is reached, a beaten boss is gone, and a pile lies where it was dropped")
    func whatWasDone() async throws {
        let route = try Self.world.get().route
        func stop(_ kind: String) throws -> Int {
            try #require(WorldMapRegion.lowlands.nodes.first { $0.kind.rawValue == kind }).legIndex
        }
        func things(_ kind: WorldThing.Kind, at stop: Int, _ stops: VistaStops) async throws -> [WorldThing] {
            try await picture(route.alongMM(stop: stop), stops: stops).scene.things.filter { $0.kind == kind }
        }
        let (cache, boss, den) = (try stop("treasure"), try stop("boss"), try stop("den"))
        #expect(route.reached(alongMM: route.alongMM(stop: cache)) == cache)
        #expect(route.reached(alongMM: route.alongMM(stop: cache) - 1) == cache - 1)
        #expect(route.reached(alongMM: 0) == 0)
        #expect(try await things(.chest, at: cache, VistaStops(reached: cache - 1)).map(\.state) == [.shut])
        #expect(try await things(.chest, at: cache, VistaStops(reached: cache)).map(\.state) == [.open])
        #expect(try await things(.boss, at: boss, VistaStops(reached: boss)).count == 1)
        #expect(try await things(.boss, at: boss, VistaStops(bossDefeated: true, reached: boss)).isEmpty)
        #expect(try await things(.pile, at: den, VistaStops(reached: den)).isEmpty)
        #expect(try await things(.pile, at: den, VistaStops(pile: den, reached: den - 1)).count == 1)
    }

    @Test("A region a beaten boss opened is drawn from its document, with the chart's stops by either way of a fork, within what a phone has",
          arguments: [1, 3])
    func anotherRegion(index: Int) async throws {
        let made = try WorldRegionOpening.region(index: index, for: .owner, levels: [:])
        let region = try WorldRegion(document: WorldJSON.parse(made.document.committedText))
        let world = try VistaWorld(region: region)
        let opened = try OpenedRegion(document: made.document).payload
        // By the main road, and then what is on the other way of each fork.
        let stops = opened.stops.enumerated().map { (route: world.route, stop: $0, sent: $1) }
            + (opened.forks ?? []).flatMap { fork in
                fork.ways[1].stops.enumerated().map { (route: world.route(by: [fork.ways[1].id]), stop: fork.fromLeg + 1 + $0, sent: $1) }
            }
        for (route, stop, sent) in stops where stop == 0 || ["den", "gather", "boss"].contains(sent.kind) {
            let picture = try await world.picture(
                alongMM: route.alongMM(stop: stop), on: route, time: noon, viewport: .approved, stops: VistaStops(reached: stop),
                without: [])
            let cost = VistaCost.of(things: picture.scene.things, tiles: picture.ground.map(\.tile), register: .empty)
            #expect(cost.fits(.limit), "\(cost) at \(sent.name)")
            if sent.kind == "den" {
                #expect(picture.scene.things.contains { $0.kind == .monster && $0.asset == sent.speciesID }, "at \(sent.name)")
            }
        }
    }

    /// `wd-shortcuts`
    @Test("A short cut's gate stands where it leaves the road, locked until the player's level opens it")
    func aGate() async throws {
        // Without forks one road in four has one.
        var found: (road: WorldRegion, gate: JourneyRegionPayload.Shortcut)?
        var params = WorldRegionOpening.params(regionIndex: 1)
        params.forksMax = 0
        for seed in UInt64(1)...40 where found == nil {
            guard let road = try? WorldGenerator.generate(
                seed: seed, levels: WorldRegistry.skillIDs.map { _ in 40 }, params: params) else { continue }
            found = try OpenedRegion(document: road.document).payload.shortcuts?.first.map { (road, $0) }
        }
        let (made, gate) = try #require(found)
        let world = try VistaWorld(region: WorldRegion(document: WorldJSON.parse(made.document.committedText)))
        for isOpen in [false, true] {
            let state: WorldThing.State? = isOpen ? .open : .locked
            let picture = try await world.picture(
                alongMM: world.route.alongMM(stop: gate.fromLeg), time: noon, viewport: .approved,
                stops: VistaStops(reached: gate.fromLeg, openGates: isOpen ? [gate.id] : []), without: [])
            #expect(picture.scene.things.filter { $0.kind == .gate }.map(\.state) == [state])
        }
    }

    @Test("The day is the player's own, not Greenwich's")
    func civilDay() {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        #expect(VistaHour(Date(timeIntervalSince1970: 1_798_500_600), in: london) == VistaHour(day: 20_815, hour: 23))
        // Half past midnight in July is still the day before in Greenwich.
        #expect(VistaHour(Date(timeIntervalSince1970: 1_782_862_200), in: london) == VistaHour(day: 20_635, hour: 0))
    }

    @Test("A model could be made for everything a region asks for")
    func names() throws {
        let wayside = try Self.world.get().composer.wayside
        let asked = Set((wayside.roadside + wayside.staged).map(\.asset))
            .union(WorldRegistry.biomes.flatMap { $0.assets.values.flatMap { $0 } + $0.markerAssets })
        #expect(asked.contains("trailStone"))
        #expect(asked.filter { VistaMeshRegister.triangleLimit(asset: $0) == nil }.isEmpty)
    }

    @Test("The list of models in the app can be read, and every model on it is there")
    func manifest() throws {
        let data = try Data(contentsOf: Self.meshes.appendingPathComponent("WorldMeshes.json"))
        let register = try VistaMeshRegister(manifest: data)
        #expect(register.refused.isEmpty, "\(register.refused)")
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.meshes.path).filter { $0.hasSuffix(".usdz") }
        #expect(Set(files) == Set(register.files))
    }
}
