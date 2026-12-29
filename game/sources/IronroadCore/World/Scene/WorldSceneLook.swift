// The numbers of a scene's look. Everything here may be tuned against the
// approved picture without moving a road, a stop or a price: nothing in it is
// read by the generator, and no golden file depends on it.

/// Each land's five colours, from Appendix E of the world contract. The
/// Lowlands' growth, bare ground and road are measured from the approved picture
/// instead (`design/style/map-framing.png`): its growth in the sun, its growth
/// in general, and its road without the pebbles. The other lands have no
/// approved picture to measure.
struct WorldPalette: Sendable {
    let sky: WorldTint
    let far: WorldTint
    let mid: WorldTint
    let ground: WorldTint
    let road: WorldTint

    private init(_ sky: Int, _ far: Int, _ mid: Int, _ ground: Int, _ road: Int) {
        func tint(_ hex: Int) -> WorldTint { WorldTint(hex >> 16, hex >> 8 & 255, hex & 255) }
        (self.sky, self.far, self.mid) = (tint(sky), tint(far), tint(mid))
        (self.ground, self.road) = (tint(ground), tint(road))
    }

    static let of: [String: WorldPalette] = [
        "lowland_moor": .init(0x9AA7B8, 0x6B7A8C, 0x4A4327, 0x6B5D34, 0xAF845D),
        "basalt_quarry": .init(0x8B8F96, 0x4A4D55, 0x55575E, 0x5A5D63, 0x45474D),
        "pine_scarp": .init(0xB7C4D1, 0x4F6A5F, 0x3E5A4A, 0x4A5B3A, 0x6E5F48),
        "flooded_causeway": .init(0xA9B7C6, 0x6A7F8C, 0x5F7A7A, 0x566A66, 0x7A7468),
        "shingle_coast": .init(0xB9C9D6, 0x7C8B96, 0x8A8B7C, 0x9A9484, 0x8F8A7A),
        "still_grove": .init(0xC5CFC0, 0x5F7A5A, 0x4E6A48, 0x55703F, 0x6D6A4A),
        "forge_road": .init(0x8D8378, 0x5A4E46, 0x5F5148, 0x5A5048, 0x3F3A36),
        "high_fell": .init(0xC0CBD8, 0x7D8896, 0x6D7A6E, 0x6F7D5E, 0x7A7462),
    ]

    /// One colour where one land gives way to another.
    static func mixed(
        _ lands: (before: WorldBiome, after: WorldBiome, perMille: Int), _ colour: KeyPath<WorldPalette, WorldTint>
    ) -> WorldTint {
        of[lands.before.id]![keyPath: colour].mixed(with: of[lands.after.id]![keyPath: colour], perMille: lands.perMille)
    }
}

/// The small growth on a tile, 64 square metres: how many grasses, flowers,
/// shrubs and pebbles may take root, of which `thickness` keeps some. The
/// Lowlands' are as thick and as tall as in the approved picture, inside what a
/// phone may be asked to draw; the others are stand-ins.
enum WorldGrowth {
    static let perTile: [String: [Int]] = [
        "lowland_moor": [1_000, 300, 130, 210],
        "basalt_quarry": [16, 2, 4, 90],
        "pine_scarp": [60, 14, 20, 40],
        "flooded_causeway": [50, 5, 6, 40],
        "shingle_coast": [24, 7, 4, 110],
        "still_grove": [100, 46, 16, 20],
        "forge_road": [14, 2, 4, 70],
        "high_fell": [70, 14, 10, 60],
    ]
    static let heights: [WorldGroundTile.Scatter.Kind: ClosedRange<Int>] = [
        .grass: 200...520, .flower: 220...460, .shrub: 400...900, .pebble: 15...65,
    ]
    /// How many ways one draw can fall: a place, a turn, a size, whether it is
    /// kept and which look it has.
    static let drawn = WorldGroundTile.sideMM * WorldGroundTile.sideMM * 360 * 1_001 * 1_000 * 100

    /// Where a thing meets the ground.
    struct Foot: Sendable {
        let x: Int
        let z: Int
        let radiusMM: Int
        /// How far past its foot it darkens the ground; 0 for not at all.
        let shadeMM: Int

        /// Below nought inside it.
        func away(x: Int, z: Int) -> Int {
            WorldMath.mm(WorldMath.squaredLength(x - self.x, z - self.z).squareRoot()) - radiusMM
        }

        /// In thousandths, deepest at its foot.
        func shade(x: Int, z: Int) -> Int {
            guard shadeMM > 0 else { return 0 }
            return WorldGrowth.shadePerMille * max(0, shadeMM - max(0, away(x: x, z: z))) / shadeMM
        }
    }

    /// How near to a thing growth gathers, where feet and wheels do not go.
    static let huddleMM = 700
    /// How dark the ground is at the foot of a tree or a boulder, in
    /// thousandths, and how far past its widest reach that goes on.
    static let shadePerMille = 520
    static let duskMM = 400

