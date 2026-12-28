import Foundation

/// One picture of the road, as places. `JourneyScene` only draws it, and any
/// moment comes out the same whether or not the ones before it were drawn.
public struct JourneyFrame: Sendable, Equatable {
    public enum Pose: Sendable, Equatable { case stride(Int), standing }
    public enum Side: Sendable, Equatable { case behind, ahead }

    public struct Runner: Sendable, Equatable {
        public let ghost: JourneyGhost
        public let pose: Pose
        /// The middle of the figure, in points from the left.
        public let middle: Double
        /// Where its head is, in art pixels up from the bottom of the road.
        public let top: Double
    }

    public struct Edge: Sendable, Equatable {
        public let ghost: JourneyGhost
        public let side: Side
        /// You minus it.
        public let gap: Double
        /// For a medal, 0 is the lowest at its side and the nearest to you. The main ghost has a place of its own.
        public let row: Int
    }

    public struct Stone: Sendable, Equatable {
        public let skill: Skill
        public let level: Int
        public let middle: Double
    }

    public struct Burst: Sendable, Equatable {
        public let middle: Double
        /// 0 to 33.
        public let drawing: Int
    }

    /// Kicked up where a foot lands, and left behind on the road.
    public struct Dust: Sendable, Equatable {
        /// In art pixels from your middle, and up from the road.
        public let x: Double, y: Double
        public let size: Double
        public let opacity: Double
    }

    /// Art pixels a metre, the length of the ground's picture and of the hills'.
    public static let pixelsPerMetre = 29.0, groundLength = 268.0, hillsLength = 536.0, hillsSlower = 25.0
    public static let bursts = (drawings: 34, seconds: 0.069)

    public let size: (width: Double, height: Double)
    /// Points to one pixel of the art.
    public let scale: Double
    /// How far the ground and the hills have gone by, in art pixels.
    public let ground: Double, hills: Double
    public let you: Pose
    /// The middle of your figure, in points from the left, and its head in art pixels up.
    public let yourMiddle: Double, yourTop: Double
    /// Those on the screen, the furthest from you first, so the nearest is drawn
    /// over them, and whoever you run with last.
    public let ghosts: [Runner]
    /// Those that are not, each at the side it went off.
    public let edges: [Edge]
    public let stones: [Stone]
    public let fireworks: [Burst]
    public let dust: [Dust]
    public let dusk: Double

    public var middle: Double { size.width / 2 }
    public var isOnWrist: Bool { scale == 1 }
    /// Points to one pixel of the hills. The wrist has them at half size, or the
    /// clock would stand on bare rock and no sky would show.
    public var hillsScale: Double { isOnWrist ? 0.5 : scale }
    /// Points up from the bottom of the road to the top of the hills.
    public var hillsTop: Double { isOnWrist ? size.height + 2 : 188 * scale }

