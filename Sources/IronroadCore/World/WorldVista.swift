/// What the world shows from one place on the road (world contract §6.1): the
/// scene a journey view draws. Every distance and position is in whole
/// millimetres. `document` is its Appendix C form.
public struct WorldVista: Sendable, Equatable {
    /// One thing standing in the world. A region's props are placed once, so
    /// the same prop is in the same place in every scene that shows it.
    public struct Prop: Sendable, Equatable {
        public enum Kind: String, Sendable {
            /// A landmark that can be a scene's focal point, one every 60 m.
            case station
            /// A roadside marker.
            case marker
            /// Placed close to the road for framing to choose from.
            case slot
            /// From the biome's prop table.
            case row
        }

        public let kind: Kind
        public let band: String
        public let propClass: String
        public let asset: String
        public let leg: String
        /// The 20 m stretch of its leg it was placed for; nil for a station.
        public let stretch: Int?
        /// A station's number along its leg, from 1; nil for anything else.
        public let station: Int?
        public let sMM: Int
        /// Across the road, positive to the traveller's left.
        public let uMM: Int
        public let footprintMM: Int
        public let heightMM: Int
        public let position: WorldPoint
        /// About world up, zero facing world +Z.
        public let yawMDeg: Int
    }

    public struct RoadPoint: Sendable, Equatable {
        public let leg: String
        /// Below zero on the entry apron, past the leg's end on the boss's.
        public let sMM: Int
        public let frame: Frame
    }

    /// A place on the road and the way it runs there.
    public struct Frame: Sendable, Equatable {
        public let position: WorldPoint
        /// The level unit tangent, × 10⁶.
        public let tangentXE6: Int
        public let tangentZE6: Int
    }

    public enum Focal: Sendable, Equatable {
        case station(Prop)
        /// The stage of the node ahead, which is nearer than any station.
        case stage(node: String)
    }

    /// Indices into `props`: what frames the view on each side, if anything can.
    public struct Framing: Sendable, Equatable {
        public let left: Int?
        public let right: Int?
    }

    public struct Socket: Sendable, Equatable {
        public let position: WorldPoint
        /// Relative to the stage's frame, unlike a prop's.
        public let yawMDeg: Int
    }

    public struct Stage: Sendable, Equatable {
        public let node: String
        public let kind: String
        public let frame: Frame
        public let sockets: [String: Socket]
    }

    public struct ShortcutStage: Sendable, Equatable {
        public let leg: String
        public let gate: WorldGate
        public let frame: Frame
        public let sockets: [String: Socket]
    }

    /// The ground's numbers for one 20 m stretch (§6.3, §6.4).
    public struct TerrainStretch: Sendable, Equatable {
        public let leg: String
        public let fromSMM: Int
        public let ground: WorldGroundNumbers
    }

    public let contract: String
    public let generator: String
    public let region: String
    public let leg: String
    public let sMM: Int
    public let weather: String
    public let light: String
    public let nodeState: WorldNodeState?
    public let gates: [String: WorldGate]
    /// Every two metres from 12 m behind to 60 m ahead.
    public let road: [RoadPoint]
    public let focal: Focal
    public let framing: Framing
    public let props: [Prop]
    public let stage: Stage?
    public let shortcutStages: [ShortcutStage]
    public let terrain: [TerrainStretch]
    public let visibilityMM: Int
}

/// Whether a shortcut's gate has been passed (§2.2).
public enum WorldGate: String, Sendable {
    case open, locked
}

/// What the app knows of the node a scene stands by (§2.10). The composer
/// carries it into the scene and reads nothing from it.
public struct WorldNodeState: Sendable, Equatable {
    public let node: String
    /// A §2.10 id: `hidden`, `revealed`, `reached` or `spent`.
    public let state: String
    /// The player respawns here.
    public let respawn: Bool
    /// The player's dropped pile lies here.
    public let pile: Bool
    public let upgradeOffered: Bool

    public init(node: String, state: String, respawn: Bool = false, pile: Bool = false, upgradeOffered: Bool = false) {
        self.node = node
        self.state = state
        self.respawn = respawn
        self.pile = pile
        self.upgradeOffered = upgradeOffered
    }
}

// MARK: - Appendix C