    struct Place {
        let roadPerMille: Int
        let fromRoadMM: Int
        /// To the nearest thing's foot, below nought inside it.
        let fromThingMM: Int?
        /// 0 to 1, changing over a metre or two.
        let clump: Double
    }
}

extension WorldGroundTile.Scatter.Kind {
    /// How likely it is to take root at a place, in thousandths: close along the
    /// road, with no bare gaps, and round the foot of whatever stands there; in
    /// clumps and much thinner beyond, where the painted ground is enough; and
    /// never under a thing or in the middle of the road.
    func thickness(at place: WorldGrowth.Place) -> Int {
        func rise(_ value: Double, _ low: Double, _ high: Double) -> Double { min(max((value - low) / (high - low), 0), 1) }
        let road = Double(place.roadPerMille) / 1000
        let fromThing = Double(place.fromThingMM ?? 1_000_000)
        guard fromThing > 0 else { return 0 }
        let huddle = 1 - rise(fromThing, 150, Double(WorldGrowth.huddleMM))
        let far = rise(Double(place.fromRoadMM), 2_800, 6_500)
        let beyond = 1 - 0.85 * far
        // How much is left between the clumps.
        let between = 0.80 - 0.65 * far
        // Tufts reach some way into the road, fewer the further in.
        let verge = 1 - rise(road, 0.40, 0.88)
        let thick = switch self {
        case .grass: verge * max(huddle, beyond * (between + (1 - between) * rise(place.clump, 0.25, 0.60)))
        case .flower: verge * max(0.55 * huddle, beyond * (0.10 + 0.90 * rise(place.clump, 0.42, 0.66)))
        // Not where one would hide the road.
        case .shrub:
            rise(Double(place.fromRoadMM), 1_050, 1_500)
                * max(0.8 * huddle, 0.8 * beyond * (0.12 + 0.88 * rise(place.clump, 0.40, 0.62)))
        // Kicked to the side of the road, and few left in it.
        case .pebble: max(rise(road, 0.05, 0.35) * (1 - 0.72 * rise(road, 0.70, 0.98)), 0.25 * beyond)
        }
        return Int(thick * 1000)
    }
}

/// How big each kind of thing is drawn. The contract's sizes suit a camera at
/// head height; from the approved one, eight metres up, its six-metre trees
/// would hide the road. Where a thing stands still follows the contract.
struct WorldThingSize: Sendable {
    let radiusMM: Int
    let spreadMM: Int
    let heightMM: Int

    private init(_ radius: Int, _ spread: Int, _ height: Int) {
        (radiusMM, spreadMM, heightMM) = (radius, spread, height)
    }

    /// Models that are not the shape of the rest of their kind: a ruin may be a
    /// hut or a low wall, and one waymark in three is a post with a lantern.
    /// Widths and heights are those of the models (`tools/world/ironroad_props`).
    private static let models: [String: WorldThingSize] = [
        "ruin_moor_01": .init(1_000, 1_650, 3_250),
        "ruin_moor_02": .init(1_000, 1_650, 1_250),
        "ruin_moor_03": .init(1_000, 1_450, 1_600),
        "marker_moor_03": .init(100, 470, 2_050),
    ]

    /// What people built stands at its own size. Everything else by the road is
    /// a little smaller or larger than the next.
    static func isBuilt(_ asset: String) -> Bool { models[asset] != nil }

    /// How far from its middle a thing fills the ground, so that nothing grows
    /// through it. Growth comes right up to a trunk and to both faces of a wall.
    static func rootMM(_ kind: WorldThing.Kind, asset: String, radiusMM: Int, spreadMM: Int) -> Int {
        switch kind {
        case .tree: 150
        case .rock: spreadMM * 3 / 4
        default: ["ruin_moor_02", "ruin_moor_03"].contains(asset) ? 350 : radiusMM
        }
    }

    /// Whether the ground is darker round it: only for what is large, and stays
    /// for good, because the ground is made once.
    static func shades(_ kind: WorldThing.Kind) -> Bool { [.tree, .rock, .ruin, .structure].contains(kind) }

    static func of(_ kind: WorldThing.Kind, asset: String = "") -> WorldThingSize {
        if let model = models[asset] { return model }
        return switch kind {
        case .tree: .init(400, 1_050, 3_200)
        case .rock: .init(300, 750, 780)
        case .ruin: .init(1_000, 1_600, 3_400)
        case .structure: .init(1_000, 1_500, 2_800)
        case .marker: .init(100, 150, 600)
        case .light: .init(100, 200, 1_200)
        case .creature: .init(200, 500, 900)
        case .trailStone: .init(200, 250, 700)
        case .fire: .init(350, 400, 800)
        case .bedroll: .init(300, 450, 250)
        case .anvil: .init(300, 450, 800)
        case .stall: .init(1_000, 1_000, 2_400)
        case .chest: .init(350, 450, 600)
        case .cairn: .init(450, 500, 1_100)
        case .gate: .init(1_000, 1_350, 1_450)
        case .pile: .init(300, 400, 350)
        case .yield: .init(500, 900, 1_600)
        case .smith, .pedlar, .pilgrim, .sentry: .init(250, 350, 1_750)
        case .monster: .init(500, 700, 1_700)
        // As tall as it can be and still show its head from where the traveller stops.
        case .boss: .init(2_000, 2_000, 3_600)
        }
    }
}

