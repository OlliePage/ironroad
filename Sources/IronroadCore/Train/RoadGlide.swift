import Foundation

/// The metres that are drawn. A reading comes about once a second and the road
/// moves thirty times in one, so between readings it runs on at the pace you
/// were going. It is only ever for the picture: what is written, saved and paid
/// uses the readings.
public struct RoadGlide: Codable, Sendable, Equatable {
    /// With no reading for this long you may have stopped, and the road waits.
    public static let runsOn = 3.0
    /// A phone that was asleep has a long way to catch up, and does it at once.
    public static let farBehind = 60.0

    private var metres = 0.0
    private var at = 0.0
    private var speed = 0.0
    /// How far the drawing was from the reading when it came.
    private var error = 0.0

    public init() {}

    public mutating func read(metres: Double, at seconds: Double, speed: Double) {
        let shown = drawn(at: seconds)
        error = metres - shown > Self.farBehind ? 0 : shown - metres
        (self.metres, at, self.speed) = (metres, seconds, max(0, speed))
    }

    /// Never less than it was. Behind a reading it catches up within a second;
    /// ahead of one it stands until the reading has caught up.
    public func drawn(at seconds: Double) -> Double {
        let since = max(0, seconds - at), run = metres + speed * min(since, Self.runsOn)
        return error < 0 ? run + error * (1 - min(since, 1)) : max(run, metres + error)
    }

    public func isMoving(at seconds: Double) -> Bool {
        let since = max(0, seconds - at)
        if error < 0, since < 1 { return true }
        return speed >= 0.5 && since < Self.runsOn
    }
}
