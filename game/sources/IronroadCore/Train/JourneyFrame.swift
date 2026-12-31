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

    /// Art pixels a metre on foot, the length of the ground's picture and of the hills'.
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

    /// Where you run, in points from the left: in the middle, or a little to the left of it on a wide road, as the iPad's boards have it.
    public var middle: Double { Self.middle(size.width) }
    public var isOnWrist: Bool { fillsWrist || scale == 1 }
    /// The road is the whole of a Watch's screen, and not a window at the top of it.
    public let fillsWrist: Bool
    /// Points to one pixel of the hills. The wrist has them at half size, or the
    /// clock would stand on bare rock and no sky would show.
    public var hillsScale: Double { fillsWrist ? 1 : isOnWrist ? 0.5 : scale }
    /// Points up from the bottom of the road to the top of the hills.
    public var hillsTop: Double { isOnWrist ? size.height + 2 : 188 * scale }

    /// `yourCycles` is for a machine that counts strokes or turns. On foot the
    /// stride comes from the metres, so that a foot on the ground stays there.
    /// `covered` is how much of the road's right end something stands over: nobody is drawn under it.
    public init(_ instant: RaceInstant, kit: JourneyKit, yourCycles: Double? = nil, width: Double, height: Double, covered: Double = 0,
                fillsWrist: Bool = false, listedMedals: Set<Medal> = []) {
        size = (width, height)
        let middle = Self.middle(width)
        self.fillsWrist = fillsWrist
        let pixel = fillsWrist ? Self.wholeWristScale(width: width, height: height) : Self.scale(width: width, height: height)
        scale = pixel
        let gone = max(0, instant.you) * kit.roadPixels
        ground = gone.truncatingRemainder(dividingBy: Self.groundLength)
        hills = (gone / Self.hillsSlower).truncatingRemainder(dividingBy: Self.hillsLength)
        dusk = instant.dusk
        let cycles = yourCycles ?? instant.you / kit.metresPerCycle
        let isAfloat = kit.figure == .boat, squeeze = kit.metresToOne
        let aside = fillsWrist ? 6 : Self.aside(kit, width: width, height: height)
        // The wrist's river is cut off under the bar, so its boats float higher up it, clear of that.
        let raised = isAfloat && width < Self.widestWrist ? (fillsWrist ? 6.0 : 16.0) : 0
        /// Points right of where a figure is, and art pixels up.
        func place(_ cycles: Double, isStanding: Bool) -> (x: Double, y: Double) {
            // On a Watch's whole screen a head would be under the name of whoever is raced.
            guard isAfloat else { return (aside, fillsWrist ? -8 : 0) }
            let surge = isStanding ? (x: 0, y: 0) : kit.surge(cycles)
            return (aside + surge.x * pixel, raised + surge.y)
        }
        /// Whoever sits on a bicycle sits still where the pedals stopped, for the metres have stopped as well.
        func pose(_ cycles: Double, isStanding: Bool) -> Pose { isStanding && kit.figure != .bicycle ? .standing : .stride(kit.drawing(cycles)) }
        you = pose(cycles, isStanding: instant.isStanding)
        let here = place(cycles, isStanding: instant.isStanding)
        yourMiddle = middle + here.x
        yourTop = kit.figure.top.you + here.y

        // A bicycle is long. On a page it is off the road as soon as the road, less the boards' ten points, does not hold all of it.
        let half = kit.figure == .bicycle && width >= Self.widestWrist ? kit.figure.size.width * pixel / 2 + 10 : nil
        let behind = half.map { middle - $0 } ?? .infinity
        // Where the map stands at the right, a coin over a head is clear of it as well.
        let ahead = half == nil && covered == 0 ? .infinity : width - covered - middle - (half ?? Self.coinRoom)
        func isOnRoad(_ gap: Double) -> Bool {
            let far = GhostScale.offset(gap: gap / squeeze, width: width)
            return GhostScale.isOnScreen(gap: gap / squeeze) && -far <= behind && far <= ahead
        }
        let ghosts = instant.ghosts.map { (ghost: $0, gap: instant.gap(to: $0)) }
            .sorted { $0.ghost.isMain == $1.ghost.isMain ? abs($0.gap) > abs($1.gap) : $1.ghost.isMain }
        self.ghosts = ghosts.filter { isOnRoad($0.gap) }.map { ghost, gap in
            // A runner is one drawing on, so that side by side only a pale edge of the ghost shows and you are still not one runner.
            // A boat is a third of a stroke on, for its drawings are too few for that.
            let on = isAfloat ? 1.0 / 3 : 1 / Double(kit.drawings)
            let cycles = ghost.metres / kit.metresPerCycle + on, there = place(cycles, isStanding: ghost.isStanding)
            return Runner(ghost: ghost, pose: pose(cycles, isStanding: ghost.isStanding),
                          middle: middle + GhostScale.offset(gap: gap / squeeze, width: width) + there.x,
                          top: kit.figure.top.ghost + Self.further(ghost, kit, onWrist: width < Self.widestWrist) + there.y)
        }
        var rows: [Side: Int] = [:]
        // Keep the named ghost and pack only the remaining tabs at each edge.
        let away: [Edge] = ghosts.reversed().filter { ghost, gap in
            guard !isOnRoad(gap) else { return false }
            guard !ghost.isMain, let medal = ghost.medal else { return true }
            return !listedMedals.contains(medal)
        }.map { ghost, gap in
            let side = gap > 0 ? Side.behind : .ahead, row = rows[side] ?? 0
            if !ghost.isMain { rows[side] = row + 1 }
            return Edge(ghost: ghost, side: side, gap: gap, row: ghost.isMain ? 0 : row)
        }
        edges = away.reversed()
        // Half a stone, which is drawn at the runners' own size.
        let room = 30 * scale
        stones = instant.stones.map {
            Stone(skill: $0.skill, level: $0.level, middle: middle + GhostScale.stoneOffset(gap: (instant.you - $0.atMetres) / squeeze, width: width))
        }.filter { $0.middle > -room && $0.middle < width + room }
        fireworks = instant.bursts.compactMap { burst in
            let drawing = Int(burst.seconds / Self.bursts.seconds)
            guard (0..<Self.bursts.drawings).contains(drawing) else { return nil }
            return Burst(middle: middle + GhostScale.stoneOffset(gap: (instant.you - burst.atMetres) / squeeze, width: width), drawing: drawing)
        }
        // A walk raises none.
        dust = instant.isStanding || kit.figure != .runner ? [] : Self.dust(cycles: cycles)
    }

    /// A road narrower than this is a Watch's.
    static let widestWrist = 260.0
    /// From an iPad on its side on. Boards `PadRun`, `PadRow` and `MedalPad` have you 518 along their 1,194.
    static let narrowestWide = 1_100.0
    /// From the middle of a runner to the far side of the coin over its head on a wide road, and a little over.
    private static let coinRoom = 30.0

    public static func middle(_ width: Double) -> Double { width * (width < narrowestWide ? 0.5 : 0.434) }

    /// Points to the right of the middle that everybody is drawn. A boat is long, and on the wrist a boat or a bicycle leaves room for whoever is behind.
    public static func aside(_ kit: JourneyKit, width: Double, height: Double) -> Double {
        guard !kit.figure.isOnFoot else { return 0 }
        if width < widestWrist { return 18 }
        return kit.figure == .boat ? 5.5 * scale(width: width, height: height) : 0
    }

    /// The least at which the hills reach the top, 188 of the art's pixels up:
    /// 2 on iPhone and 2.5 on iPad. On the wrist it is 1, or two would not fit.
    public static func scale(width: Double, height: Double) -> Double {
        width < widestWrist ? 1 : [2, 2.5].first { 188 * $0 >= height } ?? 3
    }

    /// Of a Watch's whole screen. It goes by halves, so that a pixel of the art is a whole number of the screen's.
    static func wholeWristScale(width: Double, height: Double) -> Double {
        max(1, (min(width / 208, height / 248) * 3).rounded() / 2)
    }

    /// The medals run a little further up the road than the one you run with, and on the wrist's low road by a little less. A boat is
    /// long and low, so on the river the quickest is the furthest off, and the three do not hide each other's rowers.
    private static func further(_ ghost: JourneyGhost, _ kit: JourneyKit, onWrist: Bool) -> Double {
        guard !ghost.isMain else { return 0 }
        let isAfloat = kit.figure == .boat
        return switch ghost.medal {
        case .bronze: onWrist ? 8 : isAfloat ? 5 : 11
        case .silver: onWrist ? 6 : isAfloat ? 9 : 7.5
        case .gold, nil: !onWrist && isAfloat ? 16 : 4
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