// MARK: - Light (§2.5)

extension WorldLighting {
    /// Dawn comes from the left and dusk from the right. By day the sun is low
    /// on the left and a little beyond the traveller, as in the approved
    /// picture: it edges the top and the left of everything, and the near side
    /// is left to the sky.
    static func of(rig: String, weather: String) -> WorldLighting {
        let lamp = lamps[rig] ?? lamps["day"]!
        // Cloud takes from the key and its shadows, never from the sky.
        let (key, shadow) = cloud[weather] ?? (1000, 1000)
        return WorldLighting(
            rig: rig, toward: travel(elevation: lamp.elevation, fromLeft: lamp.fromLeft), key: lamp.key,
            keyPerMille: lamp.keyPerMille * key / 1000, sky: lamp.sky, skyPerMille: lamp.skyPerMille,
            shadowPerMille: lamp.shadow * shadow / 1000)
    }

    private struct Lamp {
        /// Degrees above the horizon: the contract's, and by night the moon's.
        let elevation: Int
        let fromLeft: Bool
        let key: WorldTint
        let keyPerMille: Int
        let sky: WorldTint
        let skyPerMille: Int
        let shadow: Int
    }

    private static let lamps: [String: Lamp] = [
        "dawn": Lamp(
            elevation: 8, fromLeft: true, key: WorldTint(255, 196, 140), keyPerMille: 450, sky: WorldTint(150, 160, 190),
            skyPerMille: 350, shadow: 500),
        "day": Lamp(
            // The approved picture's late sun, all day: warm and strong, with a cool sky a sixth as bright.
            // `tools/world/ironroad_props/light.py` reads these lines.
            elevation: 38, fromLeft: true, key: WorldTint(255, 231, 190), keyPerMille: 1500, sky: WorldTint(178, 200, 240),
            skyPerMille: 410, shadow: 650),
        "dusk": Lamp(
            elevation: 6, fromLeft: false, key: WorldTint(255, 170, 110), keyPerMille: 420, sky: WorldTint(140, 130, 165),
            skyPerMille: 300, shadow: 500),
        "night": Lamp(
            elevation: 40, fromLeft: false, key: WorldTint(150, 175, 230), keyPerMille: 160, sky: WorldTint(60, 75, 115),
            skyPerMille: 180, shadow: 400),
        "storm": Lamp(
            elevation: 30, fromLeft: true, key: WorldTint(190, 198, 210), keyPerMille: 350, sky: WorldTint(120, 128, 138),
            skyPerMille: 450, shadow: 150),
    ]

    /// What a weather leaves of the key light and of the shadows it throws.
    private static let cloud: [String: (key: Int, shadow: Int)] = [
        "overcast": (600, 400), "drizzle": (500, 300), "rain": (700, 600), "mist": (500, 250),
    ]

    private static func travel(elevation: Int, fromLeft: Bool) -> WorldPoint {
        // Shadows fall to the side and a little towards the camera.
        let across = WorldFacing(degrees: 102)
        let level = Double(WorldRegistry.cosE9(elevation)) / 1_000_000_000
        let x = WorldMath.mm(Double(across.xE6) * level)
        return WorldPoint(
            fromLeft ? -x : x, -WorldMath.mm(Double(WorldRegistry.sinE9(elevation)) / 1000),
            WorldMath.mm(Double(across.zE6) * level))
    }
}

// MARK: - Air (§2.4)

extension WorldAir {
    /// The contract's visibilities are for a camera that sees the horizon. The
    /// approved one looks down and sees thirty metres, so weather is told by
    /// haze over the far half of the picture and never reaches the traveller.
    static func of(weather: String, light: WorldLighting, sky: WorldTint, windToward: WorldFacing) -> WorldAir {
        let look = looks[weather] ?? looks["clear"]!
        // Mist lies thicker at dawn (§2.5).
        let isDawnMist = weather == "mist" && light.rig == "dawn"
        return WorldAir(
            weather: weather, haze: sky.mixed(with: light.sky, perMille: light.rig == "day" ? 250 : 700),
            hazeFromMM: look.from, hazeToMM: isDawnMist ? 28_000 : look.to, hazePerMille: isDawnMist ? 920 : look.most,
            rainPerMille: look.rain, windMMPerSecond: look.wind, windToward: windToward)
    }

    private static let looks: [String: (from: Int, to: Int, most: Int, rain: Int, wind: Int)] = [
        "clear": (30_000, 60_000, 350, 0, 300),
        "overcast": (26_000, 60_000, 450, 0, 2_000),
        "drizzle": (22_000, 50_000, 550, 350, 2_000),
        "rain": (18_000, 45_000, 700, 1000, 7_000),
        "mist": (15_000, 34_000, 850, 0, 300),
        "wind": (30_000, 60_000, 350, 0, 11_000),
    ]
}