extension WorldVista {
    /// The scene's document, ready for either serialised form.
    public var document: WorldJSON {
        .object([
            "contract": .string(contract), "generator": .string(generator), "region": .string(region),
            "leg": .string(leg), "s_mm": .int(sMM), "weather": .string(weather), "light": .string(light),
            "camera": .string("journey"), "node_state": nodeState?.document ?? .null,
            "gates": .object(gates.mapValues { .string($0.rawValue) }), "road": .array(road.map(\.document)),
            "focal": focal.document, "framing": framing.document, "props": .array(props.map(\.document)),
            "stage": stage?.document ?? .null, "shortcut_stages": .array(shortcutStages.map(\.document)),
            "terrain": .array(terrain.map(\.document)),
            "sky": .object([
                "light": .string(light), "weather": .string(weather), "visibility_mm": .int(visibilityMM),
            ]),
        ])
    }
}

extension WorldPoint {
    fileprivate var fields: [String: WorldJSON] { ["x_mm": .int(x), "y_mm": .int(y), "z_mm": .int(z)] }
}

extension WorldVista.Prop {
    var document: WorldJSON {
        var fields = placed
        fields["kind"] = .string(kind.rawValue)
        fields["band"] = .string(band)
        fields["stretch"] = stretch.map(WorldJSON.int)
        fields["k"] = station.map(WorldJSON.int)
        return .object(fields)
    }

    /// What a prop and a focal landmark both record.
    fileprivate var placed: [String: WorldJSON] {
        position.fields.merging([
            "class": .string(propClass), "asset": .string(asset), "leg": .string(leg), "s_mm": .int(sMM),
            "u_mm": .int(uMM), "footprint_mm": .int(footprintMM), "height_mm": .int(heightMM), "yaw_mdeg": .int(yawMDeg),
        ]) { $1 }
    }
}

extension WorldVista.Focal {
    fileprivate var document: WorldJSON {
        switch self {
        case .stage(let node): return .object(["stage": .string(node)])
        case .station(let prop):
            var fields = prop.placed
            fields["station"] = prop.station.map(WorldJSON.int)
            return .object(fields)
        }
    }
}

extension WorldVista.Framing {
    fileprivate var document: WorldJSON {
        .object(["left": left.map(WorldJSON.int) ?? .null, "right": right.map(WorldJSON.int) ?? .null])
    }
}

extension WorldVista.Frame {
    fileprivate var fields: [String: WorldJSON] {
        position.fields.merging(["tx_e6": .int(tangentXE6), "tz_e6": .int(tangentZE6)]) { $1 }
    }
}

extension WorldVista.RoadPoint {
    fileprivate var document: WorldJSON {
        .object(frame.fields.merging(["leg": .string(leg), "s_mm": .int(sMM)]) { $1 })
    }
}

extension WorldVista.Socket {
    fileprivate var document: WorldJSON {
        .object(position.fields.merging(["yaw_mdeg": .int(yawMDeg)]) { $1 })
    }
}

extension WorldVista.Stage {
    fileprivate var document: WorldJSON {
        .object([
            "node": .string(node), "kind": .string(kind), "frame": .object(frame.fields),
            "sockets": .object(sockets.mapValues(\.document)),
        ])
    }
}

extension WorldVista.ShortcutStage {
    fileprivate var document: WorldJSON {
        .object([
            "leg": .string(leg), "state": .string(gate.rawValue), "frame": .object(frame.fields),
            "sockets": .object(sockets.mapValues(\.document)),
        ])
    }
}

extension WorldVista.TerrainStretch {
    fileprivate var document: WorldJSON {
        .object([
            "from_s_mm": .int(fromSMM), "leg": .string(leg), "biome": .string(ground.biome),
            "amplitude_mm": .int(ground.amplitudeMM), "base_mm": .int(ground.baseMM),
            "water_mm": ground.waterMM.map(WorldJSON.int) ?? .null, "water_side": .string(ground.waterSide),
        ])
    }
}

extension WorldNodeState {
    fileprivate var document: WorldJSON {
        .object([
            "node": .string(node), "state": .string(state), "respawn": .bool(respawn), "pile": .bool(pile),
            "upgrade_offered": .bool(upgradeOffered),
        ])
    }
}
