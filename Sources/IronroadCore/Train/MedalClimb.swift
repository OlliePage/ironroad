import Foundation

/// The climb up the three stone steps when a medal is won. Every moment is
/// worked out from the time alone, so any of them can be shown by itself.
/// Places are in the points of the picture it was drawn on, 402 by 392; a
/// figure's place is where its feet are.
public struct MedalClimb: Sendable, Equatable {
    public static let width = 402.0, height = 392.0

    public struct Point: Sendable, Equatable {
        public var x, y: Double
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// What the player feels, and when.
    public enum Cue: Sendable, Equatable { case step, medal }

    public struct Frame: Sendable, Equatable {
        /// The coloured figure of someone who had a medal before.
        public struct Ghost: Sendable, Equatable {
            /// The metal it wears now, which changes on the way down.
            public let medal: Medal
            public let feet: Point
            public let opacity: Double
        }

        public struct Step: Sendable, Equatable {
            public let medal: Medal
            /// Nil for a step that nobody holds.
            public let holder: MedalEffort?
            public let glow: Double
        }

        public struct Spark: Sendable, Equatable {
            public enum Colour: Sendable, Equatable { case metal, white, dust }
            public let centre: Point
            public let size: Double
            public let colour: Colour
            public let opacity: Double
        }

        public struct Firework: Sendable, Equatable {
            /// The top left corner of its square of 240.
            public let corner: Point
            /// 0 to 33.
            public let drawing: Int
        }

        public struct Prize: Sendable, Equatable {
            /// Its top left corner.
            public let corner: Point
            public let width: Double
            /// How much of its width shows as it spins; below 0 it is seen from behind.
            public let turn: Double
            public var height: Double { width * 58 / 46 }
        }

        public let you: Point
        /// Which of the twelve drawings of the stride, or nil for standing.
        public let stride: Int?
        /// In the order they are drawn: bronze, silver, gold.
        public let ghosts: [Ghost]
        /// Bronze, silver, gold.
        public let steps: [Step]
        /// Behind the player, from landing on their own step.
        public let glowCentre: Point
        public let glow: Double
        public let rays: Double
        public let raysDegrees: Double
        public let sparks: [Spark]
        public let fireworks: [Firework]
        public let prize: Prize?
        public let words: Double
        /// The steps and all on them, which make way for the map at the end.
        public let scene: Double
        /// How dark the page under the scene is.
        public let shade: Double
        /// 0 while the medal and words are up in the sky, 1 at the map's foot.
        public let settled: Double
    }

    public let win: MedalWin
    public init(win: MedalWin) { self.win = win }

    // MARK: - Milliseconds, as on the boards

    private static let runIn = 620.0, hop = 360.0, pause = 130.0
    private static let ground = Point(x: 34, y: 352)
    private static let stands = [Point(x: 134, y: 316), Point(x: 234, y: 280), Point(x: 344, y: 244)]
    private static let wayUp = [ground] + stands

    /// How many steps up: bronze is one and gold is three.
    private var count: Int { 4 - win.medal.place }
    private func leaves(_ step: Int) -> Double { Self.runIn + Double(step) * (Self.hop + Self.pause) }
    private func lands(_ step: Int) -> Double { leaves(step) + Self.hop }
    private var landed: Double { lands(count - 1) }
    private var flies: Double { landed + 120 }
    private var arrives: Double { flies + 430 }
    private var holds: Double { arrives + [1_900, 1_500, 1_250][win.medal.place - 1] }
    private var ends: Double { holds + 480 }

    public var seconds: Double { ends / 1_000 }

    public var cues: [(second: Double, cue: Cue)] {
        (0..<count).map { (lands($0) / 1_000, .step) } + [(arrives / 1_000, .medal)]
    }

    // MARK: - One moment

    public func frame(at second: Double) -> Frame {
        let t = min(max(second, 0) * 1_000, ends)
        let own = Self.stands[count - 1], isGold = win.medal == .gold
        let (you, stride) = player(t)
        let glow = Self.part(t, landed, landed + 200), leaving = Self.part(t, holds + 120, ends)
        return Frame(
            you: you, stride: stride, ghosts: ghosts(t), steps: steps(t),
            glowCentre: Point(x: own.x, y: own.y - 52), glow: glow * [0.75, 0.6, 0.42][win.medal.place - 1],
            rays: isGold ? glow * 0.95 : 0, raysDegrees: t / 45,
            sparks: dust(t) + burst(t), fireworks: isGold ? fireworks(t) : [], prize: prize(t),
            words: Self.part(t, arrives - 60, arrives + 140), scene: 1 - Self.eased(leaving),
            shade: 0.78 * min(Self.part(t, 0, 250), 1 - leaving), settled: Self.eased(Self.part(t, holds, ends)))
    }

    private func player(_ t: Double) -> (feet: Point, stride: Int?) {
        if t < Self.runIn {
            return (Point(x: -70 + 104 * t / Self.runIn, y: Self.ground.y), Int(t / 55) % 12)
        }
        // Between two steps they are in the air, and on one they stand.
        guard let step = (0..<count).last(where: { t > leaves($0) }) else { return (Self.ground, nil) }
        let across = Self.part(t, leaves(step), lands(step))
        var feet = Self.leap(from: Self.wayUp[step], to: Self.wayUp[step + 1], across, height: 30)
        guard across == 1 else { return (feet, 6) }
        if step == count - 1 {
            // For joy: three times for gold and once for silver.
            for jump in 0..<[3, 1, 0][win.medal.place - 1] {
                let start = arrives + 80 + Double(jump) * 330
                feet.y -= sin(.pi * Self.part(t, start, start + 300)) * (win.medal == .gold ? 20 : 13)
            }
        }
        return (feet, nil)
    }

