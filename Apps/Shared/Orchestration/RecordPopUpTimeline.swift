import Foundation

/// The record pill by the seconds since it began: the board `Best`, moment by
/// moment. It drops in, a light goes once round its edge, and it goes up again.
enum RecordPopUpTimeline {
    static let length: TimeInterval = 3
    /// It starts as the set's XP has reached the total, and never beside it.
    static let afterTap: TimeInterval = 1.06
    /// When the light meets its own tail.
    static let meeting: TimeInterval = 1.65
    /// From its end until the rest road may open.
    static let beforeRoad: TimeInterval = 0.64

    /// 0 above the screen, 1 in place.
    static func drop(at time: TimeInterval) -> Double {
        let up = part(time, from: 2.74, for: 0.26), down = part(time, from: 0, for: 0.32)
        return up > 0 ? 1 - up * up : down * (2 - down)
    }

    /// How much of the edge is drawn, clockwise from the rosette.
    static func edge(at time: TimeInterval) -> Double {
        let part = part(time, from: 0.3, for: meeting - 0.3)
        return part <= 0 ? 0 : part >= 1 ? 1 : SetHitMotion.bezier(part, 0.5, 0.05, 0.35, 1)
    }

    /// How bright the drawn edge is.
    static func line(at time: TimeInterval) -> Double {
        let left = 1 - part(time, from: 2.15, for: 0.55)
        return left * left
    }

    static func spark(at time: TimeInterval) -> Double { peak(time, from: 1.58, for: 0.6, highestAt: 0.3) }
    /// The whole pill's own light.
    static func glow(at time: TimeInterval) -> Double { peak(time, from: 1.6, for: 0.75, highestAt: 0.25) }
    /// The rosette starts at the light.
    static func jump(at time: TimeInterval) -> Double { peak(time, from: 1.6, for: 0.5, highestAt: 0.35) }

    /// How far out the small squares of the spark are, and how bright.
    static func squares(at time: TimeInterval) -> (out: Double, opacity: Double) {
        let part = part(time, from: 1.62, for: 0.62)
        return (1 - pow(1 - part, 3), part <= 0 ? 0 : part < 0.12 ? part / 0.12 : part < 0.65 ? 1 : (1 - part) / 0.35)
    }

    private static func part(_ time: TimeInterval, from start: TimeInterval, for length: TimeInterval) -> Double {
        min(1, max(0, (time - start) / length))
    }

    /// Up to 1 and back to 0.
    private static func peak(_ time: TimeInterval, from start: TimeInterval, for length: TimeInterval, highestAt top: Double) -> Double {
        let part = part(time, from: start, for: length)
        let height = part < top ? part / top : (1 - part) / (1 - top)
        return height * (2 - height)
    }
}
