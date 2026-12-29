import Foundation
import Testing

@testable import IronroadCore

/// The Swift world composer against the Python reference (W-DET-02,
/// `wd-composer-swift`): the six committed golden scenes byte for byte, and
/// the sweep of `design/assets/world/parity/1.0.0/`, exported from the reference by
/// `tools/world/composer_sweep.py`. Each hash covers a whole document, so one
/// prop a millimetre out of place fails its region.
@Suite("World composer parity")
struct WorldComposerParityTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private static let sweep: WorldJSON = {
        // A missing or malformed fixture fails every test that reads it.
        (try? WorldJSON.parse(text("design/assets/world/parity/1.0.0/composer-sweep.json"))) ?? .null
    }()

    private static func ints(_ value: WorldJSON) -> [Int] { (value.arrayValue ?? []).compactMap(\.intValue) }
    private static func strings(_ value: WorldJSON) -> [String] { (value.arrayValue ?? []).compactMap(\.stringValue) }

    private static func region(levels: WorldJSON?, params overrides: WorldJSON?, seed: WorldJSON?) throws -> WorldRegion {
        var params = WorldGenParams(generator: "1.0.0")
        if case .object(let fields) = overrides { try params.apply(overrides: fields) }
        return try WorldGenerator.generate(
            version: "1.0.0", seed: #require(UInt64(seed?.stringValue ?? "", radix: 16)), levels: ints(#require(levels)), params: params)
    }

    private static func goldenRegion(_ name: String) throws -> WorldRegion {
        let spec = try WorldJSON.parse(text("design/assets/world/specs/regions/\(name).spec.json"))
        return try region(levels: spec["levels"], params: spec["params"], seed: spec["seed"])
    }

    /// The registry's bands, each allowed only so many rows.
    private static func bands(rowBudget: Int) -> [WorldBand] {
        WorldRegistry.bands.map { WorldBand(id: $0.id, uLoMM: $0.uLoMM, uHiMM: $0.uHiMM, rowBudget: rowBudget) }
    }

    /// Composes the scene a recorded document or sweep row describes.
    private static func compose(_ composer: WorldComposer, _ scene: WorldJSON) throws -> WorldVista {
        var composer = composer
        if let budget = scene["row_budget"]?.intValue { composer.bands = bands(rowBudget: budget) }
        var state: WorldNodeState?
        if let recorded = scene["node_state"], recorded != .null {
            func flag(_ key: String) -> Bool { recorded[key] == .bool(true) }
            state = WorldNodeState(
                node: try #require(recorded["node"]?.stringValue), state: try #require(recorded["state"]?.stringValue),
                respawn: flag("respawn"), pile: flag("pile"), upgradeOffered: flag("upgrade_offered"))
        }
        var gates: [String: WorldGate] = [:]
        if case .object(let recorded) = scene["gates"] {
            gates = try recorded.mapValues { try #require(WorldGate(rawValue: $0.stringValue ?? "")) }
        }
        return try composer.compose(
            leg: #require(scene["leg"]?.stringValue), sMM: #require(scene["s_mm"]?.intValue),
            weather: #require(scene["weather"]?.stringValue), light: #require(scene["light"]?.stringValue),
            nodeState: state, gates: gates)
    }

    // MARK: Golden scenes

    @Test("A golden scene composes byte for byte",
          arguments: ["moor_seed_42", "quarry_seed_7", "causeway_seed_9"], ["entrance", "boss"])
    func goldenScene(_ region: String, _ place: String) throws {
        let path = "design/assets/world/vistas/1.0.0/\(region)_\(place)"
        let committed = try Self.text("\(path).vista.json")
        let vista = try Self.compose(WorldComposer(region: Self.goldenRegion(region)), WorldJSON.parse(committed))

        #expect(vista.document.committedText == committed)
        // The reference's manifest records the hash of the file it wrote.
        let manifest = try WorldJSON.parse(Self.text("\(path).manifest.json"))
        let recorded = try #require(manifest["outputs"]?.arrayValue?.first?["sha256"]?.stringValue)
        #expect(SHA256.hexDigest(Array(vista.document.committedText.utf8)) == recorded)
    }

    // MARK: The sweep

    @Test("The composer reads the same registries as the reference")
    func registries() throws {
        let registry = try #require(Self.sweep["registry"])
        func rows(_ rows: [WorldPropRow]) -> WorldJSON {
            .array(rows.map { .array([.string($0.propClass), .int($0.per100M)]) })
        }
        func strings(_ values: [String]) -> WorldJSON { .array(values.map(WorldJSON.string)) }
        #expect(registry["biomes"] == .array(WorldRegistry.biomes.map { biome in
            .object([
                "id": .string(biome.id), "amplitude_mm": .int(biome.amplitudeMM), "base_mm": .int(biome.baseMM),
                "water_mm": biome.waterMM.map(WorldJSON.int) ?? .null, "water_side": .string(biome.waterSide),
                "near": rows(biome.near), "mid": rows(biome.mid), "far": rows(biome.far),
                "framing": strings(biome.framing), "focal": strings(biome.focal),
                "assets": .object(biome.assets.mapValues(strings)), "marker_assets": strings(biome.markerAssets),
            ])
        }))
        #expect(registry["weather_visibility_mm"] == .object(WorldRegistry.weatherVisibilityMM.mapValues(WorldJSON.int)))
        #expect(registry["lights"] == strings(WorldRegistry.lightRigs))
        #expect(registry["bands"] == .array(WorldRegistry.bands.map {
            .array([.string($0.id), .int($0.uLoMM), .int($0.uHiMM)])
        }))
        #expect(registry["budgets"] == .object(Dictionary(
            uniqueKeysWithValues: WorldRegistry.bands.map { ($0.id, .int($0.rowBudget)) })))
        #expect(registry["footprint_mm"] == .object(WorldRegistry.propClasses.mapValues { .int($0.footprintMM) }))
        #expect(registry["height_mm"] == .object(WorldRegistry.propClasses.mapValues { .int($0.heightMM) }))
        #expect(registry["node_stages"] == .object(WorldRegistry.nodeStages.mapValues(WorldJSON.string)))
        var radii: [String: WorldJSON] = ["default": .int(WorldRegistry.stageRadiusMM)]
        for boss in WorldRegistry.bosses { radii[boss.id] = .int(boss.stageRadiusMM) }
        #expect(registry["stage_radius_mm"] == .object(radii))
        #expect(registry["stage_sockets"] == .array(WorldRegistry.stageSockets.map {
            .array([.string($0.stage), .string($0.socket), .int($0.xMM), .int($0.yMM), .int($0.zMM), .int($0.yawDeg)])
        }))
    }

    /// One argument per level vector, so the regions share the cores.
    @Test("Every sweep region's props, scenes, ground, cameras and weather match the reference",
          arguments: ["beginner", "lifter", "swimmer", "floor", "peak", "contemplative", "lopsided"])
    func sweepRegions(_ levels: String) throws {
        let entries = try #require(Self.sweep["regions"]?.arrayValue).filter { $0["levels"]?.stringValue == levels }
        #expect(entries.count >= 8)
        var differences: [String] = []
        for entry in entries {
            let profile = try #require(entry["profile"]?.stringValue)
            func check(_ what: String, _ matches: Bool) {
                if !matches { differences.append("\(profile): \(what)") }
            }
            let region = try Self.region(
                levels: Self.sweep["level_vectors"]?[levels], params: Self.sweep["profiles"]?[profile], seed: entry["seed"])
            let composer = try WorldComposer(region: region)

            let placed = WorldJSON.object(Dictionary(uniqueKeysWithValues: zip(region.legs, composer.props).map { leg, props in
                (leg.id, .array(props.map(\.document)))
            }))
            #expect(composer.props.joined().count == entry["placed"]?["props"]?.intValue)
            check("placed props", placed.canonicalSHA256 == entry["placed"]?["sha256"]?.stringValue)

            for scene in try #require(entry["scenes"]?.arrayValue) {
                let vista = try Self.compose(composer, scene)
                check("scene on \(vista.leg) at \(vista.sMM)", vista.document.canonicalSHA256 == scene["sha256"]?.stringValue)
            }

            let noise = WorldStreams(region: region)
            for point in try #require(entry["ground"]?.arrayValue).map(Self.ints) {
                let ground = composer.terrain.ground(x: point[0], z: point[1], noise: noise)
                check("ground at \(point[0]), \(point[1])", ground.heightMM == point[2] && ground.isWater == (point[3] == 1))
            }
            for camera in try #require(entry["cameras"]?.arrayValue).map(Self.ints) {
                let stands = WorldComposer.camera(on: region.legs[camera[0]], sMM: camera[1])
                let micrometres = [stands.0, stands.1, stands.2].map { WorldMath.mm($0 * 1000) }
                check("camera on \(region.legs[camera[0]].id) at \(camera[1])", micrometres == Array(camera[2...]))
            }
            for entry in try #require(entry["weather"]?.arrayValue).compactMap(\.arrayValue) {
                let day = try #require(entry[0].intValue)
                check("weather on day \(day)", region.weather(onDay: day) == entry[1].stringValue)
            }
        }
        #expect(differences.isEmpty, "\(differences.count) differ:\n\(differences.prefix(12).joined(separator: "\n"))")
    }

    @Test("Light follows the local hour, and rain by day is a storm")
    func light() throws {
        for weather in WorldRegistry.weatherStates {
            let hours = Self.strings(try #require(Self.sweep["light_by_hour"]?[weather]))
            #expect(hours == (0..<24).map { WorldLight.rig(atHour: $0, weather: weather) })
        }
    }

    // MARK: Rules a real scene almost never reaches

    @Test("A prop hides a point on the road exactly where the reference says it does")
    func sightlines() throws {
        let cases = try #require(Self.sweep["sightlines"]?.arrayValue).map(Self.ints)
        #expect(cases.count > 200)
        for c in cases {
            let hides = WorldComposer.hides(
                (x: c[6], z: c[7], radius: c[8], ground: c[9], height: c[10]),
                from: (Double(c[0]), Double(c[1]), Double(c[2])), to: WorldPoint(c[3], c[4], c[5]))
            #expect(hides == (c[11] == 1), "\(c)")
        }
    }

    private static func prop(
        _ kind: WorldVista.Prop.Kind = .row, of propClass: String = "tree", band: String = "near",
        uMM: Int = 2_000, at position: WorldPoint = WorldPoint(0, 0, 0), footprintMM: Int = 1_000
    ) -> WorldVista.Prop {
        WorldVista.Prop(
            kind: kind, band: band, propClass: propClass, asset: "", leg: "", stretch: nil, station: nil, sMM: 0, uMM: uMM,
            footprintMM: footprintMM, heightMM: 6_000, position: position, yawMDeg: 0)
    }

    @Test("Framing takes the nearest tree or rock each side that leaves the road in view")
    func framing() {
        let camera = (0.0, 0.0, -5_000.0)
        let road = [WorldPoint(0, 0, 2_000)]
        let hiding = Self.prop(at: WorldPoint(0, 0, 1_000))
        let clear = Self.prop(at: WorldPoint(5_000, 0, 3_000))
        let right = Self.prop(.slot, of: "rock", uMM: -2_000, at: WorldPoint(-5_000, 0, 3_000))
        func frame(_ props: [(WorldVista.Prop, Int)]) -> WorldVista.Framing {
            WorldComposer.framing(props.map { (prop: $0.0, distanceMM: $0.1) }, from: camera, keepingInView: road)
        }

        // The nearer tree stands in front of the road, so the next one is taken.
        #expect(frame([(hiding, 5_000), (clear, 9_000)]) == .init(left: 1, right: nil))
        #expect(frame([(right, 15_000), (clear, 9_000), (clear, 4_000)]) == .init(left: 2, right: 0))
        // Out of range, on the character, another band, another class, never placed to frame.
        for (prop, distance) in [
            (clear, 15_001), (clear, 0), (Self.prop(band: "mid", at: clear.position), 9_000),
            (Self.prop(of: "structure", at: clear.position), 9_000), (Self.prop(.marker, at: clear.position), 9_000),
            (Self.prop(.station, at: clear.position), 9_000),
        ] {
            #expect(frame([(prop, distance)]) == .init(left: nil, right: nil))
        }
    }

    @Test("Over budget, a band drops its furthest rows first and nothing else")
    func rowBudget() {
        let row = Self.prop()
        let shown = [
            (prop: row, distanceMM: 9_000), (prop: Self.prop(.marker), distanceMM: 14_000), (prop: row, distanceMM: -11_000),
            (prop: row, distanceMM: 9_000), (prop: Self.prop(band: "mid"), distanceMM: 50_000), (prop: row, distanceMM: 3_000),
        ]
        func kept(_ budget: Int) -> [Int] {
            WorldComposer.withinBudget(shown, bands: Self.bands(rowBudget: budget)).map(\.distanceMM)
        }
        #expect(kept(4) == shown.map(\.distanceMM))
        // Of the two at nine metres, the one placed later goes first.
        #expect(kept(3) == [9_000, 14_000, -11_000, 50_000, 3_000])
        // Distance is signed: what stands behind the character is kept longest.
        #expect(kept(1) == [14_000, -11_000, 50_000])
    }

    @Test("Nothing stands in the way, on a stage, on an apron or on another prop")
    func rejection() throws {
        let region = try Self.goldenRegion("causeway_seed_9")
        let placement = try WorldPlacement(region: region, terrain: WorldTerrain(region: region))
        let leg = try #require(region.legs.first { $0.kind == "road" && $0.arcMM > 100_000 })
        let middle = leg.arcMM / 2
        func stands(
            _ propClass: String, footprintMM: Int, sMM: Int? = nil, uMM: Int, among placed: [WorldVista.Prop] = []
        ) -> Bool {
            placement.clearGround(
                propClass: propClass, footprintMM: footprintMM, leg: leg, sMM: sMM ?? middle, uMM: uMM, among: placed) != nil
        }
        // Clear of the carriageway by its own radius; wildlife keeps further off.
        #expect(!stands("marker", footprintMM: 100, uMM: 1_299))
        #expect(stands("marker", footprintMM: 100, uMM: -1_300))
        #expect(!stands("creature", footprintMM: 200, uMM: 3_199))
        #expect(stands("creature", footprintMM: 200, uMM: 3_200))
        // On the leg, and off the stage at its end.
        #expect(!stands("marker", footprintMM: 100, sMM: -1, uMM: 5_000))
        #expect(!stands("marker", footprintMM: 100, sMM: leg.arcMM + 1, uMM: 5_000))
        #expect(!stands("marker", footprintMM: 100, sMM: leg.arcMM, uMM: 3_900))
        #expect(stands("marker", footprintMM: 100, sMM: leg.arcMM, uMM: 4_100))
        // Two props may touch and not overlap.
        let spot = try #require(placement.clearGround(
            propClass: "tree", footprintMM: 400, leg: leg, sMM: middle, uMM: 5_000, among: []))
        func neighbour(_ gap: Int) -> WorldVista.Prop {
            Self.prop(at: WorldPoint(spot.x + gap, 0, spot.z), footprintMM: 300)
        }
        #expect(!stands("tree", footprintMM: 400, uMM: 5_000, among: [neighbour(699)]))
        #expect(stands("tree", footprintMM: 400, uMM: 5_000, among: [neighbour(700)]))
    }

    @Test("The two aprons are twelve metres long and sixteen wide, off the road's ends")
    func aprons() throws {
        let region = try Self.goldenRegion("causeway_seed_9")
        let placement = try WorldPlacement(region: region, terrain: WorldTerrain(region: region))
        let first = try #require(region.outgoing(region.entranceID(), kind: "road").first)
        let last = try #require(region.incoming(region.bossID(), kind: "road").first)
        for (leg, s, outward) in [(first, 0, -1.0), (last, last.arcMM, 1.0)] {
            let frame = WorldRoad.frame(samples: leg.samples, arc: leg.arcTable, s: s)
            func inside(along: Double, across: Double) -> Bool {
                placement.isOnApron(
                    x: Int((Double(frame.origin.x) + outward * along * frame.z.0 + across * frame.x.0).rounded()),
                    z: Int((Double(frame.origin.z) + outward * along * frame.z.2 + across * frame.x.2).rounded()))
            }
            #expect(inside(along: 5_000, across: 0) && inside(along: 11_990, across: 7_990))
            #expect(!inside(along: -10, across: 0) && !inside(along: 12_010, across: 0))
            #expect(!inside(along: 5_000, across: 8_010) && !inside(along: 5_000, across: -8_010))
        }
    }

    // MARK: Refusals

    @Test("A place, weather or light the world does not have is an error, not a crash")
    func refusals() throws {
        let composer = try WorldComposer(region: Self.goldenRegion("moor_seed_42"))
        let leg = composer.region.legs[0]
        #expect(throws: WorldComposeError.unknownLeg("nowhere")) {
            try composer.compose(leg: "nowhere", sMM: 0, weather: "clear", light: "day")
        }
        for s in [-1, leg.arcMM + 1] {
            #expect(throws: WorldComposeError.offTheLeg(sMM: s, arcMM: leg.arcMM)) {
                try composer.compose(leg: leg.id, sMM: s, weather: "clear", light: "day")
            }
        }
        #expect(throws: WorldComposeError.unknownWeather("hail")) {
            try composer.compose(leg: leg.id, sMM: 0, weather: "hail", light: "day")
        }
        #expect(throws: WorldComposeError.unknownLight("noon")) {
            try composer.compose(leg: leg.id, sMM: 0, weather: "clear", light: "noon")
        }
    }
}