    /// The places from the bottom step up.
    private static let upwards: [Medal] = [.bronze, .silver, .gold]

    private func holder(_ medal: Medal, in holders: [MedalHolder]) -> MedalEffort? {
        holders.first { $0.medal == medal }?.effort
    }

    private func ghosts(_ t: Double) -> [Frame.Ghost] {
        Self.upwards.enumerated().compactMap { step, medal in
            guard holder(medal, in: win.before) != nil else { return nil }
            let from = Self.wayUp[step + 1]
            guard step < count else { return Frame.Ghost(medal: medal, feet: from, opacity: 0.8) }
            // They make way while the player is still in the air.
            let start = leaves(step) + Self.hop * 0.45, across = Self.eased(Self.part(t, start, start + 330))
            return Frame.Ghost(
                medal: across > 0.5 && step > 0 ? Self.upwards[step - 1] : medal,
                feet: Self.leap(from: from, to: Self.wayUp[step], across, height: 22),
                // The old bronze has no step left to stand on.
                opacity: 0.8 * (step == 0 ? 1 - Self.part(t, start + 150, start + 420) : 1))
        }
    }

    private func steps(_ t: Double) -> [Frame.Step] {
        let reached = (0..<count).last { t >= lands($0) }
        return Self.upwards.enumerated().map { step, medal in
            let held: MedalEffort? = switch reached {
            case .some(let reached) where step == reached: holder(win.medal, in: win.after)
            // Whoever stood on the step above has come down to this one.
            case .some(let reached) where step == reached - 1: holder(Self.upwards[reached], in: win.before)
            case .some(let reached) where step < reached: holder(medal, in: win.after)
            default: holder(medal, in: win.before)
            }
            let landing = lands(step)
            let glow = step >= count || t < landing ? 0
                : step == count - 1 ? 0.42 * (1 - 0.6 * Self.part(t, landing + 300, landing + 1_200))
                : 0.4 * (1 - Self.part(t, landing, landing + 350))
            return Frame.Step(medal: medal, holder: held, glow: glow)
        }
    }

    private static let sky = Point(x: 22, y: 66)
    /// Where the medal comes to rest, 46 wide.
    public static let foot = Point(x: 22, y: 248)

    private func prize(_ t: Double) -> Frame.Prize? {
        guard t >= flies else { return nil }
        let flight = Self.eased(Self.part(t, flies, arrives)), settled = Self.eased(Self.part(t, holds, ends))
        let own = Self.stands[count - 1], start = Point(x: own.x - 23, y: own.y - 109)
        let width = 30 + 39 * flight
        // One more turn in its place, for silver and gold.
        let since = t - arrives - 550
        let turn = flight < 1 ? cos(flight * .pi * 4)
            : win.medal != .bronze && since > 0 && since < 700 ? cos(since / 700 * .pi * 2) : 1
        return Frame.Prize(
            corner: Point(x: start.x + (Self.sky.x - start.x) * flight + (Self.foot.x - Self.sky.x) * settled,
                          y: start.y + (Self.sky.y - start.y) * flight - sin(.pi * flight) * 26 + (Self.foot.y - Self.sky.y) * settled),
            width: width + (46 - width) * settled, turn: turn)
    }

    // MARK: - What flies about

    private func burst(_ t: Double) -> [Frame.Spark] {
        let s = (t - arrives) / 1_000
        guard s > 0, s < 0.95 else { return [] }
        return (0..<[30, 18, 10][win.medal.place - 1]).map { index in
            let angle = Double(index) * 2.399 + 0.4
            let speed = 70 + Double((index * 37) % 50) * (win.medal == .gold ? 2.4 : 1.6)
            return Frame.Spark(centre: Point(x: Self.sky.x + 34 + cos(angle) * speed * s * 1.15,
                                             y: Self.sky.y + 52 + sin(angle) * speed * s + 150 * s * s),
                               size: index % 3 == 0 ? 6 : 4, colour: index % 4 == 0 ? .white : .metal, opacity: 1 - s / 0.95)
        }
    }

    private func dust(_ t: Double) -> [Frame.Spark] {
        let s = (t - landed) / 1_000, own = Self.stands[count - 1]
        guard s > 0, s < 0.5 else { return [] }
        return (0..<8).map { index in
            let away = (index % 2 == 0 ? -1.0 : 1.0) * (20 + Double(index) * 7)
            return Frame.Spark(centre: Point(x: own.x + away * (0.4 + s * 1.6),
                                             y: own.y - 4 - sin(.pi * s * 2) * (8 + Double(index) * 2)),
                               size: 4, colour: .dust, opacity: 1 - s * 2)
        }
    }

    private func fireworks(_ t: Double) -> [Frame.Firework] {
        [(222.0, -34.0, 0.0), (-58, 128, 620), (92, 122, 1_300)].compactMap { x, y, delay in
            let drawing = Int(((t - arrives + 500 - delay) / 69).rounded(.down))
            return (0..<34).contains(drawing) ? Frame.Firework(corner: Point(x: x, y: y), drawing: drawing) : nil
        }
    }

    // MARK: - Sums

    /// How far `t` is from one time to another, from 0 to 1.
    private static func part(_ t: Double, _ start: Double, _ end: Double) -> Double { min(max((t - start) / (end - start), 0), 1) }
    private static func eased(_ part: Double) -> Double { part * part * (3 - 2 * part) }

    private static func leap(from: Point, to: Point, _ part: Double, height: Double) -> Point {
        Point(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part - sin(.pi * part) * height)
    }
}
