import Foundation

/// What the player looks like: how far each muscle has grown, and what is worn.
///
/// Every lifting skill sizes its own muscle in 20 stages (AD-042). It follows
/// the level now and not the best there has been, so a body fades as it does.
public struct OwnBody: Hashable, Sendable {
    public static let stages = 20

    /// 1 to 20, for each lifting skill.
    public let grown: [Skill: Int]
    public let worn: [WornSlot: ItemID]

    /// A skill that is missing is at level 1.
    public init(levels: [Skill: Int], worn: [WornSlot: ItemID] = [:]) {
        grown = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, Self.stage(level: levels[$0] ?? 1)) })
        self.worn = worn
    }

    private init(grown: [Skill: Int], worn: [WornSlot: ItemID]) {
        self.grown = grown
        self.worn = worn
    }

    public var withoutClothing: OwnBody { .init(grown: grown, worn: [:]) }

    /// The same twentieths of 99 levels as `tools/character/pixel/levels.py`.
    public static func stage(level: Int) -> Int {
        min(stages, max(1, 1 + (level - 1) * stages / LevelCurve.maximumLevel))
    }

    /// From the untrained to the strongest drawing, in the same steps for every pose.
    public func growth(_ skill: Skill) -> Double {
        Double(grown[skill, default: 1] - 1) / Double(Self.stages - 1)
    }

    /// Pick a base drawing for the gear and the overall stance. An isolated
    /// gain belongs to its own muscle, never to the whole figure.
    public var frontPortrait: String { "TravellerFront" + anchor.name }

    /// Already painted growth. Only the difference needs to be drawn.
    public var frontPortraitGrowth: (upper: Double, lower: Double) {
        let base = anchor
        return (Double(base.upper - 1) / Double(Self.stages - 1),
                Double(base.lower - 1) / Double(Self.stages - 1))
    }

    private var anchor: (name: String, upper: Int, lower: Int) {
        func median(_ skills: [Skill]) -> Double {
            let values = skills.map { grown[$0, default: 1] }.sorted()
            return Double(values[(values.count - 1) / 2] + values[values.count / 2]) / 2
        }
        let upper = median([.chest, .back, .shoulders, .biceps, .triceps, .forearms, .core])
        let lower = median([.quads, .hamstrings, .glutes, .calves])
        var selected = ("1", 1, 1)
        var nearest = Double.infinity
        for (name, top, legs) in Self.portraits {
            let x = Self.stage(level: top), y = Self.stage(level: legs)
            let dx = upper - Double(x)
            let dy = lower - Double(y)
            let distance = dx * dx + dy * dy
            if distance < nearest {
                selected = (name, x, y)
                nearest = distance
            }
        }
        return selected
    }

    private static let portraits: [(String, Int, Int)] =
        [1, 20, 40, 60, 80, 99].map { (String($0), $0, $0) } + [("Upper", 80, 20), ("Lower", 20, 80)]
}

/// Which pictures of the player's own body have been drawn, and how each is put
/// together: `design/assets/own-body/book.json`. `docs/art/own-body-brief.md`
/// tells whoever draws them what goes in it.
///
/// A picture is named after the picture of the stand-in that it replaces. One
/// that is not in the book has not been drawn, and the stand-in is shown.
public struct BodyArtBook: Codable, Sendable, Equatable {
    /// Every picture that a body can take the place of, and how many drawings lie side by side in it.
    public static let drawings = [
        "TrainRunStride": 12, "TrainWalkStride": 12, "TrainRunPaused": 1, "TrainGhostCheer": 2, "TrainGhostBeaten": 2,
        "TrainRideTurn": 8, "TrainRowStroke": 12,
        "RestRoadTallSitting": 1, "RestRoadTallStanding": 1, "RestRoadWideSitting": 1, "RestRoadWideStanding": 1,
    ]

    /// Each drawing of a body has this many art pixels more than the stand-in's at the left, at the right and at the
    /// top: the stand-in fills its own frame, and shoulders at level 99 or a helmet would be cut off.
    public static let margin = 12

