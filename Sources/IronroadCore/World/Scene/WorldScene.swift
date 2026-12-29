/// Everything needed to draw one place on the road, and nothing about how it
/// is drawn (`wd-composer`). `wd-journey-view` turns it into RealityKit.
///
///     let composer = try WorldSceneComposer(region: region)      // once per region
///     let scene = try composer.scene(leg: leg, sMM: s, day: day, hour: hour)
///     for id in scene.tiles where !drawn.contains(id) { draw(composer.tile(id)) }
///     // Between two scenes, each frame of a walk:
///     composer.traveller(leg: leg, sMM: s)
///     composer.camera(leg: leg, sMM: s)
///
/// **Space.** Whole millimetres, right-handed, +Y up. The traveller faces +Z
/// in their own frame and +X is their left. RealityKit's axes are the same, so
/// `WorldPoint.metres` is a position as it stands.
///
/// **Nothing moves.** A thing, a tile and everything on it are fixed in the
/// world. The same region gives the same ones from every place, so the view may
/// keep what it has drawn and add only what is new: things by `id`, tiles by
/// `WorldGroundTile.ID`.
///
/// **Two descriptions.** `WorldVista` is the world contract's scene (§6), held
/// byte for byte to the Python reference and framed for the camera of §1.4.
/// This one uses the same region, road, ground and props, framed as Ollie
/// approved on 8 September 2026 (AD-025, `design/style/map-framing.png`).
/// The visual standard has the second replace the first on screen.
public struct WorldScene: Sendable, Equatable {
    public let region: String
    public let leg: String
    public let sMM: Int
    /// The land under the traveller's feet: a `WorldRegistry.biomes` id.
    public let biome: String
    public let traveller: WorldStanding
    /// Where the pet stands: a little behind, to the left.
    public let pet: WorldStanding
    public let camera: WorldCamera
    /// The ground to have drawn, nearest first. Ask the composer for each.
    public let tiles: [WorldGroundTile.ID]
    /// Everything standing in view, nearest the traveller first.
    public let things: [WorldThing]
    public let light: WorldLighting
    public let air: WorldAir
}

/// A place to stand and the way it faces.
public struct WorldStanding: Sendable, Equatable {
    public let position: WorldPoint
    public let facing: WorldFacing

    public init(position: WorldPoint, facing: WorldFacing) {
        self.position = position
        self.facing = facing
    }
}

/// A level direction, as a unit vector × 10⁶. A model's front is its +Z.
public struct WorldFacing: Sendable, Equatable, Hashable {
    public let xE6: Int
    public let zE6: Int

    public init(xE6: Int, zE6: Int) {
        self.xE6 = xE6
        self.zE6 = zE6
    }

    /// The turn about +Y that brings a model's front round to this, as a
    /// quaternion: `simd_quatf(ix: 0, iy: turn.y, iz: 0, r: turn.w)`.
    public var turn: (y: Float, w: Float) {
        let cos = max(-1, min(1, Double(zE6) / 1_000_000))
        let half = ((1 - cos) / 2).squareRoot()
        return (Float(xE6 < 0 ? -half : half), Float(((1 + cos) / 2).squareRoot()))
    }
}

// MARK: - Things

/// One thing standing in the world.
public struct WorldThing: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        // By the road.
        case tree, rock, ruin, structure, marker, light, creature
        // On a stop's stage (§5).
        case trailStone, fire, bedroll, anvil, stall, chest, cairn, gate, pile, yield
        // People and monsters.
        case smith, pedlar, pilgrim, sentry, monster, boss
    }

    public enum State: String, Sendable {
        /// A chest already opened, or a short cut's gate already passed.
        case open
        /// A chest still shut.
        case shut
        /// A gate that needs a level the player has not reached.
        case locked
    }

    /// The same in every scene of the region.
    public let id: String
    public let kind: Kind
    /// Which model. By the road, a §2.6 id such as `tree_moor_02`; on a stage,
    /// the kind's own name, or the boss's art id. No model exists yet, so until
    /// one does draw a plain shape from `kind`, `radiusMM` and `heightMM`.
    public let asset: String
    /// The foot of it, on the ground as drawn.
    public let position: WorldPoint
    public let facing: WorldFacing
    /// The ground it stands on.
    public let radiusMM: Int
    /// The widest it reaches from its middle: a tree's branches, not its trunk.
    public let spreadMM: Int
    /// Scale a model evenly until it is this tall.
    public let heightMM: Int
    /// The landmark the road leads to next. At most one in a scene.
    public let isLandmark: Bool
    /// It stands between the camera and the traveller, or the road just ahead:
    /// draw it see-through.
    public let veils: Bool
    /// For a chest and a gate; nil for anything else.
    public let state: State?
}

// MARK: - Ground

/// Eight metres square of ground: a grid of corners every half metre, with the
/// road painted into it. There is no separate road to lay on top, so a fork is
/// only more road, and nothing can flicker against the grass.
///
/// Corners run along +X, then +Z: corner `(column, row)` is `row * 17 + column`.
/// Neighbouring tiles agree along the edge they share.
public struct WorldGroundTile: Sendable, Equatable {
    /// The tile from `(x, z) × 8 m` to one further each way.
    public struct ID: Sendable, Hashable {
        public let x: Int
        public let z: Int

