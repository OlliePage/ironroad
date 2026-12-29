/// One of the four layers of the world's music (world contract §2.11). All of
/// them always play. What a player trains decides only how loud each one is.
public enum WorldMusicLayer: String, Sendable, CaseIterable {
    /// Drums and low strings, from the ten lifting skills.
    case weight
    /// Long held notes, from Prayer.
    case drone
    /// A quick plucked line, from Endurance and Conditioning.
    case tempo
    /// A flute and the wind, from Flexibility.
    case air
}

/// How much of each layer there is: the gains of §4.7, in thousandths.
///
/// Nothing in the app says that this follows training. It is there to be
/// noticed, and explaining it would spoil it.
public struct WorldMusicMix: Sendable, Equatable {
    /// No layer is ever fainter than this, so a change of training is a change
    /// of mix and never a layer switched on or off.
    public static let floor = 150
    public static let full = 1000

    private let gains: [String: Int]

    /// A region document's `music`. A layer it does not name is at the floor.
    public init(gains: [String: Int]) {
        self.gains = gains
    }

    /// The mix of the region the player walks in.
    public init(region: WorldRegion) {
        self.init(gains: region.music)
    }

    /// The mix for levels as they stand, where there is no region to ask. A
    /// skill that is missing counts as level 1.
    public init(levels: [Skill: Int]) {
        self.init(gains: WorldGenerator.musicGains(levels: WorldRegistry.skillIDs.map { id in
            Skill(rawValue: id).flatMap { levels[$0] } ?? LevelCurve.minimumLevel
        }))
    }

    public func gain(of layer: WorldMusicLayer) -> Int {
        min(Self.full, max(Self.floor, gains[layer.rawValue] ?? Self.floor))
    }

    /// What to multiply the layer's samples by, 0 to 1. A gain is a share of
    /// the power, and the ear hears its square root: the floor is 0.39, faint
    /// beside a full layer and still there on a phone's speaker.
    public func loudness(of layer: WorldMusicLayer) -> Double {
        (Double(gain(of: layer)) / Double(Self.full)).squareRoot()
    }

    public static func == (one: WorldMusicMix, other: WorldMusicMix) -> Bool {
        WorldMusicLayer.allCases.allSatisfy { one.gain(of: $0) == other.gain(of: $0) }
    }
}
