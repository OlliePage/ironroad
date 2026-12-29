import Foundation

/// Whoever won enjoys it. The ghost runs its laps past you while you stand
/// there with your head down, and then stands in front with its arms in the air and jumps, for as long as
/// the page is open (Ollie, 29 December 2026: "it can celebrate at the end and cheer").
/// The further it was in front, the bigger the party. Every moment is worked out
/// from the time alone, as a medal's climb is. Places are in the art's own pixels:
/// from the left edge, and up from the foot of the road.
public struct GhostParty: Sendable, Equatable {
    public enum Winner: Sendable, Equatable { case ghost, you, nobody }

    /// What is felt and heard, and when.
    public enum Cue: Sendable, Equatable { case pass, arrive }

    public struct Figure: Sendable, Equatable {
        public enum Pose: Sendable, Equatable {
            /// At ease: nobody has won.
            case stands
            /// It has lost: its arms hang, and its head.
            case beaten
            /// Which of the twelve drawings of the stride.
            case strides(Int)
            /// Which of the two drawings with the arms in the air.
            case cheers(Int)
        }
        public let isGhost: Bool
        public let pose: Pose
        /// The middle of it.
        public let x: Double
        /// How far off the ground.
        public let lift: Double
        /// It looks to the left.
        public let isTurned: Bool
    }

    public struct Paper: Sendable, Equatable {
        public enum Colour: Sendable, Equatable { case own, light, dark }
        public let x: Double
        /// Up from the foot of the road.
        public let up: Double
        public let width: Double
        public let height: Double
        public let colour: Colour
    }

    public struct Firework: Sendable, Equatable {
        /// Its middle.
        public let x: Double
        public let up: Double
        /// 0 to 33.
        public let drawing: Int
    }

    /// The top right of a small screen, where the clock is.
    public struct Corner: Sendable, Equatable {
        public let width: Double
        public let height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    public struct Frame: Sendable, Equatable {
        /// In the order they are drawn.
        public let figures: [Figure]
        public let confetti: [Paper]
        public let fireworks: [Firework]
        /// How far the words have come, from 0 to 1.
        public let words: Double
    }

    public let winner: Winner
    /// From 0 to 1 (`RaceResult.joy`).
    public let joy: Double
    /// Of the scene.
    public let width: Double
    /// Of the scene, for as far up as confetti falls from.
    public let height: Double
    /// Nothing is drawn there, and the winner stands further from it.
    public let corner: Corner?

    public init(winner: Winner, joy: Double, width: Double, height: Double, corner: Corner? = nil) {
        self.winner = winner
        self.joy = min(max(joy, 0), 1)
        self.width = width
        self.height = height
        self.corner = corner
    }

    public init(_ end: RaceEnd, width: Double, height: Double, corner: Corner? = nil) {
        let winner: Winner = switch end.moment {
        case .ghostWins: .ghost
        case .noWin: .nobody
        case .youWin, nil: .you
        }
        self.init(winner: winner, joy: end.result.joy, width: width, height: height, corner: corner)
    }

    // MARK: - Times

    /// Once past you, or three times.
    public var laps: Int { winner == .nobody ? 0 : 1 + Int((joy * 2).rounded(.down)) }
    /// Off one edge until off the other, whatever the screen's width.
    private static let lap = 1.0, runIn = 0.75, off = 40.0
    private var speed: Double { (width + 2 * Self.off) / Self.lap }

    /// Whoever won stands in its place, and the words are up.
    public var arrives: Double { winner == .nobody ? 0 : Double(laps) * Self.lap + Self.runIn }

    public var cues: [(second: Double, cue: Cue)] {
        guard winner != .nobody else { return [] }
        let past = (loser + Self.off) / speed
        return (0..<laps).map { (Double($0) * Self.lap + past, .pass) } + [(arrives, .arrive)]
    }

    // MARK: - Places

    private var loser: Double { (width * (corner == nil ? 0.27 : 0.2)).rounded() }
    private var place: Double { (width * (corner == nil ? 0.62 : 0.5)).rounded() }
    /// The road is 16 up, and a figure with its arms in the air is 67 more. Its hands stay in the picture.
    private var jump: Double { min(9 + 13 * joy, max(height - 85, 0)) }