    /// `yourCycles` is for a machine that counts strokes or turns. On foot the
    /// stride comes from the metres, so that a foot on the ground stays there.
    public init(_ instant: RaceInstant, kit: JourneyKit, yourCycles: Double? = nil, width: Double, height: Double) {
        size = (width, height)
        scale = Self.scale(width: width, height: height)
        let gone = max(0, instant.you) * Self.pixelsPerMetre
        ground = gone.truncatingRemainder(dividingBy: Self.groundLength)
        hills = (gone / Self.hillsSlower).truncatingRemainder(dividingBy: Self.hillsLength)
        dusk = instant.dusk
        let cycles = yourCycles ?? instant.you / kit.metresPerCycle
        you = instant.isStanding ? .standing : .stride(kit.drawing(cycles))
        let isAfloat = kit.figure == .boat, pixel = Self.scale(width: width, height: height)
        /// Points right of where a figure is, and art pixels up. A boat is drawn a little to the right of the middle.
        func place(_ cycles: Double, isStanding: Bool) -> (x: Double, y: Double) {
            guard isAfloat else { return (0, 0) }
            let surge = isStanding ? (x: 0, y: 0) : kit.surge(cycles)
            return ((5.5 + surge.x) * pixel, surge.y)
        }
        let here = place(cycles, isStanding: instant.isStanding)
        yourMiddle = width / 2 + here.x
        yourTop = (isAfloat ? 65 : 74) + here.y

        let ghosts = instant.ghosts.map { (ghost: $0, gap: instant.gap(to: $0)) }
            .sorted { $0.ghost.isMain == $1.ghost.isMain ? abs($0.gap) > abs($1.gap) : $1.ghost.isMain }
        self.ghosts = ghosts.filter { GhostScale.isOnScreen(gap: $0.gap) }.map { ghost, gap in
            // A runner is one drawing on, so that side by side only a pale edge of the ghost shows and you are still not one runner.
            // A boat is a third of a stroke on, for its drawings are too few for that.
            let on = isAfloat ? 1.0 / 3 : 1 / Double(kit.drawings)
            let cycles = ghost.metres / kit.metresPerCycle + on, there = place(cycles, isStanding: ghost.isStanding)
            return Runner(ghost: ghost, pose: ghost.isStanding ? .standing : .stride(kit.drawing(cycles)),
                          middle: width / 2 + GhostScale.offset(gap: gap, width: width) + there.x,
                          top: Self.top(ghost) + (isAfloat ? 4 : 0) + there.y)
        }
        var rows: [Side: Int] = [:]
        let away: [Edge] = ghosts.reversed().filter { !GhostScale.isOnScreen(gap: $0.gap) }.map { ghost, gap in
            let side = gap > 0 ? Side.behind : .ahead, row = rows[side] ?? 0
            if !ghost.isMain { rows[side] = row + 1 }
            return Edge(ghost: ghost, side: side, gap: gap, row: ghost.isMain ? 0 : row)
        }
        edges = away.reversed()
        // Half a stone, which is drawn at the runners' own size.
        let room = 30 * scale
        stones = instant.stones.map {
            Stone(skill: $0.skill, level: $0.level, middle: width / 2 + GhostScale.stoneOffset(gap: instant.you - $0.atMetres, width: width))
        }.filter { $0.middle > -room && $0.middle < width + room }
        fireworks = instant.bursts.compactMap { burst in
            let drawing = Int(burst.seconds / Self.bursts.seconds)
            guard (0..<Self.bursts.drawings).contains(drawing) else { return nil }
            return Burst(middle: width / 2 + GhostScale.stoneOffset(gap: instant.you - burst.atMetres, width: width), drawing: drawing)
        }
        dust = instant.isStanding || isAfloat ? [] : Self.dust(cycles: cycles)
    }

    /// A road narrower than this is a Watch's.
    static let widestWrist = 260.0

    /// The least at which the hills reach the top, 188 of the art's pixels up:
    /// 2 on iPhone and 2.5 on iPad. On the wrist it is 1, or two would not fit.
    public static func scale(width: Double, height: Double) -> Double {
        width < widestWrist ? 1 : [2, 2.5].first { 188 * $0 >= height } ?? 3
    }

    /// The medals run a little further up the road than the one you run with.
    private static func top(_ ghost: JourneyGhost) -> Double {
        guard !ghost.isMain else { return 77 }
        return switch ghost.medal {
        case .bronze: 88
        case .silver: 84.5
        case .gold, nil: 81
        }
    }

    /// Two feet land in a cycle. Each leaves three grains, which stay where they
    /// fell while the ground goes by.
    private static func dust(cycles: Double) -> [Dust] {
        let step = cycles * 2 - 1.0 / 6, age = step - step.rounded(.down)
        guard step > 0, age < 0.8 else { return [] }
        // In the art a foot comes down 7 pixels in front of the middle.
        let foot = 7 - age * pixelsPerMetre * 1.1, left = 1 - age / 0.8, turn = Int(step) % 3
        return (0..<3).map { grain in
            let rise = sin(.pi * min(age / 0.7, 1)) * Double(3 + (grain * 2 + turn) % 4)
            return Dust(x: foot - Double(grain * 3) - age * Double(4 + grain * 3), y: rise, size: grain == turn ? 2 : 1, opacity: 0.8 * left)
        }
    }

    public static func == (one: JourneyFrame, other: JourneyFrame) -> Bool {
        one.size == other.size && one.scale == other.scale && one.ground == other.ground && one.hills == other.hills
            && one.you == other.you && one.yourMiddle == other.yourMiddle && one.yourTop == other.yourTop && one.ghosts == other.ghosts && one.edges == other.edges && one.stones == other.stones
            && one.fireworks == other.fireworks && one.dust == other.dust && one.dusk == other.dusk
    }
}