        public init(x: Int, z: Int) {
            self.x = x
            self.z = z
        }
    }

    public static let sideMM = 8_000
    public static let cellMM = 500
    /// Corners along one side.
    public static let corners = 17

    public struct Corner: Sendable, Equatable {
        public let position: WorldPoint
        /// Unit length, the same from either tile at a shared edge.
        public let normal: SIMD3<Float>
        /// The ground's own colour here, already mixed where two lands meet.
        public let ground: WorldTint
        /// The road's.
        public let earth: WorldTint
        /// How much of the road shows, 0 to 1000: `ground` at 0, `earth` at
        /// 1000. It changes over more than a metre, so that a renderer has room
        /// to break the edge up; the edge itself is at 500.
        public let roadPerMille: Int
        /// How far the middle of the nearest road is, positive where this is to
        /// the traveller's left of it: where its ruts and its crown are.
        public let acrossMM: Int
        /// How much of the light things standing nearby keep from the ground
        /// here, 0 in the open to 1000: the soft dark under a tree and at the
        /// foot of a boulder, which one hard shadow from the sun never gives.
        public let shadePerMille: Int
        /// The height of the water over this corner, below which it is wet; nil
        /// where the ground is dry. Draw water over a cell with any wet corner.
        public let waterMM: Int?
    }

    /// Small growth and stones. They mean nothing and block nothing.
    public struct Scatter: Sendable, Equatable {
        public enum Kind: String, Sendable, CaseIterable {
            case grass, flower, shrub, pebble
        }

        public let kind: Kind
        /// Which of three looks, 0 to 2.
        public let look: Int
        public let position: WorldPoint
        public let facing: WorldFacing
        public let heightMM: Int
    }

    public let id: ID
    /// `corners * corners` of them.
    public let grid: [Corner]
    public let scatter: [Scatter]
    public var isWet: Bool { grid.contains { $0.waterMM != nil } }

    /// Three corners to a triangle, anticlockwise seen from above. The same for
    /// every tile. Heights are only ever read off these triangles, so what
    /// stands on the ground stands on the ground that is drawn.
    public static let triangles: [UInt32] = (0..<corners - 1).flatMap { row in
        (0..<corners - 1).flatMap { column -> [UInt32] in
            let near = UInt32(row * corners + column)
            let far = near + UInt32(corners)
            return [near, far, near + 1, near + 1, far, far + 1]
        }
    }
}

/// A colour, 0 to 255 each, sRGB.
public struct WorldTint: Sendable, Equatable, Hashable {
    public let red: Int
    public let green: Int
    public let blue: Int

    public init(_ red: Int, _ green: Int, _ blue: Int) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Part of the way to another colour, in thousandths.
    public func mixed(with other: WorldTint, perMille: Int) -> WorldTint {
        func mix(_ a: Int, _ b: Int) -> Int { a + WorldMath.floorDiv((b - a) * perMille, 1000) }
        return WorldTint(mix(red, other.red), mix(green, other.green), mix(blue, other.blue))
    }
}

// MARK: - Camera, light and air

/// A perspective camera that looks from `eye` to `aim`, level, +Y up.
public struct WorldCamera: Sendable, Equatable {
    public let eye: WorldPoint
    public let aim: WorldPoint
    /// Top to bottom of the picture, in thousandths of a degree.
    public let verticalFOVMDeg: Int
}

/// The size of the picture on screen, in points. Only its shape matters to a
/// scene: how far to either side there is something to see.
public struct WorldViewport: Sendable, Equatable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// The world's opening between the stone pillars in the approved picture,
    /// on a 402 × 874 point iPhone.
    public static let approved = WorldViewport(width: 367, height: 609)
}

/// One key light with shadows, and the light of the whole sky.
public struct WorldLighting: Sendable, Equatable {
    /// `dawn`, `day`, `dusk`, `night` or `storm` (§2.5).
    public let rig: String
    /// The way the key light travels, a unit vector × 10⁶. By night it is the moon's.
    public let toward: WorldPoint
    public let key: WorldTint
    /// 1000 is a plain midday sun; the approved picture's is stronger.
    public let keyPerMille: Int
    public let sky: WorldTint
    public let skyPerMille: Int
    /// How dark a shadow is, 0 to 1000.
    public let shadowPerMille: Int
}

/// What hangs in the air. Distances are from the camera.
public struct WorldAir: Sendable, Equatable {
    /// `clear`, `overcast`, `drizzle`, `rain`, `mist` or `wind` (§2.4).
    public let weather: String
    public let haze: WorldTint
    /// Clear up to here, so the traveller never stands in the haze.
    public let hazeFromMM: Int
    /// As thick as it gets from here on.
    public let hazeToMM: Int
    /// How much it hides at its thickest, 0 to 1000.
    public let hazePerMille: Int
    /// 0 is dry, 1000 is heavy rain.
    public let rainPerMille: Int
    public let windMMPerSecond: Int
    /// The way the wind blows, the same all day.
    public let windToward: WorldFacing
}

extension WorldPoint {
    /// The same place in metres.
    public var metres: SIMD3<Float> { SIMD3(Float(x) / 1000, Float(y) / 1000, Float(z) / 1000) }
}