    public struct Layer: Codable, Sendable, Equatable {
        public let name: String
        /// The skills it grows with. None for a head, a hand or a bicycle.
        public let skills: [Skill]?
        /// Those that have been drawn. A body between two of them takes the nearer.
        public let stages: [Int]?
        /// For gear: where it is worn, and the items that have been drawn.
        public let slot: WornSlot?
        public let items: [String]?
        /// Left out while a drawn item is worn in any of these: a loincloth under trousers.
        public let hiddenBy: [WornSlot]?

        public init(name: String, skills: [Skill]? = nil, stages: [Int]? = nil, slot: WornSlot? = nil, items: [String]? = nil,
                    hiddenBy: [WornSlot]? = nil) {
            self.name = name
            self.skills = skills
            self.stages = stages
            self.slot = slot
            self.items = items
            self.hiddenBy = hiddenBy
        }
    }

    /// The layers of each, the furthest back first.
    public let pictures: [String: [Layer]]

    /// Physical pixels per unit of the original frame. Older books are drawn at 1×.
    public let scales: [String: Int]?

    /// The smith's two cuirasses use the fitted plate and blackiron cuts in motion.
    /// Keep these aliases outside the signed book so already cached layers still match.
    public func fit(for item: ItemID) -> String {
        switch item.rawValue {
        case SmithArmour.silver.productID: "plate_cuirass"
        case SmithArmour.gold.productID: "blackiron_cuirass"
        default: item.rawValue
        }
    }

    public init(pictures: [String: [Layer]], scales: [String: Int]? = nil) {
        self.pictures = pictures
        self.scales = scales
    }

    public func pixelScale(for name: String) -> Int? {
        let scale = scales?[name] ?? 1
        return (1...6).contains(scale) ? scale : nil
    }

    /// The files that make up a picture, the furthest back first. Nil when it has not been drawn.
    public func files(for name: String, of body: OwnBody) -> [String]? {
        guard let layers = pictures[name] else { return nil }
        let fitted = body.worn.mapValues { fit(for: $0) }
        let drawn = Set(layers.compactMap { layer in layer.item(on: fitted) == nil ? nil : layer.slot })
        // A whole painting replaces the anatomy, never the ground or an equipped piece.
        let whole = drawn.isEmpty && layers.contains { $0.name == "whole" }
        return layers.compactMap { layer in
            guard layer.name == "ground" || (layer.name == "whole") == whole else { return nil }
            guard drawn.isDisjoint(with: layer.hiddenBy ?? []) else { return nil }
            var parts = [layer.name]
            if layer.slot != nil {
                guard let item = layer.item(on: fitted) else { return nil }
                parts.append(item)
            }
            if let stage = layer.stage(of: body) { parts.append(Self.number(stage)) }
            return "\(name)/\(parts.joined(separator: "-")).png"
        }
    }

    /// Every file the book promises.
    public var allFiles: [String] {
        pictures.sorted { $0.key < $1.key }.flatMap { name, layers in
            layers.flatMap { layer in
                (layer.slot == nil ? [nil] : (layer.items ?? []).map(Optional.some)).flatMap { item in
                    (layer.isGrown ? (layer.stages ?? []).map(Optional.some) : [nil]).map { stage in
                        "\(name)/\([layer.name, item, stage.map(Self.number)].compactMap(\.self).joined(separator: "-")).png"
                    }
                }
            }
        }
    }

    private static func number(_ stage: Int) -> String { stage < 10 ? "0\(stage)" : "\(stage)" }
}

private extension BodyArtBook.Layer {
    var isGrown: Bool { !(skills ?? []).isEmpty }

    func item(on fitted: [WornSlot: String]) -> String? {
        guard let slot, let worn = fitted[slot], items?.contains(worn) == true else { return nil }
        return worn
    }

    /// The drawn stage nearest the middle of its skills' own. Of two as near, the smaller: nobody is shown bigger than they are.
    func stage(of body: OwnBody) -> Int? {
        guard let skills, isGrown else { return nil }
        let middle = Double(skills.map { body.grown[$0] ?? 1 }.reduce(0, +)) / Double(skills.count)
        return stages?.sorted().min { abs(Double($0) - middle) < abs(Double($1) - middle) }
    }
}
