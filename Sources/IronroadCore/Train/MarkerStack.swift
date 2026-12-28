import Foundation

/// A marker on the strip or the map, at its true distance.
public struct StripMarker<ID: Hashable & Sendable>: Sendable, Equatable {
    public let id: ID
    public let x: Double
    /// You minus them: below nothing when they are in front.
    public let gap: Double

    public init(id: ID, x: Double, gap: Double) {
        self.id = id
        self.x = x
        self.gap = gap
    }
}

public struct PlacedMarker<ID: Hashable & Sendable>: Sendable, Equatable {
    public let id: ID
    public let x: Double
    /// Points off the line. Less than nothing is up, for one in front of you.
    public let lift: Double
}

/// Keeps markers apart without ever moving one along the line. Spreading them
/// sideways once made a gap of 20 m look like 500 (Ollie, 28 December 2026).
public enum MarkerStack {
    /// `touching` is how near two markers are when one starts to hide the other.
    /// The nearest to you stays closest to the line: `first` points off it, and each beyond that one `each` more.
    public static func place<ID>(_ markers: [StripMarker<ID>], you: Double, width: Double, touching: Double, first: Double = 12,
                                 each: Double = 6) -> [PlacedMarker<ID>] {
        var steps: [(x: Double, isAhead: Bool, step: Int)] = []
        return markers.sorted { abs($0.gap) < abs($1.gap) }.map { marker in
            // Those past the end all wait there, so they are compared there.
            let x = min(max(marker.x, 0), width), isAhead = marker.gap < 0
            let step = steps.reduce(abs(x - you) < touching ? 1 : 0) { step, other in
                other.isAhead == isAhead && abs(other.x - x) < touching - 3 ? max(step, other.step + 1) : step
            }
            steps.append((x, isAhead, step))
            let lift = step == 0 ? 0 : first + each * Double(step - 1)
            return PlacedMarker(id: marker.id, x: x, lift: isAhead ? -lift : lift)
        }
    }
}