    public func frame(at second: Double) -> Frame {
        let t = max(second, 0)
        guard winner != .nobody else {
            return Frame(figures: [stands(isGhost: true, at: place), stands(isGhost: false, at: loser)], confetti: [], fireworks: [], words: 1)
        }
        let other = Figure(isGhost: winner == .you, pose: .beaten, x: loser, lift: 0, isTurned: false), first = first(at: t)
        // Whoever goes past is nearer to you than whoever stands.
        return Frame(figures: [other, first], confetti: confetti(t - arrives), fireworks: fireworks(t - arrives),
                     words: min(max((t - arrives + 0.15) / 0.25, 0), 1))
    }

    private func stands(isGhost: Bool, at x: Double) -> Figure { Figure(isGhost: isGhost, pose: .stands, x: x, lift: 0, isTurned: false) }

    private func first(at t: Double) -> Figure {
        let isGhost = winner == .ghost, stride = Int(t / 0.05) % 12
        guard t < arrives else { return cheers(t - arrives, isGhost: isGhost) }
        let lap = Int(t / Self.lap)
        if lap < laps {
            return Figure(isGhost: isGhost, pose: .strides(stride), x: (t - Double(lap) * Self.lap) * speed - Self.off, lift: 0, isTurned: false)
        }
        let part = (t - Double(laps) * Self.lap) / Self.runIn
        // It slows down over the last of it.
        return Figure(isGhost: isGhost, pose: .strides(stride), x: -Self.off + (place + Self.off) * (1 - (1 - part) * (1 - part)), lift: 0, isTurned: false)
    }

    /// Three jumps one way, and then it turns to face you for three.
    private func cheers(_ t: Double, isGhost: Bool) -> Figure {
        let each = 0.62, air = 0.44, jump = Int(t / each), since = t - Double(jump) * each
        let lift = since < air ? sin(.pi * since / air) * self.jump : 0
        return Figure(isGhost: isGhost, pose: .cheers(since < air ? 1 : 0), x: place, lift: lift.rounded(), isTurned: (jump / 3) % 2 == 1)
    }

    // MARK: - What falls and what goes up

    private func confetti(_ t: Double) -> [Paper] {
        guard t > 0 else { return [] }
        let count = Int((14 + 56 * joy) * width / 200)
        return (0..<count).compactMap { index in
            // The same for every phone: worked out from its number.
            let one = Self.scatter(index, 1), two = Self.scatter(index, 2), three = Self.scatter(index, 3)
            let falls = 34 + 40 * two, all = (height + 12) / falls
            // They start one after another, and each begins again when it is down.
            let own = t - one * all
            guard own > 0 else { return nil }
            let down = own.truncatingRemainder(dividingBy: all) * falls, turn = sin(own * (3 + 4 * three) + three * 6)
            let x = (three * width + sin(own * 1.7 + one * 6) * 7).rounded(), up = (height - down + 6).rounded()
            if let corner, x > width - corner.width, up > height - corner.height { return nil }
            return Paper(x: x, up: up,
                         width: abs(turn) > 0.4 ? 3 : 1, height: index % 3 == 0 ? 3 : 2,
                         colour: index % 5 == 0 ? .light : index % 5 == 1 ? .dark : .own)
        }
    }

    /// Only where it was far from close.
    private func fireworks(_ t: Double) -> [Firework] {
        guard joy >= 0.5, t > 0 else { return [] }
        let each = 34 * 0.069, places = corner == nil ? [(0.2, 0.62), (0.78, 0.56), (0.5, 0.66)] : [(0.13, 0.66), (0.33, 0.7)]
        return places.enumerated().compactMap { index, place in
            let own = t - Double(index) * 0.8
            guard own > 0 else { return nil }
            // One after another, with a rest between two at the same place.
            let since = own.truncatingRemainder(dividingBy: each + 1.4)
            guard since < each else { return nil }
            return Firework(x: (width * place.0).rounded(), up: (height * place.1).rounded(), drawing: min(33, Int(since / 0.069)))
        }
    }

    /// From 0 to 1, and always the same for one number.
    private static func scatter(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index * 127 + salt * 311) * 12.9898) * 43_758.5453
        return value - value.rounded(.down)
    }
}
